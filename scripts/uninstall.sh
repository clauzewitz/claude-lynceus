#!/bin/bash
# ══════════════════════════════════════════════════════════════════════
# claude-lynceus — uninstaller
# ══════════════════════════════════════════════════════════════════════
set -euo pipefail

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

CLAUDE_DIR="$HOME/.claude"
SETTINGS_FILE="$CLAUDE_DIR/settings.json"

# Current name first, then names used by older releases
TARGET_SCRIPTS=(
  "$CLAUDE_DIR/lynceus-statusline.sh"
  "$CLAUDE_DIR/session-statusline.sh"
  "$CLAUDE_DIR/claude-lynceusline.sh"
)

echo ""
printf "${BOLD}📊 Claude Lynceus — Uninstaller${RESET}\n"
echo "────────────────────────────────────────────"
echo ""

# ── Remove our settings from settings.json ────────────────────────────
# Done before deleting the script: if this fails, statusLine would be left
# pointing at a missing file.
HAS_JQ=false
HAS_PYTHON=false
if command -v jq &>/dev/null; then
  HAS_JQ=true
elif python3 -c 'import json' &>/dev/null; then
  HAS_PYTHON=true
fi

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

# edit_settings check  → print "<ours|mixed|other|none> <true|false>":
#                        whose statusLine it is, and whether a nickname is set
# edit_settings remove → print the settings without our entries
# Fails unless the file holds exactly one JSON object.
edit_settings() {
  if [ "$HAS_JQ" = true ]; then
    jq -rs --arg mode "$1" --arg home "$HOME" --arg ours "$OURS_RE" --arg mixed "$MIXED_RE" '
      if length == 1 and (.[0] | type) == "object" then .[0]
      else error("settings.json is not a single JSON object") end
      | (.statusLine | if type == "object" and (.command | type) == "string"
          then .command | split($home) | join("~") | gsub("[\"\u0027]"; "")
          else null end) as $cmd
      | (if .statusLine == null then "none"
         elif $cmd == null then "other"
         elif ($cmd | test($ours)) then "ours"
         elif ($cmd | test($mixed)) then "mixed"
         else "other" end) as $owner
      | ((.env | type) == "object" and (.env | has("CLAUDE_USER_NICK"))) as $nick
      | if $mode == "check" then "\($owner) \($nick)"
        else
          (if $owner == "ours" then del(.statusLine) else . end)
          | if $nick then del(.env.CLAUDE_USER_NICK) | (if .env == {} then del(.env) else . end)
            else . end
        end
    ' "$SETTINGS_TARGET"
  else
    python3 -I - "$SETTINGS_TARGET" "$1" "$HOME" "$OURS_RE" "$MIXED_RE" << 'PY'
import json, re, sys
try:
    path, mode, home, ours, mixed = sys.argv[1:]
    with open(path, encoding="utf-8") as f:
        settings = json.load(f)
    if not isinstance(settings, dict):
        raise ValueError("settings.json is not a JSON object")
    status_line = settings.get("statusLine")
    command = status_line.get("command") if isinstance(status_line, dict) else None
    owner = "none" if status_line is None else "other"
    if isinstance(command, str):
        command = re.sub("[\"']", "", command.replace(home, "~"))
        if re.search(ours, command):
            owner = "ours"
        elif re.search(mixed, command):
            owner = "mixed"
    env = settings.get("env")
    nick = isinstance(env, dict) and "CLAUDE_USER_NICK" in env
    if mode == "check":
        print(owner, "true" if nick else "false")
    else:
        if owner == "ours":
            del settings["statusLine"]
        if nick:
            del env["CLAUDE_USER_NICK"]
            if not env:
                del settings["env"]
        text = json.dumps(settings, ensure_ascii=False, indent=2, allow_nan=False)
        sys.stdout.buffer.write((text + "\n").encode("utf-8"))
except Exception as e:
    sys.exit("python3: %s" % e)
PY
  fi
}

REMOVE_ERROR=""
OWNER=none
HAS_NICK=false

if ! SETTINGS_TARGET=$(resolve_link "$SETTINGS_FILE"); then
  SETTINGS_TARGET="$SETTINGS_FILE"
  REMOVE_ERROR="심볼릭 링크를 따라갈 수 없습니다 (링크를 먼저 고치세요)"
elif [ -L "$SETTINGS_FILE" ]; then
  info "settings.json은 심볼릭 링크입니다 → ${SETTINGS_TARGET//\\/\\\\}"
fi
# The temp file sits next to the real file so that mv replaces it atomically
SETTINGS_TMP="${SETTINGS_TARGET}.tmp"

if [ -z "$REMOVE_ERROR" ] && [ -f "$SETTINGS_TARGET" ]; then
  if [ "$HAS_JQ" = false ] && [ "$HAS_PYTHON" = false ]; then
    REMOVE_ERROR="jq와 Python 3가 모두 없어 파일을 안전하게 수정할 수 없습니다"
  elif STATE=$(edit_settings check); then
    read -r OWNER HAS_NICK <<< "$STATE"
  else
    REMOVE_ERROR="파일이 올바른 JSON 객체가 아닙니다 (형식 오류를 먼저 고치세요)"
  fi

  if [ -n "$REMOVE_ERROR" ]; then
    # Not readable as JSON, but fine if none of our entries are in there
    GREP_STATUS=0
    grep -qE 'lynceus-statusline|session-statusline|claude-lynceusline|CLAUDE_USER_NICK' "$SETTINGS_TARGET" || GREP_STATUS=$?
    if [ "$GREP_STATUS" -eq 1 ]; then
      REMOVE_ERROR=""
    fi
  elif [ "$OWNER" = mixed ]; then
    REMOVE_ERROR="statusLine 명령이 이 플러그인의 스크립트를 다른 명령과 함께 사용합니다"
  elif [ "$OWNER" = ours ] || [ "$HAS_NICK" = true ]; then
    # Backups stay in ~/.claude even when settings.json is a symlink: they may
    # hold secrets, and the real file may live in a dotfiles repository.
    # Never reuse the name of a backup install.sh made in the same second
    BACKUP="${SETTINGS_FILE}.backup.$(date +%Y%m%d%H%M%S)"
    if [ -e "$BACKUP" ]; then
      BACKUP="$BACKUP.$$"
    fi
    # The result goes to a temp file first, so a failure never leaves the
    # original empty or truncated.
    if ! cp "$SETTINGS_TARGET" "$BACKUP"; then
      REMOVE_ERROR="기존 설정을 백업하지 못했습니다"
    elif [ ! -w "$SETTINGS_TARGET" ]; then
      REMOVE_ERROR="파일에 쓰기 권한이 없습니다"
    # cp -p first so the temp file keeps the original permissions
    elif ! cp -p "$SETTINGS_TARGET" "$SETTINGS_TMP" ||
      ! edit_settings remove > "$SETTINGS_TMP" ||
      ! mv -f "$SETTINGS_TMP" "$SETTINGS_TARGET"; then
      rm -f "$SETTINGS_TMP" || true
      REMOVE_ERROR="파일을 쓰지 못했습니다"
    fi
  fi
fi

if [ -n "$REMOVE_ERROR" ]; then
  warn "settings.json에서 설정을 제거하지 못했습니다: $REMOVE_ERROR"
  echo ""
  echo "   ~/.claude/settings.json 에서 아래 항목을 직접 지우세요. (남는 쉼표도 함께 정리하세요)"
  echo "   - \"statusLine\": command 가 lynceus-statusline.sh 를 실행하는 경우만"
  echo "   - \"env\" 안의 \"CLAUDE_USER_NICK\""
  echo ""
  fail "제거를 마치지 못했습니다. 위 항목을 지운 뒤 다시 실행하면 스크립트와 캐시도 삭제합니다."
fi

if [ "$OWNER" = ours ]; then
  ok "settings.json에서 statusLine 설정 제거 완료"
elif [ "$OWNER" = other ]; then
  info "statusLine이 이 플러그인의 설정이 아니어서 그대로 둡니다"
fi
if [ "$HAS_NICK" = true ]; then
  ok "settings.json에서 닉네임(CLAUDE_USER_NICK) 제거 완료"
fi
if [ "$OWNER" != ours ] && [ "$HAS_NICK" = false ]; then
  info "settings.json에 이 플러그인이 추가한 설정이 없습니다"
fi

# ── Remove script ─────────────────────────────────────────────────────
REMOVED=false
for target in "${TARGET_SCRIPTS[@]}"; do
  if [ -f "$target" ]; then
    rm "$target"
    ok "스크립트 삭제 완료: $target"
    REMOVED=true
  fi
done
if [ "$REMOVED" = false ]; then
  info "스크립트가 이미 없습니다"
fi

# ── Clean up cache ────────────────────────────────────────────────────
# v3.4+ caches per session; older versions used a single shared file
rm -f /tmp/lynceus-cache /tmp/lynceus-cache-*
ok "캐시 파일 정리 완료"

echo ""
ok "${BOLD}제거가 완료되었습니다!${RESET}"
echo ""
echo "   Claude Code를 재시작하면 이 플러그인의 상태 바가 사라집니다."
if [ "$OWNER" = ours ]; then
  echo "   설치할 때 다른 도구의 statusLine을 바꿨다면 ~/.claude/settings.json.backup.* 에서 되돌릴 수 있습니다."
fi
echo ""
