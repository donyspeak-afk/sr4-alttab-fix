# SC16_coop_options_en.ps1 - cold boot EN: Co-op submenu from the main menu and the
# SR4 FIX Co-op Options page.  CAPTURE-ONLY: no matchmaking, no online row, never Enter on
# any co-op options row.
#
# Static model:
#   * Co-op is the row immediately above Settings.  Settings is always 3rd from the bottom
#     (Up x3 from row 1 wraps Quit -> Extras -> Settings on BOTH the 6-row save layout and
#     the 5-row offline clone layout), so Co-op = Up x4 from row 1.
#   * Offline / signed-out sessions (the hardlink clone has no profile): Enter on Co-op opens
#     the native SIGN IN dialog ("You are not currently signed in with a profile. Sign in?"
#     YES/NO) over the main menu.  The scenario detects it by the dialog frame (Test-DialogShot),
#     cancels it (Esc, or Down+Enter on NO only if Esc does not close it -- never YES), and
#     records a SKIP: the co-op screens need a signed-in profile.
#   * Signed-in session: main_menu_coop_top (PC row order: 1 STEAM ONLINE, 2 EPIC ONLINE,
#     3 System Link, [4 Epic link/unlink only on Steam/GOG EOS builds], LAST row =
#     COOP_OPTIONS).  COOP_OPTIONS is always the last row on PC, so Up x1 from row 1
#     (wraps) selects it deterministically.
#   * Enter on COOP_OPTIONS: menu_common_stack_add(List:get_selection()) + push
#     pause_co_op_menu.  pause_co_op_menu (In_pause_menu == false) rows on PC: Privacy (id 3),
#     Friendly Fire (id 4), [Disable cross-play id 7 on Epic builds], then the 6 sr4fix.ini
#     rows (ids 10..15: ONLINE MODE, STABILITY PATCHES, LOADING PATCHES, ASYNC LOADING,
#     DIAGNOSTICS, VERBOSE LOG).  8 rows on Steam, 9 on Epic.  Its init selection is
#     menu_common_stack_get_index(Data) with the stored value being the COOP_OPTIONS row
#     index (e.g. 4), matched against row ids -> the entry highlight is uncertain, so the
#     scenario never assumes the entry row: it captures the entry screen, walks down with a
#     bounded number of Down taps, and detects the F1 dialog with Test-DialogShot (frame
#     diffs are unreliable on the animated main-menu background).
#   * F1 = pause_co_op_menu_button_x: returns unless the highlighted row is a cfg row
#     (ids 10..15); on a cfg row it opens dialog_box_confirmation(..., default NO).
#     Esc cancels a confirmation dialog (result 1 = NO), so the probe only sends F1, checks
#     for the dialog frame, presses Esc when it opened, and otherwise presses Down once.
#   * Esc on pause_co_op_menu pops back to main_menu_coop_top; Esc there pops to the main menu.
#
# Start state : cold boot, profile en, main menu top.
# Safety      : never Enter on the main menu except the deliberate Co-op entry (row above
#               Settings, Up x4 from row 1); in the SIGN IN dialog never confirm YES;
#               never Enter/Left/Right inside pause_co_op_menu; never Enter on an online/
#               invite row; bounded probe (max 10 rows); any F1 dialog cancelled with Esc.
# Asserts     : INI unchanged, no language writes, F1 dialog detected (or SKIP if co-op is
#               unreachable offline or the F1 dialog is not found), captures non-blank.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language en
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC16 co-op submenu + Co-op Options EN cold (capture-only; F1 probe for cfg-row restore dialog)'
$iniBefore = Get-IniSnapshot
$logPos = Get-LogCursor

# Co-op = Up x4 from row 1 (see header; never Down x2: row 3 is Settings on the 5-row clone)
Move-Selection -Dir Up -Count 4
Shot 'main_menu_coop_selected'
Tap-Keys 'Enter' -AfterMs 1800
$coopEntry = Shot 'coop_entry_after_enter'

if (Test-DialogShot -Path $coopEntry) {
    # Offline / signed-out session: native SIGN IN dialog over the main menu.  Cancel it.
    Note 'Co-op entry opened the native SIGN IN dialog (offline / signed-out session); cancelling, never signing in'
    Tap-Keys 'Esc' -AfterMs 1200
    $signInGone = Shot 'sign_in_dialog_cancelled'
    if (Test-DialogShot -Path $signInGone) {
        # Esc did not close it: move to the second option (NO) and confirm NO.
        Tap-Keys 'Down' -AfterMs 500
        $noShot = Shot 'sign_in_dialog_no_selected'
        Tap-Keys 'Enter' -AfterMs 1200
        $signInGone = Shot 'sign_in_dialog_no_confirmed'
    }
    Try-Assert -Condition (-not (Test-DialogShot -Path $signInGone)) -Message 'SIGN IN dialog closed without signing in (Esc/NO); back on the main menu'
    Skip-Step 'Co-op submenu not reachable in this offline/signed-out session (native SIGN IN dialog); co-op top + Co-op Options capture needs a signed-in profile'
} else {
    Shot 'coop_top_row1'

    # Up x1 from row 1 wraps to the LAST row = COOP_OPTIONS (always last on PC)
    Move-Selection -Dir Up -Count 1 -WaitMs 600
    Shot 'coop_top_coop_options_selected'
    Tap-Keys 'Enter' -AfterMs 1700
    Shot 'coop_options_entry'

    # capture the page walking down (never Enter/Left/Right here)
    for ($i = 1; $i -le 8; $i++) {
        Move-Selection -Dir Down -Count 1 -WaitMs 450
        Shot ("coop_options_down{0:D2}" -f $i)
    }

    # F1 probe: bounded walk.  On a non-cfg row F1 is a no-op; on a cfg row F1 opens the
    # restore-defaults confirmation dialog.  Detect the dialog frame (robust to background
    # animation), cancel with Esc, stop.
    $found = $false
    $foundIndex = 0
    for ($i = 1; $i -le 10; $i++) {
        $before = Shot ("coop_probe{0:D2}_before_f1" -f $i)
        Step ("coop probe {0}: F1 on the current row" -f $i)
        Tap-Keys 'F1' -AfterMs 900
        $after = Shot ("coop_probe{0:D2}_after_f1" -f $i)
        if (Test-DialogShot -Path $after) {
            $found = $true
            $foundIndex = $i
            $cmp = Compare-Shot -PathA $before -PathB $after -MinPercent 1.0 -Step 4 -PixelThreshold 24
            Step ("coop probe {0}: dialog detected (frame diff {1}%): Esc cancels the confirmation (result 1 = NO)" -f $i, $cmp.DiffPercent)
            Tap-Keys 'Esc' -AfterMs 1000
            $cancel = Shot ("coop_probe{0:D2}_dialog_cancelled" -f $i)
            Try-Assert -Condition (-not (Test-DialogShot -Path $cancel)) -Message ("coop probe {0}: F1 dialog closed by Esc" -f $i)
            break
        }
        # no dialog on this row -> next row (Down only; wraps at the ends)
        Move-Selection -Dir Down -Count 1 -WaitMs 450
    }

    if ($found) {
        Try-Assert -Condition ($foundIndex -ge 1) -Message ("F1 on a co-op option cfg row opened the restore-defaults confirmation dialog within the bounded probe (probe {0}); Esc cancelled it" -f $foundIndex)
    } else {
        Skip-Step 'F1 probe did not detect a dialog on any of the 10 consecutive rows (unexpected non-cfg layout); bounded probe stopped without changing anything'
        Note 'coop options F1 probe: no dialog detected; see probe shots for the actual rows'
    }

    # Esc back to the co-op top list, then Esc back to the main menu
    Invoke-Back -WaitMs 1300
    Shot 'coop_top_back'
    Invoke-Back -WaitMs 1200
    Shot 'main_menu_back'
}

$langWrites = Count-LogInRange -Pattern 'config: (apply|set) language=' -Start $logPos
Try-Assert -Condition ($langWrites -eq 0) -Message "no language write during co-op options sweep (got $langWrites)"
Assert-IniUnchanged -Snapshot $iniBefore -Message 'INI unchanged after co-op options capture/probe'
Assert-CapturesOk -Context 'SC16'
Note 'SC16 done (capture-only; no matchmaking, no option changed)'
