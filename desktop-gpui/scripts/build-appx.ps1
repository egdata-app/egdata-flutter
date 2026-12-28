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

    if ($Toolchain) {
        & cargo $Toolchain build --release
    } else {
        & cargo build --release
    }
    if ($LASTEXITCODE -ne 0) { throw "cargo build --release failed" }

    $makeappx = Get-ChildItem "C:\Program Files (x86)\Windows Kits\10\bin" -Recurse -Filter "makeappx.exe" -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match '\\x64\\' } |
        Sort-Object FullName -Descending |
        Select-Object -First 1 -ExpandProperty FullName
    if (-not $makeappx) {
        throw "makeappx.exe not found under Windows Kits."
    }

    $stage = Join-Path $Root "dist\appx-stage"
    if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
    New-Item -ItemType Directory -Force (Join-Path $stage "assets") | Out-Null

    $targetDir = if ($env:CARGO_TARGET_DIR) { $env:CARGO_TARGET_DIR } else { Join-Path $Root "target" }
    Copy-Item (Join-Path $targetDir "release\egdata_desktop.exe") (Join-Path $stage "egdata.app.exe")
    Copy-Item (Join-Path $Root "installer\appx\AppxManifest.xml") (Join-Path $stage "AppxManifest.xml")
    Copy-Item (Join-Path $Root "assets\icon.png") (Join-Path $stage "assets\icon.png")

    $outAppx = Join-Path $Root "dist\egdata-app-$Version-setup.appx"
    if (Test-Path $outAppx) { Remove-Item $outAppx -Force }
    & $makeappx pack /d $stage /p $outAppx /o
    if ($LASTEXITCODE -ne 0) { throw "makeappx pack failed" }

    Write-Host "Created AppX package: $outAppx" -ForegroundColor Green
} finally {
    Pop-Location
}
