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
        public abstract string NoInstanceForOptions { get; }
        public abstract string SomethingWentWrong { get; }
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

        // Advanced options: the command line (mp)
        public abstract string CommandLine { get; }
        public abstract string CommandLineShort { get; }
        public abstract string CommandLineHint(string dir, bool appImage);
        public abstract string CommandLineReady { get; }
        public abstract string CommandLineBlocked(string path);
        public abstract string SetUpMpButton { get; }
        public abstract string SetUpMp { get; }
        public abstract string SetUp { get; }
        public abstract string MpSetUp { get; }
        public abstract string MpAdded(string dir, string? file);
        public abstract string MpAddLine(string line);

        // Mods (Advanced options and the loader dialogs)
        public abstract string PrepareForMods { get; }
        public abstract string PrepareForModsHint { get; }
        public abstract string SharedNeedsNoMods { get; }
        public abstract string Mods { get; }
        public abstract string LoaderInstalled(string loader);
        public abstract string ModsHint(string version);
        public abstract string OpenModsFolder { get; }
        public abstract string ChangeLoaderVersion { get; }
        public abstract string UninstallLoader { get; }
        public abstract string UninstallLoaderTitle(string loader);
        public abstract string UninstallLoaderMessage(string folder);
        public abstract string ChooseLoader { get; }
        public abstract string ChooseLoaderHint(string version);
        public abstract string LoadingLoaders { get; }
        public abstract string OfflineLoaderList { get; }
        public abstract string CouldNotLoadLoaders(string error);
        public abstract string NoBuildFor(string version);
        public abstract string LoaderUnreachable(string loader);
        public abstract string MoreVersions { get; }
        public abstract string Installing(string loader);
        public abstract string CheckingLoader { get; }
        public abstract string AllLoaderVersions { get; }
        public abstract string AllLoaderVersionsHint { get; }
        public abstract string Beta { get; }
        public abstract string Install { get; }
        public abstract string PickLoaderVersionFirst { get; }

        // Mods and modpacks
        public abstract string FromModpack { get; }
        public abstract string FromModpackHint { get; }
        public abstract string OpenModpackFile { get; }
        public abstract string ModpackFiles { get; }
        public abstract string Open { get; }
        public abstract string PickModpackFirst { get; }
        public abstract string ReadingModpack { get; }
        public abstract string ImportModpack { get; }
        public abstract string Import { get; }
        public abstract string ModpackPlays(string minecraft, string? loader);
        public abstract string ModpackSize(int files, double megabytes);
        public abstract string ModpackTrust(int jars);
        public abstract string OptionalFiles { get; }
        public abstract string ImportCancelled { get; }
        public abstract string Cancelling { get; }
        public abstract string UnpackingModpack { get; }
        public abstract string Searching { get; }
        public abstract string NothingFound { get; }
        public abstract string CouldNotSearch(string error);
        public abstract string ByAuthor(string author, long downloads);
        public abstract string Installed { get; }
        public abstract string ManageMods { get; }
        public abstract string AddMods { get; }
        public abstract string AddModsHint(string version, string loader);
        public abstract string PickModFirst { get; }
        public abstract string CheckingMod { get; }
        public abstract string ModAlreadyThere(string mod);
        public abstract string ModsAdded(string mods);
        public abstract string AlsoInstalls(string mods);
        public abstract string Replaces(string mods);
        public abstract string NeededButOff(string mods);
        public abstract string WantsOtherVersion(string mods);
        public abstract string TurnOff { get; }
        public abstract string TurnOn { get; }
        public abstract string IsOff { get; }
        public abstract string RemoveModTitle(string mod);
        public abstract string RemoveModMessage { get; }
        public abstract string OthersNeedIt(string mods);
        public abstract string FromThePack { get; }
        public abstract string NeededByOthers { get; }
        public abstract string ReadingMods { get; }
        public abstract string NoModsYet { get; }
        public abstract string ModsOffline { get; }
        public abstract string ModCount(int count);
        public abstract string ModsStayBehindTitle { get; }
        public abstract string ModsStayBehind(int count, string folder);

        // Shaders (Advanced options and the shader dialogs)
        public abstract string PrepareForShaders { get; }
        public abstract string PrepareForShadersWithLoaderHint { get; }
        public abstract string SharedNeedsNoModsOrShaders { get; }
        public abstract string Shaders { get; }
        public abstract string ShaderInstalled(string shader);
        public abstract string ShadersHint(string version);
        public abstract string OpenShaderpacksFolder { get; }
        public abstract string ChangeShaderVersion { get; }
        public abstract string UninstallShader { get; }
        public abstract string UninstallShaderTitle(string shader);
        public abstract string UninstallShaderMessage(bool iris, string folder);
        public abstract string UninstallLoaderWithIrisMessage(string folder);
        public abstract string ChooseShader { get; }
        public abstract string ChooseShaderHint(string version);
        public abstract string LoadingShaders { get; }
        public abstract string CouldNotLoadShaders(string error);
        public abstract string OptiFineIncompatible(string loader);
        public abstract string OptiFineBlocksMods { get; }
        public abstract string CheckingShader { get; }
        public abstract string AllShaderVersions { get; }
        public abstract string AllShaderVersionsHint { get; }

        // Copying worlds
        public abstract string CopyingWorlds { get; }
        public abstract string CopyingWorldsProgress(string filesDone, string filesTotal, double mbDone, double mbTotal);
        public abstract string CopyAmount(double mbDone, double mbTotal, int percent);
        public abstract string Speed(double mbPerSecond);
        public abstract string TimeLeft(string time);
        public abstract string Duration(TimeSpan time);
        public abstract string ModdedWorldWarningTitle { get; }
        public abstract string ModdedWorldWarning { get; }
        public abstract string Continue { get; }
        public abstract string WorldsAlreadyThere { get; }
        public abstract string WorldsAlreadyThereHint { get; }
        public abstract string ApplyToAll { get; }
        public abstract string KeepBoth { get; }
        public abstract string Replace { get; }
        public abstract string Skip { get; }
        public abstract string WorldsReplaced { get; }
        public abstract string BackupSaved(string world, string path);
        public abstract string OpenBackupFolder { get; }

        // About
        public abstract string About { get; }
        public abstract string LauncherVersion(string version);
        public abstract string AboutTagline { get; }
        public abstract string MadeBy { get; }
        public abstract string OpenAuthorPage { get; }
        public abstract string ProjectAddress { get; }
        public abstract string OpenProjectPage { get; }
        public abstract string License { get; }
        public abstract string LicenseHint { get; }
        public abstract string ThirdPartyLicenses { get; }
        public abstract string NotAnOfficialProduct { get; }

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

        // Accounts
        public abstract string Account { get; }
        public abstract string Accounts { get; }
        public abstract string AccountsDescription { get; }
        public abstract string AccountsHint { get; }
        public abstract string Offline { get; }
        public abstract string OfflineDetail(string name);
        public abstract string SignedInAs(string server, string username);
        public abstract string SignedInThroughBrowser(string server);
        public abstract string PlaysNow { get; }
        public abstract string Use { get; }
        public abstract string Remove { get; }
        public abstract string RemoveTitle(string name);
        public abstract string RemoveMessage(string name, string server);
        public abstract string CouldNotChangeAccount(string error);
        public abstract string CheckingAccount { get; }
        public abstract string GettingAuthlibInjector { get; }

        // Adding an account
        public abstract string AddAccount { get; }
        public abstract string AddAccountHint { get; }
        public abstract string MicrosoftAccount { get; }
        public abstract string SignInWith { get; }
        public abstract string AddAnyAccountHint { get; }
        public abstract string MicrosoftHint { get; }
        public abstract string MicrosoftCodeHint { get; }
        public abstract string SkinServer { get; }
        public abstract string LittleSkinRecommended { get; }
        public abstract string OtherSkinServer { get; }
        public abstract string OtherSkinServerHint { get; }
        public abstract string EmailOrPlayerName { get; }
        public abstract string Password { get; }
        public abstract string PasswordHint { get; }
        public abstract string PickPlayer { get; }
        public abstract string SignIn { get; }
        public abstract string SignInInBrowser { get; }
        public abstract string SigningIn { get; }
        public abstract string Register { get; }
        public abstract string CheckingSkinServer { get; }
        public abstract string SkinServerFound(string name);
        public abstract string BrowserSignInUnavailable { get; }
        public abstract string EnterSkinServer { get; }
        public abstract string EnterEmailAndPassword { get; }
        public abstract string BrowserCodeHint { get; }
        public abstract string OpenSignInPage { get; }
        public abstract string OrOpenThisPage { get; }
        public abstract string WaitingForBrowser(int minutes, int seconds);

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
        public override string NoInstanceForOptions => "Pick an instance in the main window to change its game folder, its Java or its mods here.";
        public override string SomethingWentWrong => "Something went wrong";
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
        public override string FolderHint(string inUse) => $"For example: {FolderExample}. Now in use: {inUse}.";
        public override string Java => "Java";
        public override string JavaHint => $"Leave empty and the launcher picks and downloads the right Java. For example: {JavaExample}";
        public override string Save => "Save";
        public override string MemoryNotANumber => "Memory must be a whole number of MB, for example 4096.";

        public override string CommandLine => "Command line";
        public override string CommandLineShort => "Type mp in a terminal to use the launcher.";
        public override string CommandLineHint(string dir, bool appImage) => appImage
            ? $"Type mp in a terminal to do what this window does. MinePractice can put a small mp that starts this AppImage in {dir}, and that folder on your PATH."
            : $"Type mp in a terminal to do what this window does. MinePractice can put {dir} on your PATH.";
        public override string CommandLineReady => "Ready: type mp help in a new terminal.";
        public override string CommandLineBlocked(string path) => $"{path} belongs to another program, so MinePractice leaves it alone.";
        public override string SetUpMpButton => "Set up mp…";
        public override string SetUpMp => "Set up mp";
        public override string SetUp => "Set up";
        public override string MpSetUp => "mp is set up";
        public override string MpAdded(string dir, string? file) => file == null
            ? $"Added {dir} to your PATH. Open a new terminal and type mp help."
            : $"Added {dir} to your PATH in {file}. Open a new terminal and type mp help.";
        public override string MpAddLine(string line) => $"MinePractice doesn't know where your shell keeps its PATH. Add this line to your shell's settings, then open a new terminal:\n\n{line}";

        public override string PrepareForMods => "Prepare for mods";
        public override string PrepareForModsHint => "Installs a mod loader (Fabric, Forge, NeoForge or Quilt) or a shader loader (Iris or OptiFine). The instance then plays in a folder of its own, with copies of your worlds.";
        public override string SharedNeedsNoMods => "Instances with mods need a folder of their own.";
        public override string Mods => "Mods";
        public override string LoaderInstalled(string loader) => $"Mod loader: {loader}";
        public override string ModsHint(string version) => $"Put mods made for this loader and Minecraft {version} in the mods folder.";
        public override string OpenModsFolder => "Open the mods folder";
        public override string ChangeLoaderVersion => "Change version";
        public override string UninstallLoader => "Uninstall the loader";
        public override string UninstallLoaderTitle(string loader) => $"Uninstall {loader}?";
        public override string UninstallLoaderMessage(string folder) => $"The instance stops loading mods. Its mods, worlds and folder stay where they are, in {folder}. Nothing is deleted.";
        public override string ChooseLoader => "Choose a mod loader";
        public override string ChooseLoaderHint(string version) => $"Click a loader to install its latest version for Minecraft {version}.";
        public override string LoadingLoaders => "Getting the loaders' versions…";
        public override string OfflineLoaderList => "No connection: these are the versions saved last time.";
        public override string CouldNotLoadLoaders(string error) => $"Couldn't get the mod loaders: {error}";
        public override string NoBuildFor(string version) => $"No build for {version} yet";
        public override string LoaderUnreachable(string loader) => $"{loader}'s server can't be reached";
        public override string MoreVersions => "More versions";
        public override string Installing(string loader) => $"Installing {loader}…";
        public override string CheckingLoader => "Checking the mod loader…";
        public override string AllLoaderVersions => "All versions of the mod loaders";
        public override string AllLoaderVersionsHint => "The loaders take turns, newest first. #1 is a loader's newest version, #2 the one before it.";
        public override string Beta => "beta";
        public override string Install => "Install";
        public override string PickLoaderVersionFirst => "Pick a version first.";

        public override string FromModpack => "From a modpack";
        public override string FromModpackHint => "A modpack is a collection of mods that somebody put together. It becomes a new instance, with a game folder of its own. These are from Modrinth.";
        public override string OpenModpackFile => "Open a file…";
        public override string ModpackFiles => "Modrinth modpacks";
        public override string Open => "Open";
        public override string PickModpackFirst => "Pick a modpack first.";
        public override string ReadingModpack => "Reading the modpack…";
        public override string ImportModpack => "Import a modpack";
        public override string Import => "Import";
        public override string ModpackPlays(string minecraft, string? loader) => $"Minecraft {minecraft}" + (loader == null ? string.Empty : $" with {loader}");
        public override string ModpackSize(int files, double megabytes) => $"{files} files to download, {megabytes:0} MB in all. Minecraft itself may come on top.";
        public override string ModpackTrust(int jars) => jars == 0 ? "Mods are programs: import only modpacks you trust." : $"Mods are programs. {jars} of these came inside the pack, not from Modrinth: import it only if you trust its author.";
        public override string OptionalFiles => "Optional: tick what you want";
        public override string ImportCancelled => "The import was cancelled. Nothing was changed.";
        public override string Cancelling => "Cancelling…";
        public override string UnpackingModpack => "Unpacking the modpack's files…";
        public override string Searching => "Searching…";
        public override string NothingFound => "Nothing found.";
        public override string CouldNotSearch(string error) => $"Couldn't search Modrinth: {error}";
        public override string ByAuthor(string author, long downloads) => $"by {author} · {downloads:N0} downloads";
        public override string Installed => "Installed";
        public override string ManageMods => "Manage mods…";
        public override string AddMods => "Add mods";
        public override string AddModsHint(string version, string loader) => $"Mods from Modrinth for Minecraft {version} and {loader}. What a mod needs comes with it. Mods are programs: add only ones you trust.";
        public override string PickModFirst => "Pick a mod first.";
        public override string CheckingMod => "Checking what the mod needs…";
        public override string ModAlreadyThere(string mod) => $"{mod} is already there, in the version that fits best.";
        public override string ModsAdded(string mods) => $"Added: {mods}";
        public override string AlsoInstalls(string mods) => $"This also installs what it needs: {mods}.";
        public override string Replaces(string mods) => $"This replaces {mods}.";
        public override string NeededButOff(string mods) => $"It needs mods that are turned off: {mods}. Turn them on afterwards.";
        public override string WantsOtherVersion(string mods) => $"It asks for another version of {mods} than the one you have, which stays. If the game doesn't start, look there first.";
        public override string TurnOff => "Turn off";
        public override string TurnOn => "Turn on";
        public override string IsOff => "Off";
        public override string RemoveModTitle(string mod) => $"Remove {mod}?";
        public override string RemoveModMessage => "Its file is deleted. You can add it again later.";
        public override string OthersNeedIt(string mods) => $"These mods need it and may not work without it: {mods}.";
        public override string FromThePack => "From the modpack";
        public override string NeededByOthers => "Needed by another mod";
        public override string ReadingMods => "Looking at the mods…";
        public override string NoModsYet => "No mods yet.";
        public override string ModsOffline => "No connection: some mods show only their file names.";
        public override string ModCount(int count) => count == 1 ? "1 mod" : $"{count} mods";
        public override string ModsStayBehindTitle => "The mods stay behind";
        public override string ModsStayBehind(int count, string folder) => $"Only worlds are copied to the new folder. The instance's {count} mods stay in {folder}, and it won't load them until you copy them yourself.";

        public override string PrepareForShaders => "Prepare for shaders";
        public override string PrepareForShadersWithLoaderHint => "Install Iris and Sodium for this instance.";
        public override string SharedNeedsNoModsOrShaders => "Instances with mods or shaders need a game folder of their own.";
        public override string Shaders => "Shaders";
        public override string ShaderInstalled(string shader) => $"Shader: {shader}";
        public override string ShadersHint(string version) => $"Put shader packs for Minecraft {version} in the shaderpacks folder.";
        public override string OpenShaderpacksFolder => "Open shaderpacks";
        public override string ChangeShaderVersion => "Change shader version";
        public override string UninstallShader => "Uninstall shaders";
        public override string UninstallShaderTitle(string shader) => $"Uninstall {shader}?";
        public override string UninstallShaderMessage(bool iris, string folder) => iris
            ? $"Removes the Iris and Sodium jars installed by MinePractice. Your shader packs, worlds and other mods stay in {folder}."
            : $"The instance stops loading OptiFine. Your shader packs, worlds and folder stay in {folder}. Nothing is deleted.";
        public override string UninstallLoaderWithIrisMessage(string folder) => $"The instance stops loading mods and removes the Iris and Sodium jars installed by MinePractice. Your other mods, shader packs and worlds stay in {folder}.";
        public override string ChooseShader => "Choose a shader loader";
        public override string ChooseShaderHint(string version) => $"Click a shader loader to install its latest version for Minecraft {version}. Iris adds Fabric and Sodium if needed.";
        public override string LoadingShaders => "Getting the shader loaders' versions…";
        public override string CouldNotLoadShaders(string error) => $"Couldn't get the shader loaders: {error}";
        public override string OptiFineIncompatible(string loader) => $"Doesn't work with {loader}; use Iris instead";
        public override string OptiFineBlocksMods => "OptiFine doesn't work with Fabric, Forge, NeoForge or Quilt. Uninstall OptiFine first to install a mod loader.";
        public override string CheckingShader => "Checking the shader loader…";
        public override string AllShaderVersions => "All versions of the shader loaders";
        public override string AllShaderVersionsHint => "The shader loaders take turns, newest first. #1 is a loader's newest version, #2 the one before it.";

        public override string CopyingWorlds => "Copying your worlds";
        public override string CopyingWorldsProgress(string filesDone, string filesTotal, double mbDone, double mbTotal) =>
            $"Copying your worlds: {filesDone}/{filesTotal} files ({mbDone:0.0} of {mbTotal:0.0} MB)";
        public override string CopyAmount(double mbDone, double mbTotal, int percent) => $"{percent}% · {mbDone:0.0} of {mbTotal:0.0} MB";
        public override string Speed(double mbPerSecond) => $"{mbPerSecond:0.0} MB/s";
        public override string TimeLeft(string time) => $"About {time} left";
        public override string Duration(TimeSpan time) => time.TotalSeconds < 60
            ? $"{Math.Max(1, (int)Math.Ceiling(time.TotalSeconds))} s"
            : $"{(int)Math.Ceiling(time.TotalMinutes)} min";
        public override string ModdedWorldWarningTitle => "Worlds played with mods";
        public override string ModdedWorldWarning => "These worlds were played with mods. Without the mods, they may not open, or blocks and items from mods will be gone.";
        public override string Continue => "Continue";
        public override string WorldsAlreadyThere => "Some worlds are already there";
        public override string WorldsAlreadyThereHint => "The new folder already has worlds with these names. Choose what to do with each one. Replace keeps the old world in minepractice-backups.";
        public override string ApplyToAll => "For all:";
        public override string KeepBoth => "Keep both";
        public override string Replace => "Replace";
        public override string Skip => "Skip";
        public override string WorldsReplaced => "Worlds replaced";
        public override string BackupSaved(string world, string path) => $"We replaced {world}. The old copy is saved in {path}.";
        public override string OpenBackupFolder => "Open the backup folder";

        public override string About => "About MinePractice";
        public override string LauncherVersion(string version) => $"Version {version}";
        public override string AboutTagline => "A Minecraft launcher you can just open and play.";
        public override string MadeBy => "Made by";
        public override string OpenAuthorPage => "Open the author's page";
        public override string ProjectAddress => "Project";
        public override string OpenProjectPage => "Open the project page";
        public override string License => "License";
        public override string LicenseHint => "MinePractice is free and open source, under the MIT License:";
        public override string ThirdPartyLicenses => "Third-party licenses";
        public override string NotAnOfficialProduct => "Not an official Minecraft product. Not affiliated with Mojang or Microsoft.";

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

        public override string Account => "Account";
        public override string Accounts => "Accounts";
        public override string AccountsDescription => "Sign in to LittleSkin or another skin server, to play with your skin and join servers that use it.";
        public override string AccountsHint => "Choose the account Play uses. Offline works in singleplayer and on servers in offline mode. A skin-server account shows your skin, and lets you join servers that sign players in with that skin server.";
        public override string Offline => "Offline";
        public override string OfflineDetail(string name) => $"Plays as {name}, the player name on the main window. No skin.";
        public override string SignedInAs(string server, string username) => $"{server} · {username}";
        public override string SignedInThroughBrowser(string server) => $"{server} · signed in through the browser";
        public override string PlaysNow => "Plays";
        public override string Use => "Use";
        public override string Remove => "Remove";
        public override string RemoveTitle(string name) => $"Remove {name}?";
        public override string RemoveMessage(string name, string server) => $"MinePractice signs {name} out of {server} and forgets it. Your account on {server} and your skin stay as they are, and you can sign in again at any time.";
        public override string CouldNotChangeAccount(string error) => $"Could not change the accounts: {error}";
        public override string CheckingAccount => "Checking your account…";
        public override string GettingAuthlibInjector => "Getting authlib-injector, which skin servers need. This happens once…";

        public override string AddAccount => "Add an account";
        public override string MicrosoftAccount => "Microsoft account";
        public override string SignInWith => "Sign in with";
        public override string AddAnyAccountHint => "Sign in with the account you bought Minecraft with, or with a skin server account.";
        public override string MicrosoftHint => "For the account that owns Minecraft: Java Edition. You sign in on Microsoft's own page: press “Sign in in the browser”.";
        public override string MicrosoftCodeHint => "Open Microsoft's page, enter this code and sign in there. Then come back here.";
        public override string AddAccountHint => "Sign in with your skin server account. No account yet? Press Register.";
        public override string SkinServer => "Skin server";
        public override string LittleSkinRecommended => "LittleSkin (recommended)";
        public override string OtherSkinServer => "Another skin server (Yggdrasil), at this address:";
        public override string OtherSkinServerHint => "For example skins.example.com. It must use HTTPS.";
        public override string EmailOrPlayerName => "Email or player name";
        public override string Password => "Password";
        public override string PasswordHint => "Your password only goes to the skin server, to sign in. MinePractice never saves it.";
        public override string PickPlayer => "This account has several players. Pick the one to play as, then press Sign in again.";
        public override string SignIn => "Sign in";
        public override string SignInInBrowser => "Sign in in the browser";
        public override string SigningIn => "Signing in…";
        public override string Register => "Register";
        public override string CheckingSkinServer => "Checking the skin server…";
        public override string SkinServerFound(string name) => $"{name} is ready. You can also sign in in the browser.";
        public override string BrowserSignInUnavailable => "This skin server doesn't let MinePractice sign in through the browser yet. Sign in with your password.";
        public override string EnterSkinServer => "Type the skin server's address first.";
        public override string EnterEmailAndPassword => "Type your email or player name, and your password.";
        public override string BrowserCodeHint => "Open the sign-in page, sign in there, enter this code and pick your player. Then come back here.";
        public override string OpenSignInPage => "Open the sign-in page";
        public override string OrOpenThisPage => "Or open this page yourself:";
        public override string WaitingForBrowser(int minutes, int seconds) => $"Waiting for you to sign in. The code works for {minutes}:{seconds:00} more.";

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
        public override string NoInstanceForOptions => "在主窗口里挑选一个实例，就能在这里更改它的游戏文件夹、Java 和模组。";
        public override string SomethingWentWrong => "出了点问题";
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
        public override string FolderHint(string inUse) => $"例如：{FolderExample}。当前正在使用：{inUse}。";
        public override string Java => "Java";
        public override string JavaHint => $"将它保留为空，启动器会为您挑选并下载正确的 Java。例如：{JavaExample}";
        public override string Save => "保存";
        public override string MemoryNotANumber => "内存必须是一个以 MB 为单位的整数，例如 4096。";

        public override string CommandLine => "命令行";
        public override string CommandLineShort => "在一个终端中键入 mp 来使用启动器。";
        public override string CommandLineHint(string dir, bool appImage) => appImage
            ? $"在一个终端中键入 mp，就能做这个窗口所做的事。MinePractice 可以在 {dir} 中放置一个启动这个 AppImage 的小的 mp，并将该文件夹添加到您的 PATH。"
            : $"在一个终端中键入 mp，就能做这个窗口所做的事。MinePractice 可以将 {dir} 添加到您的 PATH。";
        public override string CommandLineReady => "已准备好：在新的终端中键入 mp help。";
        public override string CommandLineBlocked(string path) => $"{path} 属于另一个程序，所以 MinePractice 不更改它。";
        public override string SetUpMpButton => "设置 mp…";
        public override string SetUpMp => "设置 mp";
        public override string SetUp => "设置";
        public override string MpSetUp => "mp 已被设置好";
        public override string MpAdded(string dir, string? file) => file == null
            ? $"已将 {dir} 添加到您的 PATH。请打开一个新的终端并键入 mp help。"
            : $"已在 {file} 中将 {dir} 添加到您的 PATH。请打开一个新的终端并键入 mp help。";
        public override string MpAddLine(string line) => $"MinePractice 不知道您的 shell 在哪里保存它的 PATH。请将这一行添加到您的 shell 的设置中，然后打开一个新的终端：\n\n{line}";

        public override string PrepareForMods => "为添加模组作准备";
        public override string PrepareForModsHint => "安装模组加载器（Fabric、Forge、NeoForge 或 Quilt）或光影加载器（Iris 或 OptiFine）。该实例将在其自己的文件夹中游玩，您的世界会被复制到那里。";
        public override string SharedNeedsNoMods => "具有模组的实例需要其自己的文件夹。";
        public override string Mods => "模组";
        public override string LoaderInstalled(string loader) => $"模组加载器：{loader}";
        public override string ModsHint(string version) => $"请将为这个加载器和 Minecraft {version} 制作的模组放入模组文件夹。";
        public override string OpenModsFolder => "打开模组文件夹";
        public override string ChangeLoaderVersion => "更改版本";
        public override string UninstallLoader => "卸载框架";
        public override string UninstallLoaderTitle(string loader) => $"卸载 {loader}？";
        public override string UninstallLoaderMessage(string folder) => $"该实例将停止加载模组。它的模组、世界和文件夹将保持在它们所在的位置，在 {folder} 中。没有任何东西会被删除。";
        public override string ChooseLoader => "选择模组加载器";
        public override string ChooseLoaderHint(string version) => $"单击一个加载器以安装其适用于 Minecraft {version} 的最新版本。";
        public override string LoadingLoaders => "正在获取加载器的版本…";
        public override string OfflineLoaderList => "没有连接：这些是上次被保存的版本。";
        public override string CouldNotLoadLoaders(string error) => $"无法获取模组加载器：{error}";
        public override string NoBuildFor(string version) => $"尚无适用于 {version} 的版本";
        public override string LoaderUnreachable(string loader) => $"我们无法到达 {loader} 的服务器";
        public override string MoreVersions => "更多版本";
        public override string Installing(string loader) => $"正在安装 {loader}…";
        public override string CheckingLoader => "正在检查模组加载器…";
        public override string AllLoaderVersions => "模组加载器的所有版本";
        public override string AllLoaderVersionsHint => "加载器轮流排列，最新的在前。#1 是一个加载器的最新版本，#2 是它之前的那一个。";
        public override string Beta => "测试版";
        public override string Install => "安装";
        public override string PickLoaderVersionFirst => "请首先挑选一个版本。";

        public override string FromModpack => "从整合包";
        public override string FromModpackHint => "整合包是某人放在一起的一组模组。它会成为一个新的实例，具有其自己的游戏文件夹。这些来自 Modrinth。";
        public override string OpenModpackFile => "打开文件…";
        public override string ModpackFiles => "Modrinth 整合包";
        public override string Open => "打开";
        public override string PickModpackFirst => "请首先选择一个整合包。";
        public override string ReadingModpack => "正在读取整合包…";
        public override string ImportModpack => "导入整合包";
        public override string Import => "导入";
        public override string ModpackPlays(string minecraft, string? loader) => $"Minecraft {minecraft}" + (loader == null ? string.Empty : $"，使用 {loader}");
        public override string ModpackSize(int files, double megabytes) => $"要下载 {files} 个文件，总共 {megabytes:0} MB。可能还需要下载 Minecraft 自身。";
        public override string ModpackTrust(int jars) => jars == 0 ? "模组是程序：请仅导入您信任的整合包。" : $"模组是程序。其中 {jars} 个来自整合包的内部，而不是来自 Modrinth：请仅在您信任它的作者时导入它。";
        public override string OptionalFiles => "可选：请勾选您想要的";
        public override string ImportCancelled => "导入被取消了。没有任何东西被更改。";
        public override string Cancelling => "正在取消…";
        public override string UnpackingModpack => "正在解包整合包的文件…";
        public override string Searching => "正在搜索…";
        public override string NothingFound => "没有找到任何东西。";
        public override string CouldNotSearch(string error) => $"无法搜索 Modrinth：{error}";
        public override string ByAuthor(string author, long downloads) => $"作者 {author} · {downloads:N0} 次下载";
        public override string Installed => "已安装";
        public override string ManageMods => "管理模组…";
        public override string AddMods => "添加模组";
        public override string AddModsHint(string version, string loader) => $"来自 Modrinth 的模组，适用于 Minecraft {version} 和 {loader}。一个模组所需要的东西会随它而来。模组是程序：请仅添加您信任的那些。";
        public override string PickModFirst => "请首先选择一个模组。";
        public override string CheckingMod => "正在检查该模组需要什么…";
        public override string ModAlreadyThere(string mod) => $"{mod} 已经在那里了，并且是最合适的版本。";
        public override string ModsAdded(string mods) => $"已添加：{mods}";
        public override string AlsoInstalls(string mods) => $"这也会安装它所需要的：{mods}。";
        public override string Replaces(string mods) => $"这会替换 {mods}。";
        public override string NeededButOff(string mods) => $"它需要已停用的模组：{mods}。请在之后启用它们。";
        public override string WantsOtherVersion(string mods) => $"它要求 {mods} 的另一个版本，而您拥有的那个会被保留。如果游戏无法启动，请首先查看那里。";
        public override string TurnOff => "停用";
        public override string TurnOn => "启用";
        public override string IsOff => "已停用";
        public override string RemoveModTitle(string mod) => $"移除 {mod}？";
        public override string RemoveModMessage => "它的文件会被删除。您可以稍后再次添加它。";
        public override string OthersNeedIt(string mods) => $"这些模组需要它，没有它可能不工作：{mods}。";
        public override string FromThePack => "来自整合包";
        public override string NeededByOthers => "被另一个模组需要";
        public override string ReadingMods => "正在查看模组…";
        public override string NoModsYet => "还没有模组。";
        public override string ModsOffline => "没有连接：一些模组仅显示它们的文件名。";
        public override string ModCount(int count) => $"{count} 个模组";
        public override string ModsStayBehindTitle => "模组会留在原处";
        public override string ModsStayBehind(int count, string folder) => $"只有世界会被复制到新的文件夹。该实例的 {count} 个模组停留在 {folder} 中，在您自己复制它们之前，它不会加载它们。";

        public override string PrepareForShaders => "为添加光影作准备";
        public override string PrepareForShadersWithLoaderHint => "为此实例安装 Iris 和 Sodium。";
        public override string SharedNeedsNoModsOrShaders => "具有模组或光影的实例需要其自己的文件夹。";
        public override string Shaders => "光影";
        public override string ShaderInstalled(string shader) => $"光影加载器：{shader}";
        public override string ShadersHint(string version) => $"请将适用于 Minecraft {version} 的光影包放入光影包文件夹。";
        public override string OpenShaderpacksFolder => "打开光影包文件夹";
        public override string ChangeShaderVersion => "更改光影版本";
        public override string UninstallShader => "卸载光影";
        public override string UninstallShaderTitle(string shader) => $"卸载 {shader}？";
        public override string UninstallShaderMessage(bool iris, string folder) => iris
            ? $"这将移除由 MinePractice 安装的 Iris 和 Sodium 文件。您的光影包、世界和其他模组停留在 {folder} 中。"
            : $"该实例将停止加载 OptiFine。您的光影包、世界和文件夹停留在 {folder} 中。没有任何东西会被删除。";
        public override string UninstallLoaderWithIrisMessage(string folder) => $"该实例将停止加载模组，并移除由 MinePractice 安装的 Iris 和 Sodium 文件。您的其他模组、光影包和世界停留在 {folder} 中。";
        public override string ChooseShader => "选择光影加载器";
        public override string ChooseShaderHint(string version) => $"单击一个光影加载器以安装其适用于 Minecraft {version} 的最新版本。如有必要，Iris 会自动安装 Fabric 和 Sodium。";
        public override string LoadingShaders => "正在获取光影加载器的版本…";
        public override string CouldNotLoadShaders(string error) => $"无法获取光影加载器：{error}";
        public override string OptiFineIncompatible(string loader) => $"与 {loader} 不兼容；请改用 Iris";
        public override string OptiFineBlocksMods => "OptiFine 与 Fabric、Forge、NeoForge 或 Quilt 不兼容。请先卸载 OptiFine 再安装模组加载器。";
        public override string CheckingShader => "正在检查光影加载器…";
        public override string AllShaderVersions => "光影加载器的所有版本";
        public override string AllShaderVersionsHint => "光影加载器轮流排列，最新的在前。#1 是一个加载器的最新版本，#2 是它之前的那一个。";

        public override string CopyingWorlds => "正在复制您的世界";
        public override string CopyingWorldsProgress(string filesDone, string filesTotal, double mbDone, double mbTotal) =>
            $"正在复制您的世界 {filesDone}/{filesTotal} 个文件（{mbTotal:0.0} MB 中的 {mbDone:0.0} MB）";
        public override string CopyAmount(double mbDone, double mbTotal, int percent) => $"{percent}% · {mbTotal:0.0} MB 中的 {mbDone:0.0} MB";
        public override string Speed(double mbPerSecond) => $"{mbPerSecond:0.0} MB/秒";
        public override string TimeLeft(string time) => $"大约剩余 {time}";
        public override string Duration(TimeSpan time) => time.TotalSeconds < 60
            ? $"{Math.Max(1, (int)Math.Ceiling(time.TotalSeconds))} 秒"
            : $"{(int)Math.Ceiling(time.TotalMinutes)} 分钟";
        public override string ModdedWorldWarningTitle => "曾有模组的世界";
        public override string ModdedWorldWarning => "这些世界曾在有模组的情况下游玩。如果没有这些模组，它们可能无法打开，或者来自模组的方块和物品将会消失。";
        public override string Continue => "继续";
        public override string WorldsAlreadyThere => "一些世界已经在那里了";
        public override string WorldsAlreadyThereHint => "新的文件夹已经具有这些名称的世界。请为每一个选择要做什么。替换会将旧的世界保留在 minepractice-backups 中。";
        public override string ApplyToAll => "对于所有：";
        public override string KeepBoth => "保留两者";
        public override string Replace => "替换";
        public override string Skip => "跳过";
        public override string WorldsReplaced => "世界已被替换";
        public override string BackupSaved(string world, string path) => $"我们已替换 {world}。旧的副本已保存在 {path}。";
        public override string OpenBackupFolder => "打开备份文件夹";

        public override string About => "关于 MinePractice";
        public override string LauncherVersion(string version) => $"版本 {version}";
        public override string AboutTagline => "一个您可以只是打开然后玩的 Minecraft 启动器。";
        public override string MadeBy => "制作人";
        public override string OpenAuthorPage => "打开制作人的页面";
        public override string ProjectAddress => "项目地址";
        public override string OpenProjectPage => "打开项目页面";
        public override string License => "许可证";
        public override string LicenseHint => "MinePractice 是免费的和开放源代码的，在 MIT 许可证之下（它的文本停留在英语中）：";
        public override string ThirdPartyLicenses => "第三方许可证";
        public override string NotAnOfficialProduct => "不是官方的 Minecraft 产品。与 Mojang 或 Microsoft 没有关联。";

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

        public override string Account => "账户";
        public override string Accounts => "账户";
        public override string AccountsDescription => "登录到 LittleSkin 或另一个皮肤服务器，以带着您的皮肤玩，并加入使用它的服务器。";
        public override string AccountsHint => "选择启动游戏所使用的账户。离线在单人游戏中和处于离线模式的服务器上工作。皮肤服务器账户显示您的皮肤，并让您加入用该皮肤服务器为玩家登录的服务器。";
        public override string Offline => "离线";
        public override string OfflineDetail(string name) => $"作为 {name} 玩，也就是主窗口上的玩家名。没有皮肤。";
        public override string SignedInAs(string server, string username) => $"{server} · {username}";
        public override string SignedInThroughBrowser(string server) => $"{server} · 通过浏览器被登录";
        public override string PlaysNow => "正在被用于游戏";
        public override string Use => "使用";
        public override string Remove => "移除";
        public override string RemoveTitle(string name) => $"移除 {name}？";
        public override string RemoveMessage(string name, string server) => $"MinePractice 将把 {name} 从 {server} 登出并忘记它。您在 {server} 上的账户和您的皮肤保持原样，并且您可以在任何时候再次登录。";
        public override string CouldNotChangeAccount(string error) => $"我们无法更改账户：{error}";
        public override string CheckingAccount => "正在检查您的账户…";
        public override string GettingAuthlibInjector => "正在获取 authlib-injector，皮肤服务器需要它。这只发生一次… 请坐和放宽。";

        public override string AddAccount => "添加一个账户";
        public override string MicrosoftAccount => "Microsoft 账户";
        public override string SignInWith => "登录方式";
        public override string AddAnyAccountHint => "用您购买 Minecraft 的账户登录，或者用一个皮肤服务器账户登录。";
        public override string MicrosoftHint => "适用于拥有 Minecraft: Java 版的账户。您在 Microsoft 自己的页面上登录：请按“在浏览器中登录”。";
        public override string MicrosoftCodeHint => "打开 Microsoft 的页面，输入这个代码并在那里登录。然后回到这里。";
        public override string AddAccountHint => "用您的皮肤服务器账户登录。还没有账户？按压“注册”。";
        public override string SkinServer => "皮肤服务器";
        public override string LittleSkinRecommended => "LittleSkin（推荐的）";
        public override string OtherSkinServer => "另一个皮肤服务器（Yggdrasil），在这个地址：";
        public override string OtherSkinServerHint => "例如 skins.example.com。它必须使用 HTTPS。";
        public override string EmailOrPlayerName => "电子邮件或玩家名";
        public override string Password => "密码";
        public override string PasswordHint => "您的密码只去往皮肤服务器，以登录。MinePractice 从不保存它。";
        public override string PickPlayer => "这个账户拥有多个玩家。挑选要作为其玩的那一个，然后再次按压“登录”。";
        public override string SignIn => "登录";
        public override string SignInInBrowser => "在浏览器中登录";
        public override string SigningIn => "正在登录… 请坐和放宽。";
        public override string Register => "注册";
        public override string CheckingSkinServer => "正在检查皮肤服务器…";
        public override string SkinServerFound(string name) => $"{name} 已准备好。您也可以在浏览器中登录。";
        public override string BrowserSignInUnavailable => "这个皮肤服务器还不让 MinePractice 通过浏览器登录。请用您的密码登录。";
        public override string EnterSkinServer => "请首先键入皮肤服务器的地址。";
        public override string EnterEmailAndPassword => "请键入您的电子邮件或玩家名，以及您的密码。";
        public override string BrowserCodeHint => "打开登录页面，在那里登录，输入这个代码并挑选您的玩家。然后回到这里。";
        public override string OpenSignInPage => "打开登录页面";
        public override string OrOpenThisPage => "或者您自己打开这个页面：";
        public override string WaitingForBrowser(int minutes, int seconds) => $"正在等待您登录。该代码还将工作 {minutes}:{seconds:00}。";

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
                "instance_running" => "该实例正在运行或正忙。请首先关闭游戏，或等待它完成。",
                "helper_unavailable" => "一个被需要的部件（mp-helper）不是可用的。",
                "server_unreachable" => "我们无法到达该服务器。",
                "bad_file" => "一个文件无法被读取。它可能是损坏的。",
                "auth_failed" => "登录被拒绝了。",
                "account_expired" => "您的登录已经过期。请在“更多功能”中的“账户”里再次登录。",
                "cancelled" => "它被取消了。",
                "no_loader_build" => "这个模组加载器尚无适用于该 Minecraft 版本的版本。",
                "no_shader_build" => "这个光影加载器尚无适用于该 Minecraft 版本的版本。",
                "incompatible_loader" => "这个光影加载器与当前的模组加载器不兼容。",
                "bad_modpack" => "这个整合包无法被使用。",
                "unknown_project" => "Modrinth 没有叫做这个的东西。",
                "unknown_mod" => "该实例没有这个模组。",
                "no_loader" => "该实例还没有模组加载器。请首先为添加模组作准备。",
                "no_fitting_version" => "没有适合该实例的版本。",
                "incompatible_mods" => "这些模组不能一起工作。",
                "managed_by_shader" => "这个模组由光影加载器安装。请改为在那里卸载它。",
                "folder_conflict" => "要复制的世界已经更改了，或者有一个世界还没有答案。请再试一次。",
                "disk_full" => "磁盘已满。没有任何东西被更改。",
                "copy_failed" => "复制您的世界失败了。没有任何东西被更改。",
                BackendException.NotRunning => "后端没有在运行。",
                _ => null,
            };

            return meaning == null ? error.Message : $"{meaning}（详细信息：{error.Message}）";
        }
    }
}
