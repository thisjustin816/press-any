import EmulationCore
import EmulatorDomain

public struct SameBoyCoreFactory: EmulatorCoreFactory {
    public let descriptor = SameBoyAdapter.coreDescriptor
    public let replacedDescriptors = SameBoyAdapter.replacedCoreDescriptors
    public let supportedSystems: Set<GameSystem> = [.gameBoy, .gameBoyColor]

    private let knockAnswer: KnockAnswer?

    public init(knockAnswer: KnockAnswer? = nil) {
        self.knockAnswer = knockAnswer
    }

    public func makeCore() throws -> any EmulatorCore {
        SameBoyAdapter(knockAnswer: knockAnswer)
    }
}
