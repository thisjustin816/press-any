import SwiftUI

/// Settings > Press Any Plus: what Plus includes now, the roadmap it promises, and Buy and Restore.
/// A locked option opens it as a sheet, once per tap.
struct PlusView: View {
    @ObservedObject var store: PlusStore
    /// The feature whose locked option opened the screen, shown first.
    var feature: PlusRoadmap.Item?
    /// False when App Settings pushes it as a page, which has its own navigation.
    var inSheet = false

    @Environment(\.dismiss) private var dismiss

    static let unavailableMessage = "The App Store isn’t available right now. Check your internet connection and that you’re signed in to the App Store, then try again."

    var body: some View {
        if inSheet {
            NavigationStack {
                form.toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        } else {
            form
        }
    }

    private var form: some View {
        Form {
            if let feature, !store.isUnlocked {
                Section("Part of \(PlusProduct.name)") { PlusItemRow(item: feature) }
            }

            Section {
                if store.isUnlocked {
                    Label("Thank you for buying \(PlusProduct.name). Everything below is yours, and so is everything on the roadmap as it arrives.", systemImage: "heart.fill")
                        .accessibilityIdentifier("plus.thanks")
                } else {
                    Text("One purchase that unlocks extra features, now and later. Everything that’s free stays free: playing Game Boy, Game Boy Color and Game Boy Advance games, saves, save states, backups and exports.")
                }
            }

            if !store.isUnlocked {
                purchaseSection
            }

            Section("Included Now") {
                ForEach(PlusRoadmap.includedToday) { PlusItemRow(item: $0) }
            }

            Section {
                ForEach(PlusRoadmap.upcoming) { PlusItemRow(item: $0) }
            } header: {
                Text("On the Roadmap")
            } footer: {
                Text("Plus includes everything on this list and anything added later, at no extra cost. Some of it will be free for everyone, too.")
            }
        }
        .scrollOverflowCue()
        .navigationTitle(PlusProduct.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !store.isUnlocked { await store.loadOffer() }
        }
    }

    private var purchaseSection: some View {
        Section {
            switch store.offer {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity)
            case .available(let price):
                Button {
                    Task { await store.buy() }
                } label: {
                    HStack {
                        Text("Buy \(PlusProduct.name)")
                        Spacer()
                        if store.isBusy {
                            ProgressView()
                        } else {
                            Text(price).foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(store.isBusy)
                .accessibilityIdentifier("plus.buy")
            case .unavailable:
                Text(Self.unavailableMessage)
                    .accessibilityIdentifier("plus.unavailable")
                Button("Try Again") { Task { await store.loadOffer() } }
            }
            Button("Restore Purchases") { Task { await store.restore() } }
                .disabled(store.isBusy)
            if let notice = store.notice {
                Text(notice)
                    .foregroundStyle(.secondary)
            }
        } footer: {
            Text("Buy once and keep it on every device signed in to your Apple Account, and share it with Family Sharing.")
        }
    }
}

private struct PlusItemRow: View {
    let item: PlusRoadmap.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title)
            Text(item.detail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A name with the Plus badge beside it, or below it when the text is too large to share a line.
struct PlusTitle<Title: View>: View {
    let showsBadge: Bool
    @ViewBuilder let title: Title

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 6))
        layout {
            title
            if showsBadge { PlusBadge() }
        }
    }
}

/// A settings row's title with its value at the end of the line, or below it when the text is too
/// large to share a line.
struct SettingRowLayout<Title: View, Value: View>: View {
    @ViewBuilder let title: Title
    @ViewBuilder let value: Value

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                title
                value
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack {
                title.multilineTextAlignment(.leading)
                Spacer(minLength: 12)
                value.multilineTextAlignment(.trailing)
            }
        }
    }
}

/// Marks a Plus feature or option beside its name.
struct PlusBadge: View {
    var body: some View {
        Text("Plus")
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color(uiColor: AppBrand.Colors.button)))
            .accessibilityLabel("Plus feature")
    }
}

extension View {
    /// The Plus screen as a sheet, for a locked option's tap, with that option's feature first.
    func plusSheet(feature: Binding<PlusRoadmap.Item?>, store: PlusStore) -> some View {
        sheet(item: feature) {
            PlusView(store: store, feature: $0, inSheet: true)
        }
    }
}

/// A Plus action chosen without Plus. The Plus screen opens for it; buying Plus there carries the
/// action out, and closing the screen without buying runs `otherwise`.
struct PendingPlusAction: Identifiable {
    let id = UUID()
    let store: PlusStore
    let feature: PlusRoadmap.Item
    let run: () -> Void
    let otherwise: () -> Void

    /// Called once the Plus screen closes.
    @MainActor
    func finish() {
        if store.isUnlocked { run() } else { otherwise() }
    }
}

extension PlusStore {
    /// Runs `action` now with Plus. Without it, returns the action for `plusSheet(for:)`.
    func gated(
        _ feature: PlusRoadmap.Item, _ action: @escaping () -> Void, otherwise: @escaping () -> Void = {}
    ) -> PendingPlusAction? {
        guard !isUnlocked else {
            action()
            return nil
        }
        return PendingPlusAction(store: self, feature: feature, run: action, otherwise: otherwise)
    }
}

extension View {
    /// The Plus screen as a sheet for an action chosen without Plus.
    func plusSheet(for pending: Binding<PendingPlusAction?>) -> some View {
        modifier(PlusActionSheet(pending: pending))
    }
}

private struct PlusActionSheet: ViewModifier {
    @Binding var pending: PendingPlusAction?
    @State private var shown: PendingPlusAction?

    func body(content: Content) -> some View {
        content.sheet(item: $pending, onDismiss: {
            let action = shown
            shown = nil
            action?.finish()
        }) { action in
            PlusView(store: action.store, feature: action.feature, inSheet: true).onAppear { shown = action }
        }
    }
}
