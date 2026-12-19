#!/bin/bash
#
# GUI 实测：首次启动协议流程、语言切换、帮助窗口、电源断言。
#
# 用 `KEEPAWAKE_DEFAULTS_SUITE` 指向隔离 suite，不污染真实用户设置。
# 依赖：辅助功能权限（AX 读取/点击窗口）、已构建的 dist/KeepAwake.app。
#
# 环境变量：
#   KEEPAWAKE_GUI_KEEP=1   保留测试现场（调试用），默认结束即清理。

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP="$ROOT/dist/KeepAwake.app"
SUITE="com.louisyang.KeepAwakeGuiTest"
PROCESS="KeepAwake"

PASS=0
FAIL=0

ok() { echo "  ✅ $1"; PASS=$((PASS + 1)); }
fail() { echo "  ❌ $1"; FAIL=$((FAIL + 1)); }
section() { echo; echo "==> $1"; }

cleanup() {
	pkill -f "$APP/Contents/MacOS/KeepAwake" 2>/dev/null || true
	launchctl unsetenv KEEPAWAKE_DEFAULTS_SUITE 2>/dev/null || true

	if [ "${KEEPAWAKE_GUI_KEEP:-0}" != "1" ]; then
		defaults delete "$SUITE" 2>/dev/null || true
	fi
}
trap cleanup EXIT

# ---------------------------------------------------------------------------
# 界面语言：应用默认跟随系统语言（未手动选择过时）。
# 这里据此决定协议按钮与菜单项的期望文案。
# ---------------------------------------------------------------------------
SYSTEM_LANG="$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2p' | tr -d ' \t"')"
case "$SYSTEM_LANG" in
	zh-Hans* | zh-CN*)
		LANG_CODE="zh-Hans"
		BTN_AGREE="同意并继续"
		BTN_DISAGREE="不同意并退出"
		MENU_LANG="语言"
		MENU_HELP="帮助"
		MENU_LICENSE="软件许可协议"
		MENU_QUIT="退出 KeepAwake"
		STATUS_IDLE="保持此 Mac 唤醒"
		;;
	ja*)
		LANG_CODE="ja"
		BTN_AGREE="同意して続行"
		BTN_DISAGREE="同意せず終了"
		MENU_LANG="言語"
		MENU_HELP="ヘルプ"
		MENU_LICENSE="ライセンス契約"
		MENU_QUIT="KeepAwake を終了"
		STATUS_IDLE="この Mac のスリープを抑止"
		;;
	*)
		LANG_CODE="en"
		BTN_AGREE="Agree and Continue"
		BTN_DISAGREE="Disagree and Quit"
		MENU_LANG="Language"
		MENU_HELP="Help"
		MENU_LICENSE="License Agreement"
		MENU_QUIT="Quit KeepAwake"
		STATUS_IDLE="Keep this Mac awake"
		;;
esac

echo "系统语言：$SYSTEM_LANG → 应用界面语言：$LANG_CODE"

# ---------------------------------------------------------------------------
section "0. 准备"
if [ ! -d "$APP" ]; then
	echo "  缺少 ${APP}，先运行 bash Scripts/make-app.sh" >&2
	exit 1
fi

defaults delete "$SUITE" 2>/dev/null || true
launchctl setenv KEEPAWAKE_DEFAULTS_SUITE "$SUITE"
ok "隔离 suite 已就绪：$SUITE"

launch_app() {
	open -a "$APP"

	# 等进程真正起来（LaunchServices 启动有延迟）。
	local deadline=$((SECONDS + 20))
	while [ $SECONDS -lt $deadline ]; do
		if app_running; then
			return 0
		fi
		sleep 0.3
	done
	return 1
}

app_running() {
	pgrep -f "$APP/Contents/MacOS/KeepAwake" >/dev/null
}

# 读取 AX 窗口里的按钮名（协议窗口的 AX 名为空，只能靠按钮定位）。
window_buttons() {
	osascript -e "tell application \"System Events\" to tell process \"$PROCESS\" to get name of every button of window 1" 2>/dev/null
}

# 轮询等待窗口上出现指定按钮。
#
# 不能用固定 sleep：应用冷启动（首次打开还要过代码签名校验）耗时可达数秒，
# 固定等待会偶发地在窗口出现之前就发起查询——门禁脚本不能有这种抖动。
wait_for_buttons() {
	local expected="$1"
	local deadline=$((SECONDS + 20))

	while [ $SECONDS -lt $deadline ]; do
		local buttons="$(window_buttons)"
		if echo "$buttons" | grep -q "$expected"; then
			echo "$buttons"
			return 0
		fi
		sleep 0.5
	done

	window_buttons
	return 1
}

menu_items() {
	osascript -e "tell application \"System Events\" to tell process \"$PROCESS\" to get name of every menu item of menu 1 of menu bar item 1 of menu bar 1" 2>/dev/null
}

open_menu() {
	osascript -e "tell application \"System Events\" to tell process \"$PROCESS\" to click menu bar item 1 of menu bar 1" >/dev/null 2>&1
	sleep 1
}

# ---------------------------------------------------------------------------
section "1. 首次启动弹出协议窗口"
launch_app

if ! app_running; then
	fail "应用未启动"
else
	ok "应用已启动"
fi

BUTTONS="$(wait_for_buttons "$BTN_AGREE")"
echo "     窗口按钮：$BUTTONS"

if echo "$BUTTONS" | grep -q "$BTN_AGREE" && echo "$BUTTONS" | grep -q "$BTN_DISAGREE"; then
	ok "协议窗口可见且可交互（两个按钮都在）"
else
	fail "协议窗口未出现或按钮缺失"
fi

# ---------------------------------------------------------------------------
section "2. 「不同意并退出」→ 应用退出且不记录接受"
osascript -e "tell application \"System Events\" to tell process \"$PROCESS\" to click button \"$BTN_DISAGREE\" of window 1" >/dev/null 2>&1
sleep 2

if app_running; then
	fail "点击不同意后应用仍在运行"
else
	ok "点击不同意后应用已退出"
fi

if defaults read "$SUITE" acceptedLicenseVersion >/dev/null 2>&1; then
	fail "不同意却仍记录了接受状态"
else
	ok "未记录接受状态"
fi

# ---------------------------------------------------------------------------
section "3. 重新启动 → 「同意并继续」→ 应用继续运行"
launch_app

BUTTONS="$(wait_for_buttons "$BTN_AGREE")"
echo "     窗口按钮：$BUTTONS"
if echo "$BUTTONS" | grep -q "$BTN_AGREE"; then
	ok "协议窗口再次出现"
else
	fail "协议窗口未出现"
fi

osascript -e "tell application \"System Events\" to tell process \"$PROCESS\" to click button \"$BTN_AGREE\" of window 1" >/dev/null 2>&1
sleep 2

if app_running; then
	ok "同意后应用继续运行"
else
	fail "同意后应用退出了"
fi

ACCEPTED="$(defaults read "$SUITE" acceptedLicenseVersion 2>/dev/null || echo '<无>')"
if [ "$ACCEPTED" = "1" ]; then
	ok "已记录接受状态（acceptedLicenseVersion=1）"
else
	fail "未记录接受状态（实际：${ACCEPTED}）"
fi

# ---------------------------------------------------------------------------
section "4. 菜单内容"
open_menu
ITEMS="$(menu_items)"
echo "     菜单项：$ITEMS"

for expected in "$MENU_LANG" "$MENU_HELP" "$MENU_LICENSE" "$MENU_QUIT"; do
	if echo "$ITEMS" | grep -q "$expected"; then
		ok "菜单包含「${expected}」"
	else
		fail "菜单缺少「${expected}」"
	fi
done

# 菜单结构固定 19 项（info + 分隔线 + 7 预设 + 分隔线 + 开关 + 分隔线 + 语言 + 分隔线 + 帮助 + 分隔线 + 协议 + 分隔线 + 退出）。
COUNT="$(printf '%s\n' "$ITEMS" | tr ',' '\n' | wc -l | tr -d ' ')"
if [ "$COUNT" = "19" ]; then
	ok "菜单项数符合规格（19）"
else
	fail "菜单项数为 ${COUNT}，期望 19"
fi

# ---------------------------------------------------------------------------
section "5. 切换语言 → 菜单文案立即改变"
# 语言子菜单固定按母语名显示：English / 日本語 / 简体中文 / 繁體中文。
osascript <<APPLESCRIPT >/dev/null 2>&1
tell application "System Events"
	tell process "$PROCESS"
		set langItem to menu item "$MENU_LANG" of menu 1 of menu bar item 1 of menu bar 1
		perform action "AXShowMenu" of langItem
		delay 1
		click menu item "日本語" of menu 1 of langItem
	end tell
end tell
APPLESCRIPT
sleep 2

open_menu
ITEMS_JA="$(menu_items)"
echo "     切换后菜单项：$ITEMS_JA"

if echo "$ITEMS_JA" | grep -q "この Mac のスリープを抑止"; then
	ok "菜单已切换为日文"
else
	fail "菜单未切换为日文"
fi

STORED="$(defaults read "$SUITE" language 2>/dev/null || echo '<无>')"
if [ "$STORED" = "ja" ]; then
	ok "语言已持久化（language=ja）"
else
	fail "语言未持久化（实际：${STORED}）"
fi

# ---------------------------------------------------------------------------
section "6. 帮助窗口"
osascript -e "tell application \"System Events\" to tell process \"$PROCESS\" to click menu item \"ヘルプ\" of menu 1 of menu bar item 1 of menu bar 1" >/dev/null 2>&1
sleep 3

HELP_TITLE="$(osascript -e "tell application \"System Events\" to tell process \"$PROCESS\" to get name of window 1" 2>/dev/null)"
echo "     帮助窗口标题：$HELP_TITLE"

if [ "$HELP_TITLE" = "KeepAwake ヘルプ" ]; then
	ok "帮助窗口标题随语言变化"
else
	fail "帮助窗口标题异常：$HELP_TITLE"
fi

# ---------------------------------------------------------------------------
section "7. 电源断言（pmset 实测）"
osascript -e "tell application \"System Events\" to tell process \"$PROCESS\" to click menu item \"10 分だけスリープを抑止\" of menu 1 of menu bar item 1 of menu bar 1" >/dev/null 2>&1
sleep 2

APP_PID="$(pgrep -f "$APP/Contents/MacOS/KeepAwake" | head -1)"
HITS="$(pmset -g assertions 2>/dev/null | grep -c "pid $APP_PID.*KeepAwake is keeping your Mac awake")"
if [ "$HITS" -ge 1 ]; then
	ok "断言已生效"
	pmset -g assertions 2>/dev/null | grep "KeepAwake is keeping your Mac awake" | sed 's/^/     /'
else
	fail "断言未在 pmset 中出现"
fi

# 停止 → 断言消失
osascript -e "tell application \"System Events\" to tell process \"$PROCESS\" to click menu item \"解除\" of menu 1 of menu bar item 1 of menu bar 1" >/dev/null 2>&1
sleep 2
LEFTOVER="$(pmset -g assertions 2>/dev/null | grep -c "pid $APP_PID.*KeepAwake is keeping your Mac awake")"
if [ "$LEFTOVER" -ge 1 ]; then
	fail "停止后断言仍残留"
else
	ok "停止后断言消失"
fi

# ---------------------------------------------------------------------------
echo
echo "================================"
echo "  通过: $PASS    失败: $FAIL"
echo "================================"

[ "$FAIL" -eq 0 ]
