#!/usr/bin/env bash
set -Eeuo pipefail

API_URL="https://api.github.com/repos/ParadevAI/Paradev/releases/latest"

APPIMAGE="$HOME/Applications/Paradev-x86_64.AppImage"
PATCH_DIR="$HOME/Applications/paradev-patched"
APP_RUN="$PATCH_DIR/squashfs-root/AppRun"
APP_DIR="$HOME/.local/share/applications"
ICON_DIR="$HOME/.local/share/icons/hicolor"

CLI="$(command -v paradev || true)"

log() {
  printf '\033[1;36m[Paradev Installer]\033[0m %s\n' "$1"
}

fail() {
  printf '\033[1;31m[ERROR]\033[0m %s\n' "$1" >&2
  exit 1
}

for cmd in curl jq file find grep head npm; do
  command -v "$cmd" >/dev/null 2>&1 ||
    fail "Required command not found: $cmd"
done

[[ -n "$CLI" && -x "$CLI" ]] ||
  fail "Paradev CLI not found in PATH."

mkdir -p "$HOME/Applications" "$APP_DIR"

log "CLI found: $CLI"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

log "Checking latest stable release..."

RELEASE_JSON="$(
  curl -fsSL \
    -H "Accept: application/vnd.github+json" \
    "$API_URL"
)" || fail "Cannot retrieve GitHub release."

TAG="$(jq -r '.tag_name // empty' <<< "$RELEASE_JSON")"

[[ "$TAG" =~ ^desktop-v[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
  fail "Unexpected stable release tag: $TAG"

VERSION="${TAG#desktop-v}"

ASSET_URL="$(
  jq -r '
    [.assets[]
      | select(.name | test("^paradev-[0-9].*-x86_64\\.AppImage$"))
    ][0].browser_download_url // empty
  ' <<< "$RELEASE_JSON"
)"

[[ "$ASSET_URL" == https://github.com/ParadevAI/Paradev/releases/download/* ]] ||
  fail "Linux x86_64 AppImage not found."

log "Latest stable version: $VERSION"
log "Downloading Paradev Desktop..."

DOWNLOAD_TMP="$TMP_DIR/Paradev-x86_64.AppImage"

curl -fL --retry 3 "$ASSET_URL" -o "$DOWNLOAD_TMP" ||
  fail "Download failed."

[[ -s "$DOWNLOAD_TMP" ]] ||
  fail "Downloaded AppImage is empty."

file "$DOWNLOAD_TMP" | grep -qi 'ELF' ||
  fail "Downloaded file does not appear to be a valid AppImage."

chmod 755 "$DOWNLOAD_TMP"
mv -f "$DOWNLOAD_TMP" "$APPIMAGE"

log "Paradev Desktop downloaded."

log "Extracting original application icon..."

ICON_SOURCE=""

if (
  cd "$TMP_DIR"
  "$APPIMAGE" --appimage-extract >/dev/null 2>&1
); then
  ROOT="$TMP_DIR/squashfs-root"

  if [[ -e "$ROOT/.DirIcon" ]]; then
    ICON_SOURCE="$(readlink -f "$ROOT/.DirIcon" || true)"
  fi

  if [[ -z "$ICON_SOURCE" || ! -f "$ICON_SOURCE" ]]; then
    ICON_SOURCE="$(
      find "$ROOT" -type f \
        \( -iname '*.png' -o -iname '*.svg' -o -iname '*.xpm' \) \
        | grep -Ei '/(icons?|pixmaps?)/' \
        | head -n 1 || true
    )"
  fi
fi

curl -fsSL "https://raw.githubusercontent.com/crc137/paradev/main/logo.png" -o "$TMP_DIR/logo.png" && ICON_SOURCE="$TMP_DIR/logo.png" || true

ICON_VALUE="applications-development"

if [[ -n "$ICON_SOURCE" && -f "$ICON_SOURCE" ]]; then
  MIME="$(file --brief --mime-type "$ICON_SOURCE")"

  case "$MIME" in
    image/svg+xml)
      EXT="svg"
      SIZE_DIR="scalable/apps"
      ;;
    image/x-xpixmap)
      EXT="xpm"
      SIZE_DIR="256x256/apps"
      ;;
    image/vnd.microsoft.icon|image/x-icon)
      EXT="ico"
      SIZE_DIR="256x256/apps"
      ;;
    image/png)
      EXT="png"
      SIZE_DIR="256x256/apps"
      ;;
    *)
      EXT=""
      SIZE_DIR=""
      ;;
  esac

  if [[ -n "$EXT" ]]; then
    ICON_TARGET_DIR="$ICON_DIR/$SIZE_DIR"
    ICON_TARGET="$ICON_TARGET_DIR/paradev-desktop.$EXT"

    mkdir -p "$ICON_TARGET_DIR"
    cp "$ICON_SOURCE" "$ICON_TARGET"

    ICON_VALUE="$ICON_TARGET"

    log "Original application icon installed."
  else
    log "Unsupported icon format; using system icon."
  fi
else
  log "Original icon unavailable; using system icon."
fi

log "Patching expo-device-hub (Mobile tab fix)..."

HUB_CLI="resources/app.asar.unpacked/node_modules/expo-device-hub/dist/server/cli.mjs"
[[ -f "$TMP_DIR/squashfs-root/$HUB_CLI" ]] || fail "Bundled expo-device-hub not found."
npm install --prefix "$PATCH_DIR/edh" expo-device-hub@latest || fail "Cannot install expo-device-hub."
rm -rf "$PATCH_DIR/squashfs-root" && mv "$TMP_DIR/squashfs-root" "$PATCH_DIR/"
echo "import '$PATCH_DIR/edh/node_modules/expo-device-hub/dist/server/cli.mjs'" > "$PATCH_DIR/squashfs-root/$HUB_CLI"

log "Creating Paradev CLI launcher..."

cat > "$APP_DIR/paradev-cli.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Paradev CLI
GenericName=AI Coding Agent CLI
Comment=Command your fleet of coding agents
Exec=$CLI
TryExec=$CLI
Icon=utilities-terminal
Terminal=true
Categories=Development;
StartupNotify=true
EOF

log "Creating Paradev Desktop launcher..."

cat > "$APP_DIR/paradev-desktop.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Paradev Desktop
GenericName=AI Coding Agent Workspace
Comment=Manage AI coding agents and workspaces
Exec=$APP_RUN
TryExec=$APP_RUN
Icon=$ICON_VALUE
$(grep -h -m1 "^StartupWMClass=" "$PATCH_DIR"/squashfs-root/*.desktop || true)
Terminal=false
Categories=Development;IDE;
StartupNotify=true
EOF

chmod 755 \
  "$APP_DIR/paradev-cli.desktop" \
  "$APP_DIR/paradev-desktop.desktop"

OLD_LAUNCHER="$APP_DIR/paradev.desktop"

if [[ -f "$OLD_LAUNCHER" ]] &&
   grep -q 'Command your fleet of coding agents' "$OLD_LAUNCHER"; then
  rm "$OLD_LAUNCHER"
  log "Removed previous Paradev launcher."
fi

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$APP_DIR" 2>/dev/null || true
fi

log "Installation completed."
log "Desktop version: $VERSION"
log "CLI launcher: $APP_DIR/paradev-cli.desktop"
log "Desktop launcher: $APP_DIR/paradev-desktop.desktop"
log "AppImage: $APPIMAGE"
log "Patched app: $APP_RUN"
