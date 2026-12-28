import HeliographCore
import SwiftUI

/**
 * The passphrase input. On the sending side it offers a generated one-time code
 * and shows how strong the passphrase is; a weak one is a warning, not a refusal.
 * On the receiving side it is a plain field that can be filled in before or
 * after scanning starts.
 *
 * Whatever was typed counts as one passphrase whatever its case and whatever
 * symbols it contains. The field never reveals its value unless asked, and
 * re-masks itself when the app leaves the foreground.
 */
struct PassphraseField: View {
    let title: String
    var hint = ""
    var placeholder = ""
    var showsGenerate = false
    var showsMeter = false
    var note: String?
    var error: String?
    var disabled = false
    var onCommit: () -> Void = {}
    var onChange: () -> Void = {}
    @Binding var text: String
    @Binding var revealed: Bool
    @FocusState private var focused: Bool
    @Environment(AppModel.self) private var app

    private var value: String { normalizePassphrase(text) }
    private var strength: PassphraseStrength { estimateStrength(text) }

    /// The one line under the field: the page's complaint, else the warning about the passphrase, else a note.
    private var message: (String, Bool)? {
        if let error { return (error, true) }
        if showsMeter, !value.isEmpty, !strength.acceptable, let issue = strength.issue {
            return (issueText(issue), false)
        }
        if !jsTrim(text).isEmpty, value.isEmpty {
            return (app.t("pass.symbolsOnly"), false)
        }
        if let note { return (note, false) }
        return nil
    }

    private func issueText(_ issue: PassphraseIssue) -> String {
        switch issue {
        case .symbolsOnly: app.t("pass.symbolsOnly")
        case .empty: app.t("pass.empty")
        case .short(let min): app.t("pass.issue.short", ["min": min])
        case .common: app.t("pass.issue.common")
        case .weak(let bits): app.t("pass.issue.weak", ["bits": bits])
        }
    }

    private func strengthLine() -> String {
        app.t("pass.strengthLine", ["label": app.t(strength.label), "bits": Int(strength.bits.rounded())])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                Text(hint).font(.caption).foregroundStyle(Theme.ink3).multilineTextAlignment(.trailing)
            }
            HStack(spacing: 8) {
                Group {
                    if revealed {
                        TextField(placeholder, text: $text).font(Theme.mono)
                    } else {
                        SecureField(placeholder, text: $text).font(Theme.mono)
                    }
                }
                .textContentType(.oneTimeCode)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .submitLabel(.done)
                .focused($focused)
                .disabled(disabled)
                .onSubmit(commit)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(error == nil ? Theme.line : Theme.danger, lineWidth: 1))

                Button {
                    revealed.toggle()
                    if !revealed { focused = true }
                } label: {
                    Image(systemName: revealed ? Icon.eyeSlash : Icon.eye)
                }
                .buttonStyle(.bordered)
                .disabled(disabled)
                .accessibilityLabel(app.t("pass.eye.aria"))

                if showsGenerate {
                    Button { text = generatePassphrase(); revealed = true; focused = true } label: {
                        Image(systemName: Icon.regenerate)
                    }
                    .buttonStyle(.bordered)
                    .disabled(disabled)
                    .accessibilityLabel(app.t("pass.generate.title"))
                }
            }

            if showsMeter, !value.isEmpty {
                StrengthMeter(score: strength.score, label: strengthLine())
            }
            if let message {
                Text(message.0)
                    .font(.caption)
                    .foregroundStyle(message.1 ? Theme.danger : (showsMeter && !value.isEmpty && !strength.acceptable ? Theme.warn : Theme.ink2))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: text) { _, _ in
            onChange()
        }
        .onChange(of: focused) { _, isFocused in
            // The value is committed when the field loses focus, so a receiver never acts on half a passphrase.
            if !isFocused { commit() }
        }
        .onDisappear { focused = false }
    }

    private func commit() {
        guard !disabled else { return }
        onCommit()
    }
}
