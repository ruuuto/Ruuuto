// requires: PendingPhotoStore.swift
// tests: pendingPhotoTests
import Foundation

// RCNO-15: 送れなかった写真を残し、アプリを起動し直しても同じIDで送り直せるか

func tempStore() -> PendingPhotoStore {
    PendingPhotoStore(directory: FileManager.default.temporaryDirectory
        .appendingPathComponent("pending-\(UUID().uuidString)", isDirectory: true))
}

@MainActor let pendingPhotoTests: [LogicTest] = [
    ("RCNO-15 保存した写真を同じボードで読み戻せる", {
        let store = tempStore(), board = UUID(), id = UUID()
        do { try store.save(photoID: id, boardID: board, photo: fakePhoto) } catch { return "保存できない \(error)" }
        guard let (entry, photo) = store.latest(boardID: board) else { return "読み戻せない" }
        return entry.photoID == id && photo == fakePhoto ? nil : "内容が違う"
    }),
    ("RCNO-15 別のボードの写真は戻さない", {
        let store = tempStore()
        try? store.save(photoID: UUID(), boardID: UUID(), photo: fakePhoto)
        return store.latest(boardID: UUID()) == nil ? nil : "別のボードの写真が戻った"
    }),
    ("RCNO-15 画像が欠けた記録は消して戻さない", {
        let store = tempStore(), board = UUID(), id = UUID()
        try? store.save(photoID: id, boardID: board, photo: fakePhoto)
        try? FileManager.default.removeItem(at: store.directory.appendingPathComponent("\(id.uuidString).jpg"))
        guard store.latest(boardID: board) == nil else { return "欠けた記録が戻った" }
        let left = (try? FileManager.default.contentsOfDirectory(atPath: store.directory.path)) ?? []
        return left.isEmpty ? nil : "記録が残っている \(left)"
    }),
    ("RCNO-15 失敗した写真は、作り直した画面で同じIDの再試行として戻る", {
        let store = tempStore(), server = FakeServer()
        server.failUploadTimes = 1
        let first = PhotoPostViewModel(boardID: server.beginBoard, poster: server.poster(), pendingStore: store,
                                       prepare: { _ in fakePhoto })
        await first.select(Data())
        _ = await first.submit()
        let id = first.photoID
        // アプリの再起動（言語の切り替え）にあたる: 新しい画面の状態を作る
        let second = PhotoPostViewModel(boardID: server.beginBoard, poster: server.poster(), pendingStore: store,
                                        prepare: { _ in fakePhoto })
        guard case .failed(fakePhoto, .post(.retryable)) = second.state else { return "戻らない: \(second.state)" }
        guard second.photoID == id, second.canSubmit else { return "IDが違うか再試行できない" }
        _ = await second.submit()
        guard case .posted = second.state else { return "送り直せない: \(second.state)" }
        guard Set(server.beginIDs) == [id], server.calls.filter({ $0 == "finish" }).count == 1 else {
            return "重複した \(server.calls) \(server.beginIDs)"
        }
        return store.latest(boardID: server.beginBoard) == nil ? nil : "投稿後も残っている"
    }),
    ("RCNO-15 取り消すと残した写真を消す", {
        let store = tempStore(), server = FakeServer()
        server.failUploadTimes = 1
        let model = PhotoPostViewModel(boardID: server.beginBoard, poster: server.poster(), pendingStore: store,
                                       prepare: { _ in fakePhoto })
        await model.select(Data())
        _ = await model.submit()
        model.cancelSelection()
        return store.latest(boardID: server.beginBoard) == nil ? nil : "取消後も残っている"
    }),
    ("RCNO-15 締切後の失敗は残さない", {
        let store = tempStore(), server = FakeServer()
        server.beginError = .boardClosed
        let model = PhotoPostViewModel(boardID: server.beginBoard, poster: server.poster(), pendingStore: store,
                                       prepare: { _ in fakePhoto })
        await model.select(Data())
        _ = await model.submit()
        return store.latest(boardID: server.beginBoard) == nil ? nil : "締切後の写真が残っている"
    }),
]
