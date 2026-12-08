import Foundation

public enum LightingColorPreset: String, CaseIterable, Identifiable, Sendable {
    case rainbow, aurora, ocean, sunset, iceFire, neon, sakura, coolWhite
    public var id: String { rawValue }
    public var chineseTitle: String {
        switch self {
        case .rainbow: "经典彩虹"
        case .aurora: "极光"
        case .ocean: "深海"
        case .sunset: "落日"
        case .iceFire: "冰火"
        case .neon: "霓虹"
        case .sakura: "樱花"
        case .coolWhite: "冷白"
        }
    }
    public var englishTitle: String {
        switch self {
        case .rainbow: "Rainbow"
        case .aurora: "Aurora"
        case .ocean: "Ocean"
        case .sunset: "Sunset"
        case .iceFire: "Ice and Fire"
        case .neon: "Neon"
        case .sakura: "Sakura"
        case .coolWhite: "Cool White"
        }
    }
    private var stops: [LightingRGB] {
        let hex: [String]
        switch self {
        case .rainbow: hex = ["FF2020", "FF8000", "FFE600", "20E050", "008CFF", "963CFF"]
        case .aurora: hex = ["1428B8", "00C8D8", "20F090", "963CFF"]
        case .ocean: hex = ["081850", "0050CC", "00C8E8"]
        case .sunset: hex = ["FFD040", "FF7820", "F03080", "7030C8"]
        case .iceFire: hex = ["2080FF", "70E8FF", "DAF8FF", "FF7820", "FF2420"]
        case .neon: hex = ["00FFD8", "2070FF", "8030FF", "FF20B8"]
        case .sakura: hex = ["FFB8D8", "F04898", "C898FF"]
        case .coolWhite: hex = ["D8EEFF", "D8EEFF"]
        }
        return hex.map { LightingRGB(hex: $0)! }
    }
    public var colors: [LightingRGB] {
        let anchors = stops
        return (0..<LightingConfiguration.zoneCount).map { zone in
            let position = Double(zone) / Double(LightingConfiguration.zoneCount - 1) * Double(anchors.count - 1)
            let index = min(Int(position), anchors.count - 2)
            return anchors[index].mixed(with: anchors[index + 1], fraction: position - Double(index))
        }
    }
}
