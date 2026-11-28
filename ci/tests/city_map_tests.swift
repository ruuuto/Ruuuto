// requires: CityMapViewModel.swift
// tests: cityMapTests
import Foundation

// RCNO-31: 都市別マップ

let mapCatalog = CityCatalog(
    cities: [City(id: "gn:1", ja: "東京", en: "Tokyo", country: "JP", lat: 35.7, lng: 139.7, tz: "Asia/Tokyo"),
             City(id: "gn:2", ja: "バンクーバー", en: "Vancouver", country: "CA", lat: 49.3, lng: -123.1, tz: "America/Vancouver")],
    regions: []
)

func cityPhoto(_ name: String) -> CityPhoto {
    CityPhoto(id: UUID(), storagePath: "p/\(name)", postedBy: UUID(), displayName: name, postedAt: Date(), width: 1, height: 1)
}

@MainActor let cityMapTests: [LogicTest] = [
    ("RCNO-31 2都市のピンの数がサーバーの件数と一致する（未設定はサーバーが含めない）", {
        let model = CityMapViewModel(boardID: UUID(), catalog: mapCatalog,
                                     loadCities: { _ in [CityCount(cityID: "gn:1", photoCount: 2), CityCount(cityID: "gn:2", photoCount: 1)] },
                                     loadPhotos: { _, _ in [] })
        await model.reload()
        let r = model.mappedPins.map { "\($0.city?.en ?? "?")=\($0.photoCount)" }
        return r == ["Tokyo=2", "Vancouver=1"] ? nil : "\(r)"
    }),
    ("RCNO-31 一覧にない都市IDは地図に置かず、件数0は出さない", {
        let model = CityMapViewModel(boardID: UUID(), catalog: mapCatalog,
                                     loadCities: { _ in [CityCount(cityID: "東京（旧形式）", photoCount: 1), CityCount(cityID: "gn:2", photoCount: 0)] },
                                     loadPhotos: { _, _ in [] })
        await model.reload()
        return model.mappedPins.isEmpty && model.pins.map(\.cityID) == ["東京（旧形式）"] ? nil : "\(model.pins)"
    }),
    ("RCNO-31 都市を選ぶとその都市の写真を取得する", {
        let asked = Box<[String]>([])
        let model = CityMapViewModel(boardID: UUID(), catalog: mapCatalog,
                                     loadCities: { _ in [CityCount(cityID: "gn:1", photoCount: 1)] },
                                     loadPhotos: { _, city in asked.value.append(city); return [cityPhoto("a")] })
        await model.reload()
        await model.select("gn:1")
        guard asked.value == ["gn:1"], case .loaded(let list) = model.photos, list.count == 1 else { return "\(asked.value) \(model.photos)" }
        return model.selectedPin?.city?.ja == "東京" ? nil : "選んだピンが違う"
    }),
    ("RCNO-31 ボードを切り替えると前のピンと選択を消し、遅れて届いた前の結果は使わない", {
        let boardA = UUID(), boardB = UUID()
        let gate = Box<CheckedContinuation<Void, Never>?>(nil)
        let model = CityMapViewModel(boardID: boardA, catalog: mapCatalog,
                                     loadCities: { board in
                                         if board == boardA { await withCheckedContinuation { gate.value = $0 } ; return [CityCount(cityID: "gn:1", photoCount: 5)] }
                                         return [CityCount(cityID: "gn:2", photoCount: 1)]
                                     },
                                     loadPhotos: { _, _ in [] })
        let slow = Task { await model.reload() }
        for _ in 0..<1000 where gate.value == nil { await Task.yield() }
        guard gate.value != nil else { return "前のボードの読み込みが始まらない" }
        await model.switchBoard(boardB)
        gate.value?.resume()
        await slow.value
        let r = model.mappedPins.map(\.cityID)
        return r == ["gn:2"] && model.selectedCityID == nil ? nil : "前のボードの結果が残った \(r)"
    }),
    ("RCNO-31 取り下げた写真を一覧とピンの数から外し、0件になったらピンも消す", {
        let a = cityPhoto("a"), b = cityPhoto("b")
        let model = CityMapViewModel(boardID: UUID(), catalog: mapCatalog,
                                     loadCities: { _ in [CityCount(cityID: "gn:1", photoCount: 2)] },
                                     loadPhotos: { _, _ in [a, b] })
        await model.reload()
        await model.select("gn:1")
        model.removePhoto(a.id)
        guard model.selectedPin?.photoCount == 1 else { return "件数 \(String(describing: model.selectedPin?.photoCount))" }
        model.removePhoto(b.id)
        return model.pins.isEmpty ? nil : "ピンが残った"
    }),
    ("RCNO-31 読み込みに失敗したら failed になり、読み直せる", {
        let fail = Box(true)
        let model = CityMapViewModel(boardID: UUID(), catalog: mapCatalog,
                                     loadCities: { _ in if fail.value { throw PhotoPostError.retryable }; return [] },
                                     loadPhotos: { _, _ in [] })
        await model.reload()
        guard model.state == .failed else { return "failed にならない" }
        fail.value = false
        await model.reload()
        return model.state == .loaded([]) ? nil : "読み直せない"
    }),
]
