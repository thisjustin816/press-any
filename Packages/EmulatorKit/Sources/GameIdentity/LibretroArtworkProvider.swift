import EmulatorApplication
import Foundation

public struct LibretroArtworkProvider: ArtworkProvider {
    public static let rights = "Artwork belongs to the respective game's developers and publishers. "
        + "Scans and contributions are provided by the Libretro thumbnail community; no blanket artwork license is asserted."

    private let client: any ArtworkHTTPClient
    private let now: @Sendable () -> Date

    public init(client: any ArtworkHTTPClient = URLSessionArtworkHTTPClient(), now: @escaping @Sendable () -> Date = Date.init) {
        self.client = client
        self.now = now
    }

    public func artwork(for lookup: ArtworkLookup) async throws -> ProvidedArtwork? {
        let system = switch lookup.system {
        case .gameBoy: "Nintendo - Game Boy"
        case .gameBoyColor: "Nintendo - Game Boy Color"
        case .gameBoyAdvance: "Nintendo - Game Boy Advance"
        }
        let reserved = CharacterSet(charactersIn: "&*/:`<>?\\|\"")
        let componentCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let systemPath = system.addingPercentEncoding(withAllowedCharacters: componentCharacters) else { return nil }
        let repository = system.replacingOccurrences(of: " ", with: "_")
        let sources = [
            "https://thumbnails.libretro.com/\(systemPath)",
            "https://raw.githubusercontent.com/libretro-thumbnails/\(repository)/master",
        ]
        var serviceError: ArtworkDownloadError?
        for name in lookup.releaseNames {
            guard !name.isEmpty else { continue }
            let filename = name.unicodeScalars.map { reserved.contains($0) ? "_" : String($0) }.joined()
            guard let path = filename.addingPercentEncoding(withAllowedCharacters: componentCharacters) else { continue }
            for source in sources {
                try Task.checkCancellation()
                guard let url = URL(string: "\(source)/Named_Boxarts/\(path).png") else { continue }
                do {
                    guard let image = try await client.image(at: url, maximumBytes: ImportSizeLimit.artwork.bytes) else { continue }
                    guard image.data.hasPNGSignature else { throw ArtworkDownloadError.invalidImage }
                    return ProvidedArtwork(data: image.data, fileExtension: "png", provenance: ArtworkProvenance(
                        provider: "libretro", sourceURL: image.sourceURL, fetchedAt: now(), rights: Self.rights,
                        inheritedFrom: lookup.inherited ? name : nil))
                } catch let error as URLError {
                    if error.code == .cancelled { throw CancellationError() }
                    serviceError = .serviceUnavailable
                } catch let error as ArtworkDownloadError where error.isServiceUnavailable {
                    serviceError = error
                }
            }
        }
        try Task.checkCancellation()
        if let serviceError { throw serviceError }
        return nil
    }
}
