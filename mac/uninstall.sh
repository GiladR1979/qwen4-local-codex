#!/usr/bin/env bash
# Remove the Mac client files this repo's mac/install.sh wrote.
# Does not uninstall the Codex CLI.
set -euo pipefail

BEGIN_MARK="# BEGIN qwen-local (managed by qwen4-local-codex mac/install.sh)"
END_MARK="# END qwen-local (managed by qwen4-local-codex mac/install.sh)"

if [ "$(uname -s)" != "Darwin" ]; then
  printf 'mac/uninstall.sh: this script is for macOS.\n' >&2
  exit 1
fi

YES=0
if [ "${1-}" = "--yes" ]; then
  YES=1
fi

if [ "$YES" -ne 1 ]; then
  printf 'This removes the zsh qwen function, the managed Host entry, and the qwen-local Codex profile.\n'
  printf 'The Codex CLI stays installed. Type yes to continue: '
  IFS= read -r answer || true
  case "$answer" in
    yes|YES) ;;
    *) printf 'Stopped.\n'; exit 0 ;;
  esac
fi

remove_block() {
  local file="$1"
  local tmp
  if [ ! -f "$file" ] || ! grep -F -q "$BEGIN_MARK" "$file"; then
    return 0
  fi
  cp "$file" "$file.bak-qwen-$(date +%Y%m%d-%H%M%S)"
  tmp="$(mktemp)"
  local skipping=0
  local line
  while IFS= read -r line || [ -n "$line" ]; do
    if [ "$line" = "$BEGIN_MARK" ]; then
      skipping=1
      continue
    fi
    if [ "$skipping" -eq 1 ]; then
      if [ "$line" = "$END_MARK" ]; then
        skipping=0
      fi
      continue
    fi
    printf '%s\n' "$line" >> "$tmp"
  done < "$file"
  mv "$tmp" "$file"
  printf 'Updated %s\n' "$file"
}

remove_block "$HOME/.zshrc"
remove_block "$HOME/.ssh/config"

CODEX_DIR="${CODEX_HOME:-$HOME/.codex}"
for path in "$CODEX_DIR/qwen-local.config.toml" "$CODEX_DIR/qwen4-model.json"; do
  if [ -f "$path" ]; then
    cp "$path" "$path.bak-qwen-$(date +%Y%m%d-%H%M%S)"
    rm -f "$path"
    printf 'Removed %s (a .bak copy is next to it)\n' "$path"
  fi
done

if [ "$YES" -eq 1 ] || { printf 'Delete the Keychain item qwen-local? (y/N) '; IFS= read -r answer || true; case "$answer" in y|Y|yes|YES) true ;; *) false ;; esac; }; then
  if security delete-generic-password -s qwen-local -a "$USER" >/dev/null 2>&1; then
    printf 'Removed the Keychain item.\n'
  else
    printf 'No Keychain item named qwen-local was removed.\n'
  fi
fi

printf 'Done. Open a new terminal.\n'
