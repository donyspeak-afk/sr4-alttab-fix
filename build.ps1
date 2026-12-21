# Build the SR4 Alt+Tab + monitor hot-plug fix loader (dinput8.dll, x64) with MSVC.
#
# Requirements: Windows x64, Visual Studio 2019/2022 (or Build Tools) with the
# "Desktop development with C++" workload (vcvars64.bat, cl.exe), PowerShell 5.1+.
#
# Usage (from the repository root):
#   powershell -NoProfile -ExecutionPolicy Bypass -File build.ps1
#
# Output:
#   dist\dinput8.dll              - loader DLL (copy to the game folder)
#   dist\SR4_AltTab_Fix.zip       - ready-to-install package (DLL + README + uninstaller + build info)
#
# The linker uses /Brepro so builds of the same source are reproducible.
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
Set-Location -LiteralPath $root

function Find-VcVars64 {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (Test-Path -LiteralPath $vswhere) {
        try {
            $inst = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
            foreach ($p in @($inst)) {
                if ($p) {
                    $c = Join-Path $p 'VC\Auxiliary\Build\vcvars64.bat'
                    if (Test-Path -LiteralPath $c) { return $c }
                }
            }
        } catch { }
    }
    foreach ($g in @('C:\Program Files\Microsoft Visual Studio\*\*\VC\Auxiliary\Build\vcvars64.bat',
                     'C:\Program Files (x86)\Microsoft Visual Studio\*\*\VC\Auxiliary\Build\vcvars64.bat')) {
        $f = Get-ChildItem -Path $g -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
        if ($f) { return $f.FullName }
    }
    return $null
}

$vcvars = Find-VcVars64
if (-not $vcvars) {
    throw 'Visual Studio C++ x64 toolchain (vcvars64.bat) not found. Install Visual Studio Build Tools with the C++ workload.'
}

$srcDir = Join-Path $root 'src'
$srcFiles = @(Get-ChildItem -LiteralPath $srcDir -File | Where-Object { $_.Extension -in '.c', '.cpp' } | Sort-Object Name | ForEach-Object { $_.FullName })
if ($srcFiles.Count -eq 0) { throw ('Sources not found in: ' + $srcDir) }
$srcArgs = ($srcFiles | ForEach-Object { '"' + $_ + '"' }) -join ' '
$dist = Join-Path $root 'dist'
$out = Join-Path $dist 'dinput8.dll'
$zip = Join-Path $dist 'SR4_AltTab_Fix.zip'
if (Test-Path -LiteralPath $dist) { Remove-Item -LiteralPath $dist -Recurse -Force }
New-Item -ItemType Directory -Path $dist -Force | Out-Null

$tmp = Join-Path $env:TEMP ('sr4fix_build_' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
try {
    $cmd = Join-Path $tmp 'build.cmd'
    $lines = @(
        '@echo off',
        ('call "' + $vcvars + '" >nul 2>&1'),
        'if errorlevel 1 exit /b 90',
        ('cd /d "' + $tmp + '"'),
        ('cl.exe /nologo /utf-8 /O2 /MT /LD /D_CRT_SECURE_NO_WARNINGS /W4 /I"' + $srcDir + '" ' + $srcArgs + ' /Fe:"' + $out + '" /link /Brepro user32.lib gdi32.lib dxgi.lib ole32.lib'),
        'if errorlevel 1 exit /b 91',
        'exit /b 0'
    )
    [System.IO.File]::WriteAllLines($cmd, $lines, [System.Text.Encoding]::ASCII)
    & cmd.exe /c "`"$cmd`""
    if ($LASTEXITCODE -ne 0) { throw ('Compilation failed (exit code ' + $LASTEXITCODE + ')') }
    if (-not (Test-Path -LiteralPath $out)) { throw 'dinput8.dll not produced' }
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
# The linker also emits import/export byproducts next to the DLL; do not ship them.
Get-ChildItem -LiteralPath $dist -File | Where-Object { $_.Extension -in '.lib', '.exp', '.obj', '.pdb' } | Remove-Item -Force -ErrorAction SilentlyContinue

# Package the release ZIP. release\README.txt is the short install/uninstall readme
# placed inside the archive as README.txt (the repository README.md is for GitHub).
$stage = Join-Path $tmp 'stage'
New-Item -ItemType Directory -Path $stage -Force | Out-Null
Copy-Item -LiteralPath $out -Destination (Join-Path $stage 'dinput8.dll') -Force
Copy-Item -LiteralPath (Join-Path $root 'release\README.txt') -Destination (Join-Path $stage 'README.txt') -Force
Copy-Item -LiteralPath (Join-Path $root 'SUPPORTED_BUILD.txt') -Destination (Join-Path $stage 'SUPPORTED_BUILD.txt') -Force
Copy-Item -LiteralPath (Join-Path $root 'remove-fix.bat') -Destination (Join-Path $stage 'remove-fix.bat') -Force
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip, [System.IO.Compression.CompressionLevel]::Optimal, $false)
Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue

Write-Host ('Built DLL : ' + $out + ' (' + (Get-Item -LiteralPath $out).Length + ' B)')
Write-Host ('DLL SHA256: ' + (Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash)
Write-Host ('Package   : ' + $zip + ' (' + (Get-Item -LiteralPath $zip).Length + ' B)')
Write-Host ('ZIP SHA256: ' + (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash)
