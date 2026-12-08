import Combine
import ECControl
import Foundation
import KeyboardLighting

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case chinese = "zh-Hans"
    case english = "en"

    var id: String { rawValue }
    @MainActor var title: String {
        switch self {
        case .system: t("language_system")
        case .chinese: "简体中文"
        case .english: "English"
        }
    }
}

@MainActor
final class AppLocalization: ObservableObject {
    static let shared = AppLocalization()
    @Published var language: AppLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "appLanguage") }
    }
    var resolvedLanguage: AppLanguage {
        guard language == .system else { return language }
        let preferred = Locale.preferredLanguages.first ?? "en"
        return preferred.hasPrefix("zh") ? .chinese : .english
    }
    var locale: Locale { Locale(identifier: resolvedLanguage.rawValue) }

    private var languageBundle: Bundle {
        let resourceBundle = Bundle.module
        guard let path = resourceBundle.path(forResource: resolvedLanguage.rawValue, ofType: "lproj"),
              let bundle = Bundle(path: path) else { return resourceBundle }
        return bundle
    }

    private init() {
        if let raw = UserDefaults.standard.string(forKey: "appLanguage"), let value = AppLanguage(rawValue: raw) {
            language = value
        } else {
            language = .system
        }
    }

    func text(_ key: String) -> String {
        let semanticKey = LegacyLocalizationKeys.aliases[key] ?? key
        return languageBundle.localizedString(forKey: semanticKey,
            value: resolvedLanguage == .english ? Self.additionalEnglish[key] ?? key : key, table: "Localizable")
    }

    func display(_ text: String) -> String {
        guard resolvedLanguage == .english else { return text }
        if LegacyLocalizationKeys.aliases[text] != nil { return self.text(text) }
        var result = text
        for chinese in Self.additionalEnglish.keys.sorted(by: { $0.count > $1.count }) {
            result = result.replacingOccurrences(of: chinese, with: Self.additionalEnglish[chinese]!)
        }
        for chinese in LegacyLocalizationKeys.aliases.keys.sorted(by: { $0.count > $1.count }) {
            result = result.replacingOccurrences(of: chinese, with: self.text(chinese))
        }
        return result
    }

    private static let additionalEnglish: [String: String] = [
        "运行中 · 应用需保持运行": " running · Keep the app running",
        "系统进入睡眠，动画已停止；唤醒后可重新应用": "Animation stopped for sleep. Apply again after waking.",
        "灯效后台连接失败：": "Lighting worker connection failed: ",
        "诊断已导出（最近一次发送时的接口和结果）": "Diagnostics exported for the most recent transmission.",
        "EFI 已挂载": "EFI mounted",
        "EFI 已卸载": "EFI unmounted",
        "EFI 挂载状态校验失败": "EFI mount state verification failed",
        "返回仪表盘": "Back to Dashboard",
        "等待采样": "Waiting for sample",
        "逻辑核心": "Logical processor",
        "运行频率": "Active frequency",
        "有效频率": "Effective frequency",
        "性能核": "Performance core",
        "能效核": "Efficiency core",
        "普通核心": "Standard core",
        "空闲": "Idle",
        "温度偏高": "High temperature",
        "散热": "Cooling",
        "采样命令已复制": "Sampling command copied",
        "✓ 已复制": "Copied",
        "未能确认恢复，已取消退出": "Restore could not be verified. Quit cancelled.",
        "档位切换尚未结束，请稍后再退出": "Wait for the performance mode change before quitting.",
        "仅支持自动与手动": "Only automatic and manual control are supported",
        "当前固件或驱动不支持风扇模式写入": "This firmware or driver does not support changing fan mode",
        "当前 EC 固件没有匹配的风扇寄存器配置": "No fan register profile matches this EC firmware",
        "已匹配充电控制，可读写并校验": "Charging control supported with write verification",
        "固件未报告上限": "Firmware did not report a limit",
        "当前固件系列需要 API 10 驱动，配置新版驱动并重启后可写入": "This firmware family requires API 10. Install the updated driver and restart to enable writes.",
        "当前固件的强冷控制需要 API 10 驱动": "Cooler Boost requires API 10 for this firmware",
        "当前 D4 风扇模式无法确认": "Unable to identify the current D4 fan mode",
        "曲线读回不匹配": "Fan curve readback mismatch",
        "强冷读回不匹配": "Cooler Boost readback mismatch",
        "正在读取 EC 性能档…": "Reading EC performance mode…",
        "正在读取 EC 风扇状态…": "Reading EC fan state…",
        "系统已就绪": "System ready",
    ]

}

@MainActor
func t(_ key: String) -> String { AppLocalization.shared.text(key) }

@MainActor
func translated(_ text: String) -> String { AppLocalization.shared.display(text) }

@MainActor
func bilingual(_ chinese: String, _ english: String) -> String {
    AppLocalization.shared.resolvedLanguage == .chinese ? chinese : english
}

@MainActor
func effectTitle(_ effect: LightingEffect) -> String {
    if AppLocalization.shared.resolvedLanguage == .chinese { return effect.title }
    switch effect {
    case .off: return "Off"
    case .solid: return "Solid"
    case .rainbow: return "Rainbow"
    case .breathing: return "Breathing"
    case .colorCycle: return "Color cycle"
    case .wave: return "Wave"
    case .ripple: return "Ripple"
    case .roulette: return "Color wheel"
    }
}

@MainActor
func fanModeTitle(_ mode: ECFanMode) -> String {
    if AppLocalization.shared.resolvedLanguage == .chinese { return mode.rawValue }
    switch mode { case .automatic: return "Auto"; case .silent: return "Silent"; case .advanced: return "Advanced" }
}

@MainActor
func effectDetail(_ effect: LightingEffect) -> String {
    if AppLocalization.shared.resolvedLanguage == .chinese { return effect.detail }
    switch effect {
    case .off: return "Turn off backlight for all zones."
    case .solid: return "Use one color for all zones, with optional per-zone colors."
    case .rainbow: return "A full spectrum flows continuously across all 24 logical zones."
    case .breathing: return "The selected colors smoothly fade down and back up."
    case .colorCycle: return "All zones synchronously cycle through the color spectrum."
    case .wave: return "A brightness wave moves through the logical zones using the selected colors."
    case .ripple: return "A pulse spreads from the center zones toward both sides."
    case .roulette: return "A colored band chases around the logical zones."
    }
}

@MainActor
func localized(_ key: String, _ arguments: CVarArg...) -> String {
    let format = t(key)
    return String(format: format, locale: AppLocalization.shared.locale, arguments: arguments)
}
