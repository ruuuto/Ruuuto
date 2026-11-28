// requires: BoardFade.swift
// tests: fadeTests
import Foundation

// RCNO-28: 退色の強さと境界

@MainActor let fadeTests: [LogicTest] = [
    ("RCNO-28 開催中（締切なし）と締切の直前は 0", {
        let closed = utc("2026-11-23T00:00:00Z")
        let r = (BoardFade.strength(closedAt: nil, now: closed),
                 BoardFade.strength(closedAt: closed, now: closed.addingTimeInterval(-1)),
                 BoardFade.strength(closedAt: closed, now: closed))
        return r == (0, 0, 0) ? nil : "\(r)"
    }),
    ("RCNO-28 1週間 0.20、1か月 0.41、3か月 0.71", {
        let closed = utc("2026-01-01T00:00:00Z")
        let at = { (days: Double) in BoardFade.strength(closedAt: closed, now: closed.addingTimeInterval(days * 86_400)) }
        let r = [at(7), at(30), at(91)].map { ($0 * 100).rounded() / 100 }
        return r == [0.20, 0.41, 0.71] ? nil : "\(r)"
    }),
    ("RCNO-28 半年ちょうどで 1、それ以後も 1", {
        let closed = utc("2026-01-01T00:00:00Z")
        let r = (BoardFade.strength(closedAt: closed, now: closed.addingTimeInterval(182 * 86_400)),
                 BoardFade.strength(closedAt: closed, now: closed.addingTimeInterval(400 * 86_400)))
        return r == (1, 1) ? nil : "\(r)"
    }),
    ("RCNO-28 強さは時間とともに増え、減らない", {
        let closed = utc("2026-01-01T00:00:00Z")
        var last = -1.0
        for hour in stride(from: 0, through: 200 * 24, by: 7) {
            let s = BoardFade.strength(closedAt: closed, now: closed.addingTimeInterval(Double(hour) * 3600))
            if s < last { return "\(hour)時間で減った" }
            last = s
        }
        return nil
    }),
    ("RCNO-28 強さ 0 は元の色、最大でも彩度は半分程度残る", {
        let none = BoardFade.look(strength: 0), full = BoardFade.look(strength: 1)
        guard none.saturation == 1, none.tint == (1, 1, 1), none.brightness == 0, none.contrast == 1 else { return "0で色が変わる" }
        guard full.saturation >= 0.4, full.contrast >= 0.8, full.tint.blue < full.tint.green else { return "最大の見た目 \(full)" }
        return nil
    }),
]
