import HeliographCore
import SwiftUI
import UIKit

/**
 * The sending stage: a dark screen with one bright code, the check code to compare,
 * and the controls to pause, to end, and to change the QR settings while it runs.
 * The screen stays on and at full brightness for as long as the stage is up.
 */
struct SendStageView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.displayScale) private var displayScale
    @State private var previousBrightness: CGFloat?

    var body: some View {
        ZStack {
            Theme.stage.ignoresSafeArea()
            if let stage = app.stage {
                content(stage)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            let screen = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.screen
            previousBrightness = screen?.brightness
            screen?.brightness = 1
            app.stage?.start()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            if let previousBrightness {
                UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.screen.brightness = previousBrightness
            }
        }
    }

    private func content(_ stage: SendStageModel) -> some View {
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.t("stage.sending"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.stageInk2)
                    Text(stage.title)
                        .font(.headline)
                        .foregroundStyle(Theme.stageInk)
                        .lineLimit(2)
                }
                Spacer()
                Text(stage.counterText)
                    .font(Theme.monoSmall)
                    .foregroundStyle(Theme.stageInk2)
                    .multilineTextAlignment(.trailing)
            }

            // The code takes what is left of the screen: every module on whole device pixels.
            GeometryReader { geometry in
                let side = min(geometry.size.width, geometry.size.height)
                ZStack {
                    Color.white
                    if let image = stage.image {
                        Image(decorative: image, scale: displayScale)
                            .interpolation(.none)
                    }
                }
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .frame(width: geometry.size.width, height: geometry.size.height)
                .onChange(of: geometry.size, initial: true) { _, size in
                    let usable = min(size.width, size.height)
                    stage.fit(availableDevicePixels: usable * displayScale)
                }
            }
            .frame(maxHeight: .infinity)

            ScrollView {
                VStack(spacing: 10) {
                    if stage.tooDense, stage.image != nil {
                        Text(app.t("stage.densityWarning"))
                            .font(.caption)
                            .foregroundStyle(Theme.stageWarn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if stage.paused {
                        Text(app.t("stage.paused")).font(.headline).foregroundStyle(Theme.stageWarn)
                    }

                    // The check code: its label and the full-code toggle on one line, the code in large type.
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(app.t(stage.session.kind == .file ? "stage.check.file" : (stage.encrypted ? "stage.check.encrypted" : "stage.check.plain")))
                                .font(.caption)
                                .foregroundStyle(Theme.stageInk2)
                            Spacer()
                            Button(stage.hashRevealed ? app.t("stage.hideHash") : app.t("stage.fullHash")) {
                                stage.hashRevealed.toggle()
                            }
                            .font(.caption)
                            .buttonStyle(.bordered).controlSize(.small)
                            .tint(Theme.stageInk2)
                        }
                        Text(stage.checkCodeDisplay)
                            .font(Theme.monoLarge)
                            .foregroundStyle(Theme.stageInk)
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                        if stage.hashRevealed {
                            Text(stage.fullHash)
                                .font(Theme.monoSmall)
                                .foregroundStyle(Theme.stageInk)
                                .textSelection(.enabled)
                        }
                    }

                    if stage.encrypted {
                        HStack(spacing: 8) {
                            Text(app.t("stage.pass")).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.stageInk)
                            Text(stage.passphraseRevealed ? (stage.passphraseText ?? "") : "••••••••••••")
                                .font(Theme.mono)
                                .foregroundStyle(Theme.stageInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            Spacer(minLength: 0)
                            Button(stage.passphraseRevealed ? app.t("act.hide") : app.t("act.show")) {
                                stage.passphraseRevealed.toggle()
                            }
                            .buttonStyle(.bordered).controlSize(.small)
                            .tint(Theme.stageInk2)
                        }
                    } else {
                        Text(app.t("stage.plainWarning"))
                            .font(.footnote)
                            .foregroundStyle(Theme.stageWarn)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 10) {
                        if stage.session.frameCount > 1 {
                            Button {
                                stage.togglePause()
                            } label: {
                                Label(app.t(stage.paused ? "stage.resume" : "stage.pause"), systemImage: stage.paused ? Icon.play : Icon.pause)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(Theme.stageInk)
                        }
                        Button {
                            stage.stop()
                        } label: {
                            Label(app.t("stage.stop"), systemImage: Icon.stop)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.danger)
                        .foregroundStyle(Theme.onDanger)
                    }

                    HStack(spacing: 10) {
                        stageMenu(app.t("opt.size.label"), short: app.t("opt.size.short.\(stage.sizeId)")) {
                            ForEach(SIZE_PRESETS, id: \.id) { preset in
                                OptionRow(title: app.t("opt.size.\(preset.id)"), chosen: preset.id == stage.sizeId) {
                                    stage.replan(sizeId: preset.id, ecc: stage.ecc)
                                }
                            }
                        }
                        .disabled(stage.replanning)
                        stageMenu(app.t("opt.interval.label"), short: app.t("opt.interval.short.\(stage.intervalMs)")) {
                            ForEach(IntervalOption.allCases, id: \.rawValue) { option in
                                OptionRow(title: app.t("opt.interval.\(option.rawValue)"), chosen: option.rawValue == stage.intervalMs) {
                                    stage.setInterval(option.rawValue)
                                }
                            }
                        }
                        stageMenu(app.t("opt.ecc.label"), short: app.t("opt.ecc.short.\(stage.ecc.rawValue)")) {
                            ForEach(ECCLevel.allCases, id: \.self) { level in
                                OptionRow(title: app.t("opt.ecc.\(level.rawValue)"), chosen: level == stage.ecc) {
                                    stage.replan(sizeId: stage.sizeId, ecc: level)
                                }
                            }
                        }
                        .disabled(stage.replanning)
                    }

                    Text(stage.session.frameCount == 1 ? app.t("stage.hint.single") : app.t("stage.hint.cycle"))
                        .font(.caption)
                        .foregroundStyle(Theme.stageInk2)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if stage.replanning {
                        Text(app.t("stage.regenerating"))
                            .font(.caption)
                            .foregroundStyle(Theme.stageWarn)
                    }
                    Text(app.t("stage.options.hint"))
                        .font(.caption2)
                        .foregroundStyle(Theme.stageInk2.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxHeight: 300)
        }
        .padding(16)
        .maskOnLeave(stage)
    }

    /// One of the three menus under the code: its name in small type, the current choice in bold, the options inside.
    private func stageMenu<Content: View>(_ title: String, short: String, @ViewBuilder content: () -> Content) -> some View {
        Menu {
            content()
        } label: {
            VStack(spacing: 3) {
                Text(title).font(.caption2).foregroundStyle(Theme.stageInk2).lineLimit(1).minimumScaleFactor(0.8)
                Text(short).font(.footnote.weight(.semibold)).foregroundStyle(Theme.stageInk).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .menuIndicator(.hidden)
        .tint(Theme.stageInk)
    }
}

/// An option of one of the stage's menus, with a tick on the one in force.
private struct OptionRow: View {
    let title: String
    let chosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if chosen { Label(title, systemImage: Icon.checkCircle) } else { Text(title) }
        }
    }
}

private extension View {
    /// Leaving the app re-hides the passphrase.
    func maskOnLeave(_ stage: SendStageModel) -> some View {
        modifier(MaskOnLeave(stage: stage))
    }
}

private struct MaskOnLeave: ViewModifier {
    let stage: SendStageModel
    @Environment(AppModel.self) private var app
    @State private var unregister: () -> Void = {}

    func body(content: Content) -> some View {
        content
            .onAppear {
                let target = stage
                unregister = app.addMask { target.mask() }
            }
            .onDisappear { unregister() }
    }
}
