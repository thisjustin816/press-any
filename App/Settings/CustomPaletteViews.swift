import EmulatorApplication
import EmulatorDomain
import SwiftUI
import UIKit

/// The Screen Colors section that leads to every Game Boy Color combination, by its number or a game.
struct BootPaletteSection: View {
    @Binding var selection: ScreenPaletteChoice?

    var body: some View {
        Section {
            NavigationLink {
                BootPaletteList(selection: $selection)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("All Game Boy Color Palettes")
                    if case .boot(let palette)? = selection {
                        Text(palette.displayName).font(.subheadline).foregroundStyle(Color.secondary)
                    }
                }
            }
        } footer: {
            Text("The colors a Game Boy Color gives each Game Boy game. Find one by the game’s name.")
        }
    }
}

/// The player's own palettes in Screen Colors.
struct CustomPaletteSection: View {
    @Binding var selection: ScreenPaletteChoice?
    /// What the game shows now, which a new palette starts from.
    let current: ScreenPalette
    let palettes: CustomPalettes
    /// Called after a palette is changed or deleted, so an open game using it follows.
    let onChange: () -> Void

    @State private var edited: EditedPalette?
    @State private var deleting: CustomPalette?
    @State private var errorMessage: String?

    private struct EditedPalette: Identifiable {
        let palette: CustomPalette
        let isNew: Bool
        var id: UUID { palette.id }
    }

    var body: some View {
        Section {
            ForEach(palettes.all) { palette in
                HStack(spacing: 12) {
                    PaletteRow(
                        title: palette.name, colors: palette.colors, isSelected: selection == .custom(palette.id)
                    ) {
                        selection = .custom(palette.id)
                    }
                    Button {
                        edited = EditedPalette(palette: palette, isNew: false)
                    } label: {
                        Image(systemName: "pencil")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Edit \(palette.name)")
                }
                .swipeActions {
                    SwipeDeleteButton { deleting = palette }
                }
            }
            Button("New Palette", systemImage: "plus", action: startNewPalette)
                .sheet(item: $edited) { edited in
                    CustomPaletteEditor(
                        palette: edited.palette,
                        isNew: edited.isNew,
                        save: { palette in
                            try palettes.save(palette)
                            if edited.isNew { selection = .custom(palette.id) } else { onChange() }
                        },
                        delete: { delete(edited.palette.id) }
                    )
                }
                .confirmsDeletion(of: $deleting) { delete($0.id) }
        } header: {
            Text("Your Palettes")
        } footer: {
            if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
        }
    }

    private func startNewPalette() {
        guard let palette = CustomPalette(name: "", colors: current.colors) else { return }
        edited = EditedPalette(palette: palette, isNew: true)
    }

    private func delete(_ id: UUID) {
        do {
            try palettes.delete(id: id)
            errorMessage = nil
            onChange()
        } catch {
            errorMessage = "Could not delete the palette: \(error.localizedDescription)"
        }
    }
}

/// Every Game Boy Color combination, by game and by number.
struct BootPaletteList: View {
    @Binding var selection: ScreenPaletteChoice?
    @State private var search = ""

    static func games(matching search: String) -> [BootPalette.Game] {
        let search = search.trimmingCharacters(in: .whitespaces)
        return search.isEmpty ? BootPalette.games : BootPalette.games.filter { $0.title.localizedStandardContains(search) }
    }

    /// A number finds that combination, and a title or button finds the ones it picks.
    static func palettes(matching search: String) -> [BootPalette] {
        let search = search.trimmingCharacters(in: .whitespaces)
        if search.isEmpty { return BootPalette.all }
        if let number = Int(search) { return BootPalette(number: number).map { [$0] } ?? [] }
        return BootPalette.all.filter { $0.detail.localizedStandardContains(search) }
    }

    var body: some View {
        let games = Self.games(matching: search), palettes = Self.palettes(matching: search)
        List {
            if !games.isEmpty {
                Section("Games") {
                    ForEach(games) { game in
                        row(game.palette, title: game.title, subtitle: game.palette.displayName)
                    }
                }
            }
            if !palettes.isEmpty {
                Section("Numbers") {
                    ForEach(palettes) { palette in
                        row(palette, title: palette.displayName, subtitle: palette.detail)
                    }
                }
            }
        }
        .overlay {
            if games.isEmpty, palettes.isEmpty { ContentUnavailableView.search(text: search) }
        }
        .searchable(text: $search, prompt: "Game or number")
        .navigationTitle("All Game Boy Color Palettes")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ palette: BootPalette, title: String, subtitle: String) -> some View {
        let choice = ScreenPaletteChoice(palette)
        return PaletteRow(
            title: title, subtitle: subtitle, colors: ScreenPalette.boot(palette).colors, isSelected: selection == choice
        ) {
            selection = choice
        }
    }
}

extension BootPalette {
    var displayName: String { "Number \(number)" }

    /// The buttons and games that pick it.
    var detail: String { ([buttons].compactMap { $0 } + games).joined(separator: ", ") }
}

private struct PaletteRow: View {
    let title: String
    var subtitle = ""
    let colors: [[UInt32]]
    let isSelected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Color.primary)
                    if !subtitle.isEmpty {
                        Text(subtitle).font(.subheadline).foregroundStyle(Color.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                Image(uiImage: DMGPalettePreview.thumbnail(for: colors))
                    .renderingMode(.original)
                    .resizable()
                    .interpolation(.none)
                    .frame(width: 48, height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.secondary.opacity(0.3)))
                    .accessibilityHidden(true)
                Image(systemName: "checkmark")
                    .foregroundStyle(Color.accentColor)
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Edits one custom palette over a small scene drawn with its colors.
struct CustomPaletteEditor: View {
    @State var palette: CustomPalette
    let isNew: Bool
    let save: (CustomPalette) throws -> Void
    let delete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var deleting: CustomPalette?
    @State private var errorMessage: String?

    private static let rows = ["Background", "Sprites 1", "Sprites 2"]
    private static let shades = ["Lightest", "Light", "Dark", "Darkest"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Image(uiImage: PaletteScene.image(colors: palette.colors))
                        .resizable()
                        .interpolation(.none)
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Preview of the palette")
                }
                .listRowInsets(EdgeInsets())
                Section {
                    TextField("Name", text: $palette.name, prompt: Text("Custom Palette"))
                }
                Section {
                    ForEach(Self.rows.indices, id: \.self) { row in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Self.rows[row]).accessibilityHidden(true)
                            HStack(spacing: 0) {
                                ForEach(Self.shades.indices, id: \.self) { shade in
                                    ColorPicker(
                                        "\(Self.rows[row]), \(Self.shades[shade])",
                                        selection: color(row: row, shade: shade), supportsOpacity: false
                                    )
                                    .labelsHidden()
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                }
                            }
                        }
                    }
                    Menu("Copy Colors From") {
                        ForEach(DMGPalette.selectableCases, id: \.self) { source in
                            Button(source.displayName) { copyColors(from: source) }
                        }
                    }
                } header: {
                    Text("Colors")
                } footer: {
                    Text("Four shades each, lightest first. Games choose which of the two sprite palettes each sprite uses.")
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }
                if !isNew {
                    Section {
                        Button("Delete Palette", role: .destructive) { deleting = palette }
                            .confirmsDeletion(of: $deleting) { _ in
                                delete()
                                dismiss()
                            }
                    }
                }
            }
            .navigationTitle(isNew ? "New Palette" : "Edit Palette")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: savePalette) }
            }
        }
    }

    private func color(row: Int, shade: Int) -> Binding<Color> {
        Binding(
            get: { Color(uiColor: UIColor(rgb888: palette.colors[row][shade])) },
            set: { palette.setColor(UIColor($0).rgb888, row: row, shade: shade) }
        )
    }

    private func copyColors(from source: DMGPalette) {
        for (row, shades) in source.previewColors.enumerated() {
            for (shade, rgb) in shades.enumerated() { palette.setColor(rgb, row: row, shade: shade) }
        }
    }

    private func savePalette() {
        do {
            try save(palette)
            dismiss()
        } catch {
            errorMessage = "Could not save the palette: \(error.localizedDescription)"
        }
    }
}

private extension View {
    /// Asks before deleting a palette, since games can be using it and nothing brings it back.
    func confirmsDeletion(of palette: Binding<CustomPalette?>, delete: @escaping (CustomPalette) -> Void) -> some View {
        alert(
            "Delete “\(palette.wrappedValue.map { $0.name.isEmpty ? "Custom Palette" : $0.name } ?? "")”?",
            isPresented: Binding(get: { palette.wrappedValue != nil }, set: { if !$0 { palette.wrappedValue = nil } }),
            presenting: palette.wrappedValue
        ) { palette in
            Button("Delete Palette", role: .destructive) { delete(palette) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Games that use it go back to their default colors. This can’t be undone.")
        }
    }
}

extension UIColor {
    convenience init(rgb888 rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1
        )
    }

    /// The nearest sRGB color, since the color picker also gives Display P3 ones.
    var rgb888: UInt32 {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: nil)
        func channel(_ value: CGFloat) -> UInt32 { UInt32((min(max(value, 0), 1) * 255).rounded()) }
        return channel(red) << 16 | channel(green) << 8 | channel(blue)
    }
}

/// A small Game Boy scene that uses every shade of the background and both sprite palettes.
enum PaletteScene {
    static func image(colors: [[UInt32]]) -> UIImage {
        let palette = colors.flatMap { $0 }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: pixels[0].count, height: pixels.count)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            for (y, row) in pixels.enumerated() {
                for (x, index) in row.enumerated() {
                    context.cgContext.setFillColor(UIColor(rgb888: palette[index]).cgColor)
                    context.cgContext.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
    }

    /// Each pixel's place in the twelve colors.
    static let pixels: [[Int]] = art.map { row in
        row.map { character in characters.firstIndex(of: character) ?? 0 }
    }

    /// Background shades are 0 to 3, the first sprite palette's a to d and the second's e to h.
    private static let characters = Array("0123abcdefgh")

    private static let art = [
        "0000000000000000000000000000000000000000",
        "0000000000000000000000000000001111000000",
        "0000001111000000000000000000111111110000",
        "0000111111110000000000000001111111111000",
        "0001111111111100000000000011111111111100",
        "0011111111111110000000000000000000000000",
        "0000000000000000000000000000000000000000",
        "0000000000000000000000000000000000000000",
        "0000000000000000000000000000000110000000",
        "0000000000000000000000000000011221100000",
        "0000000000dddddd000000000000112222110000",
        "000000000dbbbbbbd00000000001122222211000",
        "000000000dbaabaabd0000000011222222221100",
        "000000000dbdabdabd0000000112222222222110",
        "000000000dbbbbbbbd0000hhhh12222222222211",
        "0000000000dcccccd0000hfeefh2222222222221",
        "000000000dbccccbbd000hfhfhfh222222222222",
        "0000000000dcddccd0000hgffffh222222222222",
        "0000000000dd00dd00000hhghghh222222222222",
        "3333333333333333333333333333333333333333",
        "2212222122221222212222122221222212222122",
        "2222122222212222221222222122222212222221",
        "1222222122222212222221222222122222212222",
        "2221222222122222212222221222222122222212",
    ]
}
