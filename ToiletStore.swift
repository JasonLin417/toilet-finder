import Foundation
import CoreLocation

// MARK: - 資料模型

/// 一間廁所。建檔資料（環境部 / OpenStreetMap）、自己新增、地圖補充共用此型別。
/// source: 0 = 環境部，1 = OpenStreetMap，2 = 地圖補充（Apple 地圖搜尋），3 = 自己新增
/// flags: 1 = 無障礙，2 = 親子，4 = 尿布台，8 = 性別友善（位元旗標）
struct ToiletItem: Identifiable, Hashable {
    let id: String
    let name: String
    let address: String
    let latitude: Double
    let longitude: Double
    let grade: String      // 評鑑等級，可能為空字串
    let category: String   // 類別，例如「交通」「公園」
    let flags: Int
    let source: Int
    let isCustom: Bool
    // 以下四項在建立時算一次存起來（效能）：篩選/列表/圖釘渲染直接取用，
    // 不再每次點選對 1.6 萬筆重跑關鍵字分類與樓層 regex。
    let placeKind: PlaceKind
    let floorLabel: String?
    let displayName: String
    let searchText: String   // 名稱＋地址小寫，搜尋直接比對

    init(id: String, name: String, address: String,
         latitude: Double, longitude: Double,
         grade: String, category: String,
         flags: Int, source: Int, isCustom: Bool) {
        self.id = id
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.grade = grade
        self.category = category
        self.flags = flags
        self.source = source
        self.isCustom = isCustom
        self.placeKind = ToiletItem.classify(name: name, category: category)
        let parsed = ToiletItem.parseFloor(name: name)
        self.floorLabel = parsed.floor
        self.displayName = parsed.display
        self.searchText = (name + " " + address).lowercased()
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var isSupplement: Bool { source == 2 }

    /// 樓層解析（建立時算一次）：從名稱尾端解析，如「XX（1F、2F）」→「1F、2F」、
    /// 「XX（多樓層）」→「多樓層」、「XX1F」→「1F」。無樓層資訊 floor 為 nil。
    /// display 為去掉尾端樓層括號/字樣的顯示名稱（樓層改由 floorLabel 標籤顯示），
    /// 避免長名稱在列表被截斷時把樓層切掉。regex 只編譯一次共用。
    private static let floorRegex = try? NSRegularExpression(
        pattern: "(地下[0-9]+[樓Ff]|[Bb][0-9]+[Ff]?|[0-9]+[Ff]|[0-9]+樓|[一二三四五六七八九十]樓)$")

    private static func parseFloor(name: String) -> (floor: String?, display: String) {
        var floor: String? = nil
        // 尾端括號含樓層：（1F、2F）/（多樓層）/（B1、1F）
        if name.hasSuffix("）"), let open = name.lastIndex(of: "（") {
            let inside = String(name[name.index(after: open)..<name.index(before: name.endIndex)])
            if inside.contains("多樓層") || inside.contains("F") || inside.contains("樓") {
                floor = inside
                let trimmed = String(name[..<open]).trimmingCharacters(in: .whitespaces)
                return (floor, trimmed.count >= 2 ? trimmed : name)
            }
        }
        // 尾端樓層字樣：XX1F / XX地下1樓 / XX二樓
        if let regex = floorRegex,
           let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
           let range = Range(match.range, in: name),
           name.distance(from: name.startIndex, to: range.lowerBound) >= 2 {
            floor = String(name[range])
            let trimmed = String(name[..<range.lowerBound])
                .trimmingCharacters(in: CharacterSet(charactersIn: " -－—_·・"))
            return (floor, trimmed.count >= 2 ? trimmed : name)
        }
        return (nil, name)
    }

    var hasAccessible: Bool { flags & 1 != 0 }
    var hasFamily: Bool { flags & 2 != 0 }
    var hasDiaper: Bool { flags & 4 != 0 }
    var hasGenderFriendly: Bool { flags & 8 != 0 }

    var sourceText: String {
        switch source {
        case 0: return "環境部全國公廁建檔"
        case 1: return "OpenStreetMap"
        case 2: return "地圖補充・未確認有廁所"
        case 3: return "自己新增（只存在這台手機）"
        default: return "未知來源"
        }
    }

    /// 設施標籤（只列有標示的；沒標示不代表沒有）
    var facilityTags: [String] {
        var tags: [String] = []
        if hasAccessible { tags.append("無障礙") }
        if hasFamily { tags.append("親子") }
        if hasDiaper { tags.append("尿布台") }
        if hasGenderFriendly { tags.append("性別友善") }
        return tags
    }

    func distance(from location: CLLocation) -> CLLocationDistance {
        location.distance(from: CLLocation(latitude: latitude, longitude: longitude))
    }

    /// 加油站判定：很多站名不含「加油站」（如「台灣中油-水湳站」），
    /// 認油公司關鍵字；台塑/福懋/速邁樂/北基/久井/統一精工需同時有「站」
    /// 才算，避免辦公大樓、活動中心誤判。圖釘、列表、詳情、篩選共用。
    private static func isGasStation(name: String) -> Bool {
        let office = ["大樓", "總公司", "辦公大樓", "煉油廠", "油庫"]
        if office.contains(where: { name.contains($0) }) && !name.contains("加油站") {
            return false
        }
        let brands = ["加油站", "加油", "中油", "台亞", "台塑石油",
                      "山隆", "全國加油", "西歐"]
        if brands.contains(where: { name.contains($0) }) { return true }
        let stationBrands = ["台塑", "福懋", "速邁樂", "北基國際", "久井", "統一精工"]
        return name.contains("站")
            && stationBrands.contains(where: { name.contains($0) })
    }

    /// 宮廟判定：官方類別為宗教禮儀場所且名稱含宮/廟/寺/壇/祠/巖/道觀，
    /// 或名稱以這些字結尾（含「宮公」「廟旁」「宮停車場」等）。
    /// 清真寺、教會、天主堂、基督教場所不判宮廟；「景觀」結尾不算。
    private static func isTemple(name: String, category: String) -> Bool {
        let excluded = ["清真", "教會", "天主堂", "基督", "浸信", "禮拜堂"]
        if excluded.contains(where: { name.contains($0) }) { return false }
        let chars: [Character] = ["宮", "廟", "寺", "壇", "祠", "巖", "巌"]
        if category == "宗教禮儀場所"
            && (chars.contains(where: { name.contains($0) }) || name.contains("道觀")) {
            return true
        }
        var base = name
        if base.hasSuffix("）"), let open = base.lastIndex(of: "（") {
            base = String(base[..<open])
        }
        if let regex = floorRegex,
           let match = regex.firstMatch(in: base, range: NSRange(base.startIndex..., in: base)),
           let range = Range(match.range, in: base) {
            base = String(base[..<range.lowerBound])
        }
        if base.hasSuffix("景觀") { return false }
        if base.hasSuffix("道觀") { return true }
        for suffix in ["活動中心", "停車場", "廣場", "公", "旁"] where base.hasSuffix(suffix) {
            base = String(base.dropLast(suffix.count))
            break
        }
        guard let last = base.last else { return false }
        return chars.contains(last)
    }

    /// 醫院判定：只看名稱（地址含醫院路不算），藥局不算；
    /// 「醫院站」等車站名由 placeKind 先判車站交通，不會進到這裡。
    private static func isHospital(name: String) -> Bool {
        ["醫院", "診所", "醫療中心", "醫學中心", "榮總"]
            .contains(where: { name.contains($0) })
    }

    /// 圖示分類判定（建立時算一次存入 placeKind）：沿用篩選判定規則（名稱關鍵字＋官方類別），網頁版規則一致。
    private static func classify(name: String, category: String) -> PlaceKind {
        let lowered = name.lowercased()
        let convenience = ["統一超商", "7-11", "7-eleven", "全家", "萊爾富",
                           "ok便利", "ok超商", "便利商店"]
        if convenience.contains(where: { lowered.contains($0) }) {
            return .convenience
        }
        if isGasStation(name: name) { return .gasStation }
        if isTemple(name: name, category: category) { return .temple }
        if category == "交通"
            || ["車站", "捷運", "高鐵", "火車站"].contains(where: { name.contains($0) }) {
            return .transit
        }
        if isHospital(name: name) { return .hospital }
        if category == "公園" || name.contains("公園") { return .park }
        let mall = ["百貨", "商場", "購物中心", "購物廣場", "購物城", "賣場",
                    "量販", "家樂福", "全聯", "大潤發", "愛買", "好市多",
                    "outlet", "超市", "市場", "夜市", "新光三越", "sogo",
                    "夢時代", "漢神", "巨城", "誠品", "義大世界", "華泰名品",
                    "麗寶", "京站", "微風", "統一時代", "大遠百", "mall"]
        if mall.contains(where: { lowered.contains($0) }) { return .mall }
        let government = ["政府", "公所", "戶政", "地政", "警察局", "派出所",
                          "消防局", "消防隊", "衛生所", "稅務", "監理站",
                          "法院", "郵局", "圖書館", "里辦公室", "活動中心"]
        if category == "民眾洽公場所"
            || government.contains(where: { name.contains($0) }) {
            return .government
        }
        return .other
    }
}

/// 地圖圖釘與列表小圖示的分類（只分主要幾類，其餘為一般廁所）
enum PlaceKind: CaseIterable, Hashable {
    case convenience  // 超商
    case gasStation   // 加油站
    case park         // 公園
    case transit      // 車站交通
    case mall         // 商場百貨
    case government   // 公家機關／洽公場所
    case temple       // 宮廟
    case hospital     // 醫院
    case other        // 其他（一般廁所）

    var label: String {
        switch self {
        case .convenience: return "超商"
        case .gasStation: return "加油站"
        case .park: return "公園"
        case .transit: return "車站交通"
        case .mall: return "商場百貨"
        case .government: return "公家機關"
        case .temple: return "宮廟"
        case .hospital: return "醫院"
        case .other: return "其他"
        }
    }

    /// SF Symbols（皆為 iOS 16 可用符號）
    var symbolName: String {
        switch self {
        case .convenience: return "storefront.fill"
        case .gasStation: return "fuelpump.fill"
        case .park: return "tree.fill"
        case .transit: return "tram.fill"
        case .mall: return "bag.fill"
        case .government: return "building.columns.fill"
        case .temple: return "building.columns.fill" // 實際顯示用自繪廟宇圖示，見 TempleIconShape
        case .hospital: return "cross.fill"
        case .other: return "toilet.fill"
        }
    }
}

/// 一筆查詢結果（廁所＋距離），供列表與地圖使用
struct ToiletResult: Identifiable {
    let item: ToiletItem
    let distance: CLLocationDistance
    var id: String { item.id }
}

// MARK: - 篩選

enum ToiletFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case accessible = "無障礙"
    case family = "親子尿布台"
    case topGrade = "特優 優等"
    case convenience = "超商"
    case gasStation = "加油站"
    case transit = "車站交通"
    case park = "公園"
    case mall = "商場百貨"
    case government = "公家機關"
    case temple = "宮廟"
    case hospital = "醫院"
    case other = "其他"
    case favorites = "收藏"

    var id: String { rawValue }

    /// 分類篩選對應的圖釘分類；判定與圖釘 placeKind 完全同一套，
    /// 圖釘有什麼分類，上排選項就有什麼，篩出來只剩同圖示的圖釘。
    var placeKind: PlaceKind? {
        switch self {
        case .convenience: return .convenience
        case .gasStation: return .gasStation
        case .park: return .park
        case .transit: return .transit
        case .mall: return .mall
        case .government: return .government
        case .temple: return .temple
        case .hospital: return .hospital
        case .other: return .other
        case .all, .accessible, .family, .topGrade, .favorites: return nil
        }
    }

    func matches(_ item: ToiletItem, favorites: Set<String>) -> Bool {
        if let kind = placeKind {
            return item.placeKind == kind
        }
        switch self {
        case .all:
            return true
        case .accessible:
            return item.hasAccessible
        case .family:
            return item.hasFamily || item.hasDiaper
        case .topGrade:
            return item.grade.contains("特優") || item.grade.contains("優等")
        case .favorites:
            return favorites.contains(item.id)
        case .convenience, .gasStation, .park, .transit,
             .mall, .government, .temple, .hospital, .other:
            return false // 已由上方 placeKind 判定處理
        }
    }
}

// MARK: - 距離格式

enum DistanceFormatter {
    static func text(meters: CLLocationDistance) -> String {
        if meters < 1000 {
            return "\(Int(meters.rounded())) m"
        }
        return String(format: "%.1f km", meters / 1000.0)
    }
}

// MARK: - 本機儲存格式（自己新增）

private struct CustomToiletRecord: Codable {
    var id: String
    var name: String
    var latitude: Double
    var longitude: Double
}

// MARK: - Store

final class ToiletStore: ObservableObject {
    @Published private(set) var toilets: [ToiletItem] = [] { didSet { poolVersion += 1 } }
    @Published private(set) var customToilets: [ToiletItem] = [] { didSet { poolVersion += 1 } }
    @Published private(set) var favorites: Set<String> = [] { didSet { favoritesVersion += 1 } }
    @Published private(set) var dataVersion: String = ""
    @Published private(set) var dataGenerated: String = ""
    @Published private(set) var dataSources: [String] = []
    @Published private(set) var loadError: String?

    @Published var supplementEnabled: Bool = false {
        didSet {
            if !supplementEnabled {
                supplementResults = []
            }
        }
    }
    @Published private(set) var supplementResults: [ToiletItem] = [] { didSet { poolVersion += 1 } }
    @Published private(set) var isSearchingSupplement: Bool = false

    init() {
        loadBundledData()
        loadCustomToilets()
        loadFavorites()
    }

    // MARK: 載入 bundle 內 toilets.json
    // 格式：{"version":..., "generated":..., "sources":[...], "count":N,
    //        "toilets":[[name,address,lat,lng,grade,category,flags,source],...]}
    // 約 1.7 萬筆，用 JSONSerialization 逐列解析，避免大量 Codable tuple 開銷。

    private func loadBundledData() {
        guard let url = Bundle.main.url(forResource: "toilets", withExtension: "json") else {
            loadError = "找不到 toilets.json"
            return
        }
        do {
            let data = try Data(contentsOf: url)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                loadError = "toilets.json 格式錯誤"
                return
            }
            dataVersion = root["version"] as? String ?? ""
            dataGenerated = root["generated"] as? String ?? ""
            dataSources = root["sources"] as? [String] ?? []

            let rows = root["toilets"] as? [[Any]] ?? []
            var parsed: [ToiletItem] = []
            parsed.reserveCapacity(rows.count)
            for row in rows {
                guard row.count >= 8,
                      let name = row[0] as? String,
                      let lat = (row[2] as? NSNumber)?.doubleValue,
                      let lng = (row[3] as? NSNumber)?.doubleValue
                else { continue }
                let address = row[1] as? String ?? ""
                let grade = row[4] as? String ?? ""
                let category = row[5] as? String ?? ""
                let flags = (row[6] as? NSNumber)?.intValue ?? 0
                let source = (row[7] as? NSNumber)?.intValue ?? 0
                // id 用名稱＋座標（5 位小數），資料更新重排後收藏仍對得起來
                let id = "d-\(name)-\(String(format: "%.5f", lat))-\(String(format: "%.5f", lng))"
                parsed.append(ToiletItem(
                    id: id, name: name, address: address,
                    latitude: lat, longitude: lng,
                    grade: grade, category: category,
                    flags: flags, source: source, isCustom: false
                ))
            }
            toilets = parsed
        } catch {
            loadError = "讀取 toilets.json 失敗：\(error.localizedDescription)"
        }
    }

    // MARK: 查詢（篩選＋搜尋＋距離排序，皆加快取）
    //
    // 效能：距離＋排序只在位置移動 ≥50m 或資料池變動時重算一次；
    // 切換篩選/搜尋只對已排序清單過濾（分類已預算，單純比對），
    // 同一組條件重複呼叫（SwiftUI body 重算）直接回傳快取。

    private var poolVersion = 0
    private var favoritesVersion = 0
    private var sortedVersion = 0
    private var sortedCache: [ToiletResult] = []
    private var sortedCacheCenter: CLLocationCoordinate2D?
    private var sortedCacheKey = ""
    private var resultsCache: [ToiletResult] = []
    private var resultsCacheKey = ""

    /// 回傳依距離排序的結果。includeSupplement 為 true 時併入地圖補充結果。
    func results(filter: ToiletFilter,
                 query: String,
                 near center: CLLocationCoordinate2D,
                 includeSupplement: Bool) -> [ToiletResult] {
        let sorted = sortedPool(near: center, includeSupplement: includeSupplement)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = "\(filter.rawValue)|\(trimmed.lowercased())|\(sortedVersion)|\(favoritesVersion)"
        if key == resultsCacheKey { return resultsCache }

        let q = trimmed.lowercased()
        let filtered = sorted.filter { entry in
            guard filter.matches(entry.item, favorites: favorites) else { return false }
            return q.isEmpty || entry.item.searchText.contains(q)
        }
        resultsCache = filtered
        resultsCacheKey = key
        return filtered
    }

    /// 全資料池依距離排序（快取）：位置移動小於 50m 沿用上次排序，
    /// 距離誤差小於定位本身的更新間隔（distanceFilter 50m）。
    private func sortedPool(near center: CLLocationCoordinate2D,
                            includeSupplement: Bool) -> [ToiletResult] {
        let key = "\(poolVersion)|\(includeSupplement)"
        if key == sortedCacheKey, let cached = sortedCacheCenter,
           approxMeters(cached, center) < 50 {
            return sortedCache
        }
        let centerLocation = CLLocation(latitude: center.latitude, longitude: center.longitude)
        var pool = toilets + customToilets
        if includeSupplement {
            pool += supplementResults
        }
        let sorted = pool
            .map { ToiletResult(item: $0, distance: $0.distance(from: centerLocation)) }
            .sorted { $0.distance < $1.distance }
        sortedCache = sorted
        sortedCacheCenter = center
        sortedCacheKey = key
        sortedVersion += 1
        return sorted
    }

    private func approxMeters(_ a: CLLocationCoordinate2D,
                              _ b: CLLocationCoordinate2D) -> Double {
        let latMeters = (a.latitude - b.latitude) * 111_320.0
        let lngMeters = (a.longitude - b.longitude) * 111_320.0
            * cos(a.latitude * Double.pi / 180.0)
        return sqrt(latMeters * latMeters + lngMeters * lngMeters)
    }

    // MARK: 地圖補充搜尋

    func refreshSupplement(near center: CLLocationCoordinate2D) {
        guard supplementEnabled, !isSearchingSupplement else { return }
        isSearchingSupplement = true
        MapSearchSupplement.search(near: center) { [weak self] items in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isSearchingSupplement = false
                if self.supplementEnabled {
                    self.supplementResults = self.dedupedSupplement(items)
                }
            }
        }
    }

    /// 地圖補充去重：同一地點只顯示一個。
    /// 與既有地點（官方/OSM/自建）40m 內一律濾掉，80m 內名稱相似也濾掉；
    /// 補充結果彼此之間套用同一規則，先到先留。
    private func dedupedSupplement(_ items: [ToiletItem]) -> [ToiletItem] {
        let existing = toilets + customToilets
        var kept: [ToiletItem] = []
        for item in items {
            if existing.contains(where: { isDuplicate(item, $0) }) { continue }
            if kept.contains(where: { isDuplicate(item, $0) }) { continue }
            kept.append(item)
        }
        return kept
    }

    private func isDuplicate(_ a: ToiletItem, _ b: ToiletItem) -> Bool {
        // 80m 約緯度 0.00072 度，先快速排除遠處地點避免大量距離計算
        if abs(a.latitude - b.latitude) > 0.001 { return false }
        if abs(a.longitude - b.longitude) > 0.001 { return false }
        let meters = approxDistanceMeters(a, b)
        if meters <= 40 { return true }
        if meters <= 80 && namesSimilar(a.name, b.name) { return true }
        return false
    }

    private func approxDistanceMeters(_ a: ToiletItem, _ b: ToiletItem) -> Double {
        let latMeters = (a.latitude - b.latitude) * 111_320.0
        let lngMeters = (a.longitude - b.longitude) * 111_320.0
            * cos(a.latitude * Double.pi / 180.0)
        return sqrt(latMeters * latMeters + lngMeters * lngMeters)
    }

    private func namesSimilar(_ x: String, _ y: String) -> Bool {
        let a = normalizedName(x)
        let b = normalizedName(y)
        if a.isEmpty || b.isEmpty { return false }
        if a == b { return true }
        if min(a.count, b.count) >= 3 && (a.contains(b) || b.contains(a)) {
            return true
        }
        return false
    }

    private func normalizedName(_ name: String) -> String {
        let lowered = name.lowercased()
        let scalars = lowered.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0)
        }
        return String(String.UnicodeScalarView(scalars))
    }

    // MARK: 收藏（本機 Documents/favorites.json）

    func isFavorite(_ item: ToiletItem) -> Bool {
        favorites.contains(item.id)
    }

    func toggleFavorite(_ item: ToiletItem) {
        if favorites.contains(item.id) {
            favorites.remove(item.id)
        } else {
            favorites.insert(item.id)
        }
        saveFavorites()
    }

    private var favoritesURL: URL {
        documentsDirectory.appendingPathComponent("favorites.json")
    }

    private func loadFavorites() {
        guard let data = try? Data(contentsOf: favoritesURL),
              let ids = try? JSONDecoder().decode([String].self, from: data)
        else { return }
        favorites = Set(ids)
    }

    private func saveFavorites() {
        if let data = try? JSONEncoder().encode(Array(favorites)) {
            try? data.write(to: favoritesURL, options: .atomic)
        }
    }

    // MARK: 自己新增（本機 Documents/custom_toilets.json）

    func addCustom(name: String, coordinate: CLLocationCoordinate2D) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = trimmed.isEmpty ? "我新增的廁所" : trimmed
        let record = CustomToiletRecord(
            id: "custom-\(UUID().uuidString)",
            name: displayName,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
        customToilets.append(makeItem(from: record))
        saveCustomToilets()
    }

    func deleteCustom(_ item: ToiletItem) {
        customToilets.removeAll { $0.id == item.id }
        favorites.remove(item.id)
        saveCustomToilets()
        saveFavorites()
    }

    private var customURL: URL {
        documentsDirectory.appendingPathComponent("custom_toilets.json")
    }

    private var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private func makeItem(from record: CustomToiletRecord) -> ToiletItem {
        ToiletItem(
            id: record.id, name: record.name, address: "",
            latitude: record.latitude, longitude: record.longitude,
            grade: "", category: "自己新增", flags: 0, source: 3, isCustom: true
        )
    }

    private func loadCustomToilets() {
        guard let data = try? Data(contentsOf: customURL),
              let records = try? JSONDecoder().decode([CustomToiletRecord].self, from: data)
        else { return }
        customToilets = records.map { makeItem(from: $0) }
    }

    private func saveCustomToilets() {
        let records = customToilets.map {
            CustomToiletRecord(id: $0.id, name: $0.name,
                               latitude: $0.latitude, longitude: $0.longitude)
        }
        if let data = try? JSONEncoder().encode(records) {
            try? data.write(to: customURL, options: .atomic)
        }
    }
}
