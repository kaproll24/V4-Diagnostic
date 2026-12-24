import SwiftUI
import UniformTypeIdentifiers
import UIKit

enum ScanCategory: String, CaseIterable, Identifiable, Hashable {
    case cache = "Önbellek"
    case temporary = "Geçici dosyalar"
    case logs = "Günlük dosyaları"
    case other = "Diğer seçilen klasörler"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .cache: return "shippingbox"
        case .temporary: return "clock"
        case .logs: return "doc.text"
        case .other: return "folder"
        }
    }
}

struct ScanTarget: Identifiable {
    let id = UUID()
    let appName: String
    let category: ScanCategory
    let url: URL
    let requiresScopedAccess: Bool
    var enabled = true
}

struct ScanCounts {
    var directories = 0
    var files = 0
    var bytes: Int64 = 0
    var linksSkipped = 0
    var otherSkipped = 0
    var errors = 0
    var examined = 0
    var limited = false

    mutating func add(_ other: ScanCounts) {
        directories += other.directories
        files += other.files
        let (sum, overflow) = bytes.addingReportingOverflow(other.bytes)
        bytes = overflow ? Int64.max : sum
        linksSkipped += other.linksSkipped
        otherSkipped += other.otherSkipped
        errors += other.errors
        examined += other.examined
        limited = limited || other.limited
    }

    var complete: Bool { errors == 0 && !limited }
}

struct TargetResult: Identifiable {
    let id = UUID()
    let appName: String
    let category: ScanCategory
    let folderName: String
    let counts: ScanCounts
    let issues: [String]
}

struct AppSummary: Identifiable {
    var id: String { appName }
    let appName: String
    let counts: ScanCounts
}

struct ScanResult {
    let report: String
    let logURL: URL?
    let targets: [TargetResult]
    let total: ScanCounts
    let timestamp: String

    var groups: [AppSummary] {
        var groups: [String: ScanCounts] = [:]
        for item in targets {
            groups[item.appName, default: ScanCounts()].add(item.counts)
        }
        return groups.keys.sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }.map { AppSummary(appName: $0, counts: groups[$0] ?? ScanCounts()) }
    }
}

enum Diagnostic {
    static let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
    static let limit = 100_000

    static func timestamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "tr_TR")
        formatter.timeZone = .current
        formatter.dateFormat = "dd.MM.yyyy HH:mm:ss ZZZZ"
        return formatter.string(from: date)
    }

    static func describe(_ error: Error) -> String {
        let e = error as NSError
        return "\(e.domain) / \(e.code): \(e.localizedDescription)"
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let b = Double(bytes)
        let units = ["B", "KiB", "MiB", "GiB", "TiB"]
        var value = b
        var index = 0
        while value >= 1024 && index < units.count - 1 {
            value /= 1024
            index += 1
        }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "tr_TR")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = index == 0 ? 0 : 2
        formatter.minimumFractionDigits = 0
        return (formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)) + " " + units[index]
    }

    static func save(_ report: String, targets: [TargetResult], total: ScanCounts, timestamp: String) -> ScanResult {
        do {
            let dir = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let url = dir.appendingPathComponent("V4.1-\(stamp)-\(UUID().uuidString.prefix(8)).txt")
            try report.write(to: url, atomically: false, encoding: .utf8)
            return ScanResult(report: report, logURL: url, targets: targets, total: total, timestamp: timestamp)
        } catch {
            return ScanResult(report: report + "\nRapor kaydedilemedi: " + describe(error), logURL: nil, targets: targets, total: total, timestamp: timestamp)
        }
    }

    static func ownTargets() -> [ScanTarget] {
        let fm = FileManager.default
        var result = [ScanTarget]()
        if let cache = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
            result.append(ScanTarget(appName: "V4 Tanılama", category: .cache, url: cache, requiresScopedAccess: false))
        }
        result.append(ScanTarget(appName: "V4 Tanılama", category: .temporary, url: fm.temporaryDirectory, requiresScopedAccess: false))
        return result
    }

    static func scanTarget(_ target: ScanTarget) -> TargetResult {
        if target.requiresScopedAccess {
            guard target.url.startAccessingSecurityScopedResource() else {
                var counts = ScanCounts()
                counts.errors = 1
                return TargetResult(appName: target.appName, category: target.category, folderName: target.url.lastPathComponent, counts: counts, issues: ["Klasör erişimi iOS tarafından verilmedi. Bu API hata kodu bildirmedi."])
            }
            defer { target.url.stopAccessingSecurityScopedResource() }
            return walk(target)
        }
        return walk(target)
    }

    private static func walk(_ target: ScanTarget) -> TargetResult {
        let fm = FileManager.default
        var count = ScanCounts()
        var errorLines = [String]()
        var stack: [(URL, String)] = [(target.url, ".")]
        while let (url, relative) = stack.popLast() {
            if count.examined >= limit {
                count.limited = true
                break
            }
            count.examined += 1
            do {
                let values = try url.resourceValues(forKeys: keys)
                if values.isSymbolicLink == true {
                    count.linksSkipped += 1
                } else if values.isDirectory == true {
                    let children = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: [])
                    count.directories += 1
                    for child in children {
                        let rel = relative == "." ? child.lastPathComponent : relative + "/" + child.lastPathComponent
                        stack.append((child, rel))
                    }
                } else if values.isRegularFile == true {
                    guard let size = values.fileSize, size >= 0 else {
                        count.errors += 1
                        if errorLines.count < 500 { errorLines.append("Boyut okunamadı: " + relative) }
                        continue
                    }
                    count.files += 1
                    let (sum, overflow) = count.bytes.addingReportingOverflow(Int64(size))
                    count.bytes = overflow ? Int64.max : sum
                } else {
                    count.otherSkipped += 1
                }
            } catch {
                count.errors += 1
                if errorLines.count < 500 { errorLines.append("\(relative): \(describe(error))") }
            }
        }
        return TargetResult(appName: target.appName, category: target.category, folderName: target.url.lastPathComponent, counts: count, issues: errorLines)
    }

    static func scan(_ roots: [ScanTarget]) -> ScanResult {
        let started = timestamp()
        var total = ScanCounts()
        var targets = [TargetResult]()
        var sections = ["""
        V4.1 Tanılama — SALT OKUNUR
        Başlangıç: \(started)
        iOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        Kapsam: Kendi uygulama alanı ve Dosyalar'da kullanıcı tarafından seçilen klasörler
        Silinen dosya: 0 (silme işlevi yok)
        """]
        for target in roots {
            let item = scanTarget(target)
            let count = item.counts
            total.add(count)
            targets.append(item)
            sections.append("""

            === \(item.appName) / \(item.category.rawValue) ===
            Klasör: \(item.folderName)
            Durum: \(count.complete ? "Tarama tamamlandı" : "Eksik tarama")
            Okunan klasör: \(count.directories)
            Okunan dosya: \(count.files)
            Mantıksal boyut: \(count.bytes) B (\(formatBytes(count.bytes)))
            Erişim/okuma hatası: \(count.errors)
            Atlanan sembolik bağlantı: \(count.linksSkipped)
            Atlanan diğer öğe: \(count.otherSkipped)
            Sınır nedeniyle yarım kaldı: \(count.limited ? "Evet" : "Hayır")
            """ + (item.issues.isEmpty ? "" : "\nHatalar:\n" + item.issues.joined(separator: "\n")) +
            (count.errors > item.issues.count ? "\nYalnızca ilk \(item.issues.count) hata ayrıntısı yazıldı." : ""))
        }

        var perApp: [String: ScanCounts] = [:]
        for item in targets { perApp[item.appName, default: ScanCounts()].add(item.counts) }
        sections.append("\n=== UYGULAMA BAZINDA ===")
        for name in perApp.keys.sorted() {
            guard let count = perApp[name] else { continue }
            sections.append("\(name): \(count.files) dosya, \(count.bytes) B (\(formatBytes(count.bytes))), \(count.errors) hata, \(count.complete ? "tamamlandı" : "eksik")")
        }

        sections.append("""

        === TOPLAM ===
        Durum: \(total.complete ? "Tamamlandı (yalnızca seçili kapsam)" : "Eksik — gerçek toplam daha yüksek olabilir")
        Okunan klasör: \(total.directories)
        Okunan dosya: \(total.files)
        Mantıksal dosya boyutu: \(total.bytes) B (\(formatBytes(total.bytes)))
        Erişim/okuma hatası: \(total.errors)
        Silinen dosya: 0
        Bitiş: \(timestamp())

        Not: Uygulama adları ve seçili klasör kategorileri kullanıcı tarafından belirlenir.
        Bu boyut garanti edilen boşaltılabilir alan değildir.
        Diğer uygulamaların korumalı özel alanları taranmadı.
        """)
        return save(sections.joined(separator: "\n"), targets: targets, total: total, timestamp: started)
    }
}

struct DiskStats {
    let total: Int64
    let free: Int64
    var used: Int64 { max(0, total - free) }
    var fraction: Double { total > 0 ? min(1, max(0, Double(used) / Double(total))) : 0 }

    static func read() -> DiskStats? {
        guard let info = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
              let total = (info[.systemSize] as? NSNumber)?.int64Value,
              let free = (info[.systemFreeSize] as? NSNumber)?.int64Value,
              total > 0, free >= 0 else { return nil }
        return DiskStats(total: total, free: free)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct AddFolderView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var category: ScanCategory
    @State private var picking = false
    @State private var errorMessage = ""
    let onAdd: (ScanTarget) -> String?

    init(category: ScanCategory = .cache, onAdd: @escaping (ScanTarget) -> String?) {
        _category = State(initialValue: category)
        self.onAdd = onAdd
    }

    private var cleanName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationView {
            Form {
                Section("Uygulama bilgisi") {
                    TextField("Örn. Safari (dışa aktarılan)", text: $name)
                    Picker("Kategori", selection: $category) {
                        ForEach(ScanCategory.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                }
                Section {
                    Button {
                        errorMessage = ""
                        picking = true
                    } label: {
                        Label("Dosyalar'dan klasör seç", systemImage: "folder.badge.plus")
                    }
                    .disabled(cleanName.isEmpty)
                    if !errorMessage.isEmpty {
                        Text(errorMessage).font(.footnote).foregroundColor(.red)
                    }
                } footer: {
                    Text("Uygulama adını kendin gir. Sadece iOS'un Dosyalar seçicisinde erişim verdiği klasörler taranır; özel uygulama alanları açılmaz.")
                }
            }
            .navigationTitle("Klasör ekle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                let target = ScanTarget(appName: cleanName, category: category, url: url, requiresScopedAccess: true)
                if let issue = onAdd(target) {
                    errorMessage = issue
                } else {
                    dismiss()
                }
            case .failure(let error):
                errorMessage = Diagnostic.describe(error)
            }
        }
    }
}

struct MainView: View {
    @State private var selectedCategories: Set<ScanCategory> = [.cache, .temporary]
    @State private var scanOwn = true
    @State private var folders: [ScanTarget] = []
    @State private var running = false
    @State private var adding = false
    @State private var sharing = false
    @State private var showingReport = false
    @State private var lastResult: ScanResult?
    @State private var disk = DiskStats.read()
    @State private var status = "Henüz tarama yapılmadı."

    private var activeTargets: [ScanTarget] {
        let own = scanOwn ? Diagnostic.ownTargets() : []
        return (own + folders).filter { $0.enabled && selectedCategories.contains($0.category) }
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center) {
                            Image(systemName: "internaldrive.fill")
                                .font(.title2)
                                .foregroundColor(.blue)
                            Text("Depolama").font(.headline)
                            Spacer()
                            if let info = disk {
                                Text(String(format: "%.1f%%", info.fraction * 100))
                                    .font(.subheadline.monospacedDigit())
                            }
                        }
                        if let info = disk {
                            ProgressView(value: info.fraction)
                                .tint(.blue)
                            HStack {
                                Text(Diagnostic.formatBytes(info.used) + " / " + Diagnostic.formatBytes(info.total))
                                Spacer()
                            }
                            .font(.footnote).foregroundColor(.secondary)
                            Text("Boş: " + Diagnostic.formatBytes(info.free))
                                .font(.caption).foregroundColor(.secondary)
                        } else {
                            Text("Depolama bilgisi okunamadı.").font(.footnote)
                        }
                    }
                    .padding(.vertical, 6)
                } footer: {
                    Text("Veri biriminin dosya sistemi ölçümü; iOS Depolama ekranıyla farklılık gösterebilir.")
                }

                Section("Tarama kategorileri") {
                    ForEach(ScanCategory.allCases) { category in
                        Toggle(isOn: Binding(
                            get: { selectedCategories.contains(category) },
                            set: { value in
                                if value { selectedCategories.insert(category) }
                                else { selectedCategories.remove(category) }
                            }
                        )) {
                            Label(category.rawValue, systemImage: category.icon)
                        }
                    }
                    Toggle("V4'ün kendi önbelleği ve tmp", isOn: $scanOwn)
                }
                .disabled(running)

                Section {
                    if folders.isEmpty {
                        Text("Henüz uygulama klasörü eklenmedi.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(folders) { folder in
                            Toggle(isOn: Binding(
                                get: { folders.first(where: { $0.id == folder.id })?.enabled ?? false },
                                set: { enabled in
                                    if let index = folders.firstIndex(where: { $0.id == folder.id }) {
                                        folders[index].enabled = enabled
                                    }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(folder.appName).font(.subheadline.weight(.medium))
                                    Text(folder.category.rawValue + " · " + folder.url.lastPathComponent)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button {
                                    let id = folder.id
                                    folders.removeAll { $0.id == id }
                                } label: {
                                    Label("Listeden çıkar", systemImage: "minus.circle")
                                }.tint(.gray)
                            }
                        }
                    }
                    Button {
                        adding = true
                    } label: {
                        Label("Uygulama klasörü ekle", systemImage: "plus.circle")
                    }
                } header: {
                    Text("Uygulama bazlı tarama")
                } footer: {
                    Text("Yalnızca Dosyalar'dan seçtiğin klasörler. Seçimler bu oturum boyunca saklanır; listeden çıkarmak dosyaları silmez.")
                }
                .disabled(running)

                Section {
                    Button(action: startScan) {
                        HStack {
                            Spacer()
                            if running { ProgressView().tint(.white) }
                            Text(running ? "Taranıyor…" : "Seçilenleri tara (\(activeTargets.count))")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(running || activeTargets.isEmpty)
                    Text(status).font(.footnote).foregroundColor(.secondary)
                }

                if let result = lastResult {
                    Section("Son tarama") {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(Diagnostic.formatBytes(result.total.bytes))
                                .font(.title.bold().monospacedDigit())
                                .foregroundColor(.blue)
                            Text("\(result.total.files) dosya · \(result.total.directories) klasör · \(result.total.errors) hata")
                                .font(.footnote)
                            Text(result.timestamp).font(.caption).foregroundColor(.secondary)
                            Text(result.total.complete ? "Seçili kapsam tarandı" : "Eksik tarama — hata ayrıntıları logda")
                                .font(.caption.weight(.medium))
                                .foregroundColor(result.total.complete ? .green : .orange)
                        }
                        ForEach(result.groups) { summary in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(summary.appName).fontWeight(.medium)
                                    Spacer()
                                    Text(Diagnostic.formatBytes(summary.counts.bytes)).monospacedDigit()
                                }
                                Text("\(summary.counts.files) dosya · \(summary.counts.errors) hata")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Button {
                            showingReport = true
                        } label: {
                            Label("Tarama raporunu göster", systemImage: "doc.plaintext")
                        }
                        Button {
                            sharing = true
                        } label: {
                            Label("TXT logu paylaş", systemImage: "square.and.arrow.up")
                        }
                        .disabled(result.logURL == nil || running)
                    }
                }

                Section {
                    Text("Salt okunur · Hiçbir dosya silinmez. Gösterilen toplam, garanti edilen boşaltılabilir alan değildir.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("V4.1 Tanılama")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        disk = DiskStats.read()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }.accessibilityLabel("Depolamayı yenile")
                }
            }
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $adding) {
            AddFolderView { new in
                let path = new.url.standardizedFileURL.path
                let existing = folders + Diagnostic.ownTargets()
                let overlaps = existing.contains { item in
                    let other = item.url.standardizedFileURL.path
                    return path == other || path.hasPrefix(other + "/") || other.hasPrefix(path + "/")
                }
                guard !overlaps else {
                    return "Bu klasör veya iç içe bir klasör zaten seçili. Çifte sayımı önlemek için eklenmedi."
                }
                folders.append(new)
                selectedCategories.insert(new.category)
                return nil
            }
        }
        .sheet(isPresented: $showingReport) {
            NavigationView {
                ScrollView {
                    Text(lastResult?.report ?? "")
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle("Güncel rapor")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Kapat") { showingReport = false }
                    }
                }
            }.navigationViewStyle(.stack)
        }
        .sheet(isPresented: $sharing) {
            if let url = lastResult?.logURL { ShareSheet(url: url) }
        }
    }

    private func startScan() {
        let targets = activeTargets
        guard !running, !targets.isEmpty else { return }
        running = true
        lastResult = nil
        status = "Tarama başladı: " + Diagnostic.timestamp()
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Diagnostic.scan(targets)
            DispatchQueue.main.async {
                lastResult = result
                disk = DiskStats.read()
                status = result.logURL == nil ? "Tarama bitti ancak TXT kaydedilemedi." : "Tarama tamamlandı. TXT raporu hazır."
                running = false
            }
        }
    }
}

@main
struct V4DiagnosticApp: App {
    var body: some Scene {
        WindowGroup { MainView() }
    }
}
