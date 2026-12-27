import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case system = "system"
    case english = "en"
    case chinese = "zh-Hans"

    var id: String { rawValue }

    var menuTitle: String {
        switch self {
        case .system: return L("跟随系统", "System Default")
        case .english: return "English"
        case .chinese: return "简体中文"
        }
    }
}

enum L10n {
    static let defaultsKey = "xfinder.language"

    private static let lock = NSLock()
    private static var storedLanguage: AppLanguage = {
        if let raw = UserDefaults.standard.string(forKey: defaultsKey),
           let parsed = AppLanguage(rawValue: raw) {
            return parsed
        }
        return .system
    }()

    static var language: AppLanguage {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storedLanguage
        }
        set {
            lock.lock()
            storedLanguage = newValue
            lock.unlock()
        }
    }

    static func resolveIsEnglish(for language: AppLanguage, preferredLanguages: [String] = Locale.preferredLanguages) -> Bool {
        switch language {
        case .english:
            return true
        case .chinese:
            return false
        case .system:
            guard let first = preferredLanguages.first?.lowercased() else { return false }
            return !first.hasPrefix("zh")
        }
    }

    static var isEnglish: Bool {
        resolveIsEnglish(for: language)
    }

    static func translate(_ zh: String) -> String {
        guard isEnglish else { return zh }
        return zhToEn[zh] ?? zh
    }

    static let zhToEn: [String: String] = [
        // App & Menus
        "关于 xfinder": "About xfinder",
        "检查更新…": "Check for Updates…",
        "语言": "Language",
        "跟随系统": "System Default",
        "新建标签页": "New Tab",
        "关闭标签页": "Close Tab",
        "新建文件夹": "New Folder",
        "新建文件": "New File",
        "打开": "Open",
        "在新标签页中打开": "Open in New Tab",
        "显示包内容": "Show Package Contents",
        "打开方式": "Open With",
        "在所在文件夹中显示": "Reveal in Folder",
        "复制副本": "Duplicate",
        "制作替身": "Make Alias",
        "压缩为 ZIP": "Compress to ZIP",
        "浏览归档内容…": "Browse Archive Contents…",
        "浏览归档…": "Browse Archive…",
        "解压到此位置": "Extract Here",
        "批量重命名…": "Batch Rename…",
        "重新命名": "Rename",
        "复制路径": "Copy Path",
        "复制为 URL": "Copy as URL",
        "复制此项路径": "Copy Item Path",
        "移到废纸篓": "Move to Trash",
        "在终端中打开": "Open in Terminal",
        "在终端中打开当前目录": "Open Current Folder in Terminal",
        "撤销": "Undo",
        "重做": "Redo",
        "复制到另一栏": "Copy to Other Pane",
        "移动到另一栏": "Move to Other Pane",
        "复制到目录栏": "Copy to Pane",
        "移动到目录栏": "Move to Pane",

        // View Menu & Views
        "显示": "View",
        "作为图标": "as Icons",
        "作为列表": "as List",
        "作为分栏": "as Columns",
        "作为画廊": "as Gallery",
        "图标": "Icons",
        "列表": "List",
        "分栏": "Columns",
        "画廊": "Gallery",
        "视图": "View",
        "视图选项": "View Options",
        "显示视图选项": "Show View Options",
        "图标大小": "Icon Size",
        "行内图标": "Row Icon",
        "小": "Small",
        "中": "Medium",
        "大": "Large",
        "行高": "Row Height",
        "舒适": "Comfortable",
        "紧凑": "Compact",
        "显示列": "Visible Columns",
        "用作默认": "Use as Defaults",
        "自定工具栏…": "Customize Toolbar…",
        "隐藏工具栏": "Hide Toolbar",
        "显示工具栏": "Show Toolbar",
        "隐藏边栏": "Hide Sidebar",
        "显示边栏": "Show Sidebar",
        "隐藏路径栏": "Hide Path Bar",
        "显示路径栏": "Show Path Bar",
        "隐藏状态栏": "Hide Status Bar",
        "显示状态栏": "Show Status Bar",
        "隐藏检查器": "Hide Inspector",
        "显示检查器": "Show Inspector",
        "隐藏暂存篮": "Hide Drop Stack",
        "显示暂存篮": "Show Drop Stack",
        "显示活动日志…": "Show Activity Log…",
        "显示活动日志": "Show Activity Log",
        "活动日志…": "Activity Log…",
        "活动日志": "Activity Log",
        "隐藏隐藏文件": "Hide Hidden Files",
        "显示隐藏文件": "Show Hidden Files",
        "克隆当前目录栏": "Clone Current Pane",
        "克隆当前栏": "Clone Pane",
        "交换目录栏": "Swap Panes",
        "开启同步浏览": "Enable Sync Browsing",
        "关闭同步浏览": "Disable Sync Browsing",
        "同步浏览": "Sync Browsing",
        "把另一栏同步到此栏路径": "Sync Other Pane Here",
        "比较目录": "Compare Directories",
        "切换为上下分栏": "Switch to Horizontal Split",
        "切换为左右分栏": "Switch to Vertical Split",
        "左右分栏": "Vertical Split",
        "上下分栏": "Horizontal Split",
        "分析目录占用空间…": "Analyze Disk Usage…",
        "分析当前目录占用空间": "Analyze Disk Usage",
        "目录占用空间分析": "Disk Usage Analyzer",
        "刷新目录": "Reload All",

        // Go & Window Menu
        "前往": "Go",
        "快速打开…": "Quick Open…",
        "快速打开": "Quick Open",
        "编辑路径": "Edit Path",
        "前往文件夹": "Go to Folder",
        "上一级": "Enclosing Folder",
        "后退": "Back",
        "前进": "Forward",
        "前往链接目标": "Follow Symlink Target",
        "电脑": "Computer",
        "切换下一个标签页": "Show Next Tab",
        "添加目录栏": "Add Pane",
        "关闭当前目录栏": "Close Current Pane",
        "关闭目录栏": "Close Pane",
        "聚焦左侧目录栏": "Focus Left Pane",
        "聚焦右侧目录栏": "Focus Right Pane",
        "工作区预设": "Workspace Presets",
        "工作区预设…": "Workspace Presets…",
        "管理 / 保存工作区预设…": "Manage / Save Workspace Presets…",
        "管理 / 保存工作区预设": "Manage / Save Workspace Presets",
        "xfinder 快捷键": "xfinder Keyboard Shortcuts",

        // Toolbar
        "共享": "Share",
        "标签": "Tags",
        "动作": "Actions",
        "搜索": "Search",
        "暂存篮": "Drop Stack",
        "检查器": "Inspector",
        "快速查看": "Quick Look",

        // Sidebar
        "个人收藏": "Favorites",
        "应用程序": "Applications",
        "影片": "Movies",
        "桌面": "Desktop",
        "文稿": "Documents",
        "下载": "Downloads",
        "最近使用": "Recents",
        "无最近访问": "No Recents",
        "位置": "Locations",
        "网络与已连接服务器": "Network & Servers",
        "无标签": "No Tags",
        "收藏当前文件夹": "Add Current Folder",
        "新建收藏夹组…": "New Favorite Group…",
        "重命名分组…": "Rename Group…",
        "重命名组…": "Rename Group…",
        "删除分组": "Delete Group",
        "删除组": "Delete Group",
        "编辑或修复收藏…": "Edit or Fix Favorite…",
        "移除收藏": "Remove Favorite",
        "编辑侧栏收藏": "Edit Sidebar Favorite",
        "显示名称": "Display Name",
        "本地路径": "Local Path",
        "收藏夹组": "Favorite Group",
        "收藏当前文件夹或管理分组": "Add Current Folder or Manage Group",

        // Pane & Columns
        "筛选此目录": "Filter this folder",
        "含内容": "Content",
        "使用 Spotlight 搜索文件内容": "Search file contents with Spotlight",
        "清除搜索": "Clear Search",
        "废纸篓": "Trash",
        "放回原处": "Put Back",
        "清倒废纸篓…": "Empty Trash…",
        "确认清倒废纸篓？": "Empty Trash?",
        "废纸篓中的项目将被永久删除，无法撤销。": "Items in Trash will be permanently deleted and cannot be undone.",
        "清倒": "Empty",
        "返回上一级": "Go Up",
        "正在读取目录": "Loading folder…",
        "此文件夹是空的": "This folder is empty",
        "没有符合筛选的项目": "No matching items",
        "可以从另一栏复制文件过来。": "You can copy or drag files from another pane.",
        "地址栏路径没有改变。": "The current folder path has not changed.",
        "可以返回上一级，或重新输入路径。": "Go up to the parent folder or enter another path.",
        "空文件夹": "Empty Folder",
        "没有可预览的项目": "No item to preview",
        "目录": "Folder",
        "名称": "Name",
        "修改日期": "Date Modified",
        "创建日期": "Date Created",
        "大小": "Size",
        "种类": "Kind",
        "路径": "Path",
        "目标": "Target",
        "修改": "Modified",
        "创建": "Created",
        "已锁定": "Locked",
        "权限": "Permissions",
        "所有者": "Owner",
        "群组": "Group",
        "其他人": "Others",
        "读": "Read",
        "写": "Write",
        "执行": "Exec",
        "计算文件夹大小": "Calculate Folder Size",
        "正在计算文件夹大小…": "Calculating folder size…",
        "正在计算大小…": "Calculating size…",
        "计算 SHA-256 校验和": "Calculate SHA-256 Checksum",
        "正在计算 SHA-256…": "Calculating SHA-256…",
        "复制校验和": "Copy Checksum",
        "编辑标签…": "Edit Tags…",
        "选择一个文件或文件夹，查看它的完整位置和属性。": "Select a file or folder to inspect its full path and metadata.",

        // Tags
        "编辑 Finder 标签": "Edit Finder Tags",
        "为所选项目设置 Finder 标签": "Set Finder Tags for Selection",
        "用逗号分隔标签": "Comma-separated tags",
        "新标签颜色": "New Tag Color",
        "红色": "Red",
        "橙色": "Orange",
        "黄色": "Yellow",
        "绿色": "Green",
        "蓝色": "Blue",
        "紫色": "Purple",
        "灰色": "Gray",

        // Common Buttons
        "取消": "Cancel",
        "完成": "Done",
        "关闭": "Close",
        "保存": "Save",
        "应用": "Apply",
        "确定": "OK",
        "好": "OK",
        "知道了": "OK",
        "重试": "Retry",
        "清空": "Clear",
        "复制": "Copy",
        "移动": "Move",
        "压缩": "Compress",
        "删除": "Delete",

        // Drop Stack
        "加入暂存篮": "Add to Drop Stack",
        "拖入不同目录的文件到此处暂存，再批量复制、移动或打包": "Drop files from different folders here to copy, move, or archive together",
        "复制到当前栏": "Copy Here",
        "移动到当前栏": "Move Here",
        "从暂存篮移除": "Remove from Drop Stack",

        // Quick Open
        "快速打开收藏、标签页或命令…": "Quick open favorites, tabs, workspaces, or commands…",
        "没有匹配的结果": "No matching results",
        "收藏": "Favorite",
        "最近": "Recent",
        "标签页": "Tab",
        "工作区": "Workspace",
        "命令": "Command",

        // Activity Log
        "全部": "All",
        "传输": "Transfers",
        "同步": "Sync",
        "失败": "Failed",
        "重命名": "Rename",
        "归档": "Archive",
        "校验": "Checksum",
        "常规": "General",
        "进行中": "Running",
        "已取消": "Cancelled",
        "暂无操作记录": "No activity yet",
        "复制日志": "Copy Log",

        // Disk Usage
        "重新扫描": "Rescan",
        "正在扫描目录空间占用…": "Scanning disk usage…",
        "此目录为空": "This folder is empty",

        // Archive Browser
        "筛选归档内容…": "Filter archive entries…",
        "正在读取归档目录…": "Reading archive contents…",
        "归档为空": "Archive is empty",
        "没有匹配的项目": "No matching entries",
        "全部解压到当前目录": "Extract All Here",
        "提取所选到当前目录": "Extract Selected Here",

        // Workspace Presets
        "预设名称（如：前端开发、备份对比）": "Preset name (e.g. Frontend Dev, Backup Compare)",
        "保存当前工作区": "Save Current Workspace",
        "还没有已保存的工作区预设": "No saved workspace presets yet",
        "保存当前的多栏路径、标签页与分栏方向，之后可在菜单或快速打开 (⌘K) 中一键切换。": "Save current panes, tabs, and split orientation to switch back anytime from the menu or Quick Open (⌘K).",
        "删除预设": "Delete Preset",

        // Git Status
        "Git 仓库状态": "Git Repository Status",
        "工作区干净，没有未提交的变更": "Working tree clean",
        "复制分支名": "Copy Branch Name",

        // Status Bar & Paths Sheet
        "查看全部路径": "Show All Paths",
        "已选项目的路径": "Selected Item Paths",
        "复制全部路径": "Copy All Paths",
        "点击关闭同步浏览": "Click to disable Sync Browsing",

        // Batch Rename
        "批量重命名": "Batch Rename",
        "替换文本": "Replace Text",
        "添加文本": "Add Text",
        "格式编号": "Format",
        "查找": "Find",
        "替换为": "Replace with",
        "使用正则表达式": "Use Regular Expression",
        "添加内容": "Text to add",
        "位置：": "Position:",
        "名称之前": "Before Name",
        "名称之后": "After Name",
        "自定义名称": "Custom Name",
        "起始编号": "Start Number",
        "预览": "Preview",

        // Directory Comparison
        "正在比较目录…": "Comparing directories…",
        "包含隐藏文件": "Include Hidden Files",
        "内容哈希校验 (SHA-256)": "Compare Content (SHA-256)",
        "仅左侧": "Left Only",
        "仅右侧": "Right Only",
        "内容不同": "Different",
        "完全相同": "Identical",
        "左 → 右同步": "Sync Left → Right",
        "右 → 左同步": "Sync Right → Left",
        "双向同步（保留较新）": "Bidirectional Sync (Keep Newer)",
        "重新比较": "Compare Again",

        // Toasts & Errors
        "先选择文件": "Select files first",
        "此窗口已有传输任务": "A transfer is already running in this window",
        "请先添加第二个目录栏": "Add a second pane first",
        "请先添加一个目录栏": "Add another pane first",
        "已开启同步浏览": "Sync Browsing enabled",
        "已关闭同步浏览": "Sync Browsing disabled",
        "已更新 Finder 标签": "Finder tags updated",
        "已创建副本": "Duplicated",
        "已解锁": "Unlocked",
        "已复制路径": "Path copied",
        "已复制 SHA-256": "SHA-256 copied",
        "文件已在目标文件夹中": "Files are already in the destination folder",
        "已跳过所有同名项目": "Skipped all conflicting items",
        "不能把文件夹放进它自己里面": "Cannot place a folder inside itself",
        "已有同名项目": "An item with the same name already exists",
        "传输已取消": "Transfer cancelled",
        "这是文件，不是文件夹": "This is a file, not a folder",
        "已是最新版本": "Up to Date",
        "检查更新失败": "Update Check Failed",
        "打开 Release 页面": "Open Release Page",
        "稍后": "Later",

        // Sidebar Locations & File Kinds
        "家目录": "Home",
        "网络": "Network",
        "隔空投送": "AirDrop",
        "iCloud 云盘": "iCloud Drive",
        "文件": "File",
        "文件夹": "Folder",
        "符号链接": "Symlink",
        "符号链接，文件夹": "Symlink Folder",
        "替身": "Alias",

        // Additional Toasts & Action Feedback
        "剪贴板里没有文件": "No files on clipboard",
        "已制作替身": "Alias created",
        "已复制 cd 命令": "Copied cd command",
        "已清倒废纸篓": "Trash emptied",
        "先在筛选框输入名字": "Enter a name in the search field first",
        "请选择 2 个或更多项目进行批量重命名": "Select 2 or more items to batch rename",
        "未记录所选项目的原始位置": "Original location not recorded for selected items",
        "侧栏收藏目前只支持本地文件夹": "Sidebar favorites only support local folders",
        "此位置已在侧栏收藏中": "Already in sidebar favorites",
        "名称、分组和本地路径不能为空": "Name, group, and local path cannot be empty",
        "收藏夹组名称不能为空或重复": "Group name cannot be empty or duplicate",
        "无法重命名此收藏夹组": "Cannot rename this group",
        "收藏位置不存在，请编辑收藏并修复路径": "Favorite location missing — edit it to fix the path",
        "此侧栏位置没有可打开的路径": "This sidebar item has no openable path",
        "已移动": "Moved",
        "已复制": "Copied",
        "已取消移动": "Move cancelled",
        "已取消复制": "Copy cancelled",
        "没有需要移动的项目": "Nothing to move",
        "没有需要复制的项目": "Nothing to copy",
        "粘贴图片": "Paste Image",
        "粘贴文本": "Paste Text",
        "操作": "Actions",
        "新增目录栏": "New Pane",
    ]
}

@MainActor
final class AppLocalization: ObservableObject {
    static let shared = AppLocalization()

    @Published var language: AppLanguage {
        didSet {
            L10n.language = language
            UserDefaults.standard.set(language.rawValue, forKey: L10n.defaultsKey)
        }
    }

    private init() {
        self.language = L10n.language
    }
}

func L(_ zh: String) -> String {
    L10n.translate(zh)
}

func L(_ zh: String, _ en: String) -> String {
    L10n.isEnglish ? en : zh
}
