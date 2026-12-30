#!/bin/zsh
# 发布新版本：scripts/release.sh 0.4.1
#
# 先在 CHANGELOG.md 的 “## Unreleased” 下写好更新说明（App 里会显示），提交后在 main 上运行。
# 需要 ~/.config/minidock/release-key（swift scripts/sign-release.swift keygen）和已登录的 gh。
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
fail() { echo "$1" >&2; exit 1; }
[[ "$VERSION" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || fail "用法：scripts/release.sh 1.2.3"
[[ "$(git branch --show-current)" == main ]] || fail "请在 main 分支上发布"
[[ -z "$(git status --porcelain)" ]] || fail "还有没提交的改动"
git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null && fail "v$VERSION 已经存在"
git fetch -q origin main
[[ -z "$(git log --oneline HEAD..origin/main)" ]] || fail "GitHub 上有本地没有的提交，先拉取"

mkdir -p build
NOTES=build/notes.md
awk '/^## Unreleased$/{f=1;next} /^## /{f=0} f' CHANGELOG.md > $NOTES
[[ -n "$(tr -d '[:space:]' < $NOTES)" ]] || fail "CHANGELOG.md 的 Unreleased 下没有内容"

OUT_DIR="build/release/$VERSION"
rm -rf "$OUT_DIR"; mkdir -p "$OUT_DIR"
# 固定的自签名证书让 macOS 把新旧版本认作同一个 App；没有就用临时签名
IDENTITY="Cadence Self-Signed"
security find-identity -v -p codesigning | grep -q "$IDENTITY" || IDENTITY="-"
OUT="$OUT_DIR/MiniDock.app" VERSION="$VERSION" SIGN_IDENTITY="$IDENTITY" ./build.sh
codesign --verify --strict "$OUT_DIR/MiniDock.app"
ZIP="$OUT_DIR/MiniDock-$VERSION-macOS.zip"
ditto -c -k --keepParent "$OUT_DIR/MiniDock.app" "$ZIP"
swift scripts/sign-release.swift sign "$ZIP"

# App 检查更新时读的就是这个文件
BASE="https://github.com/okxiaochen/MiniDock/releases/download/v$VERSION"
jq -n --arg tag "v$VERSION" --rawfile body $NOTES --arg zip "MiniDock-$VERSION-macOS.zip" --arg base "$BASE" \
  '{tag_name: $tag, body: $body, draft: false, prerelease: false,
    assets: [$zip, $zip + ".sig" | {name: ., browser_download_url: ($base + "/" + .)}]}' > "$OUT_DIR/release.json"

echo "$VERSION" > VERSION
awk -v v="$VERSION" -v d="$(date +%Y-%m-%d)" '/^## Unreleased$/{print; print ""; print "## " v " — " d; next} {print}' CHANGELOG.md > build/CHANGELOG.md
mv build/CHANGELOG.md CHANGELOG.md
git add VERSION CHANGELOG.md
git commit -q -m "Release $VERSION"
git tag "v$VERSION"
git push -q origin main "v$VERSION"
gh release create "v$VERSION" "$ZIP" "$ZIP.sig" "$OUT_DIR/release.json" --title "MiniDock $VERSION" --notes-file $NOTES --latest

# 确认 App 实际会访问的地址已经指向新版本
for _ in 1 2 3 4 5 6; do
  GOT=$(curl -sL https://github.com/okxiaochen/MiniDock/releases/latest/download/release.json | jq -r .tag_name 2>/dev/null || true)
  [[ "$GOT" == "v$VERSION" ]] && { echo "已发布 v$VERSION"; exit 0; }
  sleep 3
done
fail "release 已创建，但更新地址还没指向 v$VERSION，请检查 release 页面"
