import SwiftUI
import UniformTypeIdentifiers
import UIKit

enum ScanCategory: String, CaseIterable, Identifiable, Hashable, Codable {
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

struct SavedFolder: Identifiable, Codable {
    let id: UUID
    let appName: String
    let category: ScanCategory
    let folderName: String
    let pathHint: String
    let bookmark: Data
}

enum FolderStore {
    private static let key = "v42SavedFolders"
    private static let exclusionKey = "v42ExcludedApps"

    static func appKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr_TR"))
    }

    static func load() -> [SavedFolder] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let folders = try? JSONDecoder().decode([SavedFolder].self, from: data) else { return [] }
        return folders
    }

    static func save(_ folders: [SavedFolder]) {
        if let data = try? JSONEncoder().encode(folders) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func loadExclusions() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: exclusionKey) ?? [])
    }

    static func saveExclusions(_ names: Set<String>) {
        UserDefaults.standard.set(Array(names).sorted(), forKey: exclusionKey)
    }

    static func create(name: String, category: ScanCategory, url: URL) throws -> SavedFolder {
        guard url.startAccessingSecurityScopedResource() else {
            throw NSError(domain: "V4.2.FolderStore", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Dosyalar seçicisi klasör izni vermedi."])
        }
        defer { url.stopAccessingSecurityScopedResource() }
        let data = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        return SavedFolder(id: UUID(), appName: name, category: category, folderName: url.lastPathComponent,
                          pathHint: url.standardizedFileURL.path, bookmark: data)
    }
}

struct ScanTarget {
    let appName: String
    let category: ScanCategory
    let url: URL?
    let savedFolder: SavedFolder?

    init(appName: String, category: ScanCategory, url: URL) {
        self.appName = appName
        self.category = category
        self.url = url
        self.savedFolder = nil
    }

    init(savedFolder: SavedFolder) {
        self.appName = savedFolder.appName
        self.category = savedFolder.category
        self.url = nil
        self.savedFolder = savedFolder
    }

    var folderName: String { savedFolder?.folderName ?? url?.lastPathComponent ?? "Bilinmiyor" }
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
            let url = dir.appendingPathComponent("V4.2-\(stamp)-\(UUID().uuidString.prefix(8)).txt")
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
            result.append(ScanTarget(appName: "V4 Tanılama", category: .cache, url: cache))
        }
        result.append(ScanTarget(appName: "V4 Tanılama", category: .temporary, url: fm.temporaryDirectory))
        return result
    }

    static func scanTarget(_ target: ScanTarget) -> TargetResult {
        func failure(_ message: String) -> TargetResult {
            var counts = ScanCounts()
            counts.errors = 1
            return TargetResult(appName: target.appName, category: target.category,
                                folderName: target.folderName, counts: counts, issues: [message])
        }
        if let saved = target.savedFolder {
            do {
                var stale = false
                let url = try URL(resolvingBookmarkData: saved.bookmark, options: [],
                                  relativeTo: nil, bookmarkDataIsStale: &stale)
                guard !stale else { return failure("Kayıtlı klasör izni eski. Klasörü listeden çıkarıp Dosyalar'dan yeniden ekle.") }
                guard url.startAccessingSecurityScopedResource() else {
                    return failure("Kayıtlı klasör izni iOS tarafından verilmedi. Klasörü yeniden ekle.")
                }
                defer { url.stopAccessingSecurityScopedResource() }
                var coordinationError: NSError?
                var result: TargetResult?
                NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { coordinatedURL in
                    result = walk(target, root: coordinatedURL)
                }
                if let error = coordinationError { return failure(describe(error)) }
                return result ?? failure("Dosya sağlayıcı taramaya izin vermedi.")
            } catch {
                return failure("Kayıtlı klasör açılamadı: " + describe(error))
            }
        }
        guard let url = target.url else { return failure("Tarama kökü yok.") }
        return walk(target, root: url)
    }

    private static func walk(_ target: ScanTarget, root: URL) -> TargetResult {
        let fm = FileManager.default
        var count = ScanCounts()
        var errorLines = [String]()
        var stack: [(URL, String)] = [(root, ".")]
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
        return TargetResult(appName: target.appName, category: target.category, folderName: target.folderName, counts: count, issues: errorLines)
    }

    static func scan(_ roots: [ScanTarget]) -> ScanResult {
        let started = timestamp()
        var total = ScanCounts()
        var targets = [TargetResult]()
        var sections = ["""
        V4.2 Tanılama — SALT OKUNUR
        Başlangıç: \(started)
        iOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        Kapsam: Kendi uygulama alanı ve Dosyalar'da kullanıcı tarafından seçilen klasörler
        Silinen dosya: 0 (bu işlem yalnızca tarama)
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
    let onAdd: (SavedFolder) -> String?

    init(category: ScanCategory = .cache, onAdd: @escaping (SavedFolder) -> String?) {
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
                do {
                    let folder = try FolderStore.create(name: cleanName, category: category, url: url)
                    if let issue = onAdd(folder) { errorMessage = issue }
                    else { dismiss() }
                } catch {
                    errorMessage = Diagnostic.describe(error)
                }
            case .failure(let error):
                errorMessage = Diagnostic.describe(error)
            }
        }
    }
}


struct CleanCandidate {
    let root: URL
    let url: URL
    let relativePath: String
    let size: Int64
    let modified: Date?
}

struct CleanPlan {
    var files: [CleanCandidate] = []
    var bytes: Int64 = 0
    var issues: [String] = []
    var limited = false
}

struct CleanOutcome {
    let deleted: Int
    let bytes: Int64
    let errors: Int
    let report: String
    let logURL: URL?
}

enum OwnCleanup {
    // There is no arbitrary path input. Only this application's standard cache and temp roots.
    static let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]

    static func roots(_ categories: Set<ScanCategory>) -> [URL] {
        Diagnostic.ownTargets().filter { categories.contains($0.category) }.compactMap { $0.url }
    }

    private static func isInside(_ url: URL, root: URL, relative: String) -> Bool {
        let canonicalRoot = root.resolvingSymlinksInPath().standardizedFileURL.path
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        return !relative.isEmpty && !relative.hasPrefix("/") &&
            path.hasPrefix(canonicalRoot + "/") &&
            path == canonicalRoot + "/" + relative
    }

    static func preview(categories: Set<ScanCategory>) -> CleanPlan {
        let fm = FileManager.default
        var plan = CleanPlan()
        var examined = 0
        for root in roots(categories) {
            var stack: [(URL, String)] = [(root, "")]
            while let (url, relative) = stack.popLast() {
                if examined >= Diagnostic.limit {
                    plan.limited = true
                    return plan
                }
                examined += 1
                do {
                    let values = try url.resourceValues(forKeys: keys)
                    if values.isSymbolicLink == true { continue }
                    if !relative.isEmpty && !isInside(url, root: root, relative: relative) { continue }
                    if values.isDirectory == true {
                        let children = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: [])
                        for child in children {
                            let path = relative.isEmpty ? child.lastPathComponent : relative + "/" + child.lastPathComponent
                            stack.append((child, path))
                        }
                    } else if !relative.isEmpty, values.isRegularFile == true, let size = values.fileSize, size >= 0 {
                        let item = CleanCandidate(root: root, url: url, relativePath: relative, size: Int64(size), modified: values.contentModificationDate)
                        plan.files.append(item)
                        let (sum, overflow) = plan.bytes.addingReportingOverflow(item.size)
                        plan.bytes = overflow ? Int64.max : sum
                    }
                } catch {
                    if plan.issues.count < 500 { plan.issues.append(Diagnostic.describe(error)) }
                }
            }
        }
        return plan
    }

    static func clean(_ plan: CleanPlan) -> CleanOutcome {
        let fm = FileManager.default
        let allowedRoots = roots([.cache, .temporary]).map { $0.standardizedFileURL.path }
        let started = Diagnostic.timestamp()
        var deleted = 0
        var bytes: Int64 = 0
        var errors = 0
        var lines = ["""
        V4.2 Tanılama — TEMİZLİK
        Başlangıç: \(started)
        iOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        Kapsam: Yalnızca V4.2 uygulamasının kendi önbellek ve tmp dosyaları.
        Diğer uygulamalar ve kullanıcının seçtiği klasörlerde silme yapılmadı.
        Onaylanan dosya: \(plan.files.count)
        """]
        if plan.limited || !plan.issues.isEmpty {
            errors += 1
            lines.append("Eksik önizleme; silme yapılmadı.")
        } else {
            for item in plan.files {
                do {
                    let rootPath = item.root.standardizedFileURL.path
                    let url = URL(fileURLWithPath: item.url.path)
                    guard allowedRoots.contains(rootPath),
                          isInside(url, root: item.root, relative: item.relativePath) else {
                        errors += 1
                        continue
                    }
                    let values = try url.resourceValues(forKeys: keys)
                    guard values.isSymbolicLink == false, values.isRegularFile == true,
                          let size = values.fileSize, Int64(size) == item.size,
                          values.contentModificationDate == item.modified else {
                        errors += 1
                        if lines.count < 505 { lines.append("Atlandı; dosya değişmiş: " + item.relativePath) }
                        continue
                    }
                    // Only regular files in our two own sandbox directories are removed.
                    try fm.removeItem(at: url)
                    deleted += 1
                    let (sum, overflow) = bytes.addingReportingOverflow(item.size)
                    bytes = overflow ? Int64.max : sum
                    if lines.count < 505 { lines.append("Silindi: \(item.root.lastPathComponent)/\(item.relativePath)") }
                } catch {
                    errors += 1
                    if lines.count < 505 { lines.append("Hata: " + item.relativePath + " — " + Diagnostic.describe(error)) }
                }
            }
        }
        lines.append("""

        === TOPLAM ===
        Silinen dosya: \(deleted)
        Silinen dosyaların mantıksal boyutu: \(bytes) B (\(Diagnostic.formatBytes(bytes)))
        Atlanan/hatalı öğe: \(errors)
        Bitiş: \(Diagnostic.timestamp())
        Not: Fiziksel boş alan artışı farklı olabilir.
        """)
        if plan.files.count > 500 { lines.append("Ayrıntı listesi sınırlıdır.") }
        var totals = ScanCounts()
        totals.files = deleted
        totals.bytes = bytes
        totals.errors = errors
        let saved = Diagnostic.save(lines.joined(separator: "\n"), targets: [], total: totals, timestamp: started)
        return CleanOutcome(deleted: deleted, bytes: bytes, errors: errors, report: saved.report, logURL: saved.logURL)
    }
}

struct ExclusionsView: View {
    @Environment(\.dismiss) private var dismiss
    let names: [String]
    @Binding var excluded: Set<String>

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Button("Tümünü dahil et") { excluded.removeAll() }
                    Button("Tümünü hariç tut") { excluded = Set(names.map(FolderStore.appKey)) }
                    if names.isEmpty {
                        Text("Henüz kayıtlı uygulama klasörü yok.").foregroundColor(.secondary)
                    }
                }
                Section("Hariç tutulacak uygulamalar") {
                    ForEach(names, id: \.self) { name in
                        Toggle(name, isOn: Binding(
                            get: { excluded.contains(FolderStore.appKey(name)) },
                            set: { value in
                                let key = FolderStore.appKey(name)
                                if value { excluded.insert(key) } else { excluded.remove(key) }
                            }
                        ))
                    }
                }
            }
            .navigationTitle("Hariç tutulanlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bitti") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}

struct MainView: View {
    @State private var selectedCategories = Set(ScanCategory.allCases)
    @AppStorage("v42OwnEnabled") private var scanOwn = true
    @AppStorage("v42AppsEnabled") private var applicationsEnabled = true
    @State private var folders = FolderStore.load()
    @State private var excludedApps = FolderStore.loadExclusions()
    @State private var running = false
    @State private var adding = false
    @State private var excluding = false
    @State private var sharing = false
    @State private var showingReport = false
    @State private var shareURL: URL?
    @State private var reportText = ""
    @State private var lastResult: ScanResult?
    @State private var lastClean: CleanOutcome?
    @State private var cleanPlan: CleanPlan?
    @State private var confirmClean = false
    @State private var disk = DiskStats.read()
    @State private var status = "Henüz işlem yapılmadı."

    private var appNames: [String] {
        var seen = Set<String>()
        return folders.map(\.appName).filter { seen.insert(FolderStore.appKey($0)).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private var includedApps: Int {
        guard applicationsEnabled else { return 0 }
        return Set(folders.filter {
            selectedCategories.contains($0.category) && !excludedApps.contains(FolderStore.appKey($0.appName))
        }.map { FolderStore.appKey($0.appName) }).count
    }

    private var activeTargets: [ScanTarget] {
        let own = scanOwn ? Diagnostic.ownTargets() : []
        let external = applicationsEnabled ? folders.filter {
            !excludedApps.contains(FolderStore.appKey($0.appName))
        }.map { ScanTarget(savedFolder: $0) } : []
        return (own + external).filter { selectedCategories.contains($0.category) }
    }

    private var canClean: Bool {
        scanOwn && (selectedCategories.contains(.cache) || selectedCategories.contains(.temporary))
    }

    var body: some View {
        NavigationView {
            Form {
                storageSection
                categorySection
                applicationsSection
                actionSection
                if let result = lastResult { scanSection(result) }
                if let result = lastClean { cleanSection(result) }
                Section {
                    Text("Uygulama klasörleri iOS Dosyalar seçicisinden izinli olmalıdır. Temizlik sadece V4.2'nin kendi önbellek ve geçici dosyalarında yapılır.")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }
            .navigationTitle("V4.2 Tanılama")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { disk = DiskStats.read() } label: { Image(systemName: "arrow.clockwise") }
                        .accessibilityLabel("Depolamayı yenile")
                }
            }
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $adding) {
            AddFolderView { new in
                let path = new.pathHint
                let existing = folders.map(\.pathHint) + Diagnostic.ownTargets().compactMap { $0.url?.standardizedFileURL.path }
                let overlaps = existing.contains { other in
                    path == other || path.hasPrefix(other + "/") || other.hasPrefix(path + "/")
                }
                guard !overlaps else {
                    return "Bu klasör veya iç içe bir klasör zaten kayıtlı. Önce eski seçimi listeden çıkar."
                }
                folders.append(new)
                FolderStore.save(folders)
                selectedCategories.insert(new.category)
                return nil
            }
        }
        .sheet(isPresented: $excluding) {
            ExclusionsView(names: appNames, excluded: $excludedApps)
        }
        .onChange(of: excludedApps) { FolderStore.saveExclusions($0) }
        .sheet(isPresented: $showingReport) {
            NavigationView {
                ScrollView {
                    Text(reportText)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle("Güncel rapor")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Kapat") { showingReport = false } }
                }
            }.navigationViewStyle(.stack)
        }
        .sheet(isPresented: $sharing) {
            if let url = shareURL { ShareSheet(url: url) }
        }
        .alert("Temizliği onayla", isPresented: $confirmClean) {
            Button("Vazgeç", role: .cancel) { cleanPlan = nil; status = "Temizlik iptal edildi." }
            Button("Kendi önbelleğini temizle", role: .destructive) { performCleanup() }
        } message: {
            if let plan = cleanPlan {
                Text("\(plan.files.count) dosya, \(Diagnostic.formatBytes(plan.bytes)). Yalnızca V4.2'nin kendi Caches/tmp alanı. Silme geri alınamaz.")
            }
        }
    }

    private var storageSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "internaldrive.fill").font(.title2).foregroundColor(.blue)
                    Text("Depolama").font(.headline)
                    Spacer()
                    if let info = disk {
                        Text(String(format: "%.1f%%", info.fraction * 100)).font(.subheadline.monospacedDigit())
                    }
                }
                if let info = disk {
                    ProgressView(value: info.fraction).tint(.blue)
                    Text(Diagnostic.formatBytes(info.used) + " / " + Diagnostic.formatBytes(info.total))
                        .font(.footnote).foregroundColor(.secondary)
                    Text("Boş: " + Diagnostic.formatBytes(info.free))
                        .font(.caption).foregroundColor(.secondary)
                } else {
                    Text("Depolama bilgisi okunamadı.").font(.footnote)
                }
            }.padding(.vertical, 6)
        }
    }

    private var categorySection: some View {
        Section("Tarama kategorileri") {
            ForEach(ScanCategory.allCases) { category in
                Toggle(isOn: Binding(
                    get: { selectedCategories.contains(category) },
                    set: { enabled in
                        if enabled { selectedCategories.insert(category) } else { selectedCategories.remove(category) }
                    }
                )) {
                    Label(category.rawValue, systemImage: category.icon)
                }
            }
            Toggle("V4'ün kendi önbelleği ve tmp", isOn: $scanOwn)
        }
        .disabled(running)
    }

    private var applicationsSection: some View {
        Section {
            Toggle(isOn: $applicationsEnabled) {
                Label("Uygulamalar", systemImage: "square.grid.2x2")
            }
            HStack {
                Text("Dahil edilen uygulama").foregroundColor(.secondary)
                Spacer()
                Text("\(includedApps) / \(appNames.count)").monospacedDigit()
            }
            Button {
                excluding = true
            } label: {
                Label("Hariç tutulacak uygulamalar", systemImage: "minus.circle")
            }
            Button {
                adding = true
            } label: {
                Label("Uygulama klasörü ekle", systemImage: "folder.badge.plus")
            }
            if folders.isEmpty {
                Text("Henüz kayıtlı klasör yok. V4.1 seçimleri kalıcı kaydedilmediği için ilk kez yeniden eklenmeli.")
                    .font(.footnote).foregroundColor(.secondary)
            }
            ForEach(folders) { folder in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(folder.appName).font(.subheadline.weight(.medium))
                        Text(folder.category.rawValue + " · " + folder.folderName)
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    let included = applicationsEnabled && !excludedApps.contains(FolderStore.appKey(folder.appName)) && selectedCategories.contains(folder.category)
                    Image(systemName: included ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(included ? .blue : .secondary)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button {
                        folders.removeAll { $0.id == folder.id }
                        FolderStore.save(folders)
                    } label: {
                        Label("Listeden çıkar", systemImage: "minus.circle")
                    }.tint(.gray)
                }
            }
        } header: {
            Text("Kayıtlı uygulama klasörleri")
        } footer: {
            Text("Seçimler kalıcıdır; izin geçersizleşirse ilgili klasörü yeniden ekle. Listeden çıkarma dosyayı silmez. Korunan alanlar otomatik listelenmez.")
        }
        .disabled(running)
    }

    private var actionSection: some View {
        Section {
            Button(action: startScan) {
                HStack {
                    Spacer()
                    if running { ProgressView().tint(.white) }
                    Text(running ? "İşleniyor…" : "Tara (\(activeTargets.count))").fontWeight(.semibold)
                    Spacer()
                }.padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(running || activeTargets.isEmpty)
            Button(action: prepareCleanup) {
                Label("Kendi önbelleğini temizle", systemImage: "trash")
            }
            .disabled(running || !canClean)
            Text(status).font(.footnote).foregroundColor(.secondary)
        }
    }

    private func scanSection(_ result: ScanResult) -> some View {
        Section("Son tarama") {
            VStack(alignment: .leading, spacing: 5) {
                Text(Diagnostic.formatBytes(result.total.bytes)).font(.title.bold().monospacedDigit()).foregroundColor(.blue)
                Text("\(result.total.files) dosya · \(result.total.directories) klasör · \(result.total.errors) hata").font(.footnote)
                Text(result.timestamp).font(.caption).foregroundColor(.secondary)
                Text(result.total.complete ? "Seçili kapsam tarandı" : "Eksik tarama — hata ayrıntıları logda")
                    .font(.caption.weight(.medium)).foregroundColor(result.total.complete ? .green : .orange)
            }
            ForEach(result.groups) { summary in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(summary.appName).fontWeight(.medium)
                        Spacer()
                        Text(Diagnostic.formatBytes(summary.counts.bytes)).monospacedDigit()
                    }
                    Text("\(summary.counts.files) dosya · \(summary.counts.errors) hata").font(.caption).foregroundColor(.secondary)
                }
            }
            Button { reportText = result.report; showingReport = true } label: {
                Label("Tarama raporunu göster", systemImage: "doc.plaintext")
            }
            Button { shareURL = result.logURL; sharing = true } label: {
                Label("Tarama TXT logunu paylaş", systemImage: "square.and.arrow.up")
            }
            .disabled(result.logURL == nil || running)
        }
    }

    private func cleanSection(_ result: CleanOutcome) -> some View {
        Section("Son temizlik — yalnızca V4.2") {
            Text("\(result.deleted) dosya · \(Diagnostic.formatBytes(result.bytes))")
                .font(.title3.bold())
            Text("\(result.errors) atlanan/hatalı öğe").font(.caption)
            Button { reportText = result.report; showingReport = true } label: {
                Label("Temizlik raporunu göster", systemImage: "doc.plaintext")
            }
            Button { shareURL = result.logURL; sharing = true } label: {
                Label("Temizlik TXT logunu paylaş", systemImage: "square.and.arrow.up")
            }
            .disabled(result.logURL == nil || running)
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

    private func prepareCleanup() {
        guard !running, canClean else { return }
        let selected = selectedCategories
        running = true
        lastClean = nil
        status = "V4.2 için temizlik önizlemesi hazırlanıyor…"
        DispatchQueue.global(qos: .userInitiated).async {
            let plan = OwnCleanup.preview(categories: selected)
            DispatchQueue.main.async {
                running = false
                if plan.limited || !plan.issues.isEmpty {
                    status = "Önizleme eksik; güvenlik nedeniyle temizlik başlatılmadı."
                } else if plan.files.isEmpty {
                    status = "Kendi seçili önbellek ve geçici klasörlerinde silinecek dosya yok."
                } else {
                    cleanPlan = plan
                    confirmClean = true
                    status = "Onay bekleniyor."
                }
            }
        }
    }

    private func performCleanup() {
        guard let plan = cleanPlan, !running else { return }
        cleanPlan = nil
        running = true
        status = "V4.2 kendi önbelleğini temizliyor…"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = OwnCleanup.clean(plan)
            DispatchQueue.main.async {
                lastClean = result
                disk = DiskStats.read()
                status = "Temizlik tamamlandı: \(result.deleted) dosya silindi."
                running = false
            }
        }
    }
}

@main
struct V4DiagnosticApp: App {
    var body: some Scene { WindowGroup { MainView() } }
}
