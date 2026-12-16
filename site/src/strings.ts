// The page's Chinese text. English is in index.html itself, so the page
// reads fine without JavaScript and search engines see it. Each key matches
// a data-i18n (text) or data-i18n-alt (image description) attribute there.
// A key that index.html uses but this file lacks is reported in the browser
// console during development (checkStrings() in main.ts).

export type Language = "en" | "zh-CN";

export const chinese: Record<string, string> = {
  "nav.features": "功能",
  "nav.download": "下载",

  "hero.eyebrow": "Minecraft: Java 版启动器 · Linux 和 Windows",
  "hero.title": "打开就能玩的 Minecraft 启动器。",
  "hero.lead":
    "下载，打开，选一个版本，按下启动游戏。MinePractice 自带 Java，老版本需要的 Java 也会自己下载，不用另外安装任何东西。",
  "hero.download": "下载",
  "hero.downloadLinux": "下载 Linux 版",
  "hero.downloadWindows": "下载 Windows 版",
  "hero.allDownloads": "所有下载",
  "hero.version": "版本",
  "hero.license": "免费开源（MIT）",
  "hero.screenshot": "MinePractice 的窗口：左边是实例，右边是玩家名和启动游戏按钮。",

  "features.title": "功能",
  "features.java.title": "不用配置 Java",
  "features.java.text":
    "当前的 Minecraft 需要的 Java 25 随启动器一起提供。老版本需要的 Java 8、17 或 21 会在你第一次玩的时候自动下载。电脑上装没装 Java 都没关系。",
  "features.versions.title": "所有版本",
  "features.versions.text": "所有正式版、快照和远古 Beta、Alpha，直接来自 Mojang。没有网络时，版本列表也能显示。",
  "features.instances.title": "实例",
  "features.instances.text": "多个版本并存。它们共用你的世界，也可以给装模组的实例单独一个游戏文件夹。",
  "features.downloads.title": "可靠的下载",
  "features.downloads.text": "并行下载，校验文件，支持断点续传。可选 BMCLAPI 镜像，在中国大陆下载更快。",
  "features.servers.title": "服务器状态",
  "features.servers.text": "看看多人游戏列表里的服务器在不在线、有多少玩家、今日消息是什么，也可以输入任意地址查询。",
  "features.languages.title": "English 和简体中文",
  "features.languages.text": "按角落里的“文”切换。启动器立即换成新语言，并且会记住。",
  "features.accounts.title": "LittleSkin 或离线游玩",
  "features.accounts.text":
    "用密码登录 LittleSkin 或其他皮肤站，带着自己的皮肤玩；也可以离线玩，取什么名字都行。已安装的版本没有网络也能启动。LittleSkin 的浏览器登录正在与 LittleSkin 协调中。",
  "features.next.title": "接下来",
  "features.next.text": "Fabric、Quilt、NeoForge 和 Forge，然后是 Modrinth 的模组和整合包。",
  "features.next.link": "查看路线图",

  "download.title": "下载",
  "download.lead": "不需要另外安装任何东西：安装包自带运行环境，启动器会在你玩的时候下载 Minecraft 和合适的 Java。",
  "download.linux.step1": "下载 AppImage。",
  "download.linux.step2": "允许它运行：右键，属性，勾选“允许作为程序执行”，或者用 chmod +x。",
  "download.linux.step3": "双击打开。",
  "download.linux.button": "下载 Linux 版",
  "download.experimental": "实验性",
  "download.windows.step1": "下载安装程序并双击。它只为当前用户安装，不需要管理员权限。",
  "download.windows.step2": "如果 Windows 提示“Windows 已保护你的电脑”，点“更多信息”，再点“仍要运行”：安装程序没有代码签名。",
  "download.windows.step3": "从开始菜单打开 MinePractice。",
  "download.windows.button": "下载 Windows 版",
  "download.checksums": "可以用",
  "download.checksumsEnd": " 核对下载的文件。",
  "download.older": "旧版本和更新说明在",
  "download.releases": "Releases 页面",
  "download.olderEnd": "。",
  "download.macos": "没有 macOS 版：MinePractice 使用的界面框架没有 macOS 后端。",

  "footer.disclaimer": "MinePractice 不是 Minecraft 官方产品，与 Mojang 和 Microsoft 无关。",
  "footer.changelog": "更新日志",
  "footer.issues": "报告问题",
  "footer.license": "MIT 许可证",
  "footer.credit": "使用 Carbon Design System 构建。",
};

/** English for the texts main.ts sets that index.html doesn't contain. */
export const english: Record<string, string> = {
  "hero.downloadLinux": "Download for Linux",
  "hero.downloadWindows": "Download for Windows",
};
