import SwiftUI

/// Tells people without Plus that its price is going up. It sits above the library's Games until
/// it's closed or its Plus screen is opened, then never shows again.
enum PlusPriceNotice {
    static let closedKey = "plus.closedPriceNotice"

    static let title = "Plus Price Going Up"
    /// Names no amount: the App Store sets a price for each country.
    static var message: String {
        "\(PlusProduct.name) will cost more when version 2.0 comes out. The price stays the same until then."
    }

    /// An unanswered ownership question hides it, so an owner never sees it while the App Store is
    /// being asked. A library without Games is left to its import buttons.
    static func shows(closed: Bool, ownership: PlusOwnership, hasGames: Bool, isAutomated: Bool) -> Bool {
        !closed && !isAutomated && hasGames && ownership.isResolved && !ownership.isOwned
    }
}

struct PlusPriceNoticeView: View {
    let hasGames: Bool
    @ObservedObject var plus: PlusStore

    @AppStorage(PlusPriceNotice.closedKey) private var isClosed = false
    @State private var showsPlus = false

    private static let isAutomated = AutomatedRun.isActive() && !ScreenshotScene.showsPriceNotice

    var body: some View {
        // The sheet belongs to the stack, which stays when opening Plus closes the notice.
        VStack(spacing: 0) {
            if PlusPriceNotice.shows(
                closed: isClosed, ownership: plus.ownership, hasGames: hasGames, isAutomated: Self.isAutomated
            ) {
                notice
            }
        }
        .plusSheet(isPresented: $showsPlus, store: plus)
    }

    private var notice: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(PlusPriceNotice.title)
                        .font(.headline)
                    Text(PlusPriceNotice.message)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("library.priceNotice")
                Button {
                    showsPlus = true
                    isClosed = true
                } label: {
                    Text("See \(PlusProduct.name)")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("library.priceNotice.seePlus")
            }
            .padding(.top, 12)
            Spacer(minLength: 8)
            Button { isClosed = true } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    // A hierarchical style would take the button's tint.
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close")
            .accessibilityIdentifier("library.priceNotice.close")
        }
        .buttonStyle(.borderless)
        .padding(.leading, 16)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
        // It's pinned above the Games, so it stops growing before it fills the screen.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}
