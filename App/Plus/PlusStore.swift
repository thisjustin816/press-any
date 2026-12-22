import Combine
import EmulatorDomain
import Foundation

/// Whether Plus is owned, and the purchase and restore the Plus screen offers. Ownership is read at
/// launch and follows every transaction update, so a purchase, a refund or a Family Sharing change
/// takes effect without a restart.
@MainActor
final class PlusStore: ObservableObject {
    enum Offer: Equatable {
        case loading
        case available(price: String)
        /// Offline, signed out of the App Store, or not offered in this storefront.
        case unavailable
    }

    @Published private(set) var isUnlocked: Bool {
        didSet { ownership.set(isUnlocked) }
    }
    @Published private(set) var offer: Offer = .loading
    /// A purchase or restore is running.
    @Published private(set) var isBusy = false
    /// What the last purchase or restore found, when there's something to say.
    @Published private(set) var notice: String?

    /// The same as `isUnlocked`, for a game session to read off the main actor.
    nonisolated let ownership: PlusOwnership

    private let provider: any FeatureEntitlementProvider

    /// `ownsPlus` is what shows until the provider first answers.
    init(provider: any FeatureEntitlementProvider, ownsPlus: Bool = false) {
        self.provider = provider
        // Only a provider that already knows its answer starts resolved. StoreKit's isn't known
        // until it has been asked.
        ownership = PlusOwnership(ownsPlus, resolved: provider is FixedEntitlementProvider)
        isUnlocked = ownsPlus
        // Subscribed before the first read, so a change between the two isn't missed.
        let changes = provider.ownershipChanges()
        Task { [weak self] in
            await self?.refreshOwnership()
            for await owned in changes {
                guard let self else { return }
                isUnlocked = owned
            }
        }
    }

    static func fixed(ownsPlus: Bool) -> PlusStore {
        PlusStore(provider: FixedEntitlementProvider(owns: ownsPlus), ownsPlus: ownsPlus)
    }

    /// StoreKit, unless a Debug launch argument grants Plus.
    static func live() -> PlusStore {
        if ScreenshotScene.grantsPlus { return fixed(ownsPlus: true) }
        return PlusStore(provider: StoreKitEntitlementProvider())
    }

    var gate: PlusGate { PlusGate(isUnlocked: isUnlocked) }

    func refreshOwnership() async {
        isUnlocked = await provider.ownsPlus()
    }

    func loadOffer() async {
        offer = .loading
        do {
            offer = try await provider.plusDisplayPrice().map { .available(price: $0) } ?? .unavailable
        } catch {
            offer = .unavailable
        }
    }

    func buy() async {
        guard !isBusy else { return }
        isBusy = true
        notice = nil
        defer { isBusy = false }
        do {
            switch try await provider.purchasePlus() {
            case .purchased:
                await refreshOwnership()
            case .pending:
                notice = "Your purchase is waiting for approval. Plus unlocks once it’s approved."
            case .cancelled:
                break
            }
        } catch {
            notice = "The purchase didn’t go through. \(error.localizedDescription)"
        }
    }

    func restore() async {
        guard !isBusy else { return }
        isBusy = true
        notice = nil
        defer { isBusy = false }
        do {
            try await provider.restorePurchases()
        } catch is CancellationError {
            return
        } catch {
            notice = "Couldn’t reach the App Store to restore. \(error.localizedDescription)"
            return
        }
        await refreshOwnership()
        if !isUnlocked {
            notice = "No \(PlusProduct.name) purchase was found for this Apple Account."
        }
    }
}

/// Plus ownership behind a lock, so a game session's thread can check it at each Auto State or print
/// write.
final class PlusOwnership: @unchecked Sendable {
    private let lock = NSLock()
    private var owned: Bool
    private var resolved: Bool

    init(_ owned: Bool, resolved: Bool = true) {
        self.owned = owned
        self.resolved = resolved
    }

    var isOwned: Bool { lock.withLock { owned } }

    /// Whether the provider has answered yet. Until it has, `isOwned` only means "not asked".
    var isResolved: Bool { lock.withLock { resolved } }

    /// Whether to keep the Auto States and prints that Keep Auto States and Keep Prints choose,
    /// rather than the newest Auto State and `KeepPrints.withoutHistory` prints. Pruning a paying
    /// owner's history because StoreKit hasn't answered yet at launch would remove what they chose
    /// to keep, so an unanswered question keeps it.
    var keepsHistory: Bool { lock.withLock { owned || !resolved } }

    /// Whether a game starts on its stored Model. Starting an owner's game on Automatic because
    /// StoreKit hasn't answered yet refuses its resume point, so an unanswered question keeps it.
    var appliesHardwareModel: Bool { lock.withLock { owned || !resolved } }

    /// Whether a stored Super Game Boy Borders setting applies. It can decide the hardware a game
    /// starts on, so it follows the same rule.
    var drawsSuperGameBoyBorders: Bool { appliesHardwareModel }

    /// Whether an open game keeps history to rewind. An owner's game keeps it from the start, so an
    /// unanswered question keeps it.
    var keepsRewindHistory: Bool { lock.withLock { owned || !resolved } }

    /// The most play a recording started or carried on now may hold. Cutting an owner's recording
    /// at a minute because StoreKit hasn't answered yet would end a long one carried on at launch
    /// the moment it resumed, so an unanswered question records without a limit.
    var recordingLimitNanoseconds: UInt64? {
        lock.withLock { owned || !resolved } ? nil : PlusGate.freeRecordingNanoseconds
    }

    func set(_ owned: Bool) {
        lock.withLock {
            self.owned = owned
            resolved = true
        }
    }
}

/// How a setting with Plus values behaves without Plus: those values stay listed, marked Plus, and
/// choosing one opens the Plus screen instead of saving it.
struct PlusGate: Equatable {
    let isUnlocked: Bool

    func isLocked(_ needsPlus: Bool) -> Bool {
        needsPlus && !isUnlocked
    }

    /// A menu item's text. Menus show text only, so the badge is the word.
    func label(_ name: String, needsPlus: Bool) -> String {
        isLocked(needsPlus) ? "\(name) (Plus)" : name
    }

    /// The most play a new recording holds: a minute without Plus, no limit with it.
    var recordingLimitNanoseconds: UInt64? { isUnlocked ? nil : Self.freeRecordingNanoseconds }
    static let freeRecordingNanoseconds: UInt64 = 60_000_000_000

    /// How many unpinned Auto States a game keeps: the chosen number with Plus, the newest without.
    func keptAutoStates(_ choice: KeepAutoStates) -> Int {
        isLocked(choice.needsPlus) ? 1 : choice.rawValue
    }

    /// How many unpinned prints each Game keeps: the chosen number with Plus,
    /// `KeepPrints.withoutHistory` without.
    func keptPrints(_ choice: KeepPrints) -> Int {
        isLocked(choice.needsPlus) ? KeepPrints.withoutHistory : choice.rawValue
    }

    func timedStates(_ choice: TimedStates) -> TimedStates {
        isLocked(choice.needsPlus) ? .off : choice
    }

    func rewindLength(_ choice: RewindLength) -> RewindLength {
        isLocked(choice.needsPlus) ? .off : choice
    }

    /// Applies a choice, or opens the Plus screen for one that needs Plus.
    func choose<Choice>(_ choice: Choice, needsPlus: Bool, openPlus: () -> Void, apply: (Choice) -> Void) {
        if isLocked(needsPlus) {
            openPlus()
        } else {
            apply(choice)
        }
    }
}
