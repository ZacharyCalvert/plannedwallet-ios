#!/bin/sh
set -eu

# Xcode Cloud runs this script from ci_scripts/ immediately after cloning the repository.
REPO_ROOT="${CI_PRIMARY_REPOSITORY_PATH:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$REPO_ROOT"

# Ensure Homebrew is on PATH (Apple Silicon & Intel macOS runners)
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

if ! command -v xcodegen >/dev/null 2>&1; then
    echo "Installing XcodeGen via Homebrew..."
    HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 brew install xcodegen
fi

# Supply Xcode Cloud's team ID and auto-incrementing build number via gitignored Local.xcconfig
# so PWTeamID, automatic signing, and matching App/Widget CFBundleVersion resolve cleanly.
if [ ! -f "$REPO_ROOT/Local.xcconfig" ] && { [ -n "${CI_TEAM_ID:-}" ] || [ -n "${CI_BUILD_NUMBER:-}" ]; }; then
    : > "$REPO_ROOT/Local.xcconfig"
    if [ -n "${CI_TEAM_ID:-}" ]; then
        echo "DEVELOPMENT_TEAM = ${CI_TEAM_ID}" >> "$REPO_ROOT/Local.xcconfig"
        echo "CODE_SIGN_STYLE = Automatic" >> "$REPO_ROOT/Local.xcconfig"
    fi
    if [ -n "${CI_BUILD_NUMBER:-}" ]; then
        echo "CURRENT_PROJECT_VERSION = ${CI_BUILD_NUMBER}" >> "$REPO_ROOT/Local.xcconfig"
    fi
fi

echo "Generating PlannedWallet.xcodeproj..."
xcodegen generate

plutil -lint \
    PlannedWallet/Info.plist \
    PlannedWallet/PlannedWallet.entitlements \
    PlannedWallet/PrivacyInfo.xcprivacy \
    PlannedWalletWidget/Info.plist \
    PlannedWalletWidget/PlannedWalletWidget.entitlements \
    PlannedWalletWidget/PrivacyInfo.xcprivacy

echo "Xcode Cloud post-clone setup complete."
