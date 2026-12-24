# Windows Global Font Solution (Windhawk + Dual Fallback)

一套面向 **Windows 11（无损、可逆、不替换系统字体文件）** 的全局字体栈配置方案，围绕 **Windhawk 运行时 Hook + 系统原生 `WindowMetrics` / `FontLink\SystemLink`** 构建，解决 Windows 跨 GDI / DirectWrite / WinUI 3 XAML / 浏览器框架字体栈割裂的问题。

## 字体栈设计

| 场景 | 主字体（西文 / 数字 / 图标） | 回落链（CJK / 假名 / 注音 / 谚文） | 说明 |
| :--- | :--- | :--- | :--- |
| **常规 UI / 比例字体** | `Inter`（Variable `opsz,wght`） | `LXGW WenKai GB` → `TC`（注音）→ `KR`（谚文） | 非等宽 LXGW 默认走 **Medium（500）** 字重，保留粗体（≥ 600）合成表现 |
| **等宽 / 终端 / 代码** | `JetBrainsMono NFM`（Nerd Font Mono） | `LXGW WenKai Mono GB` → `Mono TC` → `Mono KR` | 独立等宽分流，保留原字重、框线符与 Nerd Font 图标区 |
| **网页正文** | 浏览器 Stylus 自定义 CSS 字体栈 | 同上 | Windhawk 自动跳过 Chromium/Electron `--type=` 渲染子进程，零干扰 |

> **前置要求**：需提前在系统中安装 `Inter`、`JetBrainsMono NFM`、`LXGW WenKai GB / TC / KR` 及对应 `Mono` 字体（建议安装为所有用户 `C:\Windows\Fonts`，使 `dwm.exe` 标题栏与提权程序也能识别）。

---

## 项目结构

```text
windows-font-solution/
├── windhawk/
│   ├── change-more-fonts.settings.json           # 官方 Change More Fonts Mod 配置（Inter + NFM 定向规则 + 标题栏）
│   ├── font-fallback-override-dual.wh.cpp        # 增强版双链回落 Mod v2.4.0（基于 MIT 开源 Font Fallback Override 扩展）
│   ├── font-fallback-override-dual.settings.json # 双链回落 Mod 配置（比例 Medium 500 / 等宽 Mono / UI Metrics Inter）
│   ├── dwrite-font-fallback-override.settings.json # 可选：官方商城单链版配置
│   └── scope-config.json                         # Windhawk 引擎与 Mod 进程包含/排除范围声明
├── registry/
│   └── FontLink-Inter-NFM.reg                    # 原生 GDI / Uniscribe FontLink\SystemLink（仅新增 Inter* 与 NFM*，不改动微软默认项）
├── windows-terminal/
│   └── font-config.json                          # Windows Terminal 默认字体栈参考片段
└── scripts/
    ├── Deploy-Windhawk.ps1                       # 一键完整部署脚本（管理员权限）
    ├── Install-FontsAllUsers.ps1                 # 将当前用户字体提权安装至 C:\Windows\Fonts 并清理重复 HKCU 项
    ├── Apply-WindowMetricsInter.ps1              # 备份并将 6 项 WindowMetrics 系统字体面名切为 Inter（保留原 DPI 字号）
    └── Apply-WindowsTerminalFont.ps1             # 备份并配置 Windows Terminal 默认字体栈
```

---

## 核心技术特性（`font-fallback-override-dual` v2.4.0）

相比原版 `Font Fallback Override`，本仓库维护的双链增强版新增了：
1. **比例 / 等宽双链路自动分流**：在 DirectWrite 与 GDI 两侧自动识别等宽基础字体（`JetBrainsMono NFM`、`Consolas`、`Cascadia*`、`FIXED_PITCH` 等），分别路由至 `LXGW WenKai` 与 `LXGW WenKai Mono`。
2. **非等宽 LXGW 自动走 Medium（500）字重**：通过 `proportionalFallbackMinWeight = 500`，在 DirectWrite `MapCharacters / MapCharacters1` 精准匹配 `weight=500` 真实字面，在 GDI 自动选用 `<Family> Medium`，不影响 `Inter`、等宽字体及原有粗体（700）。
3. **Win11 XAML / WinUI 3 CompositeFont 拦截**：在底层 `MapCharacters / MapCharacters1` 拦截被 XAML 硬编码映射为 `Microsoft YaHei UI` / `SimSun` 等系统 CJK 字体的文本段，覆盖现代右键菜单、开始菜单、设置页与 WinUI 3 应用。
4. **浏览器框架 UI 接管 + 渲染子进程隔离**：Hook `SystemParametersInfoW / SystemParametersInfoForDpi`（`uiMetricsFontOverride = "Inter"`），同时自动跳过 Chromium/Electron `--type=` 子进程——让 Chrome/Edge 收藏栏、标签栏、地址栏与右键菜单呈现 `Inter + LXGW Medium`，网页正文仍完全交由 Stylus 控制。
5. **修复经典主题菜单 `DrawThemeTextEx` 屏蔽问题**：放行 `uxtheme` 在 `DTT_COMPOSITED` 内存画布上落入内层 `DrawTextW / ExtTextOutW`，配合 `registry/FontLink-Inter-NFM.reg` 彻底补齐经典 Win32 右键菜单与 Uniscribe 回落。

---

## 快速使用

### 方式一：一键脚本部署（推荐，管理员 PowerShell）

```powershell
powershell -ExecutionPolicy Bypass -File ".\scripts\Deploy-Windhawk.ps1"
```

> 部署完成后：
> - **Chrome / Edge**：完全退出再重新打开，即可让收藏栏、标签栏与右键菜单生效；
> - **窗口标题栏（`dwm.exe`）与原生 `FontLink\SystemLink`**：注销重登或重启一次电脑后完全生效。

### 方式二：在 Windhawk UI 中手动导入

1. 安装 [Windhawk](https://windhawk.net/)，在 **Settings > Advanced settings > More advanced settings > Process inclusion list** 加入 `dwm.exe`。
2. 在 **Explore** 中安装 **`Change More Fonts`**，打开其 **Advanced**：
   - **Mod settings** 粘贴 `windhawk/change-more-fonts.settings.json`
   - **Process inclusion list** 填 `*`
   - **Process exclusion list** 填 `wetype_renderer.exe`
3. 点击右下角 **Create a new mod**，粘贴 `windhawk/font-fallback-override-dual.wh.cpp` 编译启用，进入 **Advanced**：
   - **Mod settings** 粘贴 `windhawk/font-fallback-override-dual.settings.json`
   - **Process exclusion list** 填 `wetype_renderer.exe`
4. （可选）双击导入 `registry/FontLink-Inter-NFM.reg`，运行 `scripts/Apply-WindowMetricsInter.ps1` 与 `scripts/Apply-WindowsTerminalFont.ps1`。

---

## 回退与排错

- **临时停用**：在 Windhawk 托盘中直接关闭两个 Mod 即可恢复（不会破坏任何系统核心字体文件）。
- **恢复系统 `WindowMetrics`**：双击运行 `scripts/` 目录下自动生成的 `WindowMetrics-*.backup.reg` 并注销重登。
- **排除个别软件**：在 Windhawk 对应 Mod 的 **Advanced > Process exclusion list** 中追加目标程序的 `.exe` 名称（当前默认仅排除微信输入法悬浮候选窗 `wetype_renderer.exe`）。
- **微调非等宽 LXGW 字重**：在 `Font Fallback Override (Dual)` 的 Settings 中将 `Proportional Fallback Minimum Weight` 从 `500` 改为 `0` 即可切回常规字重（400）。
