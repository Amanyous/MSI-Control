import CryptoKit
import Foundation

enum WiFiDriverDownload {
    struct AssetError: LocalizedError {
        let errorDescription: String?
    }
    struct Source {
        let repo: String
        let prefix: String
        var suffix = ".zip"
        var infix: String? = nil
        func matches(_ name: String) -> Bool {
            name.hasPrefix(prefix) && name.hasSuffix(suffix) && (infix.map { name.contains($0) } ?? true)
        }
    }

    struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
            let digest: String?
            let size: Int64
        }
        let tag_name: String
        let draft: Bool
        let assets: [Asset]
    }

    static func sources(for name: String, version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> [Source] {
        let system: String
        switch version.majorVersion {
        case 14: system = "Sonoma"
        case 15: system = "Sequoia"
        case 26: system = "Tahoe"
        default: return []
        }
        let blueTool = Source(repo: "acidanthera/BrcmPatchRAM", prefix: "BrcmPatchRAM-", suffix: "-RELEASE.zip")
        let intel = [Source(repo: "OpenIntelWireless/IntelBluetoothFirmware", prefix: "IntelBluetooth-v"), blueTool]
        switch name {
        case "itlwm.kext":
            guard version.majorVersion == 14 else { return [] }
            return [Source(repo: "OpenIntelWireless/itlwm", prefix: "itlwm_v", suffix: "_stable.kext.zip")] + intel
        case "KGPAirportItlwm.kext":
            guard version.majorVersion == 26 else { return [] }
            return [Source(repo: "kgp-macPro/AirportItlwm-Tahoe", prefix: "AirportItlwm-Tahoe-", suffix: "-RELEASE.zip")] + intel
        case "ContinuityAirportItlwm.kext":
            guard version.majorVersion != 14 else { return [] }
            return [Source(repo: "minhnhan-tran/AirportItlwm", prefix: "AirportItlwm-\(system)-", infix: "-RELEASE-")] + intel
        case "YYavicWiFi.kext":
            guard version.majorVersion != 14 else { return [] }
            return [Source(repo: "yusufcanyavic/YYavicWiFi", prefix: "YYavicWiFi-", suffix: "-macOS\(version.majorVersion)-kext.zip"), blueTool]
        case "EricAirportItlwm.kext":
            guard version.majorVersion == 26 || (version.majorVersion == 15 && version.minorVersion >= 2) else { return [] }
            return [Source(repo: "Ersiter/Eric-AirportItlwm", prefix: "AirportItlwm-BE200-macOS\(version.majorVersion)-", suffix: "-Release.zip")] + intel
        case "AirportMtkWlan.kext":
            guard version.majorVersion == 26 || (version.majorVersion == 15 && version.minorVersion >= 2) else { return [] }
            return [Source(repo: "Arxusion/AirportMtkWlan", prefix: "AirportMtkWlan-\(system)-"),
                    Source(repo: "Arxusion/AirportMtkWlan", prefix: "AirportMtkBt-")]
        case "WTLWireless.kext":
            guard version.majorVersion != 14 else { return [] }
            return [Source(repo: "watchthelight-labs/WTLWireless", prefix: "WTLWireless-", suffix: "-RELEASE.zip"), blueTool]
                + (version.majorVersion == 26 ? [Source(repo: "watchthelight-labs/WTLLegionBtFix", prefix: "LegionBtFix-", suffix: "-RELEASE.zip")] : [])
        case "ForbiddenItlwm.kext":
            return [Source(repo: "retropineaple/ForbiddenItlwm", prefix: "ForbiddenItlwm-", suffix: "-\(system).zip")] + intel
        case "AirportItlwm.kext":
            guard version.majorVersion != 14 else { return [] }
            return [Source(repo: "laobamac/itlwm", prefix: "AirportItlwm-\(system)-", infix: "-RELEASE")] + intel
        default: return []
        }
    }

    static func archiveBundleNames(for name: String) -> [String] {
        switch name {
        case "EricAirportItlwm.kext": ["AirportItlwm-Tahoe-BE200.kext", "AirportItlwm.kext"]
        case "KGPAirportItlwm.kext", "ContinuityAirportItlwm.kext": ["AirportItlwm.kext"]
        default: [name]
        }
    }

    static func latest(_ source: Source) async throws -> (Release, Release.Asset) {
        let url = URL(string: "https://api.github.com/repos/\(source.repo)/releases?per_page=30")!
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let releases = try JSONDecoder().decode([Release].self, from: data)
        for release in releases where !release.draft {
            if let asset = release.assets.first(where: {
                source.matches($0.name) && !$0.name.localizedCaseInsensitiveContains("-DEBUG")
                    && !$0.name.hasSuffix("-WiFi.zip")
                    && !$0.name.contains("-WiFi-")
                    && $0.browser_download_url.scheme == "https" && $0.browser_download_url.host == "github.com"
                    && $0.browser_download_url.path.hasPrefix("/\(source.repo)/releases/download/")
            }) { return (release, asset) }
        }
        throw URLError(.resourceUnavailable)
    }

    static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        func normalized(_ version: String) -> String {
            var value = version.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if value.hasPrefix("v") { value.removeFirst() }
            return value.replacingOccurrences(of: #"(?:\.0)+$"#, with: "", options: .regularExpression)
        }
        return normalized(lhs).compare(normalized(rhs), options: .numeric)
    }

    // URLSession delivers delegate calls on its serial delegate queue.
    final class ProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
        let report: @Sendable (Double, Double) -> Void
        let started = ProcessInfo.processInfo.systemUptime
        let size: Int64
        let destination: URL
        let completion: @Sendable (Result<Void, Error>) -> Void
        private var fileResult: Result<Void, Error>?
        init(size: Int64, destination: URL, report: @escaping @Sendable (Double, Double) -> Void,
             completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
            self.size = size
            self.destination = destination
            self.report = report
            self.completion = completion
        }
        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
            fileResult = Result {
                guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else {
                    throw URLError(.badServerResponse)
                }
                try FileManager.default.moveItem(at: location, to: destination)
            }
        }
        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            completion(error.map { .failure($0) } ?? fileResult ?? .failure(URLError(.cannotCreateFile)))
            session.finishTasksAndInvalidate()
        }
        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
            if totalBytesWritten > size { downloadTask.cancel(); return }
            report(min(1, Double(totalBytesWritten) / Double(size)),
                   Double(totalBytesWritten) / max(0.25, ProcessInfo.processInfo.systemUptime - started))
        }
    }

    @MainActor
    static func download(_ asset: Release.Asset, into directory: URL,
                         processing: () -> Void,
                         report: @escaping @Sendable (Double, Double) -> Void) async throws {
        guard let digest = asset.digest, digest.hasPrefix("sha256:") else {
            throw AssetError(errorDescription: "\(asset.name)：\(bilingual("GitHub 未提供 SHA-256 校验值", "GitHub did not provide a SHA-256 digest"))")
        }
        guard asset.size > 0, asset.size <= 100_000_000 else {
            throw AssetError(errorDescription: "\(asset.name)：\(bilingual("下载包大小无效", "Invalid archive size"))")
        }
        let file = directory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let delegate = ProgressDelegate(size: asset.size, destination: file, report: report) {
                continuation.resume(with: $0)
            }
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 30
            configuration.timeoutIntervalForResource = 300
            URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
                .downloadTask(with: asset.browser_download_url).resume()
        }
        processing()
        try await Task.detached(priority: .utility) {
            try unpack(file, digest: digest, size: asset.size, into: directory)
        }.value
    }

    private static func unpack(_ file: URL, digest: String, size: Int64, into directory: URL) throws {
        let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
        guard bytes.count == size,
              SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == String(digest.dropFirst(7))
        else { throw URLError(.cannotDecodeContentData) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-xf", file.path, "-C", directory.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw URLError(.cannotDecodeContentData) }
    }
}
