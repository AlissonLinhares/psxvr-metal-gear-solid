#ifndef MGS_WATCHDOG_H
#define MGS_WATCHDOG_H

/*
 * Renderer socket state for the freeze report: returns when the transfer in progress started
 * (0 = none) and the current time, on the same clock.
 */
typedef unsigned long long (*MgsWatchdogBlocked)(int *sending, unsigned *operation,
                                                 unsigned long long *now);

/* Reports and dumps go to "<movie>.freeze-N*" or logs/session-<time>.freeze-N*. */
void MgsWatchdogStart(const char *movie, const char *(*stage_name)(void), MgsWatchdogBlocked blocked);
/* Game thread, once per VSync. */
void MgsWatchdogBeat(void);

#endif
