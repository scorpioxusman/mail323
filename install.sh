#!/usr/bin/env sh
set -e

# Localtonet Universal Installer (POSIX sh)
# ✅ Works on: Linux (glibc + musl), Termux, BusyBox environments
# ✅ Detects architecture (x86_64 / arm64 / armv7)
# ✅ Detects libc (glibc / musl / bionic-Termux)
# ✅ Downloads the correct binary ZIP
# ✅ Extracts and installs/upgrades localtonet
# ✅ Safe to re-run: will overwrite with latest version
# ✅ 'sudo localtonet' always works (/usr/bin symlink)
#
# Usage:
#   curl -fsSL https://localtonet.com/install.sh | sh
#
# Maintainer: Localtonet

APP_NAME="localtonet"
BASE_URL="https://localtonet.com/download"

# --- Logging helpers ---
log()  { printf "\033[1;34m[%s]\033[0m %s\n" "$APP_NAME" "$*"; }
warn() { printf "\033[1;33m[%s]\033[0m %s\n" "$APP_NAME" "$*"; }
err()  { printf "\033[1;31m[%s]\033[0m %s\n" "$APP_NAME" "$*"; }

# --- Utility helpers ---
have_cmd() { command -v "$1" >/dev/null 2>&1; }

fetch() {
  URL="$1"; OUT="$2"
  if have_cmd curl; then curl -fL -o "$OUT" "$URL"
  elif have_cmd wget; then wget -O "$OUT" "$URL"
  else err "Neither curl nor wget found. Please install one and retry."; exit 1; fi
}

# --- Ensure unzip is available ---
ensure_unzip() {
  if have_cmd unzip; then return 0; fi
  if have_cmd busybox && busybox | grep -q unzip 2>/dev/null; then UNZIP_VIA_BUSYBOX="1"; return 0; fi

  warn "unzip not found; attempting to install..."
  if have_cmd apt-get; then
    (have_cmd sudo && sudo apt-get update -y || apt-get update -y) >/dev/null 2>&1 || true
    (have_cmd sudo && sudo apt-get install -y unzip || apt-get install -y unzip) >/dev/null 2>&1 || true
  elif have_cmd dnf; then   (have_cmd sudo && sudo dnf install -y unzip || dnf install -y unzip) >/dev/null 2>&1 || true
  elif have_cmd yum; then   (have_cmd sudo && sudo yum install -y unzip || yum install -y unzip) >/dev/null 2>&1 || true
  elif have_cmd apk; then   (have_cmd sudo && sudo apk add --no-cache unzip || apk add --no-cache unzip) >/dev/null 2>&1 || true
  elif have_cmd pacman; then (have_cmd sudo && sudo pacman -Sy --noconfirm unzip || pacman -Sy --noconfirm unzip) >/dev/null 2>&1 || true
  elif have_cmd zypper; then (have_cmd sudo && sudo zypper install -y unzip || zypper install -y unzip) >/dev/null 2>&1 || true
  elif have_cmd pkg; then   pkg install -y unzip >/dev/null 2>&1 || true
  fi

  if have_cmd unzip; then return 0; fi
  if have_cmd busybox && busybox | grep -q unzip 2>/dev/null; then UNZIP_VIA_BUSYBOX="1"; return 0; fi
  err "Failed to install 'unzip'. Please install manually and retry."; exit 1
}

# --- Unzip wrapper ---
do_unzip() {
  ZIP="$1"; DEST="$2"; mkdir -p "$DEST"
  if [ "${UNZIP_VIA_BUSYBOX:-}" = "1" ]; then busybox unzip -o "$ZIP" -d "$DEST" >/dev/null
  else unzip -o "$ZIP" -d "$DEST" >/dev/null; fi
}

# --- Environment detection ---
is_termux="0"
if [ -n "${PREFIX:-}" ] && [ -x "${PREFIX}/bin/pkg" ]; then is_termux="1"; fi
ARCH="$(uname -m 2>/dev/null || echo unknown)"
OS="$(uname -s 2>/dev/null | tr '[:upper:]' '[:lower:]' || echo unknown)"

detect_libc() {
  if [ "$is_termux" = "1" ]; then echo "bionic"; return; fi
  if have_cmd getconf && getconf GNU_LIBC_VERSION >/dev/null 2>&1; then echo "glibc"; return; fi
  if (ldd --version 2>&1 | grep -qi musl) || ls /lib/ld-musl-* >/dev/null 2>&1; then echo "musl"; return; fi
  echo "glibc"
}
LIBC="$(detect_libc)"

# --- Choose correct package ---
if [ "$is_termux" = "1" ]; then
  ZIP="localtonet-termux.zip"
else
  case "$ARCH" in
    x86_64|amd64)    [ "$LIBC" = "musl" ] && ZIP="localtonet-linux-musl-x64.zip"   || ZIP="localtonet-linux-x64.zip" ;;
    aarch64|arm64)   [ "$LIBC" = "musl" ] && ZIP="localtonet-linux-musl-arm64.zip" || ZIP="localtonet-linux-arm64.zip" ;;
    armv7l|armv7|armhf|arm) [ "$LIBC" = "musl" ] && ZIP="localtonet-linux-musl-arm.zip" || ZIP="localtonet-linux-arm.zip" ;;
    *) err "Unsupported architecture: $ARCH"; exit 1 ;;
  esac
fi
URL="$BASE_URL/$ZIP"

log "OS: $OS | Arch: $ARCH | Libc: $LIBC | Termux: $([ "$is_termux" = "1" ] && echo yes || echo no)"
log "Downloading: $URL"

# --- Download + extract ---
ensure_unzip
TMP_DIR="$(mktemp -d 2>/dev/null || mktemp -d -t ltn_inst_XXXXXX)"
trap 'rm -rf "$TMP_DIR"' EXIT
ZIP_FILE="$TMP_DIR/$ZIP"

fetch "$URL" "$ZIP_FILE"
do_unzip "$ZIP_FILE" "$TMP_DIR/ex"

DEB_FILE="$(find "$TMP_DIR/ex" -maxdepth 2 -type f -name '*.deb' 2>/dev/null | head -n 1)"
BIN_FILE="$(find "$TMP_DIR/ex" -maxdepth 2 -type f -name "$APP_NAME" 2>/dev/null | head -n 1)"

# --- Install ---
if [ "$is_termux" = "1" ]; then
  if [ -n "$DEB_FILE" ]; then
    log "Installing Termux package (.deb)..."
    if have_cmd pkg; then pkg install -y "$DEB_FILE" || true; fi
    if ! have_cmd "$APP_NAME" && have_cmd dpkg; then
      dpkg -i "$DEB_FILE" || true
      if have_cmd apt; then apt -f install -y || true; fi
    fi
  fi
  if ! have_cmd "$APP_NAME"; then
    if [ -n "$BIN_FILE" ]; then
      DEST="${PREFIX}/bin/${APP_NAME}"
      log "Copying binary to ${DEST}..."
      install -m 0755 "$BIN_FILE" "$DEST"
    else
      err "No installable file found (.deb or binary)."
    fi
  fi
else
  if [ -z "$BIN_FILE" ]; then err "No '$APP_NAME' binary found."; exit 1; fi

  DEST_DIR="/usr/local/bin"
  [ -d "$DEST_DIR" ] || DEST_DIR="/usr/bin"
  DEST="$DEST_DIR/$APP_NAME"

  SUDO_CMD=""
  if [ ! -w "$DEST_DIR" ] && have_cmd sudo; then SUDO_CMD="sudo"; fi

  log "Installing to $DEST ..."
  if [ -n "$SUDO_CMD" ]; then
    $SUDO_CMD install -m 0755 "$BIN_FILE" "$DEST"
  else
    install -m 0755 "$BIN_FILE" "$DEST"
  fi

  # --- sudo compatibility fix ---
  # sudo uses its own secure_path which may not include /usr/local/bin on all distros.
  # Creating a symlink in /usr/bin ensures 'sudo localtonet' always works.
  if [ "$DEST_DIR" != "/usr/bin" ] && [ -d "/usr/bin" ]; then
    SYMLINK="/usr/bin/$APP_NAME"
    log "Creating sudo-compatible symlink: $SYMLINK -> $DEST"
    if [ -n "$SUDO_CMD" ]; then
      $SUDO_CMD ln -sf "$DEST" "$SYMLINK" 2>/dev/null \
        || warn "Symlink creation skipped (non-critical; 'sudo localtonet' may require full path)"
    else
      ln -sf "$DEST" "$SYMLINK" 2>/dev/null \
        || warn "Symlink creation skipped (non-critical; 'sudo localtonet' may require full path)"
    fi
  fi

  case "$DEST" in
    "$HOME/.local/bin/"*)
      case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *)
        warn "~/.local/bin is not in PATH. Add this line to your shell profile:"
        printf '  export PATH="$HOME/.local/bin:$PATH"\n'
      esac
      ;;
  esac
fi

# --- Verify ---
if have_cmd "$APP_NAME"; then
  log "✅ Installed/Updated successfully. Version:"
  "$APP_NAME" --version || true
else
  warn "Installed but not found in PATH. Open a new shell or adjust PATH."
fi

log "Done."