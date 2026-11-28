// requires: HistoryViewModels.swift
// tests: historyTests
import Foundation

// RCNO-26: 月別カレンダーと読み取り用のボード

func utc(_ s: String) -> Date { try! Date(s, strategy: .iso8601) }

func summary(_ opens: String, _ closes: String, topic: String = "t", texts: [String: String] = [:]) -> BoardSummary {
    BoardSummary(id: UUID(), topic: topic, topicTexts: texts, opensAt: utc(opens), closesAt: utc(closes),
                 isOpen: false, photoCount: 0, previewPaths: [])
}

@MainActor let historyTests: [LogicTest] = [
    ("RCNO-26 月の区分は開始日時のUTCで決まる（年をまたぐ週は開始した年の12月）", {
        let m = BoardMonth(containing: utc("2026-12-28T00:00:00Z"))
        let n = BoardMonth(containing: utc("2027-01-04T00:00:00Z"))
        guard m == BoardMonth(year: 2026, month: 12), n == BoardMonth(year: 2027, month: 1) else { return "\(m) \(n)" }
        // 日本時間では1月1日でも、UTCで12月31日なら12月
        return BoardMonth(containing: utc("2026-12-31T20:00:00Z")) == BoardMonth(year: 2026, month: 12) ? nil : "UTCで分けていない"
    }),
    ("RCNO-26 月の足し引きで年をまたぐ", {
        let a = BoardMonth(year: 2026, month: 12).adding(months: 1), b = BoardMonth(year: 2026, month: 1).adding(months: -1)
        return (a, b) == (BoardMonth(year: 2027, month: 1), BoardMonth(year: 2025, month: 12)) ? nil : "\(a) \(b)"
    }),
    ("RCNO-26 お題は端末の言語の本文、なければ日本語、なければ topic", {
        let s = summary("2026-11-16T00:00:00Z", "2026-11-23T00:00:00Z", topic: "手動", texts: ["ja": "空", "en": "Sky"])
        let manual = summary("2026-11-16T00:00:00Z", "2026-11-23T00:00:00Z", topic: "手動")
        let r = (s.topic(for: Locale(identifier: "en_US")), s.topic(for: Locale(identifier: "ja_JP")),
                 s.topic(for: Locale(identifier: "fr_FR")), manual.topic(for: Locale(identifier: "en_US")))
        return r == ("Sky", "空", "空", "手動") ? nil : "\(r)"
    }),
    ("RCNO-26 過去の年は12か月を読み、各月のボードを開始順に並べる", {
        let asked = Box<[BoardMonth]>([])
        let model = HistoryCalendarViewModel(groupID: UUID(), now: utc("2026-11-28T00:00:00Z")) { m in
            asked.value.append(m)
            if m.month == 11 { return [summary("2025-11-17T00:00:00Z", "2025-11-24T00:00:00Z"),
                                       summary("2025-11-03T00:00:00Z", "2025-11-10T00:00:00Z")] }
            return []
        }
        await model.showYear(2025)
        guard Set(asked.value).count == 12 else { return "読んだ月 \(asked.value.count)" }
        guard case .loaded(let nov) = model.state(of: BoardMonth(year: 2025, month: 11)), nov.count == 2,
              nov[0].opensAt < nov[1].opensAt else { return "11月が並ばない" }
        guard case .loaded(let jan) = model.state(of: BoardMonth(year: 2025, month: 1)), jan.isEmpty else { return "空の月が空にならない" }
        return nil
    }),
    ("RCNO-26 今年は今月までだけ読み、先の月は開けない。来年へは進めない", {
        let asked = Box<[BoardMonth]>([])
        let model = HistoryCalendarViewModel(groupID: UUID(), now: utc("2026-11-28T00:00:00Z")) { m in asked.value.append(m); return [] }
        await model.reload()
        guard Set(asked.value.map(\.month)) == Set(1...11) else { return "読んだ月 \(asked.value.map(\.month).sorted())" }
        guard model.isFuture(BoardMonth(year: 2026, month: 12)), !model.canGoToNextYear else { return "先の月を開ける" }
        await model.showYear(2027)
        return model.year == 2026 ? nil : "来年へ進んだ"
    }),
    ("RCNO-26 失敗した月は failed になり、その月だけ読み直せる", {
        let fail = Box(true)
        let model = HistoryCalendarViewModel(groupID: UUID(), now: utc("2026-02-10T00:00:00Z")) { m in
            if m.month == 2 && fail.value { throw PhotoPostError.retryable }
            return []
        }
        await model.reload()
        let feb = BoardMonth(year: 2026, month: 2)
        guard model.state(of: feb) == .failed else { return "failed にならない" }
        fail.value = false
        await model.reload(feb)
        return model.state(of: feb) == .loaded([]) ? nil : "読み直せない"
    }),
    ("RCNO-26 取り下げた写真をボードの表示から外す", {
        let board = summary("2026-11-16T00:00:00Z", "2026-11-23T00:00:00Z")
        let place = BoardPlacement(x: 0, y: 0, rotation: 0, scale: 1, layer: 1, zIndex: 1)
        let a = BoardPhoto(id: UUID(), postedBy: UUID(), storagePath: "a", city: nil, width: 1, height: 1, placement: place)
        let b = BoardPhoto(id: UUID(), postedBy: UUID(), storagePath: "b", city: nil, width: 1, height: 1, placement: place)
        let model = PastBoardViewModel(boardID: board.id) { _ in BoardSnapshot(board: board, photos: [a, b], decorations: []) }
        await model.load()
        model.removePhoto(a.id)
        guard case .loaded(let s) = model.state else { return "読めない" }
        return s.photos.map(\.id) == [b.id] ? nil : "残った \(s.photos.count)"
    }),
    ("RCNO-26 一度も動かしていない写真は2列に並べ、動かした写真は保存した位置に置く", {
        let unplaced = BoardPlacement(x: 0, y: 0, rotation: 0, scale: 1, layer: 1, zIndex: 1)
        let placed = BoardPlacement(x: 0.5, y: 0.6, rotation: 10, scale: 1, layer: 1, zIndex: 2)
        guard BoardGeometry.isUnplaced(unplaced), !BoardGeometry.isUnplaced(placed) else { return "判定が違う" }
        let p0 = BoardGeometry.center(of: unplaced, unplacedIndex: 0, boardWidth: 100)
        let p1 = BoardGeometry.center(of: unplaced, unplacedIndex: 1, boardWidth: 100)
        let p2 = BoardGeometry.center(of: unplaced, unplacedIndex: 2, boardWidth: 100)
        guard p0.y == p1.y, p0.x < p1.x, p2.x == p0.x, p2.y > p0.y else { return "並びが違う \(p0) \(p1) \(p2)" }
        let c = BoardGeometry.center(of: placed, unplacedIndex: nil, boardWidth: 100)
        return (c.x, c.y) == (50, 60) ? nil : "位置 \(c)"
    }),
    ("RCNO-26 描く順番はレイヤー、次に z_index", {
        let back = BoardPlacement(x: 0, y: 0, rotation: 0, scale: 1, layer: 0, zIndex: 9)
        let front = BoardPlacement(x: 0, y: 0, rotation: 0, scale: 1, layer: 2, zIndex: 1)
        return BoardGeometry.drawOrder(back, front) && !BoardGeometry.drawOrder(front, back) ? nil : "順番が違う"
    }),
]
