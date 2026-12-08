import SwiftUI
import ECControl

struct CPUFrequencyDetails: View {
    @ObservedObject var monitor: SystemMonitor
    let back: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button(action: back) {
                    Label(bilingual("返回仪表盘", "Back to Dashboard"), systemImage: "chevron.left")
                }
                .keyboardShortcut(.cancelAction)
                Text(bilingual("CPU 频率", "CPU Frequency")).font(.headline)
                Spacer()
                Text("APERF / MPERF").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Text(bilingual("\(monitor.coreFrequencyRows.count) 个逻辑核心", "\(monitor.coreFrequencyRows.count) logical processors"))
                Spacer()
                Text(bilingual("\(monitor.coreFrequencyRows.filter { $0.frequency != nil }.count) 个频率有效", "\(monitor.coreFrequencyRows.filter { $0.frequency != nil }.count) available"))
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            if let issue = monitor.coreDetailsIssue {
                Text(translated(issue)).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Table(monitor.coreFrequencyRows) {
                TableColumn(bilingual("逻辑核心", "Logical Processor")) { row in Text("\(row.id)").monospacedDigit() }
                TableColumn("APIC") { row in
                    Text(row.apic.map { String($0) } ?? "—").monospacedDigit()
                }
                TableColumn(bilingual("类型", "Type")) { row in Text(translated(row.kind)) }
                TableColumn(bilingual("运行频率", "Active Frequency")) { row in
                    Text(row.frequency.map { frequency in
                        frequency.activeGHz.map { String(format: "%.2f GHz", $0) } ?? bilingual("空闲", "Idle")
                    } ?? bilingual("等待采样", "Waiting for sample")).monospacedDigit()
                }
                TableColumn(bilingual("有效频率", "Effective Frequency")) { row in
                    Text(row.frequency.map { String(format: "%.2f GHz", $0.effectiveGHz) }
                         ?? bilingual("等待采样", "Waiting for sample")).monospacedDigit()
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
