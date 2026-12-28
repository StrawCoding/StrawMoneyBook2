import SwiftUI

/// A category or account icon in its tinted circle.
struct IconBadge: View {
    let icon: String?
    var size: CGFloat = 36
    @Environment(\.theme) private var theme

    var body: some View {
        CategoryIcon(icon: icon)
            .foregroundColor(theme.primary)
            .frame(width: size, height: size)
            .background(Circle().fill(theme.primary.opacity(0.14)))
            .accessibilityHidden(true)
    }
}

/// The choosing circle of a list; `done` marks what cannot be chosen again.
struct SelectMark: View {
    let on: Bool
    var done = false
    @Environment(\.theme) private var theme

    var body: some View {
        Image(systemName: done ? "checkmark.seal" : on ? "checkmark.circle.fill" : "circle")
            .foregroundColor(on && !done ? theme.primary : theme.muted)
    }
}

/// A name on the left and its value on the right.
struct InfoRow: View {
    let title: String
    let value: String
    var tone: KeyPath<Theme, Color>
    @Environment(\.theme) private var theme

    init(_ title: String, _ value: String, tone: KeyPath<Theme, Color> = \.text) {
        (self.title, self.value, self.tone) = (title, value, tone)
    }

    var body: some View {
        HStack {
            Text(title).foregroundColor(theme.muted)
            Spacer()
            Text(value).foregroundColor(theme[keyPath: tone]).monospacedDigit()
        }
    }
}

/// Anything with a title and an amount: the one layout for every such list.
struct EntryRow: View {
    var icon: String?
    let title: String
    var detail = ""
    /// Further lines under the detail.
    var notes: [String] = []
    var noteTone: KeyPath<Theme, Color> = \.muted
    let amount: String
    var tone: KeyPath<Theme, Color> = \.text
    /// Under the amount.
    var caption: String?
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            if let icon { IconBadge(icon: icon) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundColor(theme.text)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundColor(theme.muted).lineLimit(1) }
                ForEach(notes, id: \.self) { Text($0).font(.caption).foregroundColor(theme[keyPath: noteTone]) }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(amount).foregroundColor(theme[keyPath: tone]).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
                if let caption { Text(caption).font(.caption).foregroundColor(theme.muted).lineLimit(1) }
            }
            .layoutPriority(1)
        }
        .contentShape(Rectangle())
    }
}

/// A destructive button that asks before it acts.
struct ConfirmButton: View {
    let title: String
    let action: () -> Void
    @State private var asking = false

    init(_ title: String, action: @escaping () -> Void) {
        (self.title, self.action) = (title, action)
    }

    var body: some View {
        Button(title, role: .destructive) { asking = true }
            .confirmationDialog(T("確定嗎？"), isPresented: $asking, titleVisibility: .visible) {
                Button(title, role: .destructive, action: action)
            }
    }
}
