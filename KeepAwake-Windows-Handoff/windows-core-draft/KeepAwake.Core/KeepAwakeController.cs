using System;

namespace KeepAwake.Core
{
    /// <summary>
    /// 应用状态。与 macOS 版的 <c>KeepAwakeState</c> 同构。
    /// </summary>
    public enum KeepAwakeState
    {
        /// <summary>未保持唤醒。</summary>
        Inactive,

        /// <summary>正在保持唤醒，剩余秒数见 <see cref="KeepAwakeController.Remaining"/>。</summary>
        Active,

        /// <summary>一直保持唤醒，无倒计时。</summary>
        Indefinite
    }

    /// <summary>
    /// 电源断言的创建抽象，便于测试注入。
    /// </summary>
    public interface IPowerAssertionFactory
    {
        /// <summary>创建断言。</summary>
        /// <param name="kind">断言类型。</param>
        /// <returns>断言句柄。</returns>
        IPowerAssertion Create(AssertionKind kind);
    }

    /// <summary>默认工厂：直接使用 Win32 <c>SetThreadExecutionState</c>。</summary>
    public sealed class SystemPowerAssertionFactory : IPowerAssertionFactory
    {
        public IPowerAssertion Create(AssertionKind kind)
        {
            return new Win32PowerAssertion(kind);
        }
    }

    /// <summary>
    /// 保持唤醒的控制器。与 macOS 版的 <c>KeepAwakeController</c> 同构。
    ///
    /// **核心不变量**：电源请求与倒计时器**必须成对**创建与释放。
    /// 任何一条退出路径都不得留下活跃电源请求——否则用户的机器会被永久保持唤醒。
    ///
    /// **线程模型**：所有公开方法都必须在同一个线程（UI 线程）上调用，
    /// 内部不做加锁——与 macOS 版"全在主线程"的模型一致。
    /// </summary>
    public sealed class KeepAwakeController : IDisposable
    {
        /// <summary>电源请求的提示文本（会出现在 <c>powercfg /requests</c> 里）。</summary>
        public const string AssertionName = "KeepAwake is keeping your PC awake";

        private readonly IPowerAssertionFactory _assertionFactory;
        private readonly ICountdownTimer _countdown;

        private IPowerAssertion _assertion;
        private bool _disposed;

        /// <summary>当前状态。</summary>
        public KeepAwakeState State { get; private set; } = KeepAwakeState.Inactive;

        /// <summary>剩余秒数。<c>Inactive</c> 为 0，<c>Indefinite</c> 为 -1（无倒计时）。</summary>
        public double Remaining
        {
            get
            {
                switch (State)
                {
                    case KeepAwakeState.Active:
                        return _countdown.Remaining;
                    case KeepAwakeState.Indefinite:
                        return -1d;
                    default:
                        return 0d;
                }
            }
        }

        /// <summary>状态变化回调。</summary>
        public event Action<KeepAwakeState> OnStateChange;

        /// <summary>发生错误时的回调（例如系统拒绝电源请求）。</summary>
        public event Action<Exception> OnError;

        public KeepAwakeController(IPowerAssertionFactory assertionFactory, ICountdownTimer countdown)
        {
            _assertionFactory = assertionFactory ?? throw new ArgumentNullException(nameof(assertionFactory));
            _countdown = countdown ?? throw new ArgumentNullException(nameof(countdown));

            _countdown.OnTick += HandleTick;
            _countdown.OnFinish += HandleFinish;
        }

        /// <summary>
        /// 开始保持唤醒。
        /// </summary>
        /// <param name="durationSeconds">保持时长（秒）。传 <c>null</c> 表示一直保持。</param>
        /// <param name="kind">断言类型。</param>
        public void Activate(double? durationSeconds, AssertionKind kind)
        {
            // 重入保护：先完整清理上一轮状态，避免出现两个电源请求或残留计时器。
            Deactivate();

            try
            {
                _assertion = _assertionFactory.Create(kind);
            }
            catch (Exception error)
            {
                _assertion = null;
                State = KeepAwakeState.Inactive;
                OnStateChange?.Invoke(KeepAwakeState.Inactive);
                OnError?.Invoke(error);
                return;
            }

            if (!durationSeconds.HasValue)
            {
                State = KeepAwakeState.Indefinite;
                OnStateChange?.Invoke(KeepAwakeState.Indefinite);
                return;
            }

            if (durationSeconds.Value <= 0d)
            {
                // 时长为 0 没有"保持"的意义：不能进入 active 状态，
                // 否则会出现"状态显示在保持唤醒、实际却没有电源请求"的矛盾态。
                _assertion.Release();
                _assertion.Dispose();
                _assertion = null;
                State = KeepAwakeState.Inactive;
                OnStateChange?.Invoke(KeepAwakeState.Inactive);
                return;
            }

            _countdown.Start(durationSeconds.Value);
            State = KeepAwakeState.Active;
            OnStateChange?.Invoke(KeepAwakeState.Active);
        }

        /// <summary>停止保持唤醒，释放电源请求与计时器。</summary>
        public void Deactivate()
        {
            // 顺序很重要：先取消计时器，避免 tick 回调在断言释放后仍访问状态。
            _countdown.Cancel();

            if (_assertion != null)
            {
                _assertion.Release();
                _assertion.Dispose();
                _assertion = null;
            }

            if (State == KeepAwakeState.Inactive)
            {
                return;
            }

            State = KeepAwakeState.Inactive;
            OnStateChange?.Invoke(KeepAwakeState.Inactive);
        }

        /// <summary>
        /// 更换当前生效的断言类型，**不打断倒计时**。
        ///
        /// 用于"允许显示器睡眠"开关：用户在保持唤醒期间切换时，
        /// 正在生效的电源请求必须立即跟着变，否则菜单勾选状态会与实际不一致。
        /// </summary>
        /// <param name="kind">新的断言类型。</param>
        public void UpdateAssertionKind(AssertionKind kind)
        {
            if (State == KeepAwakeState.Inactive || _assertion == null)
            {
                return;
            }

            try
            {
                _assertion.UpdateKind(kind);
            }
            catch (Exception error)
            {
                // 保留旧请求继续生效，同时上报错误。
                OnError?.Invoke(error);
            }
        }

        /// <summary>释放资源。</summary>
        public void Dispose()
        {
            if (_disposed)
            {
                return;
            }

            _disposed = true;
            Deactivate();
            _countdown.Dispose();
        }

        private void HandleTick(double remaining)
        {
            if (State != KeepAwakeState.Active)
            {
                return;
            }

            OnStateChange?.Invoke(KeepAwakeState.Active);
        }

        private void HandleFinish()
        {
            if (_assertion != null)
            {
                _assertion.Release();
                _assertion.Dispose();
                _assertion = null;
            }

            State = KeepAwakeState.Inactive;
            OnStateChange?.Invoke(KeepAwakeState.Inactive);
        }
    }
}
