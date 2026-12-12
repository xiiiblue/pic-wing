#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="0.5.0"
BUILD_NUMBER="8"
UNIVERSAL_DMG=false
BUILD_ARGS=(-c release)

if [[ "$#" -eq 1 && "$1" == "--universal-dmg" ]]; then
    UNIVERSAL_DMG=true
    BUILD_ARGS+=(--arch arm64 --arch x86_64)
elif [[ "$#" -ne 0 ]]; then
    printf '用法：%s [--universal-dmg]\n' "$0" >&2
    exit 2
fi

DIST_DIR="$ROOT_DIR/dist"
mkdir -p "$DIST_DIR"
DMG_NAME="PicWing-v$VERSION-macOS-universal.dmg"
if "$UNIVERSAL_DMG" && [[ -e "$DIST_DIR/$DMG_NAME" || -L "$DIST_DIR/$DMG_NAME" ]]; then
    printf '已存在同名镜像，保留原文件。请先移走旧镜像或更新版本号。\n%s\n' "$DIST_DIR/$DMG_NAME" >&2
    exit 1
fi

swift build "${BUILD_ARGS[@]}" --product PicWing
BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"

STAGE_DIR="$(mktemp -d "$DIST_DIR/.picwing-package.XXXXXX")"
trap 'rm -r "$STAGE_DIR"' EXIT
APP_DIR="$STAGE_DIR/PicWing.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_DIR/PicWing" "$MACOS_DIR/PicWing"
chmod +x "$MACOS_DIR/PicWing"
for language in en zh-Hans; do
    source="$ROOT_DIR/Sources/PicWingCore/Resources/$language.lproj"
    plutil -lint "$source/Localizable.strings"
    mkdir "$RESOURCES_DIR/$language.lproj"
    cp "$source/Localizable.strings" "$RESOURCES_DIR/$language.lproj/"
done
cp "$ROOT_DIR/LICENSE" "$RESOURCES_DIR/LICENSE"
mkdir "$RESOURCES_DIR/Licenses"
cp "$ROOT_DIR/.build/checkouts/swift-markdown/LICENSE.txt" "$RESOURCES_DIR/Licenses/Swift-Markdown-LICENSE.txt"
cp "$ROOT_DIR/.build/checkouts/swift-markdown/NOTICE.txt" "$RESOURCES_DIR/Licenses/Swift-Markdown-NOTICE.txt"
cp "$ROOT_DIR/.build/checkouts/swift-cmark/COPYING" "$RESOURCES_DIR/Licenses/Swift-CMark-COPYING"

ICONSET_DIR="$STAGE_DIR/PicWing.iconset"
xcrun swiftc -parse-as-library "$ROOT_DIR/Sources/PicWingApp/Views/PicWingArtwork.swift" \
    "$ROOT_DIR/Scripts/generate-icon.swift" -o "$STAGE_DIR/generate-icon"
"$STAGE_DIR/generate-icon" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>zh-Hans</string>
    </array>
    <key>CFBundleExecutable</key>
    <string>PicWing</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.picwing.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>PicWing</string>
    <key>CFBundleDisplayName</key>
    <string>PicWing</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

codesign --force --sign - --timestamp=none "$APP_DIR"
codesign --verify --deep --strict --all-architectures "$APP_DIR"

# 使用实际交付的程序检查语言选择和资源查找，不能依赖.build中的资源。
"$MACOS_DIR/PicWing" --help -AppleLanguages '(en)' | grep -q "Run a demo"
"$MACOS_DIR/PicWing" --help -AppleLanguages '(zh-Hans)' | grep -q "演示模式"

if "$UNIVERSAL_DMG"; then
    xcrun lipo -archs "$MACOS_DIR/PicWing" | tr ' ' '\n' | sort | diff - <(printf 'arm64\nx86_64\n')
    DMG_ROOT="$STAGE_DIR/disk-image"
    mkdir "$DMG_ROOT"
    ditto "$APP_DIR" "$DMG_ROOT/PicWing.app"
    ln -s /Applications "$DMG_ROOT/Applications"
    hdiutil create -quiet -srcfolder "$DMG_ROOT" -volname "PicWing" -fs HFS+ -format UDZO "$STAGE_DIR/$DMG_NAME"
    hdiutil verify -quiet "$STAGE_DIR/$DMG_NAME"
fi

DEST_APP="$DIST_DIR/PicWing.app"
BACKUP_APP="$STAGE_DIR/previous.app"
if [[ -e "$DEST_APP" ]]; then
    mv "$DEST_APP" "$BACKUP_APP"
fi
if ! mv "$APP_DIR" "$DEST_APP"; then
    if [[ -e "$BACKUP_APP" ]]; then
        mv "$BACKUP_APP" "$DEST_APP"
    fi
    exit 1
fi
printf '已生成 %s\n' "$DEST_APP"
if "$UNIVERSAL_DMG"; then
    # 镜像与临时文件位于同一卷，使用硬链接防止并行打包时覆盖同名产物。
    ln "$STAGE_DIR/$DMG_NAME" "$DIST_DIR/$DMG_NAME"
    printf '已生成 %s\n' "$DIST_DIR/$DMG_NAME"
fi
