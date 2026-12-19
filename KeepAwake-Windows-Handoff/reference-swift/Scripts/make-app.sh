#!/bin/bash
#
# 把 SwiftPM 构建产物组装成 KeepAwake.app。
#
# 为什么需要这一步：SwiftPM 裸可执行文件没有 bundle identifier，
# 无法被 `open` 定位、无法加入登录项、在 Finder 中也没有图标。
# .app 包装不引入 Xcode 工程，只是一个打包脚本。

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP_NAME="KeepAwake"
BUNDLE_ID="com.louisyang.KeepAwake"
BUILD_DIR="$ROOT/.build/release"
APP="$ROOT/dist/$APP_NAME.app"

echo "==> 构建 release 版本"
swift build -c release --product keepawake

echo "==> 组装 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BUILD_DIR/keepawake" "$APP/Contents/MacOS/$APP_NAME"

# 应用图标：macOS 用 .icns，放在 Contents/Resources 并由 CFBundleIconFile 指向。
if [ ! -f "$ROOT/Resources/$APP_NAME.icns" ]; then
	echo "缺少图标：$ROOT/Resources/$APP_NAME.icns（先运行 python3 Scripts/make-iconset.py）" >&2
	exit 1
fi
cp "$ROOT/Resources/$APP_NAME.icns" "$APP/Contents/Resources/$APP_NAME.icns"

# 帮助文件：4 份本地化 HTML，放在 Contents/Resources/Help/ 下，
# 运行时由 Bundle.main.resourceURL/Help/<语言>.html 读取。
HELP_SRC="$ROOT/Resources/Help"
HELP_DST="$APP/Contents/Resources/Help"
if [ ! -d "$HELP_SRC" ]; then
	echo "缺少帮助文件目录：$HELP_SRC" >&2
	exit 1
fi
mkdir -p "$HELP_DST"
for lang in en ja zh-Hans zh-Hant; do
	if [ ! -f "$HELP_SRC/$lang.html" ]; then
		echo "缺少帮助文件：$HELP_SRC/$lang.html" >&2
		exit 1
	fi
	cp "$HELP_SRC/$lang.html" "$HELP_DST/$lang.html"
done

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleLocalizations</key>
	<array>
		<string>en</string>
		<string>ja</string>
		<string>zh-Hans</string>
		<string>zh-Hant</string>
	</array>
	<key>CFBundleExecutable</key>
	<string>$APP_NAME</string>
	<key>CFBundleIdentifier</key>
	<string>$BUNDLE_ID</string>
	<key>CFBundleIconFile</key>
	<string>$APP_NAME</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>$APP_NAME</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>1.1.0</string>
	<key>CFBundleVersion</key>
	<string>2</string>
	<key>LSMinimumSystemVersion</key>
	<string>13.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSHumanReadableCopyright</key>
	<string>KeepAwake</string>
</dict>
</plist>
PLIST

echo "==> ad-hoc 签名"
codesign --force --deep --sign - "$APP"

echo "==> 校验"
codesign --verify --deep --strict "$APP"
plutil -lint "$APP/Contents/Info.plist"

echo
echo "完成：$APP"
echo "运行： open \"$APP\""
echo "安装： cp -R \"$APP\" /Applications/"
