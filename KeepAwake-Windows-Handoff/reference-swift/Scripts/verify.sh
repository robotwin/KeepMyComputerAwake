#!/bin/bash
#
# 端到端验证脚本。
#
# 检查项：
#   1. swift build 无错误无警告
#   2. swift test 全绿
#   3. 运行时：进程持有 IOKit 电源断言（pmset 可验证）
#   4. 退出后断言消失（无幽灵断言——这是最关键的不变量）

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

PASS=0
FAIL=0

ok() {
	echo "  ✅ $1"
	PASS=$((PASS + 1))
}

fail() {
	echo "  ❌ $1"
	FAIL=$((FAIL + 1))
}

section() {
	echo
	echo "==> $1"
}

# ---------------------------------------------------------------------------
section "1. 构建"
BUILD_LOG="$(mktemp -t keepawake-build)"
if swift build 2>&1 | tee "$BUILD_LOG"; then
	if grep -qE "warning:" "$BUILD_LOG"; then
		fail "构建产生警告（见上方输出）"
	else
		ok "构建成功且无警告"
	fi
else
	fail "构建失败"
fi
rm -f "$BUILD_LOG"

# ---------------------------------------------------------------------------
section "2. 单元测试"
TEST_LOG="$(mktemp -t keepawake-test)"
if swift test 2>&1 | tee "$TEST_LOG"; then
	ok "测试全部通过"
else
	fail "测试失败"
fi
rm -f "$TEST_LOG"

# ---------------------------------------------------------------------------
section "3. 运行时断言（pmset 实测）"
BIN="$ROOT/.build/debug/keepawake"
ASSERTION_NAME="KeepAwake is keeping your Mac awake"
DURATION=8

# 1.1 起所有启动模式（含调试模式）都要先过软件许可协议检查。
# 这里用隔离的 UserDefaults suite 并预置"已接受"状态，
# 既不污染真实用户设置，也让调试模式不被协议窗口挡住。
TEST_SUITE="com.louisyang.KeepAwakeVerify"
defaults delete "$TEST_SUITE" 2>/dev/null || true
defaults write "$TEST_SUITE" acceptedLicenseVersion -string "1"

if [ ! -x "$BIN" ]; then
	fail "找不到可执行文件 $BIN"
else
	KEEPAWAKE_DEFAULTS_SUITE="$TEST_SUITE" "$BIN" --activate-for "$DURATION" &
	APP_PID=$!

	# 等待断言出现。
	#
	# 用 `grep -c` 而不是 `grep -q`：`grep -q` 命中即退出，会让上游的
	# `pmset` 收到 SIGPIPE（退出码 141）；脚本开了 `pipefail`，
	# 管道整体就被判为失败——断言明明在，却误报"未出现"。
	FOUND=0
	for _ in $(seq 1 30); do
		sleep 0.3
		HITS="$(pmset -g assertions 2>/dev/null | grep -c "pid $APP_PID.*$ASSERTION_NAME")"
		if [ "$HITS" -ge 1 ]; then
			FOUND=1
			break
		fi
	done

	if [ "$FOUND" -eq 1 ]; then
		ok "断言已生效（pmset 中可见）"
		pmset -g assertions 2>/dev/null | grep "$ASSERTION_NAME" | sed 's/^/     /'
	else
		fail "断言未在 pmset 中出现"
	fi

	# 等待进程自行退出。
	wait "$APP_PID" 2>/dev/null
	sleep 0.5

	LEFTOVER="$(pmset -g assertions 2>/dev/null | grep -c "pid $APP_PID.*$ASSERTION_NAME")"
	if [ "$LEFTOVER" -ge 1 ]; then
		fail "进程退出后断言仍残留（幽灵断言）"
	else
		ok "进程退出后断言消失（无幽灵断言）"
	fi

	# 清理隔离 suite。
	defaults delete "$TEST_SUITE" 2>/dev/null || true
fi

# ---------------------------------------------------------------------------
section "4. 打包"
if bash "$ROOT/Scripts/make-app.sh" >/tmp/keepawake-makeapp.log 2>&1; then
	ok "make-app.sh 执行成功"
	ls -la "$ROOT/dist/KeepAwake.app/Contents/MacOS/" | sed 's/^/     /'
else
	fail "make-app.sh 执行失败（详见 /tmp/keepawake-makeapp.log）"
	tail -20 /tmp/keepawake-makeapp.log | sed 's/^/     /'
fi

# ---------------------------------------------------------------------------
section "5. 应用图标"
APP="$ROOT/dist/KeepAwake.app"
ICNS="$APP/Contents/Resources/KeepAwake.icns"

if [ -f "$ICNS" ]; then
	ok "图标已随包分发（$(stat -f%z "$ICNS") 字节）"
else
	fail "包内缺少 KeepAwake.icns"
fi

# Info.plist 必须指向该图标，否则 Finder 只会显示通用应用图标。
ICON_KEY="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$APP/Contents/Info.plist" 2>/dev/null)"
if [ "$ICON_KEY" = "KeepAwake" ]; then
	ok "Info.plist 的 CFBundleIconFile 指向图标"
else
	fail "Info.plist 的 CFBundleIconFile 取值异常：'${ICON_KEY}'"
fi

# 图标必须是标准 1024×1024 的 icns。
ICON_SIZE="$(sips -g pixelWidth -g pixelHeight "$ICNS" 2>/dev/null | awk '/pixelWidth/{w=$2} /pixelHeight/{h=$2} END{print w"x"h}')"
if [ "$ICON_SIZE" = "1024x1024" ]; then
	ok "图标尺寸为标准 1024x1024"
else
	fail "图标尺寸异常：${ICON_SIZE}"
fi

# ---------------------------------------------------------------------------
section "6. 帮助文件完整性"
HELP_DIR="$APP/Contents/Resources/Help"
HELP_OK=1
for lang in en ja zh-Hans zh-Hant; do
	if [ -s "$HELP_DIR/$lang.html" ]; then
		ok "帮助文件存在：$lang.html（$(stat -f%z "$HELP_DIR/$lang.html") 字节）"
	else
		fail "缺少或为空：$HELP_DIR/$lang.html"
		HELP_OK=0
	fi
done

# 四份帮助的章节结构必须一致（h2 数量相同），否则语言切换后详略不一。
if [ "$HELP_OK" -eq 1 ]; then
	COUNTS="$(for f in "$HELP_DIR"/*.html; do grep -c '<h2>' "$f"; done | sort -u | wc -l | tr -d ' ')"
	if [ "$COUNTS" = "1" ]; then
		ok "四份帮助文件的章节结构一致"
	else
		fail "四份帮助文件的章节结构不一致"
	fi
fi

# Info.plist 必须声明本地化语言。
LOCALES="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleLocalizations' "$APP/Contents/Info.plist" 2>/dev/null | tr '\n' ' ')"
for lang in en ja zh-Hans zh-Hant; do
	if echo "$LOCALES" | grep -q "$lang"; then
		ok "Info.plist 声明本地化：$lang"
	else
		fail "Info.plist 缺少本地化声明：${lang}（实际：${LOCALES}）"
	fi
done

# ---------------------------------------------------------------------------
section "7. DMG 打包"
if bash "$ROOT/Scripts/make-dmg.sh" >/tmp/keepawake-makedmg.log 2>&1; then
	ok "make-dmg.sh 执行成功"
	ls -la "$ROOT/dist/KeepAwake-1.1.0.dmg" | sed 's/^/     /'
else
	fail "make-dmg.sh 执行失败（详见 /tmp/keepawake-makedmg.log）"
	tail -20 /tmp/keepawake-makedmg.log | sed 's/^/     /'
fi

# ---------------------------------------------------------------------------
echo
echo "================================"
echo "  通过: $PASS    失败: $FAIL"
echo "================================"

[ "$FAIL" -eq 0 ]
