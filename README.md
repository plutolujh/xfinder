# xfinder

文件工作台。同一窗口里打开多个目录栏，完整路径常驻可见，适合在两个目录之间并排处理文件。

- **Web 原型**：纯前端 SPA + Python 后端，可直接在浏览器运行。
- **macOS 原生**：SwiftUI + AppKit，macOS 13+，本地文件读写和拖拽。

## 目录结构

```
xfinder/
├── index.html        # Web 原型入口
├── app.js            # Web 前端（双栏、工具栏、路径栏、搜索、拖拽）
├── app.css           # Web 原型样式
├── app.toml          # 启动配置（python3 server.py）
├── icon.svg          # 图标
├── server.py         # Web 原型后端（REST API，文件读写/搜索/传输）
├── README.md         # 本文件
└── macos/            # macOS 原生应用
    ├── Package.swift
    ├── Info.plist
    ├── README.md     # macOS 版说明
    ├── scripts/make-app.sh   # 构建脚本
    ├── Resources/AppIcon.icns
    └── Sources/XFinder/
        ├── XFinderApp.swift
        ├── WorkspaceModel.swift
        ├── WorkspaceView.swift
        ├── FileService.swift
        ├── ViewOptions.swift
        ├── WindowToolbar.swift
        └── DirectoryComparison.swift
```

## 快速开始

### Web 原型

```bash
python3 server.py
```

然后在浏览器打开服务地址（默认读取 `$PORT` 环境变量）。首次启动会在 `/tmp/xfinder-files` 创建示例目录，并打开“下载”与“家目录”两个栏。

支持的 API：
- `GET /api/bootstrap` — 启动配置、收藏夹、位置
- `GET /api/list?path=...` — 列出目录
- `GET /api/complete?q=...&base=...` — 路径补全
- `GET /api/search?path=...&q=...` — 搜索文件名
- `GET /api/raw?path=...` — 文件预览内容
- `POST /api/transfer` — 复制/移动文件
- `POST /api/mkdir`, `/api/touch`, `/api/rename` — 新建/重命名

写入限于工作区、临时目录和家目录，其它位置只读。

### macOS 原生版

需要 macOS 13 或更新版本，构建需 Xcode 15 或命令行工具。

```bash
cd macos
bash scripts/make-app.sh
```

生成 `xfinder.app`（未签名）。第一次打开时在 Finder 中右键选择“打开”。

详见 `macos/README.md`。

## 主要特性

- **多栏工作台**：同一窗口添加多个目录栏，⌥⌘= 添加，⌥⌘− 关闭。
- **完整路径可见**：每栏顶部显示完整 POSIX 路径，点击即可编辑，⌘L 快速编辑。
- **面包屑导航**：点击路径片段跳转到同级文件夹。
- **双栏传输**：⇧⌘→ 复制到另一栏，⌥⇧⌘→ 移动到另一栏，同名文件会先询问处理方式。
- **筛选与搜索**：每栏独立筛选框，支持搜索子目录文件名。
- **快速查看**：空格预览选中的文件。
- **重命名**：选中文件按 F2 或 Return 重命名。
- **拖拽**：栏内拖拽默认移动，按住 Option 为复制；代理图标可拖拽到另一栏打开。
- **检查器**：查看选中项目的完整位置、大小、种类、修改时间。
- **终端**：在终端中打开当前文件夹（⇧⌘T）。
- **外观**：跟随系统 / 浅色 / 深色，可自定义工具栏。

## 许可

本项目为交互原型，非系统访达替换件。可自由使用与修改。
