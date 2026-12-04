import SwiftUI

/// The game being played. Built for VoiceOver first:
/// - the status line at the top says whose turn it is and what's on the table,
/// - each thing you can do is one big button (kept dice say "selected"),
/// - a two-finger double tap (Magic Tap) reads the status again,
/// - the two-finger scrub (Escape) asks to leave the table,
/// - with a keyboard: 1 to 6 pick dice, R rolls, B banks, K keeps the best dice, S reads the status.
struct TableView: View {
    @StateObject var model: TableModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmLeave = false
    @State private var showLog = false
    @State private var showRules = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(model.status)
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityAddTraits(.updatesFrequently)

                    if model.game.isOver {
                        Button("Back to the game list") { leave() }
                            .buttonStyle(BigButtonStyle(prominent: true))
                    } else if model.actions.isEmpty {
                        Text(model.botIsPlaying ? "Other players are taking their turn." : "Waiting.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.actions) { action in
                            ActionButton(action: action) { model.tap($0) }
                        }
                    }

                    Divider()

                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            Button("Scores") { model.sayScores() }
                            Button("Describe table") { model.sayTable() }
                        }
                        HStack(spacing: 10) {
                            Button("Repeat") { model.repeatLast() }
                                .accessibilityHint("Says the last thing that happened again.")
                            Button("Game log") { showLog = true }
                        }
                        HStack(spacing: 10) {
                            Button("Rules") { showRules = true }
                            Button("Leave table") { confirmLeave = true }
                        }
                    }
                    .buttonStyle(BigButtonStyle(prominent: false))

                    // Keyboard shortcuts with no button of their own.
                    Button("Read status") { model.sayStatus() }
                        .keyboardShortcut("s", modifiers: [])
                        .frame(width: 0, height: 0)
                        .opacity(0)
                        .accessibilityHidden(true)
                }
                .padding()
            }
            .navigationTitle(model.info.title)
            .navigationBarTitleDisplayMode(.inline)
            .accessibilityAction(.magicTap) { model.sayStatus() }
            .accessibilityAction(.escape) { confirmLeave = true }
            .confirmationDialog("Leave this game?", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Leave", role: .destructive) { leave() }
                Button("Keep playing", role: .cancel) {}
            } message: {
                if model.info.canSave && !model.game.isOver {
                    Text("Your game is saved. Choose Continue saved game next time to pick up where you left off.")
                }
            }
            .sheet(isPresented: $showLog) { LogView(lines: model.log) }
            .sheet(isPresented: $showRules) { RulesView(info: model.info) }
            .onAppear {
                Music.shared.enter(.table, soundtrack: model.info.soundtrack)
                model.begin()
            }
        }
    }

    private func leave() {
        model.leave()
        Music.shared.enter(.menu)
        dismiss()
    }
}

/// One thing the player can do, as a large button.
private struct ActionButton: View {
    let action: GameAction
    let perform: (GameAction) -> Void

    private var isOn: Bool {
        if case .toggle(let on) = action.kind { return on }
        return false
    }

    var body: some View {
        Button { perform(action) } label: {
            HStack {
                Text(action.label)
                Spacer()
                if case .toggle = action.kind {
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(BigButtonStyle(prominent: action.kind == .button && action.isEnabled, selected: isOn))
        .disabled(!action.isEnabled)
        .accessibilityHint(action.hint ?? "")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityActions {
            ForEach(action.subactions) { sub in
                Button(sub.label) { perform(sub) }
            }
        }
        .modifier(Shortcut(id: action.id))
    }
}

/// Keyboard keys for the common actions.
private struct Shortcut: ViewModifier {
    let id: String
    @ViewBuilder
    func body(content: Content) -> some View {
        if let key = Self.key(for: id) {
            content.keyboardShortcut(key, modifiers: [])
        } else {
            content
        }
    }

    static func key(for id: String) -> KeyEquivalent? {
        switch id {
        case "roll", "reroll": return "r"
        case "bank": return "b"
        case "best": return "k"
        case "draw", "take": return "d"
        case "keep": return "p"
        case "playDrawn": return .return
        case "uno": return "u"
        case "random": return "r"
        case "back": return .delete
        case "start": return .return
        case "turn", "stand": return "t"
        case "hit": return "h"
        case "buy": return "b"
        case "end": return "e"
        case "manage": return "m"
        default:
            if id.hasPrefix("keep"), let i = Int(id.dropFirst(4)), (0...8).contains(i) {
                return KeyEquivalent(Character(String(i + 1)))
            }
            if id.hasPrefix("row:"), let r = Int(id.dropFirst(4)), (0...9).contains(r) {
                return KeyEquivalent(Array("abcdefghij")[r])
            }
            if id.hasPrefix("col:"), let c = Int(id.dropFirst(4)), (0...9).contains(c) {
                return KeyEquivalent(Character(String((c + 1) % 10)))
            }
            return nil
        }
    }
}

struct BigButtonStyle: ButtonStyle {
    var prominent: Bool
    var selected: Bool = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(prominent ? .bold : .regular))
            .frame(maxWidth: .infinity, minHeight: 56)
            .padding(.horizontal, 12)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(selected ? Color.green.opacity(0.45) : (prominent ? Color.accentColor : Color.white.opacity(0.12)))
            )
            .foregroundStyle(isEnabled ? Color.white : Color.white.opacity(0.4))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

struct LogView: View {
    let lines: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(Array(lines.enumerated().reversed()), id: \.offset) { _, line in
                Text(line)
            }
            .navigationTitle("Game log, newest first")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
