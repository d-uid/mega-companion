#!/bin/bash
# build.sh — builds MegaPet.app from Sources + Resources
# Usage:
#   ./build.sh           # build the app
#   ./build.sh test      # build and run unit tests
#   ./build.sh run       # build and launch
#   ./build.sh clean     # remove build artifacts
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="MegaPet"
APP_BUNDLE="$ROOT/$APP_NAME.app"
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
SWIFT="$(xcrun -f swiftc)"
DEPLOY_TARGET="14.0"

cmd="${1:-build}"

clean() {
    rm -rf "$APP_BUNDLE" "$ROOT/build/test_bin" "$ROOT/build/test_objects"
    echo "cleaned $APP_BUNDLE"
}

build_app() {
    echo "building $APP_NAME.app..."
    rm -rf "$APP_BUNDLE"
    mkdir -p "$APP_BUNDLE/Contents/MacOS"
    mkdir -p "$APP_BUNDLE/Contents/Resources/Sprites"

    # Compile Swift sources
    "$SWIFT" \
        -target arm64-apple-macosx${DEPLOY_TARGET} \
        -sdk "$SDK_PATH" \
        -O \
        -framework AppKit \
        -framework CoreGraphics \
        -framework Vision \
        -o "$APP_BUNDLE/Contents/MacOS/$APP_NAME" \
        "$ROOT/Sources/"*.swift

    # Copy resources
    cp "$ROOT/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
    cp "$ROOT/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
    cp "$ROOT/Resources/Sprites/"*.png "$APP_BUNDLE/Contents/Resources/Sprites/"

    # Ad-hoc codesign so macOS will let it run.
    codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null

    echo "built $APP_BUNDLE"
}

run_tests() {
    echo "building + running tests..."
    mkdir -p "$ROOT/build"
    local test_bin="$ROOT/build/test_bin"

    # Compile non-main app sources alongside the test files. We exclude
    # main.swift and AppDelegate.swift (they assume an NSApp.run loop).
    # The runner entry point is Tests/TestMain.swift.
    local sources=(
        "$ROOT/Sources/Geometry.swift"
        "$ROOT/Sources/CartoonCat.swift"
        "$ROOT/Sources/PetController.swift"
        "$ROOT/Sources/PetView.swift"
        "$ROOT/Sources/PetWindow.swift"
        "$ROOT/Sources/WindowTracker.swift"
        "$ROOT/Sources/SettingsWindowController.swift"
        "$ROOT/Tests/MiniTest.swift"
        "$ROOT/Tests/GeometryTests.swift"
        "$ROOT/Tests/CartoonCatTests.swift"
        "$ROOT/Tests/PetViewTests.swift"
        "$ROOT/Tests/PetControllerTests.swift"
        "$ROOT/Tests/TestMain.swift"
    )

    "$SWIFT" \
        -target arm64-apple-macosx${DEPLOY_TARGET} \
        -sdk "$SDK_PATH" \
        -framework AppKit \
        -framework CoreGraphics \
        -framework Vision \
        -o "$test_bin" \
        "${sources[@]}"

    # Run the bundled MiniTest runner.
    "$test_bin"
}

case "$cmd" in
    build)  build_app ;;
    clean)  clean ;;
    run)    build_app; open "$APP_BUNDLE" ;;
    test)   run_tests ;;
    *)      echo "unknown command: $cmd" >&2; exit 2 ;;
esac
