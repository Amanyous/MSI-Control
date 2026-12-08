import Foundation
import KeyboardLighting
import Darwin

// A pipe-owned worker exits at parent EOF. The lock prevents competing app copies.
let lockPath = NSHomeDirectory() + "/Library/Caches/org.shenying.mcontrol.keylight.lock"
let lockFD = open(lockPath, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
guard lockFD >= 0, flock(lockFD, LOCK_EX | LOCK_NB) == 0 else { exit(73) }
defer { close(lockFD) }
let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                     reason: "Keyboard lighting worker")
defer { ProcessInfo.processInfo.endActivity(activity) }
var session: KeyboardHIDService.Session?
var deviceID: UInt64?
var frames = 0
var totalMilliseconds = 0.0
var maximumMilliseconds = 0.0
while let line = readLine() {
    do {
        let request = try JSONDecoder().decode(LightingAgentRequest.self, from: Data(line.utf8))
        if request.deviceID != deviceID || request.action == nil {
            session = nil
            deviceID = nil
        }
        let report: LightingReport
        if let action = request.action {
            let fresh = session == nil
            if session == nil {
                session = KeyboardHIDService.Session(expectedDeviceID: request.deviceID)
                deviceID = request.deviceID
            }
            if let active = session {
                let start = ProcessInfo.processInfo.systemUptime
                let resolved: LightingAction
                if fresh, case let .frame(colors, _) = action { resolved = .frame(colors: colors) }
                else { resolved = action }
                let sent = active.perform(resolved)
                let milliseconds = (ProcessInfo.processInfo.systemUptime - start) * 1000
                frames += 1
                totalMilliseconds += milliseconds
                maximumMilliseconds = max(maximumMilliseconds, milliseconds)
                report = LightingReport(createdAt: sent.createdAt, scan: sent.scan, result: sent.result,
                    timing: LightingTiming(frameCount: frames, meanTransportMilliseconds: totalMilliseconds / Double(frames),
                                           maximumTransportMilliseconds: maximumMilliseconds))
                if report.result?.allReportsSent != true { session = nil; deviceID = nil }
            } else {
                report = KeyboardHIDService.scan()
            }
        } else {
            report = KeyboardHIDService.scan()
        }
        let data = try JSONEncoder().encode(report)
        FileHandle.standardOutput.write(data + Data([10]))
    } catch { exit(65) }
}
