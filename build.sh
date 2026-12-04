#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_BUNDLE="${HOME}/Applications/Ghostty Studio.app"
EXECUTABLE_NAME="GhosttyStudio"
LAUNCH_AGENT_LABEL="io.github.zengchuntao.ghostty-studio"
LAUNCH_AGENT_PLIST="${HOME}/Library/LaunchAgents/${LAUNCH_AGENT_LABEL}.plist"
USER_THEMES_DIR="${HOME}/.config/ghostty/themes"

INSTALL_LAUNCH_AGENT=true
MODE="install"

usage() {
    cat <<'EOF'
Usage: ./build.sh [OPTIONS]

Build, bundle, sign, and launch Ghostty Studio silently in the macOS menu bar.

Options:
  --no-launch-agent   Build, install, and launch app without registering a Login LaunchAgent
  --uninstall         Unload LaunchAgent and remove ~/Applications/Ghostty Studio.app
                      (leaves your Ghostty config and themes completely untouched)
  -h, --help          Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --no-launch-agent)
            INSTALL_LAUNCH_AGENT=false
            shift
            ;;
        --uninstall)
            MODE="uninstall"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "ERROR: Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

stop_running_app() {
    if pgrep -x "${EXECUTABLE_NAME}" >/dev/null 2>&1; then
        echo "    Stopping existing ${EXECUTABLE_NAME} instance..."
        pkill -x "${EXECUTABLE_NAME}" || true
        for _ in {1..20}; do
            if ! pgrep -x "${EXECUTABLE_NAME}" >/dev/null 2>&1; then
                break
            fi
            sleep 0.1
        done
    fi
}

if [[ "${MODE}" == "uninstall" ]]; then
    echo "==> Uninstalling Ghostty Studio..."
    GUI_DOMAIN="gui/$(id -u)"
    launchctl bootout "${GUI_DOMAIN}/${LAUNCH_AGENT_LABEL}" >/dev/null 2>&1 || true
    if [[ -f "${LAUNCH_AGENT_PLIST}" ]]; then
        rm -f "${LAUNCH_AGENT_PLIST}"
        echo "    Removed LaunchAgent ${LAUNCH_AGENT_PLIST}"
    fi
    stop_running_app
    if [[ -d "${APP_BUNDLE}" ]]; then
        rm -rf "${APP_BUNDLE}"
        echo "    Removed ${APP_BUNDLE}"
    fi
    echo "==> Uninstalled cleanly. Your Ghostty config and themes were left untouched."
    exit 0
fi

SDK_PATH="$(xcrun --show-sdk-path)"
HOST_ARCH="$(uname -m)"
TARGET_TRIPLE="${HOST_ARCH}-apple-macosx14.0"

echo "==> Building Ghostty Studio (${TARGET_TRIPLE})..."

SWIFT_FILES=()
while IFS= read -r -d '' f; do
    SWIFT_FILES+=("$f")
done < <(find "${PROJECT_DIR}/Sources" -type f -name '*.swift' -print0 | sort -z)

if [[ ${#SWIFT_FILES[@]} -eq 0 ]]; then
    echo "ERROR: No Swift source files found under ${PROJECT_DIR}/Sources" >&2
    exit 1
fi

echo "    Compiling ${#SWIFT_FILES[@]} Swift files..."
mkdir -p "${PROJECT_DIR}/.build"
BIN_OUT="${PROJECT_DIR}/.build/${EXECUTABLE_NAME}"

/usr/bin/swiftc \
    -O \
    -parse-as-library \
    -target "${TARGET_TRIPLE}" \
    -sdk "${SDK_PATH}" \
    -framework Cocoa \
    -framework SwiftUI \
    -framework Carbon \
    -framework CoreText \
    "${SWIFT_FILES[@]}" \
    -o "${BIN_OUT}"

echo "==> Assembling app bundle at ${APP_BUNDLE}..."
stop_running_app

mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"
cp "${BIN_OUT}" "${APP_BUNDLE}/Contents/MacOS/${EXECUTABLE_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${EXECUTABLE_NAME}"
cp "${PROJECT_DIR}/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"

echo "==> Ad-hoc codesigning..."
codesign --force --deep --sign - "${APP_BUNDLE}"

if [[ -d "${PROJECT_DIR}/themes" ]]; then
    echo "==> Installing bundled Termius themes (non-destructive)..."
    mkdir -p "${USER_THEMES_DIR}"
    while IFS= read -r -d '' theme_file; do
        theme_name="$(basename "${theme_file}")"
        dest="${USER_THEMES_DIR}/${theme_name}"
        if [[ ! -e "${dest}" ]]; then
            cp "${theme_file}" "${dest}"
            echo "    Installed theme: ${theme_name}"
        else
            echo "    Preserved existing theme: ${theme_name}"
        fi
    done < <(find "${PROJECT_DIR}/themes" -maxdepth 1 -type f ! -name '.*' -print0 | sort -z)
fi

if [[ "${INSTALL_LAUNCH_AGENT}" == "true" ]]; then
    echo "==> Writing LaunchAgent ${LAUNCH_AGENT_PLIST}..."
    mkdir -p "$(dirname "${LAUNCH_AGENT_PLIST}")"
    cat > "${LAUNCH_AGENT_PLIST}" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${LAUNCH_AGENT_LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>/usr/bin/open</string>
        <string>-g</string>
        <string>-a</string>
        <string>${APP_BUNDLE}</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <false/>
    <key>ProcessType</key>
    <string>Interactive</string>
</dict>
</plist>
EOF

    echo "==> Registering LaunchAgent (launchctl)..."
    GUI_DOMAIN="gui/$(id -u)"
    launchctl bootout "${GUI_DOMAIN}/${LAUNCH_AGENT_LABEL}" >/dev/null 2>&1 || true
    launchctl bootstrap "${GUI_DOMAIN}" "${LAUNCH_AGENT_PLIST}"

    for _ in {1..15}; do
        if pgrep -x "${EXECUTABLE_NAME}" >/dev/null 2>&1; then
            break
        fi
        sleep 0.1
    done
fi

if ! pgrep -x "${EXECUTABLE_NAME}" >/dev/null 2>&1; then
    echo "==> Launching Ghostty Studio in background (-g, zero focus steal)..."
    open -g -a "${APP_BUNDLE}"
    for _ in {1..30}; do
        if pgrep -x "${EXECUTABLE_NAME}" >/dev/null 2>&1; then
            break
        fi
        sleep 0.1
    done
fi

echo "==> Verifying running process..."
pgrep -fl "${EXECUTABLE_NAME}"
echo "==> Done! Ghostty Studio is installed and running cleanly."
