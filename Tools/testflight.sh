#!/bin/sh
# Archive the app (Release) and upload it to App Store Connect for TestFlight. Run ON THE MAC, from its git clone
# (~/Documents/GitHub/PigTV-Swift), over plain SSH: no keychain password. The archive is unsigned
# (CODE_SIGNING_ALLOWED=NO); the export signs it with Apple's cloud-managed distribution certificate, authorised by an
# App Store Connect API key, and creates the profiles it needs (the Top Shelf extension, the App Group). As Piggyback does.
#
#   sh Tools/testflight.sh tvos|ios|both            archive and upload
#   sh Tools/testflight.sh tvos|ios|both --archive  archive only (checks the Release build)
#   sh Tools/testflight.sh tvos|ios|both --export   archive and cloud-sign into build/testflight/<platform>, no upload
#
# Needs an App Store Connect API key with the **Admin** role (an App Manager key fails with "Cloud signing permission
# error"), from the environment or ~/.pigtv-testflight.env (chmod 600); the names are in .env.example. The .p8 stays in
# ~/.appstoreconnect/private_keys/ on the Mac: never in the repository or a chat.
# An upload refuses unless the full run (`sh Tools/mac-gate.sh release`, all three devices) passed for exactly this commit
# and these files: it leaves ~/pigtv-build/release-passed. For a fix-only version (x.y.z, z above 0) `mac-gate.sh light` does
# too: it leaves light-passed, and itself refuses any other version or a change that needs everything. The app is built from a private copy of the commit, made for this
# upload and checked against the fingerprint that run tested, so nothing done in the clone meanwhile can get in, and two
# runs of this script share nothing. The pass must still stand when the archive is sent. There is no bypass.
# --archive and --export upload nothing, so they need only a clean tree.
# The build number is the project's (Tools/bump-build.sh); every upload needs a new one.
set -eu
cd "$(dirname "$0")/.."
WHICH="${1:-both}"
MODE="${2:-}"
case "$MODE" in ""|--archive|--export) ;; *) echo "usage: sh Tools/testflight.sh tvos|ios|both [--archive|--export]" >&2; exit 2 ;; esac
need="run 'sh Tools/mac-gate.sh release' (or 'light' for a fix-only version) on a clean, committed tree, then try again"
command -v git >/dev/null 2>&1 && git rev-parse --git-dir >/dev/null 2>&1 \
    || { echo "testflight: this is not a git checkout, so the tested commit cannot be known: use the Mac's clone, then $need" >&2; exit 1; }
[ -z "$(git status --porcelain --untracked-files=no)" ] \
    || { echo "testflight: uncommitted changes: commit them, then $need" >&2; exit 1; }
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer  # the one Tools/mac-gate.sh tests with
CLONE="$(pwd)"
COMMIT="$(git rev-parse HEAD)"
TREE="$(git rev-parse "$COMMIT^{tree}")"
passed() {
    [ -n "$MODE" ] && return 0
    P_COMMIT=""; P_TREE=""; P_XCODE=""
    for P_RECORD in light-passed release-passed; do
        if [ -f "$HOME/pigtv-build/$P_RECORD" ]; then read -r P_COMMIT P_TREE P_XCODE _ < "$HOME/pigtv-build/$P_RECORD" || true; fi
    done
    [ "$P_COMMIT" = "$COMMIT" ] && [ "$P_TREE" = "$TREE" ] \
        || { echo "testflight: the full run has not passed for this commit: $need" >&2; exit 1; }
    [ "$P_XCODE" = "$(xcodebuild -version | tr ' \n' '__')" ] \
        || { echo "testflight: the tests ran with another Xcode ($P_XCODE): $need" >&2; exit 1; }
}
passed
# One thing at a time on the Mac: a gate run started meanwhile would withdraw the pass while this sends (it takes the same
# lock first), and compete for the machine.
LOCK="$HOME/pigtv-build/gate.lock"
if [ -z "$MODE" ]; then
    mkdir "$LOCK" 2>/dev/null || { echo "testflight: a gate run has the Mac ($(cat "$LOCK/owner" 2>/dev/null)): try again after it. If nothing is running there any more: rm -rf $LOCK" >&2; exit 1; }
    trap 'rm -rf "$LOCK"' EXIT
    echo "testflight $COMMIT $(date -u +%FT%TZ)" > "$LOCK/owner"
    passed
fi
[ -f "$HOME/.pigtv-testflight.env" ] && . "$HOME/.pigtv-testflight.env"
: "${PIGTV_TEAM_ID:?set PIGTV_TEAM_ID}" "${PIGTV_ASC_KEY_ID:?set PIGTV_ASC_KEY_ID}" "${PIGTV_ASC_ISSUER_ID:?set PIGTV_ASC_ISSUER_ID}" "${PIGTV_ASC_KEY_PATH:?set PIGTV_ASC_KEY_PATH}"
[ -f "$PIGTV_ASC_KEY_PATH" ] || { echo "testflight: no API key file at PIGTV_ASC_KEY_PATH" >&2; exit 1; }
AUTH="-allowProvisioningUpdates -authenticationKeyPath $PIGTV_ASC_KEY_PATH -authenticationKeyID $PIGTV_ASC_KEY_ID -authenticationKeyIssuerID $PIGTV_ASC_ISSUER_ID"
BUILD="$(git show "$COMMIT:PigTV.xcodeproj/project.pbxproj" | sed -n 's/.*CURRENT_PROJECT_VERSION = \([0-9]*\);.*/\1/p' | grep -vx 1 | sort -u)"
[ "$(printf '%s\n' "$BUILD" | grep -c .)" -eq 1 ] || { echo "testflight: the app targets disagree on the build number: run Tools/bump-build.sh" >&2; exit 1; }
WORK="$(mktemp -d "${TMPDIR:-/tmp}/pigtv-upload.XXXXXX")"
trap 'rm -rf "$WORK"; [ -n "$MODE" ] || rm -rf "$LOCK"' EXIT
mkdir "$WORK/src" "$WORK/out"
git archive "$COMMIT" | tar -x -C "$WORK/src"
cd "$WORK/src"
[ "$(find . \( -type f -o -type l \) -print0 | sh Tools/tree-id.sh)" = "$TREE" ] \
    || { echo "testflight: the copy to build is not the commit's files" >&2; exit 1; }
OUT="$WORK/out"
OPTIONS="$OUT/ExportOptions.plist"
cp Tools/ExportOptions-AppStore.plist "$OPTIONS"
/usr/libexec/PlistBuddy -c "Add :teamID string $PIGTV_TEAM_ID" "$OPTIONS"
[ "$MODE" = "--export" ] && /usr/libexec/PlistBuddy -c "Set :destination export" "$OPTIONS"

# The archive (its symbols are needed to read a crash) and an --export's result stay in the clone's build/testflight/.
keep() {
    mkdir -p "$CLONE/build/testflight"
    rm -rf "$CLONE/build/testflight/$1"
    mv "$OUT/$1" "$CLONE/build/testflight/$1"
}
one() {
    platform="$1"; name="$2"
    echo "== archive $name, build $BUILD ($(echo "$COMMIT" | cut -c1-8)), unsigned"
    xcodebuild -quiet -project PigTV.xcodeproj -scheme PigTV -configuration Release -destination "generic/platform=$platform" \
        -archivePath "$OUT/PigTV-$name.xcarchive" -derivedDataPath "$WORK/dd" DEVELOPMENT_TEAM="$PIGTV_TEAM_ID" CODE_SIGNING_ALLOWED=NO archive
    # An unsigned archive carries no entitlements, so the export would sign the app and Top Shelf without the App Group
    # they share (15 Nov 2026: groups None). An ad-hoc signature (no certificate, no keychain) puts them back; the export
    # replaces it with the cloud signature and keeps them. Extensions first, then the app that contains them.
    app="$OUT/PigTV-$name.xcarchive/Products/Applications/PigTV.app"
    for ext in "$app"/PlugIns/*.appex; do
        # Only the Top Shelf shares the App Group; the iOS alert extension has no entitlements of its own.
        case "$ext" in
            */PigTVTopShelf.appex) [ -d "$ext" ] && codesign --force --sign - --entitlements PigTVTopShelf/PigTVTopShelf.entitlements "$ext" ;;
            *) if [ -d "$ext" ]; then codesign --force --sign - "$ext"; fi ;;
        esac
    done
    # The iPhone and iPad app also has the alerts' entitlements (the export turns Apple's test service into the real one).
    case "$platform" in
        iOS) codesign --force --sign - --entitlements PigTV/PigTV-iOS.entitlements "$app" ;;
        *) codesign --force --sign - --entitlements PigTV/PigTV.entitlements "$app" ;;
    esac
    if [ "$MODE" = "--archive" ]; then keep "PigTV-$name.xcarchive"; return 0; fi
    passed
    if [ "$MODE" = "--export" ]; then echo "== cloud-sign $name (no upload)"; else echo "== cloud-sign and upload $name"; fi
    # shellcheck disable=SC2086
    xcodebuild -exportArchive -archivePath "$OUT/PigTV-$name.xcarchive" -exportOptionsPlist "$OPTIONS" -exportPath "$OUT/$name" $AUTH
    keep "PigTV-$name.xcarchive"
    if [ "$MODE" = "--export" ]; then keep "$name"; fi
}

case "$WHICH" in
    tvos) one tvOS tvOS ;;
    ios)  one iOS iOS ;;
    both) one tvOS tvOS; one iOS iOS ;;
    *) echo "usage: sh Tools/testflight.sh tvos|ios|both [--archive|--export]" >&2; exit 2 ;;
esac
case "$MODE" in
    --archive) echo "== archived, not uploaded" ;;
    --export) echo "== cloud-signed into build/testflight, not uploaded" ;;
    *) echo "== done: App Store Connect processes an upload in 10-30 minutes, then it appears under TestFlight" ;;
esac
