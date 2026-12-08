import Foundation
import Darwin

public struct LightingResponseReader {
    private var pending = Data()
    private let maximumBytes = 1_048_576

    public init() {}

    public mutating func readLine(from descriptor: Int32, timeout: TimeInterval = 5) throws -> Data {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var chunk = [UInt8](repeating: 0, count: 16_384)
        while true {
            if let newline = pending.firstIndex(of: 10) {
                let line = Data(pending[..<newline])
                pending.removeSubrange(...newline)
                return line
            }
            guard pending.count < maximumBytes else { throw CocoaError(.fileReadTooLarge) }
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { throw CocoaError(.fileReadUnknown) }
            var pollDescriptor = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&pollDescriptor, 1, Int32(ceil(remaining * 1000)))
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0 else { throw CocoaError(.fileReadUnknown) }
            // POSIX read returns the bytes currently available, without waiting to fill the chunk.
            let count = Darwin.read(descriptor, &chunk, min(chunk.count, maximumBytes - pending.count))
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { throw CocoaError(.fileReadUnknown) }
            pending.append(contentsOf: chunk.prefix(count))
        }
    }
}
