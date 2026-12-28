import SwiftUI

/// Seamless branded splash overlay shown briefly after the static system launch screen.
/// Matches `LaunchBackground` and `LaunchLogo` to eliminate cold-start flicker; tap anywhere to skip.
struct SplashView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var appeared = false
    @State private var pulse = false

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            VStack(spacing: 18) {
                Spacer()

                ZStack {
                    // Ambient radial teal/gold halo
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(hex: 0xF3C969).opacity(appeared ? 0.22 : 0.08),
                                    Color(hex: 0x4CC2A8).opacity(appeared ? 0.16 : 0.05),
                                    .clear,
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: 96
                            )
                        )
                        .frame(width: 192, height: 192)
                        .scaleEffect(pulse ? 1.08 : 0.94)

                    // Subtle expanding pulse ring
                    Circle()
                        .strokeBorder(Theme.accent.opacity(pulse ? 0.0 : 0.32), lineWidth: 1.5)
                        .frame(width: 108, height: 108)
                        .scaleEffect(pulse ? 1.52 : 1.0)

                    BrandMark(size: 88)
                        .shadow(color: Color(hex: 0x0B141C).opacity(0.24), radius: 18, y: 8)
                        .scaleEffect(appeared ? 1.0 : 0.96)
                }

                VStack(spacing: 6) {
                    Text(app.t("brand.name"))
                        .font(.title.bold())
                        .foregroundStyle(Theme.ink)
                    Text(app.t("splash.subtitle"))
                        .font(.caption.weight(.semibold))
                        .tracking(1.4)
                        .foregroundStyle(Theme.accent)
                }
                .opacity(appeared ? 1.0 : 0.0)
                .offset(y: appeared ? 0 : 8)

                Spacer()

                HStack(spacing: 7) {
                    Circle()
                        .fill(Theme.ok)
                        .frame(width: 6, height: 6)
                    Text(app.t("splash.promise"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.ink2)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Theme.surfaceSunken, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
                .opacity(appeared ? 1.0 : 0.0)
                .padding(.bottom, 28)
            }
            .padding(.horizontal, 24)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            app.dismissSplash()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.t("splash.aria"))
        .accessibilityAddTraits(.isButton)
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.easeOut(duration: 0.45)) {
                    appeared = true
                }
                withAnimation(.easeOut(duration: 1.15).repeatForever(autoreverses: false)) {
                    pulse = true
                }
            }
        }
        .task {
            #if DEBUG
            if CommandLine.arguments.contains("--uitest-hold-splash") {
                return
            }
            #endif
            try? await Task.sleep(for: .milliseconds(1250))
            guard !Task.isCancelled else { return }
            app.dismissSplash()
        }
    }
}

/// Four-page bilingual first-run introduction featuring generated looping GIF animations.
struct OnboardingView: View {
    private struct Slide: Identifiable {
        let id: Int
        let gifName: String
        let keyPrefix: String
        let chip1Icon: String
        let chip2Icon: String
    }

    private let slides: [Slide] = [
        Slide(
            id: 0,
            gifName: "onboarding-1-bridge",
            keyPrefix: "onboarding.1",
            chip1Icon: Icon.wifiSlash,
            chip2Icon: Icon.send
        ),
        Slide(
            id: 1,
            gifName: "onboarding-2-scan",
            keyPrefix: "onboarding.2",
            chip1Icon: Icon.scan,
            chip2Icon: Icon.photos
        ),
        Slide(
            id: 2,
            gifName: "onboarding-3-verify",
            keyPrefix: "onboarding.3",
            chip1Icon: Icon.key,
            chip2Icon: Icon.shield
        ),
        Slide(
            id: 3,
            gifName: "onboarding-4-memory",
            keyPrefix: "onboarding.4",
            chip1Icon: Icon.staging,
            chip2Icon: Icon.wipe
        ),
    ]

    @Environment(AppModel.self) private var app
    @State private var selection = 0

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 8)

                TabView(selection: $selection) {
                    ForEach(slides) { slide in
                        slidePage(slide)
                            .tag(slide.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                bottomBar
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 18)
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            BrandMark(size: 24)
            Text(app.t("brand.name"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Text(app.t("onboarding.step", ["current": selection + 1, "total": slides.count]))
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.ink2)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Theme.surfaceSunken, in: Capsule())

            Spacer(minLength: 8)

            Button {
                app.settings.language = app.language == .zh ? .en : .zh
            } label: {
                Text(app.t("top.language"))
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityLabel(app.t("top.languageTitle"))

            Button(app.t("onboarding.skip")) {
                app.completeOnboarding()
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Theme.ink2)
            .padding(.leading, 2)
            .opacity(selection < slides.count - 1 ? 1 : 0)
            .disabled(selection >= slides.count - 1)
        }
    }

    private func slidePage(_ slide: Slide) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                AnimatedGIFView(
                    resourceName: slide.gifName,
                    isActive: selection == slide.id && !app.showSplash
                )
                .aspectRatio(640.0 / 440.0, contentMode: .fit)
                .frame(maxHeight: 260)
                .frame(maxWidth: .infinity)
                .background(Color(hex: 0x0B141C))
                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusLG, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.radiusLG, style: .continuous)
                        .strokeBorder(Theme.lineStrong, lineWidth: 1)
                )
                .cardShadow()

                VStack(alignment: .leading, spacing: 12) {
                    Text(app.t("\(slide.keyPrefix).eyebrow"))
                        .font(.caption.weight(.semibold))
                        .tracking(1.1)
                        .foregroundStyle(Theme.accent)

                    Text(app.t("\(slide.keyPrefix).title"))
                        .font(.title2.bold())
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(app.t("\(slide.keyPrefix).body"))
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink2)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            featurePill(slide.chip1Icon, app.t("\(slide.keyPrefix).chip1"))
                            featurePill(slide.chip2Icon, app.t("\(slide.keyPrefix).chip2"))
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            featurePill(slide.chip1Icon, app.t("\(slide.keyPrefix).chip1"))
                            featurePill(slide.chip2Icon, app.t("\(slide.keyPrefix).chip2"))
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusLG, style: .continuous))
                .cardShadow()
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    private func featurePill(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.accent)
            Text(text)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.accentSoft, in: Capsule())
    }

    private var bottomBar: some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                ForEach(0..<slides.count, id: \.self) { index in
                    Button {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                            selection = index
                        }
                    } label: {
                        if selection == index {
                            Capsule()
                                .fill(Theme.accent)
                                .frame(width: 22, height: 7)
                        } else {
                            Circle()
                                .fill(Theme.lineStrong)
                                .frame(width: 7, height: 7)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(app.t("onboarding.step", ["current": index + 1, "total": slides.count]))
                }
            }

            HStack(spacing: 12) {
                if selection > 0 {
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            selection -= 1
                        }
                    } label: {
                        Text(app.t("act.back"))
                            .font(.body.weight(.medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()

                if selection < slides.count - 1 {
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            selection += 1
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(app.t("onboarding.next"))
                            Image(systemName: Icon.arrowRight)
                        }
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                } else {
                    Button {
                        app.completeOnboarding()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: Icon.checkCircle)
                            Text(app.t("onboarding.start"))
                        }
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                }
            }
        }
        .frame(maxWidth: 560)
    }
}
