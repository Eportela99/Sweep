//    _____
//   / ___/      _____  ___  ____
//   \__ \ | /| / / _ \/ _ \/ __ \
//  ___/ / |/ |/ /  __/  __/ /_/ /
// /____/|__/|__/\___/\___/ .___/
//                       /_/
// ──────────────────────────────────────
// Developed by Enrique P.F  ·  Sweep
// Finds and removes the files deleted apps leave behind.
// https://github.com/Eportela99/Sweep
//
// The look of the app in one place: colors, glass panels, cards and other small pieces used by more than one page.
// To change a color or the shape of the cards, change it here and every page follows.

import SwiftUI
import SweepCore

// MARK: - Colors

extension Color {
    /// The teal of the app icon: darker on light backgrounds so text and buttons stay readable.
    static let brand = Color(light: 0x0B7285, dark: 0x3BC4D6)
    /// Behind white text, so it stays dark in both appearances.
    static let brandFill = Color(light: 0x0B7285, dark: 0x0E7F95)
    static let caution = Color(light: 0xA85400, dark: 0xFFB054)

    private static let tiles: [Color] = [0x1792A4, 0x2F74D0, 0x6A62D0, 0xA355B3, 0xCB4F78, 0x37875D, 0x66768A].map { Color(light: $0, dark: $0) }
    /// Gives each app in a list its own color, shared by its tile and its part of the size bar.
    static func tile(_ index: Int) -> Color { tiles[index % tiles.count] }

    // Builds a color from two web-style numbers (0xRRGGBB) and picks one to match light or dark mode.
    private init(light: Int, dark: Int) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
}

// MARK: - Surfaces and buttons

extension View {
    /// A panel that floats above content: Liquid Glass where macOS has it, frosted material before that.
    @ViewBuilder
    func floatingPanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        // #available asks which macOS is running, so one app can use new features and still work on older
        // versions.
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.1)))
                .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
        }
    }

    /// The one main action on a screen.
    @ViewBuilder
    func mainButton() -> some View {
        if #available(macOS 26, *) {
            buttonStyle(.glassProminent).tint(.brandFill)
        } else {
            buttonStyle(.borderedProminent).tint(.brandFill)
        }
    }

    /// A quiet surface for content. Glass is kept for things that float.
    func card() -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return background(.primary.opacity(0.035), in: shape)
            .overlay(shape.strokeBorder(.primary.opacity(0.08)))
            .clipShape(shape)
    }

    /// Keeps lines readable in a wide window.
    func pageWidth() -> some View {
        frame(maxWidth: 820).padding(.horizontal, 24).frame(maxWidth: .infinity)
    }
}

// MARK: - Icons and labels

/// The first letter of an app that is no longer here to lend its icon.
struct Monogram: View {
    let name: String
    let color: Color
    var size: CGFloat = 36

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(color.gradient)
            .frame(width: size, height: size)
            .overlay {
                Text(name.prefix(1).uppercased())
                    .font(.system(size: size * 0.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}

/// The real icon of an installed app, asked from macOS.
struct AppIcon: View {
    let path: String
    let size: CGFloat

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: path))
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A small rounded label, such as "Check this".
struct Pill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.13), in: Capsule())
    }
}

// MARK: - Notes and messages

/// Points out files that can't be replaced once they are gone.
struct PersonalNote: View {
    private let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.caution)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Warns that macOS will ask for a password.
struct PasswordNote: View {
    var body: some View {
        Label("macOS will ask for an administrator password. Sweep never sees it.", systemImage: "lock.fill")
    }
}

/// Turns a card's details on and off.
struct Chevron: View {
    let isOpen: Bool

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.callout.weight(.semibold))
            .foregroundStyle(.secondary)
            .rotationEffect(.degrees(isOpen ? 90 : 0))
            .accessibilityHidden(true)
    }
}

/// Shows the model's messages. Only the front-most view should use it.
struct NoticeAlert: ViewModifier {
    @EnvironmentObject private var model: ScanModel

    func body(content: Content) -> some View {
        content.alert(
            model.notice?.title ?? "",
            isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } }),
            presenting: model.notice
        ) { notice in
            Button("OK") {}
            if let id = notice.undo { Button("Undo") { model.undo(id) } }
        } message: { Text($0.text) }
    }
}

// MARK: - Text helpers

/// Turns bytes into text such as "3.4 MB". The space can't break, so a size never splits over two lines.
func sizeText(_ bytes: Int64) -> String {
    bytes == 0 ? "Empty" : ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        .replacingOccurrences(of: " ", with: "\u{00A0}")
}

/// The size of several files, saying so when part of it is hidden.
func totalText(_ items: [LeftoverItem]) -> String {
    let total = items.reduce(Int64(0)) { $0 + ($1.size ?? 0) }
    guard items.contains(where: { $0.size == nil }) else { return sizeText(total) }
    return total == 0 ? "hidden size" : "at least \(sizeText(total))"
}

/// "1 item" or "5 items".
func itemCountText(_ count: Int) -> String { count == 1 ? "1 item" : "\(count) items" }
