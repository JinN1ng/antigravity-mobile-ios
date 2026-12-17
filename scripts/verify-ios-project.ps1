<#
.SYNOPSIS
    Zero-dependency Windows PowerShell 5.1 pre-flight verification gate for Antigravity Mobile (iOS).
.DESCRIPTION
    Runs 7 static validation suites locally on Windows before pushing to GitHub Actions macOS runners:
      1. Repository & LF/No-BOM Hygiene
      2. project.yml Schema & Cross-Reference Check
      3. GitHub Actions Workflow Static Audit
      4. Info.plist XML, ATS & Privacy Usage Descriptions
      5. Assets.xcassets JSON & AppIcon 1024x1024 PNG IHDR Check
      6. Swift Structural Integrity, Target Membership & Policy Compliance (Board #4)
      7. Swift Unit Test Inventory & Core Module Coverage Check
.PARAMETER ProjectRoot
    Optional path to the repository root. Defaults to the parent directory of this script.
.PARAMETER Strict
    Treats [WARN] findings as failures (non-zero exit code).
#>
[CmdletBinding()]
param(
    [string]$ProjectRoot = "",
    [switch]$Strict
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = Split-Path -Parent $PSScriptRoot
}
$ProjectRoot = (Resolve-Path -Path $ProjectRoot).Path

$script:Checks = New-Object System.Collections.ArrayList

function Add-Check {
    param(
        [Parameter(Mandatory = $true)][string]$Suite,
        [Parameter(Mandatory = $true)][ValidateSet("PASS", "WARN", "FAIL")][string]$Status,
        [Parameter(Mandatory = $true)][string]$Message
    )
    [void]$script:Checks.Add([PSCustomObject]@{
        Suite   = $Suite
        Status  = $Status
        Message = $Message
    })
    $color = switch ($Status) {
        "PASS" { "Green" }
        "WARN" { "Yellow" }
        "FAIL" { "Red" }
    }
    Write-Host ("[{0}] [{1}] {2}" -f $Status, $Suite, $Message) -ForegroundColor $color
}

function Test-FileLfNoBom {
    param([Parameter(Mandatory = $true)][string]$FilePath)
    $bytes = [System.IO.File]::ReadAllBytes($FilePath)
    $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    $hasCr = $false
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        if ($bytes[$i] -eq 0x0D) { $hasCr = $true; break }
    }
    return [PSCustomObject]@{ HasBom = $hasBom; HasCr = $hasCr }
}

function Test-YamlFile {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string]$Suite,
        [Parameter(Mandatory = $true)][string]$Label
    )
    $lines = [System.IO.File]::ReadAllLines($FilePath, [System.Text.UTF8Encoding]::new($false))
    $inBlock = $false
    $blockIndent = -1
    $tabLines = New-Object System.Collections.ArrayList
    for ($idx = 0; $idx -lt $lines.Length; $idx++) {
        $line = $lines[$idx]
        if ($line -match '^\s*$') { continue }
        $trimmed = $line.TrimStart(' ')
        $indent = $line.Length - $trimmed.Length
        if ($inBlock) {
            if ($indent -gt $blockIndent) { continue }
            $inBlock = $false
        }
        if ($line -match '^\s*\t') {
            [void]$tabLines.Add($idx + 1)
        }
        if ($line -match ':\s*[|>][+-]?\s*(#.*)?$') {
            $inBlock = $true
            $blockIndent = $indent
        }
    }
    if ($tabLines.Count -gt 0) {
        Add-Check -Suite $Suite -Status "FAIL" -Message ("{0} contains tab indentation on line(s): {1}" -f $Label, ($tabLines -join ", "))
        return $false
    }

    $pyCmd = Get-Command python -ErrorAction SilentlyContinue
    if ($null -eq $pyCmd) { $pyCmd = Get-Command py -ErrorAction SilentlyContinue }
    if ($null -ne $pyCmd) {
        $pyCheck = & $pyCmd.Source -c "import sys;
try:
    import yaml
except ImportError:
    print('NO_PYYAML'); sys.exit(0)
try:
    with open(sys.argv[1], 'r', encoding='utf-8') as f:
        yaml.safe_load(f)
    print('YAML_OK')
except Exception as e:
    print('YAML_ERR: ' + str(e)); sys.exit(2)
" $FilePath 2>&1
        $pyOut = ($pyCheck -join "`n").Trim()
        if ($LASTEXITCODE -eq 2 -or $pyOut -like "YAML_ERR:*") {
            Add-Check -Suite $Suite -Status "FAIL" -Message ("{0} YAML parse error: {1}" -f $Label, $pyOut)
            return $false
        }
        if ($pyOut -eq "YAML_OK") {
            Add-Check -Suite $Suite -Status "PASS" -Message ("{0} parsed cleanly via PyYAML (0 tab-indent issues)" -f $Label)
            return $true
        }
    }
    Add-Check -Suite $Suite -Status "PASS" -Message ("{0} passed structural YAML indentation checks" -f $Label)
    return $true
}

function Invoke-SwiftLexer {
    param([Parameter(Mandatory = $true)][string]$Text)

    $len = $Text.Length
    $codeSb = New-Object System.Text.StringBuilder $len
    $errors = New-Object System.Collections.ArrayList
    $delimStack = New-Object 'System.Collections.Generic.Stack[object]'
    $stringStack = New-Object 'System.Collections.Generic.Stack[object]'

    $i = 0
    $line = 1
    $blockCommentDepth = 0
    $mode = "Code" # Code | LineComment | BlockComment | SingleString | MultiString
    $strHashes = 0
    $interpParenDepth = 0

    while ($i -lt $len) {
        $ch = $Text[$i]
        $next = if (($i + 1) -lt $len) { $Text[$i + 1] } else { [char]0 }

        if ($ch -eq [char]10) { $line++ }

        if ($mode -eq "LineComment") {
            if ($ch -eq [char]10) {
                [void]$codeSb.Append($ch)
                $mode = "Code"
            } else {
                [void]$codeSb.Append(' ')
            }
            $i++
            continue
        }

        if ($mode -eq "BlockComment") {
            if ($ch -eq '/' -and $next -eq '*') {
                $blockCommentDepth++
                [void]$codeSb.Append("  ")
                $i += 2
                continue
            }
            if ($ch -eq '*' -and $next -eq '/') {
                $blockCommentDepth--
                [void]$codeSb.Append("  ")
                $i += 2
                if ($blockCommentDepth -eq 0) { $mode = "Code" }
                continue
            }
            [void]$codeSb.Append($(if ($ch -eq [char]10) { $ch } else { ' ' }))
            $i++
            continue
        }

        if ($mode -eq "SingleString" -or $mode -eq "MultiString") {
            # Check escape / interpolation: \ followed by $strHashes '#' chars
            if ($ch -eq '\') {
                $hashMatch = $true
                for ($h = 0; $h -lt $strHashes; $h++) {
                    if (($i + 1 + $h) -ge $len -or $Text[$i + 1 + $h] -ne '#') { $hashMatch = $false; break }
                }
                if ($hashMatch -and ($i + 1 + $strHashes) -lt $len) {
                    $escChar = $Text[$i + 1 + $strHashes]
                    if ($escChar -eq '(') {
                        $stringStack.Push([PSCustomObject]@{ Mode = $mode; Hashes = $strHashes; PrevInterpDepth = $interpParenDepth })
                        $interpParenDepth = 1
                        $mode = "Code"
                        for ($k = 0; $k -lt (2 + $strHashes); $k++) { [void]$codeSb.Append(' ') }
                        $i += (2 + $strHashes)
                        continue
                    } else {
                        for ($k = 0; $k -lt (2 + $strHashes); $k++) { [void]$codeSb.Append(' ') }
                        $i += (2 + $strHashes)
                        continue
                    }
                }
            }
            if ($mode -eq "SingleString" -and $ch -eq '"') {
                $endMatch = $true
                for ($h = 0; $h -lt $strHashes; $h++) {
                    if (($i + 1 + $h) -ge $len -or $Text[$i + 1 + $h] -ne '#') { $endMatch = $false; break }
                }
                if ($endMatch) {
                    for ($k = 0; $k -lt (1 + $strHashes); $k++) { [void]$codeSb.Append(' ') }
                    $i += (1 + $strHashes)
                    $mode = "Code"
                    $strHashes = 0
                    continue
                }
            } elseif ($mode -eq "MultiString" -and $ch -eq '"' -and ($i + 2) -lt $len -and $Text[$i + 1] -eq '"' -and $Text[$i + 2] -eq '"') {
                $endMatch = $true
                for ($h = 0; $h -lt $strHashes; $h++) {
                    if (($i + 3 + $h) -ge $len -or $Text[$i + 3 + $h] -ne '#') { $endMatch = $false; break }
                }
                if ($endMatch) {
                    for ($k = 0; $k -lt (3 + $strHashes); $k++) { [void]$codeSb.Append(' ') }
                    $i += (3 + $strHashes)
                    $mode = "Code"
                    $strHashes = 0
                    continue
                }
            }
            [void]$codeSb.Append($(if ($ch -eq [char]10) { $ch } else { ' ' }))
            $i++
            continue
        }

        # Code mode
        if ($ch -eq '/' -and $next -eq '/') {
            [void]$codeSb.Append("  ")
            $mode = "LineComment"
            $i += 2
            continue
        }
        if ($ch -eq '/' -and $next -eq '*') {
            [void]$codeSb.Append("  ")
            $mode = "BlockComment"
            $blockCommentDepth = 1
            $i += 2
            continue
        }
        # Detect string literal (including raw #"..."# / #"""..."""#)
        if ($ch -eq '#' -or $ch -eq '"') {
            $hc = 0
            while (($i + $hc) -lt $len -and $Text[$i + $hc] -eq '#') { $hc++ }
            if (($i + $hc) -lt $len -and $Text[$i + $hc] -eq '"') {
                $qPos = $i + $hc
                if (($qPos + 2) -lt $len -and $Text[$qPos + 1] -eq '"' -and $Text[$qPos + 2] -eq '"') {
                    $mode = "MultiString"
                    $strHashes = $hc
                    for ($k = 0; $k -lt ($hc + 3); $k++) { [void]$codeSb.Append(' ') }
                    $i += ($hc + 3)
                    continue
                } else {
                    $mode = "SingleString"
                    $strHashes = $hc
                    for ($k = 0; $k -lt ($hc + 1); $k++) { [void]$codeSb.Append(' ') }
                    $i += ($hc + 1)
                    continue
                }
            }
        }

        # Handle interpolation closing ')'
        if ($stringStack.Count -gt 0) {
            if ($ch -eq '(') {
                $interpParenDepth++
            } elseif ($ch -eq ')') {
                $interpParenDepth--
                if ($interpParenDepth -eq 0) {
                    $frame = $stringStack.Pop()
                    $mode = $frame.Mode
                    $strHashes = $frame.Hashes
                    $interpParenDepth = $frame.PrevInterpDepth
                    [void]$codeSb.Append(' ')
                    $i++
                    continue
                }
            }
        }

        # Track balanced delimiters in code
        if ($ch -eq '{' -or $ch -eq '(' -or $ch -eq '[') {
            $delimStack.Push([PSCustomObject]@{ Char = $ch; Line = $line })
        } elseif ($ch -eq '}' -or $ch -eq ')' -or $ch -eq ']') {
            $expected = switch ($ch) { '}' { '{' } ')' { '(' } ']' { '[' } }
            if ($delimStack.Count -eq 0) {
                [void]$errors.Add(("Unmatched '{0}' at line {1}" -f $ch, $line))
            } else {
                $top = $delimStack.Pop()
                if ($top.Char -ne $expected) {
                    [void]$errors.Add(("Mismatched '{0}' at line {1} (expected match for '{2}' from line {3})" -f $ch, $line, $top.Char, $top.Line))
                }
            }
        }

        [void]$codeSb.Append($ch)
        $i++
    }

    if ($blockCommentDepth -gt 0) { [void]$errors.Add("Unclosed block comment '/*'") }
    if ($mode -eq "SingleString" -or $mode -eq "MultiString") { [void]$errors.Add("Unclosed string literal") }
    while ($delimStack.Count -gt 0) {
        $unclosed = $delimStack.Pop()
        [void]$errors.Add(("Unclosed '{0}' opened at line {1}" -f $unclosed.Char, $unclosed.Line))
    }

    return [PSCustomObject]@{
        CodeOnly = $codeSb.ToString()
        Errors   = @($errors)
    }
}

Write-Host ("=== Antigravity Mobile iOS Pre-Flight Verification ===") -ForegroundColor Cyan
Write-Host ("Project Root: {0}`n" -f $ProjectRoot) -ForegroundColor Cyan

# ==============================================================================
# SUITE 1: Repository & Line-Ending Hygiene
# ==============================================================================
$s1 = "1-Hygiene"
$requiredPaths = @(
    "project.yml",
    ".gitignore",
    ".gitattributes",
    ".github/workflows/ios-build.yml",
    "App/Info.plist",
    "App/Resources/Assets.xcassets",
    "App",
    "Tests"
)
foreach ($rel in $requiredPaths) {
    $full = Join-Path $ProjectRoot $rel
    if (Test-Path $full) {
        Add-Check -Suite $s1 -Status "PASS" -Message ("Found required path: {0}" -f $rel)
    } else {
        Add-Check -Suite $s1 -Status "FAIL" -Message ("Missing required path: {0}" -f $rel)
    }
}

$forbiddenPatterns = @("*.xcodeproj", "*.p12", "*.mobileprovision", "*.entitlements", "*.ipa")
$foundForbidden = New-Object System.Collections.ArrayList
foreach ($pat in $forbiddenPatterns) {
    $matches = @(Get-ChildItem -Path $ProjectRoot -Filter $pat -Recurse -ErrorAction SilentlyContinue)
    foreach ($m in $matches) {
        $relPath = $m.FullName.Substring($ProjectRoot.Length).TrimStart('\', '/')
        [void]$foundForbidden.Add($relPath)
    }
}
if ($foundForbidden.Count -eq 0) {
    Add-Check -Suite $s1 -Status "PASS" -Message "No committed .xcodeproj, signing secrets (.p12/.mobileprovision), .ipa, or paid .entitlements files"
} else {
    Add-Check -Suite $s1 -Status "FAIL" -Message ("Forbidden artifact(s) found in repo: {0}" -f ($foundForbidden -join ", "))
}

$textExts = @(".swift", ".yml", ".yaml", ".plist", ".json", ".ps1", ".sh")
$crlfFiles = New-Object System.Collections.ArrayList
$bomFiles = New-Object System.Collections.ArrayList
$allTextFiles = Get-ChildItem -Path $ProjectRoot -File -Recurse -ErrorAction SilentlyContinue | Where-Object {
    ($textExts -contains $_.Extension.ToLowerInvariant()) -and ($_.FullName -notmatch '[\\/]\.git[\\/]')
}
foreach ($f in $allTextFiles) {
    $chk = Test-FileLfNoBom -FilePath $f.FullName
    $relPath = $f.FullName.Substring($ProjectRoot.Length).TrimStart('\', '/')
    if ($chk.HasBom) { [void]$bomFiles.Add($relPath) }
    if ($chk.HasCr)  { [void]$crlfFiles.Add($relPath) }
}
if ($bomFiles.Count -eq 0) {
    Add-Check -Suite $s1 -Status "PASS" -Message ("Zero UTF-8 BOMs across {0} source/config files" -f $allTextFiles.Count)
} else {
    Add-Check -Suite $s1 -Status "FAIL" -Message ("UTF-8 BOM detected in: {0}" -f ($bomFiles -join ", "))
}
if ($crlfFiles.Count -eq 0) {
    Add-Check -Suite $s1 -Status "PASS" -Message ("All {0} source/config files use LF line endings" -f $allTextFiles.Count)
} else {
    Add-Check -Suite $s1 -Status "FAIL" -Message ("CRLF line endings detected in: {0}" -f ($crlfFiles -join ", "))
}

# ==============================================================================
# SUITE 2: project.yml Schema & Cross-Reference Check
# ==============================================================================
$s2 = "2-XcodeGen"
$projectYmlPath = Join-Path $ProjectRoot "project.yml"
$appTargetName = "AntigravityMobile"
$testTargetName = "AntigravityMobileTests"
$infoPlistRel = "App/Info.plist"
$appSourceRoots = @("App")
$testSourceRoots = @("Tests")

if (Test-Path $projectYmlPath) {
    [void](Test-YamlFile -FilePath $projectYmlPath -Suite $s2 -Label "project.yml")
    $pyml = [System.IO.File]::ReadAllText($projectYmlPath, [System.Text.UTF8Encoding]::new($false))

    if ($pyml -match '(?m)^name:\s*(\S+)') { $appTargetName = $Matches[1].Trim('"', "'") }
    foreach ($reqKey in @('(?m)^name:', '(?m)^options:', '(?m)^targets:', '(?m)^schemes:')) {
        if ($pyml -match $reqKey) {
            Add-Check -Suite $s2 -Status "PASS" -Message ("project.yml has required key matching {0}" -f $reqKey)
        } else {
            Add-Check -Suite $s2 -Status "FAIL" -Message ("project.yml missing top-level key matching {0}" -f $reqKey)
        }
    }

    if ($pyml -match 'minimumXcodeGenVersion:\s*"?(\d+)\.(\d+)') {
        $maj = [int]$Matches[1]; $min = [int]$Matches[2]
        if ($maj -gt 2 -or ($maj -eq 2 -and $min -ge 42)) {
            Add-Check -Suite $s2 -Status "PASS" -Message ("minimumXcodeGenVersion >= 2.42 ({0}.{1})" -f $maj, $min)
        } else {
            Add-Check -Suite $s2 -Status "FAIL" -Message ("minimumXcodeGenVersion too old ({0}.{1} < 2.42)" -f $maj, $min)
        }
    } else {
        Add-Check -Suite $s2 -Status "FAIL" -Message "project.yml missing minimumXcodeGenVersion"
    }

    if ($pyml -match 'iOS:\s*"?(\d+)\.(\d+)' -and [int]$Matches[1] -ge 17) {
        Add-Check -Suite $s2 -Status "PASS" -Message ("Deployment target iOS >= 17.0 ({0}.{1})" -f $Matches[1], $Matches[2])
    } else {
        Add-Check -Suite $s2 -Status "FAIL" -Message "project.yml missing iOS >= 17.0 deploymentTarget"
    }

    if ($pyml -match 'SWIFT_VERSION:\s*"?5\.0"?') {
        Add-Check -Suite $s2 -Status "PASS" -Message 'SWIFT_VERSION locked to "5.0" (Xcode 16 safe Swift 5 mode)'
    } else {
        Add-Check -Suite $s2 -Status "WARN" -Message 'SWIFT_VERSION is not set to "5.0"'
    }

    if ($pyml -match 'type:\s*application' -and $pyml -match 'type:\s*bundle\.unit-test') {
        Add-Check -Suite $s2 -Status "PASS" -Message "Both application and bundle.unit-test targets declared"
    } else {
        Add-Check -Suite $s2 -Status "FAIL" -Message "project.yml must define both application and bundle.unit-test targets"
    }

    if ($pyml -match 'PRODUCT_BUNDLE_IDENTIFIER:\s*([a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+){2,})') {
        Add-Check -Suite $s2 -Status "PASS" -Message ("Valid reverse-DNS bundle identifier: {0}" -f $Matches[1])
    } else {
        Add-Check -Suite $s2 -Status "FAIL" -Message "Missing or invalid reverse-DNS PRODUCT_BUNDLE_IDENTIFIER"
    }

    if ($pyml -match 'INFOPLIST_FILE:\s*(\S+)') {
        $infoPlistRel = $Matches[1].Trim('"', "'")
        if (Test-Path (Join-Path $ProjectRoot $infoPlistRel)) {
            Add-Check -Suite $s2 -Status "PASS" -Message ("INFOPLIST_FILE exists: {0}" -f $infoPlistRel)
        } else {
            Add-Check -Suite $s2 -Status "FAIL" -Message ("INFOPLIST_FILE not found on disk: {0}" -f $infoPlistRel)
        }
    } else {
        Add-Check -Suite $s2 -Status "FAIL" -Message "project.yml missing INFOPLIST_FILE"
    }

    if ($pyml -match 'GENERATE_INFOPLIST_FILE:\s*NO' -and $pyml -match 'GENERATE_INFOPLIST_FILE:\s*YES') {
        Add-Check -Suite $s2 -Status "PASS" -Message "GENERATE_INFOPLIST_FILE properly configured (NO for app, YES for tests)"
    } else {
        Add-Check -Suite $s2 -Status "FAIL" -Message "Expected GENERATE_INFOPLIST_FILE: NO (app) and YES (tests)"
    }

    if ($pyml -match 'excludes:\s*\r?\n\s*-\s*Info\.plist') {
        Add-Check -Suite $s2 -Status "PASS" -Message "Info.plist explicitly excluded from App sources (prevents Xcode 16 duplicate output)"
    } else {
        Add-Check -Suite $s2 -Status "WARN" -Message "Info.plist should be listed under App sources excludes"
    }

    if ($pyml -match 'CODE_SIGN_ENTITLEMENTS|DEVELOPMENT_TEAM') {
        Add-Check -Suite $s2 -Status "FAIL" -Message "project.yml must not hardcode DEVELOPMENT_TEAM or CODE_SIGN_ENTITLEMENTS"
    } else {
        Add-Check -Suite $s2 -Status "PASS" -Message "Zero hardcoded signing team or paid-only entitlements in project.yml"
    }

    $pathMatches = [regex]::Matches($pyml, '(?m)^\s*-\s*path:\s*(\S+)')
    foreach ($pm in $pathMatches) {
        $srcRel = $pm.Groups[1].Value.Trim('"', "'")
        if (Test-Path (Join-Path $ProjectRoot $srcRel)) {
            Add-Check -Suite $s2 -Status "PASS" -Message ("Declared source path exists: {0}" -f $srcRel)
        } else {
            Add-Check -Suite $s2 -Status "FAIL" -Message ("Declared source path missing: {0}" -f $srcRel)
        }
    }
}

# ==============================================================================
# SUITE 3: GitHub Actions Workflow Static Audit
# ==============================================================================
$s3 = "3-Actions"
$wfPath = Join-Path $ProjectRoot ".github/workflows/ios-build.yml"
if (Test-Path $wfPath) {
    [void](Test-YamlFile -FilePath $wfPath -Suite $s3 -Label ".github/workflows/ios-build.yml")
    $wfText = [System.IO.File]::ReadAllText($wfPath, [System.Text.UTF8Encoding]::new($false))

    if ($wfText -match 'runs-on:\s*macos-15\b' -and $wfText -notmatch 'runs-on:\s*macos-latest\b') {
        Add-Check -Suite $s3 -Status "PASS" -Message "Runner pinned to macos-15 (no floating macos-latest)"
    } else {
        Add-Check -Suite $s3 -Status "FAIL" -Message "Workflow must pin runs-on: macos-15 and avoid macos-latest"
    }

    if ($wfText -match 'HOMEBREW_NO_AUTO_UPDATE=1' -and $wfText -match 'brew install xcodegen' -and $wfText -match 'xcodegen generate') {
        Add-Check -Suite $s3 -Status "PASS" -Message "Fast XcodeGen install (HOMEBREW_NO_AUTO_UPDATE=1) & generate step present"
    } else {
        Add-Check -Suite $s3 -Status "FAIL" -Message "Missing HOMEBREW_NO_AUTO_UPDATE=1 / brew install xcodegen / xcodegen generate"
    }

    $hasSimctlQuery = ($wfText -match 'xcrun simctl list devices available -j') -or ($wfText -match '"xcrun",\s*"simctl",\s*"list",\s*"devices",\s*"available",\s*"-j"')
    $hasDynamicDest = ($wfText -match 'platform=iOS Simulator,id=\$SIM_UDID') -and ($wfText -notmatch 'platform=iOS Simulator,name=iPhone')
    if ($hasSimctlQuery -and $hasDynamicDest) {
        Add-Check -Suite $s3 -Status "PASS" -Message "Dynamic iOS >= 17.0 Simulator UDID selection configured for XCTest (no hardcoded device name)"
    } else {
        Add-Check -Suite $s3 -Status "FAIL" -Message "Missing dynamic simctl UDID simulator selection (or hardcoded simulator name found) for xcodebuild test"
    }

    $testBlockMatch = [regex]::Match($wfText, '(?s)xcodebuild test\b.*?(?:\r?\n\s*\r?\n|$)')
    if ($testBlockMatch.Success -and ($testBlockMatch.Value -notmatch 'CODE_SIGNING_ALLOWED=NO|CODE_SIGNING_REQUIRED=NO|CODE_SIGN_IDENTITY=""')) {
        Add-Check -Suite $s3 -Status "PASS" -Message "xcodebuild test preserves Xcode automatic ad-hoc signing for Apple Silicon Simulator binaries"
    } else {
        Add-Check -Suite $s3 -Status "FAIL" -Message "xcodebuild test must not disable code signing (Apple Silicon macos-15 Simulator requires ad-hoc signing)"
    }

    if ($wfText -match '-sdk iphoneos' -and $wfText -match 'generic/platform=iOS' -and $wfText -match 'CODE_SIGNING_ALLOWED=NO' -and $wfText -match 'lipo -info' -and $wfText -match 'arm64') {
        Add-Check -Suite $s3 -Status "PASS" -Message "Unsigned ARM64 device archive (-sdk iphoneos, generic/platform=iOS, lipo arm64 check) verified"
    } else {
        Add-Check -Suite $s3 -Status "FAIL" -Message "Missing required unsigned device archive flags or arm64 lipo verification"
    }

    if ($wfText -match '(?m)^\s*if:.*secrets\.') {
        Add-Check -Suite $s3 -Status "FAIL" -Message "Illegal direct secrets.* reference inside GitHub Actions if: expression"
    } else {
        Add-Check -Suite $s3 -Status "PASS" -Message "Zero illegal secrets.* references in if: expressions (uses env: output gate)"
    }

    if ($wfText -match 'Library/Developer/Xcode/UserData/Provisioning Profiles' -and $wfText -match 'Library/MobileDevice/Provisioning Profiles' -and $wfText -match 'release-testing' -and $wfText -match 'if:\s*always\(\)') {
        Add-Check -Suite $s3 -Status "PASS" -Message "Optional signed mode supports Xcode 16 dual profile paths, release-testing/debugging, & if: always() cleanup"
    } else {
        Add-Check -Suite $s3 -Status "FAIL" -Message "Optional signed mode missing Xcode 16 dual profile path, release-testing, or if: always() cleanup"
    }
}

# ==============================================================================
# SUITE 4: Info.plist XML, Strict ATS & Privacy Usage Descriptions
# ==============================================================================
$s4 = "4-InfoPlist"
$infoPlistPath = Join-Path $ProjectRoot $infoPlistRel
if (Test-Path $infoPlistPath) {
    try {
        $xmlSettings = New-Object System.Xml.XmlReaderSettings
        $xmlSettings.DtdProcessing = [System.Xml.DtdProcessing]::Ignore
        $xmlSettings.XmlResolver = $null
        $reader = [System.Xml.XmlReader]::Create($infoPlistPath, $xmlSettings)
        $plistDoc = New-Object System.Xml.XmlDocument
        $plistDoc.XmlResolver = $null
        $plistDoc.Load($reader)
        $reader.Close()

        $rootDict = $plistDoc.SelectSingleNode("/plist[@version='1.0']/dict")
        if ($null -eq $rootDict) {
            Add-Check -Suite $s4 -Status "FAIL" -Message "Info.plist missing <plist version='1.0'><dict> root"
        } else {
            Add-Check -Suite $s4 -Status "PASS" -Message "Info.plist parsed strictly as valid Apple XML plist 1.0"

            # Build key -> value node map for top-level <dict>
            $plistMap = @{}
            $children = @($rootDict.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element })
            for ($c = 0; $c -lt ($children.Count - 1); $c += 2) {
                if ($children[$c].Name -eq "key") {
                    $plistMap[$children[$c].InnerText] = $children[$c + 1]
                }
            }

            $requiredPlistKeys = @(
                "CFBundleIdentifier", "CFBundleName", "CFBundleDisplayName",
                "CFBundleShortVersionString", "CFBundleVersion",
                "CFBundleExecutable", "CFBundlePackageType",
                "UILaunchScreen", "UISupportedInterfaceOrientations",
                "CFBundleURLTypes"
            )
            $missingKeys = @($requiredPlistKeys | Where-Object { -not $plistMap.ContainsKey($_) })
            if ($missingKeys.Count -eq 0) {
                Add-Check -Suite $s4 -Status "PASS" -Message ("All {0} required bundle & UI keys present in Info.plist" -f $requiredPlistKeys.Count)
            } else {
                Add-Check -Suite $s4 -Status "FAIL" -Message ("Info.plist missing required key(s): {0}" -f ($missingKeys -join ", "))
            }

            $privacyKeys = @(
                "NSCameraUsageDescription",
                "NSMicrophoneUsageDescription",
                "NSPhotoLibraryUsageDescription",
                "NSPhotoLibraryAddUsageDescription"
            )
            $badPrivacy = New-Object System.Collections.ArrayList
            foreach ($pk in $privacyKeys) {
                if (-not $plistMap.ContainsKey($pk) -or [string]::IsNullOrWhiteSpace($plistMap[$pk].InnerText)) {
                    [void]$badPrivacy.Add($pk)
                }
            }
            if ($badPrivacy.Count -eq 0) {
                Add-Check -Suite $s4 -Status "PASS" -Message "All 4 privacy usage descriptions (Camera, Microphone, PhotoLibrary, PhotoLibraryAdd) are non-empty"
            } else {
                Add-Check -Suite $s4 -Status "FAIL" -Message ("Missing or empty privacy usage key(s): {0}" -f ($badPrivacy -join ", "))
            }

            $rawPlist = [System.IO.File]::ReadAllText($infoPlistPath, [System.Text.UTF8Encoding]::new($false))
            if ($rawPlist -match 'NSAllowsArbitraryLoads') {
                Add-Check -Suite $s4 -Status "FAIL" -Message "Info.plist weakens ATS with NSAllowsArbitraryLoads"
            } else {
                Add-Check -Suite $s4 -Status "PASS" -Message "Strict App Transport Security (ATS) preserved (no NSAllowsArbitraryLoads)"
            }
        }
    } catch {
        Add-Check -Suite $s4 -Status "FAIL" -Message ("Info.plist XML parse error: {0}" -f $_.Exception.Message)
    }
}

# ==============================================================================
# SUITE 5: Assets.xcassets JSON & AppIcon 1024x1024 PNG IHDR Validation
# ==============================================================================
$s5 = "5-Assets"
$assetsDir = Join-Path $ProjectRoot "App/Resources/Assets.xcassets"
if (Test-Path $assetsDir) {
    $contentsFiles = @(Get-ChildItem -Path $assetsDir -Filter "Contents.json" -Recurse -File)
    $badJson = 0
    foreach ($cf in $contentsFiles) {
        try {
            $obj = ([System.IO.File]::ReadAllText($cf.FullName, [System.Text.UTF8Encoding]::new($false))) | ConvertFrom-Json
            if ($null -eq $obj.info -or $obj.info.version -ne 1) {
                $rel = $cf.FullName.Substring($ProjectRoot.Length).TrimStart('\', '/')
                Add-Check -Suite $s5 -Status "FAIL" -Message ("Invalid info.version in {0}" -f $rel)
                $badJson++
            }
        } catch {
            $rel = $cf.FullName.Substring($ProjectRoot.Length).TrimStart('\', '/')
            Add-Check -Suite $s5 -Status "FAIL" -Message ("JSON parse error in {0}: {1}" -f $rel, $_.Exception.Message)
            $badJson++
        }
    }
    if ($badJson -eq 0 -and $contentsFiles.Count -gt 0) {
        Add-Check -Suite $s5 -Status "PASS" -Message ("All {0} Assets.xcassets Contents.json files are valid (info.version == 1)" -f $contentsFiles.Count)
    }

    $appIconSet = Join-Path $assetsDir "AppIcon.appiconset"
    $appIconJsonPath = Join-Path $appIconSet "Contents.json"
    if (Test-Path $appIconJsonPath) {
        $iconMeta = ([System.IO.File]::ReadAllText($appIconJsonPath, [System.Text.UTF8Encoding]::new($false))) | ConvertFrom-Json
        $universal = @($iconMeta.images | Where-Object { $_.idiom -eq "universal" -and $_.platform -eq "ios" -and $_.size -eq "1024x1024" -and -not [string]::IsNullOrWhiteSpace($_.filename) })
        if ($universal.Count -eq 0) {
            Add-Check -Suite $s5 -Status "FAIL" -Message "AppIcon.appiconset missing iOS universal 1024x1024 image entry with filename"
        } else {
            $pngPath = Join-Path $appIconSet $universal[0].filename
            if (-not (Test-Path $pngPath)) {
                Add-Check -Suite $s5 -Status "FAIL" -Message ("AppIcon PNG file missing: {0}" -f $universal[0].filename)
            } else {
                $b = [System.IO.File]::ReadAllBytes($pngPath)
                $validSig = ($b.Length -ge 29 -and $b[0] -eq 0x89 -and $b[1] -eq 0x50 -and $b[2] -eq 0x4E -and $b[3] -eq 0x47 -and $b[4] -eq 0x0D -and $b[5] -eq 0x0A -and $b[6] -eq 0x1A -and $b[7] -eq 0x0A)
                $isIhdr = ($b.Length -ge 29 -and $b[12] -eq 0x49 -and $b[13] -eq 0x48 -and $b[14] -eq 0x44 -and $b[15] -eq 0x52)
                if ($validSig -and $isIhdr) {
                    $w = ([int]$b[16] -shl 24) -bor ([int]$b[17] -shl 16) -bor ([int]$b[18] -shl 8) -bor [int]$b[19]
                    $h = ([int]$b[20] -shl 24) -bor ([int]$b[21] -shl 16) -bor ([int]$b[22] -shl 8) -bor [int]$b[23]
                    $colorType = [int]$b[25] # 2 = opaque RGB, 6 = RGBA (alpha rejected by App Store)
                    if ($w -eq 1024 -and $h -eq 1024 -and $colorType -eq 2) {
                        Add-Check -Suite $s5 -Status "PASS" -Message ("AppIcon PNG verified via IHDR: {0}x{1} opaque RGB (colorType=2)" -f $w, $h)
                    } elseif ($w -eq 1024 -and $h -eq 1024) {
                        Add-Check -Suite $s5 -Status "WARN" -Message ("AppIcon PNG is {0}x{1} but colorType={2} (prefer opaque RGB colorType=2)" -f $w, $h, $colorType)
                    } else {
                        Add-Check -Suite $s5 -Status "FAIL" -Message ("AppIcon PNG invalid dimensions: {0}x{1} (expected 1024x1024)" -f $w, $h)
                    }
                } else {
                    Add-Check -Suite $s5 -Status "FAIL" -Message "AppIcon file is not a valid PNG with IHDR header"
                }
            }
        }
    } else {
        Add-Check -Suite $s5 -Status "FAIL" -Message "Missing AppIcon.appiconset/Contents.json"
    }
}

# ==============================================================================
# SUITE 6: Swift Structural Integrity, Target Membership & Compliance (Board #4)
# ==============================================================================
$s6 = "6-Swift"
$allSwiftFiles = @(Get-ChildItem -Path $ProjectRoot -Filter "*.swift" -Recurse -File -ErrorAction SilentlyContinue | Where-Object {
    $_.FullName -notmatch '[\\/]\.git[\\/]'
})
$appDirFull = (Join-Path $ProjectRoot "App").TrimEnd('\', '/')
$testsDirFull = (Join-Path $ProjectRoot "Tests").TrimEnd('\', '/')

$appSwiftFiles = @($allSwiftFiles | Where-Object { $_.FullName.StartsWith($appDirFull + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase) })
$testSwiftFiles = @($allSwiftFiles | Where-Object { $_.FullName.StartsWith($testsDirFull + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase) })
$orphanSwift = @($allSwiftFiles | Where-Object { ($appSwiftFiles -notcontains $_) -and ($testSwiftFiles -notcontains $_) })

if ($orphanSwift.Count -eq 0) {
    Add-Check -Suite $s6 -Status "PASS" -Message ("All {0} Swift files reside cleanly inside App/ ({1}) or Tests/ ({2})" -f $allSwiftFiles.Count, $appSwiftFiles.Count, $testSwiftFiles.Count)
} else {
    $names = @($orphanSwift | ForEach-Object { $_.FullName.Substring($ProjectRoot.Length).TrimStart('\', '/') })
    Add-Check -Suite $s6 -Status "FAIL" -Message ("Orphan Swift file(s) outside project.yml source roots: {0}" -f ($names -join ", "))
}

$appMainCount = 0
$testMainCount = 0
$balanceFailCount = 0
$complianceViolations = New-Object System.Collections.ArrayList
$inspectableViolations = New-Object System.Collections.ArrayList
$appTypes = @{}
$testTypes = @{}
$duplicateTypes = New-Object System.Collections.ArrayList

$prohibitedRules = @(
    @{ Name = "WKUserScript"; Pattern = '\bWKUserScript\b' },
    @{ Name = "addUserScript"; Pattern = '\baddUserScript\b' },
    @{ Name = "evaluateJavaScript"; Pattern = '\bevaluateJavaScript\b' },
    @{ Name = "callAsyncJavaScript"; Pattern = '\bcallAsyncJavaScript\b' },
    @{ Name = "customUserAgent"; Pattern = '\bcustomUserAgent\b' },
    @{ Name = "applicationNameForUserAgent"; Pattern = '\bapplicationNameForUserAgent\b' },
    @{ Name = "UIWebView"; Pattern = '\bUIWebView\b' },
    @{ Name = "macOS framework import"; Pattern = '\bimport\s+(AppKit|Cocoa)\b' },
    @{ Name = "dlopen private API"; Pattern = '\bdlopen\b' },
    @{ Name = "conflicting UIRefreshControl"; Pattern = '\bUIRefreshControl\b' }
)

$lexCache = @{}
foreach ($sf in $allSwiftFiles) {
    $rel = $sf.FullName.Substring($ProjectRoot.Length).TrimStart('\', '/')
    $isApp = ($appSwiftFiles -contains $sf)
    $raw = [System.IO.File]::ReadAllText($sf.FullName, [System.Text.UTF8Encoding]::new($false))
    $lex = Invoke-SwiftLexer -Text $raw
    $lexCache[$sf.FullName] = $lex

    if ($lex.Errors.Count -gt 0) {
        $balanceFailCount++
        Add-Check -Suite $s6 -Status "FAIL" -Message ("Delimiter/lexer error in {0}: {1}" -f $rel, ($lex.Errors -join "; "))
    }

    $mainMatches = [regex]::Matches($lex.CodeOnly, '(?m)^\s*@main\b')
    if ($isApp) { $appMainCount += $mainMatches.Count } else { $testMainCount += $mainMatches.Count }

    foreach ($rule in $prohibitedRules) {
        if ($lex.CodeOnly -match $rule.Pattern) {
            [void]$complianceViolations.Add(("{0} in {1}" -f $rule.Name, $rel))
        }
    }

    # Track top-level declarations (brace depth == 0) & #if DEBUG guard for isInspectable
    $depth = 0
    $debugStack = New-Object 'System.Collections.Generic.Stack[object]'
    $codeLines = $lex.CodeOnly -split "`n"
    for ($ln = 0; $ln -lt $codeLines.Length; $ln++) {
        $lineText = $codeLines[$ln]
        if ($lineText -match '^\s*#if\s+DEBUG\b') {
            $debugStack.Push([PSCustomObject]@{ IsDebug = $true; InElse = $false })
        } elseif ($lineText -match '^\s*#if\b') {
            $debugStack.Push([PSCustomObject]@{ IsDebug = $false; InElse = $false })
        } elseif ($lineText -match '^\s*#else\b' -and $debugStack.Count -gt 0) {
            $topDbg = $debugStack.Pop()
            $debugStack.Push([PSCustomObject]@{ IsDebug = (-not $topDbg.IsDebug); InElse = $true })
        } elseif ($lineText -match '^\s*#endif\b' -and $debugStack.Count -gt 0) {
            [void]$debugStack.Pop()
        }

        if ($lineText -match '\bisInspectable\b') {
            $inDebug = $false
            foreach ($frame in $debugStack.ToArray()) {
                if ($frame.IsDebug) { $inDebug = $true; break }
            }
            if (-not $inDebug) {
                [void]$inspectableViolations.Add(("{0}:{1}" -f $rel, ($ln + 1)))
            }
        }

        if ($depth -eq 0 -and $lineText -notmatch '^\s*(private|fileprivate)\b') {
            if ($lineText -match '^\s*(?:(?:public|internal|open|final|indirect|@[\w().]+)\s+)*(?:class|struct|enum|actor|protocol)\s+([A-Za-z_][A-Za-z0-9_]*)\b') {
                $tName = $Matches[1]
                $map = if ($isApp) { $appTypes } else { $testTypes }
                if ($map.ContainsKey($tName)) {
                    [void]$duplicateTypes.Add(("{0} ({1} & {2})" -f $tName, $map[$tName], $rel))
                } else {
                    $map[$tName] = $rel
                }
            }
        }

        for ($ci = 0; $ci -lt $lineText.Length; $ci++) {
            if ($lineText[$ci] -eq '{') { $depth++ }
            elseif ($lineText[$ci] -eq '}') { $depth-- }
        }
    }
}

if ($balanceFailCount -eq 0 -and $allSwiftFiles.Count -gt 0) {
    Add-Check -Suite $s6 -Status "PASS" -Message ("All {0} Swift files passed interpolation-aware lexer & delimiter balance check" -f $allSwiftFiles.Count)
}
if ($appMainCount -eq 1 -and $testMainCount -eq 0) {
    Add-Check -Suite $s6 -Status "PASS" -Message "Exactly 1 @main App entry point in App/ and 0 in Tests/"
} else {
    Add-Check -Suite $s6 -Status "FAIL" -Message ("Invalid @main entry point count: App={0} (expected 1), Tests={1} (expected 0)" -f $appMainCount, $testMainCount)
}
if ($duplicateTypes.Count -eq 0) {
    Add-Check -Suite $s6 -Status "PASS" -Message ("Zero duplicate top-level Swift type declarations (App={0}, Tests={1})" -f $appTypes.Count, $testTypes.Count)
} else {
    Add-Check -Suite $s6 -Status "FAIL" -Message ("Duplicate top-level Swift type(s): {0}" -f ($duplicateTypes -join "; "))
}
if ($complianceViolations.Count -eq 0) {
    Add-Check -Suite $s6 -Status "PASS" -Message "Strict compliance verified: 0 JS/WKUserScript injections, 0 UA spoofing, 0 private/macOS APIs, 0 UIRefreshControl"
} else {
    Add-Check -Suite $s6 -Status "FAIL" -Message ("Policy/API compliance violation(s): {0}" -f ($complianceViolations -join "; "))
}
if ($inspectableViolations.Count -eq 0) {
    Add-Check -Suite $s6 -Status "PASS" -Message "All webView.isInspectable usages (if any) are guarded inside #if DEBUG"
} else {
    Add-Check -Suite $s6 -Status "FAIL" -Message ("Unprotected isInspectable outside #if DEBUG at: {0}" -f ($inspectableViolations -join ", "))
}

# ==============================================================================
# SUITE 7: Swift Unit Test Inventory & Core Module Coverage Check
# ==============================================================================
$s7 = "7-Tests"
$testMethodCount = 0
$testableImports = 0
$combinedTestCode = New-Object System.Text.StringBuilder
foreach ($tf in $testSwiftFiles) {
    $code = $lexCache[$tf.FullName].CodeOnly
    [void]$combinedTestCode.AppendLine($code)
    $testMethodCount += ([regex]::Matches($code, '\bfunc\s+test[A-Za-z0-9_]*\s*\(')).Count
    $testMethodCount += ([regex]::Matches($code, '@Test\b')).Count
    if ($code -match ("@testable\s+import\s+" + [regex]::Escape($appTargetName) + "\b")) {
        $testableImports++
    }
}
$allTestsText = $combinedTestCode.ToString()

if ($testSwiftFiles.Count -gt 0 -and $testMethodCount -gt 0) {
    Add-Check -Suite $s7 -Status "PASS" -Message ("Found {0} test file(s) with {1} XCTest method(s)" -f $testSwiftFiles.Count, $testMethodCount)
} else {
    Add-Check -Suite $s7 -Status "FAIL" -Message ("Insufficient unit tests: files={0}, test methods={1}" -f $testSwiftFiles.Count, $testMethodCount)
}

if ($testableImports -gt 0) {
    Add-Check -Suite $s7 -Status "PASS" -Message ("@testable import {0} present in {1} test file(s)" -f $appTargetName, $testableImports)
} else {
    Add-Check -Suite $s7 -Status "FAIL" -Message ("No test file contains @testable import {0}" -f $appTargetName)
}

$expectedTestedSymbols = @("RemoteURLValidator", "AccountStore", "LRUPoolTracker", "ReloadCircuitBreaker", "AccountProfile", "AntigravityTheme")
$uncoveredSymbols = @($expectedTestedSymbols | Where-Object { $allTestsText -notmatch ("\b" + [regex]::Escape($_) + "\b") })
if ($uncoveredSymbols.Count -eq 0) {
    Add-Check -Suite $s7 -Status "PASS" -Message ("All {0} core domain & policy symbols are exercised by XCTest suites" -f $expectedTestedSymbols.Count)
} else {
    Add-Check -Suite $s7 -Status "WARN" -Message ("Core symbol(s) not referenced in Tests/: {0}" -f ($uncoveredSymbols -join ", "))
}

# ==============================================================================
# SUMMARY & EXIT CODE
# ==============================================================================
$passCount = @($script:Checks | Where-Object { $_.Status -eq "PASS" }).Count
$warnCount = @($script:Checks | Where-Object { $_.Status -eq "WARN" }).Count
$failCount = @($script:Checks | Where-Object { $_.Status -eq "FAIL" }).Count

Write-Host ""
Write-Host "================ Pre-Flight Verification Summary ================" -ForegroundColor Cyan
$suites = @($script:Checks | Select-Object -ExpandProperty Suite -Unique)
foreach ($sn in $suites) {
    $sp = @($script:Checks | Where-Object { $_.Suite -eq $sn -and $_.Status -eq "PASS" }).Count
    $sw = @($script:Checks | Where-Object { $_.Suite -eq $sn -and $_.Status -eq "WARN" }).Count
    $sf = @($script:Checks | Where-Object { $_.Suite -eq $sn -and $_.Status -eq "FAIL" }).Count
    $st = if ($sf -gt 0) { "FAIL" } elseif ($sw -gt 0 -and $Strict) { "FAIL" } elseif ($sw -gt 0) { "WARN" } else { "PASS" }
    Write-Host ("  {0,-14} | PASS: {1,2} | WARN: {2,2} | FAIL: {3,2} | => {4}" -f $sn, $sp, $sw, $sf, $st)
}
Write-Host "-----------------------------------------------------------------" -ForegroundColor Cyan
Write-Host ("  TOTAL          | PASS: {0,2} | WARN: {1,2} | FAIL: {2,2}" -f $passCount, $warnCount, $failCount) -ForegroundColor Cyan

if ($failCount -gt 0 -or ($Strict -and $warnCount -gt 0)) {
    Write-Host "VERDICT: FAILED (fix issues above before pushing to GitHub Actions)" -ForegroundColor Red
    exit 1
}
Write-Host "VERDICT: PASSED (ready for GitHub Actions macos-15 compilation)" -ForegroundColor Green
exit 0
