import Foundation
import PowerServiceProtocol
import SwiftUI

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
    @State private var choice = HybridConfiguration()
    @State private var current: HybridConfiguration?
    @State private var status = ""
    @State private var busy = false
    @State private var message = ""
    @State private var powerInfo = ""
    @State private var powerCurrent: String?
    @State private var powerSelection = "off"
    @State private var batteryPL1 = "0"
    @State private var acPL1 = "msr"
    @State private var watts = 55
    private var active: Bool { HybridSysctl.schedulerActive(status) }
    private var strict: Bool { status.split(separator: " ").contains("strict-ok") }

    var body: some View {
        Divider().padding(.vertical, 8)
        Text("IntelHybridCores").font(.headline)
        LabeledContent(bilingual("调度状态", "Scheduler Status"), value: active
            ? bilingual("已启用", "Active") : status.isEmpty
            ? bilingual("驱动未加载，安装后需重启", "Driver not loaded; restart after installation")
            : bilingual("当前内核或拓扑不支持调度钩子", "Scheduler hooks unavailable"))
        Group {
            modePicker(bilingual("调度模式", "Scheduling Mode"), selection: $choice.mode)
            Toggle(bilingual("按电源来源自动切换", "Switch with Power Source"), isOn: $choice.automatic).toggleStyle(.switch)
            if choice.automatic {
                modePicker(bilingual("使用电池", "On Battery"), selection: $choice.battery)
                modePicker(bilingual("连接电源", "On AC"), selection: $choice.ac)
            }
            if current?.smt != nil {
                Toggle(bilingual("避开繁忙 P 核的超线程", "Avoid Busy P-core SMT Siblings"), isOn: Binding(
                    get: { choice.smt ?? false }, set: {
                        choice.smt = $0
                        if !$0 { choice.throughput = false }
                    })).toggleStyle(.switch)
            }
            if current?.throughput != nil {
                Toggle(bilingual("优先物理核心（实验）", "Prefer Physical Cores (Experimental)"), isOn: Binding(
                    get: { choice.throughput ?? false }, set: { choice.throughput = $0 }))
                    .toggleStyle(.switch).disabled(choice.smt != true)
            }
            if current?.perf != nil {
                Picker(bilingual("核心数量报告", "Core Count Reporting"), selection: Binding(
                    get: { choice.perf ?? 2 }, set: { choice.perf = $0 })) {
                    Text(bilingual("系统原值", "System Values")).tag(0)
                    Text(bilingual("全部修正", "Correct All Totals")).tag(1)
                    Text(bilingual("修正物理核心（推荐）", "Correct Physical Cores (Recommended)")).tag(2)
                    Text(bilingual("保留物理核心报告", "Keep System Physical Count")).tag(3)
                }.pickerStyle(.menu)
            }
        }.disabled(!active || busy)
        HStack {
            Button(bilingual("应用调度设置", "Apply Scheduling")) { apply() }
                .disabled(!active || busy || choice == current)
            Button(bilingual("刷新", "Refresh"), systemImage: "arrow.clockwise") { refresh() }.disabled(busy)
        }
        Text(bilingual("模式 1：后台偏好 E 核；2：前台偏好 P 核；3：下载、导出等也偏好 E 核；4：后台仅用 E 核。实时线程不受影响。验证成功后保存，打开应用时恢复。",
            "Mode 1: background prefers E; 2: foreground prefers P; 3: utility also prefers E; 4: background only on E. Real-time threads are unaffected. Verified settings are restored when the app opens."))
            .font(.caption).foregroundStyle(.secondary)
        DisclosureGroup(bilingual("高级：MMIO 持续功耗上限", "Advanced: MMIO Sustained Power Limit")) {
            VStack(alignment: .leading, spacing: 12) {
                LabeledContent(bilingual("当前配置", "Current Configuration"), value: powerCurrent ?? bilingual("不可用", "Unavailable"))
                Picker(bilingual("控制方式", "Control"), selection: $powerSelection) {
                    Text(bilingual("关闭，恢复 BIOS", "Off, Restore BIOS")).tag("off")
                    Text(bilingual("按电源来源", "By Power Source")).tag("auto")
                    Text(bilingual("手动", "Manual")).tag("manual")
                }.pickerStyle(.menu)
                if powerSelection == "auto" {
                    powerPicker(bilingual("电池 PL1", "Battery PL1"), selection: $batteryPL1)
                    powerPicker(bilingual("插电 PL1", "AC PL1"), selection: $acPL1)
                } else if powerSelection == "manual" {
                    Stepper(value: $watts, in: 10...250) { Text("PL1  \(watts) W").monospacedDigit() }
                }
                Button(bilingual("应用功耗上限", "Apply Power Limit")) { applyPower() }
                    .disabled(busy || powerCurrent == nil)
                Text(bilingual("仅修改 MMIO PL1；现有性能档位仍控制 MSR PL1/PL2，实际取较低值。提高上限会增加温度，硬件锁定时无法写入。仅本次启动生效。",
                    "Changes MMIO PL1 only; performance presets still control MSR PL1/PL2 and the lower limit applies. Higher limits increase heat; locked hardware cannot be changed. Applies to this boot only."))
                    .font(.caption).foregroundStyle(.secondary)
                Text(powerInfo).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }.padding(.top, 8)
        }
        if busy { ProgressView().controlSize(.small) }
        if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
        if !status.isEmpty {
            DisclosureGroup(bilingual("驱动诊断", "Driver Diagnostics")) {
                Text(status).font(.caption.monospaced()).textSelection(.enabled)
            }
        }
        Color.clear.frame(height: 0).onAppear { refresh() }
    }

    private func modePicker(_ title: String, selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            Text(bilingual("0 · 关闭", "0 · Off")).tag(0)
            Text(bilingual("1 · 后台偏好 E 核", "1 · Background Prefers E")).tag(1)
            Text(bilingual("2 · 前台偏好 P 核", "2 · Foreground Prefers P")).tag(2)
            Text(bilingual("3 · 实用任务偏好 E 核", "3 · Utility Prefers E")).tag(3)
            Text(bilingual("4 · 后台仅用 E 核", "4 · Background Only on E")).tag(4).disabled(!strict)
        }.pickerStyle(.menu)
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
    }

    private func apply() {
        guard !busy else { return }
        busy = true
        let selected = choice
        Task { @MainActor in
            defer { busy = false; refresh() }
            do {
                _ = try await Task.detached { try HybridSysctl.apply(selected) }.value
                try HybridPreferences.save(selected)
                message = bilingual("调度设置已验证并保存", "Scheduling verified and saved")
            } catch { message = error.localizedDescription }
        }
    }

    private func applyPower() {
        guard !busy else { return }
        busy = true
        let value = powerSelection == "off" ? "off" : powerSelection == "auto" ? "\(batteryPL1),\(acPL1)" : String(watts)
        Task { @MainActor in
            defer { busy = false; refresh() }
            do {
                let _: String = try await Task.detached {
                    try PerformanceAdministrator.control(.hybridPL1(value), as: String.self)
                }.value
                message = bilingual("PL1 配置已回读，请检查实际限制值", "PL1 configuration verified; check effective limits")
            } catch { message = error.localizedDescription }
        }
    }
}
