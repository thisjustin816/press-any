import SwiftUI

/// The Link Cable sheet: bring the iPhones together, or pick the other one from those nearby.
struct LinkFinderView: View {
    @ObservedObject var finder: LinkFinder
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "iphone.gen3.radiowaves.left.and.right")
                            .font(.system(size: 52))
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                        Text("Hold the Tops of Your iPhones Together")
                            .font(.headline)
                        Text("Have a game open on the other iPhone, then hold them together and accept there. Each of you plays your own game, with your own save.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                status
                Section {
                    LabeledContent("This iPhone", value: String(finder.greeting.code))
                    if finder.phase == .denied {
                        Text("\(AppBrand.displayName) can’t look for nearby iPhones. Allow Local Network in Settings.")
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    } else if finder.phones.isEmpty {
                        HStack {
                            Text("Looking for iPhones…").foregroundStyle(.secondary)
                            Spacer()
                            ProgressView()
                        }
                        if finder.searchIsSlow {
                            Text("Still looking. Check that Link Cable is open on the other iPhone and that Wi-Fi is on for both.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(finder.phones) { phone in
                        Button { finder.call(phone) } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("iPhone \(String(phone.code))")
                                    if !phone.canLink {
                                        Text("Playing a different kind of game. Game Boy Advance games only link to each other.")
                                            .font(.subheadline)
                                    }
                                }
                            } icon: {
                                Image(systemName: "iphone")
                            }
                        }
                        .disabled(!canCall || !phone.canLink)
                    }
                } header: {
                    Text("Find Nearby")
                } footer: {
                    Text("Or open Link Cable on both iPhones and tap the other one’s code. Keep Wi-Fi on. You don’t need a network.")
                }
            }
            .navigationTitle("Link Cable")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .alert(question, isPresented: .constant(isAsked)) {
            Button("Link") { finder.accept() }
            Button("Don’t Link", role: .cancel) { finder.decline() }
        }
    }

    @ViewBuilder private var status: some View {
        switch finder.phase {
        case .looking, .asked, .denied: EmptyView()
        case .calling(let code):
            Section {
                HStack {
                    Text(code.map { "Waiting for iPhone \(String($0))…" } ?? "Connecting…")
                    Spacer()
                    ProgressView()
                }
                Button("Stop", role: .cancel) { finder.cancelCall() }
            }
        case .failed(let message):
            Section { Label(message, systemImage: "exclamationmark.triangle") }
        }
    }

    private var canCall: Bool {
        switch finder.phase {
        case .looking, .failed: true
        case .calling, .asked, .denied: false
        }
    }

    private var isAsked: Bool {
        if case .asked = finder.phase { true } else { false }
    }

    private var question: String {
        guard case .asked(let code) = finder.phase else { return "" }
        return "Link with iPhone \(String(code))?"
    }
}
