#!/bin/zsh
# release.sh — the build people download: universal, Developer ID signed with the hardened runtime and no
# debugging entitlement, notarized and stapled, in a notarized disk image, with checksums. Output in dist/.
#
#   NOTARY_PROFILE=<profile> tools/release.sh            build, notarize, make the disk image
#   NOTARY_PROFILE=<profile> PREFIX=<id> tools/release.sh  another bundle prefix (default: the public one)
#   tools/release.sh --no-notary                          everything except Apple's check (to look at the build)
#
# Your team comes from Config/Local.xcconfig (DEVELOPMENT_TEAM); the notary profile is made once by a person:
#   xcrun notarytool store-credentials <profile> ...
set -euo pipefail
cd "${0:A:h}/.."
SRC=$PWD
NOTARY=1; [[ "${1:-}" == --no-notary ]] && NOTARY=0
NAME=$(awk -F': *' '/^ *PRODUCT_NAME:/ {print $2; exit}' project.yml)
PREFIX=${PREFIX:-$(awk -F' *= *' '/^VELVANE_BUNDLE_PREFIX/ {print $2; exit}' Config/Base.xcconfig)}
TEAM=$(awk -F' *= *' '/^DEVELOPMENT_TEAM/ {print $2; exit}' Config/Local.xcconfig 2>/dev/null || true)
VERSION=$(awk -F' *= *' '/^MARKETING_VERSION/ {print $2; exit}' Config/Base.xcconfig)
[[ -n "$TEAM" ]] || { echo "! set DEVELOPMENT_TEAM in Config/Local.xcconfig"; exit 1; }
(( NOTARY == 0 )) || : ${NOTARY_PROFILE:?set NOTARY_PROFILE to your notarytool keychain profile}
WORK=build/publish
APP=$WORK/Build/Products/Release/$NAME.app
rm -rf "${WORK:?}" dist; mkdir -p "$WORK" dist

echo "→ building $NAME $VERSION ($PREFIX)"
xcodegen generate --quiet 2>/dev/null || true
xcodebuild -project "$NAME.xcodeproj" -scheme "$NAME" -configuration Release -derivedDataPath "$WORK" \
  VELVANE_BUNDLE_PREFIX="$PREFIX" DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="Developer ID Application" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
  OTHER_CODE_SIGN_FLAGS="--timestamp" ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES \
  OTHER_SWIFT_FLAGS="\$(inherited) -file-prefix-map $SRC=." OTHER_CFLAGS="\$(inherited) -ffile-prefix-map=$SRC=." \
  build > "$WORK/build.log" 2>&1 \
  || { grep -E "error:" "$WORK/build.log" | head -5; echo "! build failed, see $WORK/build.log"; exit 1; }

# the build must carry the prefix asked for, never a developer's local one from Config/Local.xcconfig
built=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")
[[ -n "$PREFIX" && "$built" == "$PREFIX" ]] || { echo "! the app is $built, not $PREFIX"; exit 1; }
echo "→ checking the signature"
codesign --verify --deep --strict --verbose=1 "$APP"
lipo -info "$APP/Contents/MacOS/$NAME"
for b in "$APP" "$APP"/Contents/Library/LoginItems/*.app "$APP"/Contents/PlugIns/*.appex; do
  ents=$(codesign -d --entitlements - "$b" 2>/dev/null || true); info=$(codesign -dv "$b" 2>&1 || true)
  [[ "$ents" != *get-task-allow* ]] || { echo "! $b can be debugged: not for release"; exit 1; }
  [[ "$info" == *"(runtime)"* ]] || { echo "! $b has no hardened runtime"; exit 1; }
done

# nothing of the machine that built it: no source or build paths, no home folder (stripped, paths mapped to ".")
for m in "$APP"/Contents/MacOS/* "$APP"/Contents/Library/LoginItems/*.app/Contents/MacOS/* "$APP"/Contents/PlugIns/*.appex/Contents/MacOS/*; do
  for leak in "$SRC" "$HOME"; do
    n=$(LC_ALL=C grep -a -c -F -- "$leak" "$m" || true)
    [[ "$n" == 0 ]] || { echo "! ${m:t} contains $leak ($n times)"; exit 1; }
  done
done

notarize() {  # notarize <file> <log name>
  local out=$WORK/$2.txt
  xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait --timeout 30m | tee "$out"
  if ! grep -q "status: Accepted" "$out"; then
    local id=$(awk '/^  id:/ {print $2; exit}' "$out")
    [[ -n "$id" ]] && xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" "$WORK/$2-log.json" || true
    echo "! notarization of $1 failed, see $WORK/$2-log.json"; exit 1
  fi
}

if (( NOTARY )); then
  echo "→ notarizing the app"
  ditto -c -k --keepParent "$APP" "$WORK/$NAME-app.zip"
  notarize "$WORK/$NAME-app.zip" notary-app
  xcrun stapler staple "$APP"
fi

echo "→ disk image"
STAGE=$WORK/dmg; rm -rf "$STAGE"; mkdir -p "$STAGE"
ditto "$APP" "$STAGE/$NAME.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$NAME" -srcfolder "$STAGE" -ov -format UDZO "dist/$NAME.dmg" >/dev/null
IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' -v t="($TEAM)" 'index($2, "Developer ID Application") && index($2, t) {print $2; exit}')
codesign --sign "$IDENTITY" --timestamp "dist/$NAME.dmg"
if (( NOTARY )); then
  notarize "dist/$NAME.dmg" notary-dmg
  xcrun stapler staple "dist/$NAME.dmg"
  echo "→ Gatekeeper"
  spctl --assess --type execute --verbose=2 "$APP"
  spctl --assess --type open --context context:primary-signature --verbose=2 "dist/$NAME.dmg"
  xcrun stapler validate "dist/$NAME.dmg"
fi
cp "dist/$NAME.dmg" "dist/$NAME-$VERSION.dmg"
(cd dist && shasum -a 256 "$NAME.dmg" "$NAME-$VERSION.dmg" > SHA256SUMS.txt)
ls -la dist
echo "→ $NAME $VERSION ready in dist/$( (( NOTARY )) || echo ' (not notarized)')"
