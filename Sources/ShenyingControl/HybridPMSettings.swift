import PowerServiceProtocol
import SwiftUI

struct HybridPMSettings: View {
    let onApply: () -> Void
    let refreshRevision: Int
    @AppStorage(PerformanceEPPPresets.key) private var savedEPP = ""
    @State private var draftEPP = PerformanceEPPPresets.defaults
    @State private var choice = HybridPMConfiguration()
    @State private var current: HybridPMConfiguration?
    @State private var ready = false
    @State private var busy = false
    @State private var message = ""
    @State private var diagnostics = ""
    @State private var presetsSaved = false
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
        VStack(alignment: .leading, spacing: 12) {
            powerControls
            presets
            driverDiagnostics
            if !message.isEmpty {
                Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .labeledContentStyle(DriverControlRowStyle())
        } label: {
            Text("HybridPM · XE-PM").font(.headline).accessibilityAddTraits(.isHeader)
        }
        .onAppear {
            refresh()
            draftEPP = PerformanceEPPPresets.parse(savedEPP) ?? PerformanceEPPPresets.defaults
        }
        .onChange(of: refreshRevision) { _, _ in
            if !busy { refresh() }
        }
        .onChange(of: choice) { _, selected in apply(selected) }
        .onChange(of: draftEPP) { _, values in
            let encoded = values.map(String.init).joined(separator: ",")
            guard PerformanceEPPPresets.parse(encoded) != nil,
                  values != (PerformanceEPPPresets.parse(savedEPP) ?? PerformanceEPPPresets.defaults) else { return }
            savedEPP = encoded
            presetsSaved = true
        }
    }

    @ViewBuilder private var powerControls: some View {
        LabeledContent(bilingual("电源管理状态", "Power Management Status"), value:
            current == nil ? bilingual("驱动接口不可用，安装后请重启", "Driver unavailable; restart after installation") :
            ready ? bilingual("驱动接口已就绪", "Driver Interface Ready") :
            bilingual("等待驱动初始化或当前内核不支持", "Initializing or Kernel Unsupported"))
        Group {
            toggle(DriverParameterInfo(
                title: bilingual("P 核频率请求修正", "P-core Frequency Request Correction"),
                lead: bilingual("频率监控校准。", "Frequency monitoring calibration."),
                detail: bilingual("修正底层请求频率（P-State）与系统实际读取值之间的偏差，使监控图表展示的数据更贴合真实运行频率。",
                                  "Corrects discrepancies between the requested P-state frequency and system readings so monitoring charts better reflect actual operating frequency.")), value: $choice.hwp)
            toggle(DriverParameterInfo(
                title: bilingual("由处理器自主选择频率", "Hardware Autonomous Frequency"),
                lead: bilingual("HWP 硬件控制模式。", "HWP hardware control mode."),
                detail: bilingual("开启时，由硬件根据实时负载动态调节频率与电压，兼顾能效；关闭时，系统将尝试锁定高频，增加功耗与发热。",
                                  "When enabled, hardware adjusts frequency and voltage dynamically based on load. When disabled, the system attempts to hold a high frequency, increasing power consumption and heat.")), value: $choice.autonomous)
            toggle(DriverParameterInfo(
                title: bilingual("深度空闲 C8 / C10", "Deep Idle C8 / C10"),
                lead: bilingual("深度节能状态。", "Deep power-saving states."),
                detail: bilingual("允许进入更深的空闲状态（C8/C10），可降低空闲功耗，但可能增加唤醒延迟。\n\n此开关仅在本次开机期间生效。",
                                  "Allows deeper idle states (C8/C10), which can reduce idle power but may increase wake latency.\n\nThis switch applies only until restart.")), value: $choice.cstates)
        }
        Group {
            usbIdle(bilingual("蓝牙 USB 空闲", "Bluetooth USB Idle"), value: $choice.bluetoothIdle, maximum: 10000)
            usbIdle(bilingual("摄像头 USB 空闲", "Camera USB Idle"), value: $choice.cameraIdle, maximum: 60000)
        }.disabled(current == nil || !ready || busy)
    }

    private var driverDiagnostics: some View {
        DisclosureGroup(bilingual("驱动状态与功耗上限", "Driver Status and Power Limits")) {
            Text(diagnostics).font(.caption.monospaced()).textSelection(.enabled)
                .help(bilingual("PCI D3 和 HybridPM PL1 为只读；修改 EFI 启动参数后需重启。",
                                "PCI D3 and HybridPM PL1 are read-only here. Restart after changing EFI boot arguments."))
        }
        .disclosureGroupStyle(FullWidthDisclosureStyle())
    }

    private var presets: some View {
        let title = bilingual("性能档位 EPP 预设", "Performance Mode EPP Presets")
        return DisclosureGroup(title) {
            let titles = [bilingual("节能", "Energy Saving"), bilingual("静音", "Quiet"),
                          bilingual("均衡", "Balanced"), bilingual("性能", "Performance"),
                          bilingual("极致", "Extreme")]
            let encoded = draftEPP.map(String.init).joined(separator: ",")
            let valid = PerformanceEPPPresets.parse(encoded) != nil
            ForEach(titles.indices, id: \.self) { index in
                LabeledContent(titles[index]) {
                    TextField(titles[index], value: $draftEPP[index], format: .number.grouping(.never))
                        .labelsHidden().multilineTextAlignment(.trailing).monospacedDigit().frame(width: 72)
                        .help(bilingual("EPP 越低越偏向性能。预设在下次切换性能档位时生效。",
                                        "Lower EPP favors performance. Presets take effect on the next performance mode change."))
                }
            }
            if !valid {
                Text(bilingual("请输入 0–255，且节能、静音、均衡、性能、极致必须依次递减。",
                               "Use 0–255 in strictly descending order from Energy Saving to Extreme."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button(bilingual("恢复默认值", "Restore Defaults")) { draftEPP = PerformanceEPPPresets.defaults }
                    .disabled(draftEPP == PerformanceEPPPresets.defaults)
            }.buttonStyle(.bordered)
            if presetsSaved && savedEPP == encoded {
                Text(bilingual("预设已保存，下次切换性能档位时生效。", "Presets saved. They take effect the next time you switch performance modes."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .disclosureGroupStyle(FullWidthDisclosureStyle(info: DriverParameterInfo(
            title: title,
            lead: bilingual("能效偏好（EPP）。", "Energy Performance Preference (EPP)."),
            detail: bilingual("控制频率调节的倾向性。设定值较高时优先保障低功耗与低温；设定值较低时，处理器将更激进地提升频率以释放极致性能。",
                              "Controls the preference used when adjusting frequency. Higher values favor lower power and temperatures; lower values favor more aggressive frequency increases for performance."))))
    }

    private func toggle(_ info: DriverParameterInfo, value: Binding<Int>) -> some View {
        driverSwitch(info.title, isOn: Binding(get: { value.wrappedValue != 0 },
                                               set: { value.wrappedValue = $0 ? 1 : 0 }),
                     disabled: current == nil || !ready || busy, info: info)
    }

    @ViewBuilder private func usbIdle(_ title: String, value: Binding<Int?>, maximum: Int) -> some View {
        if let duration = value.wrappedValue, let selection = Binding(value) {
            LabeledContent(title) {
                HStack(spacing: 8) {
                    Text("\(duration) ms").monospacedDigit().foregroundStyle(.secondary)
                    Stepper(title, value: selection, in: 0...maximum, step: 100).labelsHidden()
                        .help(bilingual("设为 0 可关闭休眠。设置仅在本次启动期间有效，策略会在后续传输或设备扫描时更新。",
                                        "Set to 0 to disable suspension. Applies to this boot; the policy updates on later transfers or device scans."))
                }
            }
        } else {
            LabeledContent(title, value: bilingual("接口未启用", "Interface Disabled"))
        }
    }

    private func refresh() {
        current = try? HybridPMConfiguration.read()
        if let current { choice = current }
        ready = (try? HybridSysctl.integer("debug.hybridpm.route")) == 1
        diagnostics = ["route", "pcore_hi", "pcore_turbo", "eet_off", "cst", "d3", "pl1_w", "pl1_set", "btidle", "camidle"].map {
            "\($0): " + ((try? HybridSysctl.integer("debug.hybridpm." + $0)).map(String.init) ?? "—")
        }.joined(separator: "\n")
    }

    private func apply(_ selected: HybridPMConfiguration) {
        guard !busy, ready, let current, selected != current else { return }
        busy = true
        message = ""
        Task { @MainActor in
            defer { busy = false; refresh() }
            do {
                let actual = try await Task.detached {
                    try PerformanceAdministrator.control(.hybridPM(selected), as: HybridPMConfiguration.self)
                }.value
                var expected = selected
                expected.epp = actual.epp
                guard actual == expected else { throw CocoaError(.validationMissingMandatoryProperty) }
                onApply()
            } catch { message = error.localizedDescription }
        }
    }
}
