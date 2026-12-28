param(
    [string]$Version = "",
    [string]$Toolchain = ""
)

$ErrorActionPreference = "Stop"
$Root = Resolve-Path (Join-Path $PSScriptRoot "..")
Push-Location $Root

try {
    if (-not $Version) {
        $cargoToml = Get-Content (Join-Path $Root "Cargo.toml") -Raw
        if ($cargoToml -match 'version\s*=\s*"([^"]+)"') {
            $Version = $Matches[1]
        } else {
            throw "Could not determine version from Cargo.toml"
        }
    }

    Write-Host "Building egdata.app GPUI release binary (v$Version)..." -ForegroundColor Cyan
    if ($Toolchain) {
        & cargo $Toolchain build --release
    } else {
        & cargo build --release
    }
    if ($LASTEXITCODE -ne 0) { throw "cargo build --release failed" }

    $targetDir = if ($env:CARGO_TARGET_DIR) { $env:CARGO_TARGET_DIR } else { Join-Path $Root "target" }
    $binPath = Join-Path $targetDir "release\egdata_desktop.exe"
    if (-not (Test-Path $binPath)) { throw "Missing release binary at $binPath" }

    # Locate makensis.exe (PATH, standard NSIS install dirs, or electron-builder cache)
    $makensis = (Get-Command makensis.exe -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -First 1)
    if (-not $makensis) {
        foreach ($candidate in @(
            "C:\Program Files (x86)\NSIS\makensis.exe",
            "C:\Program Files\NSIS\makensis.exe"
        )) {
            if (Test-Path $candidate) {
                $makensis = $candidate
                break
            }
        }
    }
    if (-not $makensis) {
        $makensis = Get-ChildItem "$env:LOCALAPPDATA\electron-builder\Cache\nsis" -Recurse -Filter "makensis.exe" -ErrorAction SilentlyContinue |
            Select-Object -ExpandProperty FullName -First 1
    }
    if (-not $makensis) {
        throw "makensis.exe not found in PATH, Program Files, or electron-builder NSIS cache."
    }

    $distDir = Join-Path $Root "dist"
    New-Item -ItemType Directory -Force $distDir | Out-Null
    $outExe = Join-Path $distDir "egdata-app-$Version-setup.exe"
    $nsiPath = Join-Path $Root "installer\nsis\installer.nsi"
    $iconPath = Join-Path $Root "assets\icon.ico"

    Write-Host "Packaging NSIS installer with $makensis..." -ForegroundColor Cyan
    & $makensis `
        "/DVERSION=$Version" `
        "/DBINARY_PATH=$binPath" `
        "/DICON_PATH=$iconPath" `
        "/DOUT_FILE=$outExe" `
        $nsiPath
    if ($LASTEXITCODE -ne 0) { throw "makensis failed" }

    $hash = (Get-FileHash -LiteralPath $outExe -Algorithm SHA256).Hash.ToLowerInvariant()
    $shaFile = "$outExe.sha256"
    "$hash  $(Split-Path $outExe -Leaf)" | Set-Content -LiteralPath $shaFile -Encoding ascii

    $binSizeMB = [math]::Round((Get-Item $binPath).Length / 1MB, 2)
    $exeSizeMB = [math]::Round((Get-Item $outExe).Length / 1MB, 2)
    Write-Host "Done!" -ForegroundColor Green
    Write-Host "  Binary:    $binPath ($binSizeMB MB)"
    Write-Host "  Installer: $outExe ($exeSizeMB MB)"
    Write-Host "  SHA-256:   $shaFile ($hash)"
} finally {
    Pop-Location
}
