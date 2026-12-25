import SwiftUI

/// A full list with a search box on top, for picking a make or model.
/// Someone whose car isn't listed can use the name they typed.
struct SearchPickerSheet: View {
    let title: String
    /// Read on every update, so a list that's still loading fills in while the sheet is open.
    let options: () -> [String]
    let isLoading: () -> Bool
    let selected: String
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        let results = CarNameSearch.matches(for: search, in: options())
        VStack(spacing: 0) {
            header
            searchBox
            Divider().background(Color.agBorder)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if isLoading() {
                        ProgressView().padding(.vertical, 16)
                    }
                    ForEach(results, id: \.self) { option in
                        row(option, isSelected: option == selected) { choose(option) }
                    }
                    if let typed = unlistedName {
                        row("Use “\(typed)”", isSelected: false) { choose(typed) }
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Color.agBackground)
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack {
            Text(title)
                .font(.quicksand(.semibold, size: 18))
                .foregroundStyle(Color.agForeground)
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.agMutedForeground)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 8)
    }

    private var searchBox: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundStyle(Color.agMutedForeground)
                .accessibilityHidden(true)
            TextField("Search or type your own", text: $search)
                .font(.quicksand(.regular, size: 14))
                .foregroundStyle(Color.agForeground)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($searchFocused)
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.agMutedForeground)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(Color.agCard)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.agBorder, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { searchFocused = true }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    private func row(_ text: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                HStack {
                    Text(text)
                        .font(.quicksand(isSelected ? .semibold : .regular, size: 16))
                        .foregroundStyle(Color.agForeground)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.agPrimary)
                    }
                }
                .frame(minHeight: 48)
                Rectangle().fill(Color.theme.hairline).frame(height: 1)
            }
            .padding(.horizontal, 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// What was typed, unless the list already has it.
    private var unlistedName: String? {
        let typed = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty || CarNameSearch.listed(typed, in: options()) != nil ? nil : typed
    }

    private func choose(_ value: String) {
        onSelect(value)
        dismiss()
    }
}

/// Matches typed car names to a list, ignoring capitals, spaces and dashes ("f150" finds "F-150").
enum CarNameSearch {
    private static let nicknames = ["chevy": "chevrolet", "vw": "volkswagen", "benz": "mercedesbenz"]

    private static func key(_ text: String) -> String {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
        return nicknames[plain] ?? plain
    }

    /// Names that start with the text come first, then names that contain it. Everything if it's empty.
    static func matches(for text: String, in options: [String]) -> [String] {
        let wanted = key(text)
        guard !wanted.isEmpty else { return options }
        return options.filter { key($0).hasPrefix(wanted) }
            + options.filter { !key($0).hasPrefix(wanted) && key($0).contains(wanted) }
    }

    /// The list's own spelling of a name, or nil if it isn't there.
    static func listed(_ text: String, in options: [String]) -> String? {
        options.first { key($0) == key(text) }
    }
}
