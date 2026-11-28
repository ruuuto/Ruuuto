// requires: PhotoWithdrawalViewModel.swift
// tests: withdrawalTests
import Foundation

// RCNO-14: 自分の写真の取り下げ

final class FakeWithdrawer: @unchecked Sendable {
    var calls: [String] = []
    var error: PhotoPostError?
    var removeFails = false

    func make() -> PhotoWithdrawer {
        PhotoWithdrawer(
            withdraw: { [self] id in
                calls.append("withdraw")
                if let error { throw error }
                return PostedPhoto(id: id, boardID: UUID(), postedBy: UUID(), storagePath: "p",
                                   status: .withdrawn, city: nil, width: nil, height: nil)
            },
            removeImage: { [self] _ in
                calls.append("remove")
                if removeFails { throw PhotoPostError.retryable }
            }
        )
    }
}

let withdrawTarget = PhotoWithdrawalViewModel.Target(photoID: UUID(), storagePath: "g/b/p")

@MainActor let withdrawalTests: [LogicTest] = [
    ("RCNO-14 取り下げの操作は自分の写真だけに出す", {
        let me = UUID()
        let model = PhotoWithdrawalViewModel(userID: me, withdrawer: FakeWithdrawer().make())
        return model.canWithdraw(postedBy: me) && !model.canWithdraw(postedBy: UUID()) ? nil : "判定が違う"
    }),
    ("RCNO-14 確認してから取り下げ、画像も消して表示から外す", {
        let server = FakeWithdrawer()
        var removed: UUID?
        let model = PhotoWithdrawalViewModel(userID: UUID(), withdrawer: server.make()) { removed = $0 }
        model.request(withdrawTarget)
        guard model.state == .confirming(withdrawTarget) else { return "確認にならない" }
        guard server.calls.isEmpty else { return "確認前に呼んだ" }
        let ok = await model.confirm(withdrawTarget)
        guard ok, server.calls == ["withdraw", "remove"], removed == withdrawTarget.photoID else {
            return "結果 \(ok) \(server.calls)"
        }
        return model.state == .idle ? nil : "状態 \(model.state)"
    }),
    ("RCNO-14 確認を閉じるとサーバーを呼ばない", {
        let server = FakeWithdrawer()
        let model = PhotoWithdrawalViewModel(userID: UUID(), withdrawer: server.make())
        model.request(withdrawTarget)
        model.dismiss()
        return server.calls.isEmpty && model.state == .idle ? nil : "呼んだ \(server.calls)"
    }),
    ("RCNO-14 第三者の取り下げはサーバーが拒否し、表示から消さない", {
        let server = FakeWithdrawer()
        server.error = .forbidden
        var removed = false
        let model = PhotoWithdrawalViewModel(userID: UUID(), withdrawer: server.make()) { _ in removed = true }
        let ok = await model.confirm(withdrawTarget)
        guard !ok, !removed, model.state == .failed(withdrawTarget, .forbidden) else { return "状態 \(model.state)" }
        return server.calls == ["withdraw"] ? nil : "画像を消そうとした"
    }),
    ("RCNO-14 通信の失敗は写真を残し、再試行で取り下げられる", {
        let server = FakeWithdrawer()
        server.error = .retryable
        let model = PhotoWithdrawalViewModel(userID: UUID(), withdrawer: server.make())
        _ = await model.confirm(withdrawTarget)
        guard model.state == .failed(withdrawTarget, .retryable) else { return "状態 \(model.state)" }
        server.error = nil
        let ok = await model.confirm(withdrawTarget)
        return ok ? nil : "再試行できない"
    }),
    ("RCNO-14 画像の削除に失敗しても取り下げは成功として扱う", {
        let server = FakeWithdrawer()
        server.removeFails = true
        let model = PhotoWithdrawalViewModel(userID: UUID(), withdrawer: server.make())
        let ok = await model.confirm(withdrawTarget)
        return ok && model.state == .idle ? nil : "失敗扱いになった"
    }),
]
