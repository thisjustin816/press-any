import SwiftUI

/// The Link Cable sheet: bring the iPhones together, or pick the other one from those nearby.
struct LinkFinderView: View {
    @ObservedObject var finder: LinkFinder
    @Environment(\.dismiss) private var dismiss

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
                        Text("Open a game on both iPhones first. Each of you plays your own game, with your own save.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                status
                Section {
                    if finder.phones.isEmpty {
                        HStack {
                            Text("Looking for iPhones…").foregroundStyle(.secondary)
                            Spacer()
                            ProgressView()
                        }
                    }
                    ForEach(finder.phones) { phone in
                        Button { finder.call(phone) } label: {
                            Label("iPhone \(String(phone.code))", systemImage: "iphone")
                        }
                        .disabled(!canCall)
                    }
                } header: {
                    Text("Find Nearby")
                } footer: {
                    Text("Choose Link Cable on the other iPhone too. This iPhone shows as \(String(finder.greeting.code)). Wi-Fi has to be on, but you don’t need a network.")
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
        case .looking, .asked: EmptyView()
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
        case .calling, .asked: false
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
