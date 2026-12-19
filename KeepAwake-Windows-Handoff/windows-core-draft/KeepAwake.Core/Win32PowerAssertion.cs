using System;
using System.Runtime.InteropServices;
using System.Threading;

namespace KeepAwake.Core
{
    /// <summary>
    /// 基于 Win32 <c>SetThreadExecutionState</c> 的电源断言。
    ///
    /// 与 macOS 版 <c>PowerAssertion</c> 的对应关系：
    /// <list type="bullet">
    /// <item><description><c>IOPMAssertionCreateWithName(.preventSystemSleep)</c>
    ///   ↔ <c>SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED)</c></description></item>
    /// <item><description><c>IOPMAssertionCreateWithName(.preventDisplaySleep)</c>
    ///   ↔ <c>SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED)</c></description></item>
    /// <item><description><c>IOPMAssertionRelease</c>
    ///   ↔ <c>SetThreadExecutionState(ES_CONTINUOUS)</c>（清除 required 标志）</description></item>
    /// </list>
    ///
    /// **为什么必须用专用线程**：
    /// <c>SetThreadExecutionState</c> 是**线程级**的 API——设置与清除必须在**同一个线程**上完成，
    /// 否则清除会落到别的线程上，原线程持有的标志会一直残留（这正是"幽灵断言"）。
    /// 因此这里用一个专用后台线程持有标志，所有设置/清除/自检都投递给它执行。
    ///
    /// **为什么线程要一直活着**：系统统计"调用过 SetThreadExecutionState 的线程数"，
    /// 计数归零且无用户输入时系统才会睡眠。进程退出时该线程自然结束，
    /// 系统随之回收电源请求——所以**不会留下幽灵断言**。
    /// </summary>
    public sealed class Win32PowerAssertion : IPowerAssertion
    {
        private const uint ES_CONTINUOUS = 0x80000000;
        private const uint ES_SYSTEM_REQUIRED = 0x00000001;
        private const uint ES_DISPLAY_REQUIRED = 0x00000002;

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern uint SetThreadExecutionState(uint esFlags);

        private readonly object _sync = new object();
        private readonly SemaphoreSlim _signal = new SemaphoreSlim(0, 1);
        private readonly Thread _keeper;

        private long _requestedVersion;
        private long _appliedVersion;
        private int _stopping;
        private bool _hold;
        private bool _accepted;
        private AssertionKind _kind;
        private bool _disposed;

        /// <summary>
        /// 申请断言并启动保活线程。
        /// </summary>
        /// <param name="kind">断言类型。</param>
        /// <exception cref="PowerAssertionException">系统未接受电源请求。</exception>
        public Win32PowerAssertion(AssertionKind kind)
        {
            _kind = kind;
            _hold = true;

            // 版本号从 1 起步：构造函数要等保活线程真正应用过一次才返回。
            Interlocked.Increment(ref _requestedVersion);

            _keeper = new Thread(KeeperLoop)
            {
                IsBackground = true,
                Name = "KeepAwake Power Keeper"
            };
            _keeper.Start();

            WaitForApplied(TimeSpan.FromSeconds(10));

            if (!Volatile.Read(ref _accepted))
            {
                Release();
                throw new PowerAssertionException(
                    "系统未接受电源请求（SetThreadExecutionState 未能设置 ES_SYSTEM_REQUIRED）。");
            }
        }

        /// <summary>断言是否仍然持有。</summary>
        public bool IsActive
        {
            get { lock (_sync) { return _hold; } }
        }

        /// <summary>
        /// 切换当前生效的断言类型，**不打断倒计时**。
        ///
        /// 实现上**先设置新标志、成功后再清除旧标志**——
        /// 任何时刻都至少持有一个有效电源请求，不会出现空窗。
        /// </summary>
        public void UpdateKind(AssertionKind kind)
        {
            lock (_sync)
            {
                if (!_hold || _kind == kind)
                {
                    return;
                }

                _kind = kind;
                Interlocked.Increment(ref _requestedVersion);
            }

            Wake();
            WaitForApplied(TimeSpan.FromSeconds(10));
        }

        /// <summary>释放断言。可重复调用。</summary>
        public void Release()
        {
            lock (_sync)
            {
                if (!_hold)
                {
                    return;
                }

                _hold = false;
                Interlocked.Increment(ref _requestedVersion);
            }

            Wake();
            WaitForApplied(TimeSpan.FromSeconds(10));
        }

        /// <summary>释放资源并停止保活线程。</summary>
        public void Dispose()
        {
            Release();

            lock (_sync)
            {
                if (_disposed)
                {
                    return;
                }

                _disposed = true;
            }

            Volatile.Write(ref _stopping, 1);
            Wake();

            // 不强杀：保活线程是后台线程，进程退出时自然结束，系统随之回收电源请求。
            _keeper.Join(TimeSpan.FromSeconds(2));

            _signal.Dispose();
        }

        /// <summary>把当前标志写入系统，返回调用前的线程执行状态。</summary>
        private static uint Apply(AssertionKind kind, bool hold)
        {
            if (!hold)
            {
                // 清除 required 标志。保留 ES_CONTINUOUS 表示"状态持续到下次调用"。
                return SetThreadExecutionState(ES_CONTINUOUS);
            }

            uint flags = ES_CONTINUOUS | ES_SYSTEM_REQUIRED;
            if (kind == AssertionKind.PreventDisplaySleep)
            {
                flags |= ES_DISPLAY_REQUIRED;
            }

            return SetThreadExecutionState(flags);
        }

        /// <summary>
        /// 自检：设置 → 读回 → 重新设置，**全部在保活线程上完成**。
        ///
        /// <c>SetThreadExecutionState</c> 返回的是**调用前**的线程执行状态，
        /// 因此"读回"能确认系统确实接受了我们要求的标志。
        /// 失败说明这台机器/当前电源方案不接受该请求，此时应向用户报错而不是假装成功。
        /// </summary>
        private static bool SelfCheckOnKeeperThread(AssertionKind kind)
        {
            uint required = ES_SYSTEM_REQUIRED;
            if (kind == AssertionKind.PreventDisplaySleep)
            {
                required |= ES_DISPLAY_REQUIRED;
            }

            Apply(kind, true);
            uint previous = SetThreadExecutionState(ES_CONTINUOUS);
            bool accepted = (previous & required) == required;

            // 无论读回结果如何，都要把标志重新设回去。
            Apply(kind, true);
            return accepted;
        }

        private void KeeperLoop()
        {
            bool selfChecked = false;

            try
            {
                while (Volatile.Read(ref _stopping) == 0)
                {
                    bool hold;
                    AssertionKind kind;
                    long version;

                    lock (_sync)
                    {
                        hold = _hold;
                        kind = _kind;
                        // 版本号与状态在同一把锁内读取，保证"应用的版本"与"应用的状态"一致。
                        version = Volatile.Read(ref _requestedVersion);
                    }

                    if (!selfChecked)
                    {
                        Volatile.Write(ref _accepted, SelfCheckOnKeeperThread(kind));
                        selfChecked = true;
                    }
                    else
                    {
                        Apply(kind, hold);
                    }

                    Volatile.Write(ref _appliedVersion, version);

                    // 等待下一次请求；1 秒是兜底超时，用于确保标志被周期性地重新声明。
                    _signal.Wait(1000);
                }
            }
            catch (Exception)
            {
                // 保活线程里绝不能抛到线程外：未处理异常会终止整个进程。
            }
            finally
            {
                // 线程结束前清除标志：进程退出时不会留下幽灵电源请求。
                try
                {
                    SetThreadExecutionState(ES_CONTINUOUS);
                }
                catch (Exception)
                {
                    // 忽略：进程即将结束，系统会自动回收。
                }
            }
        }

        private void Wake()
        {
            try
            {
                _signal.Release();
            }
            catch (SemaphoreFullException)
            {
                // 已有待处理信号，无需再发。
            }
            catch (ObjectDisposedException)
            {
                // 已释放，忽略。
            }
        }

        private void WaitForApplied(TimeSpan timeout)
        {
            var deadline = DateTime.UtcNow.Add(timeout);
            while (Volatile.Read(ref _appliedVersion) < Volatile.Read(ref _requestedVersion))
            {
                if (DateTime.UtcNow > deadline)
                {
                    throw new TimeoutException("保活线程未在预期时间内应用电源请求标志。");
                }

                Thread.Sleep(5);
            }
        }
    }
}
