#!/bin/bash
# Install brave-setup for the current user: ~/.local/bin/brave-setup (no
# administrator password), and that folder on the PATH of your shell.
#
#   curl -fsSL https://github.com/e-kotov/brave-setup/releases/latest/download/install.sh | bash
#   ./install.sh               (from a checkout: installs the brave-setup next to it)
#   ./install.sh --no-path     (do not touch shell start-up files)
#
# Everything this creates is listed in ~/.local/share/brave-setup/install-record
# (the installed file with its checksum, the exact line added to a start-up
# file, the fish PATH entry, folders it made), so that uninstall.sh removes
# exactly that and nothing else. Running it again updates an installation it
# made; it never replaces a file it did not install.
#
# Environment: BRAVE_SETUP_BIN=dir (install there instead of ~/.local/bin),
# BRAVE_SETUP_URL=url (download from there instead of the latest release).
# Source and documentation: https://github.com/e-kotov/brave-setup

set -euo pipefail
tmp=""; new=""

main() {
  local bin=${BRAVE_SETUP_BIN:-$HOME/.local/bin} path_edit=1 here="" src
  local recdir="$HOME/.local/share/brave-setup" rec
  rec="$recdir/install-record"
  case ${1:-} in
    '') ;;
    --no-path) path_edit=0 ;;
    *) echo "Unknown option: $1 (only --no-path)" >&2; exit 2 ;;
  esac
  [ "$(uname)" = Darwin ] || die "brave-setup is for macOS only."
  case $HOME in /*) ;; *) die "HOME must be an absolute path." ;; esac
  case $bin in /*) ;; *) bin="$PWD/$bin" ;; esac
  bin=${bin%/}
  local target="$bin/brave-setup"

  tmp=$(mktemp -d)
  trap 'cleanup' EXIT
  # From a checkout (or a downloaded release folder): the script next to this one.
  case ${BASH_SOURCE[0]:-} in */*) here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) ;; ?*) here=$PWD ;; esac
  if [ -n "$here" ] && [ -z "${BRAVE_SETUP_URL:-}" ] && [ -f "$here/brave-setup" ] && [ -f "$here/install.sh" ]; then
    src="$here/brave-setup"
  else
    local url=${BRAVE_SETUP_URL:-https://github.com/e-kotov/brave-setup/releases/latest/download/brave-setup}
    echo "Downloading brave-setup…"
    curl -fsSL --connect-timeout 15 --max-time 120 "$url" -o "$tmp/brave-setup" || die "Download failed: $url"
    src="$tmp/brave-setup"
  fi
  # It must be the brave-setup script (not an error page) and valid bash.
  head -n 2 "$src" | grep -q '^# brave-setup: ' && bash -n "$src" ||
    die "The downloaded file is not brave-setup; nothing was installed."

  # An earlier installation: only the same place, and only its own file.
  local old_file="" old_sum=""
  if [ -f "$rec" ]; then
    old_file=$(sed -n 's/^file=\(.*\)	[0-9a-f]*$/\1/p' "$rec" | head -n 1)
    old_sum=$(sed -n 's/^file=.*	\([0-9a-f]*\)$/\1/p' "$rec" | head -n 1)
    [ -z "$old_file" ] || [ "$old_file" = "$target" ] ||
      die "brave-setup is already installed as $old_file. Run uninstall.sh first to install it elsewhere."
  fi
  if [ -e "$target" ] || [ -L "$target" ]; then
    [ -f "$target" ] && [ ! -L "$target" ] && [ -n "$old_sum" ] && [ "$(sum "$target")" = "$old_sum" ] ||
      die "$target exists and was not installed by this installer (or was changed since); nothing was installed."
  fi

  # The record lists every folder that did not exist before.
  local made=() d
  mkdirs() { d=$1; while [ ! -e "$d" ] && [ ! -L "$d" ]; do made+=("$d"); d=$(dirname "$d"); done; mkdir -p "$1"; }
  mkdirs "$recdir"
  [ -f "$rec" ] || : > "$rec"
  record() { grep -qxF "$1" "$rec" || printf '%s\n' "$1" >> "$rec"; }
  mkdirs "$bin"
  for d in ${made[@]+"${made[@]}"}; do record "dir=$d"; done
  new=$(mktemp "$bin/.brave-setup.XXXXXX")
  cat "$src" > "$new"; chmod 755 "$new"
  mv -f "$new" "$target"; new=""
  # The checksum, so uninstall.sh removes only this exact file.
  local tmprec; tmprec=$(mktemp "$recdir/.record.XXXXXX")
  grep -v '^file=' "$rec" > "$tmprec" || true
  printf 'file=%s\t%s\n' "$target" "$(sum "$target")" >> "$tmprec"
  mv -f "$tmprec" "$rec"
  echo "Installed $target"

  # Already reachable as brave-setup, or put on the PATH by an earlier install?
  case ":$PATH:" in *":$bin:"*) echo "Run: brave-setup --help"; return 0 ;; esac
  if grep -Eq '^(rc|fish)=' "$rec"; then echo "Open a new terminal window, then run: brave-setup --help"; return 0; fi
  if [ "$path_edit" = 0 ]; then
    echo "$bin is not on your PATH; run it as $target"; return 0
  fi
  local shell_name; shell_name=$(basename "${SHELL:-/bin/zsh}")
  case $shell_name in
    fish)
      command -v fish >/dev/null || { echo "Add $bin to your PATH to run brave-setup by name."; return 0; }
      if fish -c 'contains -- $argv[1] $fish_user_paths' "$bin"; then :
      else
        fish -c 'set -U fish_user_paths $argv[1] $fish_user_paths' "$bin"
        record "fish=$bin"
        echo "Added $bin to fish's PATH."
      fi ;;
    zsh|bash)
      # The file this shell reads at login: zsh ~/.zprofile; bash the first of
      # ~/.bash_profile, ~/.bash_login, ~/.profile (creating ~/.bash_profile
      # would stop bash from reading an existing ~/.profile).
      local rc="$HOME/.zprofile" f
      if [ "$shell_name" = bash ]; then
        rc="$HOME/.bash_profile"
        for f in "$HOME/.bash_profile" "$HOME/.bash_login" "$HOME/.profile"; do
          if [ -e "$f" ] || [ -L "$f" ]; then rc=$f; break; fi
        done
      fi
      local line; line="export PATH=$(quote "$bin"):\"\$PATH\""
      if [ -L "$rc" ] || { [ -e "$rc" ] && [ ! -f "$rc" ]; }; then
        echo "$rc is not a plain file, so it was not changed. Add this line to it yourself:"
        echo "  $line"; return 0
      fi
      # nonl: the file did not end with a line break (the block's first
      # line break ends its last line; uninstall takes it off again).
      local nonl=0
      [ -e "$rc" ] || record "created=$rc"
      [ ! -s "$rc" ] || [ -z "$(tail -c 1 "$rc")" ] || nonl=1
      printf '\n# brave-setup\n%s\n' "$line" >> "$rc"
      record "rc=$rc	$line	$nonl"
      echo "Added $bin to PATH in $rc." ;;
    *) echo "Add $bin to your PATH to run brave-setup by name." ; return 0 ;;
  esac
  echo "Open a new terminal window, then run: brave-setup --help"
}

die() { echo "$*" >&2; exit 1; }
# Single-quoted for the shell, whatever the path contains.
quote() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }
sum() { shasum -a 256 < "$1" | cut -d' ' -f1; }
cleanup() { [ -z "$new" ] || rm -f -- "$new"; [ -z "$tmp" ] || rm -rf -- "$tmp"; }

main "$@"
