import Foundation
import KeyboardLighting
import Darwin

actor LightingAgentClient {
    static let shared = LightingAgentClient()
    private var process: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var latest: LightingReport?
    private var reader = LightingResponseReader()
    init() { signal(SIGPIPE, SIG_IGN) }

    func send(_ action: LightingAction, deviceID: UInt64) async -> LightingReport {
        do {
            let report = try exchange(LightingAgentRequest(deviceID: deviceID, action: action))
            latest = report
            return report
        }
        catch {
            close()
            return LightingReport(createdAt: Date(), scan: LightingScan(devices: [], error: "灯效后台连接失败：\(error.localizedDescription)"), result: nil)
        }
    }
    func latestReport() -> LightingReport? { latest }

    func release() {
        if process != nil { _ = try? exchange(LightingAgentRequest(deviceID: 0, action: nil)) }
        close()
    }

    private func close() {
        try? input?.close()
        try? output?.close()
        input = nil
        output = nil
        reader = LightingResponseReader()
        // EOF ends the helper after any in-flight HID transaction.
        process?.waitUntilExit()
        process = nil
    }

    private func exchange(_ request: LightingAgentRequest) throws -> LightingReport {
        if process?.isRunning != true {
            close()
            let child = Process()
            child.executableURL = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("MSIKeyLightAgent")
            let stdin = Pipe(), stdout = Pipe()
            child.standardInput = stdin
            child.standardOutput = stdout
            child.standardError = FileHandle.nullDevice
            try child.run()
            process = child
            input = stdin.fileHandleForWriting
            output = stdout.fileHandleForReading
        }
        guard let input, let output else { throw CocoaError(.fileReadUnknown) }
        try input.write(contentsOf: JSONEncoder().encode(request) + Data([10]))
        do {
            let response = try reader.readLine(from: output.fileDescriptor)
            return try JSONDecoder().decode(LightingReport.self, from: response)
        } catch {
            process?.terminate()
            throw error
        }
    }
}
