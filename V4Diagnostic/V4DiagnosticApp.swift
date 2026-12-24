import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct ScanResult {
    let report: String
    let logURL: URL?
}

enum Diagnostic {
    struct Counts {
        var directories = 0
        var files = 0
        var bytes: Int64 = 0
        var linksSkipped = 0
        var otherSkipped = 0
        var errors = 0
        var examined = 0
        var limited = false
    }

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

    static func save(_ report: String) -> ScanResult {
        do {
            let dir = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let url = dir.appendingPathComponent("V4-\(stamp)-\(UUID().uuidString.prefix(8)).txt")
            try report.write(to: url, atomically: false, encoding: .utf8)
            return ScanResult(report: report, logURL: url)
        } catch {
            return ScanResult(report: report + "\nRapor kaydedilemedi: " + describe(error), logURL: nil)
        }
    }

    static func scanOwn() -> ScanResult {
        let fm = FileManager.default
        let cache = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
        var roots = [(String, URL)]()
        if let cache = cache { roots.append(("Uygulamanın kendi önbelleği", cache)) }
        roots.append(("Uygulamanın kendi geçici klasörü", fm.temporaryDirectory))
        return scan(roots)
    }

    static func scanSelected(_ url: URL) -> ScanResult {
        let allowed = url.startAccessingSecurityScopedResource()
        guard allowed else {
            return save(header() + "\nKapsam: Dosyalar uygulamasında seçilen klasör\nDurum: İzin alınamadı.\nKlasör taranmadı.\nBiten: " + timestamp())
        }
        defer { url.stopAccessingSecurityScopedResource() }
        return scan([("Seçilen klasör: " + url.lastPathComponent, url)])
    }

    static func header() -> String {
        """
        V4 Tanılama — SALT OKUNUR
        Başlangıç: \(timestamp())
        iOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        Kapsam: Kendi uygulama alanı veya Dosyalar'da seçilen klasör
        Silinen dosya: 0 (silme işlevi yok)
        """
    }

    static func scan(_ roots: [(String, URL)]) -> ScanResult {
        let fm = FileManager.default
        var total = Counts()
        var sections = [header()]
        for (name, root) in roots {
            var count = Counts()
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
                        // An inaccessible directory counts as an error, not an empty directory.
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
            total.directories += count.directories
            total.files += count.files
            let (sum, overflow) = total.bytes.addingReportingOverflow(count.bytes)
            total.bytes = overflow ? Int64.max : sum
            total.linksSkipped += count.linksSkipped
            total.otherSkipped += count.otherSkipped
            total.errors += count.errors
            total.examined += count.examined
            total.limited = total.limited || count.limited
            sections.append("""

            === \(name) ===
            Durum: \(count.errors > 0 || count.limited ? "Eksik tarama" : "Tarama tamamlandı")
            Okunan klasör: \(count.directories)
            Okunan dosya: \(count.files)
            Mantıksal boyut: \(count.bytes) B
            Erişim/okuma hatası: \(count.errors)
            Atlanan sembolik bağlantı: \(count.linksSkipped)
            Atlanan diğer öğe: \(count.otherSkipped)
            Sınır nedeniyle yarım kaldı: \(count.limited ? "Evet" : "Hayır")
            """ + (errorLines.isEmpty ? "" : "\nHatalar:\n" + errorLines.joined(separator: "\n")) +
            (count.errors > errorLines.count ? "\nYalnızca ilk \(errorLines.count) hata ayrıntısı yazıldı." : ""))
        }
        sections.append("""

        === TOPLAM ===
        Durum: \(total.errors > 0 || total.limited ? "Eksik — gerçek toplam daha yüksek olabilir" : "Tamamlandı (yalnızca seçili kapsam)")
        Okunan klasör: \(total.directories)
        Okunan dosya: \(total.files)
        Mantıksal dosya boyutu: \(total.bytes) B
        Erişim/okuma hatası: \(total.errors)
        Silinen dosya: 0
        Bitiş: \(timestamp())

        Not: Bu boyut garanti edilen boşaltılabilir alan değildir.
        Diğer uygulamaların korumalı özel alanları taranmadı.
        """)
        return save(sections.joined(separator: "\n"))
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct MainView: View {
    @State private var running = false
    @State private var selecting = false
    @State private var sharing = false
    @State private var report = "Tarama henüz yapılmadı."
    @State private var logURL: URL?

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Depolama tanılaması")
                    .font(.title2.bold())
                Text("Salt okunur · iOS 15+")
                    .font(.subheadline).foregroundColor(.secondary)
                Button {
                    launch { Diagnostic.scanOwn() }
                } label: {
                    Label("Kendi önbelleğini tara", systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.borderedProminent)
                .disabled(running)
                Button {
                    selecting = true
                } label: {
                    Label("Dosyalar'dan klasör seç", systemImage: "folder")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .disabled(running)
                if running {
                    ProgressView("Taranıyor…")
                }
                ScrollView {
                    Text(report).font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .background(Color(uiColor: .secondarySystemBackground))
                .cornerRadius(12)
                Button {
                    sharing = true
                } label: {
                    Label("Güncel logu paylaş", systemImage: "square.and.arrow.up")
                }
                .disabled(logURL == nil || running)
                Text("Diğer uygulamaların özel alanları taranmaz. Hiçbir dosya silinmez.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .padding()
            .navigationTitle("V4 Tanılama")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
        .fileImporter(isPresented: $selecting, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                launch { Diagnostic.scanSelected(url) }
            case .failure(let error):
                launch { Diagnostic.save(Diagnostic.header() + "\nKlasör seçimi başarısız: " + Diagnostic.describe(error) + "\nBitiş: " + Diagnostic.timestamp()) }
            }
        }
        .sheet(isPresented: $sharing) {
            if let logURL = logURL { ShareSheet(url: logURL) }
        }
    }

    private func launch(_ scan: @escaping () -> ScanResult) {
        guard !running else { return }
        running = true
        report = "Tarama başlatıldı: " + Diagnostic.timestamp()
        logURL = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result = scan()
            DispatchQueue.main.async {
                report = result.report
                logURL = result.logURL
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
