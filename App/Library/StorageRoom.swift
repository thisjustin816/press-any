import EmulatorApplication
import Foundation

extension MeasureLibraryStorage {
    /// Whether writing `bytes` more on the volume holding `url` still leaves `minimumFreeBytes`, so
    /// files the app writes on its own, such as prints and recordings, leave room for battery saves
    /// and other player data. A volume that doesn't say how much is free allows the write.
    static func leavesRoom(for bytes: Int64, onVolumeOf url: URL) throws -> Bool {
        guard let free = try url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage else { return true }
        return free >= minimumFreeBytes + bytes
    }
}
