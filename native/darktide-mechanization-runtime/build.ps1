param(
    [ValidateSet("Release")]
    [string] $Configuration = "Release",

    [ValidateSet("x64")]
    [string] $Platform = "x64",

    [string] $Ucrt64Bin = "C:\msys64\ucrt64\bin",

    [string] $OutputDirectory,

    [string] $SigningConfig,

    [ValidateSet('Local', 'AzureCli')]
    [string] $SigningAuthentication = 'Local',

    [switch] $SkipSigning,

    [string] $DtIntUtilsRoot = (Join-Path (Split-Path -Parent $PSScriptRoot) "darktide-internal-utils")
)

$ErrorActionPreference = "Stop"
$PSNativeCommandUseErrorActionPreference = $true

$ProjectRoot = $PSScriptRoot
$SignArtifact = Join-Path (Split-Path -Parent $PSScriptRoot) 'Sign-Artifact.ps1'
$PackageDirectory = if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    Join-Path $ProjectRoot "build/package"
} elseif ([System.IO.Path]::IsPathRooted($OutputDirectory)) {
    [System.IO.Path]::GetFullPath($OutputDirectory)
} else {
    [System.IO.Path]::GetFullPath((Join-Path $ProjectRoot $OutputDirectory))
}
$BuildDir = Join-Path $ProjectRoot "build"
$DtIntUtilsRoot = if ([System.IO.Path]::IsPathRooted($DtIntUtilsRoot)) {
    [System.IO.Path]::GetFullPath($DtIntUtilsRoot)
} else {
    [System.IO.Path]::GetFullPath((Join-Path $ProjectRoot $DtIntUtilsRoot))
}
$DtIntUtilsBuild = Join-Path $DtIntUtilsRoot "build-ucrt64.ps1"
$DtIntUtilsInclude = Join-Path $DtIntUtilsRoot "include"
$DtIntUtilsLibrary = Join-Path $DtIntUtilsRoot "bin\ucrt64\Release\libdtintutils-core.a"
$Gcc = Join-Path $Ucrt64Bin "gcc.exe"
$Windres = Join-Path $Ucrt64Bin "windres.exe"

foreach ($Tool in @($Gcc, $Windres, $DtIntUtilsBuild)) {
    if (-not (Test-Path -LiteralPath $Tool -PathType Leaf)) {
        throw "Required build dependency was not found: $Tool"
    }
}

New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null

& $DtIntUtilsBuild -Configuration Release -Ucrt64Bin $Ucrt64Bin
if (-not (Test-Path -LiteralPath $DtIntUtilsLibrary -PathType Leaf)) {
    throw "Darktide Internal Utils UCRT64 library was not found: $DtIntUtilsLibrary"
}

$env:PATH = "$Ucrt64Bin;$env:PATH"

$ResourceObject = Join-Path $BuildDir "versioninfo.o"
$RuntimePath = Join-Path $BuildDir "darktide-mechanization-runtime.dll"

& $Windres (Join-Path $ProjectRoot "src\versioninfo.rc") -O coff -o $ResourceObject
& $Gcc -shared -O2 -Wall -Wextra -Werror -static-libgcc `
    "-I$(Join-Path $ProjectRoot 'include')" `
    "-I$DtIntUtilsInclude" `
    "-I$(Join-Path (Split-Path -Parent $ProjectRoot) 'darktide-simple-assets-runtime/internal/resource/native')" `
    (Join-Path $ProjectRoot "src\package_filter.c") `
    (Join-Path $ProjectRoot "src\rigid_unit.c") `
    (Join-Path $ProjectRoot "src\unit_resources.c") `
    (Join-Path $ProjectRoot "src\unit_engine.c") `
    (Join-Path $ProjectRoot "src\unit_material_pack.c") `
    (Join-Path (Split-Path -Parent $ProjectRoot) 'darktide-simple-assets-runtime/internal/resource/native/layout.c') `
    $ResourceObject `
    $DtIntUtilsLibrary `
    -o $RuntimePath

if (-not $SkipSigning) {
    & $SignArtifact -Path $RuntimePath -SigningConfig $SigningConfig -SigningAuthentication $SigningAuthentication
}

if (-not (Test-Path -LiteralPath $RuntimePath -PathType Leaf) -or
    (Get-Item -LiteralPath $RuntimePath).Length -eq 0) {
    throw "Build output was not found or is empty: $RuntimePath"
}

Write-Host $RuntimePath
Get-FileHash -LiteralPath $RuntimePath -Algorithm SHA256

$PackageBin = Join-Path $PackageDirectory "bin"
New-Item -ItemType Directory -Force -Path $PackageBin | Out-Null
Copy-Item -LiteralPath $RuntimePath -Destination $PackageBin -Force
