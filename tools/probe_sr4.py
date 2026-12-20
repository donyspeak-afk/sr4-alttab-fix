#!/usr/bin/env python3
"""Probe the Saints Row IV process window/display state and (optionally) renderer globals."""
import ctypes, sys, time, json, argparse, struct
from ctypes import wintypes

user32 = ctypes.WinDLL('user32', use_last_error=True)
gdi32 = ctypes.WinDLL('gdi32', use_last_error=True)
shcore = ctypes.WinDLL('shcore', use_last_error=True)
kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)
psapi = ctypes.WinDLL('psapi', use_last_error=True)
try:
    user32.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
except Exception:
    try: shcore.SetProcessDpiAwareness(2)
    except Exception: pass

class RECT(ctypes.Structure):
    _fields_ = [('left', wintypes.LONG), ('top', wintypes.LONG), ('right', wintypes.LONG), ('bottom', wintypes.LONG)]
class POINT(ctypes.Structure):
    _fields_ = [('x', wintypes.LONG), ('y', wintypes.LONG)]
class DEVMODEW(ctypes.Structure):
    _fields_ = [
        ('dmDeviceName', wintypes.WCHAR * 32), ('dmSpecVersion', wintypes.WORD), ('dmDriverVersion', wintypes.WORD),
        ('dmSize', wintypes.WORD), ('dmDriverExtra', wintypes.WORD), ('dmFields', wintypes.DWORD),
        ('dmPositionX', wintypes.LONG), ('dmPositionY', wintypes.LONG), ('dmDisplayOrientation', wintypes.DWORD),
        ('dmDisplayFixedOutput', wintypes.DWORD), ('dmColor', wintypes.SHORT), ('dmDuplex', wintypes.SHORT),
        ('dmYResolution', wintypes.SHORT), ('dmTTOption', wintypes.SHORT), ('dmCollate', wintypes.SHORT),
        ('dmFormName', wintypes.WCHAR * 32), ('dmLogPixels', wintypes.WORD), ('dmBitsPerPel', wintypes.DWORD),
        ('dmPelsWidth', wintypes.DWORD), ('dmPelsHeight', wintypes.DWORD), ('dmDisplayFlags', wintypes.DWORD),
        ('dmDisplayFrequency', wintypes.DWORD), ('dmICMMethod', wintypes.DWORD), ('dmICMIntent', wintypes.DWORD),
        ('dmMediaType', wintypes.DWORD), ('dmDitherType', wintypes.DWORD), ('dmReserved1', wintypes.DWORD),
        ('dmReserved2', wintypes.DWORD), ('dmPanningWidth', wintypes.DWORD), ('dmPanningHeight', wintypes.DWORD),
    ]
class MODULEENTRY32W(ctypes.Structure):
    _fields_ = [('dwSize', wintypes.DWORD), ('th32ModuleID', wintypes.DWORD), ('th32ProcessID', wintypes.DWORD),
                ('GlblcntUsage', wintypes.DWORD), ('ProccntUsage', wintypes.DWORD), ('modBaseAddr', ctypes.c_void_p),
                ('modBaseSize', wintypes.DWORD), ('hModule', wintypes.HMODULE), ('szModule', wintypes.WCHAR * 256),
                ('szExePath', wintypes.WCHAR * 260)]

def get_pids(name):
    import subprocess
    out = subprocess.check_output(['tasklist', '/FI', 'IMAGENAME eq %s.exe' % name, '/FO', 'CSV', '/NH'], text=True, errors='replace')
    pids = []
    for line in out.splitlines():
        parts = [p.strip('"') for p in line.split('","')]
        if len(parts) >= 2 and parts[0].lower() == (name + '.exe').lower():
            pids.append(int(parts[1]))
    return pids

def display_mode(dev=None):
    dm = DEVMODEW(); dm.dmSize = ctypes.sizeof(DEVMODEW)
    if user32.EnumDisplaySettingsW(dev, -1, ctypes.byref(dm)):
        return dict(width=dm.dmPelsWidth, height=dm.dmPelsHeight, hz=dm.dmDisplayFrequency, bpp=dm.dmBitsPerPel,
                    pos=(dm.dmPositionX, dm.dmPositionY), flags=dm.dmDisplayFlags)
    return None

def windows(pid):
    res = []
    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def cb(h, l):
        p = wintypes.DWORD(); user32.GetWindowThreadProcessId(h, ctypes.byref(p))
        if p.value == pid:
            r = RECT(); user32.GetWindowRect(h, ctypes.byref(r))
            c = RECT(); user32.GetClientRect(h, ctypes.byref(c))
            pt = POINT(0, 0); user32.ClientToScreen(h, ctypes.byref(pt))
            cls = ctypes.create_unicode_buffer(128); user32.GetClassNameW(h, cls, 128)
            title = ctypes.create_unicode_buffer(256); user32.GetWindowTextW(h, title, 256)
            style = user32.GetWindowLongW(h, -16) & 0xffffffff
            ex = user32.GetWindowLongW(h, -20) & 0xffffffff
            res.append(dict(hwnd=int(h), cls=cls.value, title=title.value, visible=bool(user32.IsWindowVisible(h)),
                            rect=(r.left, r.top, r.right, r.bottom), client=(c.right - c.left, c.bottom - c.top),
                            client_origin=(pt.x, pt.y), style=style, exstyle=ex,
                            dpi=user32.GetDpiForWindow(h) if hasattr(user32, 'GetDpiForWindow') else 0))
        return True
    user32.EnumWindows(cb, 0)
    res.sort(key=lambda w: -((w['rect'][2]-w['rect'][0])*(w['rect'][3]-w['rect'][1])))
    return res

def proc_dpi(pid):
    h = kernel32.OpenProcess(0x1000, False, pid)
    if not h: return None
    val = ctypes.c_int(-1)
    try:
        hr = shcore.GetProcessDpiAwareness(h, ctypes.byref(val))
        return val.value if hr == 0 else None
    finally:
        kernel32.CloseHandle(h)

def module_info(pid, modname='sr_hv.exe'):
    snap = kernel32.CreateToolhelp32Snapshot(0x8 | 0x10, pid)
    me = MODULEENTRY32W(); me.dwSize = ctypes.sizeof(MODULEENTRY32W)
    if kernel32.Module32FirstW(snap, ctypes.byref(me)):
        while True:
            if me.szModule.lower() == modname.lower():
                kernel32.CloseHandle(snap)
                return (me.modBaseAddr or 0), me.modBaseSize, me.szExePath
            if not kernel32.Module32NextW(snap, ctypes.byref(me)): break
    kernel32.CloseHandle(snap)
    return None

def read_mem(pid, addr, n):
    h = kernel32.OpenProcess(0x0010 | 0x0400, False, pid)
    if not h: return None
    buf = ctypes.create_string_buffer(n); got = ctypes.c_size_t(0)
    ok = kernel32.ReadProcessMemory(h, ctypes.c_void_p(addr), buf, n, ctypes.byref(got))
    kernel32.CloseHandle(h)
    return buf.raw[:got.value] if ok else None

def dump_vtable(pid, base, size):
    p = read_mem(pid, base + 0x1b6fb50, 8)
    print('global[0x1b6fb50] ptr =', p.hex() if p else None)
    if not p: return
    ptr = struct.unpack('<Q', p)[0]
    print(f'object ptr = {ptr:#x}')
    vt = read_mem(pid, ptr, 0x40)
    if not vt: return
    vptr = struct.unpack('<Q', vt[:8])[0]
    print(f'vtable ptr = {vptr:#x} (rva {vptr-base:#x})')
    tab = read_mem(pid, vptr, 0x260)
    if tab:
        for i in range(0, len(tab), 8):
            fn = struct.unpack_from('<Q', tab, i)[0]
            rva = fn - base
            mark = ''
            if 0 <= rva < size: mark = f' -> rva {rva:#x}'
            print(f'  vt+{i:#04x}: {fn:#x}{mark}')

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--name', default='sr_hv')
    ap.add_argument('--pid', type=int)
    ap.add_argument('--vt', action='store_true')
    ap.add_argument('--watch', type=float, default=0)
    a = ap.parse_args()
    pids = [a.pid] if a.pid else get_pids(a.name)
    print('pids:', pids)
    print('display primary:', display_mode(None), 'DISPLAY1:', display_mode(r'\\.\DISPLAY1'))
    for pid in pids:
        print(f'=== pid {pid} dpi_awareness={proc_dpi(pid)}')
        for w in windows(pid):
            if (w['rect'][2]-w['rect'][0]) > 200 or w['visible']:
                print(json.dumps(w))
        if a.vt:
            mi = module_info(pid)
            print('module:', mi)
            if mi: dump_vtable(pid, mi[0], mi[1])
        if a.watch:
            end = time.time() + a.watch
            while time.time() < end:
                fg = user32.GetForegroundWindow()
                p = wintypes.DWORD(); user32.GetWindowThreadProcessId(fg, ctypes.byref(p))
                t = ctypes.create_unicode_buffer(128); user32.GetWindowTextW(fg, t, 128)
                print(f'[{time.strftime("%H:%M:%S")}] fg={fg:#x} pid={p.value} title={t.value!r} mode={display_mode(None)}')
                time.sleep(1.0)

if __name__ == '__main__':
    main()
