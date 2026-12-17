# Antigravity Mobile (iOS) — 产品需求文档 (PRD)

- **项目名称**：Antigravity Mobile (iOS)
- **目标平台**：iOS 17.0+（iPhone 原生 SwiftUI + WebKit + SafariServices）
- **交付方式**：无 Mac 环境下通过 XcodeGen 2.x + GitHub Actions (`macos-15`) 编译 `.ipa` 并从 Windows 侧载至 iPhone
- **合规基线**：100% 忠于 Google Antigravity 原版 Remote Control / Remote Agents 体验；零政策违规、零 JS/CSS 注入、零 User-Agent 伪装、零魔改
- **参考依据**：`docs/RESEARCH_REMOTE_IOS.md`、`docs/CI_BUILD_STRATEGY.md`、团队合规决议 (#4)

---

## 1. 产品定位与严格合规红线 (Product Positioning & Compliance Guardrails)

### 1.1 产品定位

**Antigravity Mobile** 是一款面向 iPhone 用户的轻量级、100% 政策合规的原生浏览器壳（Native Browser Shell），专为在移动端高频使用 **Google Antigravity Remote Control** 与 **Remote Agents** 而设计。

产品核心价值聚焦于三点：
1. **原版体验零篡改**：完整、原汁原味地呈现官方 `https://antigravity.google.com/` Web 端能力（含 Google 自带的移动端顶部实例切换器、对话流、Diff/产物查看器、权限审批与输入框），原生壳仅提供极简、高还原 GM3 风格的导航与账号外框。
2. **原生多账号隔离与快捷流转**：借助 iOS 17+ `WKWebsiteDataStore(forIdentifier: UUID)` 为工作/个人 Google 账号建立独立磁盘沙盒容器，配合一键切换、CLI `/r/<instance-id>` 交接深链跳转、以及合规的「安全 Safari 模式 (`SFSafariViewController`)」双路径体验。
3. **Windows 无 Mac 闭环交付**：全程无需购置 Mac 或付费 Apple 开发者账号，即可通过 GitHub Actions 云端自动化测试并产出真机 `arm64` `.ipa`，配合本地 PowerShell 预检脚本与免费 Apple ID 侧载工具安装到 iPhone。

### 1.2 严格合规红线：允许项 (Do's) 与禁止项 (Don'ts)

除政策合规要求外，实测 `antigravity.google.com` 生产环境强制启用了严格 CSP（含 `require-trusted-types-for 'script'`）、`window.ppConfig`（`Object.prototype` 完整性监控并向 `csp.withgoogle.com` 上报异常）以及 `X-Frame-Options: SAMEORIGIN`。因此「原版体验、不违反谷歌、不魔改」既是产品铁律，也是运行稳定性的工程刚需。

| 维度 | 允许项 (Do's — 必须遵循) | 禁止项 (Don'ts — 严禁触碰) |
| :--- | :--- | :--- |
| **页面内容与渲染** | 原样加载官方 `https://antigravity.google.com/` 及其认证/资源链路；仅使用原生 WebKit KVO（如 `themeColor`、`title`、`url`、`estimatedProgress`）感知页面状态。 | **严禁**添加任何 `WKUserScript`、CSS 样式覆写或 `evaluateJavaScript` 去篡改 DOM、隐藏元素、抓取对话内容或干预页面原型链。 |
| **身份认证与 UA** | 保持 `WKWebView.customUserAgent = nil`（不伪装 UA）；当 `accounts.google.com` 限制内嵌视图登录或需 Passkey 时，通过 `SFSafariViewController` / 系统 Safari + 官方 `AccountChooser` 提供透明合规的登录与访问路径。 | **严禁**通过 `customUserAgent` 或 `applicationNameForUserAgent` 伪装 Safari / Chrome 以绕过 Google `403 disallowed_useragent` 校验；**严禁**截获、读取、明文持久化账号密码或 `.google.com` `HttpOnly` Cookie。 |
| **接口与配对机制** | 严格遵循 Google 账号绑定的官方反向隧道机制（桌面端开关 / `agy` CLI `/remote-control` / 官方 `/r/<instance-id>` 深链）。 | **严禁**逆向、伪造或调用任何未公开的 Google 私有 API；**严禁**自建代理/中转服务器转发用户会话或流量。 |
| **品牌与视觉呈现** | 忠实采用官方 GM3 深色/浅色色彩体系，使原生边框与网页融为一体；应用命名清晰标示为 **Antigravity Mobile**。 | **严禁**伪装为 Google 官方 App Store 发行版本；**严禁**打包未授权的专有字体文件（原生壳一律使用系统 SF Pro / SF Mono）。 |
| **平台权限与签名** | 仅使用公开 Apple SDK（SwiftUI/WebKit/SafariServices/Network）；使用合法的 XcodeGen + GitHub Actions 编译与用户自主侧载流程。 | **严禁**调用私有 iOS API（如 `dlopen` 私有框架或私有 Selector）；**严禁**声明付费专属 Entitlements 或绕过 iOS 沙盒/签名校验。 |

---

## 2. 核心用户场景 (Core User Scenarios)

### S1：iPhone 远程操控本地桌面/CLI（Remote Control）
- **背景**：用户在 Windows / macOS / Linux 电脑上通过桌面版 Antigravity App（`Settings → Application → Enable Remote Control`）或终端 `agy`（`/remote-control` / `agy remote-control start`）启动了开发任务，离开工位后需要用 iPhone 跟进进度。
- **主流程**：打开 Antigravity Mobile → 进入对应账号容器加载 `https://antigravity.google.com/` → 使用网页原生的顶部实例切换器选中在线宿主机 → 在移动端实时查看 Agent 推理、工具调用、代码 Diff，并下发追问指令或完成 `y/n` 审批。
- **关键诉求**：原生壳占用高度极小、不遮挡顶部实例切换器和底部输入框；切后台恢复或临时断网时依赖官方自动重连机制平滑恢复。

### S2：云端 Remote Agents 无宿主机访问
- **背景**：用户电脑已合盖关机，希望直接在云端沙盒发起或继续 GitHub 仓库/文件分析任务（需满足 Personal Google AI Pro/Ultra 或管理员已在 `gemini.admin.google.com` 开启 Hosted remote agents 的 Workspace 资格）。
- **主流程**：通过快捷跳转一键直达 `https://antigravity.google.com/remote` → 需要上传本地截图/PDF/代码包时触发原生文件选择器 → 需要查看云端实时应用预览、交互终端或远端浏览器视图时，一键切换为「桌面视图（`.desktop`）」解锁桌面级布局。

### S3：工作与个人多账号高频切换
- **背景**：用户同时拥有公司 Google Workspace 账号（处理工作仓库）与个人 Gmail 账号（使用 Google AI Pro 个人项目），频繁退出重登耗时且易误操作。
- **主流程**：在「账号切换」抽屉中为两个账号分别创建独立 Profile（自定义名称、邮箱提示、色标与默认起始页），底层映射各自独立的 `WKWebsiteDataStore(forIdentifier: UUID)` → 点击即可借助 LRU `WKWebView` 池实现毫秒级切换，Cookie、会话与浏览位置完全隔离。若某一企业账号强制要求 Passkey / Context-Aware Access，则一键切入「安全 Safari 模式」通过官方 `AccountChooser` 顺畅访问。

### S4：粘贴并直达 CLI `/r/<instance-id>` 交接深链
- **背景**：用户在终端运行 `/remote-control` 或 `agy --remote-control` 后，CLI 输出一次性交互交接链接 `https://antigravity.google.com/r/<instance-id>?p=c%2F<conversation-id>`，通过剪贴板/即时通讯同步到 iPhone。
- **主流程**：在 Antigravity Mobile 中打开「快捷跳转 / Remote 链接」面板（或触发可选自定义 Scheme）→ 粘贴链接 → App 严格校验协议为 `https` 且域名为 `antigravity.google.com` → 在当前选定账号的隔离容器中直达对应会话，并可一键保存为该账号的常用书签。

### S5：Windows 无 Mac 云端编译 `.ipa` 与 iPhone 侧载安装
- **背景**：开发者/用户仅有 Windows PC 和一台 iPhone（无 Mac、无 $99/年付费 Apple Developer 账号），希望独立修改、验证并安装该 iOS 应用。
- **主流程**：在 Windows 本地运行 `scripts/verify-ios-project.ps1` 通过全部静态预检 → 推送代码到 GitHub → GitHub Actions 在 `macos-15` Runner 上运行 XcodeGen 生成工程、在动态选定的 iOS 17+ 模拟器上执行单元测试、编译 `arm64` 真机未签名 `.ipa`（若用户配置了证书 Secrets 则同步产出已签名 `.ipa`）→ 从 Actions Artifact 或 GitHub Release 下载 `.ipa` → 在 Windows 上借助 **SideStore**（推荐，后续免 PC 本机刷新）或 **Sideloadly** / **AltStore** 签名安装到 iPhone。

---

## 3. 功能需求规格 (Functional Requirements)

### FR-01：官方 Antigravity Remote 门户与域名导航路由
- **官方入口**：默认首页为 `https://antigravity.google.com/`（Dashboard / Remote Control）；内置 Remote Agents 直达路由 `https://antigravity.google.com/remote`；支持符合 `https://antigravity.google.com/r/<instance-id>?p=c%2F<conversation-id>` 模式的 CLI 交接深链。
- **容器内白名单策略（`WKNavigationDelegate`）**：
  - **允许在当前隔离容器内导航**：`antigravity.google.com`、Google 身份认证与企业 SSO 域名（`accounts.google.com`、`accounts.youtube.com`、`oauth2.googleapis.com`、`auth.cloud.google`、`sts.googleapis.com` 及由 Google Workspace 登录流程重定向触发的企业 SAML/OIDC IdP）。
  - **路由至伴随 `SFSafariViewController`（不打断当前对话页）**：文档/营销站与管理后台（`antigravity.google`、`gemini.admin.google.com`、`admin.google.com`、`one.google.com`、`support.google.com`）及其他无关第三方外部链接。
- **传输安全**：保持 iOS 默认严格 ATS（App Transport Security），严禁设置 `NSAllowsArbitraryLoads = true`。

### FR-02：忠实 GM3 视觉外框与动态主题同步
- **色彩规范**：原生壳严格对齐实测 `antigravity.google.com` GM3 视觉令牌：
  - **Dark Mode（默认）**：画布 `#131314`、顶栏/Chrome `#1F1F1F`、浮层/胶囊 `#282A2C`、主文本 `#E3E3E3`、次文本 `#C4C7C5`、描边 `#8E918F`（12–20% 透明）、Google Blue 强调色 `#A8C7FA`。
  - **Light Mode**：画布 `#FFFFFF`、顶栏/Chrome `#F8F9FC`、浮层/胶囊 `#E9EEF6`、主文本 `#1F1F1F`、次文本 `#444746`、描边 `#747775`（12% 透明）、Google Blue 强调色 `#0B57D0`。
- **零 JS 动态主题同步**：通过 KVO 监听 `WKWebView.themeColor`（iOS 15+），自动同步 `webView.underPageBackgroundColor` 与原生安全区/顶栏底色，彻底消除下拉回弹白屏或深浅色割裂。
- **极简可折叠原生 Chrome**：顶栏保持高度紧凑（含当前账号色标胶囊、加载进度细线、刷新与快捷操作入口），并支持一键折叠/展开精简模式，把最大可视空间留给 Antigravity 原生界面。

### FR-03：iOS 17+ 多账号隔离容器管理
- **OS 级沙盒隔离**：每个账号配置 (`AccountProfile`) 绑定唯一不可变 `id: UUID`，映射到 `WKWebsiteDataStore(forIdentifier: id)`，完整隔离 HTTP Cookie、`localStorage`、`sessionStorage`、`IndexedDB`、Cache API、Service Worker 与 HSTS 状态。
- **Store 实例缓存铁律**：在 `@MainActor` 管理器中维护 `[UUID: WKWebsiteDataStore]` 内存缓存，确保同一账号的主 `WKWebView` 与 OAuth 弹窗子视图共享同一个 `WKWebsiteDataStore` 对象实例（避免重复调用 `init(forIdentifier:)` 导致 WebKit 网络进程碎片化）。
- **账号全生命周期操作**：
  1. **新建/编辑**：自定义账号名称、可选邮箱提示（`emailHint`）、色标（`accentColorToken`）、默认起始页与默认打开模式；创建后立即持久化 `[AccountProfile]` 元数据至本地存储。
  2. **清除缓存（保留登录态）**：仅清除 `WKWebsiteDataTypeDiskCache` 与 `WKWebsiteDataTypeMemoryCache`。
  3. **清除会话（登出）**：调用 `removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)`，清空会话数据同时保留账号配置与书签。
  4. **安全删除账号**：严格执行释放顺序——(a) 切换活跃账号至其他账号或空态 → (b) 移除对应 `WKWebView` 并调用 `stopLoading()` → (c) 释放 `WKWebView` 池引用及 `storeCache[uuid] = nil` → (d) 等待主线程 runloop tick（~150ms）→ (e) 调用 `try await WKWebsiteDataStore.remove(forIdentifier: uuid)`。应用启动时可对照 `WKWebsiteDataStore.allDataStoreIdentifiers` 异步清理孤立磁盘容器。

### FR-04：LRU `WKWebView` 实例池与账号起始页/书签
- **LRU 实例池**：在内存中保留最多 **2–3 个**活跃账号的 `WKWebView` 实例，切换账号时即时复用，保留滚动位置、草稿状态与活跃连接；收到 `UIApplication.didReceiveMemoryWarningNotification` 时记录 `lastURL` 并自动淘汰最久未用的非当前实例。
- **独立起始页与书签**：每个账号可独立配置启动入口（`Remote Control` `/`、`Remote Agents` `/remote`、或自定义 `https://antigravity.google.com/r/...` 链接），并维护该账号专属的 Remote 书签列表（增、改、删、一键跳转）。

### FR-05：合规双路径登录与无侵入自动回退横幅
- **主路径（零伪装）**：主容器使用标准未修改的 `WKWebView`（`customUserAgent = nil`、零 `WKUserScript`、`allowsContentJavaScript = true`）。
- **合规阻断检测（零 DOM 抓取）**：仅通过 `WKNavigationDelegate` 与 KVO 监听 `webView.url` 和 `webView.title`。当页面位于 `accounts.google.com` 且命中内嵌登录拒绝特征（如路径含 `/deniedsigninrejected`、`/v3/signin/rejected` 或查询参数/标题包含 `disallowed_useragent` 等阻断信号）时，**绝不**将用户困在报错页，而是在原生壳顶部/底部展示一条无侵入 GM3 风格提示横幅：说明 Google 出于安全政策可能限制内嵌视图登录或 Passkey，并提供一键动作切换至「安全 Safari 模式」或「在 Safari 中打开」。
- **账号级打开偏好**：允许用户为特定账号（如启用了 Passkey、硬件安全密钥或 Workspace Context-Aware Access 的企业号）将默认模式设为「安全 Safari 模式」。

### FR-06：一键「安全 Safari 模式」与系统 Safari (PWA & Web Push) 伴随能力
- **安全 Safari 模式 (`SFSafariViewController`)**：用户可从顶栏、账号抽屉或回退横幅一键打开 `SFSafariViewController`，默认引导至 Google 官方账号选择器 `https://accounts.google.com/AccountChooser?continue=https://antigravity.google.com/`（或携带目标书签 URL / `emailHint` 的 `?authuser=` 链接）。该路径运行于 Apple 官方 Safari 沙盒，100% 兼容 Google 登录、Passkey、Face ID、iCloud 钥匙串、安全密钥与企业 SSO。
- **在 Safari 中打开 (PWA & Web Push)**：提供一键调用 `UIApplication.shared.open(_:)` 在系统 Safari 中打开当前页，并在界面中透明说明：iOS 系统仅允许通过系统 Safari「添加到主屏幕」的 Web App 接收 `antigravity.google.com` 的 Web Push 通知，`WKWebView` 容器受 iOS 平台机制限制不接收第三方站点 Web Push。

### FR-07：移动/桌面视口切换与原生浏览操控
- **视口模式切换 (`preferredContentMode`)**：支持按账号持久化切换 `.mobile`（默认，展示原版移动端顶栏实例切换器与触控优化输入框）与 `.desktop`（解锁 Remote Agents 桌面布局下的实时应用预览、交互式终端标签页与远端浏览器视图），切换后自动刷新生效。
- **导航与手势**：开启 `allowsBackForwardNavigationGestures = true` 支持边缘右滑返回/左滑前进；紧凑控制栏提供后退、前进、**显式刷新按钮**及当前链接复制/分享。
- **禁止冲突的默认下拉刷新**：因 `antigravity.google.com` 聊天列表滚动发生于内部容器而非根文档，严禁默认在 `webView.scrollView` 挂载常驻 `UIRefreshControl` 以防劫持手势；刷新一律以显式按钮为主。

### FR-08：弹窗 (`target="_blank"`)、JS 对话框、文件上传与下载分享
- **弹窗处理 (`WKUIDelegate.createWebViewWith`)**：
  - 同站及 OAuth 弹窗（`antigravity.google.com`、`accounts.google.com`、`github.com/login` 及授权流程）：使用回调传入的 `configuration` 创建模态 Sheet 子 `WKWebView`（自动共享同一账号 `WKWebsiteDataStore` 并保留 `window.opener`），并在 `webViewDidClose(_:)` 时自动关闭弹窗。
  - 普通外部新窗口链接：返回 `nil` 并改由 `SFSafariViewController` 打开。
- **原生 JS 对话框**：实现 `alert`、`confirm`、`prompt` 三个委托方法，通过原生弹窗承接，并严格保证在任何交互路径（含确认、取消、页面关闭或视图销毁）下 **有且仅有一次**调用 `completionHandler`，杜绝 WebKit JS 线程死锁。
- **文件上传与下载分享**：
  - 上传：依托 iOS 17+ `WKWebView` 原生 `<input type="file">` 能力，支持拍照、相册选图与「文件」上传（适配 Remote Agents 单文件最高 8 MiB 上传需求）。
  - 下载：实现 `WKNavigationDelegate`（`shouldPerformDownload` 与 `!canShowMIMEType` 返回 `.download`）与 `WKDownloadDelegate`；对 `suggestedFilename` 使用 `lastPathComponent` 清洗路径穿越字符并写入临时目录 `Downloads`；完成后自动调起 `UIActivityViewController`（分享 / 存储到「文件」）并在后续清理临时文件；下载失败时给出非阻塞错误提示。

### FR-09：作用域受限的媒体权限、键盘/安全区人体工学与恢复机制
- **媒体权限隔离**：开启 `allowsInlineMediaPlayback = true` 与 `mediaTypesRequiringUserActionForPlayback = []`；在 `requestMediaCapturePermissionFor` 中仅对 `origin.protocol == "https"` 且 `origin.host == "antigravity.google.com"` 返回 `.prompt`，其他非信任源一律返回 `.deny`。
- **键盘与安全区**：遵循网页原声明 `viewport-fit=cover, interactive-widget=resizes-content`，正确处理 SwiftUI 安全区与 `scrollView.contentInsetAdjustmentBehavior`，避免双重顶部/底部留白，且不添加与 WebKit 键盘避让冲突的 `.ignoresSafeArea(.keyboard)`，确保底部聊天输入框紧贴 iOS 键盘上方。
- **崩溃与离线恢复**：
  - 实现 `webViewWebContentProcessDidTerminate(_:)` 自动重载，内置熔断保护（**30 秒内最多自动重载 2 次**，超出后停止自动循环并显示手动「重新加载」视图）。
  - 使用 `Network.NWPathMonitor` 原生监听网络通断，离线时展示轻量提示条，恢复联网后自动隐藏。

### FR-10：快捷跳转 (CLI Remote 链接) 与内置配置指南
- **快捷跳转 / Remote 链接面板**：提供「Remote Control (`/`)」与「Remote Agents (`/remote`)」快捷卡片，以及 CLI 链接粘贴输入框（支持一键读取剪贴板）。严格校验输入 URL 必须为 `https` 且 Host 为 `antigravity.google.com`（非法链接给出明确提示且拒绝加载），支持直接打开或保存为当前账号书签；可选注册 `antigravity-mobile://` 自定义 URL Scheme 接收并校验外部传入的 `antigravity.google.com` 深链。
- **内置 Remote Control 配置指南**：在设置页内置简明引导，覆盖：
  - 桌面端开启路径：`Settings (Cmd+, / Ctrl+,) → Application → Enable Remote Control` 及设备名称配置；
  - CLI 交互命令：`/remote-control`、`agy --remote-control`（一键复制）；
  - CLI 常驻守护进程：`agy remote-control start --name "<name>"`（一键复制）；
  - 套餐资格提示（个人版、Workspace 管理员后台 `gemini.admin.google.com` 开关、Gemini Enterprise 暂不支持 Web 端说明）与 Safari 主屏幕 Web Push 说明。

### FR-11：无 Mac GitHub Actions `.ipa` 双模式构建与自动化测试
- **声明式工程 (`project.yml`)**：使用 XcodeGen 2.x（`minimumXcodeGenVersion: "2.42.0"`）生成 `.xcodeproj`，`.gitignore` 明确排除 `*.xcodeproj/` 与所有构建/证书产物。
- **固定 Runner 与自动化测试**：`.github/workflows/ios-build.yml` 锁定 `runs-on: macos-15`（禁用浮动 `macos-latest`）、Xcode 16.x 与 `HOMEBREW_NO_AUTO_UPDATE=1 brew install xcodegen`；单元测试通过 `xcrun simctl ... -j` + `python3` 动态筛选最新可用 iOS >= 17.0 iPhone 模拟器 UDID（严禁硬编码机型/版本），测试失败自动上传 `TestResults.xcresult`。
- **双模式 `.ipa` 产物**：
  - **Mode A（默认未签名 `.ipa`，零 Secret）**：采用 `-sdk iphoneos` 与 `-destination "generic/platform=iOS"` 归档真机 `arm64` 二进制（严禁打包模拟器架构），经 `lipo -info` 断言含 `arm64` 后按标准 `Payload/<App>.app` 打包 `.ipa` 并输出 `.sha256`，上传至 Actions Artifact，在推送 `v*` Tag 时自动发布 GitHub Release。
  - **Mode B（可选已签名 `.ipa`）**：通过 `env:` 检测 3 个可选 Secrets（`BUILD_CERTIFICATE_BASE64`、`P12_PASSWORD`、`BUILD_PROVISION_PROFILE_BASE64`，禁止在 `if:` 中直接引用 `secrets.*`），自动兼容 Xcode 16 双路径 Provisioning Profile 安装目录与 `release-testing`/`debugging` 导出方法，并通过 `if: always()` 彻底销毁临时钥匙串与证书文件。

### FR-12：免费 Apple ID 侧载友好性与 Windows 本地预检闭环
- **零付费专属 Entitlements**：App 工程不引入任何需要 $99/年付费账号的受限 Entitlements（如 Push Notifications、iCloud、App Groups、Associated Domains），保证未签名 `.ipa` 可被免费 Apple ID 在 SideStore（推荐免 PC 刷新）、Sideloadly、AltStore 等工具中一次签名成功。
- **Windows 本地预检脚本 (`scripts/verify-ios-project.ps1`)**：兼容原生 Windows PowerShell 5.1（零第三方模块依赖），在推送 GitHub 前本地执行 7 项检查：仓库与 LF 换行符规范、`project.yml` Schema 与路径校验、Workflow 静态审计、`Info.plist` `[xml]` 与隐私文案非空校验、`Assets.xcassets` JSON 与 AppIcon `1024×1024` PNG IHDR 字节校验、Swift 词法级括号平衡/Target 完整性/合规红线扫描（拦截 UA 伪装与 JS 注入）、以及单元测试覆盖清单检查。

---

## 4. 信息架构与页面清单 (Information Architecture & Screen Inventory)

```mermaid
flowchart TD
    Main["Main Browser Shell (WKWebView)"]
    Accounts["Account Switcher Sheet"]
    AddEdit["Add / Edit Account Sheet"]
    QuickJump["Quick Jump / Remote Link Sheet"]
    Settings["Settings & Remote Control Setup Guide"]
    SafariSheet["Secure Safari Sheet (SFSafariViewController)"]
    PopupSheet["Auth Popup Sheet (Child WKWebView)"]

    Main -->|"Tap Account Pill"| Accounts
    Accounts -->|"Add / Edit Profile"| AddEdit
    Accounts -->|"Open AccountChooser"| SafariSheet
    Main -->|"Tap Quick Jump"| QuickJump
    Main -->|"Tap Settings / Guide"| Settings
    Main -->|"Fallback Banner / 1-Tap Safari"| SafariSheet
    Main -->|"OAuth target=_blank"| PopupSheet
```

| 页面 / 弹窗 | 定位与触发入口 | 核心组成元素 | 关键交互与合规要点 |
| :--- | :--- | :--- | :--- |
| **1. Main Browser Shell** | 应用主界面，冷启动即进入活跃账号的 Antigravity Web 容器 | 极简可折叠顶栏（账号色标胶囊、前进/后退、刷新、桌面/移动模式切换、快捷跳转、安全 Safari、设置入口）；顶部 2pt 进度条；全屏 `WKWebView`；条件渲染的离线横幅、WebContent 崩溃恢复卡片、Google 登录无侵入回退横幅。 | 默认展示最大可视面积给 `antigravity.google.com`；背景色与安全区通过 `WKWebView.themeColor` KVO 实时同步；不注入任何 JS/CSS；不挂冲突下拉刷新。 |
| **2. Account Switcher Sheet** | 点击顶栏账号胶囊弹出 Half/Large Sheet | 账号列表（色标圆点、名称、邮箱提示、活跃标记、默认模式徽章）；「新增账号」按钮；单账号菜单（编辑、清除缓存、清除会话登出、安全删除）；底部「使用安全 Safari 切换账号 (`AccountChooser`)」入口。 | 切换账号优先命中 LRU `WKWebView` 池实现零闪烁切换；删除账号前弹出二次确认，按严格释序销毁 `WKWebsiteDataStore`。 |
| **3. Add / Edit Account Sheet** | 从账号抽屉点击「新建」或「编辑」进入 | 名称输入框、可选邮箱提示（`emailHint`）、GM3 色标选择器、默认起始页选择（`Remote Control` / `Remote Agents` / 自定义 `antigravity.google.com/r/...`）、默认视口（移动/桌面）、默认打开模式（隔离容器 / 安全 Safari）。 | 输入自定义起始页时即时校验必须为 `https://antigravity.google.com/...`；保存后立即持久化本地配置。 |
| **4. Quick Jump / Remote Link Sheet** | 点击顶栏快捷跳转图标进入 | 快捷入口卡片（Remote Control `/`、Remote Agents `/remote`）；CLI 交接深链输入框 + 「从剪贴板粘贴」按钮；当前账号已保存书签列表（支持新增、打开、删除）。 | 仅接受 `https` 且 Host 为 `antigravity.google.com` 的合法链接，拒绝非白名单 URL 并提示原因；支持一键在当前容器或安全 Safari 中打开。 |
| **5. Settings & Remote Control Setup Guide** | 点击顶栏设置入口进入 | 账号/浏览偏好（顶栏自动折叠、清除当前账号缓存）；**Remote Control 配置指南**（桌面端开关路径、`/remote-control`、`agy --remote-control`、`agy remote-control start` 一键复制卡片）；套餐与 Workspace 资格说明；「在 Safari 中打开以启用主屏幕 Web Push」引导；合规声明与版本号。 | 纯静态原生指引，不依赖外链也可离线查阅；清晰解释 Google 登录限制与 iOS Web Push 平台差异。 |
| **6. Secure Safari Sheet** | 由回退横幅、顶栏「安全 Safari」、账号抽屉或外部非核心链接触发 | 原生 `SFSafariViewController`（配置与当前主题匹配的 `preferredBarTintColor` / `preferredControlTintColor`），加载官方 `AccountChooser`、指定 Antigravity URL 或外部文档页。 | 完全依赖系统 Safari 引擎，不尝试跨沙盒窃取 Cookie；底部工具栏支持用户一键转交系统 Safari 添加主屏幕 PWA。 |

---

## 5. 非功能性需求 (Non-Functional Requirements)

1. **平台与工具链规范**：
   - 最低支持 **iOS 17.0**（使用 `WKWebsiteDataStore(forIdentifier:)`、`@Observable` 等现代原生 API），面向 iPhone 优先适配（`TARGETED_DEVICE_FAMILY: "1"` 或由架构师锁定的通用配置）。
   - 编译环境锁定 **Xcode 16.x**，采用 **Swift 5 语言模式**（`SWIFT_VERSION: "5.0"`、`SWIFT_STRICT_CONCURRENCY: minimal`），代码编写须保持 `@MainActor`-clean 以避免 WebKit 代理跨线程警告或无 Mac 迭代期构建抖动。
2. **零第三方依赖与零遥测**：
   - 仅使用 Apple 原生系统框架（`SwiftUI`、`WebKit`、`SafariServices`、`Network`、`Foundation`、`UIKit`）；**0 个** SwiftPM / CocoaPods / Carthage 第三方 SDK。
   - **零遥测、零埋点、零广告、零自建后端服务**：应用所有网络请求均直接与用户访问的 Google 官方域及授权页通信。
3. **纯本地存储与严格隐私安全**：
   - 所有账号元数据（`AccountProfile`）、书签与偏好设置均仅保存在本机 App 沙盒；会话数据由操作系统级 `WKWebsiteDataStore(forIdentifier:)` 隔离持久化。
   - `Info.plist` 必须完整声明以下 4 项非空隐私用途说明，防止调用相机/麦克风/相册上传或保存文件时触发 TCC 崩溃 (`SIGABRT`)：
     - `NSCameraUsageDescription`
     - `NSMicrophoneUsageDescription`
     - `NSPhotoLibraryUsageDescription`
     - `NSPhotoLibraryAddUsageDescription`
   - 保持默认严格 ATS；仅在 `#if DEBUG` 编译条件下启用 `webView.isInspectable = true`，Release 构建严禁开启 Web Inspector。
4. **性能与资源管理**：
   - `WKWebView` LRU 实例池上限不超过 **3** 个实例，收到系统内存警告时自动释放非活跃实例并保留 `lastURL`。
   - 原生主线程零阻塞：所有磁盘数据清理（`removeData` / `remove(forIdentifier:)`）与网络状态监测均采用异步机制；临时下载目录在分享完成或下次启动时自动清理过期文件。

---

## 6. 可量化验收标准 (Quantified Acceptance Criteria: AC-01 ~ AC-15)

QA 与代码审计人员须依据下表对源码、`project.yml`、GitHub Actions Workflow、单元测试与本地预检脚本进行客观逐项核验：

| 编号 | 关联需求 | 可量化验收标准 | 客观验证方式 |
| :--- | :--- | :--- | :--- |
| **AC-01** | 合规红线 / FR-05 | 全部 Swift 源码中 **0 处** `customUserAgent` / `applicationNameForUserAgent` 赋值、**0 处** `WKUserScript` / `addUserScript` 注入、**0 处** `evaluateJavaScript` 页面篡改、**0 处** `UIWebView` 或 macOS 私有/桌面框架引用。 | `scripts/verify-ios-project.ps1` 合规套件零错误 + 源码静态检索验证。 |
| **AC-02** | FR-01 / FR-10 | 默认门户常量严格为 `https://antigravity.google.com/` 与 `/remote`；URL 校验器对合法 `https://antigravity.google.com/r/<id>?p=c%2F<cid>` 返回通过，对 `http://`、`javascript:` 或非 `antigravity.google.com` 域名 100% 拒绝；`Info.plist` 不存在 `NSAllowsArbitraryLoads = true`。 | `XCTest` URL 校验单元测试全通过 + `Info.plist` XML 检查。 |
| **AC-03** | FR-01 / FR-08 | 导航策略路由器对 `antigravity.google.com` 及 Google Auth/SSO 域名判定为容器内加载，对 `antigravity.google` 文档域、`admin.google.com`、`gemini.admin.google.com` 及第三方外链判定为交由 `SFSafariViewController` 打开。 | `XCTest` 导航策略单元测试覆盖所有正反例并通过。 |
| **AC-04** | FR-02 | 原生主题色资产与令牌定义精确匹配 live GM3 色值（Dark `#131314`/`#1F1F1F`/`#282A2C`/`#A8C7FA`，Light `#FFFFFF`/`#F8F9FC`/`#E9EEF6`/`#0B57D0`）；WebView 容器通过 KVO 观察 `themeColor` 更新 `underPageBackgroundColor` 与外框底色；顶栏支持折叠/展开状态切换。 | 源码审查 + `Assets.xcassets` 检查 + UI 状态单元测试。 |
| **AC-05** | FR-03 | 每个 `AccountProfile` 持有唯一 `UUID`，管理器内部存在 `@MainActor` `[UUID: WKWebsiteDataStore]` 缓存字典避免重复实例化；支持创建、编辑、清除缓存（仅 Disk/Memory Cache）、清除会话（`allWebsiteDataTypes`）与安全删除（含先释放 WebView/缓存引用再调用 `WKWebsiteDataStore.remove(forIdentifier:)` 的完整时序）。 | 源码审查 + `XCTest` Profile 增删改查/持久化及孤立 Store 识别测试通过。 |
| **AC-06** | FR-04 | `WKWebView` 池严格实施 LRU 上限（2–3 个实例），超出上限或触发内存警告时按最久未用顺序淘汰非活跃实例并持久化其 `lastURL`；支持每账号独立起始页与书签 CRUD。 | `XCTest` LRU 池淘汰顺序、上限约束与书签持久化单元测试全通过。 |
| **AC-07** | FR-05 / FR-06 | 登录阻断检测器仅基于 URL/Title（零 DOM 操作）识别 `accounts.google.com` 拒绝路径（如 `/deniedsigninrejected`、`/v3/signin/rejected`、`disallowed_useragent`）并触发无侵入回退横幅；一键「安全 Safari 模式」指向官方 `https://accounts.google.com/AccountChooser?continue=...`；同时提供「在 Safari 中打开」与 Web Push 透明说明。 | `XCTest` 登录阻断检测与 `AccountChooser` URL 构造测试通过 + 源码审查。 |
| **AC-08** | FR-07 | 每个账号支持持久化切换 `preferredContentMode`（`.mobile` / `.desktop`）；开启 `allowsBackForwardNavigationGestures = true`；顶栏提供显式刷新按钮，且默认未向 `webView.scrollView` 挂载常驻 `UIRefreshControl`。 | 源码审查 + `XCTest` 偏好持久化测试。 |
| **AC-09** | FR-08 | 完整实现 `WKUIDelegate`：`createWebViewWith` 对授权弹窗用传入 `configuration` 创建模态子 `WKWebView` 并实现 `webViewDidClose(_:)`；实现 `alert`/`confirm`/`prompt` 且所有路径均保证唯一一次回调 `completionHandler`；实现 `WKDownloadDelegate`，对文件名进行 `lastPathComponent` 清洗并调起 `UIActivityViewController`。 | 源码审查 + 文件名清洗及弹窗路由 `XCTest` 单元测试通过。 |
| **AC-10** | FR-09 | `requestMediaCapturePermissionFor` 仅对 `https://antigravity.google.com` 返回 `.prompt`，其余域名一律返回 `.deny`；实现 `webViewWebContentProcessDidTerminate(_:)` 自动重载且具备「30 秒内最多 2 次」防死循环熔断逻辑；集成 `NWPathMonitor` 离线状态感知；`webView.isInspectable` 仅包裹在 `#if DEBUG` 内。 | `XCTest` 媒体权限源校验与崩溃重载熔断计数器测试通过 + 源码审查。 |
| **AC-11** | FR-10 | 设置页内置 Remote Control 桌面端与 CLI（`/remote-control`、`agy --remote-control`、`agy remote-control start`）配置指南及一键复制功能；快捷跳转面板支持剪贴板粘贴与合法性校验。 | 源码审查 + 引导文案/命令校验测试。 |
| **AC-12** | NFR-3 / FR-12 | 物理 `Info.plist` 为合法 XML 且包含全部必需基础键及 4 项非空 `NS*UsageDescription`（Camera、Microphone、PhotoLibrary、PhotoLibraryAdd）；工程 **0 个** 付费 Apple Developer 专属 Entitlements、**0 个** 第三方依赖包；`AppIcon` 包含有效 `1024×1024` PNG（IHDR 字节校验通过）。 | `scripts/verify-ios-project.ps1` Info.plist 与 Assets 套件零错误通过。 |
| **AC-13** | FR-11 / NFR-1 | `project.yml` 声明 `minimumXcodeGenVersion: "2.42.0"`、`iOS: "17.0"`、`SWIFT_VERSION: "5.0"`、`SWIFT_STRICT_CONCURRENCY: minimal`、独立 `application` 与 `bundle.unit-test` Target 及共享 `schemes`；`.gitignore` 排除 `*.xcodeproj/` 与证书产物；仓库内无提交的 `.xcodeproj`。 | `project.yml` 审查 + `scripts/verify-ios-project.ps1` 工程套件通过。 |
| **AC-14** | FR-11 | `.github/workflows/ios-build.yml` 锁定 `runs-on: macos-15`、`HOMEBREW_NO_AUTO_UPDATE=1`、动态 `simctl` UDID 选机执行 `xcodebuild test`；默认未签名构建使用 `-sdk iphoneos` + `generic/platform=iOS` + `lipo -info` `arm64` 校验 + `Payload/` `.ipa` + `.sha256`；可选签名构建通过 `env:` 检测 Secrets（零 `if:` 直接引用 `secrets.`）、兼容 Xcode 16 双路径 Profile 及 `if: always()` 清理钥匙串。 | Workflow 静态审查 + `scripts/verify-ios-project.ps1` Actions 审计套件零错误通过。 |
| **AC-15** | FR-12 | 在无 Mac 的 Windows PowerShell 5.1 环境下执行 `powershell -ExecutionPolicy Bypass -File scripts/verify-ios-project.ps1 -Strict` 全部 7 个套件返回 `[PASS]`，退出码为 `0`，且所有 `XCTest` 测试目标在 GitHub Actions 模拟器运行中 100% 通过。 | Windows 本地运行 `verify-ios-project.ps1 -Strict` 退出码 `0` + CI 运行记录验证。 |
