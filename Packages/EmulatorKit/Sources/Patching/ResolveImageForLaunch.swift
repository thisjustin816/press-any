import EmulatorApplication
import EmulatorDomain
import Foundation

public enum ResolveImageForLaunchError: Error, Equatable {
    case buildNotFound(UUID)
    case assetNotFound(UUID)
    case recipeNotFound(UUID)
    case integrityMismatch(expected: String, actual: String)
    case stepInputMismatch(position: Int, expected: String, actual: String)
    case cyclicBuildLineage(UUID)
    case patchFilenameMissing(UUID)
    case reconstructionLimitExceeded
}

public struct ResolveImageForLaunch: Sendable {
    private let builds: any BuildRepository
    private let recipes: any PatchRecipeRepository
    private let assets: any ManagedAssetRepository
    private let assetStore: any AssetStore
    private let patcher: any PatchApplying
    private let trimCache: TrimPatchedROMCache?
    private let inFlight: InFlightFiles?

    /// `inFlight` holds each image while it's resolved, a patched Build's bases included, so
    /// cache trimming can't remove one between finding it and reading it.
    public init(
        builds: any BuildRepository,
        recipes: any PatchRecipeRepository,
        assets: any ManagedAssetRepository,
        assetStore: any AssetStore,
        patcher: any PatchApplying = PatchStackApplier(),
        trimCache: TrimPatchedROMCache? = nil,
        inFlight: InFlightFiles? = nil
    ) {
        self.builds = builds
        self.recipes = recipes
        self.assets = assets
        self.assetStore = assetStore
        self.patcher = patcher
        self.trimCache = trimCache
        self.inFlight = inFlight
    }

    /// The image's location, which nothing holds once this returns. A caller that reads it later
    /// holds it first, as a running game does, or uses `readImage`.
    public func resolve(buildID: UUID) throws -> URL {
        let lease = inFlight?.lease()
        defer { lease?.end() }
        return try resolve(buildID: buildID, visited: [], remainingWork: PatchRecipe.maximumReconstructionWork, lease: lease)
    }

    public func readImage(buildID: UUID) throws -> Data {
        let lease = inFlight?.lease()
        defer { lease?.end() }
        return try assetStore.readData(at: resolve(buildID: buildID, visited: [], remainingWork: PatchRecipe.maximumReconstructionWork, lease: lease))
    }

    /// Reads a verified image already on disk. Automatic matching can use it without rebuilding
    /// a patch recipe or writing to the library.
    public func readStoredImage(buildID: UUID) throws -> Data? {
        let lease = inFlight?.lease()
        defer { lease?.end() }
        guard let build = try builds.fetchBuild(id: buildID),
              let asset = try assets.fetchAsset(id: build.imageAssetID) else { return nil }
        lease?.hold(asset.relativePath)
        let url = try assetStore.managedURL(relativePath: asset.relativePath)
        guard assetStore.fileExists(at: url) else { return nil }
        try ImportSizeLimit.rom(for: build.system).check(byteCount: assetStore.fileByteLength(at: url))
        let data = try assetStore.readData(at: url)
        guard assetStore.hashData(data) == build.imageSHA256 else { return nil }
        return data
    }

    public func resolveImageForLaunch(buildID: UUID) throws -> URL {
        try resolve(buildID: buildID)
    }

    /// Check the complete chain before adding another recipe, even when its base has a cached image.
    func validateAdditionalRecipe(baseBuildID: UUID, itemCount: Int) throws {
        var remaining = PatchRecipe.maximumReconstructionWork - 1 - itemCount
        var cursor = baseBuildID
        var visited: Set<UUID> = []
        while let build = try builds.fetchBuild(id: cursor), build.sourceKind == .patchRecipe,
              let recipe = try recipes.fetchPatchRecipe(resultBuildID: cursor) {
            guard visited.insert(cursor).inserted else { throw ResolveImageForLaunchError.cyclicBuildLineage(cursor) }
            remaining -= recipe.reconstructionWork
            guard remaining >= 0 else { throw ResolveImageForLaunchError.reconstructionLimitExceeded }
            cursor = recipe.baseBuildID
        }
        guard remaining >= 0 else { throw ResolveImageForLaunchError.reconstructionLimitExceeded }
    }

    private func resolve(buildID: UUID, visited: Set<UUID>, remainingWork: Int, lease: InFlightFiles.Lease?) throws -> URL {
        guard !visited.contains(buildID) else {
            throw ResolveImageForLaunchError.cyclicBuildLineage(buildID)
        }
        guard let build = try builds.fetchBuild(id: buildID) else {
            throw ResolveImageForLaunchError.buildNotFound(buildID)
        }
        guard let asset = try assets.fetchAsset(id: build.imageAssetID) else {
            throw ResolveImageForLaunchError.assetNotFound(build.imageAssetID)
        }

        lease?.hold(asset.relativePath)
        let assetURL = try assetStore.managedURL(relativePath: asset.relativePath)
        if assetStore.fileExists(at: assetURL) {
            try ImportSizeLimit.rom(for: build.system).check(byteCount: assetStore.fileByteLength(at: assetURL))
            let actual = try assetStore.hashFile(at: assetURL)
            if actual == build.imageSHA256 { return assetURL }
            if build.sourceKind == .importedImage {
                throw ResolveImageForLaunchError.integrityMismatch(expected: build.imageSHA256, actual: actual)
            }
        } else if build.sourceKind == .importedImage {
            throw ResolveImageForLaunchError.assetNotFound(build.imageAssetID)
        }

        guard let recipe = try recipes.fetchPatchRecipe(resultBuildID: build.id) else {
            throw ResolveImageForLaunchError.recipeNotFound(build.id)
        }

        guard recipe.reconstructionWork <= remainingWork else {
            throw ResolveImageForLaunchError.reconstructionLimitExceeded
        }
        var nextVisited = visited
        nextVisited.insert(buildID)
        let baseURL = try resolve(buildID: recipe.baseBuildID, visited: nextVisited,
                                  remainingWork: remainingWork - recipe.reconstructionWork, lease: lease)
        var output = try assetStore.readData(at: baseURL)

        for item in recipe.items.filter(\.enabled).sorted(by: { $0.position < $1.position }) {
            if let expected = item.expectedInputSHA256 {
                let actual = assetStore.hashData(output)
                guard actual == expected else {
                    throw ResolveImageForLaunchError.stepInputMismatch(
                        position: item.position, expected: expected, actual: actual
                    )
                }
            }
            guard let patchAsset = try assets.fetchAsset(id: item.patchAssetID) else {
                throw ResolveImageForLaunchError.assetNotFound(item.patchAssetID)
            }
            let patchURL = try assetStore.managedURL(relativePath: patchAsset.relativePath)
            guard assetStore.fileExists(at: patchURL) else {
                throw ResolveImageForLaunchError.assetNotFound(item.patchAssetID)
            }
            try ImportSizeLimit.patch.check(byteCount: assetStore.fileByteLength(at: patchURL))
            let actualPatchHash = try assetStore.hashFile(at: patchURL)
            guard actualPatchHash == patchAsset.contentSHA256 else {
                throw ResolveImageForLaunchError.integrityMismatch(
                    expected: patchAsset.contentSHA256,
                    actual: actualPatchHash
                )
            }
            let filename = patchAsset.originalFilename ?? patchURL.lastPathComponent
            let fileExtension = URL(fileURLWithPath: filename).pathExtension
            guard !fileExtension.isEmpty else {
                throw ResolveImageForLaunchError.patchFilenameMissing(patchAsset.id)
            }
            output = try patcher.apply(
                patch: assetStore.readData(at: patchURL),
                fileExtension: fileExtension,
                to: output,
                ignoringBaseMismatch: item.ignoresBaseMismatch,
                resultLimit: .rom(for: build.system)
            )
        }

        let actualResultHash = assetStore.hashData(output)
        guard actualResultHash == recipe.expectedResultSHA256,
              actualResultHash == build.imageSHA256 else {
            throw ResolveImageForLaunchError.integrityMismatch(
                expected: recipe.expectedResultSHA256,
                actual: actualResultHash
            )
        }

        let generatedURL = assetStore.generatedImageURL(sha256: actualResultHash)
        // Best effort: the write reports a full disk itself.
        _ = try? trimCache?.execute(incomingBytes: Int64(output.count))
        try assetStore.writeDataAtomically(output, to: generatedURL)
        return generatedURL
    }
}

public typealias PatchDerivedImageResolver = ResolveImageForLaunch

extension ResolveImageForLaunch: BuildImageResolving {
    public func resolveImageURL(buildID: UUID) throws -> URL {
        try resolve(buildID: buildID)
    }
}

extension ResolveImageForLaunchError: LocalizedError {
    public var errorDescription: String? {
        if case .reconstructionLimitExceeded = self { return "This Build has too many patch steps to rebuild." }
        guard case let .stepInputMismatch(position, expected, actual) = self else { return nil }
        return "Patch step \(position + 1) received a different input.\nExpected SHA-256: \(expected)\nActual SHA-256: \(actual)"
    }
}
