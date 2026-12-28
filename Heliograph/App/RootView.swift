import Combine
import HeliographCore
import SwiftUI

@main
struct HeliographApp: App {
    @State private var app = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase
    private let idleTimer = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .tint(Theme.accent)
                .onReceive(idleTimer) { _ in app.checkIdle() }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        // Coming back checks the idle time: the time away counts.
                        app.checkIdle()
                    case .inactive, .background:
                        app.maskAll()
                    @unknown default:
                        break
                    }
                }
        }
    }
}

/**
 * The whole interface: the start screen and the pages pushed over it, the two
 * sheets, the toasts, and the shield that covers everything in the app switcher.
 */
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var app = app
        NavigationStack(path: $app.path) {
            HomeView()
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .send(let forwardId): SendView(forwardId: forwardId)
                    case .sendStage: SendStageView()
                    case .receive: ReceiveView()
                    }
                }
        }
        .sheet(isPresented: $app.showSettings) {
            SettingsView().environment(app)
        }
        .sheet(isPresented: $app.showStaging) {
            StagingView().environment(app)
        }
        .accessibilityHidden(app.showSplash || app.showOnboarding)
        .allowsHitTesting(!app.showSplash && !app.showOnboarding)
        .overlay {
            if app.showOnboarding {
                OnboardingView()
                    .accessibilityHidden(app.showSplash)
                    .allowsHitTesting(!app.showSplash)
                    .transition(.opacity)
            }
        }
        .overlay {
            if app.showSplash {
                SplashView()
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = app.toast { ToastView(toast: toast) }
        }
        .overlay {
            // Nothing of the app is to be seen in the app switcher or on the lock screen.
            if scenePhase != .active { PrivacyShield() }
        }
        .alert(app.confirmation?.title ?? "", isPresented: Binding(
            get: { app.confirmation != nil },
            set: { if !$0 { app.confirmation = nil } }
        )) {
            Button(app.confirmation?.confirmLabel ?? "", role: app.confirmation?.danger == true ? .destructive : nil) {
                let action = app.confirmation?.action
                app.confirmation = nil
                action?()
            }
            Button(app.t("act.cancel"), role: .cancel) { app.confirmation = nil }
        } message: {
            Text(app.confirmation?.message ?? "")
        }
        // Any touch counts as activity, for the idle wipe: a tap recogniser on the window that
        // never cancels touches, so that every control still gets them (a gesture on the view
        // itself would swallow taps on the system's own segmented controls and back button).
        .background(ActivityObserver { app.idleReset() })
    }
}

/// Sees every tap that reaches the window and says so, without keeping anything from the view that was tapped.
struct ActivityObserver: UIViewRepresentable {
    let onTouch: () -> Void

    func makeUIView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.onTouch = onTouch
        return view
    }

    func updateUIView(_ uiView: ObserverView, context: Context) {
        uiView.onTouch = onTouch
    }

    final class ObserverView: UIView {
        var onTouch: () -> Void = {}
        private var recogniser: UITapGestureRecognizer?
        private var observedWindow: UIWindow?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let observedWindow, let recogniser { observedWindow.removeGestureRecognizer(recogniser) }
            recogniser = nil
            observedWindow = nil
            guard let window else { return }
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            tap.cancelsTouchesInView = false
            tap.delaysTouchesBegan = false
            tap.delaysTouchesEnded = false
            tap.delegate = self
            window.addGestureRecognizer(tap)
            recogniser = tap
            observedWindow = window
        }

        @objc private func tapped() { onTouch() }
    }
}

extension ActivityObserver.ObserverView: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

/// The header actions every page has: the staging area, the settings, the language, the wipe.
struct AppToolbarModifier: ViewModifier {
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content.toolbar {
            // On the left, so that the four actions fit on one bar without anything being folded away.
            ToolbarItem(placement: .topBarLeading) {
                Button { app.showStaging = true } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: Icon.staging)
                            .foregroundStyle(Theme.accent)
                        if app.stagedCount > 0 {
                            Text(app.stagedCount > 99 ? "99+" : String(app.stagedCount))
                                .font(.system(size: 9, weight: .bold)).monospacedDigit()
                                .foregroundStyle(Theme.onAccent)
                                .padding(.horizontal, 4).padding(.vertical, 1)
                                .background(Theme.accent, in: Capsule())
                                .offset(x: 8, y: -8)
                        }
                    }
                }
                .accessibilityLabel(app.t("top.stagingTitle"))
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { app.showSettings = true } label: { Image(systemName: Icon.settings) }
                    .accessibilityLabel(app.t("top.settings"))

                Button { app.settings.language = app.language == .zh ? .en : .zh } label: {
                    Text(app.t("top.language")).font(.subheadline.weight(.semibold))
                }
                .accessibilityLabel(app.t("top.languageTitle"))

                Button(role: .destructive) { app.requestWipe() } label: { Image(systemName: Icon.wipe) }
                    .tint(Theme.danger)
                    .accessibilityLabel(app.t("top.wipeTitle"))
            }
        }
    }
}

extension View {
    func appToolbar() -> some View { modifier(AppToolbarModifier()) }
}

/// A sentence at the foot of the screen for a moment.
struct ToastView: View {
    let toast: ToastMessage
    @Environment(AppModel.self) private var app

    private var icon: String {
        switch toast.kind {
        case .info: "info.circle"
        case .ok: "checkmark.circle"
        case .warn: "exclamationmark.triangle"
        case .danger: "exclamationmark.octagon"
        }
    }

    private var color: Color {
        switch toast.kind {
        case .info: Theme.info
        case .ok: Theme.ok
        case .warn: Theme.warn
        case .danger: Theme.danger
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            Text(toast.text).font(.footnote).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Covers the interface whenever the app is not in the foreground.
struct PrivacyShield: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 12) {
                BrandMark(size: 64)
                Text(app.t("brand.name")).font(.title2.bold()).foregroundStyle(Theme.ink)
                Text(app.t("brand.tag")).font(.caption.weight(.semibold)).tracking(2).foregroundStyle(Theme.ink3)
            }
        }
        .transition(.opacity)
    }
}
