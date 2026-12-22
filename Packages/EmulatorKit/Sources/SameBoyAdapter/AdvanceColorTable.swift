import EmulatorDomain
import SameBoyBridge

/// SameBoy's color corrections for a Game Boy Advance's screen, for a core that has none.
public enum AdvanceColorTable {
    /// All 32,768 RGB555 colors, red in the low bits, as 0xAARRGGBB. Nil when Original leaves
    /// colors alone, or memory runs out.
    public static func colors(for correction: ColorCorrection) -> [UInt32]? {
        guard correction != .off else { return nil }
        var table = [UInt32](repeating: 0, count: Int(SB_RGB555_COLORS))
        return SBFillAdvanceColorTable(&table, correction.bridged) ? table : nil
    }
}

extension ColorCorrection {
    var bridged: SBColorCorrection {
        switch self {
        case .off: SB_COLOR_CORRECTION_OFF
        case .accurate: SB_COLOR_CORRECTION_ACCURATE
        case .soft: SB_COLOR_CORRECTION_SOFT
        case .balanced: SB_COLOR_CORRECTION_BALANCED
        case .boostContrast: SB_COLOR_CORRECTION_BOOST_CONTRAST
        case .reduceContrast: SB_COLOR_CORRECTION_REDUCE_CONTRAST
        case .lowContrast: SB_COLOR_CORRECTION_LOW_CONTRAST
        }
    }
}
