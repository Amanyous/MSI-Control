import AppKit
import SwiftUI

struct NullMothDriverSettings: View {
    let configURL: URL?
    let revision: Int
    @State private var expanded = false
    @State private var snapshot: Snapshot?
    @State private var pending: Change?
    @State private var confirming = false
    @State private var result: String?
    @State private var writing = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 12) {
                LabeledContent(bilingual("已安装版本", "Installed Version"),
                               value: snapshot?.installed ?? unavailable)
                LabeledContent(bilingual("已加载版本", "Loaded Version"),
                               value: snapshot?.loaded ?? unavailable)
                parameterRow(bilingual("内屏亮度", "Built-in Brightness"), key: "nvrmacpibl")
                parameterRow("HiDPI", key: "nvfbhidpi")
                parameterToggle(bilingual("显示启动日志", "Show Startup Text"), key: "-v")
                    .help(bilingual("启动时以文字显示进度，便于排查卡住的位置。下次从所选 EFI 重启时生效。",
                                    "Shows startup messages to help diagnose hangs. Takes effect after restarting from the selected EFI."))
                if let result {
                    Text(result).font(.caption).textSelection(.enabled)
                }
                HStack {
                    Button(bilingual("打开 1401", "Open 1401"), systemImage: "arrow.up.forward.app") {
                        openApp("1401")
                    }
                    .disabled(!appExists("1401"))
                    Button(bilingual("打开 BetterDisplay", "Open BetterDisplay")) { openApp("BetterDisplay") }
                        .disabled(!appExists("BetterDisplay"))
                    Link(bilingual("驱动文档", "Driver Documentation"),
                         destination: URL(string: "https://github.com/nullmoth/nvidia-macos-driver")!)
                }
            }
            .task(id: Refresh(configURL: configURL, revision: revision)) {
                snapshot = nil
                let target = configURL
                let result = await Task.detached(priority: .utility) { Snapshot.read(configURL: target) }.value
                if !Task.isCancelled { snapshot = result }
            }
            .confirmationDialog(bilingual("应用到所选 EFI？", "Apply to Selected EFI?"),
                                isPresented: $confirming, presenting: pending) { change in
                Button(bilingual("备份并应用", "Back Up and Apply")) { apply(change) }
            } message: { change in
                Text("\(change.url.path)\n\(change.key): \(setting(change.key, in: snapshot?.configured)) → \(change.enabled ? Self.enabledArgument(for: change.key) : bilingual("未设置", "Not set"))\n" +
                     bilingual("OpenCore 将在启动时重新应用 EFI 的 boot-args。需从此 EFI 重启。", "OpenCore will reapply this EFI's boot-args at startup. Restart from this EFI."))
            }
        } label: {
            Text(bilingual("NVIDIA 显卡 · NullMoth", "NVIDIA Graphics · NullMoth")).font(.headline)
        }
    }

    private var unavailable: String { bilingual("未检测到", "Not detected") }

    nonisolated private static func enabledArgument(for key: String) -> String {
        key == "-v" ? key : key + "=1"
    }

    private func parameterToggle(_ title: String, key: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { setting(key, in: snapshot?.configured) == Self.enabledArgument(for: key) },
            set: { enabled in
                guard let configURL, snapshot?.url == configURL, let original = snapshot?.original else { return }
                pending = Change(url: configURL, original: original, key: key, enabled: enabled)
                confirming = true
            }
        ))
        .toggleStyle(.switch)
        .disabled(configURL == nil || snapshot?.url != configURL || snapshot?.configured == nil || writing)
    }

    private func parameterRow(_ title: String, key: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            parameterToggle(title, key: key)
            VStack(alignment: .leading, spacing: 3) {
                Text(bilingual("本次启动参数", "Booted Arguments") + ": " + setting(key, in: snapshot?.booted))
                Text(bilingual("所选 EFI 参数", "Selected EFI Arguments") + ": " + setting(key, in: snapshot?.configured))
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
        }
    }

    private struct Change: Sendable {
        let url: URL
        let original: Data
        let key: String
        let enabled: Bool

        func write() throws -> URL {
            var format = PropertyListSerialization.PropertyListFormat.xml
            let guid = "7C436110-AB2A-4BBB-A880-FE41995C9F82"
            guard var root = try PropertyListSerialization.propertyList(from: original, format: &format) as? [String: Any],
                  var nvram = root["NVRAM"] as? [String: Any],
                  var add = nvram["Add"] as? [String: Any],
                  var apple = add[guid] as? [String: Any],
                  let args = apple["boot-args"] as? String,
                  var delete = nvram["Delete"] as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
            let pattern = #"(?:[^\s"'\\]|\\.|"[^"]*"|'[^']*')+"#
            guard try args.wholeMatch(of: Regex("\\s*(?:\(pattern)(?:\\s+\(pattern))*)?\\s*")) != nil
            else { throw CocoaError(.fileReadCorruptFile) }
            let tokens = args.matches(of: try Regex(pattern)).map { String($0.0) }
            var next = tokens.filter { $0 != key && !$0.hasPrefix(key + "=") }
            if enabled { next.append(NullMothDriverSettings.enabledArgument(for: key)) }
            apple["boot-args"] = next.joined(separator: " ")
            add[guid] = apple
            var replaced = delete[guid] as? [String] ?? []
            if delete[guid] != nil && !(delete[guid] is [String]) { throw CocoaError(.fileReadCorruptFile) }
            if !replaced.contains("boot-args") { replaced.append("boot-args") }
            delete[guid] = replaced
            nvram["Add"] = add
            nvram["Delete"] = delete
            root["NVRAM"] = nvram
            let updated = try PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0)
            guard try Data(contentsOf: url) == original else { throw CocoaError(.fileLocking) }
            let backup = url.deletingLastPathComponent().appendingPathComponent("config.plist.nullmoth-backup-\(UUID().uuidString)")
            try original.write(to: backup, options: .withoutOverwriting)
            guard try Data(contentsOf: url) == original else { throw CocoaError(.fileLocking) }
            try updated.write(to: url, options: .atomic)
            return backup
        }
    }

    private func apply(_ change: Change) {
        guard change.url == configURL, !writing else { return }
        writing = true
        Task {
            let outcome = await Task.detached(priority: .utility) { Result { try change.write() } }.value
            switch outcome {
            case .success(let backup):
                result = bilingual("已保存，重启后检查。备份：", "Saved. Verify after restarting. Backup: ") + backup.lastPathComponent
            case .failure(let error):
                result = bilingual("未能保存：", "Could not save: ") + error.localizedDescription
            }
            let refreshed = await Task.detached(priority: .utility) { Snapshot.read(configURL: change.url) }.value
            if change.url == configURL { snapshot = refreshed }
            writing = false
        }
    }

    private func setting(_ key: String, in arguments: String?) -> String {
        guard let arguments else { return bilingual("未读取", "Unavailable") }
        if key == "-v", let regex = try? Regex(#"(?:[^\s"'\\]|\\.|"[^"]*"|'[^']*')+"#) {
            return arguments.matches(of: regex).contains { $0.0 == "-v" } ? "-v" : bilingual("未设置", "Not set")
        }
        let matches = arguments.split(whereSeparator: \.isWhitespace).filter {
            $0 == key || $0.hasPrefix(key + "=")
        }
        return matches.isEmpty ? bilingual("未设置", "Not set") : matches.joined(separator: " ")
    }

    private func appURL(_ name: String) -> URL { URL(fileURLWithPath: "/Applications/\(name).app") }
    private func appExists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: appURL(name).path) }
    private func openApp(_ name: String) { NSWorkspace.shared.open(appURL(name)) }

    private struct Refresh: Equatable {
        let configURL: URL?
        let revision: Int
    }

    private struct Snapshot: Sendable {
        let installed: String?
        let loaded: String?
        let booted: String?
        let configured: String?
        let original: Data?
        let url: URL?

        static func read(configURL: URL?) -> Self {
            let bundle = Bundle(path: "/Library/Extensions/NVRM.kext")
            let installed = bundle?.bundleIdentifier == "com.nullmoth.NVRM"
                ? (bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                   ?? bundle?.object(forInfoDictionaryKey: "CFBundleVersion") as? String) : nil
            let loaded = output("/usr/bin/kmutil", ["showloaded", "--list-only"])?
                .split(whereSeparator: \.isNewline)
                .compactMap { line -> String? in
                    let fields = line.split(whereSeparator: \.isWhitespace)
                    guard let id = fields.firstIndex(of: "com.nullmoth.NVRM"),
                          fields.indices.contains(id + 1) else { return nil }
                    return fields[id + 1].trimmingCharacters(in: CharacterSet(charactersIn: "()"))
                }.first
            var configured: String?
            let original = configURL.flatMap { try? Data(contentsOf: $0) }
            if let data = original,
               let root = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
               let nvram = root["NVRAM"] as? [String: Any],
               let add = nvram["Add"] as? [String: Any],
               let apple = add["7C436110-AB2A-4BBB-A880-FE41995C9F82"] as? [String: Any] {
                configured = apple["boot-args"] as? String
            }
            return Self(installed: installed, loaded: loaded,
                        booted: output("/usr/sbin/sysctl", ["-n", "kern.bootargs"]), configured: configured,
                        original: original, url: configURL)
        }

        private static func output(_ path: String, _ arguments: [String]) -> String? {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
        }
    }
}
