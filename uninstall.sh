#!/bin/bash
# Uninstall brave-setup: removes exactly what install.sh created, as listed in
# ~/.local/share/brave-setup/install-record, and nothing else:
#   - the brave-setup file it installed, only if it is still exactly that file
#     (same checksum);
#   - the lines it added to a shell start-up file ("# brave-setup" and the
#     recorded PATH line right after it), only if both are unchanged and the
#     file is still a plain file;
#   - the folder it added to fish's PATH;
#   - a start-up file or folder, only if install.sh created it and it is now
#     empty;
#   - the record itself, once everything in it is gone.
# Brave and its profiles are not touched; profiles made with brave-setup stay.
#
#   curl -fsSL https://github.com/e-kotov/brave-setup/releases/latest/download/uninstall.sh | bash
#   ./uninstall.sh
# Source and documentation: https://github.com/e-kotov/brave-setup

set -euo pipefail

main() {
  case $HOME in /*) ;; *) echo "HOME must be an absolute path." >&2; exit 1 ;; esac
  local recdir="$HOME/.local/share/brave-setup" rec kept=0 key val
  rec="$recdir/install-record"
  [ -f "$rec" ] || { echo "Nothing to uninstall: no install record at $rec."; exit 0; }

  while IFS='=' read -r key val; do
    case $key in
      file)
        local path=${val%	*} want=${val##*	}
        case $path in /*) ;; *) echo "Left $path: not an absolute path."; kept=1; continue ;; esac
        if [ ! -e "$path" ] && [ ! -L "$path" ]; then :
        elif [ -f "$path" ] && [ ! -L "$path" ] && [ "$(shasum -a 256 < "$path" | cut -d' ' -f1)" = "$want" ]; then
          rm -f -- "$path"; echo "Removed $path"
        else
          echo "Left $path: it was changed after installation."; kept=1
        fi ;;
      rc)
        # "rc=FILE<tab>LINE<tab>NONL": the block install.sh appended to FILE
        # (a blank line, "# brave-setup", LINE); nothing else is removed.
        local file line nonl t
        IFS=$'\t' read -r file line nonl <<< "$val"
        [ -e "$file" ] || [ -L "$file" ] || continue
        if [ -L "$file" ] || [ ! -f "$file" ]; then
          echo "Left $file: it is no longer a plain file; remove the brave-setup lines yourself."; kept=1; continue
        fi
        t=$(mktemp)
        BS_LINE=$line awk '
          { l[++n] = $0 }
          END {
            want = ENVIRON["BS_LINE"]
            for (i = 1; i < n; i++)
              if (!drop[i] && l[i] == "# brave-setup" && l[i + 1] == want) {
                drop[i] = drop[i + 1] = 1
                if (i > 1 && l[i - 1] == "" && !drop[i - 1]) drop[i - 1] = 1
              }
            for (i = 1; i <= n; i++) if (!drop[i]) printf "%s%s", (k++ ? "\n" : ""), l[i]
            # The original had no final line break if the block was appended
            # to such a file and is still at its end.
            if (k && endnl && !(nonl == 1 && drop[n])) printf "\n"
          }' nonl="${nonl:-0}" endnl="$([ -z "$(tail -c 1 "$file")" ] && echo 1 || echo 0)" "$file" > "$t"
        if cmp -s "$t" "$file"; then
          echo "Left $file: the brave-setup lines were changed or are gone."
        else
          cat "$t" > "$file"; echo "Removed the brave-setup PATH lines from $file"
        fi
        rm -f -- "$t" ;;
      fish)
        if command -v fish >/dev/null 2>&1; then
          fish -c 'if set -l i (contains -i -- $argv[1] $fish_user_paths); set -U -e fish_user_paths[$i]; end' "$val"
          echo "Removed $val from fish's PATH"
        else
          echo "Left $val in fish's PATH: fish was not found. Run this again where fish is on the PATH."; kept=1
        fi ;;
      created)
        # A start-up file install.sh created, now empty again.
        if [ -f "$val" ] && [ ! -L "$val" ] && [ ! -s "$val" ]; then rm -f -- "$val"; echo "Removed empty $val"; fi ;;
    esac
  done < <(grep -Ev '^(dir|created)=' "$rec" || true; grep -E '^created=' "$rec" || true)

  # Folders install.sh created, deepest first, each only if now empty. The
  # record's own folder is among them; the record goes first unless kept.
  local dirs; dirs=$(sed -n 's/^dir=//p' "$rec" | awk '{ print length, $0 }' | sort -rn | cut -d' ' -f2-)
  [ "$kept" = 1 ] || rm -f -- "$rec"
  while IFS= read -r val; do
    case $val in /*) ;; *) continue ;; esac
    [ -d "$val" ] && [ ! -L "$val" ] || continue
    if [ -z "$(ls -A "$val")" ]; then rmdir -- "$val"; echo "Removed empty folder $val"
    elif [ "$kept" = 0 ]; then echo "Left $val: it contains other files."; fi
  done <<< "$dirs"
  if [ "$kept" = 0 ]; then
    echo "brave-setup is uninstalled. Open a new terminal window for the PATH change."
  else
    echo "Some things were left as they are (see above); the record stays at $rec."
  fi
}

main "$@"
