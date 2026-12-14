using System;
using MinePractice.Backend;

namespace MinePractice
{
    /// <summary>
    /// Every piece of text the UI shows, in one language. Each language
    /// overrides every member, so a missing translation is a compile error.
    /// The backend's own messages (inside errors) stay in English.
    /// </summary>
    public abstract class Strings
    {
        protected static readonly bool IsWindows = Environment.OSVersion.Platform == PlatformID.Win32NT;

        public static readonly Strings English = new EnglishStrings();
        public static readonly Strings Chinese = new ChineseStrings();

        /// <summary>The language the UI shows now.</summary>
        public static Strings Current { get; set; } = English;

        /// <summary>The value of the "language" setting.</summary>
        public static Strings ForCode(string? code) => code == Chinese.Code ? Chinese : English;

        /// <summary>The "language" setting's value for this language: "en" or "zh-CN".</summary>
        public abstract string Code { get; }

        /// <summary>The font windows use. Perspex's theme asks for Segoe UI; GTK falls back by itself.</summary>
        public virtual string FontFamily => "Segoe UI";

        protected static string JavaExample => IsWindows
            ? @"C:\Program Files\Java\jdk-21\bin\javaw.exe"
            : "/usr/lib/jvm/java-21-openjdk/bin/java";

        protected static string FolderExample => IsWindows ? @"D:\Minecraft" : "/home/you/minecraft";

        // Common
        public abstract string Cancel { get; }
        public abstract string Close { get; }
        public abstract string Unknown { get; }

        // Main window
        public abstract string Instances { get; }
        public abstract string NewInstance { get; }
        public abstract string Delete { get; }
        public abstract string PlayerName { get; }
        public abstract string Play { get; }
        public abstract string GameLog { get; }
        public abstract string AdvancedOptions { get; }
        public abstract string PickInstanceThenPlay { get; }
        public abstract string BackendNotAvailable { get; }
        public abstract string NoInstancesYet { get; }
        public abstract string InstanceReady { get; }
        public abstract string InstanceNotDownloaded { get; }
        public abstract string InstanceOwnFolder { get; }
        public abstract string InstanceCustomFolder { get; }
        public abstract string KeepsWorldsIn(string name, string folder);
        public abstract string CouldNotTalkToBackend(string error);
        public abstract string CouldNotSetUpFirstInstance(string error);
        public abstract string CouldNotCreateInstance(string error);
        public abstract string CouldNotDelete(string name, string error);
        public abstract string CouldNotOpenAdvancedOptions(string error);
        public abstract string CouldNotOpenMoreFeatures(string error);
        public abstract string CouldNotSaveLanguage(string error);

        // Deleting
        public abstract string DeleteTitle(string name);
        public abstract string DeleteOwnFolder(string folder);
        public abstract string DeleteFormerOwnFolder { get; }
        public abstract string DeleteKeepsCustomFolder(string folder);
        public abstract string DeleteKeepsSharedFolder { get; }

        // Playing
        public abstract string Preparing(string name);
        public abstract string GameClosed(string name);
        public abstract string GameStopped(string exitCode);
        public abstract string CouldNotStart(string name, string error);
        public abstract string GameRunning(string version);
        public abstract string Downloading(string filesDone, string filesTotal, double mbDone, double mbTotal);
        public abstract string CheckingFiles { get; }
        public abstract string CheckingVersion { get; }
        public abstract string CheckingJava { get; }
        public abstract string CheckingAssets { get; }
        public abstract string PreparingNatives { get; }
        public abstract string StartingMinecraft { get; }

        // New instance
        public abstract string NewInstanceHint { get; }
        public abstract string ShowAllVersions { get; }
        public abstract string Name { get; }
        public abstract string Create { get; }
        public abstract string Creating { get; }
        public abstract string Downloaded { get; }
        public abstract string Latest { get; }
        public abstract string LoadingVersions { get; }
        public abstract string OfflineVersionList { get; }
        public abstract string PickVersionFirst { get; }
        public abstract string CouldNotLoadVersions(string error);
        public abstract string VersionType(string type);

        // Advanced options
        public abstract string NothingToChangeHere { get; }
        public abstract string Downloads { get; }
        public abstract string MojangRecommended { get; }
        public abstract string BmclapiMirror { get; }
        public abstract string ChecksumHint { get; }
        public abstract string MemoryAndJavaArguments { get; }
        public abstract string MemoryInMb { get; }
        public abstract string ExtraJavaArguments { get; }
        public abstract string JavaArgumentsHint { get; }
        public abstract string ThisInstance(string name);
        public abstract string GameFolder { get; }
        public abstract string FolderShared { get; }
        public abstract string FolderOwn { get; }
        public abstract string FolderCustom { get; }
        public abstract string FolderHint(string inUse);
        public abstract string Java { get; }
        public abstract string JavaHint { get; }
        public abstract string Save { get; }
        public abstract string MemoryNotANumber { get; }

        // More features
        public abstract string MoreFeatures { get; }
        public abstract string MoreFeaturesHint { get; }
        public abstract string FeatureUnavailable(string reason);

        // Server status
        public abstract string ServerStatus { get; }
        public abstract string ServerStatusDescription { get; }
        public abstract string ServerStatusHint(string instance);
        public abstract string ServerStatusHintNoInstance { get; }
        public abstract string ServerAddress { get; }
        public abstract string Check { get; }
        public abstract string Refresh { get; }
        public abstract string ReadingServerList { get; }
        public abstract string NoServersInList(string instance);
        public abstract string CouldNotReadServerList(string error);
        public abstract string TypedHere { get; }
        public abstract string Checking { get; }
        public abstract string ServerOnline(long online, long max, string version, long latencyMs);
        public abstract string ServerUnreachable(string detail);

        // Language
        public abstract string Language { get; }
        public abstract string LanguageHint { get; }
        public abstract string Ok { get; }

        /// <summary>
        /// What went wrong, for the player. The backend's message is English;
        /// other languages explain the error code and keep it as the detail.
        /// </summary>
        public abstract string Describe(BackendException error);
    }

    internal sealed class EnglishStrings : Strings
    {
        public override string Code => "en";

        public override string Cancel => "Cancel";
        public override string Close => "Close";
        public override string Unknown => "unknown";

        public override string Instances => "Instances";
        public override string NewInstance => "New instance";
        public override string Delete => "Delete";
        public override string PlayerName => "Player name";
        public override string Play => "Play";
        public override string GameLog => "Game log";
        public override string AdvancedOptions => "Advanced options";
        public override string PickInstanceThenPlay => "Pick an instance, then press Play.";
        public override string BackendNotAvailable => "The backend is not available.";
        public override string NoInstancesYet => "No instances yet. Press New instance to make one.";
        public override string InstanceReady => "ready to play";
        public override string InstanceNotDownloaded => "downloads when you first play it";
        public override string InstanceOwnFolder => "own folder";
        public override string InstanceCustomFolder => "custom folder";
        public override string KeepsWorldsIn(string name, string folder) => $"{name} keeps its worlds in {folder}";
        public override string CouldNotTalkToBackend(string error) => $"Could not talk to the backend: {error}";
        public override string CouldNotSetUpFirstInstance(string error) => $"Could not set up your first instance ({error}). Press New instance to try again.";
        public override string CouldNotCreateInstance(string error) => $"Could not create the instance: {error}";
        public override string CouldNotDelete(string name, string error) => $"Could not delete {name}: {error}";
        public override string CouldNotOpenAdvancedOptions(string error) => $"Could not open the advanced options: {error}";
        public override string CouldNotOpenMoreFeatures(string error) => $"Could not open More features: {error}";
        public override string CouldNotSaveLanguage(string error) => $"The language could not be saved, so it lasts until you close the launcher: {error}";

        public override string DeleteTitle(string name) => $"Delete {name}?";
        public override string DeleteOwnFolder(string folder) => $"This also deletes its own game folder, with its worlds, mods and options, for good:\n{folder}";
        public override string DeleteFormerOwnFolder => "This also deletes the folder it used to have of its own, with its worlds, mods and options, for good.";
        public override string DeleteKeepsCustomFolder(string folder) => $"Its game folder is kept:\n{folder}";
        public override string DeleteKeepsSharedFolder => "Your worlds stay in the shared game folder, where your other instances can still play them.";

        public override string Preparing(string name) => $"Preparing {name}…";
        public override string GameClosed(string name) => $"{name} closed.";
        public override string GameStopped(string exitCode) => $"Minecraft stopped with exit code {exitCode}. See the log below.";
        public override string CouldNotStart(string name, string error) => $"Could not start {name}: {error}";
        public override string GameRunning(string version) => $"Minecraft {version} is running, please wait for its window to appear.";
        public override string Downloading(string filesDone, string filesTotal, double mbDone, double mbTotal) =>
            $"Downloading {filesDone}/{filesTotal} files ({mbDone:0.0} of {mbTotal:0.0} MB)";
        public override string CheckingFiles => "Checking files…";
        public override string CheckingVersion => "Checking the version…";
        public override string CheckingJava => "Checking Java…";
        public override string CheckingAssets => "Checking game assets…";
        public override string PreparingNatives => "Preparing native libraries…";
        public override string StartingMinecraft => "Starting Minecraft…";

        public override string NewInstanceHint => "Pick the Minecraft version to play. It shares your worlds with your other instances.";
        public override string ShowAllVersions => "Show snapshots and old versions";
        public override string Name => "Name";
        public override string Create => "Create";
        public override string Creating => "Creating…";
        public override string Downloaded => "downloaded";
        public override string Latest => "latest";
        public override string LoadingVersions => "Loading the version list…";
        public override string OfflineVersionList => "No connection to Mojang: showing the version list saved last time.";
        public override string PickVersionFirst => "Pick a version first.";
        public override string CouldNotLoadVersions(string error) => $"Could not load the version list: {error}";
        public override string VersionType(string type) => type;

        public override string NothingToChangeHere => "You don't need to change anything here to play.";
        public override string Downloads => "Downloads";
        public override string MojangRecommended => "Mojang (recommended)";
        public override string BmclapiMirror => "BMCLAPI mirror: faster in mainland China";
        public override string ChecksumHint => "Every file is checked against Mojang's checksums either way. If the mirror fails, Mojang is used.";
        public override string MemoryAndJavaArguments => "Memory and Java arguments";
        public override string MemoryInMb => "Memory for the game, in MB";
        public override string ExtraJavaArguments => "Extra Java arguments";
        public override string JavaArgumentsHint => "For example: -XX:+UseG1GC. Applies to every instance.";
        public override string ThisInstance(string name) => $"This instance: {name}";
        public override string GameFolder => "Game folder (worlds, options, resource packs)";
        public override string FolderShared => "Shared with your other instances (recommended)";
        public override string FolderOwn => "Its own folder, kept apart from the others";
        public override string FolderCustom => "A folder you choose:";
        public override string FolderHint(string inUse) => $"For example: {FolderExample}. Now in use: {inUse}. Changing this moves no files; a folder of its own starts empty.";
        public override string Java => "Java";
        public override string JavaHint => $"Leave empty and the launcher picks and downloads the right Java. For example: {JavaExample}";
        public override string Save => "Save";
        public override string MemoryNotANumber => "Memory must be a whole number of MB, for example 4096.";

        public override string MoreFeatures => "More features";
        public override string MoreFeaturesHint => "Extras you don't need to play.";
        public override string FeatureUnavailable(string reason) => $"Not available here: {reason}";

        public override string ServerStatus => "Server status";
        public override string ServerStatusDescription => "See which multiplayer servers are online, how many players they have, and their message of the day.";
        public override string ServerStatusHint(string instance) => $"The servers in the multiplayer list of {instance}, and any address you check here. Addresses you type aren't saved: add them in the game to keep them.";
        public override string ServerStatusHintNoInstance => "Type a server's address to check it. Addresses you type aren't saved.";
        public override string ServerAddress => "Server address, for example mc.example.com or 192.168.1.5:25565";
        public override string Check => "Check";
        public override string Refresh => "Refresh";
        public override string ReadingServerList => "Reading the multiplayer list…";
        public override string NoServersInList(string instance) => $"The multiplayer list of {instance} is empty. Type an address above, or add servers in the game.";
        public override string CouldNotReadServerList(string error) => $"Could not read the multiplayer list: {error}";
        public override string TypedHere => "typed here";
        public override string Checking => "Checking…";
        public override string ServerOnline(long online, long max, string version, long latencyMs) =>
            $"Online · {online}/{max} players · {version} · {latencyMs} ms";
        public override string ServerUnreachable(string detail) => $"Can't be reached: {detail}";

        public override string Language => "Language";
        public override string LanguageHint => "Choose the language of the launcher.";
        public override string Ok => "OK";

        public override string Describe(BackendException error) => error.Message;
    }

    /// <summary>
    /// Simplified Chinese, deliberately in the style of Microsoft's machine
    /// translations ("微软式中文"): idioms taken word for word, "我们" and
    /// "您" everywhere. The standard terms (实例, 高级选项, ...) stay standard,
    /// and anything about deleting files says exactly what happens.
    /// </summary>
    internal sealed class ChineseStrings : Strings
    {
        public override string Code => "zh-CN";

        // Both systems would fall back for Chinese by themselves, but then
        // the Chinese sits too low next to the Latin font's metrics.
        public override string FontFamily => Ui.ChineseFont;

        public override string Cancel => "取消";
        public override string Close => "关闭";
        public override string Unknown => "未知";

        public override string Instances => "实例";
        public override string NewInstance => "新的实例";
        public override string Delete => "删除";
        public override string PlayerName => "玩家名";
        public override string Play => "启动游戏";
        public override string GameLog => "游戏日志";
        public override string AdvancedOptions => "高级选项";
        public override string PickInstanceThenPlay => "请挑选一个实例，然后按压启动游戏。";
        public override string BackendNotAvailable => "后端不是可用的。";
        public override string NoInstancesYet => "还没有实例。按压“新的实例”来制作一个。";
        public override string InstanceReady => "准备好被玩";
        public override string InstanceNotDownloaded => "将在您第一次玩它的时候下载";
        public override string InstanceOwnFolder => "它自己的文件夹";
        public override string InstanceCustomFolder => "自定义的文件夹";
        public override string KeepsWorldsIn(string name, string folder) => $"{name} 将它的世界保持在 {folder} 中";
        public override string CouldNotTalkToBackend(string error) => $"我们无法与后端交谈：{error}";
        public override string CouldNotSetUpFirstInstance(string error) => $"我们无法为您设置您的第一个实例（{error}）。按压“新的实例”以再次尝试。";
        public override string CouldNotCreateInstance(string error) => $"无法创建该实例：{error}";
        public override string CouldNotDelete(string name, string error) => $"无法删除 {name}：{error}";
        public override string CouldNotOpenAdvancedOptions(string error) => $"无法打开高级选项：{error}";
        public override string CouldNotOpenMoreFeatures(string error) => $"无法打开更多功能：{error}";
        public override string CouldNotSaveLanguage(string error) => $"语言无法被保存，所以它只持续到您关闭启动器为止：{error}";

        public override string DeleteTitle(string name) => $"删除 {name}？";
        public override string DeleteOwnFolder(string folder) => $"这也将永远地删除它自己的游戏文件夹，连同它的世界、模组和选项：\n{folder}";
        public override string DeleteFormerOwnFolder => "这也将永远地删除它过去曾经拥有的它自己的文件夹，连同它的世界、模组和选项。";
        public override string DeleteKeepsCustomFolder(string folder) => $"它的游戏文件夹被保留：\n{folder}";
        public override string DeleteKeepsSharedFolder => "您的世界停留在共用的游戏文件夹中，在那里您的其他实例仍然可以玩它们。";

        public override string Preparing(string name) => $"正在准备 {name}… 好东西就要来了。";
        public override string GameClosed(string name) => $"{name} 已关闭。让我们重回正轨。";
        public override string GameStopped(string exitCode) => $"头抬起！Minecraft 以退出代码 {exitCode} 停止了。请在下面看日志。";
        public override string CouldNotStart(string name, string error) => $"无法启动 {name}：{error}";
        public override string GameRunning(string version) => $"请坐和放宽。Minecraft {version} 正在运行，请等待它的窗口出现。";
        public override string Downloading(string filesDone, string filesTotal, double mbDone, double mbTotal) =>
            $"正在下载 {filesDone}/{filesTotal} 个文件（{mbTotal:0.0} MB 中的 {mbDone:0.0} MB）";
        public override string CheckingFiles => "正在检查文件…";
        public override string CheckingVersion => "正在检查该版本…";
        public override string CheckingJava => "正在检查 Java…";
        public override string CheckingAssets => "正在检查游戏资产…";
        public override string PreparingNatives => "正在准备本机库…";
        public override string StartingMinecraft => "正在启动 Minecraft…";

        public override string NewInstanceHint => "挑选要玩的 Minecraft 版本。它与您的其他实例共用您的世界。";
        public override string ShowAllVersions => "显示快照和旧的版本";
        public override string Name => "名称";
        public override string Create => "创建";
        public override string Creating => "正在创建…";
        public override string Downloaded => "已下载";
        public override string Latest => "最新";
        public override string LoadingVersions => "正在加载版本列表… 请坐和放宽。";
        public override string OfflineVersionList => "没有到 Mojang 的连接：正在显示上一次被保存的版本列表。";
        public override string PickVersionFirst => "请首先挑选一个版本。";
        public override string CouldNotLoadVersions(string error) => $"无法加载版本列表：{error}";

        public override string VersionType(string type) => type switch
        {
            "release" => "正式版",
            "snapshot" => "快照",
            "old_beta" => "远古 Beta",
            "old_alpha" => "远古 Alpha",
            _ => type,
        };

        public override string NothingToChangeHere => "为了玩，您不需要更改这里的任何东西。";
        public override string Downloads => "下载";
        public override string MojangRecommended => "Mojang（推荐的）";
        public override string BmclapiMirror => "BMCLAPI 镜像：在中国大陆更快";
        public override string ChecksumHint => "无论哪种方式，每个文件都会针对 Mojang 的校验和进行检查。如果镜像失败，Mojang 被使用。";
        public override string MemoryAndJavaArguments => "内存和 Java 参数";
        public override string MemoryInMb => "用于游戏的内存，以 MB 为单位";
        public override string ExtraJavaArguments => "额外 Java 参数";
        public override string JavaArgumentsHint => "例如：-XX:+UseG1GC。应用于每一个实例。";
        public override string ThisInstance(string name) => $"这个实例：{name}";
        public override string GameFolder => "游戏文件夹（世界、选项、资源包）";
        public override string FolderShared => "与您的其他实例共用（推荐的）";
        public override string FolderOwn => "独立文件夹，与其他的保持分开";
        public override string FolderCustom => "一个由您选择的文件夹：";
        public override string FolderHint(string inUse) => $"例如：{FolderExample}。现在正在使用中：{inUse}。更改这个不会移动任何文件；独立文件夹从空的开始。";
        public override string Java => "Java";
        public override string JavaHint => $"将它保留为空，启动器会为您挑选并下载正确的 Java。例如：{JavaExample}";
        public override string Save => "保存";
        public override string MemoryNotANumber => "内存必须是一个以 MB 为单位的整数，例如 4096。";

        public override string MoreFeatures => "更多功能";
        public override string MoreFeaturesHint => "为了玩，您不需要这些额外的东西。但是它们在这里为您。";
        public override string FeatureUnavailable(string reason) => $"此功能在这里不是可用的：{reason}";

        public override string ServerStatus => "服务器状态";
        public override string ServerStatusDescription => "看见哪些多人游戏服务器是在线的，它们拥有多少玩家，以及它们的今日消息。";
        public override string ServerStatusHint(string instance) => $"{instance} 的多人游戏列表中的服务器，以及您在这里检查的任何地址。您键入的地址不会被保存：在游戏中添加它们以保持它们。";
        public override string ServerStatusHintNoInstance => "键入一个服务器的地址以检查它。您键入的地址不会被保存。";
        public override string ServerAddress => "服务器地址，例如 mc.example.com 或 192.168.1.5:25565";
        public override string Check => "检查";
        public override string Refresh => "刷新";
        public override string ReadingServerList => "正在读取多人游戏列表… 请坐和放宽。";
        public override string NoServersInList(string instance) => $"{instance} 的多人游戏列表是空的。在上面键入一个地址，或者在游戏中添加服务器。";
        public override string CouldNotReadServerList(string error) => $"我们无法读取多人游戏列表：{error}";
        public override string TypedHere => "在这里被键入";
        public override string Checking => "正在检查…";
        public override string ServerOnline(long online, long max, string version, long latencyMs) =>
            $"在线 · {max} 个玩家中的 {online} 个 · {version} · {latencyMs} 毫秒";
        public override string ServerUnreachable(string detail) => $"无法被到达（详细信息：{detail}）";

        public override string Language => "语言";
        public override string LanguageHint => "选择启动器的语言。";
        public override string Ok => "确定";

        public override string Describe(BackendException error)
        {
            var meaning = error.Code switch
            {
                "http_error" => "我们无法到达下载服务器。请检查您的互联网连接。",
                "download_failed" => "一些文件无法被下载。",
                "bad_response" => "服务器用我们不理解的数据回答了。",
                "bad_archive" => "一个被下载的存档无法被解包。",
                "unsupported" => "这在您的平台上不被支持。",
                "instance_running" => "该实例正在运行。请首先关闭游戏。",
                "helper_unavailable" => "一个被需要的部件（mp-helper）不是可用的。",
                "server_unreachable" => "我们无法到达该服务器。",
                "bad_file" => "一个文件无法被读取。它可能是损坏的。",
                BackendException.NotRunning => "后端没有在运行。",
                _ => null,
            };

            return meaning == null ? error.Message : $"{meaning}（详细信息：{error.Message}）";
        }
    }
}
