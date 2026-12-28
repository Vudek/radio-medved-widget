#!/usr/bin/env bash
# Verifies that the release APK is a universal build for phones, tablets,
# Android TV / Google TV and exposes the media notification + Quick Settings tile.
set -euo pipefail

APK="${1:-android/app/build/outputs/apk/release/app-release.apk}"
if [[ ! -f "$APK" ]]; then
    echo "APK not found: $APK" >&2
    exit 1
fi

SDK_ROOT="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
AAPT2="${AAPT2:-}"
if [[ -z "$AAPT2" && -n "$SDK_ROOT" ]]; then
    AAPT2="$(find "$SDK_ROOT/build-tools" -type f -name aapt2 2>/dev/null | sort -V | tail -n 1 || true)"
fi
if [[ -z "$AAPT2" || ! -x "$AAPT2" ]]; then
    echo "aapt2 not found (set AAPT2 or ANDROID_HOME)" >&2
    exit 1
fi

BADGING="$("$AAPT2" dump badging "$APK")"
TREE="$("$AAPT2" dump xmltree "$APK" --file AndroidManifest.xml)"

check() {
    local pattern="$1"
    local text="$2"
    local label="$3"
    if ! grep -qE "$pattern" <<<"$text"; then
        echo "Missing Android target marker: $label" >&2
        exit 1
    fi
    echo "ok: $label"
}

check "package: name='ru.radiomedved\.app'" "$BADGING" "package ru.radiomedved.app"
check "leanback-launchable-activity: name='ru\.radiomedved\.app\.MainActivity'" "$BADGING" "Android TV Leanback launcher activity"
check "uses-feature-not-required: name='android\.software\.leanback'" "$BADGING" "optional leanback feature"
check "uses-feature-not-required: name='android\.hardware\.touchscreen'" "$BADGING" "optional touchscreen feature"
check "application:.*banner='res/" "$BADGING" "Android TV banner"
check "LEANBACK_LAUNCHER" "$TREE" "LEANBACK_LAUNCHER category"
check "resizeableActivity\(0x[0-9a-f]+\)=true" "$TREE" "resizeable activity (tablets / foldables)"
check "RadioTileService" "$TREE" "Quick Settings tile service"
check "android\.service\.quicksettings\.action\.QS_TILE" "$TREE" "Quick Settings tile intent filter"
check "androidx\.media3\.session\.MediaSessionService" "$TREE" "Media3 MediaSessionService (notification / media tray)"
check "uses-permission: name='android\.permission\.CHANGE_WIFI_MULTICAST_STATE'" "$BADGING" "LAN Sync Wi-Fi multicast permission"
check "uses-permission: name='android\.permission\.REQUEST_INSTALL_PACKAGES'" "$BADGING" "in-app update install permission (REQUEST_INSTALL_PACKAGES)"

echo "Android APK verification passed: phones, tablets and Android TV are supported."
