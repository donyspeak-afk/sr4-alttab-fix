/*
 * sr4_log.c - thread-safe, per-line-flushed log (<game>\sr4_fix.log).
 *
 * Implemented with Win32 primitives only (no CRT stdio), so it is safe to use
 * from DllMain and from hooks running on arbitrary game threads. Formatting
 * uses wvsprintfA (no floating point; %s/%d/%u/%x/%X/%c supported).
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdarg.h>
#include <stdio.h>
#include "sr4_log.h"

static SRWLOCK g_log_lock = SRWLOCK_INIT;
static HANDLE g_log_handle = INVALID_HANDLE_VALUE;
static int g_log_verbose = 0;
static int g_log_diag = 0;

#define SR4_LOG_MAX_BYTES (10u * 1024u * 1024u)

void sr4_log_open(void) {
    wchar_t exe[MAX_PATH];
    wchar_t path[MAX_PATH + 32];
    wchar_t bak_path[MAX_PATH + 36];
    WIN32_FILE_ATTRIBUTE_DATA fad;
    DWORD n;
    AcquireSRWLockExclusive(&g_log_lock);
    if (g_log_handle == INVALID_HANDLE_VALUE) {
        n = GetModuleFileNameW(NULL, exe, MAX_PATH);
        if (n > 0 && n < MAX_PATH) {
            while (n > 0 && exe[n - 1] != L'\\' && exe[n - 1] != L'/') n--;
            if (n > 0) {
                exe[n] = 0;
                wsprintfW(path, L"%ssr4_fix.log", exe);
                if (GetFileAttributesExW(path, GetFileExInfoStandard, &fad) &&
                    (fad.nFileSizeHigh != 0 || fad.nFileSizeLow > SR4_LOG_MAX_BYTES)) {
                    wsprintfW(bak_path, L"%ssr4_fix.log.1", exe);
                    MoveFileExW(path, bak_path, MOVEFILE_REPLACE_EXISTING);
                }
                g_log_handle = CreateFileW(path, FILE_APPEND_DATA,
                                           FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                           NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
            }
        }
    }
    ReleaseSRWLockExclusive(&g_log_lock);
}

void sr4_log_close(void) {
    AcquireSRWLockExclusive(&g_log_lock);
    if (g_log_handle != INVALID_HANDLE_VALUE) {
        CloseHandle(g_log_handle);
        g_log_handle = INVALID_HANDLE_VALUE;
    }
    ReleaseSRWLockExclusive(&g_log_lock);
}

void sr4_log_set_verbose(int verbose) { g_log_verbose = verbose ? 1 : 0; }
int sr4_log_verbose(void) { return g_log_verbose; }
void sr4_log_set_diag(int diag) { g_log_diag = diag ? 1 : 0; }
int sr4_log_diag_enabled(void) { return g_log_diag; }

static void sr4_log_write(const char *text, int len) {
    DWORD written = 0;
    if (g_log_handle == INVALID_HANDLE_VALUE) return;
    SetFilePointer(g_log_handle, 0, NULL, FILE_END);
    WriteFile(g_log_handle, text, (DWORD)len, &written, NULL);
}

static void sr4_log_vwrite(const char *tag, const char *fmt, va_list ap) {
    char msg[1024];
    char line[1200];
    SYSTEMTIME st;
    int mlen, hlen;
    mlen = wvsprintfA(msg, fmt, ap);
    if (mlen < 0) mlen = 0;
    if (mlen > (int)sizeof(msg) - 1) mlen = (int)sizeof(msg) - 1;
    msg[mlen] = 0;
    GetLocalTime(&st);
    hlen = wsprintfA(line, "[%02u:%02u:%02u.%03u][%lu:%lu][%s] ",
                     (unsigned)st.wHour, (unsigned)st.wMinute, (unsigned)st.wSecond,
                     (unsigned)st.wMilliseconds, (unsigned long)GetCurrentProcessId(),
                     (unsigned long)GetCurrentThreadId(), tag);
    if (hlen < 0) hlen = 0;
    if (hlen + mlen + 2 > (int)sizeof(line)) mlen = (int)sizeof(line) - hlen - 2;
    CopyMemory(line + hlen, msg, (size_t)mlen);
    line[hlen + mlen] = '\r';
    line[hlen + mlen + 1] = '\n';
    AcquireSRWLockExclusive(&g_log_lock);
    sr4_log_write(line, hlen + mlen + 2);
    ReleaseSRWLockExclusive(&g_log_lock);
}

void sr4_log(int level, const char *fmt, ...) {
    va_list ap;
    if (level > g_log_verbose) return;
    va_start(ap, fmt);
    sr4_log_vwrite(level == SR4_LOG_DEBUG ? "DBG" : "INF", fmt, ap);
    va_end(ap);
}

void sr4_log_diag(const char *fmt, ...) {
    va_list ap;
    if (!g_log_diag) return;
    va_start(ap, fmt);
    sr4_log_vwrite("DIA", fmt, ap);
    va_end(ap);
}

void sr4_log_banner(const char *what, const char *version) {
    sr4_log(SR4_LOG_INFO, "===== %s %s (pid %lu) =====", what, version,
            (unsigned long)GetCurrentProcessId());
}
