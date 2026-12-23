#!/bin/bash
# ══════════════════════════════════════════════════════════════════════
# claude-lynceus — release automation
#
# Usage:
#   bash scripts/release.sh <version> [--yes]
#   bash scripts/release.sh 3.4.0
#   bash scripts/release.sh patch     # 3.3.0 → 3.3.1
#   bash scripts/release.sh minor     # 3.3.0 → 3.4.0
#   bash scripts/release.sh major     # 3.3.0 → 4.0.0
#   bash scripts/release.sh minor -y  # answer y to every prompt (no input needed)
# ══════════════════════════════════════════════════════════════════════
set -euo pipefail

# ── Colors ────────────────────────────────────────────────────────────
RED=$'\033[0;31m'
GRN=$'\033[0;32m'
YLW=$'\033[0;33m'
CYN=$'\033[0;36m'
BLD=$'\033[1m'
RST=$'\033[0m'

info()  { printf "${CYN}ℹ${RST}  %s\n" "$1"; }
ok()    { printf "${GRN}✔${RST}  %s\n" "$1"; }
warn()  { printf "${YLW}⚠${RST}  %s\n" "$1"; }
fail()  { printf "${RED}✖${RST}  %s\n" "$1"; exit 1; }

# ── Parse arguments ───────────────────────────────────────────────────
ASSUME_YES=false
VERSION_ARG=""
for arg in "$@"; do
  case "$arg" in
    -y|--yes) ASSUME_YES=true ;;
    *) [ -n "$VERSION_ARG" ] || VERSION_ARG="$arg" ;;
  esac
done

# Ask a y/N question and set CONFIRM. --yes answers y; without any input to
# read, say which question needed an answer instead of dying on read.
confirm() {
  printf "   %s (y/N) " "$1"
  if [ "$ASSUME_YES" = true ]; then
    CONFIRM="y"
    echo "y"
  elif ! read -r CONFIRM; then
    echo ""
    fail "입력을 받을 수 없어 중단합니다: \"$1\"에 답이 필요합니다. 모든 확인에 y로 답하려면 --yes를 붙이세요"
  fi
}

# ── Resolve paths ─────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(dirname "$SCRIPT_DIR")"
PLUGIN_JSON="$PLUGIN_ROOT/.claude-plugin/plugin.json"
CHANGELOG="$PLUGIN_ROOT/CHANGELOG.md"

cd "$PLUGIN_ROOT"

# ── Check prerequisites ──────────────────────────────────────────────
command -v jq &>/dev/null || fail "jq가 필요합니다 (brew install jq)"
command -v git &>/dev/null || fail "git이 필요합니다"
git rev-parse --is-inside-work-tree &>/dev/null || fail "git 저장소가 아닙니다"

# ── Get current version ──────────────────────────────────────────────
CURRENT=$(jq -r '.version' "$PLUGIN_JSON")
IFS='.' read -r MAJOR MINOR PATCH <<< "$CURRENT"

echo ""
printf "${BLD}📊 Claude Lynceus — Release${RST}\n"
echo "────────────────────────────────────────────"
echo "   현재 버전: v${CURRENT}"
echo ""

# ── Determine new version ─────────────────────────────────────────────
if [ -z "$VERSION_ARG" ]; then
  fail "사용법: bash scripts/release.sh <version|patch|minor|major> [--yes]"
fi

case "$VERSION_ARG" in
  patch) NEW_VERSION="${MAJOR}.${MINOR}.$((PATCH + 1))" ;;
  minor) NEW_VERSION="${MAJOR}.$((MINOR + 1)).0" ;;
  major) NEW_VERSION="$((MAJOR + 1)).0.0" ;;
  *)
    # Validate semver format
    if [[ ! "$VERSION_ARG" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
      fail "올바른 버전 형식이 아닙니다: $VERSION_ARG (예: 3.4.0 또는 patch/minor/major)"
    fi
    NEW_VERSION="$VERSION_ARG"
    ;;
esac

info "새 버전: v${NEW_VERSION}"

# ── Check for uncommitted changes ─────────────────────────────────────
if [ -n "$(git status --porcelain)" ]; then
  warn "커밋되지 않은 변경사항이 있습니다"
  git status --short
  echo ""
  confirm "계속하시겠습니까?"
  [ "$CONFIRM" = "y" ] || [ "$CONFIRM" = "Y" ] || exit 0
fi

# ── Check CHANGELOG has [Unreleased] entries ──────────────────────────
if ! grep -q "## \[Unreleased\]" "$CHANGELOG"; then
  fail "CHANGELOG.md에 [Unreleased] 섹션이 없습니다"
fi

UNRELEASED_CONTENT=$(sed -n '/## \[Unreleased\]/,/## \[/p' "$CHANGELOG" | sed '1d;$d')

if [ -z "$(echo "$UNRELEASED_CONTENT" | grep -v '^$')" ]; then
  warn "CHANGELOG.md의 [Unreleased] 섹션이 비어 있습니다"
  confirm "그래도 계속하시겠습니까?"
  [ "$CONFIRM" = "y" ] || [ "$CONFIRM" = "Y" ] || exit 0
fi

# ── Check tag doesn't already exist ───────────────────────────────────
if git tag -l "v${NEW_VERSION}" | grep -q "v${NEW_VERSION}"; then
  fail "태그 v${NEW_VERSION}이 이미 존재합니다"
fi

# ── Read the push answer early when stdin is not a terminal ──────────
# Otherwise missing input would only show up after the commit and tag exist.
PUSH_CONFIRM=""
if [ "$ASSUME_YES" = false ] && [ ! -t 0 ]; then
  confirm "원격에 push하시겠습니까?"
  PUSH_CONFIRM="${CONFIRM:-N}"
fi

# ── Step 1: Update plugin.json ────────────────────────────────────────
info "plugin.json 버전 업데이트..."
jq --arg v "$NEW_VERSION" '.version = $v' "$PLUGIN_JSON" > "${PLUGIN_JSON}.tmp" && \
  mv "${PLUGIN_JSON}.tmp" "$PLUGIN_JSON"
ok "plugin.json → v${NEW_VERSION}"

# ── Step 2: Update CHANGELOG.md ───────────────────────────────────────
info "CHANGELOG.md 업데이트..."
TODAY=$(date '+%Y-%m-%d')

# Replace [Unreleased] header with new version + add new [Unreleased]
sed -i.bak "s/## \[Unreleased\]/## [Unreleased]\n\n## [${NEW_VERSION}] - ${TODAY}/" "$CHANGELOG"
rm -f "${CHANGELOG}.bak"

# Update comparison links at bottom
# origin → https://github.com/<owner>/<repo>. SSH remotes may use a host alias
# from ~/.ssh/config (git@my-github-alias:owner/repo), so any git@<host>: form
# maps to github.com; credentials in an https remote are dropped.
to_https_url() {
  echo "$1" | sed -E \
    -e 's#\.git$##' \
    -e 's#^https://[^@/]*@#https://#' \
    -e 's#^git@[^:]+:#https://github.com/#'
}
REPO_URL=$(to_https_url "$(git remote get-url origin 2>/dev/null)")
if [ -n "$REPO_URL" ]; then
  # Update [Unreleased] link
  sed -i.bak "s|\[Unreleased\]:.*|[Unreleased]: ${REPO_URL}/compare/v${NEW_VERSION}...HEAD|" "$CHANGELOG"
  # Add new version link (before the first version link)
  sed -i.bak "/^\[Unreleased\]:/a\\
[${NEW_VERSION}]: ${REPO_URL}/compare/v${CURRENT}...v${NEW_VERSION}" "$CHANGELOG"
  rm -f "${CHANGELOG}.bak"
fi

ok "CHANGELOG.md → v${NEW_VERSION} (${TODAY})"

# ── Step 3: Git commit ────────────────────────────────────────────────
info "변경사항 커밋..."
git add "$PLUGIN_JSON" "$CHANGELOG"
git commit -m "release: v${NEW_VERSION}" --quiet -- "$PLUGIN_JSON" "$CHANGELOG"
ok "커밋 완료: release: v${NEW_VERSION}"

# ── Step 4: Git tag ───────────────────────────────────────────────────
info "태그 생성..."
TAG_MSG="v${NEW_VERSION}"
git tag -a "v${NEW_VERSION}" -m "$TAG_MSG"
ok "태그 완료: v${NEW_VERSION}"

# ── Step 5: Push ──────────────────────────────────────────────────────
echo ""
if [ -z "$PUSH_CONFIRM" ]; then
  confirm "원격에 push하시겠습니까?"
  PUSH_CONFIRM="$CONFIRM"
fi
PUSHED=false
if [ "$PUSH_CONFIRM" = "y" ] || [ "$PUSH_CONFIRM" = "Y" ]; then
  info "push 중..."
  git push && git push origin "refs/tags/v${NEW_VERSION}" || fail "push에 실패했습니다. 커밋과 태그는 로컬에 남아 있습니다"
  PUSHED=true
  ok "push 완료"
else
  info "push는 건너뜁니다. 나중에 직접 실행하세요:"
  echo "   git push && git push origin refs/tags/v${NEW_VERSION}"
fi

# ── Step 6: GitHub release ────────────────────────────────────────────
# Notes are this version's CHANGELOG section, without its heading.
NOTES_AWK='/^## \[/ { on = index($0, "## [" v "]") == 1; next } on && (n += NF)'
RELEASE_STATUS="만들지 않음"

release_hint() {
  echo "   awk -v v=${NEW_VERSION} '${NOTES_AWK}' CHANGELOG.md | gh release create v${NEW_VERSION} --verify-tag --title v${NEW_VERSION} --notes-file -"
}

if [ "$PUSHED" = false ]; then
  info "GitHub 릴리스는 push한 뒤에 직접 만드세요:"
  release_hint
elif ! command -v gh &>/dev/null; then
  warn "gh가 없어 GitHub 릴리스를 만들지 못했습니다. gh 설치 후 직접 실행하세요:"
  release_hint
elif ! gh auth status --hostname github.com &>/dev/null; then
  warn "gh 인증이 안 되어 GitHub 릴리스를 만들지 못했습니다. gh auth login 후 직접 실행하세요:"
  release_hint
else
  info "GitHub 릴리스 생성..."
  if awk -v v="$NEW_VERSION" "$NOTES_AWK" "$CHANGELOG" | \
    gh release create "v${NEW_VERSION}" --verify-tag --title "v${NEW_VERSION}" --notes-file -; then
    RELEASE_STATUS="v${NEW_VERSION}"
    ok "GitHub 릴리스 완료: v${NEW_VERSION}"
  else
    warn "GitHub 릴리스 생성에 실패했습니다. 원인을 확인한 뒤 직접 실행하세요:"
    release_hint
  fi
fi

# ── Done ──────────────────────────────────────────────────────────────
echo ""
printf "${BLD}────────────────────────────────────────────${RST}\n"
ok "${BLD}v${NEW_VERSION} 릴리즈 완료!${RST}"
echo ""
echo "   릴리즈 요약:"
echo "   ├ plugin.json  → v${NEW_VERSION}"
echo "   ├ CHANGELOG.md → v${NEW_VERSION} (${TODAY})"
echo "   ├ git commit   → release: v${NEW_VERSION}"
echo "   ├ git tag      → v${NEW_VERSION}"
echo "   └ GitHub 릴리스 → ${RELEASE_STATUS}"
echo ""
