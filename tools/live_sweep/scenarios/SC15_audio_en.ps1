# SC15_audio_en.ps1 - cold boot EN: options root row 4 (Audio; pause_options_audio):
# 6 rows on PC (Steam / non-Stadia, non-Epic): 1 Overall (slider 0..100), 2 SFX (slider),
# 3 Music (slider), 4 Voice (slider), 5 Voice enable toggle (3 options; the PC index map
# overwrites INTERACTIVE_MUSIC_INDEX with VOICE_CHAT_ENABLED_INDEX = 5), 6 Setup Mic button
# (Steam voice settings overlay; only present when not Stadia/Epic).  Subtitles/Radio/
# Interactive-music rows are not in the PC list (SUBTITLES_INDEX = -1).
#   * capture top + every row down to the bottom (row 6 or wrap to row 1 if the optional
#     Setup Mic row is absent)
#   * cycle the SFX slider on row 2 with the clamp-safe Left/Right helper
#   * cycle the row 5 toggle with Right then Left (toggles wrap -> original restored)
#   * F1 restore-defaults confirmation dialog + Esc cancel (never Enter)
#   * Esc back to the options root, Esc to the main menu.  Never Enter on row 6.
#
# Start state : cold boot, profile en, main menu top.
# Safety      : no Enter on row 6 (Setup Mic opens the Steam overlay); F1 dialog cancelled.
# Asserts     : INI unchanged, no language writes, slider/toggle visual restore, no blanks.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language en
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC15 Audio EN cold (options root row 4, 6 PC rows, slider + toggle cycles, F1 dialog cancel)'
$iniBefore = Get-IniSnapshot
$logPos = Get-LogCursor
Enter-OptionsFromMain
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Audio -WaitMs 1500
Shot 'audio_top_row1_overall'

Move-Selection -Dir Down -Count 1
Shot 'audio_row2_sfx'
Move-Selection -Dir Down -Count 1
Shot 'audio_row3_music'
Move-Selection -Dir Down -Count 1
Shot 'audio_row4_voice'
Move-Selection -Dir Down -Count 1
Shot 'audio_row5_voice_enable_toggle'
Move-Selection -Dir Down -Count 1
Shot 'audio_row6_setup_mic_or_wrap_row1'
Note 'row 6 may be Setup Mic (Steam/non-Epic build) or absent on an Epic/Stadia-like build (then the Down above wrapped to row 1)'

# row 6/row1 -> row 5 (toggle) via Up x1
Move-Selection -Dir Up -Count 1 -WaitMs 500
Shot 'audio_row5_toggle_selected'
Tap-Keys 'Right' -AfterMs 480
Shot 'audio_row5_toggle_right'
Tap-Keys 'Left' -AfterMs 480
Shot 'audio_row5_toggle_left_restored'

# row 5 -> row 2 (SFX slider): Up x3
Move-Selection -Dir Up -Count 3 -WaitMs 500
Shot 'audio_row2_sfx_selected'
Invoke-SliderRestoreCycle -Tag 'audio_sfx' -Label 'SFX volume slider (0..100, step 10)'

# F1 = restore defaults confirmation (options_audio_button_x default NO); Esc cancels
Tap-Keys 'F1' -AfterMs 900
Shot 'audio_f1_restore_defaults_dialog'
Tap-Keys 'Esc' -AfterMs 800
Shot 'audio_f1_dialog_cancelled'

Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged after audio slider/toggle cycles and cancelled F1 dialog'

# Esc on Audio accepts the (restored) options and pops back to the options root (row 4)
Invoke-Back -WaitMs 1300
Shot 'options_root_back'
Invoke-Back -WaitMs 1100
Shot 'main_menu_back'

$langWrites = Count-LogInRange -Pattern 'config: (apply|set) language=' -Start $logPos
Try-Assert -Condition ($langWrites -eq 0) -Message "no language write during Audio sweep (got $langWrites)"
Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged after leaving Audio'
Assert-CapturesOk -Context 'SC15'
Note 'SC15 done'
