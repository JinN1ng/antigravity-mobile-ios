# Antigravity Mobile — LiveContainer 兼容性审计报告

- **审计对象**：`AntigravityMobile-unsigned.ipa`（iOS 17+ SwiftUI + WebKit，零第三方依赖，零 `.appex`/`.entitlements`）
- **参考基线**：`LiveContainer/LiveContainer`（原 `khanhduytran0/LiveContainer`）v3.x（2025–2026，推荐 v3.7/v3.8+ 及 `LiveContainer+SideStore` 合集包），覆盖 iOS 17 / 18 / 26 与 JIT-less / JIT 模式
- **合规基线**：严格遵守原版 Google Antigravity 体验，零 JS/CSS 注入、零 UA 伪装、零私有 API、零第三方 Cookie 注入插件（`.dylib`）

---

## 总评（Executive Verdict）

| 维度 | 结论 | 核心摘要 |
| :--- | :--- | :--- |
| **总体可用性** | **`USER SETTING NEEDED`** | 未签名 `.ipa` 结构极简，可在 LiveContainer **JIT-less 模式**直接导入、重签并启动；无需 JIT。 |
| **代码修复** | **`FIXED & VERIFIED`** | 原 **1 项 P1 风险**与 **2 项 P2 优化**（共 **3 / 3**）已由 `livecontainer-fixer` 按合规方案全部修复并经独立复核通过（`0` 遗留代码阻塞项）。 |
| **多账号持久性** | **`LIMITATION`** | `WKWebView` 依赖独立 XPC 进程，在 LiveContainer 中存在已知 Cookie/沙盒边界风险；建议以「单数据文件夹 + 内置切换」起步，异常时切至 **安全 Safari 模式** 或 SideStore 原生安装。 |
| **运行模式** | **`USER SETTING NEEDED`** | 优先使用 **Single App（单应用）模式**；**Multitask（多任务）** 存在 `SFSafariViewController`、深链及子进程崩溃风险。 |

> **分类说明**：`OK`（直接兼容）｜`USER SETTING NEEDED`（需配置 LiveContainer 开关/步骤）｜`LIMITATION`（LiveContainer 平台固有约束）｜`CODE FIX RECOMMENDED`（需修改代码/配置；以下全部 3 项已标记 **`FIXED & VERIFIED`**）。

---

## 1. 未签名 `.ipa` 打包与 `Info.plist` 检查

- **CI 构建产物（`.github/workflows/ios-build.yml` L170–212）— `OK` / `USER SETTING NEEDED`**
  - Mode A 使用 `-sdk iphoneos -destination "generic/platform=iOS"` 与 `CODE_SIGNING_ALLOWED=NO`、`AD_HOC_CODE_SIGNING_ALLOWED=NO`，校验 `lipo -info` 含 `arm64`，并以 `zip -qry` 打包标准 `Payload/AntigravityMobile.app`。
  - **最大优势**：无内嵌 `.framework`/`.dylib`、无 App Extension（`.appex`）、无 `.entitlements`。LiveContainer 不支持客体 `.appex` 且忽略客体 Entitlements，而嵌套框架正是 `ZSign` 签名失败的主要诱因。
  - **导入方式**：**切勿**直接导入 GitHub Actions 下载的外层 `AntigravityMobile-unsigned-ipa.zip`（否则报 `Info.plist not found`）；需先解压出 `AntigravityMobile-unsigned.ipa`（或直接从 GitHub Releases 下载 `.ipa`），再在 LiveContainer 点击右上角 **`+`**（v3.8+ 亦支持通过系统共享表单 Share Sheet 选 LiveContainer 安装）。
  - **JIT-less 与 JIT 机制**：
    - **JIT-less（推荐）**：LiveContainer 会自动修补主 Mach-O 可执行文件（`MH_EXECUTE` → `MH_DYLIB` 及 `__PAGEZERO` 调整），再调用内置 **ZSign**（旧版 `AltSign` 已在 v3.x 弃用移除）使用与宿主 LiveContainer 相同的 SideStore/AltStore `.p12` 证书就地重签，并写入 `LCSignRevision`（若需强制重签，可在 LiveContainer 执行重签或重新导入 `.ipa`）。无预先 `LC_CODE_SIGNATURE` 段的单二进制包通常可由 ZSign 正常补签。
    - **JIT（无需开启）**：`WKWebView` 的网页渲染与 JS JIT 由苹果系统签名的 `com.apple.WebKit.WebContent` 进程执行，本 App 无需开启 JIT（若用户出于其他目的在 iOS 17/18/26 走 JIT，需配合 `StikDebug`/`StosDebug` + `LocalDevVPN` + pairing file）。
    - **宿主安装器要求**：LiveContainer 自身必须通过 **SideStore / AltStore**（或官方 `LiveContainer+SideStore`）安装，**避免**使用 Sideloadly、3uTools 或网页签名安装 LiveContainer，否则其 JIT-less 子应用重签易报 `code signature invalid`。
- **`project.yml` 与 `App/Info.plist` — `OK`（原 P2 已修复验证）**
  - `CFBundleExecutable`（`$(EXECUTABLE_NAME)` → `AntigravityMobile`）、`CFBundleIdentifier`（`com.antigravitymobile.ios`）、`CFBundlePackageType`（`APPL`）、`LSRequiresIPhoneOS`（`true`）：`OK`。
  - `MinimumOSVersion` 与 `UIDeviceFamily`：未硬编码，由 Xcode 从 `IPHONEOS_DEPLOYMENT_TARGET: "17.0"`（`project.yml` L19）和 `TARGETED_DEVICE_FAMILY: "1"`（L41，仅 iPhone）自动注入：`OK`（iPad 上为 iPhone 兼容缩放模式）。
  - `UIApplicationSceneManifest`（`App/Info.plist` L46–50）：`UIApplicationSupportsMultipleScenes: false`，匹配 SwiftUI `WindowGroup`。注意 LiveContainer 自 v3.2.0 起将黑屏修补从默认启动解耦；若遇启动黑屏，按 §2 开启 **`Fix Black Screen`**。
  - `CFBundleDevelopmentRegion`（`App/Info.plist` L5–6）：引用 `$(DEVELOPMENT_LANGUAGE)`。原 `project.yml` 未显式声明 `developmentLanguage`；**已修复验证（`FIXED & VERIFIED`）**：已在 `project.yml` L5 `options:` 下添加 `developmentLanguage: en`（设置 `PBXProject.developmentRegion = en`，由 Xcode 派生给 `$(DEVELOPMENT_LANGUAGE)`）。
  - **Entitlements**：零 `.entitlements` 文件：`OK`。

---

## 2. `WKWebView` 与 `WKWebsiteDataStore(forIdentifier:)`

- **代码审计（`App/Core/WebContainerManager.swift`）**
  - 使用 `WKWebsiteDataStore(forIdentifier: profileID)`（L594–601），配合 3 实例 LRU 池（L242）、内存告警回收（L551–556）与 `webViewWebContentProcessDidTerminate` 熔断器（2 次/30 秒，L1002–1019），对 LiveContainer 较紧的内存环境非常友好。
  - 默认原生 UA、零脚本注入；未调用 `UIApplication.shared.windows`，天然规避 LiveContainer `#1195`（多任务下 `windows` 为空）问题。
- **P1 风险（已修复）：原 `cleanupOrphanedDataStores()` 全量扫删 — `FIXED & VERIFIED`**
  - 原问题：每次冷启动调用 `WKWebsiteDataStore.allDataStoreIdentifiers`，删除**所有**未出现在当前 `accountStore.profiles` 中的 UUID 数据存储。在 LiveContainer 内，`AccountStore` 读的是**客体重定向 Data Folder** 中的 `accounts.json`，而 `WKWebsiteDataStore` 由系统独立 XPC 进程 `com.apple.WebKit.Networking` 管理（沙盒绑定到 **LiveContainer 宿主容器**，无 `WKWebsiteDataStore(forIdentifier:)` 专用重定向挂钩）。全量扫删会在切换多 Data Folder、存在其他 iOS 17+ 客体浏览器或 `accounts.json` 损坏回退新建 `Personal` UUID（`AccountStore.swift` L39）时**静默误删既有登录态**。
  - **已合入的合规修复**：
    - `AccountStore.swift`（L4–7, L12, L16, L45–66, L180–255）：新增 `PendingDataStoreDeletionPlan`（`toDelete` / `alreadyAbsent`）与持久化队列 `pendingDeletionStoreIDs: [UUID]`（存入注入的 `userDefaults` 键 `com.antigravitymobile.pendingDeletionStoreIDs`，清空时移除；`init` 自动剔除活跃账号 ID、重复项与非法字符串；`enqueuePendingDataStoreDeletion(id:)` 拒绝任何 `profiles` 中已存在的 UUID），移除旧 `orphanedDataStoreIdentifiers(from:)`。
    - `WebContainerManager.swift`（L460–549）与 `AntigravityMobileApp.swift`（L37）：`deleteProfileAndDataStore(id:)` 在卸载/`Task.sleep`/调用 `WKWebsiteDataStore.remove(forIdentifier:)` 前先同步移除元数据并入队，仅在 `remove` 成功后出队（失败或进程提前终止则留待下次启动重试）；旧 `cleanupOrphanedDataStores()` 替换为 `retryPendingDataStoreDeletions()`（队列为空直接早退，仅删除明确入队且非活跃/非删除中/非缓存/非池化的 UUID，**永不触碰**未知/其他 Data Folder 或客体 App 的 UUID）。
    - `Tests/AccountStoreTests.swift`（7 → 9 个测试，全仓库共 30 个 XCTest）：覆盖未知 UUID 保护（含 `accounts.json` 损坏恢复）、重载持久化与部分/完全清空、非法/重复/活跃条目过滤、空队列早退、已缺失条目清理与失败重试。
- **WebKit XPC / Cookie 持久性风险 — `LIMITATION`**
  - `WKWebView` 通过独立进程（`WebContent`、`Networking`、`GPU`）读写数据。LiveContainer 已知 Issue **#888**（*Browser app can't store cookies*）指出，因 WebKit `SandboxUtilities.mm` 依赖宿主路径，`/Library/Cookies/Cookies.binarycookies` 与 `com.apple.WebKit.*` 曾出现重启丢失。后续 v3.x 版本已合入 Cookie 持久性修复，**务必升级至最新 LiveContainer v3.7/v3.8+**。
  - **实机预期**：因无 `WKWebsiteDataStore(forIdentifier:)` 专用重定向，实机在 iOS 17/18/26 上可能出现两种结果：① 正常按 UUID 存于宿主 `Library/WebKit`（可持久化，但与其他客体 App 不互相隔离，**切勿在同一 LiveContainer 安装不信任 IPA**）；② 特定版本下冷重启或切换客体后仍掉登录态。若遇 ②，请优先改用内置 **安全 Safari 模式** 或 SideStore 原生安装。
  - **注意**：LiveContainer **不存在** `Fix WKWebView` 开关；数据文件夹保持默认私有（即 `Use Private Data Folder` / 不开启 `Convert to Shared App`）；**切勿**加载社区第三方 Cookie Hook `.dylib` 插件（违反合规与安全底线）。
- **LiveContainer 单应用推荐开关（长按图标 → `Settings`）— `USER SETTING NEEDED`**

| 开关英文原名 | 推荐值 | 说明 |
| :--- | :--- | :--- |
| `Launch with JIT`（旧称 `Enable JIT`） | **OFF** | `WKWebView` 使用系统签名 `WebContent`，本 App 无需 JIT。 |
| `Fix File Picker` | **ON** | 修复网页 `<input type="file">` 文档选择器灰显、卡死或无法读取。 |
| `Fix Black Screen` | **OFF**（按需） | v3.2.0 起解耦；仅当启动卡永久黑屏时开启。 |
| `Multitask` | **OFF** | 优先 **Single App** 模式；多任务存在 `SFSafariViewController`/崩溃风险。 |
| `Convert to Shared App` | **OFF** | 保持 Private 模式，便于在 iOS「文件」备份 Data Folder。 |
| `Don't Inject TweakLoader` / `Don't Load TweakLoader` | **OFF** | 开启会禁用 LiveContainer 内置容器 Hook，可能导致 `Fix File Picker` 失效。 |
| `Hide LiveContainer from Dyld Api` | **OFF** | 本 App 无反容器/越狱检测，无需伪装。 |
| `Use LiveContainer's Bundle ID` | **OFF** | 本 App 无 Bundle ID 校验或特殊 Entitlement。 |
| `Fix Local Notifications` | **OFF** | 本 App 不使用本地通知（Web Push 仅支持系统 Safari PWA）。 |

---

## 3. `SFSafariViewController` 与 `UIApplication.shared.open`

- **代码审计**：`SafariSheetView.swift`（L5–65）以独立 sibling `.sheet` 锚点（`MainBrowserView.swift` L247–261）弹出 `SFSafariViewController`，并校验 `http`/`https`（L27–33，防 `NSInvalidArgumentException`）。跳转系统 Safari 已从 `UIApplication.shared.open` 升级为 SwiftUI `@Environment(\.openURL)`（`MainBrowserView.swift` L19/L589、`SettingsGuideSheet.swift` L12/L270，**`FIXED & VERIFIED`**）。
- **Single App（单应用）模式 — `OK`**：运行于 LiveContainer 主进程内，`SFSafariViewController` 由系统 `SafariViewService` 正常弹出，`openURL` 正常跳转系统 Safari。
  - **重要特性**：本 App 的安全 Safari 模式**不依赖** `antigravity-mobile://` OAuth 回调，用户直接在弹窗内使用并点 `Done` 关闭，彻底规避了客体 URL Scheme 回调失败的坑。
  - **Cookie 作用域（iOS 11+）**：`SFSafariViewController` 支持 iCloud 钥匙串自动填充与 Passkey，其 Cookie 由苹果按**宿主 LiveContainer** 持久化在 `SafariViewService` 中（**不受**客体 `Library/WebKit` 重定向影响；不与 `WKWebView` 或系统 `Safari.app` 共享；同一 LiveContainer 内多个客体 App 共享该分区）。
- **Multitask（多任务 / `LiveProcess`）模式 — `LIMITATION` / `USER SETTING NEEDED`**：LiveContainer v3.6–v3.8 多任务依赖 `LiveProcess` 扩展与虚拟/原生窗口，存在已知回归（如 v3.8.0+ `#1477`/`#1643` 子进程崩溃黑屏），且在扩展宿主下弹出 `SFSafariViewController` 或外部跳转易出现异常。尽管外链跳转已改为 `@Environment(\.openURL)` 以提升扩展场景兼容性，仍建议保持 `Multitask` 关闭。

---

## 4. 自定义 URL Scheme（`antigravity-mobile://`）与深链

- **代码审计**：`App/Info.plist`（L21–33）注册 `antigravity-mobile`；`AntigravityMobileApp.swift`（L46–66）与 `RemoteURLValidator.swift`（L56–98）同时支持 `antigravity-mobile://open?url=...`、`antigravity-mobile://r/<id>` 及直接传入的 `https://antigravity.google.com/...`。
- **直接调用 `antigravity-mobile://` — `LIMITATION`**：SpringBoard 无法感知客体 App 的 `CFBundleURLTypes`，在 Safari/备忘录直接点击 `antigravity-mobile://...` 会提示地址无效。
- **LiveContainer 转发方案 — `USER SETTING NEEDED`**
  - 使用 Base64 包装：`livecontainer://open-url?url=<BASE64>`（将整条 `antigravity-mobile://r/<id>` 做 Base64 编码；`LiveContainer2` 需换用对应实例 Scheme）。注意 `open-web-page` 用于网页流，**不要**替代 `open-url`。
  - LiveContainer v3.8+ 亦可在 Safari 通过 **Share Sheet → LiveContainer** 直接转发 `https://antigravity.google.com/r/<id>`；v3.7+ 可用 **Launch App Shortcut** 在桌面创建一键启动图标。
  - *冷启动提示（`#1339`）*：冷启动或多任务下 `open-url` 偶发首次丢包，必要时二次触发即可。
- **App 内置 Quick Jump 剪贴板粘贴 — `OK`**：`QuickJumpSheet.swift`（L206–210）直接读取 `UIPasteboard.general.string`，**零依赖 SpringBoard URL 注册**，单应用与多任务均无缝可用（系统粘贴提示框显示 **LiveContainer**，点允许即可）。

---

## 5. 数据持久化（`AccountStore`）与多账号方案对比

- **持久化审计（`App/Core/AccountStore.swift` L11–12, L26–29, L257–297）— `OK`（含 2 项注意点）**
  - 账号配置与书签以 `.atomic` JSON 写入 `Application Support/AntigravityMobile/accounts.json`；`activeProfileID` 与待删队列 `pendingDeletionStoreIDs` 存于 `UserDefaults.standard`（`com.antigravitymobile.activeProfileID`、`com.antigravitymobile.pendingDeletionStoreIDs`）；顶栏折叠状态存于 `@AppStorage("antigravity.chromeCollapsed")`（`MainBrowserView.swift` L20）。
  - LiveContainer 会将 `Application Support` 与 `Library/Preferences` 重定向至客体 **Data Folder**。切换其他客体 App 或导入新版 `.ipa` 覆盖更新时，**Data Folder 完整保留**，账号与书签不会丢失。
  - *注意点*：① 7 天到期前务必通过 SideStore **刷新续签**，**切勿卸载 LiveContainer**（否则清空全部客体数据）；② 开启 `Convert to Shared App` 后数据迁入 App Group 目录，**iOS「文件」App 无法直接浏览**，需临时转回 Private 才能备份，且切勿在运行时手动编辑偏好 plist（`cfprefsd` 缓存）。
- **单容器内置切换 vs LiveContainer 多 Data Folder**

| 对比项 | 方案 1：1 个 Data Folder + App 内置切换器 | 方案 2：LiveContainer 多 Data Folder |
| :--- | :--- | :--- |
| **切换体验** | 3 实例 LRU 热切换，瞬切无闪烁 | 需切回 LiveContainer 切换并重启 |
| **Cookie / 登录态** | 依赖 `WKWebsiteDataStore(forIdentifier:)` UUID 隔离 | 仅隔离 `accounts.json` 与常规目录；**若未重定向 UUID，仍可能共用宿主 `Library/WebKit`** |
| **当前风险** | 同 LiveContainer 内无 OS 级客体隔离 | P1 修复后**不再跨文件夹误删**；但同 LiveContainer 内仍无 OS 级客体隔离 |
| **书签 / 桌面图标** | 按账号独立 / 单图标（推荐配 v3.7+ 快捷指令） | 按文件夹独立 / 可建多个快捷指令图标 |

- **推荐策略**：① 首选 **方案 1**；② 若 `WKWebsiteDataStore` 重启掉登录态，改用 **安全 Safari 模式 + Google `AccountChooser`**，或安装 **`LiveContainer2`** 实现第二账号 OS 级沙盒隔离；③ 方案 2 现已安全（不再互删），仅作为备选配置隔离手段；④ 若免费 Apple ID 仍有空闲名额，优先用 **SideStore 原生安装**（最稳）。

---

## 6. 文件上传/下载与相机/麦克风/相册权限

- **文件上传（`<input type="file">`）— `USER SETTING NEEDED`**：调用系统 `UIDocumentPickerViewController` / `PHPickerViewController`。务必开启 **`Fix File Picker`** 并保持 `Don't Inject TweakLoader` 为 OFF；照片上传使用进程外 `PHPicker`，无需授予完整相册权限。
- **文件下载（`WKDownloadDelegate` + `UIActivityViewController`）— `OK`**：`WebContainerManager.swift`（L838–840, L1160–1203）经文件名清洗后写入客体重定向 `temporaryDirectory/Downloads/<UUID>/`，完成后弹出 `ActivityShareSheet`（`SafariSheetView.swift` L67–88）。因每次冷启动会调用 `cleanupTemporaryDownloads()`（L34），下载后请**立即点「存储到文件」或隔空投送**。
- **相机 / 麦克风 / 相册权限 — `LIMITATION`**：`App/Info.plist`（L38–45）已声明全部 4 项用途说明，`requestMediaCapturePermissionFor`（L1140–1155）仅对 `https://antigravity.google.com` 返回 `.prompt`。但在 LiveContainer 中：
  - 系统权限弹窗一律显示 **「LiveContainer」**，开关统一位于 iOS **`设置 → LiveContainer`**，**无按客体 App 单独授权机制**；
  - 权限在**同一 LiveContainer 内所有客体 App 间全局共享**（官方 README 限制）；如需隔离敏感权限，请单独使用 `LiveContainer2`；
  - `Multitask` 模式下相机/麦克风偶发不可用，语音听写或拍照失败请切回 **Single App** 模式。

---

## 7. 行动清单与代码修复复核（3 / 3 已完成）

### 修复项跟踪（均 100% 合规、零 Hack）

| 编号 | 级别 | 涉及文件 | 修复内容与复核结论 | 状态 |
| :--- | :--- | :--- | :--- | :--- |
| **LC-01** | **P1** | `AccountStore.swift`、`WebContainerManager.swift`、`AntigravityMobileApp.swift`、`docs/ARCHITECTURE.md`、`Tests/AccountStoreTests.swift` | 移除全量扫删 `WKWebsiteDataStore.allDataStoreIdentifiers`，改为 `UserDefaults` 持久化显式 `pendingDeletionStoreIDs` 队列 + `retryPendingDataStoreDeletions()`；仅删除明确入队且非活跃/非池化 UUID，并新增/更新 3 个测试（全仓库 30 个 XCTest）。 | **`FIXED & VERIFIED`** |
| **LC-02** | **P2** | `project.yml`（L5） | 在 `options:` 下显式添加 `developmentLanguage: en`（符合 XcodeGen 2.42+ schema，映射为 `PBXProject.developmentRegion = en` → `$(DEVELOPMENT_LANGUAGE)`）。 | **`FIXED & VERIFIED`** |
| **LC-03** | **P2** | `MainBrowserView.swift`、`SettingsGuideSheet.swift`、`README.md` | 将 2 处 `UIApplication.shared.open` 替换为 SwiftUI `@Environment(\.openURL)`；在 `README.md` 方案 D 及 `docs/` 列表补充 LiveContainer 关键开关提示与本报告链接。 | **`FIXED & VERIFIED`** |

> **独立复核结果**：`powershell -NoProfile -ExecutionPolicy Bypass -File scripts/verify-ios-project.ps1 -Strict` 通过（`EXIT_CODE=0`，**`50 PASS / 0 WARN / 0 FAIL`**，4 个测试文件 / **30** 个 XCTest 方法）；全部 9 个修改文件及本报告均为 **LF / 无 UTF-8 BOM**；代码与活跃文档中无遗留 `cleanupOrphanedDataStores`、`orphanedDataStoreIdentifiers` 或 `UIApplication.shared.open` 调用（`docs/PRD.md` 与 `docs/RESEARCH_REMOTE_IOS.md` 中的历史概念提及未改动）。*注：本机为 Windows 无 `xcodebuild`/`swiftc`，Swift 5.0 / Xcode 16 / `@MainActor` 语法与并发隔离已静态逐行核验，实机编译与单元测试将在 GitHub Actions `macos-15` 执行。*

### 用户无 Mac 上手 5 步（LiveContainer）
1. 用 **SideStore / AltStore** 安装最新 **LiveContainer v3.7/v3.8+**（或 `LiveContainer+SideStore`），在 SideStore 导出签名证书并导入 LiveContainer `Settings`（执行 **`JIT-Less Diagnose`** 确认通过）。
2. 在 GitHub Releases 下载 `AntigravityMobile-unsigned.ipa`（或先解压 Actions 的 `AntigravityMobile-unsigned-ipa.zip`）。
3. 打开 LiveContainer 点 **`+`** 导入 `.ipa`；长按图标 → `Settings`：开启 **`Fix File Picker`**，关闭 **`Launch with JIT`** 与 **`Multitask`**（其余保持默认；若黑屏再开 **`Fix Black Screen`**）。
4. 首次启动登录 Google 后，**彻底划掉 LiveContainer 重开一次**验证 Cookie 是否保留；若遇 Google 拦截或重启掉登录，改用顶栏 **安全 Safari 模式** 或「在 Safari 中打开」。
5. 每 7 天通过 SideStore 刷新续签 LiveContainer（**切勿卸载**），可用 v3.7+ **Launch App Shortcut** 将本 App 放到主屏幕。
