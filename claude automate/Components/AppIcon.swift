import SwiftUI

/// Maps Apple symbol names to the app's own line icons (Assets › Sunday Icons).
/// Names not listed here have no match in that set (car parts, warning lights,
/// the Apple logo) and keep using Apple's symbol.
enum AppIcon {
    static func asset(for symbol: String) -> String? {
        let base = symbol.hasSuffix(".fill") ? String(symbol.dropLast(5)) : symbol
        return assets[base].map { "icon-\($0)" }
    }

    /// VoiceOver names for icons that carry meaning on their own. Apple's symbols
    /// have these built in; the rest of ours sit beside text and stay silent.
    static func spokenName(for symbol: String) -> String? {
        switch symbol.replacingOccurrences(of: ".fill", with: "") {
        case "checkmark", "checkmark.circle", "checkmark.seal": "Checkmark"
        case "xmark", "xmark.circle", "xmark.octagon": "Close"
        case "exclamationmark.circle", "exclamationmark.octagon", "exclamationmark.triangle": "Warning"
        case "info.circle": "Info"
        default: nil
        }
    }

    private static let assets: [String: String] = [
        // Navigation and actions
        "arrow.counterclockwise": "rotate-left",
        "arrow.right": "arrow-right",
        "arrow.right.circle": "sign-in",
        "arrow.triangle.2.circlepath": "cycle-arrows",
        "arrow.up.left.and.arrow.down.right": "expand",
        "checkmark": "check",
        "chevron.down": "chevron-down",
        "chevron.left": "chevron-left",
        "chevron.right": "chevron-right",
        "chevron.up": "chevron-up",
        "ellipsis.circle": "more",
        "link": "link",
        "magnifyingglass": "search",
        "minus.circle": "minus-circle",
        "pause": "pause",
        "pencil": "pencil",
        "play": "play",
        "plus": "add",
        "plus.circle": "add",
        "square.and.arrow.up": "share-nodes",
        "trash": "trash",
        "xmark": "close",
        "xmark.circle": "close-circle",
        // Status
        "checkmark.circle": "check-circle",
        "checkmark.seal": "check-circle",
        "exclamationmark.circle": "warning",
        "exclamationmark.octagon": "warning",
        "exclamationmark.triangle": "warning",
        "info.circle": "info",
        "questionmark.circle": "help",
        "xmark.octagon": "close-circle",
        // Things
        "bell": "bell",
        "book": "open-book",
        "book.pages": "open-book",
        "calendar": "calendar",
        "calendar.badge.clock": "calendar-clock",
        "camera": "camera",
        "clock": "clock",
        "cross.case": "first-aid",
        "doc.richtext": "document",
        "doc.text": "text-file",
        "doc.text.magnifyingglass": "document-search",
        "ear": "ear",
        "eye": "eye",
        "eye.slash": "eye-off",
        "gearshape": "settings",
        "hammer": "mallet",
        "house": "home",
        "lightbulb": "light-bulb",
        "message": "text-bubble",
        "moon.zzz": "moon",
        "person": "person",
        "sun.max": "sun",
        "text.bubble": "text-bubble",
        "timer": "timer",
        "wind": "wind",
        // Car, where the set has a match
        "battery.100percent": "full-battery",
        "bolt": "lightning",
        "car": "car-key",
        "car.side": "car-key",
        "gauge.with.needle": "gauge",
        "key": "key",
        "speedometer": "gauge",
        "thermometer": "thermometer-box",
        "wrench.and.screwdriver": "crossed-tools",
    ]
}

extension Image {
    /// The app's own icon for an Apple symbol name, or Apple's when there is none.
    /// Both scale with the font. Dashboard warning lights use `systemName` directly
    /// so they always match what the driver sees.
    init(icon symbol: String) {
        if let asset = AppIcon.asset(for: symbol) {
            if let spoken = AppIcon.spokenName(for: symbol) {
                self.init(asset, label: Text(spoken))
            } else {
                self.init(decorative: asset)
            }
        } else {
            self.init(systemName: symbol)
        }
    }
}

extension Label where Title == Text, Icon == Image {
    init(_ title: String, icon symbol: String) {
        self.init { Text(title) } icon: { Image(icon: symbol) }
    }
}

extension Button where Label == SwiftUI.Label<Text, Image> {
    init(_ title: String, icon symbol: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) { SwiftUI.Label(title, icon: symbol) }
    }
}
