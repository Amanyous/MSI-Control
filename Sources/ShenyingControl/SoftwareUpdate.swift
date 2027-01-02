import AppKit
import Security
import SwiftUI

@MainActor
final class SoftwareUpdate: ObservableObject {
    enum Status {
        case upToDate
        case verifying
        case failed(String)
    }

    static let shared = SoftwareUpdate()
    private let source = WiFiDriverDownload.Source(repo: "Amanyous/MSI-Control", prefix: "MSI-Control-")
    @Published var automatic = UserDefaults.standard.bool(forKey: "softwareUpdate.automatic") {
        didSet {
            UserDefaults.standard.set(automatic, forKey: "softwareUpdate.automatic")
            if automatic { check(quiet: true) }
        }
    }
    @Published private(set) var status: Status?
    @Published private(set) var candidate: WiFiDriverDownload.Release.Asset?
    @Published private(set) var version = ""
    @Published private(set) var progress: Double?
    @Published private(set) var speed: Double = 0
    @Published private(set) var busy = false
    @Published private(set) var ready = false
    private var staged: URL?
    private var timer: Task<Void, Never>?
    private var transfer: UUID?

    private var cache: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("org.shenying.mcontrol/SoftwareUpdate", isDirectory: true)
    }

    func start() {
        guard timer == nil, Bundle.main.bundleURL.pathExtension == "app" else { return }
        let saved = cache.appendingPathComponent("MSI Control.app")
        if let bundle = try? Self.validate(saved) {
            staged = saved
            ready = true
            version = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                if self?.automatic == true { self?.check(quiet: true) }
                do { try await Task.sleep(for: .seconds(86_400)) } catch { return }
            }
        }
    }

    func check(quiet: Bool = false) {
        guard !busy, !ready else { return }
        busy = true
        status = nil
        candidate = nil
        Task {
            defer { busy = false }
            do {
                let url = URL(string: "https://api.github.com/repos/\(source.repo)/releases/latest")!
                var request = URLRequest(url: url)
                request.timeoutInterval = 25
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let release = try JSONDecoder().decode(WiFiDriverDownload.Release.self, from: data)
                let tag = release.tag_name
                guard !release.draft, tag.wholeMatch(of: /v[0-9]+\.[0-9]+\.[0-9]+-build[0-9]+/) != nil,
                      let build = tag.components(separatedBy: "-build").last.flatMap(Int.init),
                      let current = Self.build(Bundle.main) else { throw URLError(.cannotParseResponse) }
                guard build > current else {
                    if !quiet { status = .upToDate }
                    return
                }
                guard let asset = release.assets.first(where: {
                    $0.name == "MSI-Control-\(tag.dropFirst()).zip"
                        && $0.browser_download_url.scheme == "https"
                        && $0.browser_download_url.host == "github.com"
                        && $0.browser_download_url.path == "/\(source.repo)/releases/download/\(tag)/\($0.name)"
                }) else { throw URLError(.resourceUnavailable) }
                candidate = asset
                version = String(tag.dropFirst().components(separatedBy: "-build")[0])
                if automatic { await fetch(asset) }
            } catch { status = .failed(error.localizedDescription) }
        }
    }

    func download() {
        guard !busy, !ready, let candidate else { return }
        busy = true
        Task {
            await fetch(candidate)
            busy = false
        }
    }

    private func fetch(_ asset: WiFiDriverDownload.Release.Asset) async {
        let id = UUID()
        transfer = id
        status = nil
        progress = 0
        speed = 0
        let work = cache.appendingPathComponent(id.uuidString, isDirectory: true)
        defer {
            transfer = nil
            progress = nil
            try? FileManager.default.removeItem(at: work)
        }
        do {
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            try await WiFiDriverDownload.download(asset, into: work, processing: {
                self.transfer = nil
                self.progress = nil
                self.status = .verifying
            }) { [weak self] fraction, rate in
                Task { @MainActor in
                    guard let self, self.transfer == id else { return }
                    self.progress = max(self.progress ?? 0, fraction)
                    self.speed = rate
                }
            }
            let app = work.appendingPathComponent("MSI Control.app")
            let bundle = try Self.validate(app)
            guard let build = Self.build(bundle), asset.name.hasSuffix("-build\(build).zip"),
                  bundle.infoDictionary?["CFBundleShortVersionString"] as? String == version
            else { throw URLError(.cannotDecodeContentData) }
            let destination = cache.appendingPathComponent(app.lastPathComponent)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: app, to: destination)
            staged = destination
            ready = true
            status = nil
        } catch { status = .failed(error.localizedDescription) }
    }

    private static func build(_ bundle: Bundle) -> Int? {
        (bundle.infoDictionary?["CFBundleVersion"] as? String).flatMap(Int.init)
    }

    private static func validate(_ url: URL) throws -> Bundle {
        var running: SecStaticCode?
        var incoming: SecStaticCode?
        var requirement: SecRequirement?
        let flags = SecCSFlags(rawValue: 0)
        guard let bundle = Bundle(url: url), bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
              let next = build(bundle), let current = build(Bundle.main), next > current,
              SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, flags, &running) == errSecSuccess,
              let running, SecCodeCopyDesignatedRequirement(running, flags, &requirement) == errSecSuccess,
              let requirement, SecStaticCodeCreateWithPath(url as CFURL, flags, &incoming) == errSecSuccess,
              let incoming, SecStaticCodeCheckValidity(incoming, SecCSFlags(rawValue:
                kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode), requirement) == errSecSuccess
        else { throw URLError(.cannotDecodeContentData) }
        return bundle
    }

    func install() {
        guard let staged, !busy else { return }
        do {
            _ = try Self.validate(staged)
            let target = Bundle.main.bundleURL
            let parent = target.deletingLastPathComponent()
            let work = parent.appendingPathComponent(".MSI-Control-update-\(UUID().uuidString)", isDirectory: true)
            let fm = FileManager.default
            try fm.createDirectory(at: work, withIntermediateDirectories: false,
                                   attributes: [.posixPermissions: 0o700])
            do {
                let incoming = work.appendingPathComponent("MSI Control.app")
                try fm.copyItem(at: staged, to: incoming)
                _ = try Self.validate(incoming)
                ControlAppDelegate.pendingUpdate = (incoming, target, work)
                busy = true
                NSApp.terminate(nil)
            } catch {
                try? fm.removeItem(at: work)
                throw error
            }
        } catch { status = .failed(error.localizedDescription) }
    }

    func installationFailed(_ error: Error) {
        busy = false
        status = .failed(error.localizedDescription)
    }
}

struct SoftwareUpdateSettings: View {
    @ObservedObject private var updater = SoftwareUpdate.shared
    let language: AppLanguage

    private func localized(_ chinese: String, _ english: String) -> String {
        language == .chinese ? chinese : english
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(localized("软件更新", "Software Update")).font(.headline)
            LabeledContent(localized("自动获取并下载更新", "Automatically Check and Download")) {
                Toggle(localized("自动获取并下载更新", "Automatically Check and Download"), isOn: $updater.automatic)
                    .labelsHidden().toggleStyle(.switch)
            }
            LabeledContent(localized("当前版本", "Current Version"),
                           value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
            if let progress = updater.progress, let asset = updater.candidate {
                ProgressView(value: progress)
                let current = ByteCountFormatter.string(fromByteCount: Int64(progress * Double(asset.size)), countStyle: .file)
                let total = ByteCountFormatter.string(fromByteCount: asset.size, countStyle: .file)
                let speed = ByteCountFormatter.string(fromByteCount: Int64(updater.speed), countStyle: .file)
                Text("\(current) / \(total) · \(speed)/s · \(progress.formatted(.percent.precision(.fractionLength(0))))")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            } else if updater.ready {
                LabeledContent(localized("已下载 \(updater.version)", "Downloaded \(updater.version)")) {
                    Button(localized("安装", "Install")) { updater.install() }.buttonStyle(.borderedProminent)
                        .disabled(updater.busy)
                }
            } else if updater.busy {
                ProgressView().controlSize(.small)
            } else if updater.candidate != nil {
                LabeledContent(localized("可用版本 \(updater.version)", "Available Version \(updater.version)")) {
                    Button(localized("下载", "Download")) { updater.download() }
                }
            } else {
                Button(localized("检查更新", "Check for Updates")) { updater.check() }
            }
            if let status = updater.status {
                Group {
                    switch status {
                    case .upToDate:
                        Text(localized("已是最新版本", "Up to Date"))
                    case .verifying:
                        Text(localized("正在验证更新…", "Verifying Update…"))
                    case .failed(let detail):
                        Text(localized("软件更新失败", "Software Update Failed")).help(detail)
                    }
                }.font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
