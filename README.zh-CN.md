<div align="center">

# Ghostty Studio

**专为 macOS Ghostty 1.4 打造的原生菜单栏主题与排版工作台 —— 一键切换 822+ 配色方案、按窗口与分页独立上色、调出 Termius 级通透高亮字体，全程零抢焦点。**

[English](README.md) · [简体中文](README.zh-CN.md)

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-111827?style=flat-square&logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Ghostty 1.4+](https://img.shields.io/badge/Ghostty-1.4%2B-1e293b?style=flat-square)](https://ghostty.org/)
[![Swift 6 · Zero Deps](https://img.shields.io/badge/Swift%206-零第三方依赖-F05138?style=flat-square&logo=swift&logoColor=white)](https://www.swift.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-21b568?style=flat-square)](LICENSE)

<br />

<img src="assets/hero-banner.svg" alt="Ghostty Studio 悬浮毛玻璃面板：同时控制 Termius Dark 与 Termius Soft Light 两个独立主题的 Ghostty 窗口" width="100%" />

</div>

---

## 为什么做 Ghostty Studio？

Ghostty 在 macOS 上速度极快、原生度拉满，还自带 **819 款内置主题**；但日常想把终端配色和字体调到顺眼，依然会撞上三个痛点：

1. **手动改配置太繁琐。** 想对比几套主题、字体或行距，只能反复编辑 `config.ghostty`、保存、重载，来回切窗口。
2. **默认只能全局一刀切。** Ghostty 重载配置会同步覆盖所有打开的窗口。想左边深蓝（`Termius Dark`）跑构建日志、右边浅色（`Termius Soft Light`）看文档测试？单靠配置文件做不到。
3. **macOS 下默认字体高亮偏平发灰。** 未设置 `bold-color` 时粗体不会提亮；默认的 `alpha-blending = native` 会让深色背景上的彩字边缘带暗晕；把 `minimum-contrast` 拉到 `4.5` 又会把次要注释强行拉亮，丢失视觉层次。

**Ghostty Studio** 常驻在 macOS 顶部菜单栏，采用纯 Swift 6 零第三方依赖编写，点击即生效，**永远不会从终端、编辑器或浏览器手里抢走焦点**。

---

## 核心特性

- **原生菜单栏悬浮面板 · 全程零抢焦点** — 以 `LSUIElement` 后台形态运行，搭配非激活毛玻璃 `NSPanel`（支持 `acceptsFirstMouse`，首击直达控件）。点击菜单栏图标或任意界面按 `⌥⇧G`（基于 Carbon `RegisterEventHotKey`，**无需辅助功能权限**）唤起，并支持 📌 **固定面板** 边调边看。
- **真正按窗口 / 分页独立换色** — 支持 **全局**、**当前窗口**、**当前分页** 三档作用域，也可展开两级目标抽屉精准点选任意窗口或分页。底层通过只读 AppleScript 枚举 TTY，直接向 `/dev/ttysNNN` 非阻塞写入 OSC 色彩序列 —— 即使当前处于 SSH、Vim、tmux 或全屏 TUI 中依然瞬时生效；支持一键**恢复全局色**，并在修改全局字体重载后自动回放各窗口/分页的独立配色。
- **822+ 主题点击即切，拒绝误触闪烁** — 自动扫描 819 款 Ghostty 内置主题 + 内置赠送的 3 款 Termius 定制主题（`Termius Dark`、`Termius Dark Mint`、`Termius Soft Light`）+ `~/.config/ghostty/themes/` 个人主题。支持 **精选 / 深色 / 浅色 / 收藏 / 全部** 分组与实时搜索；鼠标悬停仅高亮条目、单击果断生效，关闭面板绝不意外回滚。
- **Termius 级字体排版与高亮引擎** — 一键开关 **粗体提亮**（`bold-color = bright`）、**彩字抗暗晕**（`alpha-blending = linear-corrected`）、4 档 **对比度保真**（`1.1` / `1.8` / `3.0` / `4.5`）、**字体加粗**（`font-thicken` 及 `0–255` 强度滑块）与 **行高预设**（默认 ~ `+20%`）。基于 `ghostty +list-fonts` 筛选等宽字体，并支持按窗口/分页独立调整字号（Ghostty 1.4 `set_font_size`）。
- **原子写入与配置校验防炸** — 所有对 `config.ghostty` 的修改均通过 POSIX `flock` 串行加锁，保留原文件所有注释与无关配置项，首次写入自动生成 `.before-ghostty-studio` 备份，且必须先通过 `ghostty +validate-config` 校验才会执行原子替换与无焦点热重载。

---

## 告别发灰与暗晕：macOS 字体高亮渲染对比

<p align="center">
  <img src="assets/highlight-comparison.svg" alt="macOS Ghostty 默认渲染与开启 Ghostty Studio Termius 高亮优化后的前后对比" width="100%" />
</p>

在面板的 **「字体排版」→「字体高亮与通透度」** 区域中，Ghostty Studio 把影响 macOS 终端通透度的三个关键参数做成了即点即用的开关：

| Ghostty 配置项 | 推荐值 | 解决的 macOS 显示问题 |
| :--- | :--- | :--- |
| `bold-color` | `bright` | 将粗体 ANSI 颜色（`0–7`）自动映射为高亮度色板（`8–15`），让 Markdown 标题、命令提示符和状态标签清晰跳出。 |
| `alpha-blending` | `linear-corrected` | 在线性光空间执行字形抗锯齿混合并开启 macOS 深色文本补偿，消除深色背景上青色、翠绿、金黄字符边缘的发暗发闷感。 |
| `minimum-contrast` | `1.8` *（4 档可选）* | 保持自然主次层次：注释和元信息安静退居二线，不再被 `4.5` 强行拉白成与正文同亮的刺眼灰色。 |

---

## 方案对比

| 能力维度 | Ghostty Studio | 手动编辑 `config.ghostty` | CLI / TUI 主题选择器 |
| :--- | :---: | :---: | :---: |
| **切换时不抢终端 / IDE 焦点** | ✅ 非激活 `NSPanel` | ❌ 需切到编辑器 | ❌ 占用当前终端窗口 |
| **按窗口 / 分页同时运行不同主题** | ✅ 按 TTY 独立 OSC | ❌ 仅支持全局 | ⚠️ 仅限当前 Shell |
| **SSH / Vim / tmux / TUI 中直接生效** | ✅ 直写 TTY 设备 | ⚠️ 只能全局重载 | ❌ 需退回空闲提示符 |
| **修改全局字体后保留分页独立配色** | ✅ 重载后自动回放 | ❌ 无此机制 | ❌ 重载即丢失 |
| **macOS 高亮 / 抗暗晕 / 对比度可视化调节** | ✅ 面板一键开关 | ⚠️ 手写配置项 | ❌ 通常仅切换配色 |
| **写入前 `ghostty +validate-config` 校验** | ✅ 原子替换 + 自动备份 | ❌ 需手动检查 | ❌ 通常缺失 |
| **运行依赖与构建速度** | ✅ 零依赖（`swiftc` ~2 秒） | — | ⚠️ 需 Node / Python / Rust |

---

## 30 秒快速上手

```bash
git clone https://github.com/zengchuntao/ghostty-studio.git
cd ghostty-studio
./build.sh
```

执行 `./build.sh` 会自动完成以下四步：
1. 直接调用系统 `/usr/bin/swiftc` 编译 Swift 6 源码（无需下载 SwiftPM 依赖，无需打开 Xcode）。
2. 打包并本地签名安装至 `~/Applications/Ghostty Studio.app`。
3. 将仓库内置的 3 款 Termius 主题无损复制到 `~/.config/ghostty/themes/`（**仅复制尚不存在的文件，绝不覆盖你的已有修改**）。
4. 注册开机自启 `LaunchAgent`（`io.github.zengchuntao.ghostty-studio`）并以静默模式 `open -g` 启动到菜单栏。

> 如果不需要开机自启，可使用 `./build.sh --no-launch-agent`。

### 可选：一键安装 Termius 风格 Nerd Font 字体包

Ghostty Studio 兼容所有 macOS 已安装等宽字体；如果想获得最还原的 Termius 观感（含 Powerline 与 Nerd Font 图标），可通过 Homebrew 一次性安装：

```bash
brew install --cask \
  font-jetbrains-mono-nerd-font \
  font-fira-code-nerd-font \
  font-meslo-lg-nerd-font \
  font-cascadia-code \
  font-source-code-pro
```

### 干净卸载

```bash
./build.sh --uninstall
```

卸载脚本会安全停止并移除 `~/Applications/Ghostty Studio.app` 与 LaunchAgent 配置文件，**不会修改或删除你的 `config.ghostty` 和任何主题文件**。

---

## 内置赠送的 3 款 Termius 主题

仓库 [`themes/`](themes/) 目录自带三款面向 Ghostty 精调的 Termius 配色，构建时自动按需安装：

| 主题名称 | 明暗 | 背景色 | 前景色 | 光标色 | 配色特点 |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **Termius Dark** | 深色 | `#141729` | `#eef2f7` | `#21b568` | 经典深海蓝背景 + 翠绿光标，内置 `bold-color = bright` 与高亮色板 |
| **Termius Dark Mint** | 深色 | `#1d2033` | `#00e080` | `#b5bd68` | 标志性板岩蓝底 + 薄荷绿前景，精调高区分度高亮色阶 |
| **Termius Soft Light** | 浅色 | `#f6f7fb` | `#1e2235` | `#1f8ef2` | 清爽日间浅色搭档，全部 16 色 ANSI 均通过 WCAG AA（`≥ 4.5:1`）对比度校验 |

---

## 底层架构

Ghostty Studio 基于 Ghostty 1.4 的 macOS 原生能力，采用 **双引擎协同架构**：

```text
┌─────────────────────────────────────────────────────────────────────────┐
│    菜单栏悬浮层（AppKit 非激活 NSPanel + SwiftUI + Carbon 全局快捷键）     │
└───────────────┬─────────────────────────────────────────┬───────────────┘
                │ 按窗口 / 分页即时换色                      │ 全局配置与排版更新
                ▼                                         ▼
┌────────────────────────────────────┐   ┌────────────────────────────────┐
│         直连 TTY OSC 引擎           │   │         原子配置安全引擎         │
│ 1. 只读 AppleScript 枚举 Ghostty    │   │ 1. POSIX flock 文件锁互斥       │
│    所有窗口、分页与终端 TTY 路径     │   │ 2. 首次修改自动生成原始备份     │
│ 2. 非阻塞 POSIX 写入 /dev/ttysNNN   │   │ 3. 临时文件经 `ghostty          │
│    （O_NONBLOCK / F_SETNOSIGPIPE   │   │    +validate-config` 校验放行   │
│    / 100ms poll 超时保护）          │   │ 4. 原子 rename + 无焦点触发     │
│ 3. 发送 OSC 4/10/11/12/17/19 配色   │   │    AppleScript `reload_config` │
│    （支持 104/110/111/112… 重置）   │   │ 5. 自动回放已激活的分页 OSC 配色│
└────────────────────────────────────┘   └────────────────────────────────┘
```

- **严格的零抢焦点设计**：全链路不调用 `NSApp.activate`、不使用 AppleScript `activate`，查询前先经 `NSWorkspace` 判断 Ghostty 进程状态，避免在 Ghostty 未启动时被意外拉起。
- **轻量纯粹的代码结构**：`Sources/Core/`（主题与字体索引、TTY OSC 桥接、原子配置管理、状态控制器）与 `Sources/UI/`（非激活面板、作用域选择、主题列表与字体排版面板）分层清晰，`swiftc` 直接编译仅需约 2 秒。

---

## 系统要求与快捷键

### 系统要求
- **macOS 14.0（Sonoma）** 及以上版本（Apple Silicon / Intel 均可）
- **Ghostty 1.4.0+**（位于 `/Applications/Ghostty.app`）
- **Xcode Command Line Tools**（`xcode-select --install`，用于本地源码编译）

### 常用快捷键与交互

| 操作 | 效果 |
| :--- | :--- |
| `⌥⇧G` | 全局唤起 / 收起 Ghostty Studio 面板（无需辅助功能权限） |
| 单击主题 / 字体条目 | 立即应用到当前选中的作用域 |
| `↑` / `↓` | 在主题列表中上下移动高亮焦点 |
| `Return` | 确认应用当前高亮的主题 |
| `Esc` | 关闭面板，保留已确认生效的配色与字体设置 |
| 📌 固定按钮 | 将面板常驻置顶在屏幕上，点击外部区域不自动收起 |
| 右键点击菜单栏图标 | 打开快捷菜单：显示/隐藏面板、刷新 Ghostty 窗口、退出 |

---

## 开源协议

基于 MIT 协议开源 © 2026 [zengchuntao](https://github.com/zengchuntao)，详见 [LICENSE](LICENSE)。
