# smoke.ps1 - minimal sanity scenario: capture current screen, tap one key, capture again.
# Usage: run_sweep.ps1 -Scenario scenarios\smoke.ps1 -OutRoot <dir> -Tag test
Note 'smoke start'
Shot 'smoke_before'
Tap-Key -Name 'Down'
Wait-Ms 400
Shot 'smoke_after_down'
Tap-Key -Name 'Up'
Wait-Ms 400
Get-Sr4Ini | ForEach-Object { "ini: $($_.Key)=$($_.Value)" }
