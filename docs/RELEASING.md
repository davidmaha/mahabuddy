# Releasing

```bash
# 1. bump the version
echo "0.2.0" > VERSION
# 2. build the universal zip (arm64 + x86_64, ad-hoc signed) into dist/
./scripts/release.sh
# 3. tag and publish (only when you are ready — this is public if the repo is public)
git tag v$(cat VERSION) && git push origin v$(cat VERSION)
gh release create v$(cat VERSION) dist/MahaBuddy-$(cat VERSION).zip dist/MahaBuddy-$(cat VERSION).zip.sha256 \
  --title "MahaBuddy $(cat VERSION)" --notes "See the README."
```

The app is signed **ad hoc and not notarized** (no Apple Developer account). macOS Gatekeeper will warn on first open, so the package ships an `install.sh` that copies the app to `/Applications` and clears the quarantine flag. Users who prefer to do it by hand: right-click the app ▸ *Open*, or `xattr -dr com.apple.quarantine /Applications/MahaBuddy.app`.

Notarizing needs an Apple Developer ID certificate: sign with `SIGN_ID="Developer ID Application: …"` and run `xcrun notarytool submit` + `stapler staple`.
