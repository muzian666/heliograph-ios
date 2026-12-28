import HeliographCore
import SwiftUI
import UniformTypeIdentifiers

/// Compose a transfer, or forward one from the staging area.
struct SendView: View {
    let forwardId: String?
    @Environment(AppModel.self) private var app
    @State private var model: SendModel?
    @State private var showFileImporter = false
    @State private var optionsExpanded = false
    @FocusState private var textFocused: Bool

    private var isRelay: Bool { forwardId != nil }

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.background)
        .navigationTitle(app.t(isRelay ? "send.title.relay" : "send.title"))
        .navigationBarTitleDisplayMode(.inline)
        .appToolbar()
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { await model?.pickFile(url) }
            }
        }
        .onAppear {
            if model == nil { model = SendModel(app: app, relayId: forwardId) }
        }
        .onDisappear {
            model?.unmount()
            model = nil
        }
    }

    private func content(_ model: SendModel) -> some View {
        @Bindable var model = model
        @Bindable var app = app
        return ScrollView {
            VStack(spacing: 14) {
                StatusBar(compact: true)

                Card {
                    if let item = model.relayItem {
                        relayCard(item)
                    } else {
                        Picker(app.t("seg.aria"), selection: Binding(
                            get: { model.mode }, set: { model.setMode($0) }
                        )) {
                            Text(app.t("seg.text")).tag(SendModel.Mode.text)
                            Text(app.t("seg.file")).tag(SendModel.Mode.file)
                        }
                        .pickerStyle(.segmented)
                        .disabled(model.preparing || model.reading)
                        sourcePanel(model)
                        sourceIssue(model)
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(app.t("word.protection")).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Picker(app.t("word.protection"), selection: Binding(
                            get: { model.protection }, set: { model.setProtection($0) }
                        )) {
                            Text(app.t("opt.protection.none")).tag(Protection.none)
                            Text(app.t("opt.protection.passphrase")).tag(Protection.passphrase)
                        }
                        .pickerStyle(.segmented)
                        .disabled(model.preparing)
                    }
                    if model.protection == .none {
                        Callout(kind: .warn, text: app.t("send.unencryptedWarning"))
                    } else {
                        PassphraseField(
                            title: app.t("pass.label"),
                            hint: app.t("pass.hint.generate"),
                            placeholder: app.t("pass.placeholder.generate"),
                            showsGenerate: true,
                            showsMeter: true,
                            note: nil,
                            error: nil,
                            disabled: model.preparing,
                            onCommit: {},
                            onChange: { model.refresh() },
                            text: $model.passphraseText,
                            revealed: $model.passphraseRevealed
                        )
                    }
                    DisclosureGroup(isExpanded: $optionsExpanded) {
                        VStack(spacing: 10) {
                            optionPicker(app.t("opt.size.label"), selection: $app.settings.qrSize) {
                                ForEach(SIZE_PRESETS, id: \.id) { Text(app.t("opt.size.\($0.id)")).tag($0.id) }
                            }
                            optionPicker(app.t("opt.ecc.label"), selection: $app.settings.ecc) {
                                ForEach(ECCLevel.allCases, id: \.self) { Text(app.t("opt.ecc.\($0.rawValue)")).tag($0) }
                            }
                            optionPicker(app.t("opt.interval.label"), selection: $app.settings.interval) {
                                ForEach(IntervalOption.allCases, id: \.self) { Text(app.t("opt.interval.\($0.rawValue)")).tag($0) }
                            }
                        }
                        .padding(.top, 8)
                    } label: {
                        Text(app.t("send.options")).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    }
                    .disabled(model.preparing)

                    if let summary = model.summary {
                        summaryTable(summary, protection: model.protection)
                    }
                    Button {
                        textFocused = false
                        model.start()
                    } label: {
                        Label(
                            model.preparing
                                ? app.t(model.protection == .passphrase ? "send.preparing.encrypted" : "send.preparing.plain")
                                : app.t("send.start"),
                            systemImage: model.preparing ? Icon.key : Icon.send
                        )
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .foregroundStyle(Theme.onAccent)
                    .disabled(!model.canStart)
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            // A short text does not scroll the page, so the keyboard needs a key of its own to go away.
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(app.t("act.done")) { textFocused = false }
                    .fontWeight(.semibold)
            }
        }
    }

    private func relayCard(_ item: StagedItem) -> some View {
        HStack(spacing: 12) {
            ArtBadge(name: item.kind == .file ? .itemFile : .itemText, side: 42, art: 24, radius: 11)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.kind == .file ? (item.name.isEmpty ? app.t("kind.unnamed") : item.name) : app.t("kind.text"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                Text(app.t("send.relayMeta", ["size": formatBytes(item.size)]))
                    .font(.caption)
                    .foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func sourcePanel(_ model: SendModel) -> some View {
        @Bindable var model = model
        let bytes = StrictUTF8.byteLength(model.text)
        switch model.mode {
        case .text:
            ZStack(alignment: .topLeading) {
                TextEditor(text: $model.text)
                    .font(Theme.mono)
                    // It scrolls inside past this height, so that a long text does not push the form away.
                    .frame(minHeight: 140, maxHeight: 280)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .focused($textFocused)
                    .disabled(model.preparing)
                if model.text.isEmpty {
                    Text(app.t("send.placeholder"))
                        .font(Theme.mono)
                        .foregroundStyle(Theme.ink3)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 14)
                        .allowsHitTesting(false)
                }
            }
            .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            HStack {
                Button {
                    if let pasted = UIPasteboard.general.string { model.text = pasted }
                } label: {
                    Label(app.t("app.paste"), systemImage: Icon.paste)
                }
                .buttonStyle(.bordered).controlSize(.small)
                Spacer()
                Text(model.text.isEmpty ? "" : formatBytes(bytes)).font(.caption).foregroundStyle(Theme.ink3)
            }
        case .file:
            if let picked = model.picked {
                HStack(spacing: 12) {
                    ArtBadge(name: .itemFile, side: 42, art: 24, radius: 11)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(picked.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(3)
                        Text(app.t("send.file.summaryMeta", ["size": formatBytes(picked.bytes.count)]))
                            .font(.caption).foregroundStyle(Theme.ink2)
                        Button(app.t("send.file.change")) { showFileImporter = true }
                            .buttonStyle(.bordered).controlSize(.small)
                            .disabled(model.preparing || model.reading)
                    }
                }
            } else {
                Button { showFileImporter = true } label: {
                    VStack(spacing: 8) {
                        ArtBadge(name: .dropzoneFile, side: 64, art: 48, radius: 16, background: Theme.surface)
                        Text(model.reading ? app.t("app.reading") : app.t("send.dropzone.title"))
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(app.t("send.dropzone.hint", ["max": formatBytes(MAX_PLAINTEXT_BYTES)]))
                            .font(.caption).foregroundStyle(Theme.ink3).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                            .fill(Theme.surfaceSunken)
                            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [6])).foregroundStyle(Theme.lineStrong))
                    )
                }
                .buttonStyle(.plain)
                .disabled(model.reading || model.preparing)
            }
        }
    }

    /// Why the content cannot be sent, in words; a file that cannot be read says so here too.
    @ViewBuilder
    private func sourceIssue(_ model: SendModel) -> some View {
        if let issue = model.issue {
            Text(issue).font(.caption).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func optionPicker<Selection: Hashable, Options: View>(_ title: String, selection: Binding<Selection>, @ViewBuilder options: () -> Options) -> some View {
        HStack {
            Text(title).font(.footnote).foregroundStyle(Theme.ink2)
            Spacer(minLength: 8)
            Picker(title, selection: selection) { options() }
                .pickerStyle(.menu)
                .labelsHidden()
                .onChange(of: selection.wrappedValue) { model?.refresh() }
        }
    }

    private func summaryTable(_ summary: SendModel.Summary, protection: Protection) -> some View {
        VStack(spacing: 6) {
            row(app.t("word.protection"), app.t(protection == .passphrase ? "opt.protection.passphrase" : "opt.protection.none"))
            row(app.t("send.summary.frames"), String(summary.frames))
            row(app.t("send.summary.chunkTerm"), app.t("send.summary.chunk", ["n": summary.chunk]))
            row(app.t("send.summary.qr"), app.t("send.summary.qrValue", ["modules": summary.modules, "ecc": summary.ecc.rawValue]))
            row(app.t("send.summary.round"), summary.round)
        }
        .padding(12)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    private func row(_ term: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(term).font(.footnote).foregroundStyle(Theme.ink2)
            Spacer(minLength: 12)
            Text(detail).font(Theme.monoSmall).foregroundStyle(Theme.ink).multilineTextAlignment(.trailing)
        }
    }
}
