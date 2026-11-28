// requires: PhotoPostViewModel.swift
// tests: photoPostTests
import Foundation

// RCNO-13 / RCNO-15: 投稿の状態と送り直し

/// 呼ばれた順番を記録する偽のサーバー
final class FakeServer: @unchecked Sendable {
    var calls: [String] = []
    var beginIDs: [UUID] = []
    var failUploadTimes = 0
    var beginError: PhotoPostError?
    var alreadyPosted = false
    let user = UUID()

    func poster() -> PhotoPoster {
        PhotoPoster(
            begin: { [self] id, board, city, w, h in
                calls.append("begin"); beginIDs.append(id)
                if let beginError { throw beginError }
                return PostedPhoto(id: id, boardID: board, postedBy: user, storagePath: "g/\(board)/\(id)",
                                   status: alreadyPosted ? .posted : .pending, city: city, width: w, height: h)
            },
            upload: { [self] _, _ in
                calls.append("upload")
                if failUploadTimes > 0 { failUploadTimes -= 1; throw PhotoPostError.retryable }
            },
            finish: { [self] id in
                calls.append("finish")
                return PostedPhoto(id: id, boardID: beginBoard, postedBy: user, storagePath: "p",
                                   status: .posted, city: nil, width: 1, height: 1)
            }
        )
    }
    var beginBoard = UUID()
}

let fakePhoto = PreparedPhoto(data: Data([1, 2, 3]), width: 30, height: 20)

@MainActor func makeModel(_ server: FakeServer, posted: @escaping @MainActor (PostedPhoto) -> Void = { _ in }) -> PhotoPostViewModel {
    let board = server.beginBoard
    return PhotoPostViewModel(boardID: board, poster: server.poster(), prepare: { _ in fakePhoto }, onPosted: posted)
}

@MainActor let photoPostTests: [LogicTest] = [
    ("RCNO-13 選ぶとプレビューになり、投稿で開始・アップロード・確定の順に呼ぶ", {
        let server = FakeServer()
        var notified: PostedPhoto?
        let model = makeModel(server) { notified = $0 }
        await model.select(Data())
        guard model.state == .previewing(fakePhoto) else { return "プレビューにならない: \(model.state)" }
        let result = await model.submit()
        guard server.calls == ["begin", "upload", "finish"] else { return "呼び出し順 \(server.calls)" }
        guard case .posted = model.state, result != nil, notified?.id == model.photoID else { return "投稿済みにならない" }
        return nil
    }),
    ("RCNO-13 選択を取り消すとサーバーを呼ばず、写真が増えない", {
        let server = FakeServer()
        let model = makeModel(server)
        await model.select(Data())
        model.cancelSelection()
        let result = await model.submit()
        guard result == nil, server.calls.isEmpty, model.state == .choosing else { return "取消後に投稿された \(server.calls)" }
        return nil
    }),
    ("RCNO-13 アップロードの失敗では投稿済みにならず、写真を保持して再試行できる", {
        let server = FakeServer()
        server.failUploadTimes = 1
        let model = makeModel(server)
        await model.select(Data())
        _ = await model.submit()
        guard case .failed(fakePhoto, .post(.retryable)) = model.state else { return "失敗にならない: \(model.state)" }
        guard !server.calls.contains("finish") else { return "失敗したのに確定した" }
        guard model.canSubmit else { return "再試行できない" }
        return nil
    }),
    ("RCNO-15 送り直しでは同じ投稿IDを使い、1件だけ確定する", {
        let server = FakeServer()
        server.failUploadTimes = 1
        let model = makeModel(server)
        await model.select(Data())
        _ = await model.submit()
        _ = await model.submit()
        guard server.beginIDs.count == 2, Set(server.beginIDs).count == 1 else { return "IDが変わった \(server.beginIDs)" }
        guard server.calls.filter({ $0 == "finish" }).count == 1 else { return "確定が \(server.calls)" }
        return nil
    }),
    ("RCNO-15 前回確定済みなら、送り直しでアップロードと確定を省く", {
        let server = FakeServer()
        server.alreadyPosted = true
        let model = makeModel(server)
        await model.select(Data())
        _ = await model.submit()
        guard server.calls == ["begin"] else { return "呼び出し \(server.calls)" }
        guard case .posted = model.state else { return "投稿済みにならない" }
        return nil
    }),
    ("RCNO-13 締切後は再試行を出さない", {
        let server = FakeServer()
        server.beginError = .boardClosed
        let model = makeModel(server)
        await model.select(Data())
        _ = await model.submit()
        guard case .failed(_, .post(.boardClosed)) = model.state else { return "状態 \(model.state)" }
        return model.canSubmit ? "締切後に再試行できてしまう" : nil
    }),
    ("RCNO-13 別の写真を選び直すと投稿IDが変わる", {
        let server = FakeServer()
        let model = makeModel(server)
        await model.select(Data())
        let first = model.photoID
        await model.select(Data())
        return model.photoID == first ? "IDが同じ" : nil
    }),
    ("RCNO-13 読めない写真は preparation の失敗になる", {
        let model = PhotoPostViewModel(boardID: UUID(), poster: FakeServer().poster(),
                                       prepare: { _ in throw PhotoPreparationError.unreadable })
        await model.select(Data())
        guard case .failed(nil, .preparation(.unreadable)) = model.state else { return "状態 \(model.state)" }
        return model.canSubmit ? "投稿できてしまう" : nil
    }),
]
