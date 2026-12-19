using System;

namespace KeepAwake.Core
{
    /// <summary>
    /// 电源断言的类型。语义与 macOS 版的 <c>AssertionKind</c> 一一对应。
    /// </summary>
    public enum AssertionKind
    {
        /// <summary>
        /// 只阻止系统因空闲而自动睡眠，允许显示器正常关闭。
        /// 对应 <c>ES_SYSTEM_REQUIRED</c>。
        /// </summary>
        PreventSystemSleep,

        /// <summary>
        /// 同时阻止系统与显示器因空闲而休眠。
        /// 对应 <c>ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED</c>。
        /// </summary>
        PreventDisplaySleep
    }

    /// <summary>
    /// 电源断言句柄。
    ///
    /// 抽成接口是为了让 <see cref="KeepAwakeController"/> 能在测试中观察
    /// "断言是否被释放"，而不必真的占用系统电源请求资源。
    /// </summary>
    public interface IPowerAssertion : IDisposable
    {
        /// <summary>断言是否仍然持有。</summary>
        bool IsActive { get; }

        /// <summary>
        /// 切换当前生效的断言类型，**不打断倒计时**。
        /// </summary>
        /// <param name="kind">新的断言类型。</param>
        void UpdateKind(AssertionKind kind);

        /// <summary>释放断言。可重复调用。</summary>
        void Release();
    }

    /// <summary>
    /// 申请电源断言时发生的错误。
    /// </summary>
    public sealed class PowerAssertionException : Exception
    {
        public PowerAssertionException(string message) : base(message)
        {
        }
    }
}
