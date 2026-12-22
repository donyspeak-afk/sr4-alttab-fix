# quick_tour_common.ps1 - shared implementation of the quick tours (uk / en).
# Open every options root page (Controls, Gameplay, Display, Audio, SR4 FIX), capture the
# top, cycle one toggle (Right then Left) and one slider (Left then Right, clamp-safe),
# capture + cancel the F1 dialog on every page, and run the intended language round trip
# on SR4 FIX (select the other language, then restore the starting language).
# Display is capture-only: no Enter/Left/Right on any row, never F2 (apply).
# Asserts: the ONLY INI changes in the whole tour are the two intended language writes.
param([Parameter(Mandatory=$true)][ValidateSet('uk','en')][string]$Language)

. (Join-Path $script:SweepLibDir ('scenarios\boot_at_main_menu.ps1')) -Language $Language
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')

$otherLang = 'us'
$startCode = 'uk'
if ($Language -eq 'en') { $otherLang = 'uk'; $startCode = 'us' }
Note ("quick tour {0} cold: all 5 options pages, toggle+slider cycles, F1 dialogs cancelled, language round trip {1} -> {2} -> {1}" -f $Language, $startCode, $otherLang)
$iniBefore = Get-IniSnapshot
$logPos = Get-LogCursor

Enter-OptionsFromMain
Shot 'options_root'

# ---- 1 Controls (row 1): row 2 toggle, row 5 slider, F1 dialog
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Controls -WaitMs 1500
Shot 'controls_top'
Move-Selection -Dir Down -Count 1 -WaitMs 450
Shot 'controls_row2_invert_y_selected'
Invoke-ToggleCycleRestore -Tag 'controls_invert_y' -Label 'invert Y toggle'
Move-Selection -Dir Down -Count 3 -WaitMs 450
Shot 'controls_row5_vert_sensitivity_selected'
Invoke-SliderRestoreCycle -Tag 'controls_vert_sensitivity' -Label 'vertical sensitivity slider (0..100)'
Tap-Keys 'F1' -AfterMs 900
Shot 'controls_f1_restore_defaults_dialog'
Tap-Keys 'Esc' -AfterMs 850
Shot 'controls_f1_dialog_cancelled'
Invoke-Back -WaitMs 1250
Shot 'options_root_after_controls'

# ---- 2 Gameplay (row 2): row 1 difficulty toggle, F1 dialog
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Gameplay -WaitMs 1500
Shot 'gameplay_top'
Invoke-ToggleCycleRestore -Tag 'gameplay_difficulty' -Label 'difficulty toggle'
Tap-Keys 'F1' -AfterMs 900
Shot 'gameplay_f1_restore_defaults_dialog'
Tap-Keys 'Esc' -AfterMs 850
Shot 'gameplay_f1_dialog_cancelled'
Invoke-Back -WaitMs 1250
Shot 'options_root_after_gameplay'

# ---- 3 Display (row 3): CAPTURE-ONLY (no Enter/Left/Right, never F2), F1 dialog + Esc
Open-OptionsPage -FromRow 2 -ToRow $script:FlowOptionsRows.Display -WaitMs 1600
Shot 'display_top_capture_only'
Tap-Keys 'F1' -AfterMs 950
Shot 'display_f1_autodetect_dialog'
Tap-Keys 'Esc' -AfterMs 850
Shot 'display_f1_dialog_cancelled'
Invoke-Back -WaitMs 1400
Shot 'options_root_after_display'

# ---- 4 Audio (row 4): row 1 Overall slider, row 5 toggle, F1 dialog
Open-OptionsPage -FromRow 3 -ToRow $script:FlowOptionsRows.Audio -WaitMs 1500
Shot 'audio_top'
Invoke-SliderRestoreCycle -Tag 'audio_overall' -Label 'overall volume slider (0..100)'
Move-Selection -Dir Down -Count 4 -WaitMs 500
Shot 'audio_row5_voice_enable_selected'
Invoke-ToggleCycleRestore -Tag 'audio_voice_enable' -Label 'voice enable toggle (3 options)'
Tap-Keys 'F1' -AfterMs 900
Shot 'audio_f1_restore_defaults_dialog'
Tap-Keys 'Esc' -AfterMs 850
Shot 'audio_f1_dialog_cancelled'
Invoke-Back -WaitMs 1250
Shot 'options_root_after_audio'

# ---- 5 SR4 FIX (row 5): language dialog cancel (no write), then intended round trip
Open-OptionsPage -FromRow 4 -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1500
Shot 'sr4fix_page'
Tap-Keys 'Enter' -AfterMs 1250
Shot 'language_dialog_open'
Invoke-Back -WaitMs 1000
Shot 'sr4fix_after_language_cancel'
$w0 = Count-LogInRange -Pattern 'config: (apply|set) language=' -Start $logPos
Try-Assert -Condition ($w0 -eq 0) -Message "no language write while opening and cancelling the dialog (got $w0)"

$logOther = Get-LogCursor
Invoke-LanguageDialogPick -FromCode $startCode -ToCode $otherLang -ShotPrefix 'language_pick_other'
Assert-LanguageWrite -Start $logOther -Code $otherLang -Expected 1
$diffs = @(Compare-Sr4Ini -Snapshot $iniBefore)
Try-Assert -Condition (($diffs.Count -eq 1) -and ($diffs[0] -match '^language:')) -Message ("only 'language' changed in sr4fix.ini after selecting {0} (diffs: {1})" -f $otherLang, ($diffs -join '; '))
Note ("screen observed after selecting {0}: sr4fix.ini language={1} (R131-B live language switch: sr4_config.c reloads the engine tables live and SR4 FIX redraws; shots show the actual screen)" -f $otherLang, (Get-Sr4Ini)['language'])

$logBack = Get-LogCursor
Invoke-LanguageDialogPick -FromCode $otherLang -ToCode $startCode -ShotPrefix 'language_pick_back'
Assert-LanguageWrite -Start $logBack -Code $startCode -Expected 1
Assert-IniUnchanged -Snapshot $iniBefore -Message ("sr4fix.ini identical to the start snapshot after restoring language {0}" -f $startCode)

Invoke-Back -WaitMs 1250
Shot 'options_root_after_sr4fix'
Invoke-Back -WaitMs 1100
Shot 'main_menu_back'

$totalSet = Count-LogInRange -Pattern 'config: set language=' -Start $logPos
Try-Assert -Condition ($totalSet -eq 2) -Message "exactly 2 'config: set language=' log lines in the whole tour (one per intended language selection; got $totalSet)"
Assert-IniUnchanged -Snapshot $iniBefore -Message 'sr4fix.ini untouched apart from the intended language round trip (identical to start at end)'
Assert-CapturesOk -Context ("quick tour $Language")
Note ("quick tour {0} done" -f $Language)
