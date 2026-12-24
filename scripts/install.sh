#!/bin/bash
# ══════════════════════════════════════════════════════════════════════
# claude-lynceus — installer
# Copies the statusline script and configures ~/.claude/settings.json
#
# Usage:
#   bash scripts/install.sh [--replace-statusline]
#
# --replace-statusline  replace another tool's statusLine without asking
#
# Exit codes: 0 done, 1 failed, 2 another tool's statusLine was kept because
# there was no terminal to ask on
# ══════════════════════════════════════════════════════════════════════
set -euo pipefail

# ── Colors ────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
RESET='\033[0m'

info()  { printf "${CYAN}ℹ${RESET}  %b\n" "$1"; }
ok()    { printf "${GREEN}✔${RESET}  %b\n" "$1"; }
warn()  { printf "${YELLOW}⚠${RESET}  %b\n" "$1"; }
fail()  { printf "${RED}✖${RESET}  %b\n" "$1"; exit 1; }

# ── Options ───────────────────────────────────────────────────────────
REPLACE_STATUSLINE=false
for arg in "$@"; do
  case "$arg" in
    --replace-statusline) REPLACE_STATUSLINE=true ;;
    *) fail "알 수 없는 옵션: ${arg//\\/\\\\} (사용법: bash scripts/install.sh [--replace-statusline])" ;;
  esac
done

# ── Resolve paths ─────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(dirname "$SCRIPT_DIR")"
SOURCE_SCRIPT="$PLUGIN_ROOT/scripts/statusline.sh"

CLAUDE_DIR="$HOME/.claude"
DEST_SCRIPT="$CLAUDE_DIR/lynceus-statusline.sh"
SETTINGS_FILE="$CLAUDE_DIR/settings.json"

# Script names used by older releases, cleaned up on install
LEGACY_SCRIPTS=(
  "$CLAUDE_DIR/session-statusline.sh"
  "$CLAUDE_DIR/claude-lynceusline.sh"
)

echo ""
printf "${BOLD}📊 Claude Lynceus — Installer${RESET}\n"
echo "────────────────────────────────────────────"
echo ""

# ── Step 1: Check dependencies ────────────────────────────────────────
info "의존성을 확인하고 있습니다..."

HAS_JQ=false
HAS_PYTHON=false
if command -v jq &>/dev/null; then
  ok "jq 설치 확인됨"
  HAS_JQ=true
else
  warn "jq가 설치되어 있지 않습니다"
  echo ""
  # Run it instead of only looking it up: on macOS /usr/bin/python3 exists
  # even when the developer tools behind it are missing.
  if python3 -c 'import json' &>/dev/null; then
    HAS_PYTHON=true
    echo "   jq 대신 Python 3를 사용하는 경량 모드로 설치합니다."
    echo "   (표시되는 내용은 같습니다)"
  else
    warn "Python 3도 사용할 수 없습니다"
    echo "   jq와 Python 3 중 하나가 있어야 상태 바가 표시됩니다."
    echo "   하나를 설치한 뒤 이 스크립트를 다시 실행하세요."
  fi
  echo ""
  echo "   jq 설치 방법:"
  echo "     macOS  : brew install jq"
  echo "     Ubuntu : sudo apt-get install jq"
  echo "     Arch   : sudo pacman -S jq"
  echo ""
fi

# ── Step 2: Ensure ~/.claude exists ───────────────────────────────────
if [ ! -d "$CLAUDE_DIR" ]; then
  mkdir -p "$CLAUDE_DIR"
  ok "~/.claude 디렉토리 생성됨"
else
  ok "~/.claude 디렉토리 확인됨"
fi

# ── Step 3: Copy statusline script ────────────────────────────────────
info "스테이터스라인 스크립트를 복사합니다..."

if [ ! -f "$SOURCE_SCRIPT" ]; then
  fail "statusline.sh를 찾을 수 없습니다: $SOURCE_SCRIPT"
fi

if [ "$HAS_JQ" = true ]; then
  cp "$SOURCE_SCRIPT" "$DEST_SCRIPT"
else
  cp "$PLUGIN_ROOT/scripts/statusline-lite.sh" "$DEST_SCRIPT"
fi

chmod +x "$DEST_SCRIPT"
ok "스크립트 복사 완료 → $DEST_SCRIPT"

# ── Step 4: Ask for Claude nickname (optional) ────────────────────────
echo ""
info "Claude 계정 닉네임을 설정하시겠습니까?"
echo "   (설정하면 git 이름 대신 닉네임이 표시됩니다)"
echo "   (건너뛰려면 Enter를 누르세요)"
echo ""
printf "   닉네임: "
read -r NICK_INPUT || echo ""  # no input (EOF) counts as skipping

# read already trims surrounding whitespace; drop control characters
NICK_INPUT=$(printf '%s' "$NICK_INPUT" | LC_ALL=C tr -d '\000-\037\177')
# Escaped for use inside a JSON string
NICK_JSON=$(printf '%s' "$NICK_INPUT" | LC_ALL=C sed 's/[\\"]/\\&/g')

if [ -z "$NICK_INPUT" ]; then
  info "닉네임 입력 안 함 → 기존 닉네임이 없으면 git 이름 또는 시스템 이름이 표시됩니다"
fi

# ── Step 5: Update settings.json ──────────────────────────────────────
info "settings.json을 업데이트합니다..."

# refreshInterval keeps the rate-limit and PR segments current while the
# session sits idle, since those change without an assistant message.
STATUSLINE_CONFIG='{
  "type": "command",
  "command": "~/.claude/lynceus-statusline.sh",
  "padding": 1,
  "refreshInterval": 10
}'

# Follow symlinks to the real file, so that replacing it keeps the link.
# Done by hand because readlink -f is not available on every macOS.
resolve_link() {
  local path="$1" link depth=0
  while [ -L "$path" ]; do
    depth=$((depth + 1))
    [ "$depth" -le 40 ] || return 1
    link=$(readlink "$path") || return 1
    case "$link" in
      /*) path="$link" ;;
      *)  path="$(dirname "$path")/$link" ;;
    esac
  done
  printf '%s\n' "$path"
}

# A command that only runs our script, optionally through a shell
OURS_RE='^\s*((\S*/)?env\s+)?((\S*/)?(ba|z)?sh\s+)?((\S*/)?lynceus-statusline|\S*/\.claude/(session-statusline|claude-lynceusline))\.sh\s*$'
# A command that uses our script along with something else
MIXED_RE='(^|[/\s])(lynceus-statusline|\.claude/(session-statusline|claude-lynceusline))\.sh(?![\w.])'

# Print whose statusLine the settings hold (ours, mixed, other or none) and,
# on a second line, its command (or the whole value if it has none) with
# control characters replaced. Fails unless the file holds exactly one JSON
# object. uninstall.sh uses the same rules.
inspect_settings() {
  if [ "$HAS_JQ" = true ]; then
    jq -rs --arg home "$HOME" --arg ours "$OURS_RE" --arg mixed "$MIXED_RE" '
      if length == 1 and (.[0] | type) == "object" then .[0]
      else error("settings.json is not a single JSON object") end
      | .statusLine as $sl
      | ($sl | if type == "object" and (.command | type) == "string"
          then .command else null end) as $raw
      | (if $raw == null then null
         else $raw | split($home) | join("~") | gsub("[\"\u0027]"; "") end) as $cmd
      | (if $sl == null then "none"
         elif $cmd == null then "other"
         elif ($cmd | test($ours)) then "ours"
         elif ($cmd | test($mixed)) then "mixed"
         else "other" end),
        ((if ($raw // "") == "" then ($sl | tojson) else $raw end)
          | gsub("[\\p{Cc}\\p{Cf}]"; "?"))
    ' "$SETTINGS_TARGET"
  else
    python3 -I - "$SETTINGS_TARGET" "$HOME" "$OURS_RE" "$MIXED_RE" << 'PY'
import json, re, sys, unicodedata
try:
    path, home, ours, mixed = sys.argv[1:]
    with open(path, encoding="utf-8") as f:
        settings = json.load(f)
    if not isinstance(settings, dict):
        raise ValueError("settings.json is not a JSON object")
    status_line = settings.get("statusLine")
    raw = status_line.get("command") if isinstance(status_line, dict) else None
    owner = "none" if status_line is None else "other"
    if isinstance(raw, str):
        command = re.sub("[\"']", "", raw.replace(home, "~"))
        if re.search(ours, command):
            owner = "ours"
        elif re.search(mixed, command):
            owner = "mixed"
    if not isinstance(raw, str) or not raw:
        raw = json.dumps(status_line, ensure_ascii=False, separators=(",", ":"))
    shown = "".join("?" if unicodedata.category(c) in ("Cc", "Cf") else c for c in raw)
    sys.stdout.buffer.write((owner + "\n" + shown + "\n").encode("utf-8", "replace"))
except Exception as e:
    sys.exit("python3: %s" % e)
PY
  fi
}

# Members to add to settings.json, for a new file and for manual guidance
print_settings_members() {
  if [ -n "$NICK_INPUT" ]; then
    printf '  "env": {\n    "CLAUDE_USER_NICK": "%s"\n  }' "$NICK_JSON"
    if [ "$KEEP_STATUSLINE" = false ]; then
      printf ','
    fi
    printf '\n'
  fi
  if [ "$KEEP_STATUSLINE" = false ]; then
    printf '%s\n' "$STATUSLINE_CONFIG" | sed -e '1s/^/  "statusLine": /' -e '2,$s/^/  /'
  fi
}

# Print the existing settings merged with ours. Fails unless the file holds
# exactly one JSON object.
merge_settings() {
  local status_line="$STATUSLINE_CONFIG"
  if [ "$KEEP_STATUSLINE" = true ]; then
    status_line=null
  fi
  if [ "$HAS_JQ" = true ]; then
    jq -s --argjson sl "$status_line" --arg nick "$NICK_INPUT" '
      if length == 1 and (.[0] | type) == "object" then .[0]
      else error("settings.json is not a single JSON object") end
      | if $sl == null then . else . + {statusLine: $sl} end
      | if $nick == "" then . else .env = (.env // {}) + {CLAUDE_USER_NICK: $nick} end
    ' "$SETTINGS_TARGET"
  else
    python3 -I - "$SETTINGS_TARGET" "$status_line" "$NICK_INPUT" << 'PY'
import json, sys
try:
    path, status_line, nick = sys.argv[1:]
    with open(path, encoding="utf-8") as f:
        settings = json.load(f)
    if not isinstance(settings, dict):
        raise ValueError("settings.json is not a JSON object")
    status_line = json.loads(status_line)
    if status_line is not None:
        settings["statusLine"] = status_line
    if nick:
        env = settings.get("env") or {}
        if not isinstance(env, dict):
            raise ValueError("env is not a JSON object")
        env["CLAUDE_USER_NICK"] = nick
        settings["env"] = env
    text = json.dumps(settings, ensure_ascii=False, indent=2, allow_nan=False)
    sys.stdout.buffer.write((text + "\n").encode("utf-8"))
except Exception as e:
    sys.exit("python3: %s" % e)
PY
  fi
}

SAVE_ERROR=""
KEEP_STATUSLINE=false  # true: leave another tool's statusLine in place
NO_INPUT=false

if ! SETTINGS_TARGET=$(resolve_link "$SETTINGS_FILE"); then
  SETTINGS_TARGET="$SETTINGS_FILE"
  SAVE_ERROR="심볼릭 링크를 따라갈 수 없습니다 (링크를 먼저 고치세요)"
elif [ -L "$SETTINGS_FILE" ]; then
  info "settings.json은 심볼릭 링크입니다 → ${SETTINGS_TARGET//\\/\\\\}"
fi
# The temp file sits next to the real file so that mv replaces it atomically
SETTINGS_TMP="${SETTINGS_TARGET}.tmp"

if [ -n "$SAVE_ERROR" ]; then
  :
elif [ -f "$SETTINGS_TARGET" ]; then
  OWNER=none
  if [ "$HAS_JQ" = false ] && [ "$HAS_PYTHON" = false ]; then
    SAVE_ERROR="jq와 Python 3가 모두 없어 기존 파일을 안전하게 수정할 수 없습니다"
  elif STATE=$(inspect_settings); then
    OWNER="${STATE%%$'\n'*}"
  else
    SAVE_ERROR="기존 파일이 올바른 JSON 객체가 아닙니다 (형식 오류를 먼저 고치세요)"
  fi

  # Another tool's statusLine is only replaced with explicit consent
  if [ "$OWNER" = other ] || [ "$OWNER" = mixed ]; then
    echo ""
    if [ "$OWNER" = mixed ]; then
      warn "이 플러그인의 스크립트를 다른 명령과 함께 쓰는 statusLine 설정이 있습니다"
    else
      warn "이 플러그인의 것이 아닌 statusLine 설정이 있습니다"
    fi
    printf '   현재 설정: %s\n' "${STATE#*$'\n'}"
    echo "   바꾸면 이 설정은 백업 파일(~/.claude/settings.json.backup.*)에만 남습니다."
    if [ "$REPLACE_STATUSLINE" = true ]; then
      info "--replace-statusline 옵션이 있어 묻지 않고 바꿉니다"
    else
      KEEP_STATUSLINE=true
      if [ -t 0 ]; then
        printf "   이 플러그인의 statusLine으로 바꾸시겠습니까? (y/N): "
        if read -r CONFIRM; then
          if [[ "$CONFIRM" =~ ^[Yy]$ ]]; then
            KEEP_STATUSLINE=false
          fi
        else
          echo ""
          NO_INPUT=true
        fi
      else
        NO_INPUT=true
      fi
    fi
    echo ""
  fi

  if [ "$KEEP_STATUSLINE" = false ] || [ -n "$NICK_INPUT" ]; then
    # Backups stay in ~/.claude even when settings.json is a symlink: they may
    # hold secrets, and the real file may live in a dotfiles repository.
    BACKUP="${SETTINGS_FILE}.backup.$(date +%Y%m%d%H%M%S)"
    if [ -e "$BACKUP" ]; then
      BACKUP="$BACKUP.$$"
    fi
    # The result goes to a temp file first, so a failure never leaves the
    # original empty or truncated.
    if ! cp "$SETTINGS_TARGET" "$BACKUP"; then
      SAVE_ERROR="기존 설정을 백업하지 못했습니다"
    else
      ok "기존 설정 백업 완료 → ${BACKUP//\\/\\\\}"
      if [ -n "$SAVE_ERROR" ]; then
        :
      elif [ ! -w "$SETTINGS_TARGET" ]; then
        SAVE_ERROR="파일에 쓰기 권한이 없습니다"
      # cp -p first so the temp file keeps the original permissions
      elif ! cp -p "$SETTINGS_TARGET" "$SETTINGS_TMP"; then
        SAVE_ERROR="파일을 쓰지 못했습니다"
      elif ! merge_settings > "$SETTINGS_TMP"; then
        SAVE_ERROR="설정을 병합하지 못했습니다"
      elif ! mv -f "$SETTINGS_TMP" "$SETTINGS_TARGET"; then
        SAVE_ERROR="파일을 쓰지 못했습니다"
      fi
    fi
  fi
elif [ -e "$SETTINGS_TARGET" ]; then
  SAVE_ERROR="일반 파일이 아닙니다"
elif ! { echo "{" && print_settings_members && echo "}"; } > "$SETTINGS_TMP" ||
  ! mv -f "$SETTINGS_TMP" "$SETTINGS_TARGET"; then
  SAVE_ERROR="파일을 쓰지 못했습니다"
fi

if [ -z "$SAVE_ERROR" ]; then
  if [ "$KEEP_STATUSLINE" = false ]; then
    ok "settings.json 업데이트 완료"
  fi
  if [ -n "$NICK_INPUT" ]; then
    ok "닉네임 설정: ${NICK_INPUT//\\/\\\\}"
  fi
else
  rm -f "$SETTINGS_TMP" || true
  warn "settings.json을 수정하지 못했습니다: $SAVE_ERROR"
  if [ -n "$NICK_INPUT" ]; then
    warn "닉네임도 저장되지 않았습니다"
  fi
  echo ""
  echo "   ~/.claude/settings.json 의 가장 바깥 { } 안에 아래 내용을 직접 추가하세요."
  echo "   (다른 항목과는 쉼표로 구분하고, 파일이 없으면 전체를 { } 로 감싸 새로 만드세요)"
  echo ""
  print_settings_members
  echo ""
  if [ "$KEEP_STATUSLINE" = false ]; then
    echo "   statusLine 이 이미 있으면 위 내용으로 바꾸세요. (다른 도구의 설정이면 바꾸기 전에 따로 적어 두세요)"
  else
    echo "   기존 statusLine 은 바꾸지 않았습니다. 바꾸려면 --replace-statusline 옵션을 붙여 다시 실행하세요."
  fi
  if [ -n "$NICK_INPUT" ]; then
    echo "   env 가 이미 있으면 그 { } 안에 CLAUDE_USER_NICK 줄만 추가하세요."
  fi
fi

# Remove scripts left behind by older releases, once nothing can still be
# pointing at them
if [ -z "$SAVE_ERROR" ] && [ "$KEEP_STATUSLINE" = false ]; then
  for legacy in "${LEGACY_SCRIPTS[@]}"; do
    if [ -f "$legacy" ]; then
      rm -f "$legacy"
      ok "이전 버전 스크립트 정리: $legacy"
    fi
  done
fi

# ── Step 6: Verify ────────────────────────────────────────────────────
echo ""
printf "${BOLD}────────────────────────────────────────────${RESET}\n"
echo ""

if [ -n "$SAVE_ERROR" ]; then
  fail "설치를 마치지 못했습니다. 스크립트는 복사했으니 위 안내대로 settings.json을 수정한 뒤 Claude Code를 재시작하세요."
elif [ "$KEEP_STATUSLINE" = true ]; then
  if [ "$NO_INPUT" = true ]; then
    warn "입력을 받을 수 없어 기존 statusLine을 바꾸지 않았습니다"
  else
    info "기존 statusLine을 그대로 두었습니다"
  fi
  echo ""
  echo "   적용됨"
  echo "   - 스크립트 복사: $DEST_SCRIPT"
  if [ -n "$NICK_INPUT" ]; then
    echo "   - 닉네임 저장: $NICK_INPUT"
  fi
  echo "   적용 안 됨"
  echo "   - statusLine: 이 플러그인의 상태 바는 아직 표시되지 않습니다"
  echo ""
  echo "   나중에 적용하려면 (기존 statusLine은 백업에만 남습니다):"
  echo "   bash \"$PLUGIN_ROOT/scripts/install.sh\" --replace-statusline"
  echo ""
  echo "   제거하려면: bash \"$PLUGIN_ROOT/scripts/uninstall.sh\""
  if [ "$NO_INPUT" = true ]; then
    exit 2
  fi
elif [ -f "$DEST_SCRIPT" ] && [ -x "$DEST_SCRIPT" ]; then
  ok "${BOLD}설치가 완료되었습니다!${RESET}"
  echo ""
  echo "   다음 단계:"
  if [ "$HAS_JQ" = false ] && [ "$HAS_PYTHON" = false ]; then
    echo "   0. jq 또는 Python 3를 설치하고 이 스크립트를 다시 실행하세요 (없으면 상태 바가 표시되지 않습니다)"
  fi
  echo "   1. Claude Code를 재시작하세요"
  echo "   2. 터미널 하단에 상태 바가 표시됩니다"
  echo ""
  if [ -n "$NICK_INPUT" ]; then
    echo "   표시 예시:"
    echo "   👤 $NICK_INPUT | 🤖 Opus 5.6 | ⚡ high | 💰 \$0.12"
    echo "   🌿 main | 📦 12,400 / 400,000 (3%)"
    echo "   ⏱️ 5h ██░░░░░░░░ 21% reset 16:06 | 7d ████░░░░░░ 41% reset 8/14 09:00"
    echo ""
    echo "   닉네임 변경: ~/.claude/settings.json 의 CLAUDE_USER_NICK 수정"
  else
    echo "   표시 예시:"
    echo "   👤 git-username | 🤖 Opus 5.6 | ⚡ high | 💰 \$0.12"
    echo "   🌿 main | 📦 12,400 / 400,000 (3%)"
    echo "   ⏱️ 5h ██░░░░░░░░ 21% reset 16:06 | 7d ████░░░░░░ 41% reset 8/14 09:00"
    echo ""
    echo "   닉네임 추가: ~/.claude/settings.json 에 아래 내용 추가"
    echo '   "env": { "CLAUDE_USER_NICK": "내닉네임" }'
  fi
  echo ""
  echo "   제거하려면: bash \"$PLUGIN_ROOT/scripts/uninstall.sh\""
else
  fail "설치에 실패했습니다. 스크립트를 확인해 주세요."
fi
