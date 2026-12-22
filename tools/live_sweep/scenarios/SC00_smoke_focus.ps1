# SC00_smoke_focus.ps1 - read-only smoke: foreground check, key-map self check, main menu
# highlight movement (Down x1, Up x1) with image diffs.
#
# Start state : main menu top (any language / profile).  Does NOT boot or change the game.
# Safety      : read-only, no Esc, no Enter, no INI writes.  Usable with -UseRunningGame.
# Asserts     : game present + focused, key scancode/VK/extended map, Down changes the frame.
. (Join-Path $script:SweepLibDir 'scenarios\flows.ps1')
Note 'SC00 smoke/focus/key movement (read-only at main menu; NO Esc on the main menu top)'

Focus-Game
"game: $(Show-SweepGame)"
$g = Assert-Foreground
"assert: foreground game pid=$($g.Pid) hwnd=$($g.Hwnd)"
Try-Assert -Condition ($g.Pid -gt 0) -Message "game process present pid=$($g.Pid)"

# ---- key map self check (pure table assertions; independent of game state)
$keyExpect = @(
    @{ N = 'Up';        Vk = 0x26; Sc = 0x48; Ext = $true  },
    @{ N = 'Down';      Vk = 0x28; Sc = 0x50; Ext = $true  },
    @{ N = 'Left';      Vk = 0x25; Sc = 0x4B; Ext = $true  },
    @{ N = 'Right';     Vk = 0x27; Sc = 0x4D; Ext = $true  },
    @{ N = 'Enter';     Vk = 0x0D; Sc = 0x1C; Ext = $false },
    @{ N = 'Return';    Vk = 0x0D; Sc = 0x1C; Ext = $false },
    @{ N = 'Esc';       Vk = 0x1B; Sc = 0x01; Ext = $false },
    @{ N = 'Escape';    Vk = 0x1B; Sc = 0x01; Ext = $false },
    @{ N = 'Space';     Vk = 0x20; Sc = 0x39; Ext = $false },
    @{ N = 'Tab';       Vk = 0x09; Sc = 0x0F; Ext = $false },
    @{ N = 'Backspace'; Vk = 0x08; Sc = 0x0E; Ext = $false },
    @{ N = 'Del';       Vk = 0x2E; Sc = 0x53; Ext = $true  },
    @{ N = 'Delete';    Vk = 0x2E; Sc = 0x53; Ext = $true  },
    @{ N = 'F1';        Vk = 0x70; Sc = 0x3B; Ext = $false },
    @{ N = 'F2';        Vk = 0x71; Sc = 0x3C; Ext = $false },
    @{ N = 'F3';        Vk = 0x72; Sc = 0x3D; Ext = $false }
)
foreach ($k in $keyExpect) {
    $info = Get-SweepKeyInfo -Name $k.N
    $ok = ($info.Vk -eq $k.Vk) -and ($info.Scan -eq $k.Sc) -and ($info.Extended -eq $k.Ext)
    Try-Assert -Condition $ok -Message ("key {0} -> vk=0x{1:X2} scan=0x{2:X2} extended={3}" -f $k.N, $info.Vk, $info.Scan, $info.Extended)
}
$raw = Get-SweepKeyInfo -Name '26:48:01'
Try-Assert -Condition (($raw.Vk -eq 0x26) -and ($raw.Scan -eq 0x48) -and ($raw.Extended)) -Message 'raw key spec 26:48:01 -> Up extended'

# ---- highlight movement: Down once, Up once (back to row 1)
$p1 = Shot 'main_menu_before'
Tap-Key -Name 'Down'
Wait-Ms 450
$p2 = Shot 'menu_down_row2'
Tap-Key -Name 'Up'
Wait-Ms 450
$p3 = Shot 'menu_up_restored_row1'
$d1 = Compare-Shot -PathA $p1 -PathB $p2 -MinPercent 0.05
$d2 = Compare-Shot -PathA $p1 -PathB $p3 -MinPercent 0.05
"diff before->down=$($d1.DiffPercent)% before->restored=$($d2.DiffPercent)%"
Try-Assert -Condition ($d1.Changed) -Message "Down changed the main menu frame (diff $($d1.DiffPercent)% >= 0.05%)"
Note ("main menu diff before->down=$($d1.DiffPercent)% before->restored=$($d2.DiffPercent)% (restore informational: animated background)")
Assert-CapturesOk -Context 'SC00'
Note 'SC00 done'
