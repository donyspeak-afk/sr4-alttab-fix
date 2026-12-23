# SC20_r133_subtitles_uk.ps1 - r133 subtitle toggle + tooltip live check (UK).
#
# Start state : cold boot, profile uk (language=uk, subtitles_en=0), main menu top.
# Safety      : keyboard only on the SR4 FIX page (row 2 toggle Right/Left, restore);
#               never Esc on the main menu top.
# Asserts     : Right sets subtitles_en=1 (exactly one config set line, only that key changed),
#               Left restores subtitles_en=0 (exactly one set line), INI identical to start;
#               the subtitles flag setter hook line is present at boot; captures non-blank.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language uk
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC20 r133 subtitles toggle UK (row 2: OFF -> ON -> OFF, INI/keys/log assertions)'
$iniStart = Get-IniSnapshot
Note ("start ini: subtitles_en=$($iniStart.Values['subtitles_en']) language=$($iniStart.Values['language'])")
$hookLines = Get-LogLinesInRange -Pattern 'loc: subtitles flag setter hooked' -Start 0
Try-Assert -Condition ($hookLines.Count -ge 1) -Message ("boot log: subtitles flag setter hook active (lines={0})" -f $hookLines.Count)
$capHook = (Get-LogLinesInRange -Pattern 'caption: HUD subtitle funnel hooked at rva 0x3d18f0 \(stub [0-9A-F]+, tramp [0-9A-F]+; 10980 reverse EN->UK entries, 542751 EN units, max 543 wchars\)' -Start 0).Count
Try-Assert -Condition ($capHook -eq 1) -Message ("boot log: r135 caption HUD subtitle funnel hook active (lines={0})" -f $capHook)

Enter-OptionsFromMain
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1600
Shot 'sr4fix_uk_top' -SettleMs 300
Move-Selection -Dir Down -Count 1 -WaitMs 550
Shot 'sr4fix_uk_subtitles_selected_off'

$logOn = Get-LogCursor
Tap-Key -Name 'Right' -HoldMs 90 -GapMs 260
Wait-Ms 750
Shot 'sr4fix_uk_subtitles_on'
$setOn = (Get-LogLinesInRange -Pattern 'config: set subtitles_en=1 changed=1 saved=1' -Start $logOn).Count
Try-Assert -Condition ($setOn -eq 1) -Message ("Right: exactly one 'config: set subtitles_en=1 changed=1 saved=1' (got {0})" -f $setOn)
$iniOn = Get-Sr4Ini
Try-Assert -Condition ([string]$iniOn['subtitles_en'] -eq '1') -Message ("Right: sr4fix.ini subtitles_en=1 (got '{0}')" -f $iniOn['subtitles_en'])
$snapMid = Get-IniSnapshot
$diffsOn = @(Compare-Sr4Ini -Snapshot $iniStart)
Try-Assert -Condition (($diffsOn.Count -eq 1) -and ($diffsOn[0] -match '^subtitles_en:')) -Message ("only subtitles_en changed in sr4fix.ini (diffs: {0})" -f ($diffsOn -join '; '))

$logOff = Get-LogCursor
Tap-Key -Name 'Left' -HoldMs 90 -GapMs 260
Wait-Ms 750
Shot 'sr4fix_uk_subtitles_back_off'
$setOff = (Get-LogLinesInRange -Pattern 'config: set subtitles_en=0 changed=1 saved=1' -Start $logOff).Count
Try-Assert -Condition ($setOff -eq 1) -Message ("Left: exactly one 'config: set subtitles_en=0 changed=1 saved=1' (got {0})" -f $setOff)
Assert-IniUnchanged -Snapshot $iniStart -Message 'sr4fix.ini identical to start after subtitles OFF -> ON -> OFF'

# row 3 tooltip (skip startup loading) and back
Move-Selection -Dir Down -Count 1 -WaitMs 550
Shot 'sr4fix_uk_row3_skipboot_selected'
Move-Selection -Dir Up -Count 1 -WaitMs 450
Invoke-Back -WaitMs 1200
Shot 'options_root_back'
Invoke-Back -WaitMs 1100
Shot 'main_menu_back'
$langWrites = (Get-LogLinesInRange -Pattern 'config: (apply|set) language=' -Start $logOn).Count
Try-Assert -Condition ($langWrites -eq 0) -Message ("no language writes during subtitles scenario (got {0})" -f $langWrites)
Assert-IniUnchanged -Snapshot $iniStart -Message 'sr4fix.ini unchanged at end of subtitles scenario'
Assert-CapturesOk -Context 'SC20'
Note 'SC20 done'
