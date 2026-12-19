<p align="center">
  <img src="images/AppIcon.png" width="112" alt="BarBay Logo">
</p>

<h1 align="center">BarBay</h1>

<p align="center">
  <strong>轻量、清透、专为刘海屏 Mac 打造的菜单栏图标收纳港湾</strong>
</p>

<p align="center">
  <a href="https://github.com/NameJaho/BarBay/releases"><img src="https://img.shields.io/badge/macOS-14.0%2B-0A84FF?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+"></a>
  <img src="https://img.shields.io/badge/Swift-5.9%2B-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.9+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT License"></a>
</p>

---

## 为什么做 BarBay？

MacBook 刘海屏让顶部菜单栏的空间捉襟见肘：常驻应用一多，图标就会悄悄溜进刘海后面，既点不到又影响观感。

**BarBay** 采用原生 SwiftUI + AppKit 构建，以接近 macOS 控制中心的手感，为你提供一条随时可收可放的“状态栏港湾”：

- **双视图控制台**：支持 **3 列网格磁贴（Grid Tiles）** 与 **紧凑单列（Compact List）** 一键切换，配合分类筛选胶囊和 `↑ / ↓ / ↵` 键盘导航，检索与唤起都在一瞬间完成。
- **点击菜单栏空白处折叠 / 展开**：无需精准瞄准小图标，点击顶部菜单栏任意空白区（自动避开应用菜单、状态图标、下拉菜单与物理刘海），即可流畅收起或恢复左侧图标，并支持在设置中自由切换 **单击** 或 **双击** 触发。
- **快捷常驻与隐藏闭环**：悬停卡片即可一键设为常驻（Quick Dock）；不需要展示的图标可从面板隐藏，并随时在偏好设置的「图标收纳」页恢复。
- **原生侧边栏偏好设置**：参考 macOS 系统设置的双栏侧边栏架构，内置可交互菜单栏折叠预览、实时辅助功能权限检测、中英文即时切换。
- **安全批量清理**：控制条内置 5 秒环形倒计时二次确认与异步进度条，后台批量退出第三方应用不卡界面。
- **定制矢量菜单栏胶囊图标**：与 App Icon 呼应的 Retina 矢量 Template 图标，自动跟随系统深浅色与壁纸着色。

---

## 界面预览

<table>
  <tr>
    <td align="center" width="50%">
      <img src="images/preview-grid.png" width="360" alt="BarBay 网格磁贴控制台（深色模式）"><br>
      <sub><b>网格磁贴控制台（深色模式）</b> · 快捷常驻泊位 + 分类胶囊</sub>
    </td>
    <td align="center" width="50%">
      <img src="images/preview-list.png" width="360" alt="BarBay 紧凑列表模式（浅色模式）"><br>
      <sub><b>紧凑列表模式（浅色模式）</b> · 分类标签 + 键盘导航</sub>
    </td>
  </tr>
  <tr>
    <td align="center" colspan="2">
      <img src="images/preview-settings.png" width="600" alt="BarBay 侧边栏偏好设置"><br>
      <sub><b>原生侧边栏偏好设置</b> · 内置可交互菜单栏折叠预览条</sub>
    </td>
  </tr>
</table>

---

## 快速安装

### 方式一：下载预编译 DMG

1. 前往 [Releases](https://github.com/NameJaho/BarBay/releases) 下载最新版 `BarBay-v*.dmg`
2. 打开镜像，将 `BarBay.app` 拖入「应用程序（Applications）」文件夹
3. 首次打开后，根据面板提示在 **系统设置 → 隐私与安全性 → 辅助功能** 中授权 BarBay

### 方式二：从源码编译运行

要求 **macOS 14.0 (Sonoma)** 及以上、Xcode / Swift 5.9+：

```bash
git clone https://github.com/NameJaho/BarBay.git
cd BarBay
swift run
```

---

## 使用指南

启动 BarBay 后，顶部菜单栏会出现两枚配合工作的图标：

| 图标 | 名称 | 核心作用 |
| :--- | :--- | :--- |
| 胶囊图标 | **主控图标（BarBay）** | 左键打开 BarBay 控制台查看、搜索并唤起被遮挡的图标；右键弹出快捷菜单 |
| 侧栏图标 | **分界锚点（Divider）** | 决定折叠分界线位置；按住 `⌘ Command` 拖动可自定义位置 |

> **排列建议**：请确保 **BarBay 胶囊主图标始终位于分界锚点的右侧**（可按住 `⌘ Command` 拖动调整），否则开启折叠时主控图标也会被一同收起。

### 高效手势与快捷键

| 操作 | 效果 |
| :--- | :--- |
| 点击顶部菜单栏任意空白处 | 切换折叠 / 展开分界左侧图标 |
| 点击分界锚点或控制台顶部磁贴 | 切换折叠 / 展开左侧图标 |
| 面板内 `↑` / `↓` + `↵` | 键盘选择并直接触发对应应用 |
| `⌘ R` / `⌘ ,` / `Esc` | 刷新列表 / 打开偏好设置 / 清空搜索或取消确认 |
| 右键任意图标卡片 | 设为常驻、从面板隐藏、退出或强制退出对应应用 |

---

## 权限说明

BarBay 仅需要 **辅助功能（Accessibility）** 权限，用于：
1. 读取各运行中应用在菜单栏注册的状态项（`AXExtrasMenuBar`）
2. 在你点击收纳台中的图标时触发原图标交互或唤起主窗口
3. 在「点击菜单栏空白处切换」时精准识别前台应用菜单项位置，避免误触

> **更新后重新授权提示**：由于开源发行版使用临时代码签名（ad-hoc），每次升级安装包后 macOS 会使旧签名对应的权限失效。若发现权限已勾选但无法读取图标，请先在「辅助功能」列表中选中旧条目点击左下角 **`-`** 删除，再点击 **`+`** 重新添加 `/Applications/BarBay.app`（面板无权限页提供「在访达中定位应用」快捷按钮）。

---

## 技术实现

- **界面层**：SwiftUI（macOS 14 `@Observable` + `LazyVGrid` / Sidebar Split-View）与 AppKit `NSPopover` / `NSStatusItem` 深度结合
- **核心能力**：Accessibility API (`AXUIElement`) + CoreGraphics Window Server (`CGWindowListCopyWindowInfo`) + `NSEvent` 全局点击检测
- **图标折叠原理**：通过独立分界 `NSStatusItem` 动态扩展长度实现无侵入式左侧折叠，触发被隐藏的 Popover 类应用时自动执行临时抬起再恢复

---

## 开源许可与致谢

本项目以 [MIT License](LICENSE) 开源发布，由 [NameJaho](https://github.com/NameJaho) 在开源社区项目 [xiaoRui278/mac-status-land](https://github.com/xiaoRui278/mac-status-land) 基础上进行了全面界面重构、交互升级与品牌重塑，完整版权与许可条款请参阅 [LICENSE](LICENSE)。
