import AppKit
import Charts
import ECControl
import KeyboardLighting
import SwiftUI
import SystemSensors

private struct DiskCapacityProgressStyle: ProgressViewStyle {
    var color: Color

    func makeBody(configuration: Configuration) -> some View {
        GeometryReader { geometry in
            Capsule()
                .fill(.quaternary)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(color)
                        .frame(width: geometry.size.width * min(1, max(0, configuration.fractionCompleted ?? 0)))
                }
        }
        .frame(height: 4)
    }
}

struct ContentView: View {
    @ObservedObject var model: MSIControlModel
    @EnvironmentObject private var localization: AppLocalization
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Group {
            switch model.section {
            case .dashboard: DashboardPage(model: model, monitor: model.monitor)
            case .fan: FanPage(model: model)
            case .lighting: LightingPage(lighting: model.lighting)
            case .battery: BatteryPage(battery: model.battery)
            case .drivers: DriverConfigurationPage(model: model, monitor: model.monitor)
            case .settings: ApplicationSettingsPage(model: model)
            case .about: ApplicationAboutPage()
            }
        }
        .modifier(SettingsSuccessToast(
            model: model, lighting: model.lighting, battery: model.battery
        ))
        .navigationTitle(model.section.title)
        .environment(\.locale, localization.locale)
        .transaction {
            // Transparency and contrast do not imply a request to disable motion.
            if reduceMotion { $0.animation = nil }
        }
    }
}

struct DashboardPage: View {
    @ObservedObject var model: MSIControlModel
    @ObservedObject var monitor: SystemMonitor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayValues = Array(repeating: 0.0, count: 10)
    @State private var isRefreshing = false
    @State private var refreshRotation = 0.0
    @State private var displayMemoryFraction = 0.0
    @State private var displayDiskFraction = 0.0
    @State private var showCopyToast = false
    @State private var copyFeedback = false
    @State private var showingCPUDetails = false
    private enum BootPhase {
        case waiting, sweeping, holding, returning, live
    }
    @State private var bootPhase: BootPhase = .waiting
    private var isBootSweeping: Bool { bootPhase != .live }
    private var maxima: [Double] {
        [100, 6, 6000, 6000, 150, 100, 100, 100, 100,
         max(1, (monitor.gpuStatus?.memoryTotalBytes ?? 0) / 1_000_000_000)]
    }
    private let metricColumns = Array(repeating: GridItem(.flexible(minimum: 112), spacing: 16, alignment: .top), count: 4)

    private var actualValues: [Double] {
        [
            monitor.sensors.temperature.value,
            monitor.displayedFrequency.value,
            monitor.sensors.fan.value,
            monitor.sensors.fan2.value,
            monitor.sensors.power.value,
            monitor.cpuUsage * 100,
            monitor.gpuStatus?.temperature,
            monitor.gpuStatus?.coreUsage,
            monitor.gpuStatus?.videoDecodeUsage,
            monitor.gpuStatus?.memoryUsedBytes.map { $0 / 1_000_000_000 }
        ].map { value in
            guard let value, value.isFinite else { return 0 }
            return max(0, value)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(t("systemMonitor")).font(.headline)
                    Spacer()
                    if (monitor.sensors.temperature.value ?? 0) > 85 {
                        Label(bilingual("温度偏高", "High temperature"), systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.caption)
                    }
                    Text(localized("updatedAt", monitor.lastUpdated.formatted(date: .omitted, time: .shortened)))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("CPU").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                LazyVGrid(
                    columns: metricColumns,
                    alignment: .center,
                    spacing: 20
                ) {
                SensorMetric(title: t("cpuTemperature"), reading: monitor.sensors.temperature, displayValue: displayValues[0], isBootSweeping: isBootSweeping, unit: "°C", maximum: maxima[0], temperatureWarning: true)
                Button { showingCPUDetails = true } label: {
                    SensorMetric(title: t("cpuFrequency"), reading: monitor.displayedFrequency, displayValue: displayValues[1], isBootSweeping: isBootSweeping, unit: "GHz", maximum: maxima[1])
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .modifier(PointingHandOnHover())
                .help(bilingual("CPU 频率详情", "CPU frequency details"))
                SensorMetric(title: t("cpuPower"), reading: monitor.sensors.power, displayValue: displayValues[4], isBootSweeping: isBootSweeping, unit: "W", maximum: maxima[4])
                SensorMetric(
                    title: t("cpuUsage"),
                    reading: SensorReading(
                        value: monitor.cpuUsage * 100,
                        source: "host_processor_info",
                        issue: nil
                    ),
                    displayValue: displayValues[5],
                    isBootSweeping: isBootSweeping,
                    unit: "%",
                    maximum: maxima[5]
                )
                }
                .frame(maxWidth: .infinity)
                Text("GPU").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.top, 6)
                LazyVGrid(
                    columns: metricColumns,
                    alignment: .center,
                    spacing: 20
                ) {
                    SensorMetric(title: "GPU 温度", reading: SensorReading(value: monitor.gpuStatus?.temperature, source: "NVAccel · Temperature(C)", issue: nil), displayValue: displayValues[6], isBootSweeping: isBootSweeping, unit: "°C", maximum: maxima[6], temperatureWarning: true, sourceLabel: "Core Temp")
                    SensorMetric(title: "显存占用", reading: SensorReading(value: monitor.gpuStatus?.memoryUsedBytes.map { $0 / 1_000_000_000 }, source: "NVAccel · inUseVidMemoryBytes / VRAM,totalsize", issue: nil), displayValue: displayValues[9], isBootSweeping: isBootSweeping, unit: "GB", maximum: maxima[9], sourceLabel: monitor.gpuStatus?.memoryTotalBytes.map { String(format: "Total %.1f GB", $0 / 1_000_000_000) } ?? "Total — GB")
                    SensorMetric(title: "GPU 占用", reading: SensorReading(value: monitor.gpuStatus?.coreUsage, source: "NVAccel · GPU Core Utilization %", issue: nil), displayValue: displayValues[7], isBootSweeping: isBootSweeping, unit: "%", maximum: maxima[7], sourceLabel: "Core Usage")
                    SensorMetric(title: "GPU 视频解码", reading: SensorReading(value: monitor.gpuStatus?.videoDecodeUsage, source: "NVAccel · GPU Video Decode Utilization %", issue: nil), displayValue: displayValues[8], isBootSweeping: isBootSweeping, unit: "%", maximum: maxima[8], sourceLabel: "Video Engine")
                }
                .frame(maxWidth: .infinity)
                Text(bilingual("散热", "Cooling")).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.top, 6)
                LazyVGrid(columns: metricColumns, alignment: .center, spacing: 20) {
                    SensorMetric(title: t("sensorFanSpeed"), reading: monitor.sensors.fan, displayValue: displayValues[2], isBootSweeping: isBootSweeping, unit: "RPM", maximum: maxima[2], decimals: 0)
                    SensorMetric(title: t("sensorFan2Speed"), reading: monitor.sensors.fan2, displayValue: displayValues[3], isBootSweeping: isBootSweeping, unit: "RPM", maximum: maxima[3], decimals: 0)
                }
                .frame(maxWidth: .infinity)
            }
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("performance")).font(.headline)
                    Text(translated(model.performanceStatus)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Picker(t("sceneMode"), selection: Binding(
                    get: { model.performanceMode }, set: { if let mode = $0 { model.applyPerformance(mode) } }
                )) {
                    if model.performanceMode == nil {
                        Text(t("unrecognized")).tag(nil as PerformanceMode?)
                    }
                    ForEach(PerformanceMode.allCases) { mode in
                        Text(mode.title).tag(Optional(mode))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(minWidth: 0, idealWidth: 380, maxWidth: 400, alignment: .trailing)
                .disabled(model.performanceBusy || !model.powerControlAvailable)
                }
                Button {
                    model.restorePower()
                } label: {
                    Label(bilingual("恢复原始设置", "Restore Original Settings"), systemImage: "arrow.uturn.backward")
                }
                .disabled(model.performanceBusy || !model.canRestorePower)
            }
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                Text(t("deviceStatus")).font(.headline).padding(.top, 8)
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        statusRow(t("power"), translated(monitor.powerSource))
                        statusRow(t("ecDriver"), translated(monitor.ecStatus))
                        statusRow(t("ecIdentity"), translated(monitor.ecIdentity))
                        statusRow(t("coresThreads"), "\(monitor.physicalCPUs) / \(monitor.logicalCPUs)")
                        statusRow("电池健康度", model.battery.battery.healthPercent.map { String(format: "%.1f%%", $0) + " · " + t("normal") } ?? "—")
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        statusRow("内存使用率", monitor.memorySummary)
                        ProgressView(value: displayMemoryFraction)
                            .progressViewStyle(DiskCapacityProgressStyle(
                                color: displayMemoryFraction > 0.85 ? .orange : .accentColor
                            ))
                            .labelsHidden()
                            .accessibilityLabel(t("内存使用率"))
                            .padding(.vertical, 2)
                            .animation(reduceMotion ? nil : .spring(duration: 0.5), value: displayMemoryFraction)
                        if let disk = monitor.diskInfo {
                            HStack {
                                Text(bilingual("磁盘 (\(disk.name))", "Disk (\(disk.name))")).foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .help(disk.name)
                                Spacer()
                                Text(monitor.diskSummary).foregroundStyle(.primary).monospacedDigit()
                                    .lineLimit(1)
                                    .layoutPriority(1)
                                    .contentTransition(.numericText())
                            }
                            .frame(maxWidth: .infinity)
                            .help(bilingual("已用空间与主磁盘总容量", "Used space and total capacity of the main disk"))
                            ProgressView(value: displayDiskFraction)
                                .progressViewStyle(DiskCapacityProgressStyle(
                                    color: displayDiskFraction > 0.9 ? .red : .accentColor
                                ))
                                .labelsHidden()
                                .accessibilityLabel(t("磁盘使用率"))
                                .padding(.vertical, 2)
                                .animation(reduceMotion ? nil : .spring(duration: 0.5), value: displayDiskFraction)
                            statusRow("磁盘格式", disk.format)
                        } else {
                            statusRow("磁盘状态", "—")
                        }
                        statusRow(t("thermalState"), translated(monitor.thermalState))
                        statusRow("系统运行时间", monitor.uptimeSummary)
                    }
                    .padding(.trailing, 4)
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            }
            .frame(maxWidth: 850, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .toolbar {
            ToolbarItem {
                Button {
                    isRefreshing = true
                    refreshRotation += 360
                    monitor.refresh()
                    model.readPerformance()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(250))
                        isRefreshing = false
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .rotationEffect(.degrees(refreshRotation))
                            .animation(reduceMotion ? nil : .linear(duration: 0.25), value: refreshRotation)
                        Text(t("refresh"))
                    }
                }.labelStyle(.titleAndIcon).help(t("refresh"))
            }
            ToolbarItem {
                Menu {
                    Button {
                        monitor.copyPowerSampleCommand()
                        copyFeedback = true
                        showCopyToast = true
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.5))
                            copyFeedback = false
                            showCopyToast = false
                        }
                    } label: {
                        Label(copyFeedback ? bilingual("已复制", "Copied") : t("copySample"), systemImage: copyFeedback ? "checkmark" : "doc.on.doc")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .help(t("copySample"))
            }
        }
        .overlay(alignment: .top) {
            if showCopyToast {
                ToastView(message: bilingual("采样命令已复制", "Sampling command copied"))
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay {
            if showingCPUDetails {
                CPUFrequencyDetails(monitor: monitor) { showingCPUDetails = false }
                    .background(.background)
            }
        }
        .onAppear { monitor.dashboardDidAppear(); model.readPerformance() }
        .task(id: reduceMotion) { await playBootSweep() }
        .task(id: reduceMotion) { await playResourceBootSweep() }
        .onChange(of: monitor.memoryFraction) { _, value in
            guard monitor.hasPlayedResourceBootAnimation else { return }
            withAnimation(reduceMotion ? nil : .spring(duration: 0.5)) {
                displayMemoryFraction = value
            }
        }
        .onChange(of: monitor.diskInfo?.usageFraction) { _, value in
            guard monitor.hasPlayedResourceBootAnimation else { return }
            withAnimation(reduceMotion ? nil : .spring(duration: 0.5)) {
                displayDiskFraction = value ?? 0
            }
        }
        .onChange(of: actualValues) { _, values in
            guard bootPhase == .live else { return }
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.4)) {
                displayValues = values
            }
        }
        .onDisappear {
            bootPhase = .live
            displayValues = actualValues
        }
    }

    private func playResourceBootSweep() async {
        guard !monitor.hasPlayedResourceBootAnimation else {
            displayMemoryFraction = monitor.memoryFraction
            displayDiskFraction = monitor.diskInfo?.usageFraction ?? 0
            return
        }
        // Mark before sleeping so leaving and re-entering the page cannot replay it.
        monitor.hasPlayedResourceBootAnimation = true
        displayMemoryFraction = 0
        displayDiskFraction = 0
        guard !reduceMotion else {
            displayMemoryFraction = monitor.memoryFraction
            displayDiskFraction = monitor.diskInfo?.usageFraction ?? 0
            return
        }
        try? await Task.sleep(for: .milliseconds(100))
        withAnimation(.easeOut(duration: 0.8)) {
            displayMemoryFraction = 1
            displayDiskFraction = 1
        }
        try? await Task.sleep(for: .milliseconds(1100))
        guard !Task.isCancelled else { return }
        withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
            displayMemoryFraction = monitor.memoryFraction
            displayDiskFraction = monitor.diskInfo?.usageFraction ?? 0
        }
        try? await Task.sleep(for: .milliseconds(800))
    }

    @MainActor
    private func playBootSweep() async {
        guard !Task.isCancelled else { return }
        guard !monitor.hasPlayedBootAnimation, !reduceMotion else {
            monitor.hasPlayedBootAnimation = true
            bootPhase = .live
            displayValues = actualValues
            return
        }
        monitor.hasPlayedBootAnimation = true
        bootPhase = .waiting
        displayValues = Array(repeating: 0, count: maxima.count)
        do {
            // Give the zero state one layout pass before beginning the shared sweep.
            try await Task.sleep(for: .milliseconds(100))
            try Task.checkCancellation()
            bootPhase = .sweeping
            withAnimation(.easeOut(duration: 0.8)) {
                displayValues = maxima
            }
            try await Task.sleep(for: .milliseconds(800))
            try Task.checkCancellation()
            bootPhase = .holding
            try await Task.sleep(for: .milliseconds(300))
            try Task.checkCancellation()
            bootPhase = .returning
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                displayValues = actualValues
            }
            try await Task.sleep(for: .milliseconds(800))
            try Task.checkCancellation()
            bootPhase = .live
            // Samples received while returning are reconciled without changing sampling.
            withAnimation(.snappy(duration: 0.4)) {
                displayValues = actualValues
            }
        } catch {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                bootPhase = .live
                displayValues = actualValues
            }
        }
    }

    private func statusRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Text(t(label)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value).foregroundStyle(.primary).multilineTextAlignment(.trailing).monospacedDigit()
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

private struct SensorMetric: View {
    let title: String
    let reading: SensorReading
    let displayValue: Double
    let isBootSweeping: Bool
    let unit: String
    let maximum: Double
    var decimals = 1
    var temperatureWarning = false
    var sourceLabel: String? = nil
    private var conciseSource: String {
        guard reading.value != nil, reading.issue == nil else { return "N/A" }
        if let sourceLabel { return sourceLabel }
        if let source = reading.source {
            if source.hasPrefix("MSR 0x198") { return "MSR 0x198" }
            if source.hasPrefix("EC ") {
                return source.split(separator: " ").prefix(2).joined(separator: " ")
            }
            if source.hasPrefix("host_processor") { return "host_processor" }
            if source.hasPrefix("SMC ") { return source }
            return source.split(separator: " ").first.map(String.init) ?? source
        }
        return "N/A"
    }
    private var fullSource: String {
        translated(reading.issue ?? reading.source ?? t("sensorMissing"))
    }
    var body: some View {
        VStack(spacing: 6) {
            Gauge(value: min(maximum, max(0, displayValue)), in: 0...maximum) {
                EmptyView()
            }
            .gaugeStyle(SweepGaugeStyle(
                maximum: maximum,
                decimals: decimals,
                unit: unit,
                showsValue: isBootSweeping || reading.value != nil,
                temperatureWarning: temperatureWarning
            ))
            .frame(width: 96, height: 96)
            .accessibilityHidden(true)
            Text(t(title)).foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text(conciseSource)
                .font(.caption2).foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.tail)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 128)
                .frame(height: 16, alignment: .top)
                .help(fullSource)
        }
        .frame(minWidth: 112, maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t(title))
        .accessibilityValue("\(reading.formatted(decimals: decimals)) \(unit)")
        .accessibilityHint(translated(reading.issue ?? reading.source ?? ""))
    }
}

private struct SweepGaugeStyle: GaugeStyle {
    let maximum: Double
    let decimals: Int
    let unit: String
    let showsValue: Bool
    let temperatureWarning: Bool

    func makeBody(configuration: Configuration) -> some View {
        SweepGaugeDial(
            value: configuration.value * maximum,
            maximum: maximum,
            decimals: decimals,
            unit: unit,
            showsValue: showsValue,
            temperatureWarning: temperatureWarning
        )
    }
}

// Interpolate the rendered value, not just Gauge's target configuration.
private struct SweepGaugeDial: View, Animatable {
    nonisolated var value: Double
    let maximum: Double
    let decimals: Int
    let unit: String
    let showsValue: Bool
    let temperatureWarning: Bool

    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    private var fraction: Double { min(1, max(0, value / maximum)) }
    private var tint: Color {
        guard temperatureWarning else { return .accentColor }
        return value > 90 ? .red : value >= 80 ? .orange : .accentColor
    }

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0, to: 0.75)
                .stroke(.quaternary, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle()
                .trim(from: 0, to: 0.75 * fraction)
                .stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(135))
                .opacity(fraction > 0 ? 1 : 0)
            VStack(spacing: 0) {
                Text(showsValue ? String(format: "%.*f", decimals, max(0, value)) : "—")
                    .font(.title.bold())
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .foregroundStyle(.primary)
                Text(unit).font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: 80)
        }
        .padding(5)
    }
}

struct FanPage: View {
    @ObservedObject var model: MSIControlModel
    @ObservedObject private var monitor: SystemMonitor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(model: MSIControlModel) {
        self.model = model
        self.monitor = model.monitor
    }
    private var isAutoMode: Bool { model.selectedFanMode == .automatic || model.loadedFanMode != .advanced }
    private var canEdit: Bool {
        !model.fanModeBusy && !isAutoMode
    }

    private var curveFanPicker: some View {
        Picker(t("fan_3e41bc3f"), selection: $model.selectedCurveFan) {
            Text(t("fan_1")).tag(0)
            Text(t("fan_2")).tag(1)
        }
        .pickerStyle(.segmented)
        .disabled(!canEdit)
    }

    private var curvePresetActions: some View {
        HStack(spacing: 8) {
            Button(bilingual("保存曲线预设", "Save Curve Preset"), systemImage: "tray.and.arrow.down") {
                model.saveFanCurvePreset()
            }
            .disabled(!canEdit || model.fixedFanSpeed || model.editableCurve.isEmpty || model.selectedFanMaximumRPM == 0)
            Button(bilingual("恢复默认", "Restore Defaults"), systemImage: "arrow.counterclockwise") {
                model.setFanPreset(model.currentPreset, useSaved: false)
            }
            .disabled(!canEdit || model.editableCurve.isEmpty || model.selectedFanMaximumRPM == 0)
            .help(bilingual("恢复当前档位的内置曲线。", "Restore the built-in curve for the selected preset."))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text(t("mode")).font(.headline).padding(.bottom, 8)
                Picker("", selection: Binding(get: {
                    model.selectedFanMode == .silent ? ECFanMode.automatic : model.selectedFanMode
                }, set: { mode in
                    if reduceMotion {
                        model.applyFanMode(mode)
                    } else {
                        withAnimation(.easeInOut(duration: 0.3)) { model.applyFanMode(mode) }
                    }
                })) {
                    Text(t("automatic")).tag(ECFanMode.automatic)
                    Text(t("manual")).tag(ECFanMode.advanced)
                }.pickerStyle(.segmented).disabled(model.fanModeBusy || model.loadedFanMode == nil)
                if !isAutoMode {
                  HStack(spacing: 8) {
                    ForEach(FanPreset.allCases.filter { $0 != .custom }, id: \.self) { preset in
                        Button(preset.title) {
                            model.setFanPreset(preset)
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        }
                            .buttonStyle(FanPresetButtonStyle(selected: model.currentPreset == preset))
                            .accessibilityAddTraits(model.currentPreset == preset ? .isSelected : [])
                    }
                }
                .disabled(!canEdit)
                }
                LabeledContent(t("fan_1")) {
                    Text("\(model.monitor.sensors.fan.formatted(decimals: 0)) RPM")
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: model.monitor.sensors.fan.value ?? 0)
                }
                LabeledContent(t("fan_2")) {
                    Text("\(model.monitor.sensors.fan2.formatted(decimals: 0)) RPM")
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: model.monitor.sensors.fan2.value ?? 0)
                }
                LabeledContent(bilingual("最大转速校准", "Maximum RPM Calibration")) {
                    HStack(spacing: 8) {
                        if model.fanCalibrationRunning { ProgressView().controlSize(.small) }
                        Button(bilingual("校准", "Calibrate"), systemImage: "speedometer") {
                            model.calibrateFanSpeed()
                        }
                        .disabled(!canEdit)
                        .help(bilingual("手动模式下短暂开启强冷，分别测量两个风扇的最大转速。", "Briefly enables Cooler Boost in Manual mode to measure both fans."))
                    }
                }
                Toggle(t("strongCooling"), isOn: Binding(get: { model.coolerBoost }, set: { _ in model.toggleBoost() }))
                    .disabled(isAutoMode || model.fanModeBusy)
                    .opacity(isAutoMode ? 0.5 : 1)
                if !model.fanModeStatus.isEmpty {
                    Text(translated(model.fanModeStatus)).foregroundStyle(.secondary).textSelection(.enabled)
                }
                }
                VStack(alignment: .leading, spacing: 8) {
                Text(t("fanCurve")).font(.headline)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        curveFanPicker
                        curvePresetActions
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 8) {
                        curveFanPicker
                        curvePresetActions
                    }
                }
                if model.selectedFanMaximumRPM == 0 {
                    Text(bilingual("尚未校准最大转速", "Maximum RPM not calibrated"))
                        .foregroundStyle(.secondary)
                } else {
                if !isAutoMode {
                    Picker(bilingual("调节方式", "Control Method"), selection: Binding(get: { model.fixedFanSpeed }, set: {
                        model.setFanAdjustmentMode($0)
                    })) {
                        Text(bilingual("按曲线调节", "Fan Curve")).tag(false)
                        Text(bilingual("固定转速", "Fixed Output")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .disabled(!canEdit)
                }
                if model.fixedFanSpeed && !isAutoMode {
                    HStack(alignment: .center, spacing: 12) {
                        Text(bilingual("目标转速", "Target RPM")).frame(width: 70, alignment: .leading)
                        Slider(value: Binding(get: {
                            max(20, model.editableCurve.first?.speed ?? 40) * model.selectedFanMaximumRPM / 100
                        }, set: {
                            model.setFixedSpeed(($0 * 100 / model.selectedFanMaximumRPM).rounded())
                        }), in: (model.selectedFanMaximumRPM * 0.2)...model.selectedFanMaximumRPM)
                        .tint(.accentColor)
                        .frame(maxWidth: .infinity)
                        let rpm = Int((model.editableCurve.first?.speed ?? 40) * model.selectedFanMaximumRPM / 100)
                        Text("\(rpm) RPM")
                            .monospacedDigit().frame(width: 100, alignment: .trailing)
                            .contentTransition(.numericText())
                            .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: rpm)
                    }
                    .disabled(!canEdit)
                } else {
                FanCurveChart(model: model, monitor: model.monitor, canEdit: canEdit)
                .frame(maxWidth: .infinity)
                .grayscale(isAutoMode ? 1 : 0)
                .opacity(isAutoMode ? 0.4 : 1)
                Group {
                if model.selectedCurveFan == 0 {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach($model.curvePoints) { $point in
                            CurveSlider(point: $point, isDisabled: !canEdit, maximumRPM: model.selectedFanMaximumRPM)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach($model.gpuCurvePoints) { $point in
                            CurveSlider(point: $point, isDisabled: !canEdit, maximumRPM: model.selectedFanMaximumRPM)
                        }
                    }
                }
                }
                .frame(maxWidth: .infinity)
                .grayscale(isAutoMode ? 1 : 0)
                .opacity(isAutoMode ? 0.4 : 1)
                }
                }
                }
            }
            .frame(maxWidth: 800, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(t("applyCurve"), systemImage: "checkmark") { model.applyCurve() }
                    .disabled(!canEdit || !model.curveDirty).help(t("applyCurve"))
            }
        }
        .onAppear { model.readFan() }
        .onChange(of: model.selectedCurveFan) { _, _ in
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                model.fixedFanSpeed = false
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: isAutoMode)
    }
}

private struct FanPresetButtonStyle: ButtonStyle {
    let selected: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(selected ? Color.white : Color.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary),
                in: RoundedRectangle(cornerRadius: 5)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.95 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: selected)
    }
}

private struct FanCurveChart: View {
    @ObservedObject var model: MSIControlModel
    @ObservedObject var monitor: SystemMonitor
    let canEdit: Bool
    @State private var draggedIndex: Int?
    @State private var hoveredTemperature: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var maximumRPM: Double { max(1, model.selectedFanMaximumRPM) }
    private var temperatures: [Double] { Array(Set(model.editableCurve.map(\.temperature))).sorted() }
    private var hoveredPoint: CurvePoint? {
        model.editableCurve.first { $0.temperature == hoveredTemperature }
    }
    private var temperatureDomain: ClosedRange<Double> {
        let lower = temperatures.first ?? 0
        return lower...max(lower + 1, temperatures.last ?? 100)
    }
    var body: some View {
                Chart {
                ForEach(model.editableCurve) { point in
                    LineMark(x: .value("°C", point.temperature), y: .value("RPM", point.speed * maximumRPM / 100))
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("°C", point.temperature), y: .value("RPM", point.speed * maximumRPM / 100))
                }
                if let temperature = monitor.sensors.temperature.value, temperature.isFinite,
                   temperatureDomain.contains(temperature) {
                    RuleMark(x: .value("CPU °C", temperature))
                        .foregroundStyle(Color.accentColor)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                }
                .chartXScale(domain: temperatureDomain)
                .chartYScale(domain: 0...maximumRPM).chartXAxisLabel("°C").chartYAxisLabel("RPM")
                .chartXAxis {
                    AxisMarks(position: .bottom, values: temperatures) {
                        AxisGridLine()
                        AxisTick()
                        AxisValueLabel()
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) {
                        AxisGridLine()
                        AxisTick()
                        AxisValueLabel()
                    }
                }
                .frame(height: 180)
                .chartPlotStyle { plot in plot.background(.clear) }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        // Keep the live label outside Charts' retained mark annotations.
                        if hoveredPoint == nil, let anchor = proxy.plotFrame,
                           let temperature = monitor.sensors.temperature.value,
                           temperature.isFinite, temperatureDomain.contains(temperature),
                           let x = proxy.position(forX: temperature) {
                            let frame = geometry[anchor]
                            Text("\(temperature, specifier: "%.0f")°C")
                                .font(.caption2).foregroundStyle(.primary)
                                .monospacedDigit().lineLimit(1).fixedSize()
                                .transaction { $0.animation = nil }
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.ultraThinMaterial, in: Capsule())
                                .position(
                                    x: min(max(frame.minX + 28, frame.minX + x), max(frame.minX + 28, frame.maxX - 28)),
                                    y: frame.minY - 16
                                )
                                .allowsHitTesting(false)
                        }
                        if let point = hoveredPoint, let anchor = proxy.plotFrame,
                           let x = proxy.position(forX: point.temperature) {
                            let frame = geometry[anchor]
                            let rpm = Int(point.speed * maximumRPM / 100)
                            Rectangle()
                                .fill(.secondary)
                                .frame(width: 1, height: frame.height)
                                .position(x: frame.minX + x, y: frame.midY)
                                .allowsHitTesting(false)
                            Text("\(Int(point.temperature))°C · \(rpm) RPM")
                                .font(.caption).monospacedDigit()
                                .lineLimit(1).fixedSize()
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.regularMaterial, in: Capsule())
                                .position(
                                    x: min(max(frame.minX + 58, frame.minX + x), max(frame.minX + 58, frame.maxX - 58)),
                                    y: frame.minY - 16
                                )
                                .allowsHitTesting(false)
                        }
                        if let anchor = proxy.plotFrame {
                            let frame = geometry[anchor]
                            Rectangle().fill(.clear).contentShape(Rectangle())
                                .onContinuousHover { phase in
                                    switch phase {
                                    case .active(let location):
                                        guard frame.contains(location),
                                              let temperature: Double = proxy.value(atX: location.x - frame.minX) else {
                                            hoveredTemperature = nil
                                            return
                                        }
                                        let nearest = temperatures.min {
                                            abs($0 - temperature) < abs($1 - temperature)
                                        }
                                        if hoveredTemperature != nearest { hoveredTemperature = nearest }
                                    case .ended:
                                        hoveredTemperature = nil
                                    }
                                }
                                .gesture(DragGesture(minimumDistance: 0)
                                    .onChanged { gesture in
                                        guard canEdit else { return }
                                        var points = model.editableCurve
                                        if draggedIndex == nil {
                                            draggedIndex = points.indices.min { a, b in
                                                distance(points[a], proxy, frame, gesture.startLocation) < distance(points[b], proxy, frame, gesture.startLocation)
                                            }
                                            if let index = draggedIndex,
                                               distance(points[index], proxy, frame, gesture.startLocation) > 28 { draggedIndex = nil; return }
                                        }
                                        guard let index = draggedIndex, points.indices.contains(index),
                                              let speed: Double = proxy.value(atY: gesture.location.y - frame.minY) else { return }
                                        let minimum = 20.0
                                        points[index].speed = min(100, max(minimum, (speed * 100 / maximumRPM).rounded()))
                                        model.editableCurve = points
                                    }
                                    .onEnded { _ in draggedIndex = nil })
                        }
                    }
                    .transaction {
                        $0.animation = nil
                        $0.disablesAnimations = true
                    }
                }
                .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.8), value: model.editableCurve)
                .animation(reduceMotion ? nil : .linear(duration: 0.5), value: monitor.sensors.temperature.value)
                .padding(.top, 20)
                .onChange(of: model.selectedCurveFan) { _, _ in
                    draggedIndex = nil
                    hoveredTemperature = nil
                }
                .onChange(of: canEdit) { _, _ in
                    draggedIndex = nil
                    hoveredTemperature = nil
                }
    }
    private func distance(_ point: CurvePoint, _ proxy: ChartProxy, _ frame: CGRect, _ location: CGPoint) -> Double {
        guard let x = proxy.position(forX: point.temperature), let y = proxy.position(forY: point.speed * maximumRPM / 100) else { return .infinity }
        return hypot(x + frame.minX - location.x, y + frame.minY - location.y)
    }
}

private struct CurveSlider: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var point: CurvePoint
    let isDisabled: Bool
    let maximumRPM: Double
    private let minimumPercent = 20.0
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("\(Int(point.temperature)) °C").frame(width: 50, alignment: .leading)
            Slider(value: Binding(get: {
                min(100, max(minimumPercent, point.speed)) * maximumRPM / 100
            }, set: {
                point.speed = ($0 * 100 / maximumRPM).rounded()
            }), in: (minimumPercent * maximumRPM / 100)...maximumRPM)
                .tint(.accentColor)
                .frame(maxWidth: .infinity)
                .disabled(isDisabled)
                .accessibilityLabel("\(Int(point.temperature)) °C")
            let rpm = Int(point.speed * maximumRPM / 100)
            Text("\(rpm) RPM").monospacedDigit().frame(width: 100, alignment: .trailing)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: rpm)
                .foregroundStyle(isDisabled ? Color.secondary : Color.primary)
                .opacity(isDisabled ? 0.5 : 1)
        }
    }
}

struct LightingPage: View {
    @ObservedObject var lighting: KeyboardLightingModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingDiagnostics = false
    @State private var showingApplied = false

    var body: some View {
        ScrollView {
        HStack(alignment: .top, spacing: 32) {
        VStack(alignment: .leading, spacing: 16) {
            Text(translated(lighting.status))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 12) {
            Text(label("基础控制", "Basic Controls")).font(.subheadline).bold().foregroundStyle(.secondary)
                .gridCellColumns(3)
            GridRow {
                parameterLabel(t("mode"))
                Picker(t("mode"), selection: $lighting.configuration.effect) {
                    ForEach(LightingEffect.allCases) { effect in
                        Text(effectTitle(effect)).tag(effect)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .disabled(lighting.isBusy)
                .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 0, height: 0)
            }
                GridRow {
                    parameterLabel(t("brightness"))
                    Slider(value: Binding(get: { Double(lighting.configuration.brightness) },
                        set: { lighting.configuration.brightness = Int($0.rounded()) }), in: 0...4, step: 1)
                        .frame(maxWidth: .infinity)
                    Text("\(lighting.configuration.brightness)/4").monospacedDigit().lineLimit(1).gridColumnAlignment(.trailing)
                        .fixedSize()
                        .contentTransition(.numericText())
                        .animation(.spring(duration: 0.2), value: lighting.configuration.brightness)
                }
                .disabled(lighting.isBusy || lighting.configuration.effect == .off)
            GridRow {
                parameterLabel(t("period"))
                Slider(value: $lighting.configuration.period, in: LightingConfiguration.periodRange, step: 0.5)
                    .frame(maxWidth: .infinity)
                Text(String(format: "%.1f s", lighting.configuration.period)).monospacedDigit().lineLimit(1).gridColumnAlignment(.trailing)
                    .fixedSize()
                    .contentTransition(.numericText())
                    .animation(.spring(duration: 0.2), value: lighting.configuration.period)
            }
            .disabled(lighting.isBusy || !lighting.configuration.effect.isAnimated)
            .opacity(lighting.configuration.effect.isAnimated ? 1 : 0.5)
            if lighting.configuration.effect.isAnimated {
            Divider()
                .opacity(0.5)
                .padding(.vertical, 12)
                .gridCellColumns(3)
                .gridCellUnsizedAxes(.horizontal)
            Text(label("模式专属控制", "Effect Controls")).font(.subheadline).bold().foregroundStyle(.secondary)
                .gridCellColumns(3)
            effectParameters
            }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if lighting.configuration.effect.usesSelectedColors {
                Divider()
                HStack {
                    Text(t("zoneRGB")).font(.headline)
                    Spacer()
                    Button(t("chooseAll")) {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            lighting.selectedZone = nil
                        }
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    }
                        .buttonStyle(.bordered).controlSize(.small)
                        .disabled(lighting.isBusy)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44, maximum: 60), spacing: 12, alignment: .leading)], alignment: .leading, spacing: 12) {
                    ForEach(0..<LightingConfiguration.zoneCount, id: \.self) { zone in
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                lighting.selectedZone = zone
                            }
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(lighting.configuration.colors[zone].displayColor)
                                    .aspectRatio(1, contentMode: .fit)
                                    .animation(.easeInOut(duration: 0.3), value: lighting.configuration.colors[zone])
                                    .overlay {
                                        if lighting.selectedZone == zone {
                                            RoundedRectangle(cornerRadius: 4)
                                                .strokeBorder(Color.accentColor, lineWidth: 2)
                                        }
                                    }
                                Text(localized("lightingZone", zone + 1)).font(.caption2).foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .scaleEffect(lighting.selectedZone == zone ? 1.05 : 1)
                        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: lighting.selectedZone)
                        .accessibilityLabel(localized("lightingZone", zone + 1))
                        .accessibilityValue(lighting.configuration.colors[zone].hex)
                        .accessibilityAddTraits(lighting.selectedZone == zone ? .isSelected : [])
                        .disabled(lighting.isBusy)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            DisclosureGroup(t("deviceDiagnostics"), isExpanded: $showingDiagnostics) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(translated(lighting.report?.scan.status ?? t("openPageScan"))).font(.subheadline)
                    Button { Task { await lighting.exportDiagnostics() } } label: {
                        Label(t("export_diagnostics"), systemImage: "square.and.arrow.up")
                    }.buttonStyle(.bordered).controlSize(.small).disabled(!lighting.canExport)
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: lighting.configuration.effect)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
            Text(label("配色预设", "Color Presets")).font(.headline)
            zonePresets
                .disabled(!lighting.configuration.effect.usesSelectedColors)
            }
            .padding(.vertical, 4)
            Divider()
            if lighting.configuration.effect.usesSelectedColors {
            VStack(alignment: .leading, spacing: 10) {
                Text(lighting.selectedZone.map { localized("editingLightingZone", $0 + 1) } ?? t("globalLightingSettings"))
                    .font(.headline)
                LightingColorEditor(lighting: lighting)
            }
            .padding(.vertical, 4)
            .id(lighting.selectedZone.map(String.init) ?? "global")
            .transition(.opacity.combined(with: .move(edge: .trailing)))
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: lighting.selectedZone)
                .disabled(lighting.isBusy)
            }
            Divider()
            Button { lighting.loadSaved() } label: {
                Label(t("savedLighting"), systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(.link)
            .controlSize(.small)
            .disabled(!lighting.canControl)
        }
        .padding(.top, 16)
        .padding(.leading, 16)
        .frame(width: 260, alignment: .topLeading)
        .overlay(alignment: .leading) { Divider() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .toolbar {
            ToolbarItemGroup {
                Button { Task { await lighting.refresh() } } label: {
                    Label(t("refreshInterface"), systemImage: "arrow.clockwise")
                }.disabled(lighting.isBusy)
                Button { lighting.apply() } label: {
                    Label(t("apply"), systemImage: "checkmark")
                }.disabled(!lighting.canControl)
            }
        }
        .task { if lighting.report == nil { await lighting.refresh() } }
        .onChange(of: lighting.configuration.effect) { _, effect in
            if !effect.usesSelectedColors { lighting.selectedZone = nil }
        }
        .onChange(of: lighting.successfulApplyCount) { _, _ in
            showingApplied = true
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        .task(id: lighting.successfulApplyCount) {
            guard lighting.successfulApplyCount > 0 else { return }
            do { try await Task.sleep(for: .milliseconds(1500)) }
            catch { return }
            showingApplied = false
        }
    }

    private func label(_ chinese: String, _ english: String) -> String {
        AppLocalization.shared.resolvedLanguage == .chinese ? chinese : english
    }

    private func parameterLabel(_ title: String) -> some View {
        Text(title)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: 60, alignment: .leading)
            .gridColumnAlignment(.leading)
    }

    private var zonePresets: some View {
        VStack(alignment: .leading, spacing: 10) {
            Menu {
                ForEach(LightingColorPreset.allCases) { preset in
                    Button(label(preset.chineseTitle, preset.englishTitle)) {
                        lighting.configuration.colors = preset.colors
                    }
                }
            } label: {
                Label(
                    LightingColorPreset.allCases.first(where: { $0.colors == lighting.configuration.colors })
                        .map { label($0.chineseTitle, $0.englishTitle) } ?? label("自定义", "Custom"),
                    systemImage: "paintpalette")
            }
            .fixedSize()
            .disabled(lighting.isBusy)
            HStack(spacing: 0) {
                ForEach(0..<LightingConfiguration.zoneCount, id: \.self) { zone in
                    Rectangle().fill(lighting.configuration.colors[zone].displayColor)
                }
            }
            .frame(width: 120)
            .frame(height: 16)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .accessibilityLabel(label("24 区配色预览", "24-zone color preview"))
        }
    }

    @ViewBuilder private var effectParameters: some View {
        let effect = lighting.configuration.effect
        Group {
            if [.rainbow, .wave, .ripple, .roulette].contains(effect) {
                GridRow {
                parameterLabel(label("方向", "Direction"))
                Picker(label("方向", "Direction"), selection: $lighting.configuration.parameters.reverse) {
                    Text(label("正向", "Forward")).tag(false)
                    Text(label("反向", "Reverse")).tag(true)
                }.labelsHidden().pickerStyle(.segmented)
                Color.clear.frame(width: 0, height: 0)
                }
            }
            if effect == .rainbow {
                parameterSlider(label("光谱跨度", "Spectrum span"), value: $lighting.configuration.parameters.spectrumWidth, range: 0.25...4)
            }
            if effect == .breathing {
                parameterSlider(label("最低亮度", "Minimum brightness"), value: $lighting.configuration.parameters.minimumBrightness, range: 0...1)
                parameterSlider(label("暗部停留", "Dark hold"), value: $lighting.configuration.parameters.darkHold, range: 0...0.8)
            }
            if effect == .wave {
                parameterSlider(label("波宽", "Wave width"), value: $lighting.configuration.parameters.waveWidth, range: 0.25...4)
            }
            if effect == .ripple {
                parameterSlider(label("扩散起点", "Origin"), value: $lighting.configuration.parameters.origin, range: 0...1)
                parameterSlider(label("扩散跨度", "Spread"), value: $lighting.configuration.parameters.spread, range: 0.1...1)
            }
            if effect == .roulette {
                parameterSlider(label("拖尾长度", "Trail length"), value: $lighting.configuration.parameters.trail, range: 0.05...1)
            }
            if effect == .colorCycle {
                Toggle(label("自定义配色", "Custom palette"), isOn: $lighting.configuration.parameters.customPalette)
                    .gridCellColumns(3)
                if lighting.configuration.parameters.customPalette {
                    ForEach(lighting.configuration.parameters.palette.indices, id: \.self) { index in
                        ColorPicker(label("颜色 \(index + 1)", "Color \(index + 1)"),
                                    selection: Binding(get: {
                            lighting.configuration.parameters.palette[index].displayColor
                        }, set: { color in
                            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                            lighting.configuration.parameters.palette[index] = LightingRGB(
                                red: UInt8((min(1, max(0, rgb.redComponent)) * 255).rounded()),
                                green: UInt8((min(1, max(0, rgb.greenComponent)) * 255).rounded()),
                                blue: UInt8((min(1, max(0, rgb.blueComponent)) * 255).rounded()))
                        }), supportsOpacity: false)
                        .gridCellColumns(3)
                    }
                }
            }
        }.disabled(lighting.isBusy)
    }

    private func parameterSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
            GridRow {
                parameterLabel(title)
                Slider(value: value, in: range, step: 0.05).accessibilityLabel(title)
                    .frame(maxWidth: .infinity)
                Text(String(format: "%.2f", value.wrappedValue)).monospacedDigit().lineLimit(1).gridColumnAlignment(.trailing)
                    .fixedSize()
            }
    }
}

private struct LightingColorEditor: View {
    @ObservedObject var lighting: KeyboardLightingModel
    @State private var hexText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
            GridRow {
                Text(lighting.selectedZone == nil ? t("allZonesColor") : t("lightingColor"))
                ColorPicker("", selection: Binding(
                    get: { lighting.editorColor.displayColor },
                    set: { color in
                        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                        let hex = String(format: "#%02X%02X%02X",
                            Int((rgb.redComponent * 255).rounded()),
                            Int((rgb.greenComponent * 255).rounded()),
                            Int((rgb.blueComponent * 255).rounded()))
                        if let value = LightingRGB(hex: hex) { lighting.setColor(value) }
                    }
                ), supportsOpacity: false)
                .labelsHidden()
                .fixedSize()
                .gridColumnAlignment(.leading)
            }
            GridRow {
                Text("HEX")
                TextField("#RRGGBB", text: Binding(get: { hexText }, set: {
                    hexText = $0
                    if let color = LightingRGB(hex: $0) { lighting.setColor(color) }
                }))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 96)
                    .gridColumnAlignment(.leading)
                    .onSubmit {
                        if let color = LightingRGB(hex: hexText) { lighting.setColor(color) }
                    }
            }
            }
            .onAppear { hexText = lighting.editorColor.hex }
            .onChange(of: lighting.editorColor) { _, color in hexText = color.hex }
            .onChange(of: lighting.selectedZone) { _, _ in hexText = lighting.editorColor.hex }
            if lighting.selectedZone != nil {
                Button(t("applyToAllZones")) {
                    guard let color = LightingRGB(hex: hexText) else { return }
                    lighting.selectedZone = nil
                    lighting.setColor(color)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(LightingRGB(hex: hexText) == nil || !lighting.canControl)
            }
        }
    }
}
/*
                LabeledContent(t("mode")) {
                Picker(t("mode"), selection: $lighting.configuration.effect) {
                    ForEach(lighting.availableEffects) { effect in Text(effectTitle(effect)).tag(effect) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .disabled(lighting.isBusy)
                }
                HStack(spacing: 12) {
                    Text(t("brightness")).frame(width: 64, alignment: .leading)
                    Slider(value: Binding(get: { Double(lighting.configuration.brightness) },
                        set: { lighting.configuration.brightness = Int($0.rounded()) }), in: 0...4, step: 1)
                        .accessibilityLabel(t("brightnessLabel"))
                    Text("\(lighting.configuration.brightness)/4").monospacedDigit().frame(width: 48, alignment: .trailing)
                }.disabled(lighting.isBusy || lighting.configuration.effect == .off)
                HStack(spacing: 12) {
                    Text(t("period")).frame(width: 64, alignment: .leading)
                    Slider(value: $lighting.configuration.period, in: LightingConfiguration.periodRange, step: 0.5)
                        .accessibilityLabel(t("period"))
                    Text(String(format: "%.1f s", lighting.configuration.period)).monospacedDigit().frame(width: 56, alignment: .trailing)
                }.disabled(lighting.isBusy || !lighting.configuration.effect.isAnimated)
                    .opacity(lighting.configuration.effect.isAnimated ? 1 : 0.5)
                Button { lighting.loadSaved() } label: { Label(t("savedLighting"), systemImage: "arrow.counterclockwise") }
                    .buttonStyle(.bordered).disabled(!lighting.canControl)
                Text(translated(lighting.status)).foregroundStyle(.secondary).textSelection(.enabled)
                if lighting.configuration.effect.usesSelectedColors {
                    Divider()
                    zonePresets
                    HStack {
                        Text(t("zoneRGB")).font(.headline)
                        Spacer()
                        Button(t("chooseAll")) { lighting.selectedZone = nil; showingInspector = true }
                            .disabled(lighting.isBusy)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(52), spacing: 8), count: 6), alignment: .leading, spacing: 10) {
                        ForEach(0..<LightingConfiguration.zoneCount, id: \.self) { zone in
                            Button { lighting.selectedZone = zone; showingInspector = true } label: {
                                VStack(spacing: 6) {
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color(.sRGB,
                                            red: Double(lighting.configuration.colors[zone].red) / 255,
                                            green: Double(lighting.configuration.colors[zone].green) / 255,
                                            blue: Double(lighting.configuration.colors[zone].blue) / 255,
                                            opacity: 1))
                                        .frame(width: 40, height: 40)
                                        .overlay {
                                            if lighting.selectedZone == zone {
                                                RoundedRectangle(cornerRadius: 4)
                                                    .stroke(Color.accentColor, lineWidth: 3)
                                                    .padding(-3)
                                            }
                                        }
                                        .overlay(alignment: .topTrailing) {
                                            if lighting.selectedZone == zone {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .symbolRenderingMode(.palette)
                                                    .foregroundStyle(Color.accentColor, Color(nsColor: .windowBackgroundColor))
                                                    .offset(x: 7, y: -7)
                                            }
                                        }
                                    Text(localized("lightingZone", zone + 1)).font(.caption2).foregroundStyle(.secondary)
                                }.frame(maxWidth: .infinity).padding(4)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(localized("zoneColor", zone + 1))
                            .accessibilityValue(lighting.configuration.colors[zone].hex)
                            .accessibilityAddTraits(lighting.selectedZone == zone ? .isSelected : [])
                            .disabled(lighting.isBusy)
                        }
                    }
                    Divider().padding(.top, 16)
                }
                if let sent = lighting.lastSentDescription { Text(localized("lastApplied", translated(sent))).foregroundStyle(.secondary) }
                Divider()
                DisclosureGroup(t("deviceDiagnostics"), isExpanded: $showingDiagnostics) {
                    VStack(alignment: .leading, spacing: 12) {
                    Text(translated(lighting.report?.scan.status ?? t("openPageScan")))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let scan = lighting.report?.scan {
                        ForEach(scan.devices) { device in
                            LabeledContent(device.name) {
                                Text("\(device.identifier) · \(device.transport)")
                                    .multilineTextAlignment(.trailing).textSelection(.enabled)
                            }.frame(maxWidth: .infinity)
                        }
                    }
                    Button { Task { await lighting.exportDiagnostics() } } label: {
                        Label(t("export_diagnostics"), systemImage: "square.and.arrow.up")
                    }.buttonStyle(.bordered).controlSize(.small).disabled(!lighting.canExport)
                    }
                }
            }
            .frame(maxWidth: 850, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .inspector(isPresented: Binding(
            get: {
                showingInspector &&
                lighting.configuration.effect.usesSelectedColors
            },
            set: { showingInspector = $0 }
        )) {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(lighting.selectedZone.map { localized("editingLightingZone", $0 + 1) } ?? t("globalLightingSettings"))
                    .font(.headline)
                LightingColorEditor(lighting: lighting)
            }
            .controlSize(.small)
            .disabled(lighting.isBusy || !lighting.configuration.effect.usesSelectedColors)
            .padding(24)
        }
        .inspectorColumnWidth(min: 250, ideal: 280, max: 300)
        }
        .toolbar {
            ToolbarItemGroup {
                Button { Task { await lighting.refresh() } } label: { Label(t("refreshInterface"), systemImage: "arrow.clockwise") }
                    .labelStyle(.titleAndIcon).disabled(lighting.isBusy).help(t("refreshInterface"))
                Button { lighting.turnOn() } label: { Label(t("turnOn"), systemImage: "lightbulb") }
                    .disabled(!lighting.canControl).help(t("turnOn"))
                Button { lighting.turnOff() } label: { Label(t("turnOff"), systemImage: "lightbulb.slash") }
                    .disabled(!lighting.canControl).help(t("turnOff"))
                if lighting.isAnimating {
                    Button { lighting.stopAnimation() } label: { Label(t("pause"), systemImage: "pause") }.help(t("pause"))
                }
                Button { lighting.apply() } label: { Label(t("apply"), systemImage: "checkmark") }
                    .labelStyle(.titleAndIcon).disabled(!lighting.canControl).help(t("apply"))
            }
        }
        .task { if lighting.report == nil { await lighting.refresh() } }
    }
}

private struct LightingColorEditor: View {
    @ObservedObject var lighting: KeyboardLightingModel
    @State private var hexText = ""
    var body: some View {
        LabeledContent(lighting.selectedZone == nil ? t("allZonesColor") : t("lightingColor")) {
            ColorPicker("", selection: $lighting.editorCGColor, supportsOpacity: false)
                .labelsHidden()
                .accessibilityLabel(lighting.selectedZone == nil ? t("allZonesColor") : t("lightingColor"))
        }
        LabeledContent("HEX") {
        TextField("#RRGGBB", text: Binding(get: { hexText }, set: {
            hexText = $0
            if let color = LightingRGB(hex: $0) { lighting.setColor(color) }
        }))
        .textFieldStyle(.roundedBorder)
        .frame(width: 110)
        .font(.body.monospaced()).accessibilityLabel(t("six_digit_rgb_hexadecimal_color"))
        .onAppear { hexText = lighting.editorColor.hex }
        .onChange(of: lighting.editorColor) { _, color in hexText = color.hex }
        .onChange(of: lighting.selectedZone) { _, _ in hexText = lighting.editorColor.hex }
        }
        Button(t("applyToAllZones")) {
            let color = lighting.editorColor
            lighting.selectedZone = nil
            lighting.setColor(color)
        }.buttonStyle(.borderedProminent)
            .disabled(LightingRGB(hex: hexText) == nil)
        if LightingRGB(hex: hexText) == nil { Text(t("enter_a_six_digit_rgb_value_such_as_3366ff")).foregroundStyle(.red) }
    }
}

*/

private struct PointingHandOnHover: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    @State private var cursorPushed = false

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                if inside && isEnabled {
                    guard !cursorPushed else { return }
                    NSCursor.pointingHand.push()
                    cursorPushed = true
                } else {
                    resetCursor()
                }
            }
            .onChange(of: isEnabled) { _, enabled in
                if !enabled { resetCursor() }
            }
            .onDisappear { resetCursor() }
    }

    private func resetCursor() {
        guard cursorPushed else { return }
        NSCursor.pop()
        cursorPushed = false
    }
}

struct FullWidthDisclosureStyle: DisclosureGroupStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var info: DriverParameterInfo? = nil

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
            Button {
                withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8, blendDuration: 0.2)) {
                    configuration.isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 12)
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                        .accessibilityHidden(true)
                    configuration.label
                }
                .frame(maxWidth: info == nil ? .infinity : nil, minHeight: 32, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(PointingHandOnHover())
            .accessibilityValue(Text(configuration.isExpanded
                ? bilingual("已展开", "Expanded") : bilingual("已折叠", "Collapsed")))
                if let info { info }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 0) {
                if configuration.isExpanded {
                    configuration.content
                        .padding(.top, 12)
                        .transition(reduceMotion ? .identity : .opacity.combined(with: .move(edge: .top)))
                }
            }
                .clipped()
                .allowsHitTesting(configuration.isExpanded)
                .accessibilityHidden(!configuration.isExpanded)
                .disabled(!configuration.isExpanded)
        }
    }
}

struct DriverParameterInfo: View {
    let title: String
    var lead: String = ""
    let detail: String
    @State private var presented = false

    var body: some View {
        Button {
            presented.toggle()
        } label: {
            Image(systemName: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(minWidth: 20, minHeight: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(PointingHandOnHover())
        .accessibilityLabel(Text(bilingual("\(title)说明", "About \(title)")))
        .popover(isPresented: $presented, attachmentAnchor: .point(.top), arrowEdge: .top) {
            (lead.isEmpty ? Text(detail) : Text("\(Text(lead).bold()) \(Text(detail))"))
                .font(.body)
                .lineSpacing(4)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(16)
                .frame(width: 250, alignment: .leading)
                .presentationBackground(.regularMaterial)
        }
    }
}

struct DriverInstallHeading: View {
    let title: String
    let installed: Bool?
    @Environment(\.loadedHardwareDrivers) private var loadedDrivers
    var driver: OpenCoreDriverInstaller.Driver = .ec
    let install: () -> Void
    var installEnabled = true
    var rowLabel: String? = nil
    var update: (installed: String, bundled: String)? = nil

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                if let update {
                    Text("\(update.installed) → \(update.bundled)")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                } else {
                    installationStatus
                }
                Button(update != nil ? bilingual("更新…", "Update…")
                       : driver == .wifi ? bilingual("驱动替换…", "Replace Driver…")
                       : installed == true || loadedDrivers.contains(driver) ? bilingual("重新安装…", "Reinstall…") : bilingual("安装 Kext…", "Install Kext…"),
                       systemImage: driver == .wifi ? "arrow.left.arrow.right" : "arrow.down.to.line", action: install)
                .buttonStyle(.bordered)
                .disabled(!installEnabled)
                .fixedSize()
                .accessibilityLabel(Text(update != nil ? bilingual("更新 \(title)", "Update \(title)") : driver == .wifi ? bilingual("替换无线网卡驱动", "Replace wireless driver") : bilingual("安装 \(title)", "Install \(title)")))
            }
        } label: {
            if let rowLabel {
                Text(rowLabel)
            } else {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            }
        }
    }

    private var installationStatus: some View {
        Text(loadedDrivers.contains(driver) ? bilingual("已加载", "Loaded")
             : installed == true ? bilingual("已安装", "Installed")
             : installed == false ? bilingual("未安装", "Not Installed")
             : bilingual("待检测", "Not Checked"))
            .font(.caption).foregroundStyle(.secondary)
    }
}

private extension EnvironmentValues {
    @Entry var loadedHardwareDrivers: Set<OpenCoreDriverInstaller.Driver> = []
}

struct DriverConfigurationPage: View {
    private static let showsHybridDrivers: Bool = {
        func cpuIdentifier(_ key: String) -> String? {
            var size = 0
            guard sysctlbyname(key, nil, &size, nil, 0) == 0, size > 0 else { return nil }
            var bytes = [UInt8](repeating: 0, count: size)
            guard sysctlbyname(key, &bytes, &size, nil, 0) == 0 else { return nil }
            return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        guard cpuIdentifier("machdep.cpu.vendor") == "GenuineIntel",
              let brand = cpuIdentifier("machdep.cpu.brand_string") else { return false }
        return brand.range(
            of: #"\b(?:i[3579]-(?:1[2-9]|[2-9][0-9])[0-9]{3}[A-Z]*|Core(?:\(TM\))?\s+(?:Ultra\s+)?[3579]\s+[1-9][0-9]{2}[A-Z]*)\b"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil
    }()
    @StateObject private var efi = EFIMountModel()
    @State private var checkedLocation: URL?
    @State private var installedDrivers: Set<OpenCoreDriverInstaller.Driver>?
    @State private var loadedDriverVersions: [OpenCoreDriverInstaller.Driver: String] = [:]
    private var loadedDrivers: Set<OpenCoreDriverInstaller.Driver> { Set(loadedDriverVersions.keys) }
    private func driverUpdate(_ driver: OpenCoreDriverInstaller.Driver) -> (installed: String, bundled: String)? {
        OpenCoreDriverInstaller.bundledUpdate(for: driver, at: checkedLocation, loadedVersion: loadedDriverVersions[driver])
    }
    @State private var loadRefresh = 0
    @State private var ecExpanded = false
    @State private var driverInstallExpanded = false
    @State private var processorSettingsExpanded = false
    @State private var wifiExpanded = false
    @State private var wifiAdapter: OpenCoreDriverInstaller.WiFiAdapter?
    @State private var compatibleWiFiDrivers: [String] = []
    @State private var wifiDriverName = "ForbiddenItlwm.kext"
    @State private var wifiConfigURL: URL?
    @State private var wifiConfigRevision = 0
    @State private var wifiBusy = false
    @State private var wifiProgress: Double?
    @State private var wifiStatus = ""
    @State private var wifiSpeed = ""
    @State private var wifiUpdate: (tag: String, asset: WiFiDriverDownload.Release.Asset)?
    @State private var wifiTransfer: UUID?
    @ObservedObject var model: MSIControlModel
    @ObservedObject var monitor: SystemMonitor
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                EFIMountSection(model: efi)
                Divider()
                DisclosureGroup(isExpanded: $driverInstallExpanded) {
                    VStack(alignment: .leading, spacing: 12) {
                        DriverInstallHeading(title: "MSI EC Bridge", installed: installedDrivers?.contains(.ec),
                                             install: { install(.ec) }, rowLabel: "MSI EC Bridge", update: driverUpdate(.ec))
                        if Self.showsHybridDrivers {
                            Divider()
                            DriverInstallHeading(title: "IntelHybridCores", installed: installedDrivers?.contains(.cores),
                                                 driver: .cores, install: { install(.cores) }, rowLabel: "IntelHybridCores",
                                                 update: driverUpdate(.cores))
                            Divider()
                            DriverInstallHeading(title: "HybridPM · XE-PM", installed: installedDrivers?.contains(.power),
                                                 driver: .power, install: { install(.power) }, rowLabel: "HybridPM · XE-PM",
                                                 update: driverUpdate(.power))
                        }
                    }
                } label: {
                    Text(bilingual("驱动安装", "Driver Installation")).font(.headline)
                        .accessibilityAddTraits(.isHeader)
                }
                Divider()
                DisclosureGroup(isExpanded: $ecExpanded) {
                VStack(alignment: .leading, spacing: 12) {
                driverRow("MSI EC Bridge", translated(monitor.ecStatus))
                Divider()
                driverRow(t("ecIdentity"), translated(monitor.ecIdentity))
                Divider()
                driverRow("OpenCore", monitor.openCoreVersion.map { "\(t("openCoreDetected")) · \($0)" } ?? t("openCoreVersionUnavailable"),
                          secondaryValue: monitor.openCoreVersion == nil)
                Text(bilingual("自动备份并更新 config.plist，完成后需重启。", "config.plist is backed up and updated automatically. Restart afterward."))
                    .font(.caption).foregroundStyle(.secondary)
                }
                } label: {
                    Text(t("ecDriverFirmware")).font(.headline)
                }
                if Self.showsHybridDrivers {
                    Divider()
                    DisclosureGroup(isExpanded: $processorSettingsExpanded) {
                        VStack(alignment: .leading, spacing: 12) {
                            HybridPrioritySettings(onApply: model.reportSettingsApplied, refreshRevision: loadRefresh)
                            Divider()
                            HybridPMSettings(onApply: model.reportSettingsApplied, refreshRevision: loadRefresh)
                        }
                    } label: {
                        Text(bilingual("CPU 调度与性能管理", "CPU Scheduling and Performance Management"))
                            .font(.headline).accessibilityAddTraits(.isHeader)
                    }
                }
                Divider()
                NullMothDriverSettings(configURL: wifiConfigURL, revision: wifiConfigRevision)
                Divider()
                DisclosureGroup(isExpanded: $wifiExpanded) {
                ForbiddenWiFiSettings(efi: efi, installed: installedDrivers?.contains(.wifi),
                                      adapter: wifiAdapter, compatibleDrivers: compatibleWiFiDrivers, driverName: $wifiDriverName,
                                      target: wifiConfigURL, revision: wifiConfigRevision, onInstall: { install(.wifi) }) {
                driverRow(bilingual("当前驱动版本（EFI）", "Current Driver Version (EFI)"), currentWiFiVersion)
                LabeledContent(bilingual("驱动更新", "Driver Updates")) {
                    Button(bilingual("检查驱动更新", "Check Driver Updates"), systemImage: "arrow.clockwise") {
                        manageWiFi(download: false)
                    }
                    .disabled(wifiBusy || !compatibleWiFiDrivers.contains(wifiDriverName))
                }
                if let update = wifiUpdate {
                    LabeledContent(bilingual("可下载版本", "Available Version")) {
                        HStack {
                            Text(update.tag)
                            Button(bilingual("下载", "Download"), systemImage: "arrow.down.circle") {
                                manageWiFi(download: true)
                            }
                            .disabled(wifiBusy)
                        }
                    }
                }
                if let wifiProgress {
                    ProgressView(value: wifiProgress)
                } else if wifiBusy {
                    ProgressView().controlSize(.small)
                }
                if !wifiStatus.isEmpty {
                    Text([wifiStatus, wifiSpeed].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                }
                .disabled(wifiBusy)
                } label: {
                    Text(bilingual("无线网卡", "Wireless Network")).font(.headline)
                }
            }
            .frame(minWidth: 0, maxWidth: 700)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 40)
            .labeledContentStyle(DriverControlRowStyle())
            .environment(\.loadedHardwareDrivers, loadedDrivers)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: loadRefresh) {
            let result = await Task.detached(priority: .utility) { OpenCoreDriverInstaller.loadedDriverVersions() }.value
            if !Task.isCancelled { loadedDriverVersions = result }
            let adapter = await Task.detached(priority: .utility) { OpenCoreDriverInstaller.detectWiFiAdapter() }.value
            guard !Task.isCancelled else { return }
            wifiAdapter = adapter
            compatibleWiFiDrivers = adapter.map { OpenCoreDriverInstaller.compatibleWiFiDrivers(for: $0) } ?? []
            if !compatibleWiFiDrivers.contains(wifiDriverName) {
                selectWiFiDriver()
            }
        }
        .onChange(of: efi.mountPoint, initial: true) { _, path in
            checkDrivers(at: path.map { URL(fileURLWithPath: $0) })
        }
        .onChange(of: wifiDriverName) {
            wifiUpdate = nil
            if !wifiBusy { wifiStatus = "" }
        }
        .toolbar {
            ToolbarItemGroup {
                Button {
                    Task {
                        let previousMount = efi.mountPoint
                        await efi.refresh()
                        // A changed mount point is handled by onChange.
                        if efi.mountPoint == previousMount {
                            checkDrivers(at: efi.mountPoint.map { URL(fileURLWithPath: $0) })
                        }
                        monitor.refresh()
                        loadRefresh += 1
                    }
                } label: { Label(t("refreshDriverStatus"), systemImage: "arrow.clockwise") }
                    .labelStyle(.titleAndIcon).help(t("refreshDriverStatus"))
                    .disabled(efi.isBusy || wifiBusy)
            }
        }
        .alert(bilingual("Kext 安装", "Kext Installation"), isPresented: $model.showingInstallResult) {
            Button(t("ok"), role: .cancel) {}
        } message: { Text(translated(model.installMessage)) }
    }

    private func install(_ driver: OpenCoreDriverInstaller.Driver) {
        if driver == .wifi { manageWiFi(download: true); return }
        model.installDriver(driver) { checkDrivers(at: $0) }
    }

    private func manageWiFi(download: Bool) {
        guard !wifiBusy else { return }
        let name = wifiDriverName
        let target = wifiConfigURL
        let sources = WiFiDriverDownload.sources(for: name)
        guard let primary = sources.first else { return }
        let cached = download ? wifiUpdate : nil
        let revision = wifiConfigRevision
        if !download { wifiUpdate = nil }
        wifiBusy = true
        wifiStatus = bilingual("正在查询 GitHub…", "Checking GitHub…")
        Task { @MainActor in
            defer {
                wifiBusy = false
                wifiProgress = nil
                wifiSpeed = ""
                wifiTransfer = nil
            }
            do {
                let latest: String
                let asset: WiFiDriverDownload.Release.Asset
                if let cached {
                    (latest, asset) = (cached.tag, cached.asset)
                } else {
                    let result = try await WiFiDriverDownload.latest(primary)
                    (latest, asset) = (result.0.tag_name, result.1)
                }
                guard revision == wifiConfigRevision, name == wifiDriverName else { return }
                if !download {
                    let installed = target.flatMap { OpenCoreDriverInstaller.wifiVersion(at: $0, name: name) }
                    let comparison = installed.map { WiFiDriverDownload.compareVersions(latest, $0) }
                    if comparison == nil || comparison == .orderedDescending {
                        wifiUpdate = (latest, asset)
                        wifiStatus = ""
                    } else if comparison == .orderedSame {
                        wifiStatus = bilingual("已是最新版本", "Up to date")
                    } else {
                        wifiStatus = bilingual("EFI 中的版本更新", "EFI has a newer version")
                    }
                    return
                }
                let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
                defer { try? FileManager.default.removeItem(at: root) }
                var bundles: [String: URL] = [:]
                for (index, source) in sources.enumerated() {
                    wifiStatus = bilingual("正在查询下载资源…", "Checking download assets…")
                    let item = index == 0 ? asset : try await WiFiDriverDownload.latest(source).1
                    let transfer = UUID()
                    wifiTransfer = transfer
                    wifiStatus = bilingual("正在连接…", "Connecting…") + " " + item.name
                    let directory = root.appendingPathComponent(String(index))
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
                    let count = Double(sources.count)
                    try await WiFiDriverDownload.download(item, into: directory, processing: {
                        wifiTransfer = nil
                        wifiProgress = nil
                        wifiSpeed = ""
                        wifiStatus = bilingual("正在校验并解压…", "Verifying and extracting…")
                    }) { fraction, bytesPerSecond in
                        Task { @MainActor in
                            guard wifiTransfer == transfer else { return }
                            wifiStatus = item.name
                            wifiProgress = max(wifiProgress ?? 0, (Double(index) + fraction) / count)
                            wifiSpeed = ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file) + "/s"
                        }
                    }
                    let contents = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey])
                    while let bundle = contents?.nextObject() as? URL {
                        guard bundle.pathExtension == "kext",
                              bundle.resolvingSymlinksInPath().path.hasPrefix(directory.resolvingSymlinksInPath().path + "/"),
                              FileManager.default.fileExists(atPath: bundle.appendingPathComponent("Contents/Info.plist").path)
                        else { continue }
                        contents?.skipDescendants()
                        if bundles[bundle.lastPathComponent] == nil { bundles[bundle.lastPathComponent] = bundle }
                    }
                }
                guard revision == wifiConfigRevision, name == wifiDriverName else { return }
                let archiveNames = WiFiDriverDownload.archiveBundleNames(for: name)
                guard let original = archiveNames.compactMap({ bundles[$0] }).first else {
                    wifiStatus = bilingual("下载包中找不到驱动，EFI 未修改：", "Driver missing from the archive. EFI was not changed: ") + archiveNames.joined(separator: ", ")
                    return
                }
                if original.lastPathComponent != name {
                    let renamed = root.appendingPathComponent(name)
                    try FileManager.default.moveItem(at: original, to: renamed)
                    bundles[name] = renamed
                }
                wifiSpeed = ""
                wifiStatus = bilingual("下载完成", "Download complete")
                model.installDriver(.wifi, wifiDriverName: name, downloads: bundles) { checkDrivers(at: $0) }
            } catch {
                wifiStatus = bilingual("驱动操作失败：", "Driver operation failed: ") + error.localizedDescription
            }
        }
    }

    private func checkDrivers(at location: URL?) {
        wifiUpdate = nil
        wifiStatus = ""
        checkedLocation = location
        installedDrivers = location.flatMap { OpenCoreDriverInstaller.installedDrivers(at: $0) }
        wifiConfigURL = location.flatMap { OpenCoreDriverInstaller.wifiConfiguration(at: $0)?.url }
        wifiConfigRevision += 1
        selectWiFiDriver()
    }

    private var currentWiFiVersion: String {
        guard let location = checkedLocation,
              let configuration = OpenCoreDriverInstaller.wifiConfiguration(at: location)
        else { return bilingual("未检测到 EFI 配置", "EFI configuration not detected") }
        guard !configuration.enabled.isEmpty else { return bilingual("未启用", "Not enabled") }
        return configuration.enabled.map { name in
            let version = OpenCoreDriverInstaller.wifiVersion(at: configuration.url, name: name)
            return "\(name) · \(version ?? bilingual("版本未知", "Unknown version"))"
        }.joined(separator: "\n")
    }

    private func selectWiFiDriver() {
        let active = wifiConfigURL.flatMap { OpenCoreDriverInstaller.wifiConfiguration(at: $0)?.installed } ?? []
        wifiDriverName = active.first(where: { compatibleWiFiDrivers.contains($0) }) ?? compatibleWiFiDrivers.first ?? ""
    }

    private func driverRow(_ label: String, _ value: String, secondaryValue: Bool = false) -> some View {
        LabeledContent(label) {
            Text(value).foregroundStyle(secondaryValue ? .secondary : .primary).multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }.labeledContentStyle(DriverControlRowStyle())
    }
}
