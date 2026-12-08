enum HotkeyRouting {
    static func isPerformanceKey(_ key: Int64, fnPressed: Bool, otherModifiers: Bool,
                                 repeating: Bool, elapsed: Double) -> Bool {
        // MSI E0 11 is mapped to F20 by the keyboard profile; Fn is handled in firmware.
        (key == 90 || (key == 98 && fnPressed)) && !otherModifiers && !repeating && elapsed > 0.6
    }

    static func nextPerformanceMode<Mode: Equatable>(after current: Mode?, in modes: [Mode]) -> Mode? {
        guard !modes.isEmpty else { return nil }
        guard let current, let index = modes.firstIndex(of: current) else { return modes.first }
        return modes[(index + 1) % modes.count]
    }

    static func isBacklightKey(_ key: Int64, fnPressed: Bool) -> Bool {
        key == 100 && fnPressed
    }

    static func accepts(key: Int64, repeating: Bool, standaloneRunning: Bool, elapsed: Double) -> Bool {
        (key == 64 || ((key == 79 || key == 80) && !standaloneRunning)) && !repeating && elapsed > 0.6
    }
}
