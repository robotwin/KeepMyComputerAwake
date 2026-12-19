using System;
using System.Runtime.InteropServices;

namespace KeepAwake.Core
{
    /// <summary>
    /// 单调时钟抽象。与 macOS 版的 <c>MonotonicClock</c> 同构。
    /// </summary>
    public interface IMonotonicClock
    {
        /// <summary>
        /// 距某个固定参考点的秒数。必须**单调递增**，且不受用户修改系统时间影响。
        /// </summary>
        double SecondsSinceReference();
    }

    /// <summary>
    /// 跨线程调度器抽象。
    ///
    /// 抽成接口是为了让 <see cref="KeepAwakeCore.Countdown"/> 不依赖 WinForms：
    /// 核心层只管把回调"投递"出去，具体怎么回到 UI 线程由外壳决定。
    /// </summary>
    public interface IDispatcher
    {
        /// <summary>把一段代码投递到 UI 线程执行。</summary>
        void Post(Action action);
    }

    /// <summary>
    /// 基于 Win32 <c>QueryUnbiasedInterruptTime</c> 的时钟。
    ///
    /// **为什么是它**：微软文档原文——"The unbiased interrupt-time count
    /// **does not include** time the system spends in sleep or hibernation."
    /// 也就是它只统计系统处于**工作状态**的时间，与 macOS 版的
    /// <c>SuspendingClock</c> 语义完全一致（两者都排除睡眠时长）。
    ///
    /// **反例**：<c>Environment.TickCount64</c> / <c>Stopwatch</c>（QPC）
    /// **包含**睡眠时长，用它们算倒计时会在睡眠 8 小时后少掉 8 小时。
    ///
    /// 单位：返回值为 100 纳秒（0.1 微秒）计数的整数，1 秒 = 10,000,000 个单位。
    /// </summary>
    public sealed class UnbiasedInterruptClock : IMonotonicClock
    {
        private const double TicksPerSecond = 10_000_000d;

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool QueryUnbiasedInterruptTime(out ulong unbiasedTime);

        private double _last;

        /// <summary>
        /// 初始化并自检该 API 是否可用。
        /// </summary>
        /// <exception cref="InvalidOperationException">系统不支持该 API。</exception>
        public UnbiasedInterruptClock()
        {
            if (!QueryUnbiasedInterruptTime(out ulong probe))
            {
                throw new InvalidOperationException(
                    "QueryUnbiasedInterruptTime 调用失败，系统不支持排除睡眠时长的时钟。");
            }

            _last = probe / TicksPerSecond;
        }

        /// <summary>距参考点的秒数（开机以来的**有效工作**时长）。</summary>
        public double SecondsSinceReference()
        {
            if (!QueryUnbiasedInterruptTime(out ulong value))
            {
                // 读取失败时保持上次值：不推进时间，也不让异常冒到定时器线程上。
                return _last;
            }

            double seconds = value / TicksPerSecond;
            if (seconds > _last)
            {
                _last = seconds;
            }

            return _last;
        }
    }
}
