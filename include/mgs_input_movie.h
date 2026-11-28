#ifndef MGS_INPUT_MOVIE_H
#define MGS_INPUT_MOVIE_H

/* A nonzero diagnostic tail repeats the final packet after E and always fails completion. */
int MgsInputMovieConfigure(const char *record, const char *replay, const char *identity,
                          unsigned diagnostic_tail_frames);
/* Returns 0 on failure, 1 while running, and 2 at a verified replay end. */
int MgsInputMovieVSync(void);
unsigned MgsInputMovieSamples(void);
int MgsInputMovieClose(void);
int MgsInputMovieReplaying(void);
int MgsInputMovieSupportsRumble(int port);

/*
 * Continue live instead of exiting when a replay ends (verified, unfinished or diverged) or
 * when a recording cannot be written: the player gets the controls back. Call before Configure.
 */
void MgsInputMovieContinueLive(int enabled);

/*
 * Renderer replies that change game state (VR poses and hand requests, Godot menu actions)
 * are journaled with the pad samples. The renderer bridge queues replies as they arrive;
 * at each pad sample flush() records (MgsInputMovieRecordReply) and applies them, or, while
 * replaying, apply() receives the recorded replies of that sample instead.
 */
typedef void (*MgsInputMovieReplyFlush)(void);
typedef void (*MgsInputMovieReplyApply)(unsigned operation, const void *data, unsigned bytes);
void MgsInputMovieSetReplyBridge(MgsInputMovieReplyFlush flush, MgsInputMovieReplyApply apply);
/* 0: replies go straight to the game; 1: recording; 2: replaying (drop live replies). */
int MgsInputMovieJournal(void);
int MgsInputMovieRecordReply(unsigned operation, const void *data, unsigned bytes);
/* Pad samples so far (the replay position; reported by the freeze watchdog). */
unsigned MgsInputMovieVSyncs(void);
/* Current map name (game thread). */
const char *MgsInputMovieArea(void);

#endif
