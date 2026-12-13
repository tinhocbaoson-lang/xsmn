import SwiftUI
import VisionKit
import AVFoundation

let prizeOrder = ["8", "7", "6", "5", "4", "3", "2", "1", "ĐB"]

@main struct XSMNApp: App {
    var body: some Scene { WindowGroup { RootView().tint(.red)
        .environment(\.locale, Locale(identifier: "vi_VN")) } }
}

func latestDrawDay() -> Date {
    let now = Date()
    let back = vnCalendar.component(.hour, from: now) < 17 ? -1 : 0
    return vnCalendar.startOfDay(for: vnCalendar.date(byAdding: .day, value: back, to: now)!)
}

struct RootView: View {
    @StateObject private var store = Store()
    @State private var date = latestDrawDay()

    var body: some View {
        TabView {
            BoardView(store: store, date: $date)
                .tabItem { Label("Tờ dò", systemImage: "tablecells.fill") }
            CheckView(store: store, date: $date)
                .tabItem { Label("Dò vé", systemImage: "ticket.fill") }
            StatsView(store: store)
                .tabItem { Label("Thống kê", systemImage: "chart.bar.fill") }
        }
        .task(id: vnCalendar.startOfDay(for: date)) { await store.load(Province.on(date)) }
    }
}

var vietCalendar: Calendar {
    var c = vnCalendar
    c.locale = Locale(identifier: "vi_VN"); c.firstWeekday = 2
    return c
}

struct DayPicker: View {
    @Binding var date: Date
    @State private var showing = false

    var body: some View {
        let cal = vietCalendar
        let offset = (cal.component(.weekday, from: date) + 5) % 7
        let monday = cal.date(byAdding: .day, value: -offset, to: cal.startOfDay(for: date))!
        VStack(spacing: 10) {
            HStack {
                Button { move(-7) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 32) }
                Spacer()
                Button { showing = true } label: { Label(vnDate(date), systemImage: "calendar").font(.subheadline.bold()) }
                Spacer()
                Button { move(7) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 32) }
                    .disabled(cal.date(byAdding: .day, value: 7, to: monday)! > Date())
            }
            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { i in
                    let day = cal.date(byAdding: .day, value: i, to: monday)!
                    let on = cal.isDate(day, inSameDayAs: date)
                    Button { date = day } label: {
                        VStack(spacing: 2) {
                            Text(i == 6 ? "CN" : "T\(i + 2)").font(.caption2)
                            Text("\(cal.component(.day, from: day))").font(.body.bold().monospacedDigit())
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(on ? Color.red : Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(on ? Color.white : Color.primary)
                    }
                    .disabled(day > Date()).opacity(day > Date() ? 0.35 : 1)
                }
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showing) {
            NavigationStack {
                DatePicker("Chọn ngày", selection: $date, in: ...Date(), displayedComponents: .date)
                    .datePickerStyle(.graphical).padding()
                    .environment(\.locale, Locale(identifier: "vi_VN"))
                    .environment(\.calendar, vietCalendar)
                    .environment(\.timeZone, vnZone)
                    .navigationTitle("Chọn ngày")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Hôm nay") { date = Date(); showing = false } }
                        ToolbarItem(placement: .confirmationAction) { Button("Xong") { showing = false } }
                    }
            }
            .presentationDetents([.medium, .large])
        }
    }

    func move(_ days: Int) {
        date = min(vietCalendar.date(byAdding: .day, value: days, to: date)!, Date())
    }
}

extension Store {
    func draw(_ p: Province, on date: Date) -> Draw? {
        data[p.slug]?.first { vnCalendar.isDate($0.date, inSameDayAs: date) }
    }
}

struct BoardView: View {
    @ObservedObject var store: Store
    @Binding var date: Date
    @State private var shown = 6
    @State private var tail: Int?

    /// Cắt còn 2 hoặc 3 số cuối và tô nổi các số có đuôi đang lọc
    func mark(_ numbers: [String]) -> AttributedString {
        var out = AttributedString()
        for (i, n) in numbers.enumerated() {
            var part = AttributedString(String(n.suffix(shown)))
            if let t = tail {
                if n.hasSuffix(String(t)) {
                    part.backgroundColor = Color.yellow
                    part.foregroundColor = Color.red
                } else {
                    part.foregroundColor = Color.gray.opacity(0.35)
                }
            }
            if i > 0 { out += AttributedString("\n") }
            out += part
        }
        return out
    }

    var filterBar: some View {
        VStack(spacing: 8) {
            Picker("Hiển thị", selection: $shown) {
                Text("Đầy đủ").tag(6)
                Text("2 số cuối").tag(2)
                Text("3 số cuối").tag(3)
            }
            .pickerStyle(.segmented)
            HStack(spacing: 4) {
                Text("Đuôi").font(.caption.bold())
                ForEach(0..<10, id: \.self) { d in
                    Button { tail = tail == d ? nil : d } label: {
                        Text("\(d)").font(.body.bold())
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background(tail == d ? Color.red : Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(tail == d ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    func cell(_ text: String, _ fill: Color, width: CGFloat? = nil, marked: AttributedString? = nil) -> some View {
        Text(marked ?? AttributedString(text)).multilineTextAlignment(.center)
            .lineLimit(text.components(separatedBy: "\n").count).minimumScaleFactor(0.6)
            .padding(.vertical, 7).padding(.horizontal, 1)
            .frame(minWidth: width, maxWidth: width ?? .infinity, maxHeight: .infinity)
            .background(fill)
            .overlay(Rectangle().stroke(Color.gray.opacity(0.3), lineWidth: 0.5))
    }

    var body: some View {
        let list = Province.on(date)
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    DayPicker(date: $date)
                    filterBar
                    if let m = store.message { Label(m, systemImage: "wifi.exclamationmark").font(.footnote) }
                    Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                        GridRow {
                            cell("G", .red, width: 28).foregroundStyle(.white)
                            ForEach(list) { p in
                                cell(p.name, .red).font(.subheadline.bold()).foregroundStyle(.white)
                            }
                        }
                        ForEach(prizeOrder, id: \.self) { key in
                            let big = key == "ĐB" || key == "8"
                            let shade = key == "ĐB" ? Color.yellow.opacity(0.25) : Color.white
                            GridRow {
                                cell(key, shade, width: 28).font(.caption.bold())
                                ForEach(list) { p in
                                    let numbers = store.draw(p, on: date)?.prizes[key] ?? ["–"]
                                    cell(numbers.joined(separator: "\n"), shade, marked: mark(numbers))
                                        .font(.system(size: key == "8" ? 20 : key == "ĐB" ? 16 : 15, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(big ? Color.red : Color.primary)
                                }
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal, 8).padding(.vertical)
            }
            .background(Color.white)
            .navigationTitle("Xổ số miền Nam")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await store.load(list) }
        }
    }
}

struct CheckView: View {
    @ObservedObject var store: Store
    @Binding var date: Date
    @State private var ticket = ""
    @State private var slug = ""
    @FocusState private var typing: Bool
    @State private var scanning = false
    @State private var unsure = false
    @State private var note = ""

    var body: some View {
        let list = Province.on(date)
        let province = list.first { $0.slug == slug } ?? list[0]
        NavigationStack {
            List {
                Section {
                    Button { openCamera() } label: {
                        Label("Quét vé bằng camera", systemImage: "camera.viewfinder").font(.headline)
                    }
                    if !note.isEmpty { Text(note).font(.footnote) }
                    DayPicker(date: $date)
                    Picker("Đài", selection: Binding(get: { province.slug }, set: { slug = $0 })) {
                        ForEach(list) { Text($0.name).tag($0.slug) }
                    }
                    .pickerStyle(.segmented)
                    TextField("Nhập 6 số", text: $ticket)
                        .keyboardType(.numberPad).focused($typing)
                        .font(.system(size: 36, weight: .bold, design: .monospaced))
                        .multilineTextAlignment(.center)
                        .onChange(of: ticket) { v in
                            ticket = String(v.filter(\.isNumber).prefix(6))
                            if ticket.count == 6 { typing = false }
                        }
                }
                if unsure {
                    Button { unsure = false; note = "" } label: {
                        Label("Đã chọn đúng đài và ngày, dò ngay", systemImage: "checkmark.circle.fill")
                    }
                } else if ticket.count == 6 { result(province) }
            }
            .listStyle(.plain)
            .navigationTitle("Dò vé số")
            .refreshable { await store.load(list) }
            .sheet(isPresented: $scanning) {
                ScannerView(onFound: apply)
                    .ignoresSafeArea()
                    .overlay(alignment: .bottom) {
                        Text("Đưa cả tờ vé vào khung, giữ yên")
                            .padding().background(.thinMaterial, in: Capsule()).padding()
                    }
            }
        }
    }

    @MainActor func openCamera() {
        typing = false
        Task {
            if await AVCaptureDevice.requestAccess(for: .video),
               DataScannerViewController.isSupported, DataScannerViewController.isAvailable {
                scanning = true
            } else {
                note = "Không mở được máy quét. Kiểm tra quyền Camera trong Cài đặt, hoặc máy không hỗ trợ."
            }
        }
    }

    func apply(_ r: ScanResult) {
        scanning = false
        if let d = r.date, d > Date() {
            ticket = ""; unsure = false
            note = "Vé quay \(vnDate(d)), chưa có kết quả."
            return
        }
        var missing: [String] = []
        if let d = r.date { date = d } else { missing.append("ngày") }
        if let p = r.province { slug = p.slug } else { missing.append("đài") }
        ticket = r.number
        unsure = !missing.isEmpty
        note = missing.isEmpty ? "Đã quét. Hãy so lại số, đài, ngày với tờ vé."
            : "Chưa đọc được \(missing.joined(separator: " và ")), hãy chọn tay."
    }

    @ViewBuilder func result(_ province: Province) -> some View {
        if let draw = store.draw(province, on: date) {
            let wins = check(ticket, draw)
            if wins.isEmpty {
                Label("Vé không trúng", systemImage: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
            } else {
                Section("Chúc mừng, vé trúng thưởng") {
                    ForEach(wins) { w in
                        HStack { Label(w.name, systemImage: "trophy.fill"); Spacer(); Text(money(w.money)).bold() }
                    }
                    Text("Tổng: \(money(wins.reduce(0) { $0 + $1.money }))").font(.title2.bold()).foregroundStyle(.red)
                    Text("Theo vé thường 10.000đ, chưa trừ thuế. Hãy đối chiếu với công ty xổ số trước khi lãnh.").font(.footnote)
                }
            }
        } else {
            Label("Chưa có kết quả ngày này", systemImage: "clock")
        }
    }

    func money(_ v: Int) -> String { v.formatted(.number.locale(Locale(identifier: "vi_VN"))) + "đ" }
}

struct Summary {
    let picks: [Stat], hot: [Stat], cold: [Stat]
    let hits: Int, total: Int

    init(_ draws: [Draw]) {
        let all = stats(draws)
        picks = suggest(draws)
        hot = Array(all.sorted { $0.count > $1.count }.prefix(10))
        cold = Array(all.sorted { $0.gap > $1.gap }.prefix(10))
        (hits, total) = backtest(Array(draws.prefix(35)))
    }
}

struct StatsView: View {
    @ObservedObject var store: Store
    @State private var province = Province.today
    @State private var summary: Summary?

    var body: some View {
        let draws = store.data[province.slug] ?? []
        NavigationStack {
            List {
                Picker(selection: $province) {
                    ForEach(Province.all) { Text($0.name).tag($0) }
                } label: { Label("Đài", systemImage: "mappin.circle.fill") }
                if draws.count < 5 {
                    Label("Cần ít nhất 5 kỳ để thống kê", systemImage: "hourglass")
                } else if let s = summary {
                    Section {
                        HStack {
                            ForEach(s.picks) { p in
                                Text(p.num).font(.headline.monospacedDigit()).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                                    .background(Circle().fill(.red))
                            }
                        }
                        Text("Chỉ để tham khảo. Xổ số là ngẫu nhiên: mỗi số luôn có khoảng 16,5% khả năng ra trong một kỳ.").font(.footnote)
                        if s.total > 0 { Text("Thử trên kỳ cũ: trúng \(s.hits)/\(s.total) lượt.").font(.footnote) }
                    } header: {
                        Label("Gợi ý cho \(vnDate(province.nextDraw(after: draws.first?.date)))", systemImage: "sparkles")
                    }
                    ranking("Về nhiều nhất", "flame.fill", s.hot) { "\($0.count) lần" }
                    ranking("Lâu chưa về", "snowflake", s.cold) { "\($0.gap) kỳ" }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Thống kê")
            .refreshable { await store.load([province]) }
        }
        .task(id: province) { await store.load([province]) }
        .task(id: "\(province.slug) \(draws.count) \(draws.first?.date.timeIntervalSince1970 ?? 0)") {
            summary = Summary(draws)
        }
    }

    func ranking(_ title: String, _ icon: String, _ list: [Stat], value: @escaping (Stat) -> String) -> some View {
        Section {
            ForEach(list) { s in
                HStack { Text(s.num).monospacedDigit().bold(); Spacer(); Text(value(s)).foregroundStyle(.secondary) }
            }
        } header: { Label(title, systemImage: icon) }
    }
}
