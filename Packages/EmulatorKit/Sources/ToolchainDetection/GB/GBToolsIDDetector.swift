import EmulatorDomain
import Foundation

/// Game Boy toolchain, engine and audio-driver detection ported from gbtoolsid
/// (https://github.com/bbbbbr/gbtoolsid), which is in the public domain. The port runs in
/// process; it never spawns the gbtoolsid command-line tool.
public struct GBToolsIDDetector: ToolchainDetector {
    public static let identifier = "gbtoolsid"
    /// Bump when the Swift port changes behavior without a new upstream revision.
    public static let portVersion = "2"

    /// gbtoolsid's `-s` option: test for ZGB, GB Studio and GBBasic only after GBDK matched.
    public let strictMode: Bool

    public init(strictMode: Bool = false) {
        self.strictMode = strictMode
    }

    public var identifier: String { Self.identifier }

    public func supports(_ system: GameSystem) -> Bool {
        switch system {
        case .gameBoy, .gameBoyColor: true
        case .gameBoyAdvance: false
        }
    }

    public func detect(image: Data) -> ToolchainDetectionReport {
        var components = upstreamComponents(image: image)
        if let scheduler = segWave(in: image) {
            components.append(scheduler)
        }
        return ToolchainDetectionReport(
            detector: Self.identifier,
            detectorVersion: Self.portVersion,
            corpusRevision: GBToolsIDData.upstreamRevision,
            components: components
        )
    }

    /// Keep the C comparison independent of supplemental library markers.
    func upstreamComponents(image: Data) -> [DetectedToolchainComponent] {
        let engine = GBToolsIDEngine(image: [UInt8](image))
        engine.detect(strictMode: strictMode)
        return engine.entries.map { entry in
            DetectedToolchainComponent(
                kind: entry.type.componentKind,
                name: entry.name,
                version: entry.version.isEmpty ? nil : entry.version,
                evidence: entry.evidence
            )
        }
    }

    /// The first complete marker identifies the linked scheduler independently of its driver.
    private func segWave(in image: Data) -> DetectedToolchainComponent? {
        let prefix = Data([0xD3, 0x53, 0xEB, 0x57, 0xFC, 0xED])
        guard let match = image.range(of: prefix), image.endIndex - match.upperBound >= 2 else { return nil }
        let major = image[match.upperBound]
        let minor = image[match.upperBound + 1]
        return DetectedToolchainComponent(
            kind: .library,
            name: "SegWave",
            version: "\(major).\(minor)",
            evidence: [ToolchainEvidence(signature: "segwave_marker", offset: match.lowerBound - image.startIndex)]
        )
    }
}
