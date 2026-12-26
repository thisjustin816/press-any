import EmulatorDomain
import Foundation

/// The colors each ROM last gave the controller. A game gives them as it starts, so one that
/// resumes from a state gets them from here.
struct RememberedControllerColors {
    private static let key = "controllerColorsByImage"
    let imageSHA256: String
    var defaults = UserDefaults.standard

    var colors: ControllerColors? {
        (defaults.dictionary(forKey: Self.key)?[imageSHA256] as? Data).flatMap { ControllerColors(bytes: Array($0)) }
    }

    func remember(_ colors: ControllerColors) {
        guard colors != self.colors else { return }
        var all = defaults.dictionary(forKey: Self.key) ?? [:]
        all[imageSHA256] = Data(colors.bytes)
        defaults.set(all, forKey: Self.key)
    }
}
