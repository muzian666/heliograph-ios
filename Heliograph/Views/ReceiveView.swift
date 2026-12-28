import HeliographCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Receive: scan QR codes with the camera or read them from pictures, open the frames
/// with the passphrase when they are encrypted, and hand the result to the staging
/// area after the user has compared the checksum with the sending screen.
struct ReceiveView: View {
    @Environment(AppModel.self) private var app
    @State private var showPhotoPicker = false
    @State private var showImageImporter = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var maskOff: () -> Void = {}

    private var receive: ReceiveModel { app.receive }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                StatusBar(compact: true)

                Card {
                    PassphraseField(
                        title: app.t("pass.label"),
                        hint: app.t(receive.cameraAvailable ? "receive.passHint.camera" : "receive.passHint.noCamera"),
                        placeholder: app.t("pass.placeholder.type"),
                        note: receive.passphraseNote,
                        error: receive.passphraseError,
                        onCommit: { receive.commitPassphrase() },
                        onChange: {
                            if !receive.passphraseText.isEmpty, receive.passphraseError != nil { receive.passphraseError = nil }
                        },
                        text: Binding(
                            get: { receive.passphraseText },
                            set: { receive.passphraseText = $0 }
                        ),
                        revealed: Binding(
                            get: { receive.passphraseRevealed },
                            set: { receive.passphraseRevealed = $0 }
                        )
                    )

                    HStack(spacing: 10) {
                        if receive.scanning {
                            Button { receive.stopScanning() } label: {
                                Label(app.t("receive.stopScan"), systemImage: Icon.stop).frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.accent)
                            .foregroundStyle(Theme.onAccent)
                        } else if receive.cameraAvailable {
                            Button {
                                Task { await receive.startScanning() }
                            } label: {
                                HStack(spacing: 8) {
                                    if receive.openingCamera {
                                        ProgressView().frame(width: 18, height: 18)
                                        Text(app.t("receive.openingCamera"))
                                    } else {
                                        Label(app.t("receive.startScan"), systemImage: Icon.scan)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.accent)
                            .foregroundStyle(Theme.onAccent)
                            .disabled(receive.openingCamera)
                        }
                        Menu {
                            Button { showPhotoPicker = true } label: { Label(app.t("app.fromPhotos"), systemImage: Icon.photos) }
                            Button { showImageImporter = true } label: { Label(app.t("app.fromFiles"), systemImage: Icon.folder) }
                        } label: {
                            // It takes the whole row when there is no scan button beside it.
                            if receive.cameraAvailable && !receive.scanning {
                                Label(app.t("receive.fromImages"), systemImage: Icon.image)
                            } else {
                                Label(app.t("receive.fromImages"), systemImage: Icon.image).frame(maxWidth: CGFloat.infinity, alignment: .leading)
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(Theme.accent)
                        .disabled(receive.readingImages)
                    }
                    if !receive.cameraAvailable {
                        Callout(kind: .warn, text: app.t("receive.noCamera"))
                    }
                    if receive.readingImages {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(app.t("app.reading")).font(.footnote).foregroundStyle(Theme.ink2)
                        }
                    }

                    if receive.scanning, let scanner = receive.activeScanner {
                        ScanBox(scanner: scanner)
                            .padding(.vertical, 4)
                    }

                    if let status = receive.status {
                        Callout(kind: status.kind, text: status.text)
                    }

                    if let progress = receive.progress {
                        ProgressBox(progress: progress)
                    }
                }

                if !receive.receivedHere.isEmpty {
                    let items = receive.receivedHere.compactMap { app.staging.get($0) }
                    ForEach(items, id: \.id) { item in
                        ItemCardView(item: item)
                    }
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .navigationTitle(app.t("receive.title"))
        .navigationBarTitleDisplayMode(.inline)
        .appToolbar()
        .onAppear {
            receive.enter()
            let target = receive
            maskOff = app.addMask { target.maskPassphrase() }
        }
        .onDisappear {
            maskOff()
            receive.leave()
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItems, maxSelectionCount: ImageReader.maxImages, matching: .images)
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            let chosen = items
            photoItems = []
            Task { await readPhotos(chosen) }
        }
        .fileImporter(isPresented: $showImageImporter, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                Task { await readFiles(urls) }
            }
        }
    }

    private func readPhotos(_ items: [PhotosPickerItem]) async {
        var images: [(name: String, data: Data)] = []
        for item in items.prefix(ImageReader.maxImages) {
            if let data = try? await item.loadTransferable(type: Data.self) {
                images.append((item.itemIdentifier ?? "image", data))
            }
        }
        await receive.readImages(images)
    }

    private func readFiles(_ urls: [URL]) async {
        var images: [(name: String, data: Data)] = []
        for url in urls.prefix(ImageReader.maxImages) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                images.append((url.lastPathComponent, data))
            }
        }
        await receive.readImages(images)
    }
}

/// The camera's picture with a frame in the middle to aim at.
struct ScanBox: View {
    let scanner: CameraScanner
    @Environment(AppModel.self) private var app

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, 320)
            ZStack {
                CameraPreview(scanner: scanner)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusLG, style: .continuous))
                Frame().stroke(Theme.onAccent.opacity(0.9), lineWidth: 3)
                    .frame(width: side * 0.78, height: side * 0.78)
                VStack {
                    Spacer()
                    Text(app.t("receive.scanHint"))
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.55), in: Capsule())
                        .foregroundStyle(.white)
                        .padding(.bottom, 10)
                }
            }
            .frame(width: side, height: side)
            .frame(width: geometry.size.width, alignment: .center)
        }
        .frame(height: 320)
        .accessibilityLabel(app.t("receive.scanHint"))
    }
}

/// Four corners, as the page's scan frame draws them.
private struct Frame: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let length = min(rect.width, rect.height) * 0.18
        for (x, y, dx, dy) in [(rect.minX, rect.minY, 1.0, 1.0), (rect.maxX, rect.minY, -1.0, 1.0), (rect.minX, rect.maxY, 1.0, -1.0), (rect.maxX, rect.maxY, -1.0, -1.0)] {
            path.move(to: CGPoint(x: x + CGFloat(dx) * length, y: y))
            path.addLine(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x, y: y + CGFloat(dy) * length))
        }
        return path
    }
}

/// The transfer being received: what it is, how much of it has come.
struct ProgressBox: View {
    let progress: TransferSnapshot
    @Environment(AppModel.self) private var app

    /// What the transfer is and what it is waiting for. Until the first frame arrives nothing says whether it is a text or a file.
    private var title: String {
        let label = !progress.hasManifest
            ? app.t("kind.newTransfer")
            : progress.kind == .file ? (progress.name.isEmpty ? app.t("kind.file") : progress.name) : app.t("kind.text")
        // A transfer that is not encrypted waits for no passphrase, whatever state it is in.
        guard progress.kdfId != KdfId.none else { return label }
        switch progress.state {
        case .deriving: return app.t("receive.progress.deriving", ["label": label])
        case .awaitingPassphrase: return app.t("receive.progress.awaiting", ["label": label])
        case .rejected: return app.t("receive.progress.rejected", ["label": label])
        default: return label
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text(progress.hasManifest
                    ? app.t("receive.progress.count", ["got": progress.receivedDataFrames, "total": progress.totalDataFrames ?? 0])
                    : app.t("receive.progress.waiting", ["got": progress.receivedDataFrames]))
                    .font(Theme.monoSmall)
                    .foregroundStyle(Theme.ink2)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line)
                    Capsule().fill(Theme.accent).frame(width: max(6, geometry.size.width * progress.progress))
                }
            }
            .frame(height: 8)
        }
        .padding(12)
        .background(Theme.surfaceSunken, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}
