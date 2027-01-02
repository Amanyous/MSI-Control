import SwiftUI
import AppKit
import PowerServiceProtocol

struct ForbiddenWiFiSettings<DriverDetails: View>: View {
    @EnvironmentObject private var localization: AppLocalization
    @ObservedObject var efi: EFIMountModel
    let installed: Bool?
    let adapter: OpenCoreDriverInstaller.WiFiAdapter?
    let compatibleDrivers: [String]
    @Binding var driverName: String
    let target: URL?
    let revision: Int
    let onInstall: () -> Void
    @ViewBuilder var driverDetails: () -> DriverDetails
    @State private var configURL: URL?
    @State private var original = Data()
    @State private var arguments = ""
    @State private var changes: [ForbiddenWiFiOption: Bool] = [:]
    @State private var message = ""
    @State private var activeDriver: String?
    @State private var status = ""
    private var chinese: Bool { localization.resolvedLanguage == .chinese }
    private let guid = "7C436110-AB2A-4BBB-A880-FE41995C9F82"
    private var options: [ForbiddenWiFiOption] {
        switch activeDriver {
        case "AirportItlwm.kext": [.wifi6]
        case "EricAirportItlwm.kext": [.ericAWDL, .ericHE, .ericTransition, .ericLogging]
        case "ForbiddenItlwm.kext": [.airDrop, .scheduler, .multiplePeers, .wifi6, .wpa3, .lidWake]
        case "AirportMtkWlan.kext": [.mtkRecovery, .mtkSleep]
        case "WTLWireless.kext": [.wtlNative]
        default: []
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(bilingual("基础驱动", "Driver")).font(.subheadline.weight(.semibold))
            LabeledContent(bilingual("EFI 无线驱动", "EFI Wireless Driver"), value: status)
            if let adapter {
                LabeledContent(chinese ? "检测到网卡" : "Detected Adapter", value: "\(adapter.name) (\(adapter.vendorID):\(adapter.deviceID))")
                if let name = compatibleDrivers.first, compatibleDrivers.count == 1 {
                    LabeledContent(bilingual("目标驱动", "Target Driver"), value: name)
                } else if !compatibleDrivers.isEmpty {
                    driverPicker(bilingual("目标驱动", "Target Driver"), selection: $driverName) {
                        ForEach(compatibleDrivers, id: \.self) { name in
                            Text({
                                switch name {
                                case "AirportItlwm.kext": return "Laobamac AirportItlwm"
                                case "EricAirportItlwm.kext": return "Eric AirportItlwm"
                                case "ForbiddenItlwm.kext": return "ForbiddenItlwm"
                                case "AirportMtkWlan.kext": return "AirportMtkWlan"
                                case "WTLWireless.kext": return "WTLWireless"
                                default: return String(name.dropLast(5))
                                }
                            }()).tag(name)
                        }
                    }
                } else {
                    Text(bilingual("此网卡和系统版本没有可替换的驱动。", "No replacement driver is available for this adapter and macOS version."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(chinese ? "无法唯一识别 PCI 无线网卡。" : "Could not identify a single PCI wireless adapter.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            DriverInstallHeading(title: bilingual("驱动替换", "Driver Replacement"),
                                 installed: installed, driver: .wifi, install: onInstall,
                                 installEnabled: compatibleDrivers.contains(driverName))
            if let adapter {
                ForEach(companionProjects(vendor: adapter.vendorID, device: adapter.deviceID), id: \.repo) { project in
                    LabeledContent(project.name) {
                        Link(destination: URL(string: "https://github.com/\(project.repo)")!) {
                            Label(bilingual("项目说明", "Project Documentation"), systemImage: "arrow.up.right.square")
                        }
                        .buttonStyle(.link)
                    }
                }
            }
            driverDetails()
            if let configURL {
                Divider().padding(.vertical, 4)
                LabeledContent(bilingual("配置文件", "Configuration File")) {
                    Text(configURL.path)
                        .monospaced()
                        .lineLimit(1).truncationMode(.middle)
                        .textSelection(.enabled)
                        .help(configURL.path)
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            if !options.isEmpty {
            Divider().padding(.vertical, 4)
            HStack(spacing: 6) {
                Text(bilingual("功能开关", "Features")).font(.subheadline.weight(.semibold))
                if activeDriver == "ForbiddenItlwm.kext" {
                    DriverParameterInfo(title: bilingual("功能开关", "Features"), detail: bilingual(
                        "适用于 ForbiddenItlwm 0.7.0-beta.2 及以上版本。Wi-Fi 6、WPA3 和开盖恢复仅适用于 Tahoe / Sequoia 驱动。",
                        "For ForbiddenItlwm 0.7.0-beta.2 or later. Wi-Fi 6, WPA3 and lid wake require the Tahoe / Sequoia driver."))
                }
            }
            VStack(spacing: 0) {
                ForEach(options) { option in
                    driverSwitch(title(option), isOn: Binding(
                            get: { changes[option] ?? option.enabled(in: arguments) },
                            set: { changes[option] = $0 }
                        ))
                    .padding(.vertical, 10)
                    .disabled(configURL == nil || efi.isBusy)
                    if option != options.last {
                        Divider()
                    }
                }
            }
            }
            if !message.isEmpty { Text(translated(message)).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
            if !options.isEmpty {
                Button(chinese ? "保存到所选 EFI" : "Save to selected EFI", systemImage: "square.and.arrow.down") { save() }
                    .buttonStyle(.borderedProminent)
                    .help(bilingual("保存后重启生效。", "Restart after saving."))
                    .disabled(configURL == nil || changes.isEmpty || efi.isBusy)
                    .padding(.trailing, 16)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                if activeDriver == "ForbiddenItlwm.kext" {
                    Text(bilingual("AirDrop 还需配置 BTLEAdvFixup。", "AirDrop also requires BTLEAdvFixup."))
                        .font(.caption).foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .onChange(of: revision, initial: true) { _, _ in
            configURL = nil
            activeDriver = nil
            changes = [:]
            message = ""
            guard let target, let config = OpenCoreDriverInstaller.wifiConfiguration(at: target) else {
                status = bilingual("未读取", "Not Read")
                message = bilingual("请挂载 EFI 或刷新驱动状态。", "Mount EFI or refresh driver status.")
                return
            }
            status = config.enabled.joined(separator: ", ")
            if config.enabled.isEmpty {
                status = bilingual("未启用", "None Enabled")
            } else if config.enabled.count > 1 {
                status += bilingual("（冲突）", " (Conflict)")
            } else if config.installed != config.enabled {
                status += bilingual("（文件缺失或无效）", " (Missing or Invalid Files)")
            } else {
                activeDriver = config.installed.first
                load(config.url)
            }
        }
    }

    private func companionProjects(vendor: String, device: String) -> [(name: String, repo: String)] {
        switch vendor {
        case "8086":
            var projects = [("HeliPort", "OpenIntelWireless/HeliPort"), ("IntelBTUnified", "laguillo/IntelBTUnified")]
            if device == "2725" {
                projects += [("AX210 AirDrop / AWDL", "kevineduardo/ax210-airdrop-awdl-hackintosh"),
                             ("Intel AX210", "perez987/Intel-AX210-on-Sonoma-Sequoia-Tahoe")]
            }
            if device == "2723" { projects.append(("AX200 Bluetooth", "iceworld009/ax200-bt-macos")) }
            return projects
        case "14c3":
            switch device {
            case "7961", "0608":
                return [("AirportMtk-AWDL", "Arxusion/AirportMtk-AWDL"),
                        ("MT7921 Bluetooth Tahoe", "sl520987456/MT7921-Bluetooth-Tahoe")]
            case "7922", "0616": return [("AirportMtk-AWDL", "Arxusion/AirportMtk-AWDL")]
            case "7925", "0717": return [("WTLLegionBtFix", "watchthelight-labs/WTLLegionBtFix")]
            default: return []
            }
        default: return []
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
        case .ericAWDL: bilingual("实验性 AirDrop / AWDL", "Experimental AirDrop / AWDL")
        case .ericHE: "Wi-Fi 6 / Wi-Fi 7 (HE / EHT)"
        case .ericTransition: bilingual("允许 WPA2 过渡模式", "Allow WPA2 Transition Mode")
        case .ericLogging: bilingual("详细驱动日志", "Verbose Driver Logging")
        case .mtkRecovery: bilingual("自动故障恢复", "Automatic Recovery")
        case .mtkSleep: bilingual("唤醒后重载固件", "Reload Firmware After Wake")
        case .wtlNative: bilingual("原生 Wi-Fi 接口", "Native Wi-Fi Interface")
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
        guard let url = configURL, let activeDriver else { return }
        do {
            guard let config = OpenCoreDriverInstaller.wifiConfiguration(at: url),
                  config.enabled == [activeDriver], config.installed == [activeDriver],
                  try Data(contentsOf: url) == original else { throw CocoaError(.fileWriteFileExists) }
            var parsed = try parse(original)
            var next = arguments
            for option in options {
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
