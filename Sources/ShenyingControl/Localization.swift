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
        "配置已成功应用": "Settings applied",
        "全核采样需要 MSIECBridge 0.4.9，请更新硬盘 EFI 并重启": "Per-core sampling requires MSIECBridge 0.4.9. Update the driver in your boot EFI and restart.",
        "读取全核采样缓存失败": "Could not read the per-core sample cache",
        "读取逐核计数器失败": "Could not read per-core counters",
        "读取 EC 风扇计数失败": "Could not read the EC fan count",
        "EC 驱动 API ": "EC driver API ",
        " 不兼容，暂不能写入": " is incompatible; writes are disabled",
        " 不兼容": " is incompatible",
        "需配置 MSIECBridge 0.3.1 或更新版本并重启": "Configure MSIECBridge 0.3.1 or later and restart.",
        "未读取到充电寄存器 ": "Could not read charge register ",
        "充电寄存器 ": "Charge register ",
        " 无法识别，暂不能写入": " has an unrecognized value; writes are disabled",
        "，暂不能写入": "; writes are disabled",
        "；请重新读取 EC 后再操作": "; read the EC state again before retrying",
        "% · EC 读回校验通过": "% · Verified by EC readback",
        "请先启用手动风扇模式": "Switch to manual fan mode first.",
        "档位切换或风扇校准尚未结束，请稍后再退出": "Wait for the mode change or fan calibration to finish before quitting.",
        "请在系统设置 → 通用 → 登录项与扩展中允许 MSI Control 后台助手。首次批准后，性能、风扇控制和 EFI 挂载不再重复要求密码。": "Allow the MSI Control background helper in System Settings > General > Login Items & Extensions. Once approved, performance and fan controls and EFI mounting no longer require repeated password prompts.",
        "写入校验失败，已恢复本次操作前的状态。": "Verification failed. The previous settings were restored.",
        "写入或恢复未能确认，已停止控制；请重新读取状态。": "Could not verify the write or restoration. Control has stopped; refresh the current state.",
        "延迟校验未通过，可能被固件或其他控制器覆盖；已停止自动写入。": "Follow-up verification failed. Firmware or another controller may have overridden the settings. Automatic writes have stopped.",
        "硬件助手连接中断；请重新读取状态": "The hardware helper connection was interrupted. Refresh the current state.",
        "硬件助手连接不可用；请确认后台项目已批准": "The hardware helper is unavailable. Check that its background item is approved.",
        "无法连接硬件助手": "Could not connect to the hardware helper",
        "硬件助手未返回结果": "The hardware helper returned no result",
        "硬件助手响应超时；未自动重试，请重新读取实际状态": "The hardware helper timed out. No automatic retry was made; refresh the current state.",
        "config.plist 无法解析，未能安全更新。原文件保留且已生成备份。": "Could not parse config.plist and update it safely. The original file was retained and a backup was created.",
        "Kernel → Add 存在重复或冲突的驱动条目，EFI 未修改。": "Kernel > Add contains duplicate or conflicting driver entries. EFI was not changed.",
        "签名或签名校验失败：": "Signing or signature verification failed: ",
        "电量": "Battery Level",
        "电池功率": "Battery Power",
        "原始设置": "Original settings",
        "功耗读回": "Measured power limits",
        "已恢复原始设置": "Original settings restored",
        "检测到外部策略修改，已停止控制；原值恢复未确认": "Control stopped after an external policy change. Restoration could not be verified.",
        "当前 CPU、EC 或功耗锁定状态不支持安全写入": "The current CPU, EC, or power lock state does not permit writes.",
        "EC 原生节能 · 可能关闭键盘背光；软件功耗限制已退出": "EC energy saving · Keyboard backlight may turn off; software power limits released",
        "极致档仅支持接通电源时使用": "Extreme mode requires AC power",
        "正在切换并校验功耗与 EC 状态…": "Applying and verifying power limits and EC state…",
        "等待后台逐核采样": "Waiting for per-core samples",
        "等待同一核心的有效区间采样": "Waiting for a valid sample interval on the same core",
        "有效采样核心均处于空闲，暂无运行频率": "All sampled cores are idle; no active frequency is available",
        "活动加权 CPU 速度": "Activity-weighted CPU frequency",
        " 个逻辑核心有效": " logical cores sampled",
        " 个核心有效，未提供逻辑编号": " cores sampled without logical IDs",
        "约每秒更新": "Updated roughly once per second",
        "实验性换算": "Experimental conversion",
        "EC 测速格式未确认；": "Unverified EC tachometer format; ",
        "EC 测速计数异常；": "Invalid EC tachometer count; ",
        "GPU 温度": "GPU Temperature",
        "显存占用": "VRAM Usage",
        "GPU 占用": "GPU Utilization",
        "GPU 视频解码": "GPU Video Decode",
        "电池健康度": "Battery Health",
        "内存使用率": "Memory Usage",
        "磁盘使用率": "Disk Usage",
        "磁盘格式": "Disk Format",
        "磁盘状态": "Disk Status",
        "系统运行时间": "System Uptime",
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
