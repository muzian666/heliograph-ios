VERSION ?= $(shell git describe --tags --always --dirty 2>/dev/null || echo dev)
DEST ?= platform=iOS Simulator,name=iPhone 17,OS=latest
WEB ?= ../qr_code_transfer
DERIVED := build/DerivedData
APP := $(DERIVED)/Build/Products/Debug-iphonesimulator/Heliograph.app

.PHONY: all gen build run test test-core test-app test-ui audit interop strings art icon media appstore clean help

all: build

## gen: write Heliograph.xcodeproj from project.yml (xcodegen)
gen:
	xcodegen generate

## build: build the app for the simulator
build: gen
	xcodebuild -project Heliograph.xcodeproj -scheme Heliograph -destination '$(DEST)' -derivedDataPath $(DERIVED) build

## run: install and launch the app on the simulator
run: build
	xcrun simctl boot "$(shell xcrun simctl list devices available | grep -m1 'iPhone 17 (' | sed -E 's/.*\(([0-9A-F-]+)\).*/\1/')" 2>/dev/null || true
	xcrun simctl install booted $(APP)
	xcrun simctl launch booted com.muzian666.heliograph

## test-core: the protocol, cryptography and QR tests, on this Mac (release build, so Argon2id runs at speed)
test-core:
	cd Packages/HeliographCore && swift test -c release

## test-app: the device-side tests, on the simulator
test-app: gen
	xcodebuild -project Heliograph.xcodeproj -scheme Heliograph -destination '$(DEST)' -derivedDataPath $(DERIVED) test

## test: both
test: test-core test-app

## test-ui: walk every page on the simulator with the UI tests (pictures end up in the result bundle)
test-ui: gen
	xcodebuild -project Heliograph.xcodeproj -scheme Heliograph -destination '$(DEST)' -derivedDataPath $(DERIVED) -only-testing:HeliographUITests test

## interop: send both ways between this app and the web page's own code, through pictures of codes
interop:
	tools/interop.sh $(WEB)

## audit: check that the built app has no way to use the network and asks for nothing but the camera
audit: build
	tools/audit.sh $(APP)

## strings: regenerate the string table from the web page's ui/i18n.js
strings:
	node tools/sync-strings.mjs $(WEB) Heliograph/UI/Strings.swift

## art: regenerate the illustrations' vector data from the web page's ui/icons.js
art:
	node tools/sync-art.mjs $(WEB) Heliograph/UI/Art.swift

## icon: redraw the app icon
icon:
	swift tools/make-icon.swift Heliograph/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png

## media: regenerate the launch logo PNGs and animated onboarding GIFs
media:
	swift tools/make-onboarding-media.swift

## appstore: capture 9:41 screenshots and compose bilingual App Store preview posters
appstore:
	tools/appstore-shots.sh

clean:
	rm -rf build Heliograph.xcodeproj

help:
	@grep -E '^## ' Makefile | sed -E 's/^## //'
