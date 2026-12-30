#!/usr/bin/env bash
set -euo pipefail

# Folio - macOS Native HTML Editor .app Packager
# Usage: ./scripts/build_app.sh [debug|release] [--install]

CONFIG="release"
INSTALL_APP=0

for arg in "$@"; do
    case "$arg" in
        --install)
            INSTALL_APP=1
            ;;
        debug|release)
            CONFIG="$arg"
            ;;
        *)
            echo "Warning: Unknown argument '$arg'" >&2
            ;;
    esac
done

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$PROJECT_ROOT/dist"
APP_BUNDLE="$DIST_DIR/Folio.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

echo "=========================================="
echo "Building Folio ($CONFIG) ..."
echo "=========================================="

cd "$PROJECT_ROOT"

# 1. Compile SwiftPM targets
swift build -c "$CONFIG"

BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
EXECUTABLE="$BIN_DIR/FolioApp"
RESOURCE_BUNDLE="$BIN_DIR/Folio_FolioApp.bundle"

if [ ! -f "$EXECUTABLE" ]; then
    echo "Error: Executable not found at $EXECUTABLE" >&2
    exit 1
fi

# 2. Assemble .app bundle structure
echo "Assembling $APP_BUNDLE ..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS" "$RESOURCES"

cp "$EXECUTABLE" "$MACOS/Folio"
chmod +x "$MACOS/Folio"

# 3. Copy SwiftPM resources
if [ -d "$RESOURCE_BUNDLE" ]; then
    echo "Copying resource bundle from $RESOURCE_BUNDLE ..."
    cp -R "$RESOURCE_BUNDLE" "$RESOURCES/"
fi

# 4. Generate PkgInfo
echo -n "APPL????" > "$CONTENTS/PkgInfo"

# 5. Generate Info.plist
cat <<'EOF' > "$CONTENTS/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>zh-Hans</string>
    </array>
    <key>CFBundleExecutable</key>
    <string>Folio</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.folio.htmleditor</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Folio</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 Folio. All rights reserved.</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>HTML Document</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.html</string>
            </array>
            <key>NSDocumentClass</key>
            <string>FolioApp.HTMLDocument</string>
        </dict>
    </array>
</dict>
</plist>
EOF

# 6. Generate modern squircle AppIcon.icns
echo "Generating application icon AppIcon.icns ..."
swift "$PROJECT_ROOT/scripts/generate_icon.swift" "$RESOURCES/AppIcon.icns"

# 7. Ad-hoc codesign
echo "Applying ad-hoc code signature ..."
codesign --force --deep --sign - "$APP_BUNDLE"

# 8. Verify signature
echo "Verifying code signature ..."
codesign --verify --deep --strict "$APP_BUNDLE"

echo "=========================================="
echo "✔ Successfully built: $APP_BUNDLE"
echo "=========================================="

# 9. Optional install to /Applications
if [ "$INSTALL_APP" -eq 1 ]; then
    TARGET_APP="/Applications/Folio.app"
    echo ""
    echo "=========================================="
    echo "Installing to $TARGET_APP ..."
    echo "=========================================="

    if pgrep -x "Folio" >/dev/null 2>&1; then
        echo "Notice: Folio is currently running. Please restart Folio after installation to use the new version."
    fi

    rm -rf "$TARGET_APP"
    ditto "$APP_BUNDLE" "$TARGET_APP"

    echo "Verifying installed copy signature ..."
    codesign --verify --deep --strict "$TARGET_APP"

    LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    if [ -x "$LSREGISTER" ]; then
        "$LSREGISTER" -f "$TARGET_APP" || true
    fi

    echo "=========================================="
    echo "✔ Successfully installed: /Applications/Folio.app"
    echo "=========================================="
fi
