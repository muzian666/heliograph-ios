#!/bin/bash
# Interoperability with the web page, both ways, through real pictures of codes,
# using the web page's own sender, receiver, QR encoder and decoder.
#
#   tools/interop.sh [path to the web project]   (default: ../qr_code_transfer)
#
#   iOS sender  -> pictures -> web page's jsQR + ReceiverSession
#   web sender  -> pictures -> iOS Vision + ReceiverSession
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WEB="${1:-$ROOT/../qr_code_transfer}"
WORK="$(mktemp -d /tmp/heliograph-interop.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

cd "$ROOT"
mkdir -p build
echo "== building the iOS side from the core's own sources"
swiftc -O -o build/interop-swift tools/interop/main.swift Packages/HeliographCore/Sources/HeliographCore/*.swift

echo "== the iOS sender draws, the web page reads"
./build/interop-swift make "$WORK/ios"
node tools/interop/web-interop.mjs "$WEB" read "$WORK/ios"

echo "== the web page draws, the iOS receiver reads"
node tools/interop/web-interop.mjs "$WEB" make "$WORK/web"
./build/interop-swift read "$WORK/web"

echo "== both directions agree"
