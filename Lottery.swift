import Foundation

let vnZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!

struct Province: Identifiable, Hashable {
    let name: String, slug: String
    let days: [Int]   // 1 = Chủ nhật ... 7 = Thứ bảy
    var id: String { slug }

    static let all: [Province] = [
        ("TP.HCM", "ho-chi-minh-xshcm", [2, 7]), ("Đồng Tháp", "dong-thap-xsdt", [2]), ("Cà Mau", "ca-mau-xscm", [2]),
        ("Bến Tre", "ben-tre-xsbt", [3]), ("Vũng Tàu", "vung-tau-xsvt", [3]), ("Bạc Liêu", "bac-lieu-xsbl", [3]),
        ("Đồng Nai", "dong-nai-xsdn", [4]), ("Cần Thơ", "can-tho-xsct", [4]), ("Sóc Trăng", "soc-trang-xsst", [4]),
        ("Tây Ninh", "tay-ninh-xstn", [5]), ("An Giang", "an-giang-xsag", [5]), ("Bình Thuận", "binh-thuan-xsbth", [5]),
        ("Vĩnh Long", "vinh-long-xsvl", [6]), ("Bình Dương", "binh-duong-xsbd", [6]), ("Trà Vinh", "tra-vinh-xstv", [6]),
        ("Long An", "long-an-xsla", [7]), ("Bình Phước", "binh-phuoc-xsbp", [7]), ("Hậu Giang", "hau-giang-xshg", [7]),
        ("Tiền Giang", "tien-giang-xstg", [1]), ("Kiên Giang", "kien-giang-xskg", [1]), ("Đà Lạt", "lam-dong-xsld", [1])
    ].map { Province(name: $0.0, slug: $0.1, days: $0.2) }

    static var today: Province {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = vnZone
        let d = cal.component(.weekday, from: Date())
        return all.first { $0.days.contains(d) } ?? all[0]
    }

    func nextDraw(after latest: Date?) -> Date {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = vnZone
        var day = cal.startOfDay(for: Date())
        while !days.contains(cal.component(.weekday, from: day)) || day <= (latest ?? .distantPast) {
            day = cal.date(byAdding: .day, value: 1, to: day)!
        }
        return day
    }
}

func vnDate(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "vi_VN"); f.timeZone = vnZone
    f.dateFormat = "EEEE, dd/MM/yyyy"
    return f.string(from: d)
}

struct Draw: Codable, Identifiable {
    let date: Date
    let prizes: [String: [String]]
    var id: Date { date }
    var loto: [String] { prizes.values.flatMap { $0 }.map { String($0.suffix(2)) } }
}

final class RSSParser: NSObject, XMLParserDelegate {
    private var inItem = false, tag = "", desc = "", link = ""
    var draws: [Draw] = []

    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        tag = e
        if e == "item" { inItem = true; desc = ""; link = "" }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) {
        guard inItem else { return }
        if tag == "description" { desc += s } else if tag == "link" { link += s }
    }
    func parser(_ p: XMLParser, foundCDATA data: Data) {
        parser(p, foundCharacters: String(decoding: data, as: UTF8.self))
    }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        tag = ""
        guard e == "item" else { return }
        inItem = false
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = vnZone; f.dateFormat = "d-M-yyyy"
        let raw = link.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "ngay-").last ?? ""
        var prizes: [String: [String]] = [:]
        for line in desc.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count >= 2 else { continue }
            var value = parts[1]
            // Nguồn ghép giải 7 và 8 trên một dòng: "7: 1248: 97"
            if parts.count == 3, parts[0] == "7", value.hasSuffix("8") {
                value = String(value.dropLast()); prizes["8"] = [parts[2]]
            }
            prizes[parts[0]] = value.components(separatedBy: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        let draw = f.date(from: raw).map { Draw(date: $0, prizes: prizes) }
        if let draw, draw.loto.count == 18 { draws.append(draw) }
    }
}

@MainActor final class Store: ObservableObject {
    @Published var data: [String: [Draw]] = [:]
    @Published var message: String?

    func load(_ list: [Province]) async {
        message = nil
        await withTaskGroup(of: Void.self) { group in
            for p in list { group.addTask { await self.load(one: p) } }
        }
    }

    private func load(one p: Province) async {
        let key = "draws." + p.slug
        let cached = UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode([Draw].self, from: $0) } ?? []
        if data[p.slug] == nil { data[p.slug] = cached }
        do {
            let url = URL(string: "https://xskt.com.vn/rss-feed/\(p.slug).rss")!
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
            let (body, _) = try await URLSession.shared.data(for: request)
            let reader = RSSParser()
            let xml = XMLParser(data: body); xml.delegate = reader; xml.parse()
            var byDate: [Date: Draw] = [:]
            for d in cached + reader.draws { byDate[d.date] = d }
            let merged = byDate.values.sorted { $0.date > $1.date }
            UserDefaults.standard.set(try? JSONEncoder().encode(merged), forKey: key)
            data[p.slug] = merged
            if reader.draws.isEmpty { message = "Không đọc được dữ liệu từ nguồn." }
        } catch {
            if !Task.isCancelled { message = "Không tải được. Kiểm tra mạng rồi kéo xuống để thử lại." }
        }
    }
}

struct Stat: Identifiable {
    let num: String, count: Int, gap: Int, score: Double
    var id: String { num }
}

func stats(_ draws: [Draw]) -> [Stat] {
    let sets = draws.prefix(30).map(\.loto)
    return (0..<100).map { i in
        let n = String(format: "%02d", i)
        let count = sets.reduce(0) { $0 + $1.filter { $0 == n }.count }
        let gap = sets.firstIndex { $0.contains(n) } ?? sets.count
        let score = Double(count) / Double(max(sets.count, 1)) + Double(min(gap, 10)) * 0.02
        return Stat(num: n, count: count, gap: gap, score: score)
    }
}

func suggest(_ draws: [Draw]) -> [Stat] {
    Array(stats(draws).sorted { $0.score > $1.score }.prefix(6))
}

/// Thử lại cách chọn số trên các kỳ cũ, chỉ dùng dữ liệu có trước kỳ đó.
func backtest(_ draws: [Draw]) -> (hits: Int, total: Int) {
    var hits = 0, total = 0
    for i in draws.indices where draws.count - i - 1 >= 5 {
        let actual = Set(draws[i].loto)
        let picks = suggest(Array(draws[(i + 1)...]))
        hits += picks.filter { actual.contains($0.num) }.count
        total += picks.count
    }
    return (hits, total)
}

var vnCalendar: Calendar {
    var c = Calendar(identifier: .gregorian); c.timeZone = vnZone
    return c
}

extension Province {
    static func on(_ date: Date) -> [Province] {
        let d = vnCalendar.component(.weekday, from: date)
        return all.filter { $0.days.contains(d) }
    }
}

struct Win: Identifiable {
    let name: String, money: Int
    let id = UUID()
}

/// Cơ cấu vé thường 10.000đ (chưa trừ thuế).
func check(_ ticket: String, _ draw: Draw) -> [Win] {
    let table = [("ĐB", "Giải đặc biệt", 2_000_000_000), ("1", "Giải nhất", 30_000_000), ("2", "Giải nhì", 15_000_000),
                 ("3", "Giải ba", 10_000_000), ("4", "Giải tư", 3_000_000), ("5", "Giải năm", 1_000_000),
                 ("6", "Giải sáu", 400_000), ("7", "Giải bảy", 200_000), ("8", "Giải tám", 100_000)]
    var wins: [Win] = []
    for (key, name, money) in table {
        for n in draw.prizes[key] ?? [] where !n.isEmpty && ticket.hasSuffix(n) {
            wins.append(Win(name: name, money: money))
        }
    }
    if let special = draw.prizes["ĐB"]?.first, special.count == 6, ticket.count == 6 {
        let diff = zip(ticket, special).map { $0 != $1 }
        if diff.filter({ $0 }).count == 1 {
            wins.append(diff[0] ? Win(name: "Giải phụ đặc biệt", money: 50_000_000)
                                : Win(name: "Giải khuyến khích", money: 6_000_000))
        }
    }
    return wins
}
