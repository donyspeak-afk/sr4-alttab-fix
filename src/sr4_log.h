/*
 * sr4_log.h - thread-safe timestamped log for the SR4 extended loader features.
 *
 * The original Alt+Tab loader keeps its own ring-buffer log in sr4_display_fix.c
 * (sr4_display_fix.log) so existing tooling/expectations stay intact. All new
 * code (config, extra patches, EOS interposer, Steam shim, diagnostics) writes
 * to a separate append-only, per-line-flushed log: <game>\sr4_fix.log
 */
#ifndef SR4_LOG_H
#define SR4_LOG_H

#define SR4_LOG_INFO  0
#define SR4_LOG_DEBUG 1

#ifdef __cplusplus
extern "C" {
#endif

/* Opens/creates <exe dir>\sr4_fix.log. Safe to call from DllMain. */
void sr4_log_open(void);
void sr4_log_close(void);
/* verbose: 0 = only INFO lines; 1 = INFO + DEBUG lines. */
void sr4_log_set_verbose(int verbose);
int  sr4_log_verbose(void);
/* diagnostics: 0 = off; 1 = also emit [DIA] lines from sr4_log_diag()
 * (network/lobby/P2P/loading diagnostics), independent of verbose. */
void sr4_log_set_diag(int diag);
int  sr4_log_diag_enabled(void);
void sr4_log(int level, const char *fmt, ...);
void sr4_log_diag(const char *fmt, ...);

/* Writes a divider so several launches in one file are easy to tell apart. */
void sr4_log_banner(const char *what, const char *version);

#ifdef __cplusplus
}
#endif

#endif /* SR4_LOG_H */
