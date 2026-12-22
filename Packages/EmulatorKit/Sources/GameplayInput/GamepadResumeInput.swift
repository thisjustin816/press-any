import EmulationCore

/// Turns a fresh press of A, B, START, SELECT, L or R into a resume, whether it comes from a controller or
/// the on-screen buttons, and keeps that press from reaching the game until it is released.
public struct GamepadResumeInput: Sendable {
    private var previous = EmulatorInputState()
    private var consumesA = false
    private var consumesB = false
    private var consumesStart = false
    private var consumesSelect = false
    private var consumesL = false
    private var consumesR = false

    public init() {}

    public mutating func update(
        _ input: EmulatorInputState, canResume: Bool
    ) -> (input: EmulatorInputState, shouldResume: Bool) {
        let shouldResume = canResume && ((input.a && !previous.a) || (input.b && !previous.b)
            || (input.start && !previous.start) || (input.select && !previous.select)
            || (input.l && !previous.l) || (input.r && !previous.r))
        previous = input
        consumesA = input.a && (consumesA || shouldResume)
        consumesB = input.b && (consumesB || shouldResume)
        consumesStart = input.start && (consumesStart || shouldResume)
        consumesSelect = input.select && (consumesSelect || shouldResume)
        consumesL = input.l && (consumesL || shouldResume)
        consumesR = input.r && (consumesR || shouldResume)
        var forwarded = input
        forwarded.a = input.a && !consumesA
        forwarded.b = input.b && !consumesB
        forwarded.start = input.start && !consumesStart
        forwarded.select = input.select && !consumesSelect
        forwarded.l = input.l && !consumesL
        forwarded.r = input.r && !consumesR
        return (forwarded, shouldResume)
    }
}
