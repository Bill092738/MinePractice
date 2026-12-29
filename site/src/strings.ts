// The page's text in its other languages. English is in index.html itself, so
// the page reads fine without JavaScript and search engines see it. Each key
// matches a data-i18n (text) or data-i18n-alt (image description) attribute
// there. A key that index.html uses but this file lacks is reported in the
// browser console during development (checkStrings() in main.ts).
//
// English is the source: translate from index.html, not from another
// translation. Hebrew and Arabic keep to the plain meaning of the English.
// Their terms follow Minecraft's own language files and Prism Launcher's
// translations (launcher, instance, snapshot, mod), so players know them.

export const languages = ["en", "zh-CN", "he", "ar"] as const;
export type Language = (typeof languages)[number];

/** Languages written right to left. */
export const rightToLeft: readonly Language[] = ["he", "ar"];

const chinese = {
  "page.title": "MinePractice：打开就能玩的 Minecraft 启动器",
  "nav.language": "语言",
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
  "features.next.title": "模组和光影",
  "features.next.text":
    "在高级选项里点一下，就能为实例装好 Fabric、Forge、NeoForge 或 Quilt，也能装上 Iris 或 OptiFine 来使用光影。实例会有自己的游戏文件夹，你的存档也会复制过去。模组和整合包可以直接从 Modrinth 安装，需要的依赖会一起装好。",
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

  "cli.title": "命令行和 Python",
  "cli.lead": "窗口能做的事，在终端里和你自己的 Python 程序里也都能做，用的就是上面下载的启动器。",
  "cli.mp.title": "命令行",
  "cli.mp.text": "随启动器一起提供。第一次运行时，它会提出帮你设置好 mp 命令。",
  "cli.mp.link": "命令行指南",
  "cli.python.text": "minepractice 包让你在自己的脚本里控制已安装的启动器。只需要 Python 3.9 或更新的版本。",
  "cli.python.link": "PyPI 上的 minepractice",

  "footer.disclaimer": "MinePractice 不是 Minecraft 官方产品，与 Mojang 和 Microsoft 无关。",
  "footer.changelog": "更新日志",
  "footer.issues": "报告问题",
  "footer.license": "MIT 许可证",
  "footer.credit": "使用 Carbon Design System 构建。",
};

// Every translation has the same keys as the Chinese; tsc checks it.
type Strings = Record<keyof typeof chinese, string>;

// In right-to-left text, Latin names with only punctuation between them would run
// left to right as one piece. A right-to-left mark after the punctuation keeps
// them in reading order.
const rlm = "\u200f";

// A command keeps its own direction (or "+x" turns into "x+") and stays on one line.
const chmod = "\u2066chmod\u00a0+x\u2069";

// The hyphen between a Hebrew prefix and a Latin name is the non-breaking one
// (U+2011), so the prefix isn't left behind at the end of a line.

const hebrew: Strings = {
  "page.title": "MinePractice: משגר ל‑Minecraft שפשוט פותחים ומשחקים",
  "nav.language": "שפה",
  "nav.features": "תכונות",
  "nav.download": "הורדה",

  "hero.eyebrow": "משגר ל‑Minecraft: Java Edition · עבור Linux ו‑Windows",
  "hero.title": "משגר ל‑Minecraft שפשוט פותחים ומשחקים.",
  "hero.lead":
    `מורידים, פותחים, בוחרים גרסה ולוחצים על Play.${rlm} MinePractice מגיע עם Java משלו ומוריד בעצמו את גרסת Java המתאימה לגרסאות ישנות יותר, כך שאין צורך להתקין שום דבר נוסף.`,
  "hero.download": "הורדה",
  "hero.downloadLinux": "הורדה עבור Linux",
  "hero.downloadWindows": "הורדה עבור Windows",
  "hero.allDownloads": "כל ההורדות",
  "hero.version": "גרסה",
  "hero.license": "חינמי ובקוד פתוח (MIT)",
  "hero.screenshot": "החלון של MinePractice: העותקים משמאל, שם השחקן והכפתור Play מימין.",

  "features.title": "מה הוא עושה",
  "features.java.title": "בלי להגדיר Java",
  "features.java.text":
    "Java 25, עבור הגרסה הנוכחית של Minecraft, כלולה במשגר. גרסאות ישנות יותר מקבלות את גרסת Java הדרושה להן (8, 17 או 21), שיורדת בפעם הראשונה שמשחקים בהן. אין חשיבות ל‑Java המותקנת במחשב, אם יש כזו.",
  "features.versions.title": "כל הגרסאות",
  "features.versions.text":
    "כל הגרסאות הרשמיות, הסנאפשוטים וגרסאות הבטא והאלפא הישנות, ישירות מ‑Mojang. הרשימה פועלת גם ללא חיבור לאינטרנט.",
  "features.instances.title": "עותקים",
  "features.instances.text":
    "אפשר להחזיק כמה גרסאות זו לצד זו. הן חולקות את העולמות שלכם, או מקבלות תיקיית משחק משלהן עבור מודים.",
  "features.downloads.title": "הורדות אמינות",
  "features.downloads.text":
    "הורדות מקבילות עם בדיקת סכומי ביקורת והמשך הורדה שנקטעה, ואפשרות להשתמש באתר המראה BMCLAPI להורדות מהירות יותר בסין היבשתית.",
  "features.servers.title": "מצב שרתים",
  "features.servers.text":
    "ראו אילו משרתי הרב-משתתפים שלכם מקוונים, עם השחקנים והודעת היום שלהם, או בדקו כל כתובת שתרצו.",
  "features.languages.title": "אנגלית וסינית מפושטת",
  "features.languages.text": "מחליפים שפה בכפתור 文 שבפינה. המשגר משתנה מיד וזוכר את הבחירה.",
  "features.accounts.title": "LittleSkin או משחק לא מקוון",
  "features.accounts.text":
    "התחברו ל‑LittleSkin או לשרת סקינים אחר עם הסיסמה שלכם ושחקו עם הסקין שלכם, או שחקו במצב לא מקוון בכל שם שתבחרו. גרסאות מותקנות מופעלות גם ללא חיבור לאינטרנט. ההתחברות ל‑LittleSkin דרך הדפדפן נמצאת בתהליך תיאום מול LittleSkin.",
  "features.next.title": "מודים ושיידרים",
  "features.next.text":
    `לחיצה אחת ב"אפשרויות מתקדמות" מכינה עותק ל‑Fabric,${rlm} ל‑Forge,${rlm} ל‑NeoForge או ל‑Quilt,${rlm} או לשיידרים עם Iris או OptiFine.${rlm} העותק מקבל תיקיית משחק משלו, עם עותקים של העולמות שלכם. מודים וערכות מודים מותקנים ישירות מ‑Modrinth,${rlm} עם כל מה שהם צריכים.`,
  "features.next.link": "למפת הדרכים",

  "download.title": "הורדה",
  "download.lead":
    "אין צורך להתקין שום דבר נוסף: החבילות כוללות את סביבות הריצה שלהן, והמשגר מוריד את Minecraft ואת גרסת Java המתאימה כשמשחקים.",
  "download.linux.step1": "הורידו את קובץ ה‑AppImage.",
  "download.linux.step2":
    `סמנו אותו כקובץ שמותר להריץ: לחיצה ימנית, "מאפיינים", ואז אישור ההרצה כתוכנה, או הפקודה ${chmod}.`,
  "download.linux.step3": "לחצו עליו לחיצה כפולה.",
  "download.linux.button": "הורדה עבור Linux",
  "download.experimental": "ניסיוני",
  "download.windows.step1":
    "הורידו את תוכנית ההתקנה ולחצו עליה לחיצה כפולה. ההתקנה היא עבור המשתמש שלכם בלבד, ללא הרשאות מנהל.",
  "download.windows.step2":
    "אם Windows מודיע שהוא הגן על המחשב (Windows protected your PC), בחרו \"מידע נוסף\" (More info) ולאחר מכן \"הפעל בכל זאת\" (Run anyway): תוכנית ההתקנה אינה חתומה דיגיטלית.",
  "download.windows.step3": "הפעילו את MinePractice מתפריט \"התחל\".",
  "download.windows.button": "הורדה עבור Windows",
  "download.checksums": "אפשר לבדוק את הקובץ שהורדתם מול",
  "download.checksumsEnd": ".",
  "download.older": "גרסאות ישנות יותר והערות הגרסה נמצאות",
  "download.releases": "בעמוד הגרסאות",
  "download.olderEnd": ".",
  "download.macos": "אין גרסה ל‑macOS: לספריית הממשק שבה MinePractice משתמש אין תמיכה ב‑macOS.",

  "cli.title": "שורת הפקודה ו‑Python",
  "cli.lead":
    "כל מה שהחלון עושה אפשר לעשות גם מהטרמינל ומתוכניות Python משלכם, עם המשגר שהורדתם למעלה.",
  "cli.mp.title": "שורת הפקודה",
  "cli.mp.text": "מגיעה עם המשגר. בהפעלה הראשונה היא מציעה להגדיר עבורכם את הפקודה mp.",
  "cli.mp.link": "המדריך לשורת הפקודה",
  "cli.python.text":
    "החבילה minepractice מפעילה את המשגר המותקן מתוך הסקריפטים שלכם. היא דורשת רק Python 3.9 ומעלה.",
  "cli.python.link": "minepractice ב‑PyPI",

  "footer.disclaimer": "MinePractice אינו מוצר רשמי של Minecraft ואינו קשור ל‑Mojang או ל‑Microsoft.",
  "footer.changelog": "יומן שינויים",
  "footer.issues": "דיווח על בעיה",
  "footer.license": "רישיון MIT",
  "footer.credit": "נבנה באמצעות Carbon Design System.",
};

const arabic: Strings = {
  "page.title": "MinePractice: مشغّل Minecraft تفتحه وتلعب مباشرة",
  "nav.language": "اللغة",
  "nav.features": "الميزات",
  "nav.download": "التنزيل",

  "hero.eyebrow": "مشغّل للعبة Minecraft: Java Edition · لنظامي Linux وWindows",
  "hero.title": "مشغّل Minecraft تفتحه وتلعب مباشرة.",
  "hero.lead":
    "نزّله وافتحه واختر إصدارًا ثم اضغط على Play. يأتي MinePractice ومعه Java الخاصة به، ويجلب بنفسه إصدار Java المناسب لإصدارات اللعبة الأقدم، فلا حاجة إلى تثبيت أي شيء آخر.",
  "hero.download": "تنزيل",
  "hero.downloadLinux": "تنزيل لنظام Linux",
  "hero.downloadWindows": "تنزيل لنظام Windows",
  "hero.allDownloads": "كل التنزيلات",
  "hero.version": "الإصدار",
  "hero.license": "مجاني ومفتوح المصدر (MIT)",
  "hero.screenshot": "نافذة MinePractice: النسخ على اليسار، واسم اللاعب وزر Play على اليمين.",

  "features.title": "ماذا يفعل",
  "features.java.title": "لا حاجة إلى إعداد Java",
  "features.java.text":
    "يأتي المشغّل ومعه Java 25 للإصدار الحالي من Minecraft. أما الإصدارات الأقدم فتحصل على ما تحتاج إليه من Java 8 أو 17 أو 21، ويُنزَّل عند لعبها أول مرة. أما Java المثبّتة على حاسوبك، إن وُجدت، فلا تؤثر في ذلك.",
  "features.versions.title": "كل الإصدارات",
  "features.versions.text":
    "كل الإصدارات الرسمية واللقطات (Snapshots) وإصدارات بيتا وألفا القديمة، من Mojang مباشرة. وتظل القائمة تعمل دون اتصال بالإنترنت.",
  "features.instances.title": "النسخ",
  "features.instances.text":
    "احتفظ بعدة إصدارات جنبًا إلى جنب. تتشارك هذه النسخ عوالمك، أو يكون لكل منها مجلد لعبة خاص بها من أجل المودات.",
  "features.downloads.title": "تنزيلات موثوقة",
  "features.downloads.text":
    "تنزيلات متوازية مع التحقق من المجموع الاختباري واستئناف التنزيل، ومرآة BMCLAPI اختيارية لتنزيل أسرع في بر الصين الرئيسي.",
  "features.servers.title": "حالة الخوادم",
  "features.servers.text":
    "اعرف أي خوادم اللعب الجماعي لديك متصل، مع لاعبيه ورسالة اليوم فيه، أو تحقق من أي عنوان.",
  "features.languages.title": "الإنجليزية والصينية المبسطة",
  "features.languages.text": "بدّل اللغة بالزر 文 في الزاوية. يتغيّر المشغّل فورًا ويتذكر اختيارك.",
  "features.accounts.title": "LittleSkin أو اللعب دون اتصال",
  "features.accounts.text":
    "سجّل الدخول إلى LittleSkin أو خادم سكنات آخر بكلمة مرورك والعب بالسكن الخاص بك، أو العب دون اتصال بأي اسم. تعمل الإصدارات المثبّتة دون اتصال بالإنترنت. أما تسجيل الدخول إلى LittleSkin عبر المتصفح فيجري ترتيبه مع LittleSkin.",
  "features.next.title": "المودات والشيدرز",
  "features.next.text":
    "نقرة واحدة في «الخيارات المتقدمة» تجهّز النسخة لـFabric أو Forge أو NeoForge أو Quilt، أو للشيدرز عبر Iris أو OptiFine. وتحصل النسخة على مجلد لعبة خاص بها فيه نُسخ من عوالمك. وتُثبَّت المودات وحزم المودات مباشرةً من Modrinth مع كل ما تحتاج إليه.",
  "features.next.link": "اطّلع على خارطة الطريق",

  "download.title": "التنزيل",
  "download.lead":
    "لا حاجة إلى تثبيت أي شيء آخر: تأتي الحزم ومعها بيئات التشغيل الخاصة بها، وينزّل المشغّل Minecraft وإصدار Java المناسب عندما تلعب.",
  "download.linux.step1": "نزّل ملف AppImage.",
  "download.linux.step2":
    `اجعله قابلًا للتنفيذ: انقر بالزر الأيمن، ثم «الخصائص»، ثم اسمح بتنفيذه كبرنامج، أو استخدم الأمر ${chmod}.`,
  "download.linux.step3": "انقر عليه نقرًا مزدوجًا.",
  "download.linux.button": "تنزيل لنظام Linux",
  "download.experimental": "تجريبي",
  "download.windows.step1":
    "نزّل برنامج التثبيت وانقر عليه نقرًا مزدوجًا. يُثبَّت لحساب المستخدم الخاص بك فقط، دون صلاحيات المسؤول.",
  "download.windows.step2":
    "إذا أبلغك Windows بأنه قام بحماية الكمبيوتر (Windows protected your PC)، فاختر «مزيد من المعلومات» (More info)، ثم «التشغيل على أي حال» (Run anyway): برنامج التثبيت غير موقّع رقميًا.",
  "download.windows.step3": "شغّل MinePractice من قائمة «ابدأ».",
  "download.windows.button": "تنزيل لنظام Windows",
  "download.checksums": "تحقق من الملف الذي نزّلته بمقارنته بملف",
  "download.checksumsEnd": ".",
  "download.older": "الإصدارات الأقدم وملاحظات الإصدار موجودة في",
  "download.releases": "صفحة الإصدارات",
  "download.olderEnd": ".",
  "download.macos": "لا يوجد إصدار لنظام macOS: إطار الواجهة الذي يستخدمه MinePractice لا يدعم macOS.",

  "cli.title": "سطر الأوامر وPython",
  "cli.lead":
    "كل ما تفعله النافذة يمكن فعله أيضًا من الطرفية ومن برامج Python الخاصة بك، بالمشغّل نفسه الذي نزّلته أعلاه.",
  "cli.mp.title": "سطر الأوامر",
  "cli.mp.text": "يأتي مع المشغّل. وعند تشغيله أول مرة، يعرض أن يُعِدّ لك الأمر mp.",
  "cli.mp.link": "دليل سطر الأوامر",
  "cli.python.text":
    "تتيح لك حزمة minepractice التحكم في المشغّل المثبّت من سكربتاتك الخاصة، ولا تحتاج إلا إلى Python 3.9 أو أحدث.",
  "cli.python.link": "minepractice على PyPI",

  "footer.disclaimer": "MinePractice ليس منتجًا رسميًا من Minecraft، ولا صلة له بشركتي Mojang وMicrosoft.",
  "footer.changelog": "سجل التغييرات",
  "footer.issues": "الإبلاغ عن مشكلة",
  "footer.license": "رخصة MIT",
  "footer.credit": "بُني باستخدام Carbon Design System.",
};

export const translations: Record<Exclude<Language, "en">, Record<string, string>> = {
  "zh-CN": chinese,
  he: hebrew,
  ar: arabic,
};

/** Shown above the footer's disclaimer for translations no native speaker has checked yet. */
export const experimentalNote: Partial<Record<Language, string>> = {
  he: "התרגום לעברית ניסיוני. במקרה של אי-התאמה, הנוסח האנגלי הוא הקובע.",
  ar: "الترجمة العربية تجريبية. عند وجود أي اختلاف، يُعتمد النص الإنجليزي.",
};

/** English for the texts main.ts sets that index.html doesn't contain. */
export const english: Record<string, string> = {
  "nav.language": "Language",
  "hero.downloadLinux": "Download for Linux",
  "hero.downloadWindows": "Download for Windows",
};
