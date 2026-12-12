#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { printf '%s\n' "$1" >&2; exit 1; }
[[ $# -le 1 ]] || fail "用法：./Scripts/verify-release.sh [v版本号]"
version=$(sed -n 's/^VERSION="\([0-9.]*\)"$/\1/p' Scripts/package-app.sh)
build=$(sed -n 's/^BUILD_NUMBER="\([0-9]*\)"$/\1/p' Scripts/package-app.sh)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[0-9]+$ ]] || fail "无法识别打包版本"
tag="v$version"
[[ $# -eq 0 || "$1" == "$tag" ]] || fail "标签与打包版本${tag}不一致"
image="PicWing-$tag-macOS-universal.dmg"
[[ -f "dist/$image" ]] || fail "未找到dist/$image"
grep -Fxq "## $version" CHANGELOG.md || fail "缺少${tag}的更新记录"
for readme in README.md README.en.md; do
    grep -Fq "$version" "$readme" || fail "${readme}未注明当前源码版本"
done

mount=$(mktemp -d)
attached=false
cleanup() {
    if "$attached"; then hdiutil detach -quiet "$mount"; fi
    rmdir "$mount"
}
trap cleanup EXIT
hdiutil verify -quiet "dist/$image"
hdiutil attach -readonly -nobrowse -quiet -mountpoint "$mount" "dist/$image"
attached=true
app="$mount/PicWing.app"
info="$app/Contents/Info.plist"
plutil -lint "$info"
[[ "$(plutil -extract CFBundleShortVersionString raw "$info")" == "$version" ]] || fail "镜像中应用版本不一致"
[[ "$(plutil -extract CFBundleVersion raw "$info")" == "$build" ]] || fail "镜像中构建号不一致"
[[ "$(plutil -extract CFBundleIdentifier raw "$info")" == com.picwing.app ]] || fail "应用标识不一致"
codesign --verify --deep --strict --all-architectures "$app"
xcrun lipo -archs "$app/Contents/MacOS/PicWing" | tr ' ' '\n' | sort | diff - <(printf 'arm64\nx86_64\n')
for lang in en zh-Hans; do
    cmp "$app/Contents/Resources/$lang.lproj/Localizable.strings" "Sources/PicWingCore/Resources/$lang.lproj/Localizable.strings"
done
"$app/Contents/MacOS/PicWing" --help -AppleLanguages '(en)' | grep -q "Run a demo"
"$app/Contents/MacOS/PicWing" --help -AppleLanguages '(zh-Hans)' | grep -q "演示模式"

(cd dist && shasum -a 256 "$image" > "$image.sha256" && shasum -a 256 -c "$image.sha256")
digest=$(awk '{print $1}' "dist/$image.sha256")
{
    awk -v heading="## $version" '/^## / { if (show) exit; show = ($0 == heading); next } show' CHANGELOG.md
    printf '\n### macOS 14+ · Apple Silicon / Intel\n\n'
    printf '临时签名，未经Apple公证。Ad hoc signature, not notarized.\n\n'
    printf '```bash\nshasum -a 256 -c %s.sha256\n```\n\nSHA-256 `%s`\n' "$image" "$digest"
} > dist/release-notes.md

# 供维护者在正式发布后验证自己的Homebrew tap，不向远端写入内容。
cat > dist/picwing.rb <<RUBY
cask "picwing" do
  version "$version"
  sha256 "$digest"

  url "https://github.com/xiiiblue/pic-wing/releases/download/v#{version}/PicWing-v#{version}-macOS-universal.dmg"
  name "PicWing"
  desc "Menu bar image uploader for S3-compatible storage and GitHub"
  homepage "https://github.com/xiiiblue/pic-wing"

  depends_on macos: ">= :sonoma"

  app "PicWing.app"
end
RUBY
printf '已验证%s（构建%s），并生成校验和、说明和本地Cask草案。\n' "$tag" "$build"
