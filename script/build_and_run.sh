#!/usr/bin/env bash
# build_and_run.sh -- build Cowbell, stage a proper .app bundle, and launch it.
#
# Usage:
#   ./script/build_and_run.sh          # debug build + launch
#   ./script/build_and_run.sh release  # release build + launch
#   ./script/build_and_run.sh --verify # build, stage, launch, and verify the process
#
# This mirrors the QMD menu bar app's staging approach: SwiftPM builds the
# executable, then we wrap it in a minimal Cowbell.app bundle with an
# Info.plist that sets LSUIElement=true (no Dock icon, menu-bar only) and
# copies the cowbell sound into Resources.
set -euo pipefail

CONFIG="debug"
VERIFY="no"
for arg in "$@"; do
  case "$arg" in
    release)  CONFIG="release" ;;
    --verify) VERIFY="yes" ;;
    *) echo "Unknown arg: $arg" >&2; exit 2 ;;
  esac
done

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="${ROOT}/dist"
APP="${DIST}/Cowbell.app"

echo "> Building Cowbell (${CONFIG})..."
cd "${ROOT}"
if [ "${CONFIG}" = "release" ]; then
  swift build -c release
else
  swift build
fi

EXEC_REL=".build/${CONFIG}/CowbellApp"
if [ ! -x "${ROOT}/${EXEC_REL}" ]; then
  echo "ERROR: Built executable not found at ${EXEC_REL}" >&2
  exit 1
fi

echo "> Staging ${APP} ..."
rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS"
mkdir -p "${APP}/Contents/Resources"

# Copy the executable.
cp "${ROOT}/${EXEC_REL}" "${APP}/Contents/MacOS/CowbellApp"

# Copy the Info.plist.
cp "${ROOT}/Resources/Info.plist" "${APP}/Contents/Info.plist"

# Copy the cowbell sound if it exists.
if [ -f "${ROOT}/Resources/cowbell.wav" ]; then
  cp "${ROOT}/Resources/cowbell.wav" "${APP}/Contents/Resources/cowbell.wav"
fi

# Copy a local PkgInfo (8-byte signature) for good measure.
printf 'APPL????' > "${APP}/Contents/PkgInfo"

echo "> Launching Cowbell.app ..."
# Kill any prior instance so the new build takes over the menu bar item.
pkill -x CowbellApp 2>/dev/null || true
sleep 0.3
open "${APP}"

if [ "${VERIFY}" = "yes" ]; then
  sleep 1.5
  if pgrep -x CowbellApp >/dev/null; then
    echo "OK: CowbellApp is running (pid $(pgrep -x CowbellApp))."
  else
    echo "ERROR: CowbellApp did not stay running." >&2
    exit 1
  fi
  # Also build the MCP server binary and sanity-check it.
  echo "> Verifying cowbell MCP server binary..."
  if [ -x "${ROOT}/.build/${CONFIG}/cowbell" ]; then
    echo "OK: cowbell binary present at .build/${CONFIG}/cowbell"
  else
    echo "ERROR: cowbell binary missing." >&2
    exit 1
  fi
fi

echo "> Done."
echo "  Menu bar app: ${APP}"
echo "  MCP server:   ${ROOT}/.build/${CONFIG}/cowbell"
echo ""
echo "Add to ~/.hermes/config.yaml:"
echo "  mcp_servers:"
echo "    cowbell:"
echo "      command: \"${ROOT}/.build/${CONFIG}/cowbell\""