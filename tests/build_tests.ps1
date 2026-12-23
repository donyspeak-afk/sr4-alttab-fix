# Build and run the offline unit tests (no game, no Steam, no network needed).
#
# Usage (from the repository root):
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\build_tests.ps1
#
# Optional: run the Lua 5.1 mock UI suite as well by pointing SR4_LUPA_PATH at a
# directory that contains lupa 2.9 (with Lua 5.1) for the current Python:
#   $env:SR4_LUPA_PATH = 'D:\sr4-re\work\pylua'; powershell ... -File tests\build_tests.ps1
#
# The executables and their logs are written to %TEMP%\sr4_mod_tests so the
# repository stays clean. Exit code 0 only if every built test prints ALL OK and
# exits 0.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$src = Join-Path $root 'src'
$tests = $PSScriptRoot
$out = Join-Path $env:TEMP 'sr4_mod_tests'
New-Item -ItemType Directory -Force -Path $out | Out-Null

$vcvars = $null
foreach ($g in @('C:\Program Files\Microsoft Visual Studio\*\*\VC\Auxiliary\Build\vcvars64.bat',
                 'C:\Program Files (x86)\Microsoft Visual Studio\*\*\VC\Auxiliary\Build\vcvars64.bat')) {
    $f = Get-ChildItem -Path $g -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
    if ($f) { $vcvars = $f.FullName; break }
}
if (-not $vcvars) { throw 'Visual Studio x64 toolchain (vcvars64.bat) not found' }

function Build-TestExe {
    param([string]$Name, [string[]]$Sources, [string[]]$Flags, [string[]]$Libs)
    $exe = Join-Path $out ($Name + '.exe')
    $clArgs = @('/nologo', '/utf-8', '/O2', '/MT', '/D_CRT_SECURE_NO_WARNINGS', ('/I"' + $src + '"')) +
              $Flags + ($Sources | ForEach-Object { '"' + $_ + '"' }) +
              @(('/Fe:"' + $exe + '"')) + $Libs
    $bat = Join-Path $out ($Name + '.cmd')
    $lines = @(
        '@echo off',
        ('call "' + $vcvars + '" >nul 2>&1'),
        ('cd /d "' + $out + '"'),
        ('cl.exe ' + ($clArgs -join ' ')),
        'exit /b %errorlevel%'
    )
    Set-Content -LiteralPath $bat -Value $lines -Encoding ASCII
    & cmd.exe /c ('"' + $bat + '"') | Out-Host
    if ($LASTEXITCODE -ne 0) { throw ($Name + ' build failed (exit ' + $LASTEXITCODE + ')') }
    return $exe
}

$shimCommon = @('sr4_log.c', 'sr4_eos_ident.c', 'sr4_eos_core.c', 'sr4_eos_sessions.c',
                'sr4_eos_social.c', 'sr4_eos_p2p.c', 'sr4_eos_shim.c', 'sr4_iat.c')

$coreSrc = @((Join-Path $tests 'test_core.c')) +
            (@('sr4_log.c', 'sr4_config.c', 'sr4_online.c', 'sr4_iat.c', 'sr4_loc.c', 'sr4_loc_data.c', 'sr4_sub_data.c', 'sr4_extra_patches.c', 'sr4_uk_text.c', 'sr4_native_font.c', 'sr4_native_font_data.c') | ForEach-Object { Join-Path $src $_ })
$shimSrc = @((Join-Path $tests 'test_shim.c')) +
            ($shimCommon | ForEach-Object { Join-Path $src $_ }) +
            @((Join-Path $src 'sr4_steam.c'))
$uiSrc = @((Join-Path $tests 'test_ui.c')) +
          (@('sr4_ui.c', 'sr4_ui_i18n.c', 'sr4_ui_i18n_data.c', 'sr4_unicode.cpp', 'sr4_hooks.c', 'sr4_ui_lua_data.c', 'sr4_iat.c', 'sr4_log.c', 'sr4_config.c', 'sr4_loc.c', 'sr4_loc_data.c', 'sr4_sub_data.c', 'sr4_extra_patches.c', 'sr4_online.c', 'sr4_uk_text.c', 'sr4_native_font.c', 'sr4_native_font_data.c') | ForEach-Object { Join-Path $src $_ })

$coreExe = Build-TestExe -Name 'test_core' -Sources $coreSrc -Flags @() -Libs @('user32.lib')
$shimExe = Build-TestExe -Name 'test_shim' -Sources $shimSrc -Flags @('/W4', '/DSR4_SELFTEST') -Libs @('user32.lib', 'ole32.lib')
$uiExe = Build-TestExe -Name 'test_ui' -Sources $uiSrc -Flags @('/W4', '/DSR4_SELFTEST') -Libs @('user32.lib', 'gdi32.lib')

$failed = 0
foreach ($exe in @($coreExe, $shimExe, $uiExe)) {
    Write-Host ('== ' + (Split-Path -Leaf $exe) + ' ==')
    & $exe
    if ($LASTEXITCODE -ne 0) {
        $failed++
        Write-Host ('FAILED: ' + (Split-Path -Leaf $exe) + ' (exit ' + $LASTEXITCODE + ')')
    }
}

$py = Get-Command python -ErrorAction SilentlyContinue
if ($env:SR4_LUPA_PATH -and $py) {
    Write-Host '== tools/lua_ui/test_ui_mock.py =='
    $oldPyPath = $env:PYTHONPATH
    $env:PYTHONPATH = $env:SR4_LUPA_PATH
    Push-Location $root
    try {
        & python (Join-Path $root 'tools\lua_ui\test_ui_mock.py')
        if ($LASTEXITCODE -ne 0) { $failed++; Write-Host ('FAILED: test_ui_mock.py (exit ' + $LASTEXITCODE + ')') }
    } finally {
        Pop-Location
        $env:PYTHONPATH = $oldPyPath
    }
} else {
    Write-Host '== tools/lua_ui/test_ui_mock.py: skipped (set SR4_LUPA_PATH to a lupa 2.9 directory to run) =='
}

if ($failed -ne 0) {
    Write-Host ('TESTS FAILED: ' + $failed)
    exit 1
}
Write-Host 'ALL TEST GROUPS PASSED'
exit 0
