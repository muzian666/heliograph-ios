# Heliograph for iOS

<p align="right"><a href="README.md">简体中文</a> · <strong>English</strong></p>

The iOS edition of [Heliograph](https://github.com/muzian666/heliograph): bringing text or files into a computer that
**cannot reach a network and is not allowed USB storage**, using nothing but a screen and a camera. One device turns
the content into a **run of QR codes**; the other reads them with its camera.

The app speaks the same transfer protocol as the web page (version 2, reading version 1), so the two send to each
other in either direction: the page on an online computer shows the codes and the phone scans them, or the phone shows
them and the page on the air-gapped computer scans. The staging area on the phone is the relay point between two hops.

> **Fully offline.** There is no networking code in the app and it asks for no network permission of any kind, not
> even the local network. The one permission it asks for is the **camera**; a file is read only when you choose one and
> written only when you choose to save one. Content lives in memory and is destroyed when the app closes.
> The protocol specification is the upstream [docs/SECURITY.md](https://github.com/muzian666/heliograph/blob/main/docs/SECURITY.md).

## Three promises

1. **No network.** Network.framework and CFNetwork are not linked; there is no `URLSession`, no Bonjour, no ATS
   configuration, and the Info.plist carries no local-network, photo-library, microphone or location description — only
   `NSCameraUsageDescription`. `make audit` inspects **the binary that was built**: the frameworks it links, the symbols
   it imports, what its Info.plist asks for, and whether it has any entitlement.
2. **Nothing is saved.** Apart from a single one-bit boolean recording whether the first-run introduction has been dismissed, there is no `UserDefaults`, no files of its own, and no cache. Settings, drafts and received content live in
   memory and are destroyed on close or wipe; leaving the foreground hides whatever was showing again and puts a shield
   over the whole interface, so the app switcher keeps no snapshot. The only thing ever written to disk is the temporary
   file the system needs when you save or share a file yourself, in the app's own temporary folder, removed at next launch.
3. **No passphrase, no encryption; with one, all encryption is local.** Unencrypted by default: anyone who photographs
   the codes can read the content. Under a passphrase, the key is derived with Argon2id and every frame is authenticated
   with AES-256-GCM. A **file** that arrives can be saved only after a person has compared its check code with the
   sending screen. A **text** can be shown and copied as soon as it has arrived by default; its card is still marked
   *To verify* and still offers the comparison, for whenever you want to know where it came from. The setting *Check
   code required for texts too* makes a text wait like a file.

## Building

Needs Xcode 26 or later (built and verified on 27.2) and [xcodegen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). iOS 17 or later.

```bash
make build        # writes Heliograph.xcodeproj from project.yml and builds for the simulator
make run          # installs and launches on a booted simulator
make test         # core tests (on this Mac) + app tests (simulator)
make test-ui      # walks every page with the UI tests (simulator)
make interop      # sends both ways to the web page's own code through pictures of codes (WEB=../qr_code_transfer)
make audit        # checks the build: no network, camera only
make strings      # after the page's words changed: rewrites the string table (WEB=../qr_code_transfer by default)
make art          # after the page's illustrations changed: rewrites their vector data
make media        # redraws the launch logo and the four animated introduction GIFs
make appstore     # captures 9:41 screenshots on simulators and composes bilingual App Store previews into appstore/
tools/ui-shots.sh # runs the UI tests and exports a picture of every page to build/shots/
```

> `make build`, `make test*`, `make audit`, `make appstore` and `tools/ui-shots.sh` all regenerate `Heliograph.xcodeproj` first.
> A Team picked in Xcode exists only in the generated project, so it is wiped each time and has to be picked again.

To run on a device, open `Heliograph.xcodeproj` in Xcode and pick your Team under Signing & Capabilities (or set
`DEVELOPMENT_TEAM` in `project.yml` and run `make gen` again), then install over USB. The app needs no entitlements.

## Using it

- **First launch**: a branded splash screen of about a second (tap to skip), then a four-page introduction that can be
  skipped and seen again under *View introduction* in the settings. Whether it has been seen is the one thing the app
  keeps across launches — a single boolean.
- **Send**: paste text or pick a file from Files (up to 64 MB; text 256 KB), choose the protection, tap *Start the
  transfer*. The codes cycle until you tap *End the transfer*. The screen stays on at full brightness meanwhile.
  The frame interval, QR size and error-correction level can be changed while the codes are shown; a size or level
  change remakes the codes under a fresh salt, so the receiver starts over.
- **Receive**: tap *Start scanning* and aim at the sender's screen. Unencrypted codes need nothing more; for encrypted
  ones type the passphrase (case does not matter; spaces and symbols can be left out) and confirm. Without a camera,
  or from a screenshot, use *Read codes from images* — up to 10 pictures from Photos or Files.
  **Once everything being received has arrived the camera is switched off**, and stays off until *Start scanning* is
  tapped again: with several transfers on their way it waits for the last of them. A transfer that failed, or could not
  be kept because the staging area is full, leaves it on, since its codes have to be shown once more.
- **Compare**: what arrives is marked *To verify*. For a file, tap *Compare check code* and type the first and last
  eight characters from the sending screen; only then can it be saved. A text needs none of that by default: tap *Show*
  to read it, or copy it straight away. The comparison stays on offer all the same, and the card shows the text's check
  code only once it has been compared. Turn on *Check code required for texts too* in the settings and a text waits
  like a file.
- **Staging area**: top left. Received items can be **forwarded** to the next device (under a protection chosen afresh),
  deleted, or cleared.
- **Wipe**: the eraser icon destroys everything at once; inactivity does the same after a while (15 minutes by default,
  configurable).

The interface is in Chinese and English, following the system language, switchable from the toolbar at any time.
As on the page, settings last for this launch only.

## Where it differs from the web page

- The protocol is byte-for-byte the same: frame format, the Base45 variant, Argon2id (64 MiB, t=3, p=1), AES-256-GCM
  and the check code were all rewritten in Swift from the specification and are tested against the specification's own
  conformance vectors. Both ends interoperate, including frames made by the very first version.
- **The receiver's rules against forgery, and the optional check of a text, are the page's own.** When an authenticated
  frame arrives under a transfer's salt, what unencrypted frames had stored is discarded before frame counts are compared;
  a clear transfer that is already over, arrived or failed, is taken back by an authenticated frame of its salt. The app
  had the first rule first, the page followed and added the second, and the app took that over too. The optional check
  of a text and its setting were made here exactly as the page made them.
- **The interface follows the page's own design.** Both the string table and the vector data of the duotone illustrations
  are generated from the page (`make strings`, `make art`), and the app icon and the mark inside the app are the page's
  favicon. The small icons on buttons are the system's SF Symbols, not the page's own set.
- The QR encoder is written here too (alphanumeric mode, 5.5 bits per byte as on the page); decoding is the system's Vision.
- There is no *Fullscreen* button (the stage is the whole screen), and the app does not register as a share target:
  a file is read only when chosen inside the app.

## Layout

```
project.yml                  the xcodegen description (the only project file to edit)
Packages/HeliographCore/     the protocol, cryptography and QR encoder, with their tests; no UI, `swift test` on a Mac
  Sources/HeliographCore/
    Frame.swift Message.swift Base45.swift   frame and plaintext formats
    KDF.swift Argon2.swift Blake2b.swift     Argon2id (RFC 9106, pure Swift)
    Cipher.swift CheckCode.swift             AES-256-GCM, SHA-256 (CryptoKit), the check code
    Passphrase.swift                         normalisation, generation, strength estimate
    Capacity.swift QREncoder.swift           the capacity table and the encoder (ISO/IEC 18004)
    SenderSession.swift ReceiverSession.swift StagingStore.swift
Heliograph/                  the app (SwiftUI)
  App/      entry point, AppModel (navigation, guards, idle wipe), settings, the introduction's "seen" flag (OnboardingFlag.swift)
  Models/   state of the send, stage and receive pages
  Views/    pages and components; the splash screen and the four-page introduction live in SplashAndOnboardingViews.swift
  Services/ camera (AVFoundation), Vision decoding, images and files, sounds, clipboard
  UI/       theme, the string table (Strings.swift is generated), the page's illustrations (Art.swift is generated; Art+Drawing.swift reads and draws them), GIF playback
  Resources/ icon, privacy manifest, Info.plist wording, launch logo, the introduction's GIFs
HeliographTests/            device-side tests: the system decoder reading whole frames, images, the camera, icons, strings, the introduction's GIFs
HeliographUITests/          UI tests: every page walked as a person would, a picture at every step
appstore/                   for the App Store: the App Store Connect answer sheet, the privacy policy, previews and raw screenshots in two languages and two sizes
tools/
  sync-strings.mjs  writes the string table from the web page's ui/i18n.js
  sync-art.mjs      writes the illustrations' vector data from the web page's ui/icons.js
  audit.sh          checks the build for network use and permissions
  interop.sh        interoperability with the web page: tools/interop/main.swift (the core's sources as a command) and tools/interop/web-interop.mjs (the web page's own code)
  ui-shots.sh       the UI tests, with the pictures exported
  make-icon.swift   draws the app icon
  UploadOptions.plist, archive-and-upload.sh  archive a Release build and upload it to App Store Connect
  make-onboarding-media.swift  draws the launch logo and the introduction's GIFs
  appstore-shots.sh, make-appstore-previews.swift  capture and frame the App Store previews
```

## Third-party code

None. Argon2id, BLAKE2b and the QR encoder are written in this repository from the public specifications
(RFC 9106, RFC 7693, ISO/IEC 18004) and checked against those specifications' own test vectors. AES-256-GCM, SHA-256,
secure randomness and QR decoding are the system frameworks.

## Verification

**Core (`make test-core`, 58 tests, run in release on this Mac):**

- Every byte-exact conformance vector from the protocol specification matches: an encrypted whole frame (protocol
  versions 1 and 2), an unencrypted whole frame (both versions), the Argon2id key under both passphrase forms, the IV
  prefix, the nonce mask and the check code (as a text and as a file).
- Argon2id reproduces the RFC 9106 §5.3 vector; BLAKE2b the standard vector for "abc".
- Round trips: encrypted and plain, single- and multi-frame, four QR settings, shuffled, duplicated, mixed with foreign
  codes and another transfer.
- Changing any one byte of an encrypted frame stops it from being received; three frames forged under the transfer's own
  salt report the wrong passphrase once, and the real frame then completes the transfer with one derivation in all.
- Frames of the first version (KDF id 01, protocol version 01) are still received; a frame with its KDF id changed fails.
- Unencrypted frames cannot spoil a transfer; a transfer lying about its length ends as a failure, never a hang; a hash
  mismatch is reported as one.
- A forged clear transfer, whether it has already arrived or already failed, does not keep the real frames of its salt
  out: the real frame takes the transfer back, and each is delivered once. The same holds when the clear finishes the
  transfer while a real frame is still waiting for its key.
- Six transfers at most, eight derivations a minute and one at a time, forgotten after two / fifteen minutes without a
  frame, and `lock()` drops what has not arrived.
- QR: the capacity table agrees with the web page for all 160 combinations of version and level; Vision reads back all
  160, and a frame that fills the default code to its last character.
- The passphrase strength estimate matches the web page value for value; the staging area's add, verify, remove, zeroing
  and limits.

**Interoperability with the web page (`make interop`, on the Mac, with the web page's own sender, receiver, QR encoder and jsQR):**

- The iOS sender drew five transfers (encrypted text, plain text, an encrypted file with a Chinese name, a plain file
  at version 26 L, a single encrypted frame); the web page read them with jsQR and its receiver: content, file name and
  protection all agreed, and both senders compute the same check code, digit for digit.
- The web page drew four transfers and the iOS receiver read them with Vision: all agreed, including a frame of the
  first version of the protocol (KDF id 01, protocol version 01).

**App tests (`make test-app`, simulator, 16):** the whole path of sender → renderer → Vision → receiver; image reading (a
real code is read, a tiny file claiming to be a huge image is refused); camera availability; every icon name exists; every
one of the page's nine illustrations is read whole and lies on its 48×48 grid, with anything the reader cannot draw refused
rather than quietly skipped, and every path command it understands checked; strings and formatting; the four introduction
GIFs are bundled and animated, and the "seen" flag can be set and cleared; the rule for when the camera is let go (only
when it is on and nothing else is being received) and for when the arrival message says so, with an arrival that came with
no camera on saying nothing about one; and the idle time being counted afresh when a scan or a transfer ends, so that what
has just arrived is not wiped for having taken long to arrive.

**UI tests (`make test-ui`, eleven, on an iPhone 17 simulator, iOS 26.5):** start → settings → staging area → send (type, switch to a passphrase) →
stage (the frames cycling, the full check code open, the passphrase shown) → end → receive → back → wipe, once in each
language; a weak passphrase asks first; and the staging area's item cards: for a file, a wrong check code is refused and
the right one unlocks saving; a text shows on *Show* with no code typed, marked *To verify* with the comparison still
offered and its check code off the card until the comparison is made, after which the button is gone; then forwarding,
deleting (two taps) and clearing everything. Another turns on *Check code required for texts too* and finds the same
text held like a file, with no *Show* offered. The splash screen and all four introduction slides are walked (the last one
switched to English and back), and another finds that once seen the introduction does not return by itself and can be
reopened from the settings. A picture of every step travels with the results; `tools/ui-shots.sh` exports
them to `build/shots/`. The item-card test needs two received items: they
are put into the staging area only by a **debug build** started with the argument `--uitest-seed`; a release build has no such code.
`testScanningStartsAndStops` taps Start scanning, checks that scanning is on, stops, and at once starts and stops
again: it runs only on a device with a camera and skips on a simulator. The two App Store gallery tests run only with
`TEST_RUNNER_HELIO_APPSTORE=1` and skip otherwise. The rest launch with arguments that skip the splash screen and the
introduction (debug builds only). To run the tests on a device, point `make test-ui`'s
command at it and add the Team that signs the test targets, for example
`xcodebuild -project Heliograph.xcodeproj -scheme Heliograph -destination 'platform=iOS,id=<device ID>' DEVELOPMENT_TEAM=<team ID> test`
(the ID comes from `xcrun devicectl list devices`).

**One limit of this simulator:** on the simulator runtimes here (iOS 26.5 and 27.2), Vision cannot create its inference
context, so the one app test that depends on the system decoder **skips itself with the reason** there; the same decoding
path is covered on the Mac by the core tests. The simulator has no camera either, so the app test that needs the camera
really on skips there too, and runs on a device.

**Verified on a device (iPhone 17 Pro, iOS 27.3.1):** the camera session starts and stops — on an authorised device the
"camera availability" app test really starts a session and stops it. After Start scanning the preview is live and, held
upright, the right way up, with the system's camera dot lit; after Stop scanning the dot goes out and the button returns;
starting again right away works as well (`testScanningStartsAndStops`). With the camera really on: a transfer arrives, and
the camera is let go at once, the app is no longer held, and the page says the camera was switched off; started again by
hand, it stays on while another transfer is still on its way and is let go when the last of them has arrived; it stays on
after a transfer that failed, and after one that could not be kept because the staging area was full
(`testTheCameraIsLetGoOnceEverythingHasArrivedOnADevice`). The picture turning with the device was not watched
through a turn into landscape.

**Not verified:** a physical camera reading a physical screen through a whole transfer, reading codes from images on a
device, Argon2id time and heat on a device, Vision's frame rate on older hardware, iPad in landscape. There has been no
independent third-party security audit.

## The App Store

`appstore/` holds what App Store Connect asks for:

- `APP_STORE_CONNECT_METADATA.md`: name, subtitle, promotional text, description and keywords in both languages; how to
  answer the privacy, age-rating, export-compliance and review-note questions; and where each picture is uploaded.
- `PRIVACY_POLICY.md`: the privacy policy in Chinese and English. Its web version is hosted at **https://qr.privacy.o1o.icu/**,
  and that is the address to give App Store Connect. When the policy changes, the page has to change with it.
- `previews/`: six previews per language for the 6.9-inch iPhone and the 13-inch iPad (`make appstore` draws them); `raw/`
  is the unframed screenshots.

Uploading a build:

```bash
tools/archive-and-upload.sh          # archives a Release build, audits the archived app, uploads it to App Store Connect
tools/archive-and-upload.sh --export # only exports an .ipa, without uploading
```

Signing is automatic with the Team in the project and the upload is authenticated by the Apple ID signed in to Xcode;
the repository holds no key and no password. The script uses `Heliograph.xcodeproj` as it is and never regenerates it.

The copyright and the support URL in the sheet are placeholders; replace them with your own before submitting.

## Reporting a security problem

Please do not disclose details in a public issue. Contact the repository owner privately first and allow a fix before
any public discussion.
