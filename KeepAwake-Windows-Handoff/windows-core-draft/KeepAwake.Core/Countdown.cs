using System;
using System.Threading;

namespace KeepAwake.Core
{
    /// <summary>
    /// 倒计时器。与 macOS 版的 <c>CountdownTimer</c> 同构。
    /// </summary>
    public interface ICountdownTimer : IDisposable
    {
        /// <summary>剩余秒数。未启动时为 0。</summary>
        double Remaining { get; }

        /// <summary>开始倒计时。重复调用会以新时长重新开始。</summary>
        void Start(double durationSeconds);

        /// <summary>取消倒计时。</summary>
        void Cancel();

        /// <summary>立即按当前时钟重算一次并回调。</summary>
        void Refresh();

        /// <summary>每秒回调一次，参数为剩余秒数。</summary>
        event Action<double> OnTick;

        /// <summary>倒计时归零时回调一次。</summary>
        event Action OnFinish;
    }

    /// <summary>
    /// 基于单调时钟的倒计时器。
    ///
    /// **关键实现约束**：剩余时间始终由 <c>deadline − 当前时钟</c> 计算，
    /// 而**不是**"每次 tick 减 1 秒"的累减式。
    ///
    /// 原因：系统睡眠期间定时器不会触发。累减式会因此丢失睡眠时长，
    /// 导致唤醒后剩余时间偏大。用 deadline 差值计算则天然正确——因为
    /// <c>QueryUnbiasedInterruptTime</c> 在睡眠期间本身也停走，两者恰好抵消。
    ///
    /// **线程模型**：所有状态变更都在调用 <see cref="IDispatcher.Post"/> 所投递的
    /// 线程（UI 线程）上完成，因此不需要任何锁；定时器回调只负责"投递"。
    /// </summary>
    public sealed class Countdown : ICountdownTimer
    {
        private readonly IMonotonicClock _clock;
        private readonly IDispatcher _dispatcher;
        private readonly object _sync = new object();

        private Timer _timer;
        private double? _deadline;

        /// <summary>每秒回调一次，参数为剩余秒数。</summary>
        public event Action<double> OnTick;

        /// <summary>倒计时归零时回调一次。</summary>
        public event Action OnFinish;

        public Countdown(IMonotonicClock clock, IDispatcher dispatcher)
        {
            _clock = clock ?? throw new ArgumentNullException(nameof(clock));
            _dispatcher = dispatcher ?? throw new ArgumentNullException(nameof(dispatcher));
        }

        /// <summary>剩余秒数。未启动时为 0。</summary>
        public double Remaining
        {
            get
            {
                lock (_sync)
                {
                    if (!_deadline.HasValue)
                    {
                        return 0d;
                    }

                    return Math.Max(0d, _deadline.Value - _clock.SecondsSinceReference());
                }
            }
        }

        /// <summary>开始倒计时。</summary>
        public void Start(double durationSeconds)
        {
            Cancel();

            if (durationSeconds <= 0d)
            {
                OnTick?.Invoke(0d);
                OnFinish?.Invoke();
                return;
            }

            lock (_sync)
            {
                _deadline = _clock.SecondsSinceReference() + durationSeconds;
            }

            _timer = new Timer(OnTimer, null, TimeSpan.Zero, TimeSpan.FromSeconds(1));

            OnTick?.Invoke(Remaining);
        }

        /// <summary>取消倒计时。</summary>
        public void Cancel()
        {
            Timer timer;
            lock (_sync)
            {
                timer = _timer;
                _timer = null;
                _deadline = null;
            }

            timer?.Dispose();
        }

        /// <summary>立即按当前时钟重算一次并回调。</summary>
        public void Refresh()
        {
            Tick();
        }

        /// <summary>释放资源。</summary>
        public void Dispose()
        {
            Cancel();
        }

        private void OnTimer(object state)
        {
            // 定时器回调在线程池线程上；只负责把 tick 投递到 UI 线程。
            try
            {
                _dispatcher.Post(Tick);
            }
            catch (ObjectDisposedException)
            {
                // 外壳已经退出，忽略。
            }
        }

        private void Tick()
        {
            double remaining;

            // 读取 deadline 与计算剩余时间必须在同一把锁内完成：
            // 否则 Cancel() 夹在中间会让"已取消"的倒计时误触发 onFinish。
            lock (_sync)
            {
                if (!_deadline.HasValue)
                {
                    return;
                }

                remaining = Math.Max(0d, _deadline.Value - _clock.SecondsSinceReference());
            }

            if (remaining <= 0d)
            {
                Cancel();
                OnTick?.Invoke(0d);
                OnFinish?.Invoke();
                return;
            }

            OnTick?.Invoke(remaining);
        }
    }
}
