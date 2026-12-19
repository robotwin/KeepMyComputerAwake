#!/bin/bash
#
# 把 KeepAwake.app 打包成 DMG。
#
# 结构：KeepAwake.app + Applications 符号链接（拖拽安装）。
# 打包后**自动挂载自检**：内容不对就失败，不产出坏包。

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP_NAME="KeepAwake"
VERSION="1.1.0"
APP="$ROOT/dist/$APP_NAME.app"
DMG="$ROOT/dist/$APP_NAME-$VERSION.dmg"
STAGING="$ROOT/dist/.dmg-staging"

echo "==> 生成 $APP_NAME.app"
bash "$ROOT/Scripts/make-app.sh"

if [ ! -d "$APP" ]; then
	echo "打包失败：找不到 $APP" >&2
	exit 1
fi

echo "==> 准备暂存目录"
rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -R "$APP" "$STAGING/$APP_NAME.app"
ln -s /Applications "$STAGING/Applications"

echo "==> 生成 DMG"
rm -f "$DMG"
hdiutil create \
	-volname "$APP_NAME $VERSION" \
	-srcfolder "$STAGING" \
	-ov \
	-format UDZO \
	-quiet \
	"$DMG"

echo "==> 挂载自检"
MOUNT="$(mktemp -d -t keepawake-dmg)"
# 用 diskutil 而非 hdiutil：hdiutil attach/detach 已废弃，会打印 deprecation 警告。
diskutil image attach --mountOptions nobrowse --readOnly --mountPoint "$MOUNT" "$DMG" >/dev/null

cleanup() {
	diskutil eject "$MOUNT" >/dev/null 2>&1 || true
	rmdir "$MOUNT" 2>/dev/null || true
}
trap cleanup EXIT

if [ ! -d "$MOUNT/$APP_NAME.app" ]; then
	echo "自检失败：DMG 内缺少 $APP_NAME.app" >&2
	exit 1
fi

if [ ! -L "$MOUNT/Applications" ]; then
	echo "自检失败：DMG 内缺少 Applications 符号链接" >&2
	exit 1
fi

APP_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$MOUNT/$APP_NAME.app/Contents/Info.plist")"
if [ "$APP_VERSION" != "$VERSION" ]; then
	echo "自检失败：DMG 内版本为 ${APP_VERSION}，期望 ${VERSION}" >&2
	exit 1
fi

for lang in en ja zh-Hans zh-Hant; do
	if [ ! -s "$MOUNT/$APP_NAME.app/Contents/Resources/Help/$lang.html" ]; then
		echo "自检失败：缺少帮助文件 $lang.html" >&2
		exit 1
	fi
done

echo "==> 卸载"
diskutil eject "$MOUNT" >/dev/null
trap - EXIT
rmdir "$MOUNT" 2>/dev/null || true
rm -rf "$STAGING"

echo
echo "完成：$DMG"
ls -la "$DMG"
shasum -a 256 "$DMG"
