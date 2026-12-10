#!/usr/bin/env bash
# Mac client for a Qwen server running on a Windows PC.
# Stores the API key in the Keychain, writes a Codex CLI profile, and adds a zsh qwen function.
# Bash 3.2 compatible (the bash that ships with macOS).
set -euo pipefail

BEGIN_MARK="# BEGIN qwen-local (managed by qwen4-local-codex mac/install.sh)"
END_MARK="# END qwen-local (managed by qwen4-local-codex mac/install.sh)"

usage() {
  cat <<'EOF'
Usage: mac/install.sh [options]

  --host HOST          Tailscale name or 100.x address of the PC. Repeat for backups.
  --windows-user NAME  Windows account for SSH (the name from whoami, after the \).
  --key-file PATH      API key file from the PC. If omitted, you are prompted.
  --port N             Server port. Default 8090.
  --context N          Must match the PC. Default 131072 (the tested length).
  --ssh-alias NAME     SSH config host alias. Default pc.
  --skip-ssh           Do not write ~/.ssh/config.
  --non-interactive    Fail instead of prompting. Requires --host, --windows-user
                       (unless --skip-ssh), and --key-file.
  --install-codex      If the Codex CLI is missing, run the official install script.
  -h, --help           Show this help.

The tested Mac client used env_key and the Keychain. This script does not write
an auth command. Do not copy the Mac profile onto the Windows PC.
EOF
}

die() {
  printf 'mac/install.sh: %s\n' "$1" >&2
  exit 1
}

NONINTERACTIVE=0
SKIP_SSH=0
INSTALL_CODEX=0
PORT=8090
CONTEXT=131072
SSH_ALIAS="pc"
KEY_FILE=""
WINDOWS_USER=""
hosts=()

while [ $# -gt 0 ]; do
  case "$1" in
    --host)
      [ $# -ge 2 ] || die "--host needs a value"
      hosts+=("$2")
      shift 2
      ;;
    --windows-user)
      [ $# -ge 2 ] || die "--windows-user needs a value"
      WINDOWS_USER="$2"
      shift 2
      ;;
    --key-file)
      [ $# -ge 2 ] || die "--key-file needs a path"
      KEY_FILE="$2"
      shift 2
      ;;
    --port)
      [ $# -ge 2 ] || die "--port needs a number"
      PORT="$2"
      shift 2
      ;;
    --context)
      [ $# -ge 2 ] || die "--context needs a number"
      CONTEXT="$2"
      shift 2
      ;;
    --ssh-alias)
      [ $# -ge 2 ] || die "--ssh-alias needs a name"
      SSH_ALIAS="$2"
      shift 2
      ;;
    --skip-ssh)
      SKIP_SSH=1
      shift
      ;;
    --non-interactive)
      NONINTERACTIVE=1
      shift
      ;;
    --install-codex)
      INSTALL_CODEX=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "unknown option: $1"
      ;;
  esac
done

if [ "$(uname -s)" != "Darwin" ]; then
  die "this script is for macOS. On Windows, run install.ps1."
fi
if [ "$(id -u)" -eq 0 ]; then
  die "run this as your normal user so the key goes into your login Keychain."
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEMPLATE_JSON="$ROOT/templates/models.json"
TEMPLATE_TOML="$ROOT/templates/qwen-local.mac.config.toml"
[ -f "$TEMPLATE_JSON" ] || die "missing $TEMPLATE_JSON. Run this from a full copy of the repo."
[ -f "$TEMPLATE_TOML" ] || die "missing $TEMPLATE_TOML. Run this from a full copy of the repo."

case "$PORT" in
  ''|*[!0-9]*) die "port must be a number" ;;
esac
if [ "$PORT" -lt 1 ] || [ "$PORT" -gt 65535 ]; then
  die "port must be from 1 to 65535"
fi
case "$CONTEXT" in
  ''|*[!0-9]*) die "context must be a number" ;;
esac
if [ "$CONTEXT" -lt 4096 ]; then
  die "context must be at least 4096"
fi
case "$SSH_ALIAS" in
  ''|*[!A-Za-z0-9_-]*) die "ssh alias may contain only letters, numbers, dash, and underscore" ;;
esac

prompt() {
  # $1 prompt, $2 default (optional)
  local answer
  if [ "$NONINTERACTIVE" -eq 1 ]; then
    printf '%s' "${2-}"
    return
  fi
  if [ -n "${2-}" ]; then
    printf '%s [%s]: ' "$1" "$2" >&2
  else
    printf '%s: ' "$1" >&2
  fi
  IFS= read -r answer || true
  if [ -z "$answer" ]; then
    printf '%s' "${2-}"
  else
    printf '%s' "$answer"
  fi
}

confirm() {
  # $1 prompt, $2 default y or n
  local answer default_hint
  if [ "$NONINTERACTIVE" -eq 1 ]; then
    if [ "${2-n}" = "y" ]; then
      return 0
    fi
    return 1
  fi
  if [ "${2-n}" = "y" ]; then
    default_hint="Y/n"
  else
    default_hint="y/N"
  fi
  printf '%s (%s) ' "$1" "$default_hint" >&2
  IFS= read -r answer || true
  if [ -z "$answer" ]; then
    if [ "${2-n}" = "y" ]; then
      return 0
    fi
    return 1
  fi
  case "$answer" in
    y|Y|yes|YES) return 0 ;;
    *) return 1 ;;
  esac
}

if ! command -v codex >/dev/null 2>&1; then
  printf 'The Codex CLI was not found. The tested version was 0.175.\n'
  printf 'Official macOS install (it downloads a script from OpenAI):\n'
  printf '  curl -fsSL https://chatgpt.com/codex/install.sh | sh\n'
  if [ "$INSTALL_CODEX" -eq 1 ] || confirm "Run that install command now?" n; then
    curl -fsSL https://chatgpt.com/codex/install.sh | sh
  fi
  if ! command -v codex >/dev/null 2>&1; then
    printf 'Codex is still not on PATH. The profile will be written anyway.\n'
    printf 'Open a new terminal after installing Codex, then type qwen.\n'
  fi
fi

if [ "${#hosts[@]}" -eq 0 ]; then
  if [ "$NONINTERACTIVE" -eq 1 ]; then
    die "--host is required in non-interactive mode"
  fi
  printf 'Enter the PC Tailscale name or its 100.x address.\n'
  printf 'The Windows firewall allows this port only from Tailscale (100.64.0.0/10).\n'
  printf 'A normal home-network address will not connect.\n'
  one="$(prompt "PC host")"
  [ -n "$one" ] || die "a host is required"
  hosts+=("$one")
  extra="$(prompt "Another host, or press Enter to skip")"
  if [ -n "$extra" ]; then
    hosts+=("$extra")
  fi
fi

host_list=""
for h in "${hosts[@]}"; do
  case "$h" in
    ''|*[!A-Za-z0-9._-]*) die "host contains a character this script will not write into the shell function: $h" ;;
  esac
  host_list="$host_list \"$h\""
done

if [ "$SKIP_SSH" -eq 0 ] && [ -z "$WINDOWS_USER" ]; then
  if [ "$NONINTERACTIVE" -eq 1 ]; then
    die "--windows-user is required unless you pass --skip-ssh"
  fi
  printf 'On the PC, in PowerShell, run whoami. Use the part after the backslash.\n'
  WINDOWS_USER="$(prompt "Windows account name")"
  [ -n "$WINDOWS_USER" ] || die "the Windows account name is required for SSH"
fi
if [ -n "$WINDOWS_USER" ]; then
  case "$WINDOWS_USER" in
    *$'\n'*|*'#'*) die "the Windows account name cannot contain a newline or #" ;;
  esac
fi

key=""
if [ -n "$KEY_FILE" ]; then
  [ -f "$KEY_FILE" ] || die "key file not found: $KEY_FILE"
  key="$(tr -d ' \r\n' < "$KEY_FILE")"
else
  if [ "$NONINTERACTIVE" -eq 1 ]; then
    die "--key-file is required in non-interactive mode"
  fi
  printf 'Paste the API key from the PC (api-key.txt). It will not be shown.\n' >&2
  IFS= read -rs key || true
  printf '\n' >&2
fi
[ -n "$key" ] || die "the API key is empty"
case "$key" in
  *$'\n'*) die "the API key contains a newline" ;;
esac
if [ "${#key}" -lt 16 ]; then
  die "the API key is too short"
fi

printf 'Saving the API key in the login Keychain (service qwen-local).\n'
security add-generic-password -U -s qwen-local -a "$USER" -w "$key"

if [ "$CONTEXT" -eq 131072 ]; then
  COMPACT=110000
else
  COMPACT=$((CONTEXT - 21072))
  if [ "$COMPACT" -lt 4096 ]; then
    COMPACT=$((CONTEXT - 1024))
  fi
  printf 'Auto-compact is %s. Only 110000 at context 131072 was tested.\n' "$COMPACT"
  printf 'Other sizes keep the same 21072-token gap and were not measured.\n'
  printf 'The PC server context and this profile must match.\n'
fi

CODEX_DIR="${CODEX_HOME:-$HOME/.codex}"
mkdir -p "$CODEX_DIR"
CATALOG="$CODEX_DIR/qwen4-model.json"
PROFILE="$CODEX_DIR/qwen-local.config.toml"

if [ -f "$CATALOG" ]; then
  cp "$CATALOG" "$CATALOG.bak-$(date +%Y%m%d-%H%M%S)"
fi
awk -v ctx="$CONTEXT" -v compact="$COMPACT" '
  /"context_window"/ { sub(/[0-9]+/, ctx) }
  /"max_context_window"/ { sub(/[0-9]+/, ctx) }
  /"auto_compact_token_limit"/ { sub(/[0-9]+/, compact) }
  { print }
' "$TEMPLATE_JSON" > "$CATALOG"

if [ -f "$PROFILE" ]; then
  cp "$PROFILE" "$PROFILE.bak-$(date +%Y%m%d-%H%M%S)"
fi
catalog_toml="$CATALOG"
base_url="http://127.0.0.1:${PORT}/v1"
# sed delimiter is | . Reject it in the path.
case "$catalog_toml$base_url" in
  *'|'*) die "the Codex path contains |, which this installer cannot substitute safely" ;;
esac
sed \
  -e "s|__CATALOG_JSON__|$catalog_toml|g" \
  -e "s|__BASE_URL__|$base_url|g" \
  -e "s|__CONTEXT__|$CONTEXT|g" \
  -e "s|__COMPACT__|$COMPACT|g" \
  "$TEMPLATE_TOML" > "$PROFILE"
printf 'Wrote %s\n' "$PROFILE"
printf 'Wrote %s\n' "$CATALOG"

if [ -f "$CODEX_DIR/config.toml" ] && grep -q 'model_providers.qwen-local' "$CODEX_DIR/config.toml"; then
  printf 'Your main Codex config already mentions qwen-local.\n'
  printf 'This Mac profile uses env_key and does not use an auth command.\n'
  printf 'If Codex says the provider has both, keep only one of them.\n'
fi

replace_block() {
  local file="$1"
  local block_file="$2"
  local tmp skipping line
  tmp="$(mktemp)"
  if [ -f "$file" ] && grep -F -q "$BEGIN_MARK" "$file"; then
    skipping=0
    : > "$tmp"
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
    printf '\n' >> "$tmp"
    cat "$block_file" >> "$tmp"
    mv "$tmp" "$file"
  else
    rm -f "$tmp"
    mkdir -p "$(dirname "$file")"
    if [ -s "$file" ]; then
      printf '\n' >> "$file"
    else
      : >> "$file"
    fi
    cat "$block_file" >> "$file"
  fi
}

block_file="$(mktemp)"
{
  printf '%s\n' "$BEGIN_MARK"
  cat <<EOF
qwen() {
  local key host url h code port
  key="\$(security find-generic-password -s qwen-local -a "\$USER" -w 2>/dev/null)" || {
    echo "qwen: API key not found in Keychain (service qwen-local)."
    return 1
  }
  port="\${QWEN_PORT:-$PORT}"
  host=""
  for h in \${QWEN_HOST:-}$host_list; do
    [ -z "\$h" ] && continue
    code="\$(curl -s -m 3 -o /dev/null -w "%{http_code}" -H "Authorization: Bearer \${key}" "http://\${h}:\${port}/v1/models" || true)"
    if [ "\$code" = "200" ]; then
      host="\$h"
      break
    fi
    if [ "\$code" = "401" ]; then
      echo "qwen: \${h} answered, but the API key was rejected."
      return 1
    fi
  done
  if [ -z "\$host" ]; then
    echo "qwen: the PC did not answer on port \${port}."
    echo "Check Tailscale, that the PC is awake, and that the Qwen server is running."
    return 1
  fi
  url="http://\${host}:\${port}/v1"
  QWEN_API_KEY="\$key" codex --profile qwen-local -c "model_providers.qwen-local.base_url=\\"\$url\\"" "\$@"
}
EOF
  printf '%s\n' "$END_MARK"
} > "$block_file"

ZSHRC="$HOME/.zshrc"
if [ -f "$ZSHRC" ]; then
  cp "$ZSHRC" "$ZSHRC.bak-qwen-$(date +%Y%m%d-%H%M%S)"
fi
replace_block "$ZSHRC" "$block_file"
rm -f "$block_file"
printf 'Updated %s\n' "$ZSHRC"

if [ "$SKIP_SSH" -eq 0 ]; then
  mkdir -p "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"
  key_path="$HOME/.ssh/id_ed25519"
  if [ ! -f "$key_path" ]; then
    if confirm "Create an SSH key at $key_path with no passphrase?" y; then
      ssh-keygen -t ed25519 -f "$key_path" -N "" -C "qwen-mac"
      printf 'Public key (add this on the PC if the Windows installer did not already):\n'
      cat "$key_path.pub"
      printf '\n'
    else
      printf 'No key was created. Generate one with:\n'
      printf '  ssh-keygen -t ed25519 -f %s\n' "$key_path"
    fi
  fi
  ssh_block="$(mktemp)"
  {
    printf '%s\n' "$BEGIN_MARK"
    printf 'Host %s\n' "$SSH_ALIAS"
    printf '  HostName %s\n' "${hosts[0]}"
    printf '  User %s\n' "$WINDOWS_USER"
    if [ -f "$key_path" ]; then
      printf '  IdentityFile %s\n' "$key_path"
    fi
    printf '%s\n' "$END_MARK"
  } > "$ssh_block"
  SSH_CONFIG="$HOME/.ssh/config"
  if [ -f "$SSH_CONFIG" ] && ! grep -F -q "$BEGIN_MARK" "$SSH_CONFIG"; then
    if grep -E "^[[:space:]]*Host[[:space:]]+${SSH_ALIAS}([[:space:]]|\$)" "$SSH_CONFIG" >/dev/null 2>&1; then
      printf 'Left %s alone because Host %s already exists outside the managed block.\n' "$SSH_CONFIG" "$SSH_ALIAS"
      rm -f "$ssh_block"
    else
      cp "$SSH_CONFIG" "$SSH_CONFIG.bak-qwen-$(date +%Y%m%d-%H%M%S)"
      replace_block "$SSH_CONFIG" "$ssh_block"
      chmod 600 "$SSH_CONFIG"
      rm -f "$ssh_block"
      printf 'Updated %s (Host %s).\n' "$SSH_CONFIG" "$SSH_ALIAS"
    fi
  else
    if [ -f "$SSH_CONFIG" ]; then
      cp "$SSH_CONFIG" "$SSH_CONFIG.bak-qwen-$(date +%Y%m%d-%H%M%S)"
    fi
    replace_block "$SSH_CONFIG" "$ssh_block"
    chmod 600 "$SSH_CONFIG"
    rm -f "$ssh_block"
    printf 'Updated %s (Host %s).\n' "$SSH_CONFIG" "$SSH_ALIAS"
  fi
fi

printf '\nDone.\n'
printf 'Open a new terminal and type:  qwen\n'
printf 'The function tries the PC, then runs:  codex --profile qwen-local\n'
if [ "$SKIP_SSH" -eq 0 ]; then
  printf 'SSH, after the PC has your public key:  ssh %s\n' "$SSH_ALIAS"
  printf 'Inside that session:  tm    then    qwen\n'
fi
