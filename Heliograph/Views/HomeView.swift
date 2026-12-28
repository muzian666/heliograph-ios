import HeliographCore
import SwiftUI

/// The start screen: choose to send or to receive.
struct HomeView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                StatusBar()
                VStack(alignment: .leading, spacing: 8) {
                    Text(app.t("home.eyebrow"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                    Text(app.t("home.title"))
                        .font(.largeTitle.bold())
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(app.t("home.lead"))
                        .foregroundStyle(Theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                let staged = app.stagedCount
                if staged > 0 {
                    HStack(spacing: 10) {
                        Image(systemName: Icon.staging).foregroundStyle(Theme.info)
                        Text(app.t("home.stagingHint", ["count": staged])).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button(app.t("home.openStaging")) { app.showStaging = true }
                            .buttonStyle(.bordered).controlSize(.small)
                    }
                    .font(.footnote)
                    .padding(12)
                    .background(Theme.infoSoft, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { choice(.send); choice(.receive) }
                    VStack(spacing: 12) { choice(.send); choice(.receive) }
                }

                section("home.steps.title", trailing: {
                    Button { app.openOnboarding() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: Icon.guide)
                            Text(app.t("onboarding.openGuide"))
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                    }
                }) {
                    VStack(alignment: .leading, spacing: 12) {
                        step(1, "home.steps.1")
                        step(2, "home.steps.2")
                        step(3, "home.steps.3")
                        step(4, "home.steps.4")
                    }
                }

                section("home.assurances.title") {
                    VStack(alignment: .leading, spacing: 14) {
                        assurance(.assureEncrypt, "home.assure.1")
                        assurance(.assureMemory, "home.assure.2")
                        assurance(.assureVerify, "home.assure.3")
                    }
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .navigationTitle(app.t("brand.name"))
        .navigationBarTitleDisplayMode(.inline)
        .appToolbar()
    }

    private enum Choice {
        case send, receive
    }

    private func choice(_ which: Choice) -> some View {
        let send = which == .send
        return Button {
            app.push(send ? .send(forwardId: nil) : .receive)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                ArtBadge(name: send ? .sendQR : .receiveQR, side: 56, art: 38, radius: 14)
                Text(app.t(send ? "home.send.title" : "home.receive.title"))
                    .font(.title3.bold())
                    .foregroundStyle(Theme.ink)
                Text(app.t(send ? "home.send.text" : "home.receive.text"))
                    .font(.footnote)
                    .foregroundStyle(Theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 4) {
                    Text(app.t("home.choiceMore"))
                    Image(systemName: Icon.arrowRight)
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusLG, style: .continuous))
            .cardShadow()
        }
        .buttonStyle(.plain)
    }

    private func section<Content: View, Trailing: View>(
        _ title: String,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() },
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(app.t(title)).font(.headline).foregroundStyle(Theme.ink)
                Spacer()
                trailing()
            }
            content()
        }
    }

    private func step(_ number: Int, _ key: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(String(number))
                .font(.subheadline.bold()).monospacedDigit()
                .foregroundStyle(Theme.accent)
                .frame(width: 26, height: 26)
                .background(Theme.accentSoft, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(app.t("\(key).title")).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(app.t("\(key).text")).font(.footnote).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func assurance(_ art: Art.Name, _ key: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ArtBadge(name: art, side: 44, art: 32, radius: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.t("\(key).title")).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(app.t("\(key).text")).font(.footnote).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
