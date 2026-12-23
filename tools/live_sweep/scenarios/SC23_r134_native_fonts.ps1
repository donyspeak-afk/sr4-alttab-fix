# SC23_r134_native_fonts.ps1 - r134 native Ukrainian font/text verification.
#
# Verifies the native engine path for Ukrainian (no DirectWrite overlay):
#   1. Cold boot with profile en (US): native font hook installs, fonts load
#      unpatched, no UK glyph patch/upload lines.
#   2. SR4 FIX -> LANGUAGE -> UK: same-index US(0)->US(0) reload=0 switch with
#      the config already set to uk; the already-loaded body/header VF3 fonts
#      are found by the registry-scan fallback, patched (8 body / 6 header
#      glyph slots), their atlas boxes uploaded (1 box 7056 B / 9 boxes
#      44800 B), and the Ukrainian pages render natively with zero overlay
#      frames ("unicode: overlay drawn" must not appear).
#   3. UK pages: options root, Display page scrolled through all rows, back to
#      main menu; captures must be non-blank and INI/settings unchanged.
#   4. Cross-index UK(0)->FR(5) reload=1: FR fonts load unpatched (records
#      cleared outside UK mode, no failure). FR(5)->UK(0) reload=1: US fonts
#      are patched through the loader hook and their atlases uploaded again;
#      UK pages render natively with zero overlay frames.
#
# Start state : cold boot, profile en (language=us), main menu top, 1280x720
#               windowed clone. INI must be identical to the start snapshot at
#               the end (us).
# Safety      : keyboard only inside options/SR4 FIX/chooser; no Esc on the
#               main menu top; never F2; Display capture-only.
. (Join-Path $script:SweepLibDir 'scenarios\boot_at_main_menu.ps1') -Language en
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC23 r134 native UK fonts: us->uk same-index registry scan, pages, uk->fr->uk loader hook'
$iniStart = Get-IniSnapshot
$bootStart = 0
if (Get-Variable -Name startLogPos -ErrorAction SilentlyContinue) { $bootStart = [long]$startLogPos }
$logBoot = Get-LogCursor

# ---- 0. boot markers: hook installed + data valid, US boot leaves fonts unpatched
$hookN = (Get-LogLinesInRange -Pattern 'native font: loader 0xbf8870 hooked .*UK glyph patch data valid \(8 \+ 6 slots\)' -Start $bootStart).Count
Try-Assert -Condition ($hookN -ge 1) -Message ("boot: native font loader hook install + data valid logged (lines={0})" -f $hookN)
$usPatched = (Get-LogLinesInRange -Pattern 'native font: (font_body\.peg|font_header_pc\.peg) VF3 (patched|patch already present)' -Start $bootStart).Count
Try-Assert -Condition ($usPatched -eq 0) -Message ("boot: US cold boot leaves VF3 fonts unpatched (patch lines={0})" -f $usPatched)
$usUpload = (Get-LogLinesInRange -Pattern 'native font: uploaded .* atlas patch' -Start $bootStart).Count
Try-Assert -Condition ($usUpload -eq 0) -Message ("boot: US cold boot performs no atlas upload (lines={0})" -f $usUpload)
$overlayBoot = (Get-LogLinesInRange -Pattern 'unicode: overlay drawn' -Start $bootStart -Exclude 'ZZZ_never_match').Count
Try-Assert -Condition ($overlayBoot -eq 0) -Message ("boot: US main menu draws zero overlay frames (lines={0})" -f $overlayBoot)
Shot 'main_menu_us_boot' -SettleMs 350

# ---- 1. same-index US -> UK via SR4 FIX LANGUAGE chooser
Enter-OptionsFromMain
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1600
Shot 'sr4fix_us_before'
$logPick = Get-LogCursor
Invoke-LanguageDialogPick -FromCode us -ToCode uk -ShotPrefix 'pick_uk_sameidx' -SelectWaitMs 2200
Shot 'sr4fix_uk_after_sameidx' -SettleMs 250

$apply = (Get-LogLinesInRange -Pattern 'config: apply language=uk saved=1 live_switch=1 code=US index=0' -Start $logPick).Count
Try-Assert -Condition ($apply -eq 1) -Message ("us->uk: config apply language=uk saved=1 live_switch=1 code=US index=0 logged (got {0})" -f $apply)
$okSame = (Get-LogLinesInRange -Pattern 'loc: live switch ok .*old=US\(0\) new=US\(0\) reload=0 elapsed=\d+ms' -Start $logPick).Count
Try-Assert -Condition ($okSame -ge 1) -Message ("us->uk: same-index live switch ok old=US(0) new=US(0) reload=0 logged (got {0})" -f $okSame)
$patBody = (Get-LogLinesInRange -Pattern 'native font: font_body\.peg VF3 (patched|patch already present) in memory \(registry scan, 8 glyph slots, tex handle 0x[0-9a-f]{8}, gen \d+\)' -Start $logPick).Count
Try-Assert -Condition ($patBody -ge 1) -Message ("us->uk: body VF3 patched via registry scan (8 slots, got {0})" -f $patBody)
$patHead = (Get-LogLinesInRange -Pattern 'native font: font_header_pc\.peg VF3 (patched|patch already present) in memory \(registry scan, 6 glyph slots, tex handle 0x[0-9a-f]{8}, gen \d+\)' -Start $logPick).Count
Try-Assert -Condition ($patHead -ge 1) -Message ("us->uk: header VF3 patched via registry scan (6 slots, got {0})" -f $patHead)
$upBody = (Get-LogLinesInRange -Pattern 'native font: uploaded font_body\.peg atlas patch \(handle 0x[0-9a-f]{8}, gen \d+, 1 mip box\(es\), 7056 bytes\)' -Start $logPick).Count
Try-Assert -Condition ($upBody -ge 1) -Message ("us->uk: body atlas uploaded (1 box, 7056 bytes, got {0})" -f $upBody)
$upHead = (Get-LogLinesInRange -Pattern 'native font: uploaded font_header_pc\.peg atlas patch \(handle 0x[0-9a-f]{8}, gen \d+, 9 mip box\(es\), 44800 bytes\)' -Start $logPick).Count
Try-Assert -Condition ($upHead -ge 1) -Message ("us->uk: header atlas uploaded (9 boxes, 44800 bytes, got {0})" -f $upHead)
$rawUkSame = (Get-LogLinesInRange -Pattern 'unicode: raw UK text routed to overlay' -Start $logPick -Exclude 'ZZZ_never_match').Count
Try-Assert -Condition ($rawUkSame -eq 0) -Message ("us->uk: zero raw UK text routed to overlay after same-index switch (got {0})" -f $rawUkSame)
$cloneBody = (Get-LogLinesInRange -Pattern 'native font: font_body\.peg atlas cloned\+views swapped \(handle 0x[0-9a-f]{8}, gen \d+, 512x512 mips=1 src fmt=73 usage=1 -> DEFAULT, views=1/1, srv fmt=\d+/\d+, record [0-9A-Fa-f]+\)' -Start $logPick).Count
Try-Assert -Condition ($cloneBody -ge 1) -Message ("us->uk: body atlas cloned+views swapped (got {0})" -f $cloneBody)
$cloneHead = (Get-LogLinesInRange -Pattern 'native font: font_header_pc\.peg atlas cloned\+views swapped \(handle 0x[0-9a-f]{8}, gen \d+, 1024x1024 mips=9 src fmt=76 usage=1 -> DEFAULT, views=1/1, srv fmt=\d+/\d+, record [0-9A-Fa-f]+\)' -Start $logPick).Count
Try-Assert -Condition ($cloneHead -ge 1) -Message ("us->uk: header atlas cloned+views swapped (got {0})" -f $cloneHead)

# ---- 2. UK pages: options root, Display scrolled through all rows, main menu
Invoke-Back -WaitMs 1300
Shot 'options_root_uk_native' -SettleMs 300
Open-OptionsPage -FromRow $script:FlowOptionsRows.Sr4Fix -ToRow $script:FlowOptionsRows.Display -WaitMs 1600
Shot 'display_uk_native_top'
for ($i = 2; $i -le 14; $i++) { Move-Selection -Dir Down -Count 1 -WaitMs 430; Shot ("display_uk_native_row{0:D2}" -f $i) }
Move-Selection -Dir Down -Count 1 -WaitMs 450
Shot 'display_uk_native_after_extra_down'
Invoke-Back -WaitMs 1400
Shot 'options_root_uk_native_after_display'
Invoke-Back -WaitMs 1100
Shot 'main_menu_uk_native'
$rawUkPages = (Get-LogLinesInRange -Pattern 'unicode: raw UK text routed to overlay' -Start $logPick -Exclude 'ZZZ_never_match').Count
Try-Assert -Condition ($rawUkPages -eq 0) -Message ("us->uk pages: zero raw UK text routed to overlay across options/Display/main menu (got {0})" -f $rawUkPages)

# ---- 3. cross-index UK(0) -> FR(5): fonts reload unpatched
Enter-OptionsFromMain
Open-OptionsPage -FromRow 1 -ToRow $script:FlowOptionsRows.Sr4Fix -WaitMs 1600
Shot 'sr4fix_uk_before_fr' -SettleMs 250
$logFr = Get-LogCursor
Invoke-LanguageDialogPick -FromCode uk -ToCode fr -ShotPrefix 'pick_fr' -SelectWaitMs 2200
Shot 'sr4fix_fr_after_uk' -SettleMs 250
$okFr = (Get-LogLinesInRange -Pattern 'loc: live switch ok .*old=US\(0\) new=FR\(5\) reload=1 elapsed=\d+ms' -Start $logFr).Count
Try-Assert -Condition ($okFr -ge 1) -Message ("uk->fr: cross-index live switch ok old=US(0) new=FR(5) reload=1 logged (got {0})" -f $okFr)
$clearN = (Get-LogLinesInRange -Pattern 'native font: (font_body\.peg|font_header_pc\.peg) reloaded outside UK mode \(loader hook\); recorded patch state cleared' -Start $logFr).Count
Try-Assert -Condition ($clearN -ge 2) -Message ("uk->fr: both UK fonts reloaded unpatched, patch state cleared (got {0})" -f $clearN)
$overlayFr = (Get-LogLinesInRange -Pattern 'unicode: overlay drawn' -Start $logFr -End (Get-LogCursor) -Exclude 'ZZZ_never_match').Count
Try-Assert -Condition ($overlayFr -eq 0) -Message ("uk->fr: FR SR4 FIX page uses no overlay frames (got {0})" -f $overlayFr)

# ---- 4. cross-index FR(5) -> UK(0): loader hook patches reloaded US fonts
$logUkBack = Get-LogCursor
Invoke-LanguageDialogPick -FromCode fr -ToCode uk -ShotPrefix 'pick_uk_reload' -SelectWaitMs 2400
Shot 'sr4fix_uk_after_reload' -SettleMs 250
$applyUk = (Get-LogLinesInRange -Pattern 'config: apply language=uk saved=1 live_switch=1 code=US index=0' -Start $logUkBack).Count
Try-Assert -Condition ($applyUk -eq 1) -Message ("fr->uk: config apply language=uk saved=1 live_switch=1 code=US index=0 logged (got {0})" -f $applyUk)
$okUk = (Get-LogLinesInRange -Pattern 'loc: live switch ok .*old=FR\(5\) new=US\(0\) reload=1 elapsed=\d+ms' -Start $logUkBack).Count
Try-Assert -Condition ($okUk -ge 1) -Message ("fr->uk: cross-index live switch ok old=FR(5) new=US(0) reload=1 logged (got {0})" -f $okUk)
$patBody2 = (Get-LogLinesInRange -Pattern 'native font: font_body\.peg VF3 (patched|patch already present) in memory \(loader hook, 8 glyph slots, tex handle 0x[0-9a-f]{8}, gen \d+\)' -Start $logUkBack).Count
Try-Assert -Condition ($patBody2 -ge 1) -Message ("fr->uk: body VF3 patched via loader hook (8 slots, got {0})" -f $patBody2)
$patHead2 = (Get-LogLinesInRange -Pattern 'native font: font_header_pc\.peg VF3 (patched|patch already present) in memory \(loader hook, 6 glyph slots, tex handle 0x[0-9a-f]{8}, gen \d+\)' -Start $logUkBack).Count
Try-Assert -Condition ($patHead2 -ge 1) -Message ("fr->uk: header VF3 patched via loader hook (6 slots, got {0})" -f $patHead2)
$upBody2 = (Get-LogLinesInRange -Pattern 'native font: uploaded font_body\.peg atlas patch \(handle 0x[0-9a-f]{8}, gen \d+, 1 mip box\(es\), 7056 bytes\)' -Start $logUkBack).Count
Try-Assert -Condition ($upBody2 -ge 1) -Message ("fr->uk: body atlas uploaded again (1 box, 7056 bytes, got {0})" -f $upBody2)
$upHead2 = (Get-LogLinesInRange -Pattern 'native font: uploaded font_header_pc\.peg atlas patch \(handle 0x[0-9a-f]{8}, gen \d+, 9 mip box\(es\), 44800 bytes\)' -Start $logUkBack).Count
Try-Assert -Condition ($upHead2 -ge 1) -Message ("fr->uk: header atlas uploaded again (9 boxes, 44800 bytes, got {0})" -f $upHead2)
Invoke-Back -WaitMs 1300
Shot 'options_root_uk_after_reload'
Invoke-Back -WaitMs 1100
Shot 'main_menu_uk_after_reload'
$rawUkBack = (Get-LogLinesInRange -Pattern 'unicode: raw UK text routed to overlay' -Start $logUkBack -Exclude 'ZZZ_never_match').Count
Try-Assert -Condition ($rawUkBack -eq 0) -Message ("fr->uk: zero raw UK text routed to overlay after reload back to UK (got {0})" -f $rawUkBack)
$cloneBody2 = (Get-LogLinesInRange -Pattern 'native font: font_body\.peg atlas cloned\+views swapped \(handle 0x[0-9a-f]{8}, gen \d+, 512x512 mips=1 src fmt=73 usage=1 -> DEFAULT, views=1/1' -Start $logUkBack).Count
Try-Assert -Condition ($cloneBody2 -ge 1) -Message ("fr->uk: body atlas cloned+views swapped again (got {0})" -f $cloneBody2)
$cloneHead2 = (Get-LogLinesInRange -Pattern 'native font: font_header_pc\.peg atlas cloned\+views swapped \(handle 0x[0-9a-f]{8}, gen \d+, 1024x1024 mips=9 src fmt=76 usage=1 -> DEFAULT, views=1/1' -Start $logUkBack).Count
Try-Assert -Condition ($cloneHead2 -ge 1) -Message ("fr->uk: header atlas cloned+views swapped again (got {0})" -f $cloneHead2)

# ---- 5. global guards: no upload/validation failures, no language writes outside picks
$failN = (Get-LogLinesInRange -Pattern 'native font: .*(FAILED|exception)' -Start $bootStart).Count
Try-Assert -Condition ($failN -eq 0) -Message ("native font: no failure/exception lines in the whole session (got {0})" -f $failN)
$pendN = (Get-LogLinesInRange -Pattern 'native font: .*(not ready|will retry)' -Start $bootStart).Count
Note ("native font: pending/retry log lines in session = {0}" -f $pendN)
$langWrites = (Get-LogLinesInRange -Pattern 'config: (apply|set) language=' -Start $logBoot).Count
Try-Assert -Condition ($langWrites -eq 6) -Message ("expected exactly 3 language picks x2 log lines since boot (got {0})" -f $langWrites)
$rawUkAll = (Get-LogLinesInRange -Pattern 'unicode: raw UK text routed to overlay' -Start $logBoot -Exclude 'ZZZ_never_match').Count
Try-Assert -Condition ($rawUkAll -eq 0) -Message ("session: zero raw UK text routed to overlay (got {0})" -f $rawUkAll)
Try-Assert -Condition (@(Compare-Sr4Ini -Snapshot $iniStart -IgnoreKeys @('language')).Count -eq 0) -Message 'sr4fix.ini non-language keys identical to US cold-boot snapshot after uk->fr->uk'
$iniEnd = Get-IniSnapshot
Try-Assert -Condition (([string]$iniEnd.Values['language']) -eq 'uk') -Message ("sr4fix.ini final language=uk after uk->fr->uk (got {0})" -f $iniEnd.Values['language'])
Assert-CapturesOk -Context 'SC23'
Note 'SC23 done'
