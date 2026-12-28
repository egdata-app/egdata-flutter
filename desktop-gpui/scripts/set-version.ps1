param(
    [Parameter(Mandatory = $true)]
    [string]$Version
)

$ErrorActionPreference = "Stop"
if ($Version -notmatch '^\d+\.\d+\.\d+(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$') {
    throw "Version must be valid SemVer (e.g., 1.5.0 or 1.5.0-beta.1)."
}

$Root = Resolve-Path (Join-Path $PSScriptRoot "..")
$baseThree = ($Version -split '-')[0]
$fourPart = "$baseThree.0"

# 1. Cargo.toml
$cargoPath = Join-Path $Root "Cargo.toml"
$cargo = Get-Content $cargoPath -Raw
$cargo = [regex]::Replace($cargo, '(?m)^version\s*=\s*"[^"]+"', "version = `"$Version`"", 1)
Set-Content -LiteralPath $cargoPath -Value $cargo -NoNewline -Encoding utf8

# 2. AppxManifest.xml
$appxPath = Join-Path $Root "installer\appx\AppxManifest.xml"
$appx = Get-Content $appxPath -Raw
$appx = [regex]::Replace($appx, 'Version="[^"]+"', "Version=`"$fourPart`"", 1)
Set-Content -LiteralPath $appxPath -Value $appx -NoNewline -Encoding utf8

# 3. macOS Info.plist
$plistPath = Join-Path $Root "installer\macos\Info.plist"
$plist = Get-Content $plistPath -Raw
$plist = [regex]::Replace(
    $plist,
    '(<key>CFBundleShortVersionString</key>\s*<string>)[^<]+(</string>)',
    "`${1}$Version`${2}"
)
$plist = [regex]::Replace(
    $plist,
    '(<key>CFBundleVersion</key>\s*<string>)[^<]+(</string>)',
    "`${1}$Version`${2}"
)
Set-Content -LiteralPath $plistPath -Value $plist -NoNewline -Encoding utf8

Write-Host "Updated desktop-gpui version to $Version (AppX: $fourPart)." -ForegroundColor Green
