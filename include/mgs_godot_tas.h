#ifndef MGS_GODOT_TAS_H
#define MGS_GODOT_TAS_H

/* Journal the Godot renderer's deferred replies in the active input movie (TAS). */
void MgsGodotTasInstall(void);
/* Freeze watchdog query (any thread), see MgsWatchdogBlocked. */
unsigned long long MgsGodotTasBlocked(int *sending, unsigned *operation, unsigned long long *now);

#endif
