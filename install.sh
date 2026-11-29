#!/bin/bash
# Install brave-setup for the current user: ~/.local/bin/brave-setup (no
# administrator password), and that folder on the PATH of your shell.
#
#   curl -fsSL https://github.com/e-kotov/brave-setup/releases/latest/download/install.sh | bash
#   ./install.sh               (from a checkout: installs the brave-setup next to it)
#   ./install.sh --no-path     (do not touch shell start-up files)
#
# Environment: BRAVE_SETUP_BIN=dir (install there instead of ~/.local/bin),
# BRAVE_SETUP_URL=url (download from there instead of the latest release).
# Source and documentation: https://github.com/e-kotov/brave-setup

set -euo pipefail
tmp=""

main() {
  local bin=${BRAVE_SETUP_BIN:-$HOME/.local/bin} path_edit=1 here="" src
  case ${1:-} in
    '') ;;
    --no-path) path_edit=0 ;;
    *) echo "Unknown option: $1 (only --no-path)" >&2; exit 2 ;;
  esac
  [ "$(uname)" = Darwin ] || { echo "brave-setup is for macOS only." >&2; exit 1; }

  tmp=$(mktemp -d)
  trap '[ -z "$tmp" ] || rm -rf "$tmp"' EXIT
  # From a checkout (or a downloaded release folder): the script next to this one.
  case ${BASH_SOURCE[0]:-} in */*) here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) ;; ?*) here=$PWD ;; esac
  if [ -n "$here" ] && [ -z "${BRAVE_SETUP_URL:-}" ] && [ -f "$here/brave-setup" ] && [ -f "$here/install.sh" ]; then
    src="$here/brave-setup"
  else
    local url=${BRAVE_SETUP_URL:-https://github.com/e-kotov/brave-setup/releases/latest/download/brave-setup}
    echo "Downloading brave-setup…"
    curl -fsSL --connect-timeout 15 --max-time 120 "$url" -o "$tmp/brave-setup" ||
      { echo "Download failed: $url" >&2; exit 1; }
    src="$tmp/brave-setup"
  fi
  # It must be the brave-setup script (not an error page) and valid bash.
  head -n 2 "$src" | grep -q '^# brave-setup: ' && bash -n "$src" ||
    { echo "The downloaded file is not brave-setup; nothing was installed." >&2; exit 1; }

  mkdir -p "$bin"
  install -m 755 "$src" "$bin/brave-setup.new"
  mv -f "$bin/brave-setup.new" "$bin/brave-setup"
  echo "Installed $bin/brave-setup"

  # Already reachable as brave-setup?
  case ":$PATH:" in *":$bin:"*) echo "Run: brave-setup --help"; return 0 ;; esac
  if [ "$path_edit" = 0 ]; then
    echo "$bin is not on your PATH; run it as $bin/brave-setup"; return 0
  fi
  local shell_name; shell_name=$(basename "${SHELL:-/bin/zsh}")
  case $shell_name in
    fish)
      fish -c "fish_add_path -U '$bin'" && echo "Added $bin to fish's PATH." ;;
    zsh|bash)
      local rc="$HOME/.zprofile" line="export PATH=\"$bin:\$PATH\""
      [ "$shell_name" = zsh ] || rc="$HOME/.bash_profile"
      if [ -f "$rc" ] && grep -qxF "$line" "$rc"; then :; else
        printf '\n# brave-setup\n%s\n' "$line" >> "$rc"
        echo "Added $bin to PATH in $rc."
      fi ;;
    *) echo "Add $bin to your PATH to run brave-setup by name." ; return 0 ;;
  esac
  echo "Open a new terminal window, then run: brave-setup --help"
}

main "$@"
