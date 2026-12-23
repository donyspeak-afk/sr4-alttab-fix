# boot_at_main_menu.ps1 - shared cold-boot preamble for live_sweep scenarios.
#
# Dot-source this at the top of a scenario:
#   . (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language uk
#
# If no sr_hv.exe is running:
#   * writes the cold-boot INI profile for -Language (uk | en | auto) through
#     Set-SweepProfile (one-time backup to <suite-or-scenario-out>\sr4fix.ini.original.bak,
#     refuses to write while a game process is alive),
#   * launches the game and waits for the main menu (log marker),
#   * focuses the game window (strict Assert-Foreground requires it before any input).
# If a game is already running (e.g. launched by run_all.ps1, or -UseRunningGame):
#   * never changes the INI or restarts the game; only logs a note with the INI language
#     and focuses the window.  The scenario's language then depends on how the running game
#     was configured (-UseRunningGame runs read-only scenarios against the live language).
param(
    [ValidateSet('uk','en','fr','auto')][string]$Language = 'uk',
    [int]$VerboseLog = 1
)

if (-not (Get-SweepGame)) {
    Set-SweepProfile -Name $Language -VerboseLog $VerboseLog
    "boot: sweep profile '$($script:SweepProfileName)' applied; launching game"
    $started = Start-SweepGame -WaitPattern 'patched Lua source active: main_menu_common' -TimeoutSec 90
    "boot: started pid=$($started.Pid) waitedLog=$($started.WaitedLog)"
    # The log marker can precede the first painted main-menu frame by several
    # seconds on a cold boot; wait for 3 consecutive non-blank window captures
    # before focusing and returning (sending Enter too early opens Campaign).
    $swMenu = [System.Diagnostics.Stopwatch]::StartNew()
    $stable = 0
    while ($swMenu.ElapsedMilliseconds -lt 40000) {
        if (-not (Get-SweepGame)) { throw 'NO_GAME while waiting for main menu' }
        $cap = Get-WindowBitmap
        $blank = $cap.Blank; $mean = $cap.MeanLuma
        $cap.Bitmap.Dispose()
        if (-not $blank) { $stable++ } else { $stable = 0 }
        if ($stable -ge 3) { break }
        Start-Sleep -Milliseconds 350
    }
    if ($stable -lt 3) { throw 'main menu did not become visible within 40 s' }
    "boot: main menu visible after $($swMenu.ElapsedMilliseconds) ms (3 non-blank samples)"
    # Let the main-menu fade/intro settle: inputs sent during the fade-in can be
    # dropped (e.g. the first Up of Up x3), which navigates to the wrong page.
    Wait-Ms 2500
    Wait-Ms 800
    Focus-Game
} else {
    $g = Get-SweepGame
    $ini = Get-Sr4Ini
    $cur = ([string]$ini['language']).ToLowerInvariant()
    $expect = @('auto', '')
    if ($Language -eq 'uk') { $expect = @('uk') }
    elseif ($Language -eq 'en') { $expect = @('us', 'en') }
    elseif ($Language -eq 'fr') { $expect = @('fr') }
    if ($cur -and ($expect -notcontains $cur)) {
        Write-Warning "boot_at_main_menu: game already running (pid $($g.Pid)) with INI language='$cur' but this scenario expects '$Language'; running game left untouched"
        Note ("boot: running game pid=$($g.Pid) ini language=$cur (scenario expects $Language; not modified)")
    } else {
        Note ("boot: running game pid=$($g.Pid) ini language=$cur matches profile $Language")
    }
    Focus-Game
}
