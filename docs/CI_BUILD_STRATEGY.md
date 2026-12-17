# Antigravity Mobile (iOS) — No-Mac CI/CD & Build Strategy

> **Scope:** Phase 1 Build & CI/CD Engineering specification for building, testing, packaging, and sideloading **Antigravity Mobile** (native iOS 17+ SwiftUI app) from a **Windows development machine with no Mac**, using **XcodeGen + GitHub Actions macOS runners**.
> **Policy Alignment:** Enforces strict Apple/Google compliance — zero User-Agent spoofing, zero DOM/JS page tampering, zero private iOS APIs, and zero bypassed signing/security controls.

---

## 1. No-Mac iOS Project Generation (XcodeGen 2.x)

### 1.1 Why XcodeGen Instead of Committing `.xcodeproj`
Hand-authoring or editing `project.pbxproj` on Windows is fragile: every file requires deterministic 24-character hex UUIDs across `PBXBuildFile`, `PBXFileReference`, `PBXGroup`, and `PBXSourcesBuildPhase` sections. A single mismatched reference breaks `xcodebuild` on macOS.

**Decision:** Commit a declarative `project.yml` specification to Git and generate `AntigravityMobile.xcodeproj` cleanly on every GitHub Actions macOS run via **XcodeGen 2.x** (`minimumXcodeGenVersion: "2.42.0"`). Do **not** commit `*.xcodeproj` to Git (list it in `.gitignore`) so `project.yml` remains the single source of truth.

### 1.2 XcodeGen 2.x Best Practices for iOS 17 + SwiftUI

| Concern | Recommended Configuration | Rationale |
| :--- | :--- | :--- |
| **XcodeGen Version** | `minimumXcodeGenVersion: "2.42.0"` | Stable 2.x release installed via Homebrew on `macos-15`. |
| **Deployment Target** | `iOS: "17.0"` (project + target level) | Unlocks `WKWebsiteDataStore(forIdentifier:)`, `@Observable`, modern SwiftUI APIs. |
| **Swift Language Mode** | `SWIFT_VERSION: "5.0"` on Xcode 16's Swift 6 compiler (`SWIFT_STRICT_CONCURRENCY: minimal`) | Compiles with full Swift 5.9/5.10/6.0 language features (`@Observable`, structured concurrency) while avoiding brittle Swift 6 strict-sendability build breaks on `WKNavigationDelegate`/`WKUIDelegate` bridging during no-Mac iteration. Code should still be written `@MainActor`-clean. |
| **Info.plist Strategy** | App target: explicit physical `Info.plist` (`INFOPLIST_FILE`, `GENERATE_INFOPLIST_FILE: NO`). Test target: `GENERATE_INFOPLIST_FILE: YES`. | Keeping a static XML `Info.plist` in Git lets our Windows PowerShell pre-flight script validate XML and privacy keys locally, and prevents XcodeGen's `info:` block from silently regenerating/clobbering keys. |
| **Assets (`Assets.xcassets`)** | Placed inside app `sources` root; `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`, `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME: AccentColor`. | XcodeGen auto-wires `.xcassets` into the Resources build phase. Use iOS 17+ single-size universal `1024x1024` PNG in `AppIcon.appiconset`. |
| **Device Family** | `TARGETED_DEVICE_FAMILY: "1"` (iPhone) or `"1,2"` (Universal; Architect to lock). | Prevents unintended iPad layout assumptions if iPhone-first. |
| **Unit Test Target** | `type: bundle.unit-test` with `dependencies: - target: <AppTarget>` | XcodeGen automatically configures `TEST_HOST` and `BUNDLE_LOADER`, enabling `@testable import <AppTarget>`. |
| **Shared Scheme** | Explicit top-level `schemes:` block (`test.targets` + `gatherCoverageData: true`; or target-level `scheme.testTargets`) | Guarantees `xcodebuild test -scheme <AppName>` works deterministically on headless CI without opening Xcode GUI. |

### 1.3 Reference `project.yml` Blueprint (Schema Contract)
*(Exact target names, directory layout, bundle ID, and `Info.plist` path will be locked by the Architect in Phase 2 before creating `project.yml`.)*

```yaml
name: AntigravityMobile
options:
  minimumXcodeGenVersion: "2.42.0"
  bundleIdPrefix: com.antigravity.mobile   # Placeholder; Architect locks final ID
  deploymentTarget:
    iOS: "17.0"
  createIntermediateGroups: true
  xcodeVersion: "16.0"

configs:
  Debug: debug
  Release: release

settings:
  base:
    SWIFT_VERSION: "5.0"
    SWIFT_STRICT_CONCURRENCY: minimal
    IPHONEOS_DEPLOYMENT_TARGET: "17.0"
    MARKETING_VERSION: "1.0.0"
    CURRENT_PROJECT_VERSION: "1"
    ENABLE_USER_SCRIPT_SANDBOXING: YES

targets:
  AntigravityMobile:
    type: application
    platform: iOS
    deploymentTarget: "17.0"
    sources:
      - path: AntigravityMobile
        excludes:
          - "**/*.md"
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.antigravity.mobile
        INFOPLIST_FILE: AntigravityMobile/Resources/Info.plist
        GENERATE_INFOPLIST_FILE: NO
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
        ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME: AccentColor
        TARGETED_DEVICE_FAMILY: "1"
        SUPPORTS_MACCATALYST: NO
        SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD: NO
        CODE_SIGN_STYLE: Manual
        CODE_SIGN_IDENTITY: ""
        DEVELOPMENT_TEAM: ""
        ENABLE_PREVIEWS: YES

  AntigravityMobileTests:
    type: bundle.unit-test
    platform: iOS
    deploymentTarget: "17.0"
    sources:
      - path: AntigravityMobileTests
    dependencies:
      - target: AntigravityMobile
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.antigravity.mobile.tests
        GENERATE_INFOPLIST_FILE: YES
        CODE_SIGN_STYLE: Manual
        CODE_SIGN_IDENTITY: ""
        DEVELOPMENT_TEAM: ""

schemes:
  AntigravityMobile:
    build:
      targets:
        AntigravityMobile: all
        AntigravityMobileTests: [test]
    run:
      config: Debug
    test:
      config: Debug
      gatherCoverageData: true
      targets:
        - AntigravityMobileTests
    archive:
      config: Release
```

### 1.4 `.gitignore` & Architect Handoff Contract
- **`.gitignore` must exclude:** `*.xcodeproj/`, `*.xcworkspace/`, `build/`, `DerivedData/`, `Payload/`, `*.ipa`, `*.xcarchive`, `*.xcresult`, `*.p12`, `*.mobileprovision`, `ExportOptions.plist`, `.DS_Store`.
- **Architect Handoff Lock List (required before Phase 2 implementation):**
  1. Final project & scheme name (e.g., `AntigravityMobile`)
  2. Final Bundle Identifier (reverse-DNS, e.g., `com.antigravity.mobile`)
  3. Exact source root paths for app sources, `Info.plist`, `Assets.xcassets`, and unit tests
  4. `TARGETED_DEVICE_FAMILY` (`"1"` vs `"1,2"`) and required `Info.plist` privacy/ATS keys
  5. Optional `.entitlements` file path (none required for standard `WKWebView`/`ASWebAuthenticationSession` + `WKWebsiteDataStore(forIdentifier:)`)

---

## 2. GitHub Actions macOS `.ipa` Compilation Pipeline

### 2.1 Runner Image, Xcode Pinning & XcodeGen Installation
- **Pinned Runner:** `runs-on: macos-15` (Apple Silicon M1/M2 ARM64 runner).
  - **Why not `macos-latest`?** GitHub periodically rolls `macos-latest` across major macOS versions (e.g., macOS 15 → macOS 26), introducing breaking Xcode beta/major SDK changes without warning. Pinning `macos-15` ensures stable Xcode 16.x builds.
- **Xcode Toolchain Selection:** Use `maxim-lobanov/setup-xcode@v1` with `xcode-version: '^16.4'` (or fallback shell script selecting the newest `/Applications/Xcode_16*.app` via `sudo xcode-select -s`), then log `xcodebuild -version` and `xcrun simctl list runtimes available` for build diagnostics.
- **Fast XcodeGen Installation:**
  ```bash
  export HOMEBREW_NO_AUTO_UPDATE=1
  export HOMEBREW_NO_INSTALL_CLEANUP=1
  if ! command -v xcodegen >/dev/null 2>&1; then
    brew install xcodegen
  fi
  xcodegen --version
  xcodegen generate --spec project.yml
  xcodebuild -list -project AntigravityMobile.xcodeproj
  ```
  Setting `HOMEBREW_NO_AUTO_UPDATE=1` avoids a 2–4 minute Homebrew formula refresh on every CI run.

### 2.2 Resilient iOS Simulator Unit Test Step (Dynamic UDID Selection)
**Rule:** Never hardcode a simulator name or OS version (e.g., `name=iPhone 15 Pro,OS=17.5`) — GitHub's runner-images policy keeps only the 3 most recent simulator runtimes, so hardcoded destinations break regularly.

Instead, query `xcrun simctl list runtimes available -j` and `xcrun simctl list devices available -j` with built-in `python3` to select the newest compatible iPhone simulator (iOS >= 17.0):

```bash
SIM_UDID=$(python3 - <<'PY'
import json, subprocess, sys

runtimes = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "runtimes", "available", "-j"]))["runtimes"]
devices_map = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))["devices"]

def ver_tuple(v):
    return tuple(int(x) for x in v.split(".") if x.isdigit())

ios_runtimes = [
    r for r in runtimes
    if r.get("platform") == "iOS" and r.get("isAvailable") and ver_tuple(r.get("version", "0")) >= (17, 0)
]
ios_runtimes.sort(key=lambda r: ver_tuple(r.get("version", "0")), reverse=True)

for rt in ios_runtimes:
    devs = [d for d in devices_map.get(rt["identifier"], []) if d.get("isAvailable") and "iPhone" in d.get("name", "")]
    if not devs:
        continue
    # Prefer standard/Pro iPhone models over SE, then newest model name
    devs.sort(key=lambda d: ("SE" not in d["name"], d["name"]), reverse=True)
    print(devs[0]["udid"])
    sys.exit(0)

sys.exit(1)
PY
)
echo "Selected Simulator UDID: $SIM_UDID"
xcrun simctl boot "$SIM_UDID" || true
xcrun simctl bootstatus "$SIM_UDID" -b

xcodebuild test \
  -project AntigravityMobile.xcodeproj \
  -scheme AntigravityMobile \
  -configuration Debug \
  -destination "platform=iOS Simulator,id=$SIM_UDID" \
  -derivedDataPath build/DerivedData \
  -resultBundlePath build/TestResults.xcresult \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY=""
```

- **Remote Failure Diagnostics:** Upload `build/TestResults.xcresult` via `actions/upload-artifact@v4` with `if: failure()` so test failures can be inspected even from Windows.

### 2.3 Dual-Mode `.ipa` Build Architecture

#### Mode A: Default Unsigned `.ipa` (Zero Apple Developer Account / Zero Secrets)
Runs by default on every push/PR/tag/manual dispatch without any GitHub Secrets configured.

> **Critical Pitfall Avoided:** You **MUST** compile for `-sdk iphoneos` and `-destination 'generic/platform=iOS'` (real device `arm64` binary), **never** `iphonesimulator` — simulator binaries cannot be installed on a physical iPhone even after re-signing.

1. **Archive Unsigned Device Build (`arm64`):**
   ```bash
   xcodebuild archive \
     -project AntigravityMobile.xcodeproj \
     -scheme AntigravityMobile \
     -configuration Release \
     -sdk iphoneos \
     -destination "generic/platform=iOS" \
     -archivePath build/AntigravityMobile.xcarchive \
     CODE_SIGNING_ALLOWED=NO \
     CODE_SIGNING_REQUIRED=NO \
     CODE_SIGN_IDENTITY="" \
     CODE_SIGN_STYLE=Manual \
     DEVELOPMENT_TEAM="" \
     AD_HOC_CODE_SIGNING_ALLOWED=NO
   ```
2. **Binary & Bundle Integrity Verification (Fail-Fast Gate):**
   ```bash
   APP_BUNDLE="build/AntigravityMobile.xcarchive/Products/Applications/AntigravityMobile.app"
   test -d "$APP_BUNDLE"
   test -f "$APP_BUNDLE/Info.plist"
   lipo -info "$APP_BUNDLE/AntigravityMobile" | grep -q "arm64"
   ```
3. **Package into `.ipa` (`Payload/` Standard Structure):**
   ```bash
   mkdir -p build/ipa/Payload
   cp -R "$APP_BUNDLE" build/ipa/Payload/
   (cd build/ipa && zip -qry "../AntigravityMobile-unsigned.ipa" Payload)
   shasum -a 256 build/AntigravityMobile-unsigned.ipa > build/AntigravityMobile-unsigned.ipa.sha256
   ```
   *(Using `zip -qry` preserves bundle symlinks if present and keeps archive paths strictly rooted at `Payload/AntigravityMobile.app`.)*
4. **Artifact & Optional Release Publishing:**
   - **Every run:** Upload `build/AntigravityMobile-unsigned.ipa` + `.sha256` via `actions/upload-artifact@v4` (`retention-days: 30`).
   - **Tag push (`v*`) or manual release:** Publish GitHub Release via `softprops/action-gh-release@v2` (workflow permissions: `contents: write`) attaching both `.ipa` and `.sha256` checksums.
5. **Compatibility Note on `ldid` / Ad-Hoc Signatures:**
   - **AltStore, SideStore, Sideloadly:** Accept truly unsigned `.ipa` files directly and replace/apply the user's Apple ID signature during installation.
   - **TrollStore / LiveContainer:** Typically handle unsigned Mach-O binaries or apply ad-hoc signatures automatically, though certain edge cases prefer an ad-hoc signature (`ldid -S`). Keeping the default output cleanly unsigned maximizes compatibility across AltStore/SideStore/Sideloadly without injecting non-standard entitlements.

#### Mode B: Optional Signed `.ipa` (Ad-Hoc / Development via GitHub Secrets)
When a user owns a paid Apple Developer account (or exports a `.p12` + `.mobileprovision`), the pipeline automatically produces a ready-to-install signed `.ipa` alongside (or instead of) the unsigned `.ipa`, controlled via optional `workflow_dispatch` input `signing_mode` (`auto` | `unsigned` | `signed`).

**Required GitHub Repository Secrets (Mode B Only):**
1. `BUILD_CERTIFICATE_BASE64`: Base64-encoded `.p12` certificate (Apple Distribution for Ad-Hoc, or Apple Development for Development).
2. `P12_PASSWORD`: Export password for the `.p12`.
3. `BUILD_PROVISION_PROFILE_BASE64`: Base64-encoded `.mobileprovision` matching the bundle ID and registered iPhone UDIDs.
4. *(Optional)* `KEYCHAIN_PASSWORD`: Random temporary keychain password (or auto-generated per run via `openssl rand -base64 24`, reducing required secrets to just **3**!).

**GitHub Actions Expression Guard (Critical Syntax Rule):**
GitHub Actions forbids referencing `secrets.*` directly inside `if:` expressions. Instead, pass secrets via `env:` in an initial detection step and expose a boolean output:
```yaml
- name: Detect signing configuration
  id: signing
  env:
    CERT_B64: ${{ secrets.BUILD_CERTIFICATE_BASE64 }}
    P12_PASS: ${{ secrets.P12_PASSWORD }}
    PROV_B64: ${{ secrets.BUILD_PROVISION_PROFILE_BASE64 }}
  run: |
    if [ -n "$CERT_B64" ] && [ -n "$P12_PASS" ] && [ -n "$PROV_B64" ]; then
      echo "available=true" >> "$GITHUB_OUTPUT"
    else
      echo "available=false" >> "$GITHUB_OUTPUT"
    fi
```

**Signed Build & Export Steps (Xcode 16 Compatible):**
1. **Temporary Keychain & Certificate Import (Single Step):**
   - Generate ephemeral `KEYCHAIN_PASSWORD=$(openssl rand -base64 24)` if secret omitted.
   - `security create-keychain` → `set-keychain-settings -lut 21600` → `unlock-keychain` → `security import ... -f pkcs12 -A` → `security list-keychain -d user -s "$KEYCHAIN_PATH"` → `security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"`.
2. **Xcode 16 Dual-Path Provisioning Profile Installation + Metadata Auto-Extraction:**
   - **Xcode 16 Breaking Change:** Xcode 16 reads provisioning profiles from `~/Library/Developer/Xcode/UserData/Provisioning Profiles/` instead of the legacy `~/Library/MobileDevice/Provisioning Profiles/`.
   - Decode the profile and inspect it via `security cms -D -i "$PP_PATH" > "$RUNNER_TEMP/profile.plist"`, then extract via `/usr/libexec/PlistBuddy`:
     - `PROFILE_UUID` (`:UUID`)
     - `PROFILE_NAME` (`:Name`)
     - `TEAM_ID` (`:TeamIdentifier:0`)
     - `APP_ID` (`:Entitlements:application-identifier`, stripping `${TEAM_ID}.` to obtain exact bundle ID)
     - `GET_TASK_ALLOW` (`:Entitlements:get-task-allow`)
   - Copy the profile as **`<PROFILE_UUID>.mobileprovision`** into **both** directories (`~/Library/Developer/Xcode/UserData/Provisioning Profiles/` and `~/Library/MobileDevice/Provisioning Profiles/`) for full Xcode 15/16+ compatibility.
3. **Auto-Generate Xcode 16 `ExportOptions.plist`:**
   - Xcode 16 renamed deprecated `ad-hoc` → **`release-testing`** and `development` → **`debugging`**.
   - Auto-select method from `GET_TASK_ALLOW`:
     - `true` → `method = debugging`, `signingCertificate = Apple Development`
     - `false` → `method = release-testing`, `signingCertificate = Apple Distribution`
   - Write `$RUNNER_TEMP/ExportOptions.plist` with `signingStyle = manual`, `teamID`, `provisioningProfiles = { <BUNDLE_ID>: <PROFILE_NAME> }`, `stripSwiftSymbols = true`, `destination = export`.
4. **Archive & Export Signed `.ipa`:**
   - `xcodebuild archive ... -destination "generic/platform=iOS" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="$TEAM_ID" PROVISIONING_PROFILE_SPECIFIER="$PROFILE_NAME" PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID"`
   - `xcodebuild -exportArchive -archivePath ... -exportPath "$RUNNER_TEMP/export" -exportOptionsPlist "$RUNNER_TEMP/ExportOptions.plist"`
   - Upload `$RUNNER_TEMP/export/*.ipa` + SHA-256 checksum.
5. **Mandatory Credential Cleanup (`if: always()`):**
   ```yaml
   - name: Clean up temporary keychain and signing files
     if: always()
     run: |
       security delete-keychain "$RUNNER_TEMP/app-signing.keychain-db" 2>/dev/null || true
       rm -f "$RUNNER_TEMP/build_certificate.p12" "$RUNNER_TEMP/build_profile.mobileprovision" "$RUNNER_TEMP/profile.plist" "$RUNNER_TEMP/ExportOptions.plist"
   ```

**Creating a `.p12` on Windows Without a Mac (Optional Paid Account Flow):**
Windows users with a paid Apple Developer account can generate signing credentials locally using OpenSSL (bundled with Git for Windows):
```powershell
# 1. Generate private key + CSR on Windows
openssl req -new -newkey rsa:2048 -nodes -keyout apple.key -out cert.csr -subj "/CN=AntigravityMobile"
# 2. Upload cert.csr to developer.apple.com -> Certificates -> download ios_distribution.cer
# 3. Convert .cer to .pem and bundle with apple.key into .p12
openssl x509 -inform DER -in ios_distribution.cer -out cert.pem
openssl pkcs12 -export -inkey apple.key -in cert.pem -out build_certificate.p12
# 4. Base64-encode for GitHub Secrets (PowerShell)
[Convert]::ToBase64String([IO.File]::ReadAllBytes("build_certificate.p12")) | Set-Clipboard
```

### 2.4 Recommended GitHub Actions Workflow Topology
- **File:** `.github/workflows/ios-build.yml`
- **Triggers:** `push` (`main`), `pull_request` (`main`), `push` tags (`v*`), and `workflow_dispatch` (with `signing_mode` choice: `auto`, `unsigned`, `signed` and `run_tests` boolean default `true`).
- **Concurrency:** Cancel stale in-progress PR runs (`concurrency: { group: ios-${{ github.ref }}, cancel-in-progress: true }`), saving macOS runner minutes (note: macOS runners consume **10x** Linux minutes on private repos; free on public repos).
- **Job Order:** `xcodegen generate` → `unit-tests` (dynamic Simulator UDID) → `build-unsigned-ipa` (always unless `signing_mode == 'signed'`) → `build-signed-ipa` (conditional on `signing.outputs.available == 'true'`) → `publish-release` (on `refs/tags/v*`).

### 2.5 Installing the Unsigned `.ipa` on iPhone Without a Mac (Windows PC + iPhone)

#### One-Time Prerequisites (All Windows Sideloading Methods)
1. **Windows Apple Drivers:** Install **iTunes** and **iCloud for Windows** downloaded directly from **Apple's website** (`.exe` installers — **NOT** the Microsoft Store versions, which sandbox Apple Mobile Device USB drivers).
2. **iPhone Trust & Developer Mode (iOS 16/17/18+):**
   - Connect iPhone to Windows PC via USB data cable and tap **Trust This Computer**.
   - After installing your first sideloaded app:
     1. Trust your developer certificate: `Settings → General → VPN & Device Management → Developer App → Trust`.
     2. Enable Developer Mode: `Settings → Privacy & Security → Developer Mode → ON` (iPhone reboots once to activate).
3. **Free Apple ID Constraints (Applies to Sideloadly / AltStore / SideStore):**
   - **7-day expiration:** Sideloaded apps must be re-signed every 7 days (app data/sessions are preserved when refreshed before or after expiry without uninstalling).
   - **3-app limit:** Max 3 active sideloaded apps per device (counting AltStore/SideStore itself as 1 slot, leaving 2 app slots unless using LiveContainer).
   - **10 App IDs / 7 days:** Rolling weekly quota of registered App IDs on free accounts.
   - *(With a paid $99/yr Apple Developer account: 365-day expiration, no 3-app limit.)*

#### Sideloading Path Comparison

| Tool | Best For | iOS Support | 7-Day Refresh | PC Needed After Setup? |
| :--- | :--- | :--- | :--- | :--- |
| **Sideloadly** | Fastest 2-minute first install | iOS 17 / 18+ | Yes (7 days, free ID) | Yes (USB or Wi-Fi) |
| **SideStore** *(Recommended)* | Daily-driver free Apple ID | iOS 17 / 18+ | Yes (on-device via VPN) | **No** (PC-free refresh) |
| **AltStore + AltServer** | Classic Wi-Fi companion | iOS 17 / 18+ | Yes (via Windows AltServer) | Yes (same Wi-Fi LAN) |
| **LiveContainer + SideStore** | Bypassing 3-app limit | iOS 17 / 18+ | Host refreshes every 7 days | **No** (with SideStore) |
| **TrollStore** | Permanent install (no expiry) | **<= iOS 17.0 only** | **None (permanent)** | **No** |

#### Step-by-Step Paths
- **Path 1 — Sideloadly (Fastest First Test on Windows):**
  1. Download `.ipa` from GitHub Actions Artifacts (unzip the artifact archive to get `AntigravityMobile-unsigned.ipa`) or GitHub Releases.
  2. Install & open **Sideloadly** on Windows; connect iPhone over USB.
  3. Drag `AntigravityMobile-unsigned.ipa` into Sideloadly, enter your Apple ID (standard or secondary Apple ID; 2FA supported), click **Start**.
  4. On iPhone: Trust profile (`VPN & Device Management`) and enable **Developer Mode**. Re-sign every 7 days via USB or Sideloadly Wi-Fi refresh.
- **Path 2 — SideStore (Recommended for Ongoing Use Without a PC):**
  1. On Windows, bootstrap **SideStore** onto iPhone once using AltServer/SideServer/iLoader and generate a device pairing file (e.g., `idevice_pair` / `jitterbugpair`).
  2. Install a local loopback VPN app on iPhone (e.g., **LocalDevVPN** / **StosVPN**) as documented by SideStore.
  3. AirDrop/download `AntigravityMobile-unsigned.ipa` onto iPhone → open **SideStore** → `+` → select `.ipa` (with loopback VPN active).
  4. Refresh every 7 days directly on iPhone (or via iOS Shortcuts automation) with **no Windows PC required**.
- **Path 3 — AltStore + AltServer (Windows):**
  1. Install **AltServer** on Windows, launch it in the system tray, click `Install AltStore → <Your iPhone>`.
  2. Transfer `.ipa` to iPhone Files app → open **AltStore** → `My Apps` → `+` → select `.ipa`.
  3. Keep AltServer running on the same Wi-Fi network at least once every 7 days to refresh.
- **Path 4 — LiveContainer (+ SideStore) for Free-Account 3-App Limit:**
  1. Install **LiveContainer** (or the combined **LiveContainer + SideStore** bundle) once using a single app slot.
  2. Import `AntigravityMobile-unsigned.ipa` into LiveContainer and launch it as a guest app.
  3. *Caveat:* Guest apps share LiveContainer's host sandbox/process model; multi-account `WKWebsiteDataStore(forIdentifier:)` and Keychain persistence should be smoke-tested on device, and native SideStore/Sideloadly installation remains preferred when an app slot is available.
- **Path 5 — TrollStore (Only if iPhone is on iOS 17.0 or Earlier):**
  - Open `AntigravityMobile-unsigned.ipa` in TrollStore → **Install**. Permanent, no 7-day expiry, no 3-app limit. **Not supported on iOS 17.1+ or iOS 18+.**

---

## 3. Windows-Side Pre-Flight Verification Plan

Because macOS CI round-trips take ~3–6 minutes and consume 10x Actions minutes on private repos, Phase 2 will implement a local zero-dependency PowerShell pre-flight gate: **`scripts/verify-ios-project.ps1`**.

### 3.1 Runtime Environment & Design Principles
- **Compatible with stock Windows PowerShell 5.1** (verified locally: `5.1.26100`) — requires **zero** external PowerShell modules (`powershell-yaml` not needed). Uses native `[xml]`, `ConvertFrom-Json`, binary byte inspection, and a pure-PowerShell YAML structural validator (automatically augmented with Python `yaml.safe_load` if `python` + `PyYAML` is present).
- **Output Contract:** Prints categorized `[PASS]`, `[WARN]`, `[FAIL]` results per check suite and exits with code `0` (ready to push) or `1` (blocking errors found). Supports `-Strict` (treats warnings as errors) and `-ProjectRoot <path>`.

### 3.2 Seven Pre-Flight Verification Suites

1. **Repository & Line-Ending Hygiene**
   - Verifies required paths (`project.yml`, `.github/workflows/ios-build.yml`, app/test directories, `Info.plist`, `Assets.xcassets`).
   - Flags UTF-8 BOM or `CRLF` line endings in shell/YAML/plist files where macOS tools or `bash` scripts could fail, and blocks accidental commits of `*.p12`, `*.mobileprovision`, or generated `*.xcodeproj`.
2. **`project.yml` Schema & Cross-Reference Check**
   - Rejects tab indentation and malformed YAML indentation/quotes.
   - Asserts required top-level keys (`name`, `options`, `targets`, `schemes`), `deploymentTarget.iOS >= 17.0`, valid target `type` (`application` / `bundle.unit-test`), `platform: iOS`, reverse-DNS `PRODUCT_BUNDLE_IDENTIFIER`.
   - Verifies every path declared under `sources` and `INFOPLIST_FILE` exists on disk, test target `dependencies` references the app target, and `schemes.<AppName>.test.targets` references the unit-test target.
3. **GitHub Actions Workflow Static Audit (`.github/workflows/*.yml`)**
   - Validates YAML structure, confirms pinned runner (`macos-15`, not unpinned `macos-latest`), verifies `HOMEBREW_NO_AUTO_UPDATE=1` + `xcodegen generate`, unsigned device build flags (`-sdk iphoneos`, `generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`), dynamic simulator UDID lookup (no hardcoded `iPhone 15` / `OS=17.x`), and `if: always()` keychain cleanup.
   - **Catches GitHub Actions syntax traps:** Fails if `secrets.` is used directly inside an `if:` expression.
4. **`Info.plist` XML & iOS Key Validation**
   - Parses strictly via `[xml]` and confirms Apple `<plist version="1.0"><dict>` structure.
   - Verifies required keys (`CFBundleIdentifier`, `CFBundleName`, `CFBundleDisplayName`, `CFBundleShortVersionString`, `CFBundleVersion`, `CFBundleExecutable`, `CFBundlePackageType`, `UILaunchScreen` or storyboard, `UISupportedInterfaceOrientations`).
   - Verifies every `NS*UsageDescription` privacy key has a non-empty descriptive `<string>` (empty strings cause runtime crashes/rejections).
5. **`Assets.xcassets` JSON & AppIcon Binary Validation**
   - Parses every `Contents.json` via `ConvertFrom-Json` and verifies `info.version == 1`.
   - Verifies `AppIcon.appiconset` defines an iOS `1024x1024` icon entry, the referenced PNG exists on disk, has valid PNG magic bytes (`89 50 4E 47 0D 0A 1A 0A`), and its IHDR header bytes `16..23` decode to **`1024 x 1024`** pixels (pure PowerShell byte read, no `System.Drawing` required).
6. **Swift Source Structural, Target & Policy-Compliance Checks**
   - **Lexer-Aware Delimiter Balance:** Scans every `.swift` file tracking strings (`"..."`, `"""..."""`), `//` line comments, and nested `/* ... */` block comments to catch unbalanced `{ }`, `( )`, or `[ ]` before pushing.
   - **Target Integrity:** Confirms exactly one `@main` `App` entry point in app sources, zero `@main` in test sources, no orphan `.swift` files outside `project.yml` source roots, no duplicate top-level type definitions, and matching `@testable import <AppTargetName>` in unit tests.
   - **iOS SDK & Policy-Compliance Guardrails (Enforces Board #4):**
     - Fails on macOS-only imports (`AppKit`, `Cocoa`) or removed/deprecated `UIWebView`.
     - Fails on prohibited private APIs (`dlopen` private frameworks, `_private` selectors) or hardcoded secrets/tokens.
     - **Strict Google/Apple Compliance Check:** Fails on User-Agent spoofing (`customUserAgent` / `applicationNameForUserAgent` overrides mimicking Safari/desktop Chrome to bypass OAuth) and DOM/JS page-tampering injections (`WKUserScript` / `evaluateJavaScript` modifying Google pages).
7. **Swift Unit Test Inventory & Coverage Check**
   - Scans `*Tests.swift` for `import XCTest` / `XCTestCase` `func test*()` (or Swift Testing `@Test`) methods and asserts a non-zero test count.
   - Cross-references non-UI app modules (Models, Stores, Services, Coordinators) against test files, reporting uncovered modules as warnings so core logic (multi-account data store lifecycle, Remote URL validation, state persistence) is tested before CI compilation.
