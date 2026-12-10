enum PerformanceEPPPresets {
    static let key = "mcontrol.performanceEPP"
    static let defaults = [255, 192, 128, 64, 0]
    static let unmanaged = 192

    static func parse(_ text: String) -> [Int]? {
        let fields = text.split(separator: ",", omittingEmptySubsequences: false)
        let values = fields.compactMap { Int($0) }
        guard values.count == defaults.count, fields.count == values.count,
              values.allSatisfy({ (0...255).contains($0) }),
              zip(values, values.dropFirst()).allSatisfy({ $0.0 > $0.1 }) else { return nil }
        return values
    }
}
