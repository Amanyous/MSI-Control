@main
struct HotkeyRoutingChecks {
    static func main() {
        assert(HotkeyRouting.isPerformanceKey(90, fnPressed: false, otherModifiers: false, repeating: false, elapsed: 1))
        assert(HotkeyRouting.isPerformanceKey(90, fnPressed: true, otherModifiers: false, repeating: false, elapsed: 1))
        assert(!HotkeyRouting.isPerformanceKey(90, fnPressed: false, otherModifiers: true, repeating: false, elapsed: 1))
        assert(!HotkeyRouting.isPerformanceKey(90, fnPressed: false, otherModifiers: false, repeating: true, elapsed: 1))
        assert(!HotkeyRouting.isPerformanceKey(90, fnPressed: false, otherModifiers: false, repeating: false, elapsed: 0.1))
        assert(HotkeyRouting.isPerformanceKey(98, fnPressed: true, otherModifiers: false, repeating: false, elapsed: 1))
        assert(!HotkeyRouting.isPerformanceKey(98, fnPressed: false, otherModifiers: false, repeating: false, elapsed: 1))
        assert(!HotkeyRouting.isPerformanceKey(98, fnPressed: true, otherModifiers: true, repeating: false, elapsed: 1))
        assert(!HotkeyRouting.isPerformanceKey(98, fnPressed: true, otherModifiers: false, repeating: true, elapsed: 1))
        assert(!HotkeyRouting.isPerformanceKey(98, fnPressed: true, otherModifiers: false, repeating: false, elapsed: 0.1))
        for key: Int64 in [64, 79, 80, 97, 100, 101] {
            assert(!HotkeyRouting.isPerformanceKey(key, fnPressed: true, otherModifiers: false, repeating: false, elapsed: 1))
        }
        assert(HotkeyRouting.nextPerformanceMode(after: 0, in: [0, 1, 2, 3, 4]) == 1)
        assert(HotkeyRouting.nextPerformanceMode(after: 4, in: [0, 1, 2, 3, 4]) == 0)
        assert(HotkeyRouting.nextPerformanceMode(after: 3, in: [0, 1, 2, 3]) == 0)
        assert(HotkeyRouting.nextPerformanceMode(after: 4, in: [0, 1, 2, 3]) == 0)
        assert(HotkeyRouting.nextPerformanceMode(after: nil, in: [0, 1]) == 0)
        assert(HotkeyRouting.nextPerformanceMode(after: 0, in: [Int]()) == nil)
        assert(HotkeyRouting.isBacklightKey(100, fnPressed: true))
        assert(!HotkeyRouting.isBacklightKey(100, fnPressed: false))
        for key: Int64 in [53, 79, 80, 96, 97, 98, 101] {
            assert(!HotkeyRouting.isBacklightKey(key, fnPressed: true))
        }
        for key: Int64 in [79, 80] {
            assert(HotkeyRouting.accepts(key: key, repeating: false, standaloneRunning: false, elapsed: 1))
            assert(!HotkeyRouting.accepts(key: key, repeating: true, standaloneRunning: false, elapsed: 1))
            assert(!HotkeyRouting.accepts(key: key, repeating: false, standaloneRunning: true, elapsed: 1))
            assert(!HotkeyRouting.accepts(key: key, repeating: false, standaloneRunning: false, elapsed: 0.1))
        }
        for key: Int64 in [96, 97, 118, 55] {
            assert(!HotkeyRouting.accepts(key: key, repeating: false, standaloneRunning: false, elapsed: 1))
        }
        assert(HotkeyRouting.accepts(key: 64, repeating: false, standaloneRunning: false, elapsed: 1))
        assert(HotkeyRouting.accepts(key: 64, repeating: false, standaloneRunning: true, elapsed: 1))
        assert(!HotkeyRouting.accepts(key: 64, repeating: true, standaloneRunning: false, elapsed: 1))
        assert(!HotkeyRouting.accepts(key: 64, repeating: false, standaloneRunning: false, elapsed: 0.1))
        print("Hotkey routing checks passed")
    }
}
