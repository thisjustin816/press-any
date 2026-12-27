import EmulationSession
import EmulatorApplication
import EmulatorDomain
import Foundation
import Importing
import Network
import os
import SwiftUI
import UIKit
import XCTest
@testable import PressAny

/// Runs `TestROMs/roms/gbdk450-link.gbc` at both ends of the cable, on two Save Profiles.
@MainActor
final class LinkCableTests: XCTestCase {
    func testLinkingSwitchingAndUnpluggingKeepTheGameplayScreenUp() throws {
        let library = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: library.root) }
        let (window, first) = try open(library)
        defer { window.isHidden = true }
        let host = try XCTUnwrap(window.rootViewController)
        let session = try XCTUnwrap(library.container.activeSession)
        XCTAssertNil(try logo(of: first).activity)

        try first.linkGame(library.second, resume: true)
        let linked = try nextGameplay(after: first, on: host)
        XCTAssertFalse(first.isRunningFrames)
        XCTAssertTrue(linked.isRunningFrames)
        XCTAssertTrue(session.isLinked)
        XCTAssertEqual(try logo(of: linked).activity?.text, "Game 1")
        XCTAssertNil(menu("Game Boy Printer", in: linked))
        XCTAssertTrue(action("States", in: linked)?.attributes.contains(.disabled) == true)
        XCTAssertNil(action("Start Recording", in: linked))
        XCTAssertNotNil(action("Switch to Link (Player 2)", in: linked))
        XCTAssertEqual(menu("Accessories", in: linked)?.subtitle, "Linked to Link (Player 2)")
        let slow = try XCTUnwrap(menu("Speed", in: linked).map { elements($0.children) }?.first { $0.title.hasPrefix("0.5×") } as? UIAction)
        XCTAssertTrue(slow.attributes.contains(.disabled))
        XCTAssertFalse(try XCTUnwrap(action("Fast Forward (2×)", in: linked)).attributes.contains(.disabled))

        let switchButton = try XCTUnwrap(linked.view.subviews.compactMap { $0 as? GameMenuActivityActionButton }.first)
        XCTAssertEqual(switchButton.accessibilityLabel, "Switch Game")
        switchButton.sendActions(for: .touchUpInside)
        let switched = try nextGameplay(after: linked, on: host)
        XCTAssertFalse(linked.isRunningFrames)
        XCTAssertTrue(switched.isRunningFrames)
        XCTAssertEqual(try logo(of: switched).activity?.text, "Game 2")
        XCTAssertTrue(session.isLinked, "Switch leaves both games open")

        try choose("Unplug", in: switched)
        let alone = try nextGameplay(after: switched, on: host)
        XCTAssertTrue(alone.isRunningFrames)
        XCTAssertFalse(session.isLinked)
        XCTAssertNil(try logo(of: alone).activity)
        XCTAssertNotNil(menu("Game Boy Printer", in: alone))
        XCTAssertNotNil(library.container.linkedAutoState(for: library.second), "the second game kept its place")

        try choose("Close Game", in: alone)
        try wait("the game closes") { library.container.activeSession == nil }
        XCTAssertEqual(session.state, .stopped)
    }

    func testClosingWhileLinkedClosesBothGames() throws {
        let library = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: library.root) }
        let games = try link(library)
        let gameplay = GameplayViewController(
            runtime: LinkedGameplayRuntime(games: games, side: .second), autoResumePolicy: .always
        )
        gameplay.loadViewIfNeeded()
        var closes = 0
        gameplay.onClose = { closes += 1 }
        gameplay.requestClose()
        XCTAssertEqual(closes, 1)
        XCTAssertEqual([games.first.state, games.second.state], [.stopped, .stopped])
        for context in [library.first, library.second] {
            XCTAssertNotNil(library.container.linkedAutoState(for: context))
        }
    }

    func testAFailedUnplugKeepsTheLinkedGamesOnScreen() throws {
        let library = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: library.root) }
        let games = try link(library)
        let gameplay = GameplayViewController(
            runtime: LinkedGameplayRuntime(games: games, side: .first), autoResumePolicy: .always
        )
        struct Full: Error {}
        var shown = 0
        gameplay.linkCable = .linked(.init(
            showsFirst: true, shownName: "A", otherName: "B", secondName: "B",
            showOther: { _ in shown += 1 }, unplug: { throw Full() }, showFirst: { _ in shown += 1 }
        ))
        gameplay.loadViewIfNeeded()
        try choose("Unplug", in: gameplay)
        try wait("the game pauses on the failure") { gameplay.isShowingPaused }
        RunLoop.main.run(until: Date().addingTimeInterval(1.2))
        XCTAssertEqual(shown, 0)
        XCTAssertTrue(games.first.isLinked)
        gameplay.requestClose()
    }

    func testFastForwardCarriesOverSwitch() throws {
        let library = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: library.root) }
        let games = try link(library)
        let gameplay = GameplayViewController(
            runtime: LinkedGameplayRuntime(games: games, side: .first), autoResumePolicy: .always
        )
        var carried: Bool?
        gameplay.linkCable = .linked(.init(
            showsFirst: true, shownName: "A", otherName: "B", secondName: "B",
            showOther: { carried = $0 }, unplug: {}, showFirst: { _ in }
        ))
        gameplay.startsInFastForward = true
        gameplay.loadViewIfNeeded()
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        gameplay.view.layoutIfNeeded()
        XCTAssertEqual(action("Fast Forward", in: gameplay)?.state, .on)
        try logo(of: gameplay).onActivityAction?(.linked)
        XCTAssertEqual(carried, true)
        XCTAssertTrue(games.first.isLinked, "the games stay open for the next screen")
        try games.stop(createAutoState: false, discardUnsaved: true)
    }

    // MARK: Nearby iPhone

    func testAGameLinkedToANearbyIPhoneKeepsPlayingOnceUnplugged() throws {
        let library = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: library.root) }
        let (window, gameplay) = try open(library)
        defer { window.isHidden = true }
        let session = try XCTUnwrap(library.container.activeSession)
        gameplay.plus = .fixed(ownsPlus: true)
        gameplay.chooseSlowMotion(.half)
        XCTAssertNotNil(menu("Speed", in: gameplay))
        let there = try linkNearby(gameplay, library)
        XCTAssertNil(gameplay.slowMotionSpeed)

        try wait("the capsule shows the link") {
            _ = try? there.stepFrame()
            return (try? self.logo(of: gameplay).activity?.text) == "Linked"
        }
        XCTAssertTrue(session.isLinked)
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertEqual(menu("Accessories", in: gameplay)?.subtitle, "Linked")
        XCTAssertNil(action("View Prints", in: gameplay))
        for title in [
            "States", "Fast Forward", "Speed", "Quick Save", "Restart", "Start Recording", "Connect Printer",
        ] {
            XCTAssertTrue(try XCTUnwrap(action(title, in: gameplay)).attributes.contains(.disabled), title)
        }
        XCTAssertNil(gameplay.holdRewindButton)
        XCTAssertEqual(try session.rewindableNanoseconds(), 0)

        try choose("Unplug", in: gameplay)
        XCTAssertFalse(session.isLinked)
        XCTAssertNotNil(menu("Speed", in: gameplay))
        try choose("Resume", in: gameplay)
        try wait("the game can go back again") { (try? session.rewindableNanoseconds()) ?? 0 > 0 }
        XCTAssertNil(try logo(of: gameplay).activity)
        XCTAssertFalse(try XCTUnwrap(action("Start Recording", in: gameplay)).attributes.contains(.disabled))
        try wait("the other iPhone hears of it") {
            _ = try? there.stepFrame()
            return !there.isLinked
        }
        try there.stop(createAutoState: false, discardUnsaved: true)
        try choose("Close Game", in: gameplay)
        try wait("the game closes") { library.container.activeSession == nil }
    }

    func testIPhonesPlayingTheOtherKindOfGameAreListedButCannotLink() {
        func phone(_ code: Int) -> NearbyPhone {
            NearbyPhone(id: UUID(), code: code, endpoint: .hostPort(host: "127.0.0.1", port: 1))
        }
        let this = phone(1000), other = phone(2000), same = phone(3000)
        let listed = LinkFinder.listed(
            [(this, "gb"), (other, "gba"), (same, "gb")], besides: this.id, family: "gb"
        )
        XCTAssertEqual(listed.map(\.code), [3000, 2000])
        XCTAssertEqual(listed.map(\.canLink), [true, false])
    }

    func testTheGameCarriesOnWhenTheOtherIPhoneUnplugs() throws {
        let library = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: library.root) }
        let (window, gameplay) = try open(library)
        defer { window.isHidden = true }
        let session = try XCTUnwrap(library.container.activeSession)
        let there = try linkNearby(gameplay, library)
        try there.stop(createAutoState: false, discardUnsaved: true)
        try wait("the cable comes out here too") {
            !session.isLinked && (try? self.logo(of: gameplay).activity?.kind) == .linkLost
        }
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertNotNil(menu("Game Boy Printer", in: gameplay))
        XCTAssertEqual(try logo(of: gameplay).activity?.kind, .linkLost, "it stays until the menu closes")
        try logo(of: gameplay).onMenuDismissed?()
        XCTAssertNil(try logo(of: gameplay).activity)
        gameplay.requestClose()
    }

    func testAQuietIPhoneShowsAsWaiting() throws {
        let library = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: library.root) }
        let (window, gameplay) = try open(library)
        defer { window.isHidden = true }
        let there = try linkNearby(gameplay, library)
        try wait("the capsule says so") { (try? self.logo(of: gameplay).activity?.text) == "Waiting…" }
        try wait("it plays again") {
            _ = try? there.stepFrame()
            return (try? self.logo(of: gameplay).activity?.text) == "Linked"
        }
        gameplay.requestClose()
        try there.stop(createAutoState: false, discardUnsaved: true)
    }

    func testAnInvitationWaitsForAGameAndGoesStale() {
        let invitations = LinkInvitations()
        XCTAssertNil(invitations.takePending())
        let invitation = LinkInvitation(device: UUID(), key: UUID())
        invitations.receive(invitation)
        XCTAssertEqual(invitations.takePending(), invitation)
        XCTAssertNil(invitations.takePending())
    }

    /// Links the game on screen to the library's second game, over a connection within this device.
    private func linkNearby(_ gameplay: GameplayViewController, _ library: Library) throws -> EmulationSession {
        let there = library.container.makeEmulationSession(recordsLaunch: false)
        _ = try there.start(context: library.second)
        _ = try there.stepFrame()
        let (here, other) = try connect()
        try there.plugRemoteCable(player: 1, line: other) { _ in }
        gameplay.linkNearby(here, player: 0)
        return there
    }

    private func connect() throws -> (LinkConnection, LinkConnection) {
        let listener = try NWListener(using: .linkCable)
        let accepted = OSAllocatedUnfairLock<LinkConnection?>(initialState: nil)
        listener.newConnectionHandler = { connection in
            let answering = LinkConnection(connection)
            answering.open { _ in }
            accepted.withLock { $0 = answering }
        }
        listener.start(queue: .global())
        try wait("the listener has a port") { listener.port.map { $0.rawValue != 0 } ?? false }
        let calling = LinkConnection(NWConnection(host: "127.0.0.1", port: try XCTUnwrap(listener.port), using: .linkCable))
        calling.open { _ in }
        try wait("the connection opens") { accepted.withLock { $0 } != nil }
        listener.cancel()
        return (calling, try XCTUnwrap(accepted.withLock { $0 }))
    }

    func testThePickerOffersOnlyGamesAndSavesThatCanLink() throws {
        let library = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: library.root) }
        let container = library.container
        let advance = Game(
            id: UUID(), primaryTitle: "Advance", systemFamily: GameSystem.gameBoyAdvance.family, createdAt: Date(), modifiedAt: Date()
        )
        try container.repositories.games.insertGame(advance)
        var linked: [LaunchContext] = []
        let model = LinkCablePickerModel(container: container, playing: library.first) { context, _ in linked.append(context) }
        XCTAssertEqual(model.games.map(\.id), [library.first.gameID])
        let game = try XCTUnwrap(model.games.first)
        let profiles = model.profiles(of: game)
        XCTAssertEqual(Set(profiles.map(\.id)), [library.first.saveProfileID, library.second.saveProfileID])
        XCTAssertEqual(profiles.filter(model.isInUse).map(\.id), [library.first.saveProfileID])

        var waiting = try XCTUnwrap(container.repositories.saveProfiles.fetchSaveProfile(id: library.second.saveProfileID))
        waiting.pendingMigrationFromProfileID = library.first.saveProfileID
        try container.repositories.saveProfiles.updateSaveProfile(waiting)
        model.link(library.second)
        XCTAssertEqual(linked, [])
        XCTAssertNotNil(model.errorMessage)

        model.errorMessage = nil
        model.linkWithNewProfile(gameID: game.id, buildID: library.first.buildID)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(linked.count, 1)
        XCTAssertFalse(profiles.contains { $0.id == linked[0].saveProfileID })
    }

    func testQuickPlaySaysToAddTheGameToTheLibrary() throws {
        let library = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: library.root) }
        let games = try link(library)
        let gameplay = GameplayViewController(
            runtime: LinkedGameplayRuntime(games: games, side: .first), autoResumePolicy: .always
        )
        gameplay.onAddToLibrary = {}
        let item = try XCTUnwrap(action("Link Cable", in: gameplay))
        XCTAssertTrue(item.attributes.contains(.disabled))
        XCTAssertEqual(item.subtitle, "Add to Library to link games")
        try games.stop(createAutoState: false, discardUnsaved: true)
    }

    private struct Library {
        let root: URL
        let container: AppContainer
        let first, second: LaunchContext
    }

    private func makeLibrary() throws -> Library {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let container = try AppContainer(rootURL: root)
        let rom = try XCTUnwrap(Bundle(for: LinkCableTests.self).url(forResource: "gbdk450-link", withExtension: "gbc"))
        let file = root.appendingPathComponent("Link.gbc")
        try FileManager.default.copyItem(at: rom, to: file)
        let coordinator = ImportCoordinator(
            analyzer: container.importAnalyzer, committer: container.importCommitter, assetStore: container.fileStore
        )
        let review = ImportReviewViewModel(analysis: try coordinator.analyzeROM(at: file), games: [], coordinator: coordinator)
        let build = try review.commit().build
        var game = try XCTUnwrap(container.repositories.games.fetchGame(id: build.gameID))
        game.primaryTitle = "Link"
        try container.repositories.games.updateGame(game)
        let contexts = try ["Player 1", "Player 2"].map { name in
            let profile = try container.createBlankSaveProfile.execute(gameID: build.gameID, name: name)
            return LaunchContext(gameID: build.gameID, buildID: build.id, saveProfileID: profile.id)
        }
        return Library(root: root, container: container, first: contexts[0], second: contexts[1])
    }

    /// Both games, linked and running, with no screen of their own.
    private func link(_ library: Library) throws -> LinkedGames {
        _ = try library.container.start(library.container.prepareLaunch(context: library.first), resume: false)
        return try library.container.linkGame(library.second, resume: true)
    }

    /// The app with the first game open, as after iOS ended it in the background.
    private func open(_ library: Library) throws -> (UIWindow, GameplayViewController) {
        try library.container.launchHistory.backgroundSaved(library.first)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: RootView(bootstrap: AppBootstrap(container: library.container)))
        window.makeKeyAndVisible()
        return (window, try nextGameplay(after: nil, on: XCTUnwrap(window.rootViewController)))
    }

    /// The gameplay screen that takes `previous`'s place under the same cover.
    private func nextGameplay(after previous: GameplayViewController?, on host: UIViewController) throws -> GameplayViewController {
        var found: GameplayViewController?
        try wait("a gameplay screen appears") {
            found = host.presentedViewController.flatMap(self.gameplay)
            return found != nil && found !== previous && found?.isRunningFrames == true
        }
        let gameplay = try XCTUnwrap(found)
        gameplay.view.layoutIfNeeded()
        return gameplay
    }

    private func gameplay(in controller: UIViewController) -> GameplayViewController? {
        if let gameplay = controller as? GameplayViewController { return gameplay }
        return controller.children.lazy.compactMap { self.gameplay(in: $0) }.last
    }

    private func wait(_ what: String, until condition: () -> Bool) throws {
        let deadline = Date().addingTimeInterval(10)
        while !condition(), Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        XCTAssertTrue(condition(), what)
    }

    private func logo(of gameplay: GameplayViewController) throws -> GameMenuButton {
        try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuButton }.first)
    }

    private func elements(_ elements: [UIMenuElement]) -> [UIMenuElement] {
        elements.flatMap { [$0] + (($0 as? UIMenu).map { self.elements($0.children) } ?? []) }
    }

    private func action(_ title: String, in gameplay: GameplayViewController) -> UIAction? {
        elements(gameplay.prepareGameMenu()).compactMap { $0 as? UIAction }.first { $0.title == title }
    }

    private func menu(_ title: String, in gameplay: GameplayViewController) -> UIMenu? {
        elements(gameplay.prepareGameMenu()).compactMap { $0 as? UIMenu }.first { $0.title == title }
    }

    private func choose(_ title: String, in gameplay: GameplayViewController) throws {
        let trigger = UIButton(type: .system)
        trigger.addAction(try XCTUnwrap(action(title, in: gameplay)), for: .touchUpInside)
        trigger.sendActions(for: .touchUpInside)
    }
}
