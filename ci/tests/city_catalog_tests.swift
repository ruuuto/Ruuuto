// requires: CityCatalog.swift
// tests: cityCatalogTests
import Foundation

// RCNO-29: 同梱した都市の一覧

final class Box<T>: @unchecked Sendable { var value: T; init(_ v: T) { value = v } }

@MainActor let bundledCatalog: CityCatalog? = {
    guard let app = ProcessInfo.processInfo.environment["RUUUTO_APP"],
          let data = FileManager.default.contents(atPath: app + "/ios/Ruuuto/Features/Map/Data/cities.json")
    else { return nil }
    return try? CityCatalog(json: data)
}()

@MainActor let cityCatalogTests: [LogicTest] = [
    ("RCNO-29 同梱の一覧を読める（都市1000件以上、地域700件以上）", {
        guard let c = bundledCatalog else { return "cities.json を読めない" }
        return c.cities.count >= 1000 && c.regions.count >= 700 ? nil : "\(c.cities.count) / \(c.regions.count)"
    }),
    ("RCNO-29 ID は60字以内で重複せず、タイムゾーンはすべて有効", {
        guard let c = bundledCatalog else { return "読めない" }
        let all = c.cities + c.regions
        guard Set(all.map(\.id)).count == all.count else { return "IDの重複" }
        if let long = all.first(where: { $0.id.count > 60 }) { return "長いID \(long.id)" }
        if let bad = all.first(where: { $0.timeZone == nil }) { return "無効なタイムゾーン \(bad.id) \(bad.tz)" }
        return nil
    }),
    ("RCNO-29 IDで引き、端末の言語で名前を選ぶ（表示名が変わってもIDは同じ）", {
        guard let tokyo = bundledCatalog?.city(id: "gn:1850147") else { return "東京がない" }
        let ja = tokyo.name(for: Locale(identifier: "ja_JP")), en = tokyo.name(for: Locale(identifier: "en_US"))
        return (ja, en) == ("東京", "Tokyo") ? nil : "\(ja) / \(en)"
    }),
    ("RCNO-29 英語名・日本語名・小文字・アクセントなしで探せる", {
        guard let c = bundledCatalog else { return "読めない" }
        for (q, id) in [("Tokyo", "gn:1850147"), ("東京", "gn:1850147"), ("vancouver", "gn:6173331"),
                        ("バンクーバー", "gn:6173331"), ("sao paulo", "gn:3448439")] {
            guard c.search(q).first?.id == id else { return "\(q) の先頭が \(c.search(q).first?.id ?? "なし")" }
        }
        return nil
    }),
    ("RCNO-29 国名で探すと地域が見つかる", {
        guard let c = bundledCatalog else { return "読めない" }
        let ids = Set(c.search("アメリカ合衆国", limit: 200).map(\.id))
        return ids.isSuperset(of: ["region:US-W", "region:US-C", "region:US-E"]) ? nil : "地域が見つからない"
    }),
    ("RCNO-29 空の検索では端末の地域の都市を先に返す", {
        guard let c = bundledCatalog else { return "読めない" }
        let r = c.search("", preferredCountry: "JP")
        return r.first?.id == "gn:1850147" && r.allSatisfy({ $0.country == "JP" }) ? nil : "先頭 \(r.first?.ja ?? "")"
    }),
    ("RCNO-29 選んだ都市のIDを投稿の開始に渡し、送れなかった写真にも残す", {
        let server = FakeServer(), store = tempStore()
        server.failUploadTimes = 1
        let sentCity = Box<String??>(nil)
        let poster = server.poster()
        let spy = PhotoPoster(begin: { id, board, city, w, h in sentCity.value = .some(city); return try await poster.begin(id, board, city, w, h) },
                              upload: poster.upload, finish: poster.finish)
        let model = PhotoPostViewModel(boardID: server.beginBoard, poster: spy, pendingStore: store, prepare: { _ in fakePhoto })
        await model.select(Data())
        guard model.canChangeCity else { return "プレビューで都市を変えられない" }
        model.cityID = "gn:1850147"
        _ = await model.submit()
        guard sentCity.value == .some("gn:1850147") else { return "渡した都市 \(String(describing: sentCity.value))" }
        guard !model.canChangeCity else { return "送り始めたあとに都市を変えられる" }
        let restored = PhotoPostViewModel(boardID: server.beginBoard, poster: spy, pendingStore: store, prepare: { _ in fakePhoto })
        return restored.cityID == "gn:1850147" ? nil : "戻した都市 \(restored.cityID ?? "nil")"
    }),
    ("RCNO-29 都市を指定しない投稿では nil を渡す", {
        let server = FakeServer()
        let sentCity = Box<String??>(nil)
        let poster = server.poster()
        let spy = PhotoPoster(begin: { id, board, city, w, h in sentCity.value = .some(city); return try await poster.begin(id, board, city, w, h) },
                              upload: poster.upload, finish: poster.finish)
        let model = PhotoPostViewModel(boardID: server.beginBoard, poster: spy, prepare: { _ in fakePhoto })
        await model.select(Data())
        _ = await model.submit()
        guard case .posted = model.state else { return "投稿できない" }
        return sentCity.value == .some(nil) ? nil : "渡した都市 \(String(describing: sentCity.value))"
    }),
]
