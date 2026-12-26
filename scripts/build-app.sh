#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/Dos2Achievements.app"

cd "$ROOT"
swift test
swift build -c release --product Dos2AchievementsApp

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/release/Dos2AchievementsApp" "$APP/Contents/MacOS/Dos2Achievements"
cp "scripts/Info.plist" "$APP/Contents/Info.plist"
cp "Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"

echo "$APP"
