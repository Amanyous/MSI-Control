import Foundation

public struct LightingAgentRequest: Codable, Sendable {
    public let deviceID: UInt64
    public let action: LightingAction?
    public init(deviceID: UInt64, action: LightingAction?) {
        self.deviceID = deviceID
        self.action = action
    }
}
