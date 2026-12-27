import Foundation

enum BuildPlaytime {
    static func formatted(_ seconds: Double, style: DateComponentsFormatter.UnitsStyle = .abbreviated) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.unitsStyle = style
        formatter.maximumUnitCount = 2
        return formatter.string(from: max(0, seconds)) ?? "0s"
    }
}
