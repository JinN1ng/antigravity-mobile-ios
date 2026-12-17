# Antigravity Mobile (iOS)

原生 iOS 17+ SwiftUI 移动客户端，面向 **Google Antigravity Remote Control（远程控制桌面/CLI）** 与 **Remote Agents（云端代理）**，支持多账号独立会话隔离，专为 **Windows 无 Mac 开发者**设计——通过 **XcodeGen + GitHub Actions (`macos-15`)** 一键云端编译 `.ipa`。

> **合规原则（原版体验、不违反谷歌、不魔改）**
> - 100% 忠实呈现 Google 官方门户 `https://antigravity.google.com/` 与 `/remote`，零 JS/CSS/DOM 注入，零 User-Agent 伪装，零密码/Cookie 拦截，零私有 API，零第三方 SDK 与遥测。
> - 多账号隔离采用 Apple iOS 17+ 官方 `WKWebsiteDataStore(forIdentifier: UUID)`；遇到 Google 嵌入式 WebView 登录限制或 Passkey 校验时，提供无侵入一键切换至官方 **安全 Safari 模式 (`SFSafariViewController` + Google `AccountChooser`)** 或系统 Safari（支持 PWA 主屏幕推送）。

---

## 核心特性

- **纯黑 OLED 沉浸全屏与悬浮账号圆点**：深色模式默认纯黑 OLED 视觉（`#000000`，消除 `#1F1F1F` 顶栏色差），默认隐藏浏览器顶/底栏并保留可拖动吸附边缘、空闲自动淡出的半透明悬浮账号圆点（轻点切换账号与快捷操作、长按弹出菜单）；亦可在设置中一键切换为 **极简顶栏（账号 + `•••` 菜单）** 并按需开启 **保持屏幕常亮**。
- **多账号独立容器**：每个账号拥有独立 `WKWebsiteDataStore(forIdentifier:)`（Cookie / IndexedDB / LocalStorage 完全隔离），内置 3 实例 LRU 缓存池实现无闪烁瞬切，支持单独清除缓存/退出登录与安全彻底销毁。
- **合规双路径登录**：主容器采用未篡改原生 `WKWebView`；支持一键打开 **安全 Safari 模式 (`SFSafariViewController`)** 使用 Google 官方多账号选择器，以及一键在系统 Safari 打开体验 Web Push。
- **原生 iPhone 体验**：支持按账号切换移动/桌面视口（`preferredContentMode` 解锁云端实时预览/终端）、边缘滑动前进后退、显式刷新按钮、OAuth 弹窗 Sheet、原生文件上传/下载分享，以及 CLI 交接链接 (`https://antigravity.google.com/r/<instance-id>`) 与 `antigravity-mobile://` 深链校验。
- **零 Mac 编译 + 零 Secret 出包**：推送至 GitHub 自动运行 XcodeGen、动态 iOS 17+ 模拟器 `XCTest` 单元测试，并产出真机 `arm64` 未签名 `.ipa`（零付费 Entitlements，免费 Apple ID 即可侧载）。

---

## 一、Windows 本地预检与 GitHub Actions 编译 `.ipa`（无需 Mac）

### 1. 推送前运行 Windows 本地预检（推荐）
在 Windows PowerShell 中执行 7 项静态预检（零第三方模块依赖），提前拦截语法、清单、图标、YAML 或合规问题：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\verify-ios-project.ps1 -Strict
```

### 2. 推送至 GitHub 自动编译未签名 `.ipa`（零配置、免费）
1. 在 GitHub 新建仓库（**公开仓库**免费享受 GitHub Actions macOS 分钟数；私有仓库 macOS 计费为 Linux 的 10 倍）。
2. 将本项目推送到 `main` 分支：
   ```powershell
   git init -b main
   git add .
   git commit -m "Initial commit: Antigravity Mobile iOS"
   git remote add origin https://github.com/<你的用户名>/<仓库名>.git
   git push -u origin main
   ```
3. 打开仓库的 **Actions** 页面，等待 **iOS Build & Test (.ipa)** 工作流运行完成（约 4–6 分钟）：
   - 自动在 `macos-15` (Xcode 16.x) 上安装 XcodeGen 并生成 `AntigravityMobile.xcodeproj`；
   - 自动选择最新可用 iOS 17+ iPhone 模拟器运行全部 `AntigravityMobileTests` 单元测试；
   - 自动归档真机 `arm64` 版本并打包 **`AntigravityMobile-unsigned.ipa`** + `.sha256`。
4. 在工作流详情页底部的 **Artifacts** 下载 **`AntigravityMobile-unsigned-ipa`** 并解压得到 `AntigravityMobile-unsigned.ipa`。
5. **发布带版本号的 Release（可选）**：推送 `v*` 标签（例如 `git tag v1.0.0 && git push origin v1.0.0`），或在 Actions 页面点击 **Run workflow** 并填写 `release_tag`，自动发布 GitHub Release 并附带 `.ipa` 下载链接。

---

## 二、无需 Mac 将未签名 `.ipa` 安装到 iPhone（Windows + iPhone）

### 前置准备（仅需一次）
1. **安装苹果官方驱动（关键）**：从 **Apple 官网** 下载并安装桌面版 **iTunes** 与 **iCloud**（`.exe` 安装包，**切勿**使用 Microsoft Store 商店版，否则侧载工具无法识别 USB 设备）。
2. **连接与信任**：用数据线连接 iPhone 到 Windows 电脑，在手机上点击 **信任此电脑**。
3. **开启开发者模式（iOS 16/17/18+ 必需）**：首次安装完成后，依次在 iPhone 操作：
   - `设置 → 通用 → VPN 与设备管理 → 开发者 App → 信任`
   - `设置 → 隐私与安全性 → 开发者模式 → 开启`（按提示重启一次手机）
4. **免费 Apple ID 限制说明**：免费个人 Apple ID 签名的 App 有效期为 **7 天**（到期刷新续签即可，**不要卸载**，账号会话与本地数据完全保留），同设备最多同时激活 **3 个**侧载 App（付费 $99/年开发者账号有效期 365 天且无 3-App 限制）。

### 5 种安装方案对比与步骤

| 工具 | 适用场景 | 系统支持 | 7 天续签 | 安装后需电脑？ |
| :--- | :--- | :--- | :--- | :--- |
| **SideStore** *(推荐日常)* | 免费 Apple ID 长期免 PC 使用 | iOS 17 / 18+ | 手机端本地 VPN 一键续签 | **不需要** |
| **Sideloadly** *(最快上手)* | 2 分钟 USB 快速尝鲜安装 | iOS 17 / 18+ | 每 7 天 USB / Wi-Fi 续签 | 需要 |
| **AltStore + AltServer** | 经典局域网 Wi-Fi 伴侣 | iOS 17 / 18+ | 同局域网 Wi-Fi 自动续签 | 需要 |
| **LiveContainer + SideStore** | 突破免费账号 3-App 上限 | iOS 17 / 18+ | 宿主容器每 7 天续签 | **不需要** |
| **TrollStore** | 永久免签、无 7 天限制 | **仅 ≤ iOS 17.0** | **永久免签** | **不需要** |

#### 方案 A：SideStore（推荐，免电脑续签）
1. 在 Windows 上通过 AltServer / SideServer / iLoader 完成一次 SideStore 安装，并使用 `idevice_pair` / `jitterbugpair` 生成配对文件导入 SideStore。
2. 在 iPhone 安装 SideStore 所需的本地回环 VPN（如 LocalDevVPN / StosVPN）。
3. 将 `AntigravityMobile-unsigned.ipa` 传至 iPhone「文件」App → 开启本地回环 VPN → 打开 **SideStore** → 点击 `+` 选择 `.ipa` 完成安装。
4. 之后每隔 7 天在手机上打开 SideStore（或配合快捷指令自动化）即可免电脑刷新续签。

#### 方案 B：Sideloadly（最快首次测试）
1. 在 Windows 安装并打开 **Sideloadly**，数据线连接 iPhone。
2. 将 `AntigravityMobile-unsigned.ipa` 拖入窗口，输入你的 Apple ID（支持双重认证），点击 **Start**。
3. 完成后在 iPhone 信任证书并开启开发者模式即可使用；每 7 天连接 USB 或开启 Sideloadly Wi-Fi 续签。

#### 方案 C：AltStore + AltServer（Windows 局域网）
1. 在 Windows 安装并运行系统托盘中的 **AltServer**，点击 `Install AltStore → 你的 iPhone`。
2. 将 `.ipa` 传到手机「文件」→ 打开 **AltStore** → `My Apps` → `+` 选择 `.ipa` 安装。
3. 每 7 天保持电脑与手机处于同一 Wi-Fi 下即可自动刷新。

#### 方案 D：LiveContainer + SideStore（突破 3-App 限制）
1. 仅占用 1 个免费 App 名额安装 **LiveContainer**（推荐 v3.7/v3.8+ 或合集版 LiveContainer + SideStore）。
2. 在 LiveContainer 中导入 `AntigravityMobile-unsigned.ipa`（若从 GitHub Actions 下载需先解压外层 `.zip`），通过 **JIT-less + 内置 ZSign** 直接重签运行（无需开启 JIT）。
3. 推荐开关与维护：长按图标 → `Settings` 开启 **`Fix File Picker`**，保持 **`Multitask`** 与 **`Convert to Shared App`** 为 **OFF**；每 **7 天**通过 SideStore 刷新续签宿主容器（**切勿卸载**）。详见完整指南：[`docs/LIVECONTAINER_AUDIT.md`](docs/LIVECONTAINER_AUDIT.md)。
4. *提示*：LiveContainer 采用宿主沙盒机制，若你仍有空闲 App 名额，优先推荐通过 SideStore / Sideloadly 原生安装以获得最稳定的独立 `WKWebsiteDataStore` 持久化体验。

#### 方案 E：TrollStore（仅限 iOS 17.0 及以下设备）
- 在支持 TrollStore 的设备（≤ iOS 17.0）中，直接用 TrollStore 打开 `AntigravityMobile-unsigned.ipa` 点击 **Install**，永久免续签。**不支持 iOS 17.1+ / iOS 18+。**

---

## 三、进阶：配置 Apple 开发者 Secrets 输出已签名 `.ipa`（Mode B，可选）

如果你拥有付费 Apple Developer Program 账号（$99/年），无需 Mac 即可在 Windows 上使用 OpenSSL（Git for Windows 自带）制作 `.p12` 证书，让 GitHub Actions 自动输出可直接分发的已签名 `.ipa`：

```powershell
# 1. 在 Windows 生成私钥与 CSR
openssl req -new -newkey rsa:2048 -nodes -keyout apple.key -out cert.csr -subj "/CN=AntigravityMobile"
# 2. 前往 developer.apple.com -> Certificates 上传 cert.csr，下载 ios_distribution.cer
# 3. 合成 .p12 证书（记住设置的导出密码）
openssl x509 -inform DER -in ios_distribution.cer -out cert.pem
openssl pkcs12 -export -inkey apple.key -in cert.pem -out build_certificate.p12
# 4. 在 PowerShell 转为 Base64 复制到剪贴板
[Convert]::ToBase64String([IO.File]::ReadAllBytes("build_certificate.p12")) | Set-Clipboard
```

在 GitHub 仓库打开 **Settings → Secrets and variables → Actions → New repository secret**，添加以下 3 个 Secret（工作流自动检测，无需修改 YAML）：
- `BUILD_CERTIFICATE_BASE64`：`.p12` 文件的 Base64 字符串
- `P12_PASSWORD`：导出 `.p12` 时设置的密码
- `BUILD_PROVISION_PROFILE_BASE64`：在 Apple Developer 创建的 Ad-Hoc 或 Development `.mobileprovision` 描述文件的 Base64 字符串
- *(可选)* `KEYCHAIN_PASSWORD`：若未设置，CI 每次运行会自动生成随机临时密码，并在 `if: always()` 步骤彻底销毁临时钥匙串。

---

## 四、Google Antigravity Remote Control 快速上手

1. **在桌面端开启 Remote Control**（二选一）：
   - **桌面 App**：打开 `Settings (Ctrl+, / Cmd+,) → Application → Enable Remote Control`，为当前机器设置设备名称。
   - **CLI 命令行**：在会话中输入 `/remote-control`，或执行 `agy --remote-control` / 常驻守护进程 `agy remote-control start --name "MyPC"`。
2. **在 iPhone 上连接**：
   - 打开 **Antigravity Mobile**，默认直达官方门户 `https://antigravity.google.com/`（点击悬浮圆点 → **「跳转」** 可一键切换至 **Remote Agents** `https://antigravity.google.com/remote` 或粘贴 CLI 生成的 `https://antigravity.google.com/r/<instance-id>` 交接链接）。
   - 使用与桌面端相同的 Google 账号登录；如遇 Google 嵌入式 WebView 安全校验拦截或需 Passkey 登录，点击页面上方提示条的 **「安全 Safari 模式」** 即可通过系统 `SFSafariViewController` 合规登录，或点击 **「在 Safari 中打开」** 将其添加到主屏幕以启用 iOS Web Push 通知。
   - **多账号切换**：轻点屏幕边缘悬浮账号圆点（或在设置切换为极简顶栏后点击左上角账号胶囊），添加/切换「个人」「工作」等多个完全隔离的账号容器。

---

## 五、项目结构与技术文档

- `project.yml`：XcodeGen 2.42+ 声明式工程配置（锁定 iOS 17.0 / Xcode 16 / Swift 5 模式，零第三方依赖）
- `.github/workflows/ios-build.yml`：`macos-15` 自动构建、动态模拟器 `XCTest` 与双模式 `.ipa` 打包工作流
- `scripts/verify-ios-project.ps1`：Windows PowerShell 5.1 七项本地预检脚本
- `docs/`：[`RESEARCH_REMOTE_IOS.md`](docs/RESEARCH_REMOTE_IOS.md)、[`CI_BUILD_STRATEGY.md`](docs/CI_BUILD_STRATEGY.md)、[`PRD.md`](docs/PRD.md)、[`ARCHITECTURE.md`](docs/ARCHITECTURE.md)、[`LIVECONTAINER_AUDIT.md`](docs/LIVECONTAINER_AUDIT.md)
