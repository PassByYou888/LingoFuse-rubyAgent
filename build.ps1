param(
    [switch]$Clean
)

$ErrorActionPreference = 'Stop'

$rubyCmd = Get-Command ruby -ErrorAction SilentlyContinue
if (-not $rubyCmd) {
    Write-Error 'ruby not found on PATH'
    exit 1
}

$ruby = $rubyCmd.Source
$rubyBin = Split-Path -Parent $ruby
$rubyRoot = Split-Path -Parent $rubyBin
$msysBin = Join-Path $rubyRoot 'msys64\usr\bin'
$ucrtBin = Join-Path $rubyRoot 'msys64\ucrt64\bin'
$makeExe = Join-Path $msysBin 'make.exe'

if (-not (Test-Path -LiteralPath $makeExe)) {
    $makeCmd = Get-Command make -ErrorAction SilentlyContinue
    if (-not $makeCmd) {
        Write-Error 'GNU make not found'
        exit 1
    }
    $makeExe = $makeCmd.Source
}

$env:PATH = "$msysBin;$ucrtBin;$rubyBin;$env:PATH"

$root = $PSScriptRoot
$extDir = Join-Path $root 'ext\lingofuse_ext'
$libDir = Join-Path $root 'lib'
$outSo = Join-Path $libDir 'lingofuse_ext.so'

function Remove-ExtBuildOutputs {
    param([string]$Directory)
    $keep = @('extconf.rb', 'lingofuse_ext.c', 'LingoFuse.c', 'LingoFuse.h')
    Get-ChildItem -LiteralPath $Directory -File -ErrorAction SilentlyContinue |
        Where-Object { $keep -notcontains $_.Name } |
        Remove-Item -Force -ErrorAction SilentlyContinue
}

if ($Clean) {
    Remove-Item -LiteralPath $outSo -ErrorAction SilentlyContinue
    Remove-ExtBuildOutputs -Directory $extDir
    Write-Host 'Cleaned Ruby extension build outputs.'
    exit 0
}

Push-Location $extDir
try {
    Remove-ExtBuildOutputs -Directory $extDir
    & $ruby extconf.rb
    if ($LASTEXITCODE -ne 0) {
        Write-Error 'extconf.rb failed'
        exit $LASTEXITCODE
    }
    & $makeExe
    if ($LASTEXITCODE -ne 0) {
        Write-Error 'make failed'
        exit $LASTEXITCODE
    }
    Copy-Item -LiteralPath (Join-Path $extDir 'lingofuse_ext.so') -Destination $outSo -Force
    Remove-ExtBuildOutputs -Directory $extDir
    Write-Host "Built $outSo"
} finally {
    Pop-Location
}