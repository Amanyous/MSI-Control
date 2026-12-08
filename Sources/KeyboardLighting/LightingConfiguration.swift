import Foundation

public enum LightingEffect: String, Codable, CaseIterable, Identifiable, Sendable {
    case off, solid, rainbow, breathing, colorCycle, wave, ripple, roulette

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .off: "关闭"
        case .solid: "纯色模式"
        case .rainbow: "彩虹"
        case .breathing: "呼吸"
        case .colorCycle: "色彩循环"
        case .wave: "波浪"
        case .ripple: "舞动"
        case .roulette: "色轮"
        }
    }
    public var isAnimated: Bool { self != .off && self != .solid }
    public var usesSelectedColors: Bool { [.solid, .breathing, .wave, .ripple].contains(self) }
    public var detail: String {
        switch self {
        case .off: "关闭全部区域的背光。"
        case .solid: "全部区域使用同一颜色，也可展开分区配色。"
        case .rainbow: "完整光谱沿 24 个逻辑区域连续流动，自动配色。"
        case .breathing: "使用所选颜色，平滑地由亮到暗再亮起。"
        case .colorCycle: "全部区域同步循环红、绿、蓝等光谱颜色，自动配色。"
        case .wave: "使用所选颜色，明暗波沿逻辑区域依次移动。"
        case .ripple: "使用所选颜色，从中间逻辑区域向两侧扩散律动，无需按键或音频输入。"
        case .roulette: "彩色光带沿逻辑区域循环追逐，自动配色。"
        }
    }
}

public struct LightingRGB: Codable, Equatable, Hashable, Sendable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public static let black = LightingRGB(red: 0, green: 0, blue: 0)
    public static let defaultColor = LightingRGB(red: 219, green: 51, blue: 20)

    public var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }

    public init?(hex: String) {
        var digits = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.utf8.count == 6, digits.utf8.allSatisfy({
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }), let value = UInt32(digits, radix: 16) else { return nil }
        self.init(red: UInt8((value >> 16) & 255), green: UInt8((value >> 8) & 255), blue: UInt8(value & 255))
    }

    public static func spectrum(at hue: Double) -> LightingRGB {
        LightingRGB(red: 255, green: 0, blue: 0).rotatingHue(by: hue.isFinite ? hue : 0)
    }

    public func scaled(by factor: Double) -> LightingRGB {
        let factor = factor.isFinite ? min(1, max(0, factor)) : 0
        func channel(_ value: UInt8) -> UInt8 { UInt8((Double(value) * factor).rounded()) }
        return LightingRGB(red: channel(red), green: channel(green), blue: channel(blue))
    }

    func rotatingHue(by offset: Double) -> LightingRGB {
        let r = Double(red) / 255, g = Double(green) / 255, b = Double(blue) / 255
        let maximum = max(r, g, b), minimum = min(r, g, b), delta = maximum - minimum
        guard delta > 0 else { return self }
        var hue: Double
        if maximum == r { hue = (g - b) / delta }
        else if maximum == g { hue = (b - r) / delta + 2 }
        else { hue = (r - g) / delta + 4 }
        hue = ((hue / 6 + offset).truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1)
        let sector = hue * 6
        let x = delta * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
        let values: (Double, Double, Double)
        switch Int(sector) {
        case 0: values = (delta, x, 0)
        case 1: values = (x, delta, 0)
        case 2: values = (0, delta, x)
        case 3: values = (0, x, delta)
        case 4: values = (x, 0, delta)
        default: values = (delta, 0, x)
        }
        func channel(_ value: Double) -> UInt8 { UInt8(min(255, max(0, ((value + minimum) * 255).rounded()))) }
        return LightingRGB(red: channel(values.0), green: channel(values.1), blue: channel(values.2))
    }
}

public struct LightingConfiguration: Codable, Equatable, Sendable {
    public static let zoneCount = 24
    public static let periodRange = 0.5...12.0
    public var effect: LightingEffect = .solid
    public var colors: [LightingRGB] = Array(repeating: .defaultColor, count: zoneCount)
    public var brightness = 4
    public var period = 2.0
    public var parameters = LightingParameters()

    enum CodingKeys: String, CodingKey { case effect, colors, brightness, period, parameters }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        effect = try values.decode(LightingEffect.self, forKey: .effect)
        colors = try values.decode([LightingRGB].self, forKey: .colors)
        brightness = try values.decode(Int.self, forKey: .brightness)
        period = try values.decode(Double.self, forKey: .period)
        parameters = try values.decodeIfPresent(LightingParameters.self, forKey: .parameters) ?? LightingParameters()
    }

    public init() {}

    public var isValid: Bool {
        colors.count == Self.zoneCount &&
        (0...4).contains(brightness) && period.isFinite && Self.periodRange.contains(period) && parameters.isValid
    }

    public mutating func setColor(_ color: LightingRGB, zone: Int?) {
        guard colors.count == Self.zoneCount else { return }
        if let zone {
            guard colors.indices.contains(zone) else { return }
            colors[zone] = color
        } else { colors = Array(repeating: color, count: Self.zoneCount) }
    }

    public func frame(at elapsed: Double) -> [LightingRGB] {
        guard isValid else { return [] }
        guard effect != .off else { return Array(repeating: .black, count: Self.zoneCount) }
        let elapsed = elapsed.isFinite ? max(0, elapsed) : 0
        let phase = elapsed.truncatingRemainder(dividingBy: period) / period
        let travel = parameters.reverse ? -phase : phase
        let brightnessScale = Double(brightness) / 4
        switch effect {
        case .off:
            return Array(repeating: .black, count: Self.zoneCount)
        case .solid:
            return colors.map { $0.scaled(by: brightnessScale) }
        case .rainbow:
            return (0..<Self.zoneCount).map { zone in
                LightingRGB.spectrum(at: Double(zone) / Double(Self.zoneCount) * parameters.spectrumWidth - travel).scaled(by: brightnessScale)
            }
        case .breathing:
            let active = max(0.05, 1 - parameters.darkHold)
            let fade = active / 2
            let adjusted = phase < fade ? phase / active :
                (phase < fade + parameters.darkHold ? 0.5 : 0.5 + (phase - fade - parameters.darkHold) / active)
            let envelope = parameters.minimumBrightness + (1 - parameters.minimumBrightness) * (cos(min(adjusted, 1 - adjusted) * 2 * .pi) + 1) / 2
            return colors.map { $0.scaled(by: brightnessScale * envelope) }
        case .colorCycle:
            let color: LightingRGB
            if parameters.customPalette {
                let position = phase * Double(parameters.palette.count)
                let index = Int(position) % parameters.palette.count
                color = parameters.palette[index].mixed(with: parameters.palette[(index + 1) % parameters.palette.count], fraction: position - floor(position))
            } else { color = LightingRGB.spectrum(at: phase) }
            return Array(repeating: color.scaled(by: brightnessScale), count: Self.zoneCount)
        case .wave:
            return colors.enumerated().map { zone, color in
                let position = Double(zone) / Double(Self.zoneCount)
                let envelope = pow((cos((position - travel) * 2 * .pi) + 1) / 2, 2 / parameters.waveWidth)
                return color.scaled(by: brightnessScale * envelope)
            }
        case .ripple:
            return colors.enumerated().map { zone, color in
                let position = Double(zone) / Double(Self.zoneCount - 1)
                let distance = abs(position - parameters.origin) / max(parameters.origin, 1 - parameters.origin)
                let envelope = pow((cos((travel - distance * parameters.spread) * 2 * .pi) + 1) / 2, 3)
                return color.scaled(by: brightnessScale * envelope)
            }
        case .roulette:
            let color = LightingRGB.spectrum(at: phase)
            return (0..<Self.zoneCount).map { zone in
                let position = Double(zone) / Double(Self.zoneCount)
                let distance = (phase - (parameters.reverse ? -position : position) + 2).truncatingRemainder(dividingBy: 1)
                return color.scaled(by: brightnessScale * max(0, 1 - distance / parameters.trail))
            }
        }
    }

    public static func restore(from data: Data?) -> LightingConfiguration {
        guard let data, let value = try? JSONDecoder().decode(Self.self, from: data), value.isValid else { return Self() }
        return value
    }
}

public struct LightingParameters: Codable, Equatable, Sendable {
    public var reverse = false
    public var spectrumWidth = 1.0
    public var minimumBrightness = 0.0
    public var darkHold = 0.0
    public var customPalette = false
    public var palette: [LightingRGB] = [.defaultColor, LightingRGB(red: 0, green: 100, blue: 255), LightingRGB(red: 0, green: 255, blue: 80)]
    public var waveWidth = 1.0
    public var origin = 0.5
    public var spread = 0.45
    public var trail = 1.0 / 3
    public init() {}
    public var isValid: Bool {
        [(spectrumWidth, 0.25...4), (minimumBrightness, 0...1), (darkHold, 0...0.8),
         (waveWidth, 0.25...4), (origin, 0...1), (spread, 0.1...1), (trail, 0.05...1)]
            .allSatisfy { $0.0.isFinite && $0.1.contains($0.0) } &&
        (2...8).contains(palette.count)
    }
}

extension LightingRGB {
    public func mixed(with other: LightingRGB, fraction: Double) -> LightingRGB {
        let fraction = fraction.isFinite ? min(1, max(0, fraction)) : 0
        func channel(_ a: UInt8, _ b: UInt8) -> UInt8 {
            UInt8((Double(a) * (1 - fraction) + Double(b) * fraction).rounded())
        }
        return LightingRGB(red: channel(red, other.red), green: channel(green, other.green), blue: channel(blue, other.blue))
    }
}
