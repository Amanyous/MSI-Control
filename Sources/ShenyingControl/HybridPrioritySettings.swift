import AppKit
import Foundation
import PowerServiceProtocol
import SwiftUI

struct DriverControlRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 16) {
            configuration.label.foregroundStyle(.secondary)
            Spacer(minLength: 0)
            configuration.content
                .multilineTextAlignment(.trailing)
                .padding(.trailing, 16)
        }
    }
}

@MainActor
func driverSwitch(_ title: String, isOn: Binding<Bool>, disabled: Bool = false, info: DriverParameterInfo? = nil) -> some View {
    LabeledContent {
        Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch).disabled(disabled)
    } label: {
        HStack(spacing: 4) {
            Text(title)
            if let info { info }
        }
    }
}

func driverPicker<Value: Hashable, Options: View>(
    _ title: String, selection: Binding<Value>, info: DriverParameterInfo? = nil,
    disabled: Bool = false, @ViewBuilder options: () -> Options
) -> some View {
    LabeledContent {
        Picker(title, selection: selection, content: options)
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(disabled)
    } label: {
        HStack(spacing: 4) {
            Text(title)
            if let info { info }
        }
    }
}

enum HybridPreferences {
    private static let key = "mcontrol.intelHybridCores.configuration"
    static func restore() throws {
        guard let data = UserDefaults.standard.data(forKey: key),
              let c = try? JSONDecoder().decode(HybridConfiguration.self, from: data),
              HybridSysctl.schedulerActive((try? HybridSysctl.string("debug.hc_stat")) ?? "") else { return }
        _ = try HybridSysctl.apply(c)
    }
    static func save(_ c: HybridConfiguration) throws {
        UserDefaults.standard.set(try JSONEncoder().encode(c), forKey: key)
    }
}

struct HybridPrioritySettings: View {
    let onApply: () -> Void
    let refreshRevision: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var choice = HybridConfiguration()
    @State private var current: HybridConfiguration?
    @State private var status = ""
    @State private var busy = false
    @State private var message = ""
    @State private var powerInfo = ""
    @State private var powerCurrent: String?
    @State private var readPowerValue = "off"
    @State private var powerSelection = "off"
    @State private var batteryPL1 = "0"
    @State private var acPL1 = "msr"
    @State private var watts = 55
    @State private var expanded = false
    private var active: Bool { HybridSysctl.schedulerActive(status) }
    private var strict: Bool { status.split(separator: " ").contains("strict-ok") }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
        VStack(alignment: .leading, spacing: 12) {
            schedulingControls
            if !message.isEmpty {
                Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            advancedControls
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: choice.automatic)
        .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text("IntelHybridCores").font(.headline).accessibilityAddTraits(.isHeader)
        }
        .onAppear { refresh() }
        .onChange(of: refreshRevision) { _, _ in refresh() }
        .onChange(of: choice) { _, selected in applyScheduling(selected) }
        .onChange(of: powerValue) { _, selected in applyPower(selected) }
    }

    @ViewBuilder private var schedulingControls: some View {
        let unavailable = !active || current == nil || busy
        LabeledContent(bilingual("调度状态", "Scheduler Status"), value: active
            ? bilingual("已启用", "Active") : status.isEmpty
            ? bilingual("驱动未加载，安装后需重启", "Driver not loaded; restart after installation")
            : bilingual("当前内核或拓扑不支持调度钩子", "Scheduler hooks unavailable"))
        Group {
            driverSwitch(bilingual("按电源来源自动切换", "Switch with Power Source"), isOn: $choice.automatic, disabled: unavailable)
            modePicker(
                choice.automatic ? bilingual("使用电池", "On Battery") : bilingual("调度模式", "Scheduling Mode"),
                selection: choice.automatic ? $choice.battery : $choice.mode,
                disabled: unavailable
            )
            if choice.automatic {
                modePicker(bilingual("连接电源", "On AC"), selection: $choice.ac, disabled: unavailable)
                    .transition(.offset(y: -6).combined(with: .opacity))
            }
            if current?.smt != nil {
                driverSwitch(bilingual("避开繁忙 P 核的超线程", "Avoid Busy P-core SMT Siblings"), isOn: Binding(
                    get: { choice.smt ?? false }, set: {
                        choice.smt = $0
                        if !$0 { choice.throughput = false }
                    }), disabled: unavailable, info: DriverParameterInfo(
                        title: bilingual("避开繁忙 P 核的超线程", "Avoid Busy P-core SMT Siblings"),
                        lead: bilingual("高负载优化。", "High-load optimization."),
                        detail: bilingual("当物理核心负载过高时，自动禁用其逻辑线程（超线程），以降低核心温度并减少资源争抢，提升高负载下的单核性能稳定性。",
                                          "When a physical core is heavily loaded, its logical thread (Hyper-Threading) is automatically disabled to reduce heat and resource contention and improve single-core performance stability.")))
            }
            if current?.throughput != nil {
                driverSwitch(bilingual("优先物理核心（实验）", "Prefer Physical Cores (Experimental)"), isOn: Binding(
                    get: { choice.throughput ?? false }, set: { choice.throughput = $0 }),
                    disabled: unavailable || choice.smt != true, info: DriverParameterInfo(
                        title: bilingual("优先物理核心（实验）", "Prefer Physical Cores (Experimental)"),
                        lead: bilingual("优化任务调度。", "Task scheduling optimization."),
                        detail: bilingual("优先将任务分配给真实的物理核心，而非虚拟逻辑线程。适用于对延迟敏感的高性能任务。",
                                          "Prioritizes physical cores over logical threads when assigning tasks. Intended for latency-sensitive, high-performance workloads.")))
            }
            if current?.perf != nil {
                driverPicker(bilingual("核心数量报告", "Core Count Reporting"), selection: Binding(
                    get: { choice.perf ?? 2 }, set: { choice.perf = $0 })) {
                    Text(bilingual("系统原值", "System Values")).tag(0)
                    Text(bilingual("全部修正", "Correct All Totals")).tag(1)
                    Text(bilingual("修正物理核心（推荐）", "Correct Physical Cores (Recommended)")).tag(2)
                    Text(bilingual("保留物理核心报告", "Keep System Physical Count")).tag(3)
                }
                .disabled(unavailable)
            }
        }
    }

    @ViewBuilder private var advancedControls: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
                LabeledContent(bilingual("当前配置", "Current Configuration"), value: powerCurrent ?? bilingual("不可用", "Unavailable"))
                driverPicker(bilingual("控制方式", "Control"), selection: $powerSelection) {
                    Text(bilingual("关闭，恢复 BIOS", "Off, Restore BIOS")).tag("off")
                    Text(bilingual("按电源来源", "By Power Source")).tag("auto")
                    Text(bilingual("手动", "Manual")).tag("manual")
                }
                if powerSelection == "auto" {
                    powerPicker(bilingual("电池 PL1", "Battery PL1"), selection: $batteryPL1)
                    powerPicker(bilingual("插电 PL1", "AC PL1"), selection: $acPL1)
                } else if powerSelection == "manual" {
                    LabeledContent("PL1") {
                        HStack(spacing: 8) {
                            Text("\(watts) W").monospacedDigit()
                            Stepper("PL1", value: $watts, in: 10...250).labelsHidden()
                        }
                    }
                }
                Text(powerInfo).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            .disabled(busy || powerCurrent == nil)
        } label: {
            Text(bilingual("高级：MMIO 持续功耗上限", "Advanced: MMIO Sustained Power Limit"))
                .help(bilingual("仅修改 MMIO PL1，实际以 MMIO 和 MSR 中较低的上限为准。提高上限会增加温度；设置仅本次启动生效。",
                                "Changes MMIO PL1 only. The lower of the MMIO and MSR limits applies. Higher limits increase heat. Applies to this boot only."))
                .font(.subheadline)
        }
        .disclosureGroupStyle(FullWidthDisclosureStyle())
        .padding(.leading, 16)
        if !status.isEmpty {
            DisclosureGroup {
                if let count = try? HybridSysctl.integer("hw.perflevel2.physicalcpu"), count > 0 {
                    LabeledContent(bilingual("低功耗核心（LP-E）", "Low-Power Cores (LP-E)"), value: "\(count)")
                }
                Text(status).font(.caption.monospaced()).textSelection(.enabled)
            } label: {
                Text(bilingual("驱动诊断", "Driver Diagnostics")).font(.subheadline)
            }
            .disclosureGroupStyle(FullWidthDisclosureStyle())
            .padding(.leading, 16)
        }
    }

    private func modePicker(_ title: String, selection: Binding<Int>, disabled: Bool) -> some View {
        driverPicker(title, selection: selection, info: DriverParameterInfo(
            title: bilingual("调度模式", "Scheduling Modes"),
            detail: bilingual(
                "1 · 后台和系统维护任务优先用 E 核。\n\n2 · 在 1 的基础上，其他任务优先用 P 核；有空闲 E 核时，后台任务会迁回。\n\n3 · 在 2 的基础上，下载、导出等任务也优先用 E 核。\n\n4 · 在 3 的基础上，后台任务限于 E 核；临时提权的线程例外。需支持严格模式。",
                "1 · Background and maintenance tasks prefer E-cores.\n\n2 · Adds a P-core preference for other tasks and moves background work back to idle E-cores.\n\n3 · Downloads, exports, and other utility tasks also prefer E-cores.\n\n4 · Restricts background tasks to E-cores, except priority-boosted threads. Requires strict-mode support."
            )), disabled: disabled) {
            Text(bilingual("0 · 关闭", "0 · Off")).tag(0)
            Text(bilingual("1 · 后台偏好 E 核", "1 · Background Prefers E")).tag(1)
            Text(bilingual("2 · 前台偏好 P 核", "2 · Foreground Prefers P")).tag(2)
            Text(bilingual("3 · 实用任务偏好 E 核", "3 · Utility Prefers E")).tag(3)
            Text(bilingual("4 · 后台仅用 E 核", "4 · Background Only on E")).tag(4).disabled(!strict)
        }
    }

    private func powerPicker(_ title: String, selection: Binding<String>) -> some View {
        LabeledContent(title) {
            HStack {
                Picker(title, selection: selection) {
                    Text(bilingual("BIOS 原值", "BIOS Default")).tag("0")
                    Text(bilingual("跟随 MSR", "Follow MSR")).tag("msr")
                    Text(bilingual("指定瓦数", "Custom Watts")).tag(
                        Int(selection.wrappedValue) != nil && selection.wrappedValue != "0" ? selection.wrappedValue : "55")
                }.labelsHidden().pickerStyle(.menu)
                if let n = Int(selection.wrappedValue), n != 0 {
                    Stepper(value: Binding(get: { Int(selection.wrappedValue) ?? 55 },
                        set: { selection.wrappedValue = String($0) }), in: 10...250) {
                        Text("\(n) W").monospacedDigit()
                    }
                }
            }
        }
    }

    private func refresh() {
        guard !busy else { return }
        status = (try? HybridSysctl.string("debug.hc_stat")) ?? ""
        current = try? HybridConfiguration.read()
        if let current { choice = current }
        powerCurrent = try? HybridSysctl.string("debug.hc_pl1")
        powerInfo = (try? HybridSysctl.string("debug.hc_pl1_info")) ?? ""
        if let p = powerCurrent {
            if p == "off" { powerSelection = "off" }
            else if let n = Int(p) { powerSelection = "manual"; watts = n }
            else {
                let pair = p.split(separator: ",")
                if pair.count == 2 { powerSelection = "auto"; batteryPL1 = String(pair[0]); acPL1 = String(pair[1]) }
            }
        }
        readPowerValue = powerValue
    }

    private func applyScheduling(_ selected: HybridConfiguration) {
        guard !busy, active, let current, selected != current else { return }
        busy = true
        message = ""
        Task { @MainActor in
            defer { busy = false; refresh() }
            do {
                _ = try await Task.detached { try HybridSysctl.apply(selected) }.value
                try HybridPreferences.save(selected)
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                onApply()
            } catch { message = error.localizedDescription }
        }
    }

    private var powerValue: String {
        powerSelection == "off" ? "off" : powerSelection == "auto" ? "\(batteryPL1),\(acPL1)" : String(watts)
    }

    private func applyPower(_ value: String) {
        guard !busy, powerCurrent != nil, value != readPowerValue else { return }
        busy = true
        message = ""
        Task { @MainActor in
            defer { busy = false; refresh() }
            do {
                let _: String = try await Task.detached {
                    try PerformanceAdministrator.control(.hybridPL1(value), as: String.self)
                }.value
                onApply()
            } catch { message = error.localizedDescription }
        }
    }
}
