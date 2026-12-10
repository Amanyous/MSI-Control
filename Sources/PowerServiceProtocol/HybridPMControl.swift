import Darwin
import ECControl
import Foundation

public struct HybridPMConfiguration: Codable, Equatable, Sendable {
    public var hwp: Int = 1
    public var epp: Int = 64
    public var autonomous: Int = 1
    public var cstates: Int = 1
    public var bluetoothIdle: Int?
    public var cameraIdle: Int?
    public init() {}

    private var values: [(String, Int?)] {
        [("hwp", hwp), ("hwpauto", autonomous),
         ("cst", cstates), ("btidle", bluetoothIdle), ("camidle", cameraIdle)]
    }

    public func validate() throws {
        guard [hwp, autonomous, cstates].allSatisfy({ (0...1).contains($0) }),
              (-1...255).contains(epp), bluetoothIdle.map({ (0...10000).contains($0) }) ?? true,
              cameraIdle.map({ (0...60000).contains($0) }) ?? true else {
            throw ECError.invalid("HybridPM 参数超出驱动支持范围")
        }
    }

    public static func read() throws -> Self {
        var c = Self()
        c.hwp = try HybridSysctl.integer("debug.hybridpm.hwp")
        c.epp = try HybridSysctl.integer("debug.hybridpm.epp")
        c.autonomous = try HybridSysctl.integer("debug.hybridpm.hwpauto")
        c.cstates = try HybridSysctl.integer("debug.hybridpm.cst")
        c.bluetoothIdle = try readOptionalUSB("btidle")
        c.cameraIdle = try readOptionalUSB("camidle")
        try c.validate()
        return c
    }

    public func apply() throws -> Self {
        try validate()
        guard try HybridSysctl.integer("debug.hybridpm.route") == 1 else {
            throw ECError.unavailable("HybridPM 频率修正尚未就绪，请等待初始化后刷新")
        }
        let previous = try Self.read()
        guard (bluetoothIdle == nil) == (previous.bluetoothIdle == nil),
              (cameraIdle == nil) == (previous.cameraIdle == nil) else {
            throw ECError.mismatch("HybridPM USB 接口状态已变化，请刷新设置")
        }
        // Only touch changed controls; roll back every attempted write in reverse order.
        var attempted: [(String, Int)] = []
        do {
            for ((name, value), (_, old)) in zip(values, previous.values) where value != old {
                guard let value, let old else { continue }
                attempted.append((name, old))
                try Self.write(name, value)
            }
            let actual = try Self.read()
            var expected = self
            expected.epp = actual.epp
            guard actual == expected else { throw ECError.mismatch("HybridPM 配置回读不一致") }
            return actual
        } catch {
            let original = error
            var restored = true
            for (name, value) in attempted.reversed() {
                do { try Self.write(name, value) } catch { restored = false }
            }
            guard restored else { throw ECError.unavailable("HybridPM 应用失败，原值恢复未能确认，请刷新实际状态") }
            throw original
        }
    }

    private static func readOptionalUSB(_ suffix: String) throws -> Int? {
        let name = "debug.hybridpm." + suffix
        var raw: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname(name, &raw, &size, nil, 0) != 0 {
            if errno == ENOENT { return nil }
            throw ECError.unavailable("HybridPM 无法读取：\(suffix)")
        }
        guard size == MemoryLayout<Int32>.size else {
            throw ECError.mismatch("HybridPM 接口格式不匹配：\(suffix)")
        }
        return Int(raw)
    }

    public static func setEPP(_ value: Int) throws -> Int {
        guard (-1...255).contains(value), try HybridSysctl.integer("debug.hybridpm.route") == 1 else {
            throw ECError.unavailable("HybridPM EPP 不可用或数值无效")
        }
        let previous = try HybridSysctl.integer("debug.hybridpm.epp")
        guard previous != value else { return previous }
        do { try write("epp", value) }
        catch {
            do { try write("epp", previous) }
            catch { throw ECError.unavailable("EPP 写入失败，未能确认恢复原值") }
            throw error
        }
        return previous
    }

    private static func write(_ suffix: String, _ value: Int) throws {
        let name = "debug.hybridpm." + suffix
        var raw = Int32(value)
        guard sysctlbyname(name, nil, nil, &raw, MemoryLayout<Int32>.size) == 0 else {
            throw ECError.unavailable("HybridPM 写入失败：\(suffix)（\(errno)）")
        }
        guard try HybridSysctl.integer(name) == value else {
            throw ECError.mismatch("HybridPM 回读失败：\(suffix)")
        }
    }
}
