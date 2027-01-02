import AppKit
import Foundation
import PowerServiceProtocol

@MainActor
enum OpenCoreDriverInstaller {
    enum Driver: CaseIterable, Hashable {
        case ec, cores, power, wifi

        nonisolated var bundledIdentifier: String? {
            switch self {
            case .ec: "org.shenying.msiecbridge"
            case .cores: "io.github.rodgod-rr.IntelHybridCores"
            case .power: "org.anv1552.HybridPM"
            case .wifi: nil
            }
        }

        var names: [String] {
            switch self {
            case .ec: ["MSIECBridge.kext"]
            case .cores: ["IntelHybridCores.kext"]
            case .power: ["HybridPM.kext"]
            case .wifi: ["AirportItlwm.kext", "EricAirportItlwm.kext", "ForbiddenItlwm.kext", "AirportMtkWlan.kext", "WTLWireless.kext",
                         "itlwm.kext", "KGPAirportItlwm.kext", "ContinuityAirportItlwm.kext", "YYavicWiFi.kext"]
            }
        }
    }

    struct WiFiAdapter {
        let vendorID: String
        let deviceID: String
        let name: String

        @MainActor
        func recommendations(macOS version: OperatingSystemVersion) -> [(name: String, repository: String, note: String)] {
            let macOS = version.majorVersion
            switch (vendorID, deviceID) {
            case ("14c3", "7961"), ("14c3", "0608"), ("14c3", "7922"), ("14c3", "0616"):
                guard macOS == 26 || (macOS == 15 && version.minorVersion >= 2) else { return [] }
                return [("AirportMtkWlan", "Arxusion/AirportMtkWlan", macOS == 26
                    ? bilingual("AirDrop：需要完整版及兼容的蓝牙。", "AirDrop requires the Full Suite and compatible Bluetooth.")
                    : bilingual("使用 Sequoia 15.2+ 版本，仅推荐 Wi-Fi。", "Use the Sequoia 15.2+ build for Wi-Fi."))]
            case ("14c3", "7925"), ("14c3", "0717"):
                guard macOS == 15 || macOS == 26 else { return [] }
                return [("WTLWireless", "watchthelight-labs/WTLWireless",
                         bilingual("选择对应的系统版本；不推荐用于 AirDrop。", "Choose the matching macOS build; not recommended for AirDrop."))]
            case ("8086", "2723"), ("8086", "2725"), ("8086", "7a70"), ("8086", "272b"),
                 ("8086", "24f3"), ("8086", "24fd"), ("8086", "272d"):
                if macOS == 26 {
                    return [("Eric-AirportItlwm", "Ersiter/Eric-AirportItlwm",
                             bilingual("确认具体型号与版本；AirDrop 为实验性。", "Check the exact model and build; AirDrop is experimental."))]
                }
                return [("OpenIntelWireless / itlwm", "OpenIntelWireless/itlwm",
                         bilingual("按系统选择发行版；itlwm 搭配 HeliPort。", "Select a release for this macOS version; use HeliPort with itlwm."))]
            case ("14e4", "43a0") where macOS == 26:
                return [("WiFiTahoeBridge", "hamedafra/WiFiTahoeBridge",
                         bilingual("Tahoe 社区方案；AirDrop 需要可用的蓝牙。", "Community Tahoe solution; AirDrop requires working Bluetooth."))]
            case ("17cb", "1103") where macOS == 26:
                return [("WCN6855-macOS", "tianang051-art/WCN6855-macOS",
                         bilingual("AirDrop 仅限上游验证的 Tahoe 构建及硬件。", "AirDrop is limited to upstream-verified Tahoe builds and hardware."))]
            case ("17cb", "1107") where macOS == 26:
                return [("WCN7850-macOS", "Marc051297/WCN7850-macOS",
                         bilingual("实验性 AirDrop；确认蓝牙型号及依赖。", "Experimental AirDrop; check the Bluetooth model and dependencies."))]
            case ("10ec", "b852"), ("10ec", "b85b"), ("10ec", "c852"):
                return [("AirPort_RTW89", "FranciumOS-org/Airport_RTW89",
                         bilingual("按系统构建核对支持；AirDrop 为实验性。", "Check the supported macOS builds; AirDrop is experimental."))]
            case ("10ec", "b822"), ("10ec", "c822"), ("10ec", "c821"):
                return [("AirPort_RTW88", "xnoah222/Airport_RTW88",
                         bilingual("按系统版本核对 Wi-Fi 支持；无 AirDrop 推荐。", "Check Wi-Fi support for this macOS version; no AirDrop recommendation."))]
            default: return []
            }
        }
    }

    nonisolated static func detectWiFiAdapter() -> WiFiAdapter? {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
        task.arguments = ["-a", "-r", "-c", "IOPCIDevice", "-d", "1"]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0,
              let devices = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]] else { return nil }
        let wireless = devices.filter { ($0["class-code"] as? Data) == Data([0, 0x80, 2, 0]) }
        guard wireless.count == 1, let device = wireless.first,
              let vendor = device["vendor-id"] as? Data, vendor.count >= 2,
              let product = device["device-id"] as? Data, product.count >= 2 else { return nil }
        let vendorID = String(format: "%02x%02x", vendor[1], vendor[0])
        let deviceID = String(format: "%02x%02x", product[1], product[0])
        let models = ["7a70": "Intel Wi-Fi 6E AX211", "2725": "Intel Wi-Fi 6E AX210", "2723": "Intel Wi-Fi 6 AX200"]
        let mediaTek = ["7961": "MT7921", "0608": "RZ608", "7922": "MT7922", "0616": "RZ616",
                        "7925": "MT7925", "0717": "RZ717", "7902": "MT7902"]
        let vendors = ["14c3": "MediaTek", "14e4": "Broadcom", "10ec": "Realtek", "17cb": "Qualcomm"]
        let name = vendorID == "8086" ? models[deviceID] ?? "Intel Wi-Fi"
            : [vendors[vendorID] ?? "PCI Wi-Fi", vendorID == "14c3" ? mediaTek[deviceID] : nil]
                .compactMap { $0 }.joined(separator: " ")
        return WiFiAdapter(vendorID: vendorID, deviceID: deviceID, name: name)
    }

    static func compatibleWiFiDrivers(for adapter: WiFiAdapter) -> [String] {
        return Driver.wifi.names.reversed().filter { name in
            guard !WiFiDriverDownload.sources(for: name).isEmpty else { return false }
            if name == "YYavicWiFi.kext" { return adapter.vendorID == "14c3" && ["7922", "0616"].contains(adapter.deviceID) }
            if name == "KGPAirportItlwm.kext" { return adapter.vendorID == "8086" && ["272b", "a840", "7740", "4d40"].contains(adapter.deviceID) }
            if name == "AirportMtkWlan.kext" { return adapter.vendorID == "14c3" && ["7961", "0608", "7922", "0616"].contains(adapter.deviceID) }
            if name == "WTLWireless.kext" { return adapter.vendorID == "14c3" && ["7925", "0717"].contains(adapter.deviceID) }
            if name == "EricAirportItlwm.kext" {
                return adapter.vendorID == "8086" && ["272b", "a840", "7740", "4d40", "2725", "2726", "7a70", "7af0", "51f0", "51f1", "54f0", "7f70", "2729", "7e40", "2723", "2720", "02f0", "06f0", "34f0", "3df0", "4df0", "43f0", "a0f0"].contains(adapter.deviceID)
            }
            return adapter.vendorID == "8086" &&
                ["2723", "2725", "7a70", "51f0", "54f0", "a0f0", "43f0", "06f0", "02f0"].contains(adapter.deviceID)
        }
    }

    private static func matches(_ adapter: WiFiAdapter, info: [String: Any]) -> Bool {
        guard let pciID = UInt32(adapter.deviceID + adapter.vendorID, radix: 16) else { return false }
        let personalities = info["IOKitPersonalities"] as? [String: [String: Any]] ?? [:]
        return personalities.values.contains { personality in
            ["IOPCIMatch", "IOPCIPrimaryMatch"].contains { key in
                (personality[key] as? String ?? "").lowercased().split(whereSeparator: \.isWhitespace).contains { token in
                    let parts = token.split(separator: "&", omittingEmptySubsequences: false)
                    guard let value = UInt32(parts[0].dropFirst(2), radix: 16), parts[0].hasPrefix("0x") else { return false }
                    if parts.count == 1 { return pciID == value }
                    guard parts.count == 2, parts[1].hasPrefix("0x"),
                          let mask = UInt32(parts[1].dropFirst(2), radix: 16), mask & 0xffff == 0xffff else { return false }
                    return pciID & mask == value & mask
                }
            }
        }
    }

    nonisolated static func loadedDriverVersions() -> [Driver: String] {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/kmutil")
        process.arguments = ["showloaded", "--list-only"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [:] }
        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return [:] }
        var versions: [Driver: String] = [:]
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            for driver in Driver.allCases {
                let identifiers = driver.bundledIdentifier.map { [$0] }
                    ?? ["org.forbiddenitlwm.ForbiddenItlwm", "com.zxystd.AirportItlwm"]
                guard let index = fields.firstIndex(where: { identifiers.contains(String($0)) }) else { continue }
                let next = fields.index(after: index)
                let token = next < fields.endIndex ? fields[next] : ""
                versions[driver] = token.first == "(" && token.last == ")" ? String(token.dropFirst().dropLast()) : ""
            }
        }
        return versions
    }

    static func installedDrivers(at location: URL) -> Set<Driver>? {
        guard let names = enabledKexts(at: location, requireFiles: true) else { return nil }
        return Set(Driver.allCases.filter { driver in
            driver.names.contains { names.contains($0.lowercased()) }
        })
    }

    static func wifiConfiguration(at location: URL) -> (url: URL, enabled: [String], installed: [String])? {
        guard let (_, config) = locateOpenCoreConfig(from: location),
              let enabled = enabledKexts(at: config, requireFiles: false),
              let installed = enabledKexts(at: config, requireFiles: true) else { return nil }
        let names = Driver.wifi.names
        return (config, names.filter { enabled.contains($0.lowercased()) },
                names.filter { installed.contains($0.lowercased()) })
    }

    private static func enabledKexts(at location: URL, requireFiles: Bool) -> Set<String>? {
        guard let (oc, config) = locateOpenCoreConfig(from: location),
              let data = try? Data(contentsOf: config),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let kernel = plist["Kernel"] as? [String: Any],
              let entries = kernel["Add"] as? [[String: Any]] else { return nil }
        return Set(entries.compactMap { entry in
                guard let path = entry["BundlePath"] as? String,
                      Driver.allCases.flatMap(\.names).contains(where: { $0.caseInsensitiveCompare(path) == .orderedSame }),
                      entry["Enabled"] as? Bool == true else { return nil }
                if !requireFiles { return path.lowercased() }
                guard
                      entry["PlistPath"] as? String == "Contents/Info.plist",
                      let executable = entry["ExecutablePath"] as? String,
                      executable.hasPrefix("Contents/MacOS/"),
                      !executable.split(separator: "/").contains("..") else { return nil }
                let bundle = oc.appendingPathComponent("Kexts").appendingPathComponent(path)
                return FileManager.default.fileExists(atPath: bundle.appendingPathComponent("Contents/Info.plist").path)
                    && FileManager.default.isExecutableFile(atPath: bundle.appendingPathComponent(executable).path)
                    ? path.lowercased() : nil
        })
    }

    private static let bluetoothKextNames: Set<String> = [
        "intelbluetoothfirmware.kext", "intelbtpatcher.kext", "bluetoolfixup.kext",
        "intelbluetoothinjector.kext", "airportmtkbtfw.kext", "airportmtkbtpatcher.kext",
        "simplemtkbtfw.kext", "simplemtkbtpatcher.kext", "mtkwirelessbt.kext",
        "brcmfirmwaredata.kext", "brcmfirmwarerepo.kext", "brcmpatchram2.kext",
        "brcmpatchram3.kext", "brcmbluetoothinjector.kext", "btleadvfixup.kext",
        "mtkbt.kext", "legionbtfix.kext"
    ]

    static func install(_ driver: Driver = .ec, onInstalled: (URL) -> Void = { _ in }, wifiDriverName: String? = nil,
                        downloads: [String: URL] = [:]) -> String {
        if driver == .cores || driver == .power {
            guard (try? HybridSysctl.string("kern.osversion")) == "25G342" else {
                return bilingual("未验证此 macOS 构建的驱动兼容性。EFI 未修改。",
                                 "Driver compatibility is not verified for this macOS build. EFI was not changed.")
            }
        }
        if driver == .wifi {
            guard let adapter = detectWiFiAdapter(), let wifiDriverName,
                  compatibleWiFiDrivers(for: adapter).contains(wifiDriverName) else {
                return bilingual("未找到与网卡和当前系统匹配的内置驱动。EFI 未修改。",
                                 "No bundled driver matches this adapter and macOS version. EFI was not changed.")
            }
        }
        let source = driver == .wifi ? downloads[wifiDriverName ?? ""] : bundledKextURL(name: driver.names[0])
        guard let source, driver.names.contains(source.lastPathComponent),
              let data = try? Data(contentsOf: source.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let identity = info["CFBundleIdentifier"] as? String, !identity.isEmpty,
              let executable = info["CFBundleExecutable"] as? String, !executable.isEmpty,
              !executable.contains("/"), executable != ".", executable != "..",
              let driverVersion = info["CFBundleShortVersionString"] as? String, !driverVersion.isEmpty,
              FileManager.default.isExecutableFile(atPath: source.appendingPathComponent("Contents/MacOS/\(executable)").path),
              driver != .ec || (identity == "org.shenying.msiecbridge" && executable == "MSIECBridge") else {
            return bilingual("驱动缺失或 Kext 信息无效，EFI 未修改。", "Missing driver or invalid Kext metadata. EFI was not changed.")
        }
        if driver == .wifi {
            guard let adapter = detectWiFiAdapter(), matches(adapter, info: info) else {
                return bilingual("下载的驱动不匹配本机 PCI ID。EFI 未修改。", "The downloaded driver does not match this PCI ID. EFI was not changed.")
            }
        }
        let panel = NSOpenPanel()
        panel.title = t("choose_opencore_config_plist_or_efi_folder")
        panel.message = t("select_efi_oc_config_plist_an_efi_volume_or_an_efi_oc_folder_mount_efi")
        panel.prompt = t("choose")
        panel.directoryURL = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.treatsFilePackagesAsDirectories = true
        guard panel.runModal() == .OK, let selected = panel.url else { return "已取消。" }

        guard let (oc, configURL) = locateOpenCoreConfig(from: selected) else {
            return bilingual(
                "在所选位置找不到 config.plist。\n\n你选的是：\(selected.path)\n\n请在文件选择窗口进入已挂载的 EFI 分区，直接选择 EFI/OC/config.plist。",
                "Could not find config.plist at the selected location.\n\nSelected: \(selected.path)\n\nIn the file picker, open the mounted EFI partition and select EFI/OC/config.plist."
            )
        }
        let kextURL = oc.appendingPathComponent("Kexts/\(source.lastPathComponent)", isDirectory: true)
        guard source.resolvingSymlinksInPath().standardizedFileURL != kextURL.resolvingSymlinksInPath().standardizedFileURL else {
            return bilingual("请选择 EFI 之外的 Kext 副本。", "Select a Kext copy outside the target EFI.")
        }

        let confirm = NSAlert()
        let bluetoothNames: [String]
        switch source.lastPathComponent {
        case "WTLWireless.kext":
            bluetoothNames = ["BlueToolFixup.kext"] +
                (ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26 ? ["LegionBtFix.kext"] : [])
        case "YYavicWiFi.kext": bluetoothNames = ["BlueToolFixup.kext"]
        case "AirportMtkWlan.kext": bluetoothNames = ["AirportMtkBtFw.kext", "AirportMtkBtPatcher.kext"]
        case "AirportItlwm.kext", "EricAirportItlwm.kext", "ForbiddenItlwm.kext", "itlwm.kext",
             "KGPAirportItlwm.kext", "ContinuityAirportItlwm.kext":
            bluetoothNames = ["IntelBluetoothFirmware.kext", "IntelBTPatcher.kext", "BlueToolFixup.kext"]
        default: bluetoothNames = []
        }
        let bluetooth = bluetoothNames.compactMap { downloads[$0] }
        guard bluetooth.count == bluetoothNames.count else {
            return bilingual("所选 EFI 需要完整的蓝牙依赖，请选回原 EFI 或重新下载安装。EFI 未修改。",
                             "The selected EFI needs all Bluetooth dependencies. Select the original EFI or download the full installation. EFI was not changed.")
        }
        let previous = try? Data(contentsOf: configURL)
        let conflicting = driver == .wifi ? wifiConfiguration(at: configURL)?.enabled.filter { $0 != source.lastPathComponent } ?? [] : []
        confirm.alertStyle = .warning
        confirm.messageText = t("modify_opencore_efi")
        confirm.informativeText = "\(source.lastPathComponent) \(driverVersion)\n\(oc.path)\n\n" + bilingual(
            "将备份配置及同名驱动，并在 OpenCore 中启用此 Kext。请确认版本和依赖适用于目标系统，并保留可启动的备用 EFI。重启后生效。",
            "Back up the configuration and any same-name driver, then enable this Kext in OpenCore. Confirm compatibility and dependencies, and keep a bootable backup EFI. A restart is required.")
        if driver == .wifi && !conflicting.isEmpty {
            let names = conflicting.joined(separator: ", ")
            confirm.informativeText += "\n\n" + bilingual("将备份并移除旧驱动及其条目：\(names)", "Will back up and remove old drivers and their entries: \(names)")
        }
        if !bluetooth.isEmpty {
            confirm.informativeText += "\n\n" + bilingual("替换蓝牙驱动并备份旧组件：", "Replace Bluetooth drivers and back up old components: ") + bluetoothNames.joined(separator: ", ")
            if source.lastPathComponent == "YYavicWiFi.kext" {
                confirm.informativeText += "\n\n" + bilingual(
                    "YYavicWiFi：仍需按上游说明安装系统蓝牙固件，并确认 USB 端口已设为内置。",
                    "YYavicWiFi: follow the upstream system Bluetooth firmware setup and verify the USB port is mapped as internal.")
            }
        } else if driver == .wifi {
            confirm.informativeText += "\n\n" + bilingual("保留所选 EFI 的蓝牙配置。", "Keep the selected EFI's Bluetooth configuration.")
        }
        confirm.addButton(withTitle: driver == .wifi ? bilingual("备份并替换", "Back Up and Replace") : t("back_up_and_install"))
        confirm.addButton(withTitle: t("cancel"))
        guard confirm.runModal() == .alertFirstButtonReturn else { return "已取消，EFI 未修改。" }

        do {
            guard let previous, try Data(contentsOf: configURL) == previous else { throw InstallerError.invalidConfig }
            let result = try install(into: oc, configURL: configURL, sourceKext: source, destinationKext: kextURL,
                                     executable: executable, driver: driver, expectedConfig: previous, bluetooth: bluetooth)
            if installedDrivers(at: configURL)?.contains(driver) == true { onInstalled(configURL) }
            return result
        } catch {
            return bilingual("安装失败：", "Installation failed: ") + translated(error.localizedDescription)
        }
    }

    static func bundledUpdate(for driver: Driver, at location: URL?, loadedVersion: String?)
        -> (installed: String, bundled: String)? {
        let name = driver.names[0]
        guard let identifier = driver.bundledIdentifier,
              let bundled = bundledKextURL(name: name) else { return nil }
        func version(at bundle: URL) -> (build: String, display: String)? {
            guard let data = try? Data(contentsOf: bundle.appendingPathComponent("Contents/Info.plist")),
                  let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  info["CFBundleIdentifier"] as? String == identifier,
                  let build = info["CFBundleVersion"] as? String else { return nil }
            return (build, info["CFBundleShortVersionString"] as? String ?? build)
        }
        let old: (build: String, display: String)?
        if let location, let (oc, _) = locateOpenCoreConfig(from: location) {
            old = version(at: oc.appendingPathComponent("Kexts/\(name)"))
        } else {
            old = loadedVersion.map { ($0, $0) }
        }
        guard let old, let new = version(at: bundled),
              [old.build, new.build].allSatisfy({ $0.range(of: #"^[0-9]+(\.[0-9]+)*$"#, options: .regularExpression) != nil }),
              old.build.compare(new.build, options: .numeric) == .orderedAscending else { return nil }
        if old.display == old.build && new.display != new.build || old.display == new.display {
            return ("\(old.display == old.build ? "" : "\(old.display) · ")\(bilingual("构建", "Build")) \(old.build)",
                    "\(new.display) · \(new.build)")
        }
        return (old.display, new.display)
    }

    static func wifiVersion(at location: URL, name: String) -> String? {
        guard let config = wifiConfiguration(at: location), config.installed.contains(name) else { return nil }
        let url = config.url.deletingLastPathComponent().appendingPathComponent("Kexts/\(name)/Contents/Info.plist")
        guard let data = try? Data(contentsOf: url),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return info["CFBundleShortVersionString"] as? String
    }

    private static func locateOpenCoreConfig(from selected: URL) -> (oc: URL, config: URL)? {
        let fm = FileManager.default
        if selected.lastPathComponent == "config.plist", fm.fileExists(atPath: selected.path) {
            return (selected.deletingLastPathComponent(), selected)
        }

        let candidates: [URL]
        if selected.lastPathComponent == "OC" {
            candidates = [selected]
        } else {
            candidates = [
                selected.appendingPathComponent("EFI/OC", isDirectory: true),
                selected.appendingPathComponent("OC", isDirectory: true),
                selected
            ]
        }
        for oc in candidates {
            let config = oc.appendingPathComponent("config.plist")
            if fm.fileExists(atPath: config.path) { return (oc, config) }
        }
        return nil
    }

    private static func bundledKextURL(name: String) -> URL? {
        let fileManager = FileManager.default
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent(name, isDirectory: true),
            Bundle.module.url(forResource: "Resources", withExtension: nil)?.appendingPathComponent(name)
        ].compactMap { $0 }
        return candidates.first { fileManager.fileExists(atPath: $0.appendingPathComponent("Contents/Info.plist").path) }
    }

    private static func install(into oc: URL, configURL: URL, sourceKext: URL, destinationKext: URL,
                                executable: String, driver: Driver, expectedConfig: Data, bluetooth: [URL]) throws -> String {
        let fm = FileManager.default
        let configData = try Data(contentsOf: configURL)
        guard configData == expectedConfig else { throw InstallerError.invalidConfig }
        var format = PropertyListSerialization.PropertyListFormat.xml
        guard var config = try PropertyListSerialization.propertyList(from: configData, options: [.mutableContainersAndLeaves], format: &format) as? [String: Any],
              var kernel = config["Kernel"] as? [String: Any],
              var add = kernel["Add"] as? [[String: Any]] else {
            throw InstallerError.invalidConfig
        }
        let name = destinationKext.lastPathComponent
        let darwin = ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26
            ? 25 : ProcessInfo.processInfo.operatingSystemVersion.majorVersion + 9
        var replacedWireless = Set(driver.names.map { $0.lowercased() })
        if name == "AirportMtkWlan.kext" {
            replacedWireless.formUnion(["simplemtkwlan.kext", "mtkwireless.kext", "mtkwm.kext"])
        }
        if name == "WTLWireless.kext" {
            replacedWireless.formUnion(["mtkwlan.kext", "mtkwlannative.kext"])
        }
        let matching = add.indices.filter { (add[$0]["BundlePath"] as? String)?.caseInsensitiveCompare(name) == .orderedSame }
        guard matching.count <= 1,
              driver == .wifi || !add.contains(where: {
                  guard let path = $0["BundlePath"] as? String, path.caseInsensitiveCompare(name) != .orderedSame else { return false }
                  return ($0["Enabled"] as? Bool == true) &&
                      driver.names.contains { $0.caseInsensitiveCompare(path) == .orderedSame }
              }) else { throw InstallerError.conflictingEntries }
        if driver == .cores || driver == .power {
            let limit = matching.first ?? add.endIndex
            guard add[..<limit].contains(where: {
                $0["BundlePath"] as? String == "Lilu.kext" && $0["Enabled"] as? Bool == true
            }), fm.fileExists(atPath: oc.appendingPathComponent("Kexts/Lilu.kext/Contents/MacOS/Lilu").path)
            else {
                return bilingual("请先启用 Lilu.kext，并将其排在此驱动前面。EFI 未修改。",
                                 "Enable Lilu.kext and place it before this driver. EFI was not changed.")
            }
        }

        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let configBackup = oc.appendingPathComponent("config.plist.backup-\(stamp)")
        let kextBackup = oc.appendingPathComponent("Kexts/\(name).backup-\(stamp)", isDirectory: true)
        let kextParent = destinationKext.deletingLastPathComponent()
        let btNames = bluetooth.map(\.lastPathComponent)
        var btEntries: [[String: Any]] = []
        if driver == .wifi {
            let comment = "MSI Control: YYavicWiFi MT7922 Bluetooth"
            var patches = kernel["Patch"] as? [[String: Any]] ?? []
            let originalCount = patches.count
            patches.removeAll { $0["Comment"] as? String == comment }
            if name == "YYavicWiFi.kext", darwin == 25 {
                let find = Data(base64Encoded: "gfpcCgAAdIH6XAoAAOs=")!
                let replace = Data(base64Encoded: "gfpcCgAAdIH6XAoAAHQ=")!
                guard let bundle = bluetooth.first(where: { $0.lastPathComponent == "BlueToolFixup.kext" }),
                      let executable = try? Data(contentsOf: bundle.appendingPathComponent("Contents/MacOS/BlueToolFixup")),
                      let match = executable.range(of: find),
                      executable.range(of: find, in: match.upperBound..<executable.endIndex) == nil else {
                    return bilingual("BlueToolFixup 与 YYavicWiFi 的 Tahoe 蓝牙补丁不匹配，EFI 未修改。",
                                     "BlueToolFixup does not match the YYavicWiFi Tahoe Bluetooth patch. EFI was not changed.")
                }
                if !patches.contains(where: {
                    $0["Identifier"] as? String == "as.acidanthera.BlueToolFixup" &&
                    $0["Find"] as? Data == find && $0["Replace"] as? Data == replace &&
                    $0["Enabled"] as? Bool == true && $0["MinKernel"] as? String == "25.0.0" &&
                    $0["MaxKernel"] as? String == ""
                }) {
                    patches.append(["Arch": "x86_64", "Base": "", "Comment": comment, "Count": 1,
                                    "Enabled": true, "Find": find, "Identifier": "as.acidanthera.BlueToolFixup",
                                    "Limit": 0, "Mask": Data(), "MaxKernel": "", "MinKernel": "25.0.0",
                                    "Replace": replace, "ReplaceMask": Data(), "Skip": 0])
                }
                kernel["Patch"] = patches
            } else if patches.count != originalCount {
                kernel["Patch"] = patches
            }
        }
        if !bluetooth.isEmpty {
            guard add.contains(where: { $0["BundlePath"] as? String == "Lilu.kext" && $0["Enabled"] as? Bool == true }),
                  fm.isExecutableFile(atPath: kextParent.appendingPathComponent("Lilu.kext/Contents/MacOS/Lilu").path) else {
                return bilingual("请先启用 Lilu.kext。EFI 未修改。", "Enable Lilu.kext first. EFI was not changed.")
            }
            let plugins = name == "WTLWireless.kext" ? ["WTLWirelessBt.kext"] : []
            for (bundle, path) in bluetooth.map({ ($0, $0.lastPathComponent) }) + plugins.map({ plugin in
                let path = "Contents/PlugIns/\(plugin)"
                return (sourceKext.appendingPathComponent(path), "\(name)/\(path)")
            }) {
                let data = try Data(contentsOf: bundle.appendingPathComponent("Contents/Info.plist"))
                guard let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                      let executable = info["CFBundleExecutable"] as? String, !executable.isEmpty,
                      !executable.contains("/"), fm.isExecutableFile(atPath: bundle.appendingPathComponent("Contents/MacOS/\(executable)").path)
                else { throw InstallerError.invalidConfig }
                btEntries.append(["Arch": "x86_64", "BundlePath": path, "Comment": bundle.lastPathComponent,
                                  "Enabled": true, "ExecutablePath": "Contents/MacOS/\(executable)", "PlistPath": "Contents/Info.plist",
                                  "MinKernel": "\(darwin).0.0", "MaxKernel": "\(darwin).99.99"])
            }
            do {
                let mediaTek = name == "AirportMtkWlan.kext"
                let guid = "7C436110-AB2A-4BBB-A880-FE41995C9F82"
                guard var nvram = config["NVRAM"] as? [String: Any],
                      var nvramAdd = nvram["Add"] as? [String: Any] else { throw InstallerError.invalidConfig }
                var apple = nvramAdd[guid] as? [String: Any] ?? [:]
                let args = (apple["boot-args"] as? String ?? "").split(whereSeparator: \.isWhitespace)
                let cleaned = args.filter { !$0.hasPrefix("bt_pcie_srs=") && !$0.hasPrefix("bt-transport-override=") }
                if mediaTek || cleaned != args {
                    apple["boot-args"] = (cleaned + (mediaTek ? ["bt_pcie_srs=1", "bt-transport-override=0"] : [])).joined(separator: " ")
                }
                let intelDefaults = ["bluetoothExternalDongleFailed": Data(count: 1),
                                     "bluetoothInternalControllerInfo": Data(count: 14)]
                if !mediaTek {
                    for (key, value) in intelDefaults where apple[key] == nil { apple[key] = value }
                }
                nvramAdd[guid] = apple
                nvram["Add"] = nvramAdd
                var delete = nvram["Delete"] as? [String: Any] ?? [:]
                var keys = delete[guid] as? [String] ?? []
                let refreshed = (mediaTek || cleaned != args ? ["boot-args"] : []) +
                    (mediaTek ? [] : intelDefaults.keys.sorted())
                for key in refreshed where !keys.contains(key) { keys.append(key) }
                delete[guid] = keys
                nvram["Delete"] = delete
                config["NVRAM"] = nvram
            }
        }
        try fm.createDirectory(at: kextParent, withIntermediateDirectories: true)
        try fm.copyItem(at: configURL, to: configBackup)

        var movedOldKext = false
        var copying = false
        var btCopies: [(destination: URL, backup: URL?)] = []
        var removedWireless: [(original: URL, backup: URL)] = []
        do {
            if driver == .wifi {
                let replacedBluetooth = bluetooth.isEmpty ? [] : bluetoothKextNames.subtracting(btNames.map { $0.lowercased() })
                let known = replacedWireless.union(replacedBluetooth)
                for file in try fm.contentsOfDirectory(at: kextParent, includingPropertiesForKeys: nil)
                where known.contains(file.lastPathComponent.lowercased()) &&
                    file.lastPathComponent.caseInsensitiveCompare(name) != .orderedSame {
                    let backup = file.appendingPathExtension("backup-\(stamp)")
                    try fm.moveItem(at: file, to: backup)
                    removedWireless.append((file, backup))
                }
            }
            if fm.fileExists(atPath: destinationKext.path) {
                try fm.moveItem(at: destinationKext, to: kextBackup)
                movedOldKext = true
            }
            copying = true
            try fm.copyItem(at: sourceKext, to: destinationKext)
            if driver == .ec { try signAndVerify(destinationKext) }

            var entry: [String: Any] = matching.first.map { add[$0] } ?? [
                "Arch": "x86_64",
                "Comment": name,
                "Enabled": true,
                "MaxKernel": "",
                "MinKernel": "",
                "PlistPath": "Contents/Info.plist"
            ]
            entry["BundlePath"] = name
            entry["ExecutablePath"] = "Contents/MacOS/\(executable)"
            entry["PlistPath"] = "Contents/Info.plist"
            entry["Enabled"] = true
            if driver == .wifi {
                entry["MinKernel"] = "\(darwin).0.0"
                entry["MaxKernel"] = "\(darwin).99.99"
            }
            if let index = matching.first { add[index] = entry } else { add.append(entry) }
            if driver == .wifi {
                add.removeAll { row in
                    guard let path = row["BundlePath"] as? String else { return false }
                    return path.caseInsensitiveCompare(name) != .orderedSame &&
                        (replacedWireless.contains(path.split(separator: "/").first.map { $0.lowercased() } ?? "") ||
                         (!bluetooth.isEmpty && bluetoothKextNames.contains(path.split(separator: "/").first.map { $0.lowercased() } ?? "")))
                }
            }
            for bundle in bluetooth {
                let destination = kextParent.appendingPathComponent(bundle.lastPathComponent)
                let backup = destination.appendingPathExtension("backup-\(stamp)")
                let exists = fm.fileExists(atPath: destination.path)
                if exists { try fm.moveItem(at: destination, to: backup) }
                btCopies.append((destination, exists ? backup : nil))
                try fm.copyItem(at: bundle, to: destination)
            }
            add.removeAll { row in
                guard let path = row["BundlePath"] as? String else { return false }
                return btEntries.contains { ($0["BundlePath"] as? String)?.caseInsensitiveCompare(path) == .orderedSame }
            }
            add.append(contentsOf: btEntries)
            kernel["Add"] = add
            config["Kernel"] = kernel
            let updated = try PropertyListSerialization.data(fromPropertyList: config, format: format, options: 0)
            try updated.write(to: configURL, options: .atomic)
            if driver == .ec { UserDefaults.standard.set(true, forKey: "mcontrol.ecConfiguredByApp") }
            return "\(name)\n\n" + bilingual("已安装到 EFI，重启后生效。配置备份：", "Installed to EFI. Restart to apply. Configuration backup: ")
                + ([configBackup] + (movedOldKext ? [kextBackup] : []) + removedWireless.map(\.backup) + btCopies.compactMap(\.backup)).map(\.path).joined(separator: "\n")
        } catch {
            for (destination, backup) in btCopies.reversed() {
                if fm.fileExists(atPath: destination.path) { try? fm.removeItem(at: destination) }
                if let backup { try? fm.moveItem(at: backup, to: destination) }
            }
            if copying && fm.fileExists(atPath: destinationKext.path) { try? fm.removeItem(at: destinationKext) }
            if movedOldKext { try? fm.moveItem(at: kextBackup, to: destinationKext) }
            for (original, backup) in removedWireless.reversed() {
                try? fm.moveItem(at: backup, to: original)
            }
            throw error
        }
    }

    private static func signAndVerify(_ kext: URL) throws {
        // Desktop/workspace copies can carry FinderInfo/resource-fork metadata;
        // codesign rejects those attributes on a bundle.
        try run("/usr/bin/xattr", ["-cr", kext.path])
        try run("/usr/bin/codesign", ["--force", "--deep", "--sign", "-", "--timestamp=none", kext.path])
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "--verbose=2", kext.path])
    }

    private static func run(_ path: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let errors = Pipe()
        process.standardError = errors
        try process.run()
        let message = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw InstallerError.commandFailed(message.isEmpty ? path : message) }
    }

    private enum InstallerError: LocalizedError {
        case invalidConfig
        case conflictingEntries
        case commandFailed(String)

        var errorDescription: String? {
            switch self {
            case .invalidConfig: "config.plist 无法解析，未能安全更新。原文件保留且已生成备份。"
            case .conflictingEntries: "Kernel → Add 存在重复或冲突的驱动条目，EFI 未修改。"
            case let .commandFailed(message): "签名或签名校验失败：\(message)"
            }
        }
    }
}
