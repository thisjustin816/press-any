import EmulationSession
import Foundation
import Network
import SwiftUI

/// An iPhone nearby that is also looking for one to link with.
struct NearbyPhone: Identifiable, Equatable {
    let id: UUID
    let code: Int
    let endpoint: NWEndpoint
    /// False when it plays a game of the other kind, which this one can't link to.
    var canLink = true
}

/// Finds another iPhone and agrees with it to link. Lives as long as the Link Cable sheet.
@MainActor
final class LinkFinder: ObservableObject {
    enum Phase: Equatable {
        case looking
        case calling(code: Int?)
        /// The iPhone showing this code wants to link.
        case asked(code: Int)
        case failed(String)
        /// Local Network is off for the app, so nothing can be found.
        case denied
    }

    static let serviceType = "_pressany-link._tcp"

    @Published private(set) var phase = Phase.looking
    @Published private(set) var phones: [NearbyPhone] = []
    /// Nobody has been found for a while.
    @Published private(set) var searchIsSlow = false
    static let slowSearchSeconds: TimeInterval = 15
    let greeting: RemoteCableGreeting
    /// What the bump hands the other iPhone, so it finds this one and needs no question here.
    let invitation: LinkInvitation

    private let onLink: (LinkConnection, _ player: Int) -> Void
    private var listener: NWListener?
    private var browser: NWBrowser?
    /// The invitation this iPhone took, until the one that sent it is found.
    private var awaited: LinkInvitation?
    private var call: Call?
    private var question: Call?
    private var callTimeout: Task<Void, Never>?
    private var slowSearch: Task<Void, Never>?

    /// Calls that came in and haven't said who they are, or aren't being answered.
    private var incoming: [Call] = []

    /// One connection while both sides agree.
    @MainActor
    private final class Call {
        let connection: LinkConnection
        let handshake: RemoteCableHandshake
        /// The iPhone this one called. Nil for a call that came in.
        let phone: UUID?

        init(connection: LinkConnection, handshake: RemoteCableHandshake, phone: UUID?) {
            (self.connection, self.handshake, self.phone) = (connection, handshake, phone)
        }
    }

    init(family: String, onLink: @escaping (LinkConnection, _ player: Int) -> Void) {
        let greeting = RemoteCableGreeting(family: family)
        self.greeting = greeting
        invitation = LinkInvitation(device: greeting.device, key: UUID())
        self.onLink = onLink
    }

    func start() {
        guard listener == nil else { return }
        do {
            let listener = try NWListener(using: .linkCable)
            listener.service = NWListener.Service(
                name: greeting.device.uuidString, type: Self.serviceType,
                txtRecord: NWTXTRecord(["code": String(greeting.code), "family": greeting.family])
            )
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.answer(connection) }
            }
            listener.stateUpdateHandler = { [weak self] state in
                let error: NWError? = switch state {
                case .waiting(let error), .failed(let error): error
                default: nil
                }
                if let error { Task { @MainActor in self?.searchFailed(error) } }
            }
            self.listener = listener
            listener.start(queue: .main)
        } catch {
            phase = .failed("Couldn’t look for nearby iPhones. Close this and try again.")
            return
        }
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: Self.serviceType, domain: nil), using: .linkCable)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.compactMap(Self.phone)
            Task { @MainActor in self?.found(found) }
        }
        browser.stateUpdateHandler = { [weak self] state in
            let error: NWError? = switch state {
            case .waiting(let error), .failed(let error): error
            default: nil
            }
            if let error { Task { @MainActor in self?.searchFailed(error) } }
            if case .ready = state { Task { @MainActor in self?.searchAllowed() } }
        }
        slowSearch = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.slowSearchSeconds))
            if !Task.isCancelled { self?.searchIsSlow = true }
        }
        self.browser = browser
        browser.start(queue: .main)
    }

    /// Stops looking and drops any call that hasn't become a link.
    func stop() {
        stopSearching()
        for call in incoming + [call, question].compactMap({ $0 }) { call.connection.finish(with: .refused(.declined)) }
        call = nil
        question = nil
        incoming = []
        awaited = nil
    }

    private func stopSearching() {
        callTimeout?.cancel()
        slowSearch?.cancel()
        listener?.cancel()
        browser?.cancel()
        listener = nil
        browser = nil
    }

    // MARK: Finding

    /// Takes the invitation a bump brought and calls the iPhone that sent it once it's found.
    func take(_ invitation: LinkInvitation) {
        guard invitation.device != greeting.device else { return }
        awaited = invitation
        phase = .calling(code: nil)
        startCallTimeout()
        callAwaited()
    }

    private func callAwaited() {
        guard let awaited, let phone = phones.first(where: { $0.id == awaited.device }) else { return }
        self.awaited = nil
        call(phone, invitation: awaited.key)
    }

    private func found(_ all: [(phone: NearbyPhone, family: String)]) {
        phones = Self.listed(all, besides: greeting.device, family: greeting.family)
        callAwaited()
    }

    /// Every other iPhone, those it can link with first.
    nonisolated static func listed(
        _ all: [(phone: NearbyPhone, family: String)], besides device: UUID, family: String
    ) -> [NearbyPhone] {
        all.filter { $0.phone.id != device }
            .map { found in
                var phone = found.phone
                phone.canLink = found.family == family
                return phone
            }
            .sorted { $0.canLink == $1.canLink ? $0.code < $1.code : $0.canLink }
    }

    private nonisolated static func phone(_ result: NWBrowser.Result) -> (phone: NearbyPhone, family: String)? {
        guard case .service(let name, _, _, _) = result.endpoint, let id = UUID(uuidString: name),
              case .bonjour(let record) = result.metadata, let code = record["code"].flatMap(Int.init),
              RemoteCableGreeting.codes.contains(code), let family = record["family"] else { return nil }
        return (NearbyPhone(id: id, code: code, endpoint: result.endpoint), family)
    }

    private func searchFailed(_ error: NWError) {
        // kDNSServiceErr_PolicyDenied
        if case .dns(-65570) = error {
            phase = .denied
        }
    }

    private func searchAllowed() {
        if phase == .denied { phase = .looking }
    }

    // MARK: Calling

    func call(_ phone: NearbyPhone, invitation: UUID? = nil) {
        guard call == nil, question == nil else { return }
        var greeting = greeting
        greeting.invitation = invitation
        let call = Call(
            connection: LinkConnection(NWConnection(to: phone.endpoint, using: .linkCable)),
            handshake: .calling(as: greeting), phone: phone.id
        )
        self.call = call
        phase = .calling(code: phone.code)
        startCallTimeout()
        open(call)
    }

    func cancelCall() {
        awaited = nil
        call?.connection.finish(with: .refused(.declined))
        call = nil
        callTimeout?.cancel()
        phase = .looking
    }

    private func startCallTimeout() {
        callTimeout?.cancel()
        callTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled, let self, case .calling = self.phase else { return }
            self.cancelCall()
            self.phase = .failed("The other iPhone didn’t answer. Turn on Wi-Fi on both iPhones, keep them close and try again.")
        }
    }

    private func answer(_ connection: NWConnection) {
        let call = Call(
            connection: LinkConnection(connection),
            handshake: .answering(as: greeting, key: invitation.key), phone: nil
        )
        incoming.append(call)
        open(call)
    }

    private func open(_ call: Call) {
        call.connection.open { [weak self] event in
            // The main queue keeps the events in order.
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(event, on: call) } }
        }
    }

    private func handle(_ event: LinkConnection.Event, on call: Call) {
        switch event {
        case .opened:
            if call.phone != nil { call.connection.send(call.handshake.hello) }
        case .message(let message):
            // Two iPhones that chose each other at the same time keep only one of the calls.
            var isCallingBack = false
            if call.phone == nil, case .hello(let other) = message, other.device == self.call?.phone {
                guard RemoteCableHandshake.keepsCall(to: greeting.device, from: other.device) else { return }
                isCallingBack = true
            }
            do { perform(try call.handshake.receive(message, isCallingBack: isCallingBack), on: call) } catch {
                call.connection.finish(with: nil)
                ended(call)
            }
        case .ended:
            ended(call)
        }
    }

    private func ended(_ call: Call) {
        incoming.removeAll { $0 === call }
        if call === question {
            question = nil
            phase = .looking
        } else if call === self.call {
            self.call = nil
            callTimeout?.cancel()
            phase = .failed("The connection to the other iPhone was lost. Keep the iPhones close and try again.")
        }
    }

    // MARK: Agreeing

    func accept() {
        guard let question else { return }
        perform(question.handshake.accept(), on: question)
    }

    func decline() {
        guard let question else { return }
        perform(question.handshake.decline(), on: question)
    }

    private func perform(_ step: RemoteCableHandshake.Step, on call: Call) {
        switch step {
        case .ask(let code):
            guard question == nil, self.call == nil else {
                incoming.removeAll { $0 === call }
                call.connection.finish(with: .refused(.declined))
                return
            }
            incoming.removeAll { $0 === call }
            question = call
            phase = .asked(code: code)
        case .link(let player, let reply):
            if let reply { call.connection.send(reply) }
            for other in incoming + [self.call, question].compactMap({ $0 }) where other !== call {
                other.connection.finish(with: .refused(.declined))
            }
            self.call = nil
            question = nil
            incoming = []
            // Looking for iPhones shares the radio with the link, so it stops first.
            stopSearching()
            onLink(call.connection, player)
        case .fail(let refusal, let reply):
            call.connection.finish(with: reply)
            incoming.removeAll { $0 === call }
            if call === question {
                question = nil
                phase = .looking
            } else if call === self.call {
                self.call = nil
                callTimeout?.cancel()
                phase = .failed(Self.message(for: refusal))
            } else if refusal == .otherVersion {
                phase = .failed(Self.message(for: refusal))
            }
        }
    }

    static func message(for refusal: RemoteCableRefusal) -> String {
        switch refusal {
        case .declined: "The other iPhone didn’t link."
        case .otherVersion: "Update \(AppBrand.displayName) on both iPhones, then try again."
        case .otherFamily: "Game Boy Advance games link only to each other, and so do Game Boy and Game Boy Color games."
        }
    }
}
