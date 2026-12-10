import Foundation

public enum ForbiddenWiFiOption: String, CaseIterable, Identifiable {
    case airDrop, scheduler, multiplePeers, wifi6, wpa3, lidWake
    case ericAWDL, ericHE, ericTransition, ericLogging, mtkRecovery, mtkSleep, wtlNative
    public var id: String { rawValue }

    private var arguments: (keys: [String], on: String?, off: String?) {
        switch self {
        case .airDrop: (["-itlawdloff"], nil, "-itlawdloff")
        case .scheduler: (["itlawdlsched", "-itlawdlnosched"], "itlawdlsched=1", "itlawdlsched=0")
        case .multiplePeers: (["-itlawdlmultipeer", "-itlawdlnomultipeer"], "-itlawdlmultipeer", "-itlawdlnomultipeer")
        case .wifi6: (["itlwm_he"], "itlwm_he=1", "itlwm_he=0")
        case .wpa3: (["-itlwmwpa3"], "-itlwmwpa3", nil)
        case .lidWake: (["-itlwmlidwake"], "-itlwmlidwake", nil)
        case .ericAWDL: (["-itlawdl"], "-itlawdl", nil)
        case .ericHE: (["itlwm_he"], nil, "itlwm_he=0")
        case .ericTransition: (["-itlwpa2transition"], "-itlwpa2transition", nil)
        case .ericLogging: (["itlwm_log"], "itlwm_log=1", nil)
        case .mtkRecovery: (["amtk_autoreset"], nil, "amtk_autoreset=0")
        case .mtkSleep: (["amtk_syspm"], nil, "amtk_syspm=0")
        case .wtlNative: (["mtknativeif"], "mtknativeif=1", "mtknativeif=0")
        }
    }

    public func enabled(in value: String) -> Bool {
        let tokens = value.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        switch self {
        case .airDrop: return !tokens.contains("-itlawdloff")
        case .scheduler:
            if let explicit = tokens.last(where: { $0.hasPrefix("itlawdlsched=") }) {
                return explicit == "itlawdlsched=1" || explicit == "itlawdlsched=3"
            }
            return !tokens.contains("-itlawdlnosched")
        case .multiplePeers: return !tokens.contains("-itlawdlnomultipeer")
        case .wifi6: return tokens.contains("itlwm_he=1")
        case .wpa3: return tokens.contains("-itlwmwpa3")
        case .lidWake: return tokens.contains("-itlwmlidwake")
        case .wtlNative:
            return tokens.last(where: { $0.hasPrefix("mtkfe=") }) == "mtkfe=native"
                && tokens.last(where: { $0.hasPrefix("mtknativeif=") }) == "mtknativeif=1"
        default:
            let definition = arguments
            if let on = definition.on { return tokens.last(where: { token in
                definition.keys.contains(String(token.split(separator: "=", maxSplits: 1).first ?? ""))
            }) == on }
            return !tokens.contains { $0 == definition.off }
        }
    }

    public func applying(_ enabled: Bool, to value: String) -> String {
        let definition = arguments
        var tokens = value.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        tokens.removeAll { definition.keys.contains(String($0.split(separator: "=", maxSplits: 1).first ?? "")) }
        if self == .wtlNative && enabled {
            tokens.removeAll { $0.hasPrefix("mtkfe=") }
            tokens.append("mtkfe=native")
        }
        if let token = enabled ? definition.on : definition.off { tokens.append(token) }
        return tokens.joined(separator: " ")
    }
}
