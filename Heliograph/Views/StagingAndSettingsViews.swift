import HeliographCore
import SwiftUI

/// The staging area: what has been received and can still be forwarded. Cards are kept
/// and refreshed in place, so a new arrival never resets a checksum the user is half-way through typing.
struct StagingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var wasPopulated = false

    var body: some View {
        // Reading the revision is what redraws the list when the area changes.
        let _ = app.stagingRevision
        let items = app.staging.list()
        return NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if items.isEmpty {
                        VStack(spacing: 10) {
                            ArtBadge(name: .emptyStaging, side: 72, art: 56, radius: 18, background: Theme.surfaceSunken)
                            Text(app.t("staging.empty")).font(.headline).foregroundStyle(Theme.ink)
                            Text(app.t("staging.emptyHint")).font(.footnote).foregroundStyle(Theme.ink3).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                    } else {
                        if !items.isEmpty {
                            Text(app.t(items.count == 1 ? "staging.count.one" : "staging.count", ["n": items.count, "bytes": formatBytes(app.staging.totalBytes())]))
                                .font(.caption)
                                .foregroundStyle(Theme.ink3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ForEach(items, id: \.id) { item in
                            ItemCardView(item: item)
                        }
                        Text(app.t("staging.foot"))
                            .font(.caption)
                            .foregroundStyle(Theme.ink3)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 8)
                    }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle(app.t("staging.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.t("act.close")) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) { app.requestClearStaging() } label: {
                        Text(app.t("staging.clearAll"))
                    }
                    .disabled(items.isEmpty)
                }
            }
            .onChange(of: app.stagingRevision) { _, _ in
                // Clearing everything closes the area, as it does on the page.
                if wasPopulated, app.staging.count() == 0 { dismiss() }
                wasPopulated = app.staging.count() > 0
            }
            .onAppear { wasPopulated = app.staging.count() > 0 }
        }
    }
}

/// Settings for this launch only. Nothing here is persisted.
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var app = app
        NavigationStack {
            Form {
                Section {
                    Picker(app.t("settings.autowipe.title"), selection: $app.settings.autoWipe) {
                        ForEach(AutoWipeOption.allCases, id: \.rawValue) { Text(app.t("opt.autowipe.\($0.rawValue)")).tag($0) }
                    }
                    Toggle(isOn: $app.settings.maskOnLeave) { Text(app.t("settings.mask.title")) }
                    Toggle(isOn: $app.settings.sound) { Text(app.t("settings.sound.title")) }
                    Toggle(isOn: $app.settings.checkTexts) { Text(app.t("settings.checkTexts.title")) }
                } header: {
                    Text(app.t("settings.autowipe.title"))
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(app.t("settings.autowipe.desc"))
                        Text(app.t("settings.mask.desc"))
                        Text(app.t("settings.sound.desc"))
                        Text(app.t("settings.checkTexts.desc"))
                    }
                }

                Section {
                    Picker(app.t("settings.size.title"), selection: $app.settings.qrSize) {
                        ForEach(SIZE_PRESETS, id: \.id) { Text(app.t("opt.size.\($0.id)")).tag($0.id) }
                    }
                    Picker(app.t("settings.ecc.title"), selection: $app.settings.ecc) {
                        ForEach(ECCLevel.allCases, id: \.self) { Text(app.t("opt.ecc.\($0.rawValue)")).tag($0) }
                    }
                    Picker(app.t("word.protection"), selection: $app.settings.protection) {
                        Text(app.t("opt.protection.none")).tag(Protection.none)
                        Text(app.t("opt.protection.passphrase")).tag(Protection.passphrase)
                    }
                    Picker(app.t("settings.interval.title"), selection: $app.settings.interval) {
                        ForEach(IntervalOption.allCases, id: \.rawValue) { Text(app.t("opt.interval.\($0.rawValue)")).tag($0) }
                    }
                } header: {
                    Text(app.t("send.options"))
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(app.t("settings.size.desc"))
                        Text(app.t("settings.ecc.desc"))
                        Text(app.t("settings.protection.desc"))
                        Text(app.t("settings.interval.desc"))
                    }
                }

                Section {
                    Picker(app.t("settings.language.title"), selection: $app.settings.language) {
                        Text(app.t("settings.language.system")).tag(LanguageOption.system)
                        Text(app.t("settings.language.zh")).tag(LanguageOption.zh)
                        Text(app.t("settings.language.en")).tag(LanguageOption.en)
                    }
                } footer: {
                    Text(app.t("settings.language.desc"))
                }

                Section {
                    Text(app.t("settings.note")).font(.footnote).foregroundStyle(Theme.ink2)
                }

                Section(app.t("app.about.title")) {
                    Text(app.t("app.about.text")).font(.footnote).foregroundStyle(Theme.ink2)
                    HStack {
                        Text(app.t("app.protocolVersion")).foregroundStyle(Theme.ink2)
                        Spacer()
                        Text("v\(PROTOCOL_VERSION) · KDF 0\(KdfId.current.rawValue)").font(Theme.monoSmall)
                    }
                    .font(.footnote)
                    Button {
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(250))
                            app.openOnboarding()
                        }
                    } label: {
                        Label(app.t("onboarding.reopen"), systemImage: Icon.guide)
                            .font(.footnote.weight(.medium))
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(app.t("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(app.t("act.done")) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}
