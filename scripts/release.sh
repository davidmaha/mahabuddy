#!/bin/bash
# Builds a universal (arm64 + x86_64) MahaBuddy release zip in dist/.
# The app is signed ad hoc (not notarized): users run ./install.sh, which clears the quarantine flag.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="$(cat VERSION)"
NAME="MahaBuddy-$VERSION"
OUT="dist"; STAGE="$OUT/$NAME"
rm -rf "$OUT"; mkdir -p "$STAGE" "$OUT/tmp"

for A in arm64 x86_64; do
  INSTALL_DIR="$PWD/$OUT/tmp/$A" ARCH="$A" SIGN_ID="-" ./build.sh >/dev/null
done

cp -R "$OUT/tmp/arm64/MahaBuddy.app" "$STAGE/MahaBuddy.app"
lipo -create "$OUT/tmp/arm64/MahaBuddy.app/Contents/MacOS/MahaBuddy" "$OUT/tmp/x86_64/MahaBuddy.app/Contents/MacOS/MahaBuddy" \
     -output "$STAGE/MahaBuddy.app/Contents/MacOS/MahaBuddy"
codesign --force --deep --sign - --identifier app.mahabuddy.MahaBuddy "$STAGE/MahaBuddy.app"

cp -R hooks "$STAGE/hooks"
cp install.sh LICENSE README.md README.pt-BR.md VERSION "$STAGE/"
chmod +x "$STAGE/install.sh"

( cd "$OUT" && ditto -c -k --keepParent "$NAME" "$NAME.zip" )
rm -rf "$OUT/tmp"
( cd "$OUT" && shasum -a 256 "$NAME.zip" | tee "$NAME.zip.sha256" )
echo "Archs: $(lipo -archs "$STAGE/MahaBuddy.app/Contents/MacOS/MahaBuddy")"
echo "Built $OUT/$NAME.zip"
