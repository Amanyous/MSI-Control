import SwiftUI
import AppKit
import PowerServiceProtocol

struct ForbiddenWiFiSettings: View {
    @EnvironmentObject private var localization: AppLocalization
    @ObservedObject var efi: EFIMountModel
    @State private var configURL: URL?
    @State private var original = Data()
    @State private var arguments = ""
    @State private var changes: [ForbiddenWiFiOption: Bool] = [:]
    @State private var message = ""
    private var chinese: Bool { localization.resolvedLanguage == .chinese }
    private let guid = "7C436110-AB2A-4BBB-A880-FE41995C9F82"

    var body: some View {
        Divider().padding(.vertical, 8)
        VStack(alignment: .leading, spacing: 16) {
            Text(chinese ? "网卡功能 · ForbiddenItlwm" : "Network features · ForbiddenItlwm")
                .font(.headline)
            Text(chinese
                 ? "适用于 ForbiddenItlwm 0.7.0-beta.2 及以上版本。以下显示所选 EFI 的启动配置，保存后需重启生效。Wi-Fi 6、WPA3 和开盖恢复仅适用于 Tahoe / Sequoia 驱动。"
                 : "For ForbiddenItlwm 0.7.0-beta.2 or later. These are the selected EFI's boot settings; restart after saving. Wi-Fi 6, WPA3 and lid wake require the Tahoe / Sequoia driver.")
                .font(.caption).foregroundStyle(.secondary)
            if let configURL {
                HStack(spacing: 16) {
                    Text(chinese ? "配置文件" : "Configuration")
                    Spacer(minLength: 16)
                    Text(configURL.path)
                        .lineLimit(1).truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(configURL.path)
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(ForbiddenWiFiOption.allCases) { option in
                    HStack(spacing: 20) {
                        Text(title(option))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Toggle(title(option), isOn: Binding(
                            get: { changes[option] ?? option.enabled(in: arguments) },
                            set: { changes[option] = $0 }
                        ))
                        .labelsHidden().toggleStyle(.switch)
                        .fixedSize()
                    }
                    .padding(.vertical, 10)
                    .disabled(configURL == nil || efi.isBusy)
                    if option != ForbiddenWiFiOption.allCases.last {
                        Divider()
                    }
                }
            }
            Text(chinese ? "AirDrop 还需要单独配置 BTLEAdvFixup；此处不修改蓝牙参数或安装驱动。" : "AirDrop also requires BTLEAdvFixup configured separately. These controls do not install drivers or change Bluetooth settings.")
                .font(.caption).foregroundStyle(.secondary)
            Button(chinese ? "保存到所选 EFI" : "Save to selected EFI", systemImage: "square.and.arrow.down") { save() }
                .buttonStyle(.bordered)
                .disabled(configURL == nil || changes.isEmpty || efi.isBusy)
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
        }
        .onChange(of: efi.mountPoint, initial: true) { _, mount in
            if let mount {
                load(URL(fileURLWithPath: mount).appendingPathComponent("EFI/OC/config.plist"))
            } else {
                configURL = nil
                changes = [:]
                message = chinese ? "请使用页面上方的按钮挂载 EFI，挂载后自动读取。" : "Mount EFI using the button above to read its configuration automatically."
            }
        }
    }

    private func title(_ option: ForbiddenWiFiOption) -> String {
        switch option {
        case .airDrop: chinese ? "AirDrop 无线支持" : "AirDrop Wi-Fi support"
        case .scheduler: chinese ? "AirDrop 时隙调度" : "AirDrop scheduling"
        case .multiplePeers: chinese ? "AirDrop 多设备支持" : "AirDrop multi-device support"
        case .wifi6: "Wi-Fi 6 (802.11ax)"
        case .wpa3: "WPA3-Personal"
        case .lidWake: chinese ? "开盖时提前恢复 Wi-Fi" : "Restore Wi-Fi early on lid open"
        }
    }

    private func parse(_ data: Data) throws -> (root: [String: Any], nvram: [String: Any], add: [String: Any], apple: [String: Any]) {
        guard let root = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              root["Kernel"] is [String: Any],
              let nvram = root["NVRAM"] as? [String: Any],
              let add = nvram["Add"] as? [String: Any],
              let apple = add[guid] as? [String: Any], apple["boot-args"] is String else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return (root, nvram, add, apple)
    }

    private func load(_ url: URL) {
        do {
            let data = try Data(contentsOf: url)
            let parsed = try parse(data)
            let args = parsed.apple["boot-args"] as! String
            guard !args.split(whereSeparator: { $0.isWhitespace }).contains("-itlawdlnodefaults") else {
                message = chinese ? "此配置关闭了上游默认功能集，暂不支持编辑。" : "This configuration disables upstream defaults and cannot be edited here."
                configURL = nil
                return
            }
            original = data
            arguments = args
            configURL = url
            changes = [:]
            message = ""
        } catch {
            configURL = nil
            message = error.localizedDescription
        }
    }

    private func save() {
        guard let url = configURL else { return }
        do {
            guard try Data(contentsOf: url) == original else { throw CocoaError(.fileWriteFileExists) }
            var parsed = try parse(original)
            var next = arguments
            for option in ForbiddenWiFiOption.allCases {
                if let value = changes[option], value != option.enabled(in: arguments) {
                    next = option.applying(value, to: next)
                }
            }
            parsed.apple["boot-args"] = next
            parsed.add[guid] = parsed.apple
            parsed.nvram["Add"] = parsed.add
            parsed.root["NVRAM"] = parsed.nvram
            let bytes = try PropertyListSerialization.data(fromPropertyList: parsed.root, format: .xml, options: 0)
            let backup = url.appendingPathExtension("backup-" + UUID().uuidString)
            try original.write(to: backup, options: .withoutOverwriting)
            try bytes.write(to: url, options: .atomic)
            guard try Data(contentsOf: url) == bytes else { throw CocoaError(.fileWriteUnknown) }
            original = bytes
            arguments = next
            changes = [:]
            message = chinese ? "已保存并备份。请重启并从所选 EFI 启动。" : "Saved with a backup. Restart using the selected EFI."
        } catch {
            message = (chinese ? "未能完成保存，请卸载并重新挂载 EFI 后重试：" : "Save did not complete. Unmount and mount EFI again before retrying: ") + error.localizedDescription
        }
    }
}
