import Foundation

public protocol PatchApplying: Sendable {
    /// `ignoringBaseMismatch` is the user's explicit Apply Anyway: a patch whose format records
    /// its expected base is applied to a different one. The patch's own integrity is still checked.
    /// A result larger than `resultLimit` is refused.
    func apply(patch: Data, fileExtension: String, to source: Data, ignoringBaseMismatch: Bool,
               resultLimit: ImportSizeLimit) throws -> Data
}

extension PatchApplying {
    public func apply(patch: Data, fileExtension: String, to source: Data) throws -> Data {
        try apply(patch: patch, fileExtension: fileExtension, to: source, ignoringBaseMismatch: false)
    }

    /// Applies a patch to a Game Boy or Game Boy Color image.
    public func apply(patch: Data, fileExtension: String, to source: Data, ignoringBaseMismatch: Bool) throws -> Data {
        try apply(patch: patch, fileExtension: fileExtension, to: source,
                  ignoringBaseMismatch: ignoringBaseMismatch, resultLimit: .rom)
    }
}
