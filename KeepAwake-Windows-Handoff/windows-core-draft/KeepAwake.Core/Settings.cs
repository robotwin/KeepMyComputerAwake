using System;
using System.IO;
using System.Xml.Serialization;

namespace KeepAwake.Core
{
    /// <summary>
    /// 用户设置。与 macOS 版的 <c>Settings</c> 同构。
    /// </summary>
    public sealed class Settings : IEquatable<Settings>
    {
        /// <summary>上次选择的时长（秒）。<c>null</c> 表示上次选的是"一直保持"。</summary>
        public double? LastDuration { get; set; }

        /// <summary>是否同时阻止显示器睡眠。</summary>
        public bool KeepDisplayAwake { get; set; } = true;

        /// <summary>默认值。</summary>
        public static Settings Default => new Settings();

        /// <summary>该设置对应的断言类型。</summary>
        public AssertionKind AssertionKind =>
            KeepDisplayAwake ? AssertionKind.PreventDisplaySleep : AssertionKind.PreventSystemSleep;

        public bool Equals(Settings other)
        {
            if (other is null)
            {
                return false;
            }

            return LastDuration.Equals(other.LastDuration) && KeepDisplayAwake == other.KeepDisplayAwake;
        }

        public override bool Equals(object obj) => Equals(obj as Settings);

        public override int GetHashCode() =>
            (LastDuration?.GetHashCode() ?? 0) ^ KeepDisplayAwake.GetHashCode();

        public override string ToString() =>
            $"Settings(LastDuration={LastDuration}, KeepDisplayAwake={KeepDisplayAwake})";
    }

    /// <summary>
    /// 设置的持久化（XML 文件）。
    ///
    /// 存放位置：<c>%LocalAppData%\KeepAwake\settings.xml</c>。
    /// 选文件而不是注册表：便于备份与查看，也不给注册表添乱。
    /// </summary>
    public sealed class SettingsStore
    {
        /// <summary>默认的设置文件路径。</summary>
        public static string DefaultPath => Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "KeepAwake",
            "settings.xml");

        private readonly string _path;

        public SettingsStore(string path = null)
        {
            _path = path ?? DefaultPath;
        }

        /// <summary>读取当前设置；文件不存在或损坏时返回默认值。</summary>
        public Settings Load()
        {
            try
            {
                if (!File.Exists(_path))
                {
                    return Settings.Default;
                }

                var serializer = new XmlSerializer(typeof(Settings));
                using (FileStream stream = File.OpenRead(_path))
                {
                    return (Settings)serializer.Deserialize(stream) ?? Settings.Default;
                }
            }
            catch (Exception)
            {
                // 设置损坏不是致命错误：退回默认值即可。
                return Settings.Default;
            }
        }

        /// <summary>保存设置。</summary>
        public void Save(Settings settings)
        {
            if (settings == null)
            {
                throw new ArgumentNullException(nameof(settings));
            }

            try
            {
                string directory = Path.GetDirectoryName(_path);
                if (!string.IsNullOrEmpty(directory))
                {
                    Directory.CreateDirectory(directory);
                }

                var serializer = new XmlSerializer(typeof(Settings));
                using (FileStream stream = File.Create(_path))
                {
                    serializer.Serialize(stream, settings);
                }
            }
            catch (Exception error)
            {
                throw new InvalidOperationException("无法保存设置文件：" + _path, error);
            }
        }
    }
}
