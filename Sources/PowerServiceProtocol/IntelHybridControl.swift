import Darwin
import ECControl
import Foundation

public enum HybridSysctl {
    public static func string(_ name: String) throws -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0, size <= 16384 else {
            throw ECError.unavailable("IntelHybridCores 接口不可用：\(name)")
        }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else {
            throw ECError.unavailable("无法读取 \(name)")
        }
        return String(decoding: bytes.prefix(size).prefix(while: { $0 != 0 }), as: UTF8.self)
    }

    public static func integer(_ name: String) throws -> Int {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0, size == 4 else {
            throw ECError.unavailable("IntelHybridCores 接口不可用：\(name)")
        }
        return Int(value)
    }

    private static func write(_ name: String, integer: Int) throws {
        var value = Int32(integer)
        guard sysctlbyname(name, nil, nil, &value, 4) == 0,
              try self.integer(name) == integer else { throw ECError.unavailable("写入校验失败：\(name)") }
    }

    private static func write(_ name: String, string: String) throws {
        let result = string.withCString { sysctlbyname(name, nil, nil, UnsafeMutableRawPointer(mutating: $0), strlen($0) + 1) }
        guard result == 0, try self.string(name) == string else {
            throw ECError.unavailable("写入校验失败：\(name)")
        }
    }

    public static func schedulerActive(_ status: String) -> Bool {
        let fields = status.split(separator: " ")
        return fields.count >= 2 && fields[0] == "state" && fields[1] == "1"
    }

    public static func apply(_ configuration: HybridConfiguration) throws -> HybridConfiguration {
        let status = try string("debug.hc_stat")
        try configuration.validate(strict: status.split(separator: " ").contains("strict-ok"))
        guard schedulerActive(status) else { throw ECError.unavailable("IntelHybridCores 调度钩子未启用") }
        let previous = try HybridConfiguration.read()
        guard (configuration.smt == nil) == (previous.smt == nil),
              (configuration.throughput == nil) == (previous.throughput == nil),
              (configuration.perf == nil) == (previous.perf == nil) else {
            throw ECError.unavailable("驱动可用功能已变化，请刷新设置")
        }
        do {
            try writeConfiguration(configuration)
            return try HybridConfiguration.read()
        } catch {
            do { try writeConfiguration(previous) }
            catch { throw ECError.unavailable("应用失败，原配置恢复也未能确认；请刷新实际状态") }
            throw error
        }
    }

    private static func writeConfiguration(_ c: HybridConfiguration) throws {
        try write("debug.hc_power", string: "0")
        if let smt = c.smt { try write("debug.hc_smt", integer: smt ? 1 : 0) }
        if let throughput = c.throughput { try write("debug.hc_tput", integer: throughput ? 1 : 0) }
        if let perf = c.perf { try write("debug.hc_perf", integer: perf) }
        try write("debug.hc_mode", integer: c.mode)
        try write("debug.hc_power", string: c.automatic ? "\(c.battery),\(c.ac)" : "0")
        let actual = try HybridConfiguration.read()
        guard actual.automatic == c.automatic,
              !c.automatic || (actual.battery == c.battery && actual.ac == c.ac),
              c.automatic || actual.mode == c.mode,
              actual.smt == c.smt, actual.throughput == c.throughput, actual.perf == c.perf else {
            throw ECError.unavailable("调度配置回读不一致")
        }
    }

    public static func setPL1(_ value: String) throws -> String {
        guard validPL1(value) else { throw ECError.invalid("PL1 参数无效") }
        let previous = try string("debug.hc_pl1")
        do { try write("debug.hc_pl1", string: value) }
        catch {
            do { try write("debug.hc_pl1", string: previous) }
            catch { throw ECError.unavailable("PL1 写入失败，原值恢复未能确认") }
            throw error
        }
        return try string("debug.hc_pl1_info")
    }

    public static func validPL1(_ value: String) -> Bool {
        if value == "off" { return true }
        let parts = value.split(separator: ",", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count) else { return false }
        return parts.allSatisfy { part in
            if parts.count == 2 && (part == "0" || part == "msr") { return true }
            guard let n = Int(part), String(n) == part else { return false }
            return (10...250).contains(n)
        }
    }
}

public struct HybridConfiguration: Codable, Equatable, Sendable {
    public var mode = 2
    public var automatic = false
    public var battery = 4
    public var ac = 2
    public var smt: Bool?
    public var throughput: Bool?
    public var perf: Int?
    public init() {}

    public func validate(strict: Bool) throws {
        guard [mode, battery, ac].allSatisfy({ (0...4).contains($0) }),
              perf == nil || (0...3).contains(perf!),
              strict || (mode != 4 && (!automatic || (battery != 4 && ac != 4))),
              throughput != true || smt == true else { throw ECError.invalid("调度配置超出驱动支持范围") }
    }

    public static func read() throws -> Self {
        var c = Self()
        c.mode = try HybridSysctl.integer("debug.hc_mode")
        let power = try HybridSysctl.string("debug.hc_power")
        let pair = power.split(separator: ",").compactMap { Int($0) }
        if pair.count == 2 { c.automatic = true; c.battery = pair[0]; c.ac = pair[1] }
        c.smt = (try? HybridSysctl.integer("debug.hc_smt")).map { $0 != 0 }
        c.throughput = (try? HybridSysctl.integer("debug.hc_tput")).map { $0 != 0 }
        c.perf = try? HybridSysctl.integer("debug.hc_perf")
        return c
    }
}
