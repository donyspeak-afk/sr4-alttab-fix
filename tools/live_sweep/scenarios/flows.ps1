# flows.ps1 - shared navigation helpers for the live_sweep scenarios.
# Dot-source after SweepLib and the boot helper:
#   . (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
#
# Static menu model (from the extracted/patched Lua, see README.md):
#   * main menu top: selection resets to row 1 on every draw; list wraps.  Live layouts seen:
#     6 rows [Continue, Campaign, Co-op, Settings, Extras, Quit] with saves, and 5 rows
#     [Campaign, Co-op, Settings, Extras, Quit] without Continue (clone/offline boot).
#     Settings is always 3rd from the bottom (Extras, Quit), so from row 1 Up x3 wraps to
#     Quit, Extras, Settings on BOTH layouts (never Down x3: on a 5-row list that is Extras).
#     NEVER press Esc at the main menu top (PC: opens the destructive quit-game confirmation).
#   * options root (PC, 5 rows): 1 Controls(Mouse), 2 Gameplay, 3 Display, 4 Audio, 5 SR4 FIX.
#     Entering from the main menu clears the menu stack -> row 1.
#     Opening row N pushes N's id on the menu stack (stack_add stores at the current depth and
#     increments it, so the child reads a nil slot and opens row 1).  Esc from the child pops
#     and the root restores row N.  The next page is reached from the last opened row with
#     Down x delta (mod 5).
#   * every list wraps at both ends (Vdo_mega_list:move_cursor / main_menu_top_list_move_cursor).
#   * toggles wrap on Left/Right (Right then Left always restores the original option).
#   * sliders clamp (Left then Right restores everything except a slider already at min).
#   * PC Display page: 14 rows, or 15 when DX11 + more than one display (the extra first row is
#     PLT_MENU_DISPLAY_INDEX).  Brightness is always the LAST row -> Up x1 from row 1 wraps
#     to it.  10 rows are visible at once.
#   * language dialog (SR4 FIX -> Enter on row 1 LANGUAGE): 10 entries in the order of
#     g_lang_defs in src/sr4_config.c: auto, us, fr, de, it, es, pl, ru, jp, uk (rows 1..10);
#     the current sr4fix.ini language is preselected; Enter selects (one config write + page
#     redraw), Esc cancels without a write.

$script:FlowOptionsRowCount = 5
$script:FlowOptionsRows = @{ Controls = 1; Gameplay = 2; Display = 3; Audio = 4; Sr4Fix = 5 }
$script:FlowLangCount = 10
$script:FlowLangRow = @{ auto = 1; us = 2; en = 2; fr = 3; de = 4; it = 5; es = 6; pl = 7; ru = 8; jp = 9; uk = 10 }

function Enter-OptionsFromMain {
    # main menu -> settings (options root).  Only valid on the main menu top (row 1 resets).
    # Up x3 from row 1 wraps: last row (Quit, not activated) -> Extras -> Settings on both the
    # 5-row (no Continue) and 6-row live layouts; Enter then opens the options root.
    Step 'main menu -> Up x3 (wrap: Quit -> Extras -> Settings), Enter -> options root'
    Tap-Keys 'Up x3,Enter' -AfterMs 1100
}

function Open-OptionsPage {
    # options root: move from the currently highlighted row to the target row, then Enter.
    param([int]$FromRow = 1, [Parameter(Mandatory=$true)][int]$ToRow, [int]$WaitMs = 1500)
    $delta = ((($ToRow - $FromRow) % $script:FlowOptionsRowCount) + $script:FlowOptionsRowCount) % $script:FlowOptionsRowCount
    if ($delta -gt 0) {
        Step ("options root: Down x{0} (row {1} -> row {2})" -f $delta, $FromRow, $ToRow)
        Tap-Keys ("Down x{0}" -f $delta) -AfterMs 550
    }
    Step ("options root: Enter on row {0}" -f $ToRow)
    Tap-Keys 'Enter' -AfterMs $WaitMs
}

function Invoke-Back {
    # press Esc (back / cancel) and wait for the pop animation.  NEVER call on the main menu top.
    param([int]$WaitMs = 1100)
    Step 'Esc (back/cancel)'
    Tap-Keys 'Esc' -AfterMs $WaitMs
}

function Move-Selection {
    # Down/Up/Left/Right x Count with a settle wait (wraps at both ends of every menu list).
    param([ValidateSet('Down','Up','Left','Right')][string]$Dir, [int]$Count = 1, [int]$WaitMs = 450)
    Step ("{0} x{1}" -f $Dir, $Count)
    Tap-Keys ("{0} x{1}" -f $Dir, $Count) -AfterMs $WaitMs
}

function Assert-CapturesOk {
    # non-blank capture guard (blank frames are counted by Save-SweepShotBitmap)
    param([string]$Context = 'capture')
    Try-Assert -Condition ($script:SweepBlankShots -eq 0) -Message ("$Context`: no blank frames captured (blank=$($script:SweepBlankShots), fallback=$($script:SweepFallbackShots))") | Out-Null
}

function Invoke-OptionsRootTour {
    # From the main menu top (row 1): open each of the 5 options root pages in order, capture
    # the page top, press Esc once (single pop back to the options root) and capture the root.
    # The root remembers the last opened row (menu stack), so the next page is reached with the
    # modulo-5 Down delta.  Nothing inside the pages is activated.
    param([int]$PageWaitMs = 1400, [int]$BackWaitMs = 1100)
    Enter-OptionsFromMain | Out-Null
    Shot 'options_root' | Out-Null
    $cur = 1
    foreach ($page in 1..$script:FlowOptionsRowCount) {
        Open-OptionsPage -FromRow $cur -ToRow $page -WaitMs $PageWaitMs | Out-Null
        Shot ("options_row{0}_page_top" -f $page) | Out-Null
        Invoke-Back -WaitMs $BackWaitMs | Out-Null
        Shot ("options_root_after_row{0}" -f $page) | Out-Null
        $cur = $page
    }
    Invoke-Back -WaitMs 1000 | Out-Null
    Shot 'main_menu_back' | Out-Null
}

function Invoke-ToggleCycleRestore {
    # Cycle the highlighted toggle with Right then Left.  Vdo_mega_list:move_slider wraps
    # toggles (num_options+1 -> 1, <1 -> num_options), so Right then Left always returns to the
    # original option value, regardless of which option is current.
    param([Parameter(Mandatory=$true)][string]$Tag, [string]$Label = 'toggle')
    Step ("toggle {0} ({1}): Right then Left cycles back to the original option (wrap semantics)" -f $Tag, $Label) | Out-Null
    Shot ($Tag + '_before') | Out-Null
    Tap-Keys 'Right' -AfterMs 500
    Shot ($Tag + '_right') | Out-Null
    Tap-Keys 'Left' -AfterMs 500
    Shot ($Tag + '_restored') | Out-Null
}

function Invoke-SliderRestoreCycle {
    # Cycle the highlighted slider with Left then Right.  Sliders clamp to [min,max], so Left is
    # a no-op when the slider already sits at its minimum and Right would then move it to
    # min+step.  The frame comparison before/after (with a movement-free noise baseline)
    # detects that case and presses one extra Left to return to the minimum.
    param([Parameter(Mandatory=$true)][string]$Tag, [string]$Label = 'slider', [int]$SettleMs = 650, [double]$FloorPercent = 0.004)
    Step ("slider {0} ({1}): Left then Right (clamp-safe; baseline noise measured first)" -f $Tag, $Label) | Out-Null
    $a1 = Shot ($Tag + '_before')
    Wait-Ms 400
    $a2 = Shot ($Tag + '_before_b')
    $noise = [double](Get-ImageDiff -PathA $a1 -PathB $a2 -Step 1 -PixelThreshold 16)
    $limit = [Math]::Max($FloorPercent, ($noise * 3.0) + 0.001)
    Tap-Keys 'Left' -AfterMs 250
    $b = Shot ($Tag + '_left') -SettleMs $SettleMs
    Tap-Keys 'Right' -AfterMs 250
    $c = Shot ($Tag + '_left_right') -SettleMs $SettleMs
    $d = [double](Get-ImageDiff -PathA $a2 -PathB $c -Step 1 -PixelThreshold 16)
    if ($d -le $limit) {
        Note ("slider {0}: Left then Right restored the original value (diff vs before {1}% <= limit {2}%, baseline noise {3}%)" -f $Tag, [math]::Round($d, 4), [math]::Round($limit, 4), [math]::Round($noise, 4))
        Try-Assert -Condition $true -Message ("slider {0} ({1}): original value visually restored after Left then Right (diff {2}% <= {3}%)" -f $Tag, $Label, [math]::Round($d, 4), [math]::Round($limit, 4)) | Out-Null
        return
    }
    # Left was a no-op (slider at min) and Right moved it to min+step -> one more Left restores.
    Tap-Keys 'Left' -AfterMs 250
    $e = Shot ($Tag + '_corrected_extra_left') -SettleMs $SettleMs
    $d2 = [double](Get-ImageDiff -PathA $a2 -PathB $e -Step 1 -PixelThreshold 16)
    $ok = ($d2 -le $limit)
    Note ("slider {0}: Left+Right differed from before ({1}% > {2}%; baseline noise {3}%) -> Left was a no-op at min; pressed one extra Left; diff after {4}% (ok={5})" -f $Tag, [math]::Round($d, 4), [math]::Round($limit, 4), [math]::Round($noise, 4), [math]::Round($d2, 4), $ok)
    Try-Assert -Condition $ok -Message ("slider {0} ({1}): original value visually restored after min-boundary correction (diff {2}% <= {3}%)" -f $Tag, $Label, [math]::Round($d2, 4), [math]::Round($limit, 4)) | Out-Null
}

function Move-ListSelectionInDialog {
    # moves the highlight inside the 10-entry language dialog (wraps at both ends)
    param([Parameter(Mandatory=$true)][string]$FromCode, [Parameter(Mandatory=$true)][string]$ToCode, [int]$SettleMs = 300)
    $fromKey = $FromCode.ToLowerInvariant()
    $toKey = $ToCode.ToLowerInvariant()
    if (-not $script:FlowLangRow.ContainsKey($fromKey)) { throw "Unknown language code '$FromCode'" }
    if (-not $script:FlowLangRow.ContainsKey($toKey)) { throw "Unknown language code '$ToCode'" }
    $from = [int]$script:FlowLangRow[$fromKey]
    $to = [int]$script:FlowLangRow[$toKey]
    $delta = ((($to - $from) % $script:FlowLangCount) + $script:FlowLangCount) % $script:FlowLangCount
    if ($delta -eq 0) { return }
    if ($delta -le 5) {
        Step ("language dialog: Down x{0} (row {1} -> row {2} = {3})" -f $delta, $from, $to, $toKey) | Out-Null
        Tap-Keys ("Down x{0}" -f $delta) -AfterMs $SettleMs
    } else {
        $up = $script:FlowLangCount - $delta
        Step ("language dialog: Up x{0} (row {1} -> row {2} = {3})" -f $up, $from, $to, $toKey) | Out-Null
        Tap-Keys ("Up x{0}" -f $up) -AfterMs $SettleMs
    }
}

function Invoke-LanguageDialogPick {
    # On the SR4 FIX page with row 1 LANGUAGE highlighted: Enter opens the native language
    # dialog (current language preselected), move to -ToCode, capture, Enter selects (closes
    # the dialog, writes sr4fix.ini once, redraws the page with selection row 1).
    param([Parameter(Mandatory=$true)][string]$FromCode, [Parameter(Mandatory=$true)][string]$ToCode,
          [Parameter(Mandatory=$true)][string]$ShotPrefix, [int]$OpenWaitMs = 1300, [int]$SelectWaitMs = 1300)
    Step ("language dialog: Enter on LANGUAGE (current=$FromCode) -> select $ToCode") | Out-Null
    Tap-Keys 'Enter' -AfterMs $OpenWaitMs
    Shot ($ShotPrefix + '_dialog_open') | Out-Null
    Move-ListSelectionInDialog -FromCode $FromCode -ToCode $ToCode
    Shot ($ShotPrefix + '_dialog_on_' + $ToCode) | Out-Null
    Step ("language dialog: Enter selects $ToCode") | Out-Null
    Tap-Keys 'Enter' -AfterMs $SelectWaitMs
    Shot ($ShotPrefix + '_after_select_' + $ToCode) | Out-Null
}

function Assert-LanguageWrite {
    # Exactly -Expected "config: set language=<code>" lines since -Start and INI value <code>.
    param([Parameter(Mandatory=$true)][long]$Start, [Parameter(Mandatory=$true)][string]$Code, [int]$Expected = 1)
    $codeL = $Code.ToLowerInvariant()
    $n = Count-LogInRange -Pattern ('config: set language=' + [regex]::Escape($codeL) + '(?=\s|$)') -Start $Start
    $applyN = Count-LogInRange -Pattern ('config: apply language=' + [regex]::Escape($codeL) + '(?=\s|$)') -Start $Start
    Try-Assert -Condition ($n -eq $Expected) -Message ("exactly {0} 'config: set language={1}' log line(s) after the selection (got {2})" -f $Expected, $codeL, $n) | Out-Null
    $ini = Get-Sr4Ini
    $cur = ([string]$ini['language']).ToLowerInvariant()
    Try-Assert -Condition ($cur -eq $codeL) -Message ("sr4fix.ini language={0} after selecting {1} (got '{2}')" -f $codeL, $codeL, $cur) | Out-Null
    Note ("language write evidence: 'config: set language={0}' lines={1}, 'config: apply language={0}' lines={2}, sr4fix.ini language={3}" -f $codeL, $n, $applyN, $cur)
}
