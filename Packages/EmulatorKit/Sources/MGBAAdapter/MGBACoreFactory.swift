import EmulationCore
import EmulatorDomain

public struct MGBACoreFactory: EmulatorCoreFactory {
    public let descriptor = MGBAAdapter.coreDescriptor
    public let supportedSystems: Set<GameSystem> = [.gameBoyAdvance]

    public init() {}

    public func makeCore() throws -> any EmulatorCore {
        MGBAAdapter()
    }
}
