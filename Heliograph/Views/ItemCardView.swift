import HeliographCore
import SwiftUI
import UniformTypeIdentifiers

/**
 * One received item: a text or a file, with the checksum check, copy or save,
 * forwarding to a new QR transfer, and deletion.
 *
 * A card is only a view of an item in the staging area. Every time it acts it
 * asks the area for the item as it is now: an item deleted or cleared elsewhere
 * has had its bytes zeroed, and a card must go with it rather than hand out
 * zeros. Nothing shows where a transfer came from, so a file stays out of sight
 * until the check code has been compared, and so does a text when a setting asks
 * for it. Otherwise a text can be shown at once, and the comparison is offered
 * all the same.
 */
struct ItemCardView: View {
    let item: StagedItem
    var showsForward = true
    @Environment(AppModel.self) private var app
    @State private var showVerify = false
    @State private var hashRevealed = false
    @State private var textRevealed = false
    @State private var exporting = false
    /// Made only when the person taps Save: a copy of the bytes on every redraw would be a copy per frame.
    @State private var exportDocument: ReceivedFileDocument?
    @State private var shareFile: ShareFile?
    @State private var maskOff: () -> Void = {}

    private var isFile: Bool { item.kind == .file }
    /// A file always waits for its check code; a text waits too when a setting asks for it.
    private var waits: Bool { isFile || app.settings.checkTexts }
    private var title: String {
        isFile ? (item.name.isEmpty ? app.t("kind.unnamed") : item.name) : app.t("kind.text")
    }

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 12) {
                ArtBadge(name: isFile ? .itemFile : .itemText, side: 42, art: 24, radius: 11)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        if !item.encrypted { Chip(text: app.t("item.chip.unencrypted"), kind: .warn) }
                        Chip(text: app.t(item.verified ? "item.chip.verified" : "item.chip.pending"), kind: item.verified ? .ok : .warn)
                    }
                    Text("\(formatBytes(item.size)) · \(app.t("item.receivedAt", ["time": clock(item.addedAt)]))")
                        .font(.caption)
                        .foregroundStyle(Theme.ink3)
                }
                Spacer(minLength: 0)
            }

            if waits {
                if item.verified {
                    fingerprintRow()
                } else if showVerify {
                    verifyForm
                } else {
                    Text(app.t(isFile ? "verify.hint.required" : "item.text.locked", ["n": CHECK_CODE_CHARS]))
                        .font(.footnote)
                        .foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                // A text that has not been compared is shown with that said beside it, and the
                // comparison offered. Its check code stays off this card until it is compared, as ever.
                if !item.verified {
                    if showVerify {
                        verifyForm
                    } else {
                        Text(app.t("item.text.unchecked"))
                            .font(.footnote)
                            .foregroundStyle(Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                secret
                if item.verified { fingerprintRow() }
            }

            FlowLayout(spacing: 8) {
                if !item.verified, waits { verifyToggle }
                if isFile, item.verified {
                    Button {
                        exportDocument = ReceivedFileDocument(data: Data(item.bytes))
                        exporting = true
                    } label: {
                        Label(app.t("item.download"), systemImage: Icon.save)
                    }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                        .foregroundStyle(Theme.onAccent)
                    Button { share() } label: { Label(app.t("app.share"), systemImage: Icon.share) }
                        .buttonStyle(.bordered)
                        .tint(Theme.accent)
                }
                if showsForward {
                    Button { app.forward(item.id) } label: { Label(app.t("item.forward"), systemImage: Icon.forward) }
                        .buttonStyle(.bordered)
                        .tint(Theme.accent)
                }
                if !item.verified, !waits { verifyToggle }
                ArmedButton(label: app.t("item.delete"), confirmLabel: app.t("item.deleteConfirm"), role: .destructive) {
                    app.staging.remove(item.id)
                }
                .font(.footnote)
            }
        }
        .fileExporter(
            isPresented: $exporting,
            document: exportDocument,
            contentType: .data,
            defaultFilename: item.name.isEmpty ? "received.bin" : item.name
        ) { result in
            switch result {
            case .success: app.toast(app.t("app.saveDone"), .ok)
            case .failure: app.toast(app.t("app.saveFailed"), .danger)
            }
        }
        .sheet(item: $shareFile) { file in
            ShareSheet(items: [file.url])
                .onDisappear {
                    TempFiles.clean()
                    shareFile = nil
                }
        }
        .onAppear {
            // Leaving the app hides the text again; the card goes with its item anyway.
            maskOff = app.addMask { textRevealed = false }
        }
        .onDisappear { maskOff() }
        .onChange(of: app.settings.checkTexts) { _, checkTexts in
            // A text already on the page that has not been compared folds away with the setting.
            if checkTexts, !item.verified {
                textRevealed = false
                showVerify = false
            }
        }
    }

    private func clock(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    private func share() {
        do {
            shareFile = ShareFile(url: try TempFiles.write(item.bytes, name: item.name.isEmpty ? "received.bin" : item.name))
        } catch {
            app.toast(app.t("app.saveFailed"), .danger)
        }
    }

    /// Opens or closes the comparison with the sending screen.
    private var verifyToggle: some View {
        Button {
            showVerify.toggle()
        } label: {
            Label(app.t(showVerify ? "item.verify.hide" : "item.verify"), systemImage: Icon.verify)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.accent)
        .foregroundStyle(Theme.onAccent)
    }

    private var verifyForm: some View {
        // A text that can be shown anyway is not said to be held back until the code matches.
        VerifyForm(fingerprint: item.fingerprint, legacy: item.legacyCheck, optional: !waits) {
            // The item may have been deleted while the comparison was open.
            guard app.staging.markVerified(item.id) != nil else { return }
            if app.settings.sound { app.sound.play(.success) }
            app.toast(app.t("item.toast.verified"), .ok)
        } onMismatch: {
            if app.settings.sound { app.sound.play(.error) }
        }
    }

    private func fingerprintRow() -> some View {
        let parts = fingerprintParts(item.fingerprint, CHECK_CODE_CHARS)
        let label = Text(app.t("word.fingerprint")).font(.subheadline).foregroundStyle(Theme.ink2)
        // The code is there to be compared character by character, so it is never squeezed or cut short:
        // the three go on one line when they fit at full size, and otherwise the button drops to its own.
        let code = Text("\(parts.head) ···· \(parts.tail)").font(Theme.monoSmall.weight(.bold)).foregroundStyle(Theme.ink)
        let toggle = Button(app.t(hashRevealed ? "act.collapse" : "stage.fullHash")) { hashRevealed.toggle() }
            .buttonStyle(.bordered).controlSize(.small)
        return VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    label
                    code
                    Spacer(minLength: 0)
                    toggle
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        label
                        code
                    }
                    toggle
                }
            }
            if hashRevealed {
                Text(formatHash(item.fingerprint))
                    .font(Theme.monoSmall)
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
            }
        }
    }

    /// A received text, masked by default: the plaintext is decoded only when the user asks to see it.
    /// It is shown once the item has been compared, or when its kind does not wait for that.
    private var secret: some View {
        let text = textRevealed ? item.text() : nil
        return VStack(alignment: .leading, spacing: 8) {
            if textRevealed {
                if let text {
                    Text(text)
                        .font(Theme.mono)
                        .foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                    Text(app.t("secret.chars", ["n": text.unicodeScalars.count]))
                        .font(.caption)
                        .foregroundStyle(Theme.ink3)
                } else {
                    Text(app.t("secret.invalid")).font(.footnote).foregroundStyle(Theme.danger)
                        .onAppear { app.toast(app.t("item.toast.notText"), .danger) }
                }
            } else {
                Text("••••••••••••••••")
                    .font(Theme.mono)
                    .foregroundStyle(Theme.ink3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                    .accessibilityLabel(app.t("act.show"))
            }
            HStack(spacing: 8) {
                Button(app.t(textRevealed ? "act.hide" : "act.show")) { textRevealed.toggle() }
                    .buttonStyle(.bordered)
                    .tint(Theme.accent)
                Button {
                    guard let text = item.text() else {
                        app.toast(app.t("item.toast.notText"), .danger)
                        return
                    }
                    let copied = Clipboard.copy(text)
                    app.toast(app.t(copied ? "item.toast.copied" : "item.toast.copyFailed"), copied ? .ok : .warn)
                } label: {
                    Label(app.t("secret.copy"), systemImage: Icon.copy)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .foregroundStyle(Theme.onAccent)
            }
        }
        .font(.footnote)
    }
}

/// Buttons laid side by side, as many as fit on a line, the rest on the next line.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let plan = arrange(subviews, width: proposal.width)
        return CGSize(width: proposal.width ?? plan.usedWidth, height: plan.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let plan = arrange(subviews, width: bounds.width)
        for (subview, origin) in zip(subviews, plan.origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), anchor: .topLeading, proposal: .unspecified)
        }
    }

    /// Where every subview goes: left to right until the width is used up, then on the next line.
    private func arrange(_ subviews: Subviews, width: CGFloat?) -> (origins: [CGPoint], usedWidth: CGFloat, height: CGFloat) {
        let limit = width ?? .infinity
        var origins: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + spacing + size.width > limit {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            } else if x > 0 {
                x += spacing
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width
            rowHeight = max(rowHeight, size.height)
            usedWidth = max(usedWidth, x)
        }
        return (origins, usedWidth, y + rowHeight)
    }
}

/// A file written out for the share sheet.
struct ShareFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// The file handed to the system's save dialog.
struct ReceivedFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// The system share sheet, for a file the person chose to save or hand to another app.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/**
 * The human checksum check. The user reads the check code on the sending screen
 * and types its first and last eight characters here. Until they match, this
 * component never shows the received code, so the comparison has to be made
 * against the other screen and not against this one. With `optional`, the content
 * can be shown anyway, so the words here do not claim it is held back.
 */
struct VerifyForm: View {
    let fingerprint: String
    let legacy: Bool
    var optional = false
    let onVerified: () -> Void
    let onMismatch: () -> Void

    private enum Outcome {
        case open, ok, mismatch
    }

    @State private var head = ""
    @State private var tail = ""
    @State private var outcome: Outcome = .open
    @FocusState private var focus: Part?
    @Environment(AppModel.self) private var app

    private enum Part { case head, tail }

    /// Ready to compare again unless it has already matched; a mismatch is not final.
    private var ready: Bool { head.count == CHECK_CODE_CHARS && tail.count == CHECK_CODE_CHARS && outcome != .ok }

    private var locked: Bool { outcome == .ok }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(app.t(legacy ? "verify.hint.legacy" : optional ? "verify.hint.optional" : "verify.hint.required", ["n": CHECK_CODE_CHARS]))
                .font(.footnote)
                .foregroundStyle(Theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                field(app.t("verify.first", ["n": CHECK_CODE_CHARS]), text: $head, part: .head)
                Text("····").foregroundStyle(Theme.ink3)
                field(app.t("verify.last", ["n": CHECK_CODE_CHARS]), text: $tail, part: .tail)
                Button(app.t("act.confirm")) { submit() }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .foregroundStyle(Theme.onAccent)
                    .disabled(!ready)
                    .hiddenWhen(locked)
            }
            switch outcome {
            case .ok:
                Label(app.t("verify.ok"), systemImage: Icon.checkCircle).font(.footnote).foregroundStyle(Theme.ok)
            case .mismatch:
                Text(app.t(optional ? "verify.mismatch.optional" : "verify.mismatch")).font(.footnote).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true)
            case .open:
                EmptyView()
            }
        }
    }

    private func field(_ title: String, text: Binding<String>, part: Part) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Theme.ink3)
            TextField("", text: text)
                .accessibilityLabel(title)
                .font(Theme.mono)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .focused($focus, equals: part)
                .disabled(locked)
                .onChange(of: text.wrappedValue) { _, newValue in
                    // Uppercase hex only, eight characters at most.
                    let cleaned = String(newValue.uppercased().filter { "0123456789ABCDEF".contains($0) }.prefix(CHECK_CODE_CHARS))
                    if cleaned != newValue { text.wrappedValue = cleaned }
                    if part == .head, cleaned.count == CHECK_CODE_CHARS { focus = .tail }
                }
                .onSubmit { if part == .head { focus = .tail } else { submit() } }
                .frame(minWidth: 90)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
    }

    private func submit() {
        guard ready else { return }
        let expected = fingerprintParts(fingerprint, CHECK_CODE_CHARS)
        if head == expected.head, tail == expected.tail {
            outcome = .ok
            focus = nil
            onVerified()
        } else {
            outcome = .mismatch
            head = ""
            tail = ""
            focus = .head
            onMismatch()
        }
    }
}

private extension View {
    @ViewBuilder
    func hiddenWhen(_ isHidden: Bool) -> some View {
        if isHidden { self.hidden() } else { self }
    }
}
