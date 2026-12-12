import SwiftUI
import VisionKit

struct ScanResult {
    let number: String, date: Date?, province: Province?
}

func plain(_ s: String) -> String {
    s.lowercased().replacingOccurrences(of: "đ", with: "d")
        .folding(options: .diacriticInsensitive, locale: nil)
}

@MainActor func parseTicket(_ items: [RecognizedItem]) -> ScanResult? {
    var number = "", tallest: CGFloat = 0, all = ""
    for case let .text(t) in items {
        all += " " + t.transcript
        let height = hypot(t.bounds.topLeft.x - t.bounds.bottomLeft.x, t.bounds.topLeft.y - t.bounds.bottomLeft.y)
        for line in t.transcript.split(whereSeparator: \.isNewline) {
            let words = line.split(separator: " ").map(String.init) + [String(line.filter { $0 != " " })]
            // Số dự thưởng là dãy 6 chữ số in to nhất trên vé
            for w in words where w.count == 6 && w.allSatisfy(\.isNumber) && height > tallest {
                number = w; tallest = height
            }
        }
    }
    guard !number.isEmpty else { return nil }

    var date: Date?
    if let r = all.range(of: #"\d{1,2}\s?[-/.]\s?\d{1,2}\s?[-/.]\s?20\d{2}"#, options: .regularExpression) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = vnZone; f.dateFormat = "d-M-yyyy"
        date = f.date(from: all[r].split { !$0.isNumber }.joined(separator: "-"))
    }

    let text = plain(all)
    let pool = date.map { Province.on($0) } ?? Province.all
    // TP.HCM xét sau cùng vì địa chỉ nhà in trên vé có thể ghi HCM
    let hcm = "ho-chi-minh-xshcm"
    let province = (pool.filter { $0.slug != hcm } + pool.filter { $0.slug == hcm }).first { p in
        let names = p.slug == hcm ? ["ho chi minh", "hcm"]
            : p.slug == "lam-dong-xsld" ? ["da lat", "lam dong"] : [plain(p.name)]
        return names.contains { text.contains($0) }
    }
    return ScanResult(number: number, date: date, province: province)
}

struct ScannerView: UIViewControllerRepresentable {
    let onFound: (ScanResult) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFound) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.text()], qualityLevel: .accurate,
                                           recognizesMultipleItems: true, isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        if !vc.isScanning { try? vc.startScanning() }
    }

    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) {
        coordinator.task?.cancel()
        vc.stopScanning()
    }

    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onFound: (ScanResult) -> Void
        var latest: [RecognizedItem] = []
        var task: Task<Void, Never>?

        init(_ onFound: @escaping (ScanResult) -> Void) { self.onFound = onFound }

        func dataScanner(_ s: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) { seen(allItems) }
        func dataScanner(_ s: DataScannerViewController, didUpdate updated: [RecognizedItem], allItems: [RecognizedItem]) { seen(allItems) }

        func seen(_ items: [RecognizedItem]) {
            latest = items
            guard task == nil, parseTicket(items) != nil else { return }
            // Chờ 1,5 giây cho camera lấy nét rồi mới chốt
            task = Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled else { return }
                if let result = parseTicket(latest) { onFound(result) } else { task = nil }
            }
        }
    }
}
