import EmulatorApplication
import EmulatorDomain
import Foundation
import GameIdentity
import XCTest

@MainActor
final class LibretroArtworkProviderTests: XCTestCase {
    func testCanonicalNameIsEscapedAsOneFilenameAndReservedCharactersAreReplaced() async throws {
        let client = StubArtworkHTTPClient(results: [png])
        let provider = LibretroArtworkProvider(client: client, now: { .distantPast })
        let lookup = ArtworkLookup(system: .gameBoyColor,
            releaseNames: ["A&B: Test/Name? #100% (USA)"], inherited: true)
        let downloaded = try await provider.artwork(for: lookup)
        let result = try XCTUnwrap(downloaded)
        let urls = await client.urls
        XCTAssertEqual(urls.first?.absoluteString,
            "https://thumbnails.libretro.com/Nintendo%20-%20Game%20Boy%20Color/Named_Boxarts/A_B_%20Test_Name_%20%23100%25%20%28USA%29.png")
        XCTAssertEqual(result.data, png)
        XCTAssertEqual(result.provenance.provider, "libretro")
        XCTAssertEqual(result.provenance.sourceURL, urls.first)
        XCTAssertEqual(result.provenance.inheritedFrom, lookup.releaseNames.first)
        XCTAssertEqual(result.provenance.fetchedAt, .distantPast)
        XCTAssertFalse(result.provenance.rights.isEmpty)
    }

    func testThumbnailServerMissUsesTheExactReleaseFromTheLibretroRepository() async throws {
        let client = StubArtworkHTTPClient(results: [nil, png])
        let provider = LibretroArtworkProvider(client: client)
        let result = try await provider.artwork(for: .init(system: .gameBoy,
            releaseNames: ["Chessmaster, The (USA) (Rev 1)", "Chessmaster, The (USA)"], inherited: false))
        let urls = await client.urls
        XCTAssertEqual(urls.map(\.host), ["thumbnails.libretro.com", "raw.githubusercontent.com"])
        XCTAssertEqual(result?.provenance.sourceURL.absoluteString,
            "https://raw.githubusercontent.com/libretro-thumbnails/Nintendo_-_Game_Boy/master/Named_Boxarts/Chessmaster%2C%20The%20%28USA%29%20%28Rev%201%29.png")
        XCTAssertEqual(result?.data, png)
    }

    func testMissingRevisionFallsBackToTheSameRegionalRelease() async throws {
        let client = StubArtworkHTTPClient(results: [nil, nil, png])
        let provider = LibretroArtworkProvider(client: client)
        let result = try await provider.artwork(for: .init(system: .gameBoy,
            releaseNames: ["Example (World) (Rev 1)", "Example (World)"], inherited: false))
        XCTAssertNotNil(result)
        let urls = await client.urls
        XCTAssertEqual(urls.map(\.lastPathComponent), ["Example (World) (Rev 1).png",
            "Example (World) (Rev 1).png", "Example (World).png"])
        XCTAssertEqual(urls.last?.lastPathComponent, "Example (World).png")
        XCTAssertNil(result?.provenance.inheritedFrom)
    }

    func testConnectionFailureFallsBackToTheLibretroRepository() async throws {
        let client = StubArtworkHTTPClient(results: [nil, png], failures: [0: URLError(.timedOut)])
        let lookup = ArtworkLookup(system: .gameBoy, releaseNames: ["Mortal Kombat (USA, Europe)"], inherited: false)
        let result = try await LibretroArtworkProvider(client: client).artwork(for: lookup)
        XCTAssertEqual(result?.data, png)
        XCTAssertEqual(result?.provenance.sourceURL.host, "raw.githubusercontent.com")
    }

    func testConnectionFailureWithNoCoverReportsTheServiceFailure() async throws {
        let client = StubArtworkHTTPClient(results: [nil, nil], failures: [1: URLError(.notConnectedToInternet)])
        let lookup = ArtworkLookup(system: .gameBoy, releaseNames: ["Example"], inherited: false)
        do {
            _ = try await LibretroArtworkProvider(client: client).artwork(for: lookup)
            XCTFail("A failed connection must be surfaced")
        } catch {
            XCTAssertEqual(error as? ArtworkDownloadError, .serviceUnavailable)
        }
    }

    func testAHitStopsTheProviderAndAMissReturnsNil() async throws {
        let client = StubArtworkHTTPClient(results: [png])
        let lookup = ArtworkLookup(system: .gameBoy, releaseNames: ["Example (USA)", "Unused"], inherited: false)
        _ = try await LibretroArtworkProvider(client: client).artwork(for: lookup)
        let urls = await client.urls
        XCTAssertEqual(urls.count, 1)
        let missing = try await LibretroArtworkProvider(client: StubArtworkHTTPClient(results: [nil, nil, nil, nil]))
            .artwork(for: lookup)
        XCTAssertNil(missing)
    }

    func testAnHTMLResponseIsNotArtwork() async throws {
        do {
            _ = try await LibretroArtworkProvider(client: StubArtworkHTTPClient(results: [Data("<html>error</html>".utf8)]))
                .artwork(for: .init(system: .gameBoy, releaseNames: ["Example"], inherited: false))
            XCTFail("An HTML response must be refused")
        } catch {
            XCTAssertEqual(error as? ArtworkDownloadError, .invalidImage)
        }
    }

    private var png: Data { Data([137, 80, 78, 71, 13, 10, 26, 10, 1]) }
}

private actor StubArtworkHTTPClient: ArtworkHTTPClient {
    var urls: [URL] = []
    var results: [Data?]

    let failures: [Int: any Error]
    init(results: [Data?], failures: [Int: any Error] = [:]) {
        self.results = results
        self.failures = failures
    }

    func image(at url: URL, maximumBytes: Int64) async throws -> (data: Data, sourceURL: URL)? {
        XCTAssertEqual(maximumBytes, ImportSizeLimit.artwork.bytes)
        let failure = failures[urls.count]
        urls.append(url)
        let result = results.removeFirst()
        if let failure { throw failure }
        return result.map { ($0, url) }
    }
}
