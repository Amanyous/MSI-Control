import Foundation
import KeyboardLighting

var configuration = LightingConfiguration()
let legacy = Data(#"{"effect":"wave","brightness":4,"period":2,"colors":[]}"#.utf8)
var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(configuration)) as! [String: Any]
object.removeValue(forKey: "parameters")
let old = try JSONDecoder().decode(LightingConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
precondition(old == configuration)
precondition(!LightingConfiguration.restore(from: legacy).colors.isEmpty)
for effect in LightingEffect.allCases {
    configuration.effect = effect
    precondition(configuration.frame(at: 0).count == 24)
    precondition(configuration.frame(at: 0) == configuration.frame(at: configuration.period))
    let restored = try JSONDecoder().decode(LightingConfiguration.self, from: JSONEncoder().encode(configuration))
    precondition(restored == configuration)
}
configuration.effect = .wave
let forward = configuration.frame(at: 0.5)
configuration.parameters.reverse = true
precondition(configuration.frame(at: 1.5) == forward)
configuration.parameters.reverse = false
configuration.effect = .breathing
configuration.parameters.minimumBrightness = 0.2
configuration.parameters.darkHold = 0.5
precondition(configuration.frame(at: 1)[0] == configuration.colors[0].scaled(by: 0.2))
configuration.effect = .colorCycle
configuration.parameters.customPalette = true
precondition(configuration.frame(at: 0)[0] == configuration.parameters.palette[0])
configuration.parameters.trail = .nan
precondition(!configuration.isValid && configuration.frame(at: 0).isEmpty)
print("PASS legacy migration, round trips, all effects, direction, dark hold, custom palette and invalid parameters")

let pipe = Pipe()
let payload = Data(repeating: 65, count: 24_000)
let writer = Thread {
    try! pipe.fileHandleForWriting.write(contentsOf: payload.prefix(123))
    Thread.sleep(forTimeInterval: 0.01)
    try! pipe.fileHandleForWriting.write(contentsOf: payload.dropFirst(123) + Data("\nnext\n".utf8))
    try! pipe.fileHandleForWriting.close()
}
writer.start()
var reader = LightingResponseReader()
let firstLine = try reader.readLine(from: pipe.fileHandleForReading.fileDescriptor)
let secondLine = try reader.readLine(from: pipe.fileHandleForReading.fileDescriptor)
precondition(firstLine == payload)
precondition(secondLine == Data("next".utf8))
do {
    _ = try reader.readLine(from: pipe.fileHandleForReading.fileDescriptor)
    preconditionFailure("EOF must fail")
} catch {}
let silent = Pipe()
let start = ProcessInfo.processInfo.systemUptime
do {
    _ = try reader.readLine(from: silent.fileHandleForReading.fileDescriptor, timeout: 0.02)
    preconditionFailure("Missing response must time out")
} catch {}
precondition(ProcessInfo.processInfo.systemUptime - start < 0.5)
print("PASS chunked pipe replies, split/coalesced lines, EOF and timeout")

for preset in LightingColorPreset.allCases {
    var settings = LightingConfiguration()
    settings.effect = .wave
    settings.brightness = 2
    settings.period = 3.5
    settings.parameters.reverse = true
    let before = settings
    settings.colors = preset.colors
    precondition(settings.isValid && settings.colors.count == 24)
    precondition(settings.effect == before.effect && settings.period == before.period)
    precondition(settings.brightness == before.brightness && settings.parameters == before.parameters)
    settings.setColor(.black, zone: 7)
    precondition(settings.colors[7] == .black && settings.colors[0] == preset.colors[0])
}
precondition(Set(LightingColorPreset.coolWhite.colors).count == 1)
precondition(Set(LightingColorPreset.rainbow.colors).count == 24)
print("PASS eight 24-zone presets, unchanged effect settings and individual editing")
