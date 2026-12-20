#!/bin/zsh
# Yukimachi Kissa を無料で配るためのファイルを作る（Apple の署名・公証なし）。
#
# できるもの:
#   dist/YukimachiKissa.zip  … アプリ本体（GitHub の Releases に載せる）
#   docs/icon.png            … ページに出すアイコン
#   docs/index.html          … ダウンロードと開き方のページ（GitHub Pages で公開。版の表記をここで更新）
#
# 使い方:
#   ./Tools/package_free.sh

set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(grep -m1 "MARKETING_VERSION" YukimachiKissa.xcodeproj/project.pbxproj | sed -E 's/.*= ([^;]+);/\1/')
DOCS="docs"
ZIP="dist/YukimachiKissa.zip"

echo "==> 配布用（Release）でビルド  版: $VERSION"
xcodebuild -project YukimachiKissa.xcodeproj -scheme YukimachiKissa -configuration Release \
  -destination "generic/platform=macOS" -derivedDataPath build ARCHS=arm64 build \
  | grep -E "error:|BUILD" || true

APP="build/Build/Products/Release/YukimachiKissa.app"
[[ -d "$APP" ]] || { echo "ビルドに失敗しました"; exit 1; }
codesign --verify --deep --strict "$APP"

echo "==> zip を作成"
mkdir -p dist "$DOCS"
rm -f "$ZIP"
# ditto で固めると、署名などの情報がこわれない
ditto -c -k --keepParent "$APP" "$ZIP"
cp YukimachiKissa/Assets.xcassets/AppIcon.appiconset/icon_256.png "$DOCS/icon.png"

# ページの版の表記を合わせる
sed -i '' -E "s/バージョン [0-9.]+/バージョン $VERSION/g" "$DOCS/index.html"

echo
echo "できました: $ZIP （版 $VERSION）"
echo "GitHub の Releases に、タグ v$VERSION で、この zip を載せてください。"
