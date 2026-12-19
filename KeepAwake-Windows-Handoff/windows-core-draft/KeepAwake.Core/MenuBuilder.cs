using System;
using System.Collections.Generic;
using System.Globalization;

namespace KeepAwake.Core
{
    /// <summary>
    /// 预设的保持时长。与 macOS 版的 <c>DurationPreset</c> 同构。
    /// </summary>
    public enum DurationPreset
    {
        Minutes10,
        Minutes30,
        Hours1,
        Hours2,
        Hours4,
        Hours12,
        Indefinitely
    }

    /// <summary>预设时长的辅助方法。</summary>
    public static class DurationPresets
    {
        /// <summary>本应用提供的预设，顺序固定。</summary>
        public static readonly IReadOnlyList<DurationPreset> All = new[]
        {
            DurationPreset.Minutes10,
            DurationPreset.Minutes30,
            DurationPreset.Hours1,
            DurationPreset.Hours2,
            DurationPreset.Hours4,
            DurationPreset.Hours12,
            DurationPreset.Indefinitely
        };

        /// <summary>对应的秒数。<c>Indefinitely</c> 为 <c>null</c>。</summary>
        public static double? DurationSeconds(this DurationPreset preset)
        {
            switch (preset)
            {
                case DurationPreset.Minutes10: return 600d;
                case DurationPreset.Minutes30: return 1800d;
                case DurationPreset.Hours1: return 3600d;
                case DurationPreset.Hours2: return 7200d;
                case DurationPreset.Hours4: return 14400d;
                case DurationPreset.Hours12: return 43200d;
                case DurationPreset.Indefinitely: return null;
                default: throw new ArgumentOutOfRangeException(nameof(preset));
            }
        }

        /// <summary>菜单中显示的标题。</summary>
        public static string Title(this DurationPreset preset)
        {
            switch (preset)
            {
                case DurationPreset.Minutes10: return "10 minutes";
                case DurationPreset.Minutes30: return "30 minutes";
                case DurationPreset.Hours1: return "1 hour";
                case DurationPreset.Hours2: return "2 hours";
                case DurationPreset.Hours4: return "4 hours";
                case DurationPreset.Hours12: return "12 hours";
                case DurationPreset.Indefinitely: return "Indefinitely";
                default: throw new ArgumentOutOfRangeException(nameof(preset));
            }
        }

        /// <summary>菜单中显示的完整标题。</summary>
        public static string MenuTitle(this DurationPreset preset)
        {
            return "Keep awake for " + preset.Title();
        }
    }

    /// <summary>
    /// 菜单内容的构建。与 macOS 版的 <c>MenuBuilder</c> 同构，
    /// 文案保持一致，仅把 "Mac" 换成 Windows 上的 "PC"。
    ///
    /// 菜单的**结构**只依赖两件事——是否处于激活状态、以及"允许显示器睡眠"开关状态；
    /// 只有顶部那行标题会每秒变化。因此 UI 层可以只构建一次菜单，之后就地更新标题。
    /// </summary>
    public static class MenuBuilder
    {
        /// <summary>顶部状态行的标题。</summary>
        public static string InfoTitle(KeepAwakeState state, double remaining)
        {
            switch (state)
            {
                case KeepAwakeState.Active:
                    return "Keeping this PC awake — " + Format(remaining);
                case KeepAwakeState.Indefinite:
                    return "Keeping this PC awake";
                default:
                    return "Keep this PC awake";
            }
        }

        /// <summary>激活状态下是否显示 "Deactivate"（停止保持唤醒）项。</summary>
        public static bool ShowsDeactivate(KeepAwakeState state)
        {
            return state != KeepAwakeState.Inactive;
        }

        /// <summary>"Allow display to sleep" 开关的勾选状态。</summary>
        public static bool DisplaySleepToggleIsOn(Settings settings)
        {
            return !settings.KeepDisplayAwake;
        }

        /// <summary>
        /// 把剩余秒数格式化为 "1h 23m" / "23m 05s" 形式。
        /// 与 macOS 版逐字一致。
        /// </summary>
        public static string Format(double remaining)
        {
            int total = (int)Math.Max(0d, Math.Floor(remaining));
            int hours = total / 3600;
            int minutes = (total % 3600) / 60;
            int seconds = total % 60;

            if (hours > 0)
            {
                return string.Format(CultureInfo.InvariantCulture, "{0}h {1:00}m", hours, minutes);
            }

            if (minutes > 0)
            {
                return string.Format(CultureInfo.InvariantCulture, "{0}m {1:00}s", minutes, seconds);
            }

            return seconds.ToString(CultureInfo.InvariantCulture) + "s";
        }
    }
}
