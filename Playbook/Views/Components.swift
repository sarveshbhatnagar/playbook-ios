import PlaybookKit
import SwiftUI

/// Small uppercase monospaced label, like the web's sectionLabel.
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(Theme.mono(11, weight: .medium))
            .tracking(1.2)
            .foregroundStyle(Theme.dim)
    }
}

/// A panel card.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

/// One choice in a ChoiceRow.
struct Choice: Identifiable {
    let value: String
    let label: String
    let color: Color
    var id: String { value }
}

/// A row of toggle buttons where one (or none) is selected.
struct ChoiceRow: View {
    let choices: [Choice]
    @Binding var selection: String

    var body: some View {
        HStack(spacing: 8) {
            ForEach(choices) { c in
                let on = selection == c.value
                Button {
                    selection = on ? "" : c.value
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Text(c.label)
                        .font(Theme.mono(14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(on ? c.color : Theme.bg)
                        .foregroundStyle(on ? Theme.bg : Theme.muted)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(on ? c.color : Theme.border, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

extension ChoiceRow {
    static func grades(_ selection: Binding<String>, scale: [String] = Grades.process) -> ChoiceRow {
        ChoiceRow(choices: scale.map { Choice(value: $0, label: $0, color: Theme.grade($0)) }, selection: selection)
    }

    static func yesNo(_ selection: Binding<String>, yes: String = "✓ Yes", no: String = "✗ No") -> ChoiceRow {
        ChoiceRow(choices: [
            Choice(value: "yes", label: yes, color: Theme.green),
            Choice(value: "no", label: no, color: Theme.red),
        ], selection: selection)
    }
}

/// A small coloured tag.
struct Pill: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text.uppercased())
            .font(Theme.mono(10, weight: .semibold))
            .tracking(0.8)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .overlay(RoundedRectangle(cornerRadius: 2).stroke(color.opacity(0.6), lineWidth: 1))
    }
}

/// A grade letter in its colour.
struct GradeBadge: View {
    let grade: String
    var body: some View {
        Text(grade.isEmpty ? "—" : grade)
            .font(Theme.mono(15, weight: .bold))
            .frame(width: 30, height: 30)
            .foregroundStyle(grade.isEmpty ? Theme.dim : Theme.bg)
            .background(grade.isEmpty ? Theme.border : Theme.grade(grade))
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

/// A labelled multi-line text field on the dark theme.
struct LabeledField: View {
    let label: String
    var placeholder: String = ""
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var axis: Axis = .vertical

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(label)
            TextField(placeholder, text: $text, axis: axis)
                .keyboardType(keyboard)
                .font(Theme.serif(17))
                .padding(10)
                .background(Theme.bg)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.border, lineWidth: 1))
        }
    }
}

/// Shows save status in a toolbar.
struct SyncBadge: View {
    @Environment(LedgerStore.self) private var store

    var body: some View {
        switch store.syncState {
        case .saving:
            ProgressView().controlSize(.mini)
        case .offline:
            Image(systemName: "wifi.slash").foregroundStyle(Theme.orange)
                .accessibilityLabel("Offline, changes saved on this phone")
        case .failed:
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Theme.red)
                .accessibilityLabel("Last save failed")
        default:
            EmptyView()
        }
    }
}

/// Standard screen chrome: dark background, sync badge, pull to refresh.
struct Screen<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    @Environment(LedgerStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content }
                .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.bg)
        .navigationTitle(title)
        .toolbarBackground(Theme.bg, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { SyncBadge() }
            ToolbarItem(placement: .topBarTrailing) { CoachButton() }
        }
        .refreshable { await store.refresh() }
        .alert(
            "Not saved",
            isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.notice = nil } }),
            actions: { Button("OK") { store.notice = nil } },
            message: { Text(store.notice ?? "") }
        )
    }
}

extension View {
    /// The ticker style used on cards.
    func tickerStyle() -> some View {
        font(Theme.mono(17, weight: .semibold)).foregroundStyle(Theme.text)
    }
}
