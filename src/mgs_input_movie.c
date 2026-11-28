#include <stdint.h>
#include <psyz/clock.h>
#include <psyz/input.h>
#include "mgs_native.h"
#include "game/game.h"
#include "libgcl/libgcl.h"
#include "mgs_input_log.h"
#include "mgs_input_movie.h"
#undef fprintf

static MgsInputLog movie;
static MgsInputSample next, checkpoint;
static MgsInputSample held_input;
static unsigned samples, vsync;
static unsigned tail_limit, tail_start;
static int active, recording, failed, finished, next_type, checkpoint_valid;
static int tail_active;
static int rumble[2];
/* Live: the movie ended (or failed with continue_live) and the player has the controls. */
static int continue_live, live, unhook_pending;
static MgsInputReply next_reply;
static MgsInputMovieReplyFlush reply_flush;
static MgsInputMovieReplyApply reply_apply;

unsigned MgsInputMovieSamples(void)
{
    return samples;
}

unsigned MgsInputMovieVSyncs(void)
{
    return vsync;
}

const char *MgsInputMovieArea(void)
{
    return GM_GetArea(0);
}

void MgsInputMovieContinueLive(int enabled)
{
    continue_live = enabled != 0;
}

void MgsInputMovieSetReplyBridge(MgsInputMovieReplyFlush flush, MgsInputMovieReplyApply apply)
{
    reply_flush = flush;
    reply_apply = apply;
}

int MgsInputMovieJournal(void)
{
    if (!active || live || failed || tail_active)
        return 0;
    return recording ? 1 : 2;
}

/* The player takes over: pads and renderer replies go straight to the game from now on. */
static void GoLive(const char *reason)
{
    if (live)
        return;
    live = 1;
    unhook_pending = 1;
    fprintf(stderr, "[input] %s at sample=%u vsync=%u; continuing live.\n", reason, samples, vsync);
    fflush(NULL);
}

static const char *const state_names[MGS_INPUT_STATE_FIELDS] = {
    "game tick", "load complete", "load request", "pause", "game flags",
    "player flags", "player present", "x", "y", "z", "health", "item",
    "weapon", "ammo", "difficulty", "stage visit byte", "rumble port 1", "rumble port 2",
    "alert", "configuration", "inventory checksum", "disabled items"
};

int MgsInputMovieReplaying(void)
{
    return active && !recording && !live;
}

int MgsInputMovieSupportsRumble(int port)
{
    if (MgsInputMovieReplaying())
        return port >= 0 && port < 2 ? rumble[port] : 0;
    return Psyz_PadsSupportsRumble(port);
}

static uint32_t InventoryChecksum(void)
{
    uint32_t hash = 2166136261u;
    for (int i = 0; i < 24; ++i)
        hash = (hash ^ (uint16_t)GM_Items[i]) * 16777619u;
    for (int i = 0; i < 10; ++i) {
        hash = (hash ^ (uint16_t)GM_Weapons[i]) * 16777619u;
        hash = (hash ^ (uint16_t)GM_WeaponsMax[i]) * 16777619u;
    }
    return hash;
}

static void CaptureState(MgsInputSample *sample)
{
    char stage_visit_token[4] = {0x12, 0, 0, 0};
    int type, stage_visit;
    GCL_GetVar(stage_visit_token, &type, &stage_visit);
    sample->sample = samples;
    sample->vsync = vsync;
    snprintf(sample->stage, sizeof(sample->stage), "%s", GM_GetArea(0));
    int values[MGS_INPUT_STATE_FIELDS] = {
        GV_Time, GM_LoadComplete, GM_LoadRequest, GV_PauseLevel,
        GM_GameStatus, GM_PlayerStatus, GM_PlayerControl != NULL,
        GM_PlayerPosition.vx, GM_PlayerPosition.vy, GM_PlayerPosition.vz,
        GM_Vitality, GM_Item, GM_Weapon,
        GM_Weapon >= 0 && GM_Weapon < 10 ? GM_Weapons[GM_Weapon] : -1,
        GM_GameLevel, stage_visit, MgsInputMovieSupportsRumble(0),
        MgsInputMovieSupportsRumble(1), GM_AlertMode, GM_Configuration,
        (int)InventoryChecksum(), (int)GM_DisableItem
    };
    memcpy(sample->state, values, sizeof(values));
}

static int Fail(const char *reason)
{
    if (!failed)
        fprintf(stderr, "[input] FAIL at sample=%u vsync=%u: %s\n", samples, vsync, reason);
    failed = 1;
    if (continue_live && active)
        GoLive(recording ? "Recording stopped" : "Replay stopped");
    return 0;
}

static int CompareCheckpoint(const MgsInputSample *actual, const MgsInputSample *expected)
{
    if (actual->sample != expected->sample || actual->vsync != expected->vsync ||
        strcmp(actual->stage, expected->stage)) {
        fprintf(stderr, "[input] Expected sample=%u vsync=%u stage=%s; actual=%u/%u/%s.\n",
                expected->sample, expected->vsync, expected->stage,
                actual->sample, actual->vsync, actual->stage);
        return Fail("input timing or stage diverged");
    }
    for (unsigned i = 0; i < MGS_INPUT_STATE_FIELDS; ++i) {
        if (actual->state[i] != expected->state[i]) {
            fprintf(stderr, "[input] %s: expected=%d actual=%d.\n",
                    state_names[i], expected->state[i], actual->state[i]);
            return Fail("game checkpoint diverged");
        }
    }
    return 1;
}

static void InputSample(char frames[2][PSYZ_PAD_BUF_LEN],
                        PsyzControllerKind kinds[2], void *context)
{
    MgsInputSample sample = {0};
    (void)context;
    if (failed || live)
        return;
    if (tail_active) {
        memcpy(frames, held_input.pads, sizeof(held_input.pads));
        kinds[0] = (PsyzControllerKind)held_input.kinds[0];
        kinds[1] = (PsyzControllerKind)held_input.kinds[1];
        ++samples;
        return;
    }
    if (!recording) {
        /* Renderer replies delivered at this sample while recording (VR poses, menu actions). */
        while (next_type == 3) {
            if (reply_apply)
                reply_apply(next_reply.operation, next_reply.data, next_reply.bytes);
            next_type = MgsInputLogReadNextAny(&movie, &next, &next_reply);
        }
        if (!next_type && movie.truncated && continue_live) {
            MgsInputLogAcceptTruncated(&movie);
            finished = 1;
            fprintf(stderr, "[input] END of an unfinished recording (no footer: the recorded game "
                    "was closed or killed here): %u input samples, %u VSyncs, stage=%s.\n",
                    samples, vsync, GM_GetArea(0));
            GoLive("Replay finished");
            return;
        }
        if (next_type != 1) {
            Fail("unexpected input sample after the recorded stream");
            return;
        }
        rumble[0] = next.state[16];
        rumble[1] = next.state[17];
    }
    if (recording && reply_flush)
        reply_flush();
    if (failed)
        return;
    CaptureState(&sample);
    if (recording) {
        memcpy(sample.pads, frames, sizeof(sample.pads));
        sample.kinds[0] = kinds[0];
        sample.kinds[1] = kinds[1];
        if (!MgsInputLogWriteSample(&movie, &sample)) {
            Fail(MgsInputLogError(&movie));
            return;
        }
    } else {
        if (!CompareCheckpoint(&sample, &next))
            return;
        memcpy(frames, next.pads, sizeof(next.pads));
        kinds[0] = (PsyzControllerKind)next.kinds[0];
        kinds[1] = (PsyzControllerKind)next.kinds[1];
        held_input = next;
        next_type = MgsInputLogReadNextAny(&movie, &next, &next_reply);
        if (!next_type && !(movie.truncated && continue_live))
            Fail(MgsInputLogError(&movie));
    }
    ++samples;
}

int MgsInputMovieVSync(void)
{
    if (!active)
        return 1;
    if (live) {
        if (unhook_pending) {
            Psyz_PadsSetPollHook(NULL, NULL);
            unhook_pending = 0;
        }
        return 1;
    }
    if (failed)
        return 0;
    ++vsync;
    if (tail_active) {
        if (vsync - tail_start >= tail_limit)
            return Fail("diagnostic held-input tail ended; recording completion remains unverified");
        return 1;
    }
    CaptureState(&checkpoint);
    checkpoint_valid = 1;
    if (!recording && next_type == 2 && vsync >= next.vsync) {
        if (!CompareCheckpoint(&checkpoint, &next))
            return 0;
        if (tail_limit) {
            tail_active = 1;
            tail_start = vsync;
            fprintf(stderr, "[input] DIAGNOSTIC: verified prefix through %u samples/%u VSyncs. "
                    "Holding the last recorded controller packets for %u unrecorded VSyncs; "
                    "checkpoint checks are suspended and this run cannot report replay success.\n",
                    samples, vsync, tail_limit);
            return 1;
        }
        finished = 1;
        printf("[input] PASS replay: %u input samples, %u VSyncs; final stage=%s.\n",
               samples, vsync, checkpoint.stage);
        if (continue_live) {
            GoLive("Replay finished");
            return 1;
        }
        return 2;
    }
    return 1;
}

int MgsInputMovieClose(void)
{
    if (!active)
        return !failed || live;
    Psyz_PadsSetPollHook(NULL, NULL);
    if (live) {
        if (!recording || failed)
            MgsInputLogAcceptTruncated(&movie);
        movie.ended = 1;
        MgsInputLogClose(&movie);
        active = 0;
        return 1;
    }
    if (recording && !failed) {
        if (!checkpoint_valid || !samples || checkpoint.sample != samples)
            Fail("recording stopped without a complete input boundary");
        else {
            checkpoint.kinds[0] = checkpoint.kinds[1] = PSYZ_CTRL_DISCONNECTED;
            if (!MgsInputLogWriteEnd(&movie, &checkpoint))
                Fail(MgsInputLogError(&movie));
        }
    } else if (!recording && !finished && !failed) {
        Fail(tail_active ? "diagnostic held-input tail stopped; recording completion remains unverified" :
                          "replay stopped before its verified endpoint");
    }
    if (!MgsInputLogClose(&movie))
        Fail(MgsInputLogError(&movie));
    active = 0;
    if (recording && !failed)
        printf("[input] Recorded %u samples through VSync %u.\n", samples, vsync);
    return !failed;
}

static void CloseAtExit(void)
{
    if (!MgsInputMovieClose()) {
        fputs("[input] Input movie did not complete successfully.\n", stderr);
        _Exit(EXIT_FAILURE);
    }
}

int MgsInputMovieRecordReply(unsigned operation, const void *data, unsigned bytes)
{
    MgsInputReply reply = {operation, bytes, {0}};
    if (MgsInputMovieJournal() != 1)
        return 0;
    if (!bytes || bytes > MGS_INPUT_REPLY_BYTES)
        return Fail("renderer reply is too large for the input movie");
    memcpy(reply.data, data, bytes);
    if (!MgsInputLogWriteReply(&movie, &reply))
        return Fail(MgsInputLogError(&movie));
    return 1;
}

int MgsInputMovieConfigure(const char *record, const char *replay, const char *identity,
                          unsigned diagnostic_tail_frames)
{
    if (diagnostic_tail_frames && (!replay || record))
        return Fail("diagnostic held-input tails require replay mode");
    if (!record && !replay)
        return identity == NULL;
    if ((record && replay) || !identity || active)
        return Fail("choose record or replay with an input identity");
    if (Psyz_ClockSetDeterministic(1) != 0)
        return Fail("this backend cannot run the deterministic input clock");
    recording = record != NULL;
    tail_limit = diagnostic_tail_frames;
    int opened = recording ? MgsInputLogOpenWrite(&movie, record, identity) :
        MgsInputLogOpenRead(&movie, replay, identity);
    if (!opened)
        return Fail(MgsInputLogError(&movie));
    active = 1;
    if (atexit(CloseAtExit) != 0)
        return Fail("cannot register input movie shutdown");
    if (!recording) {
        next_type = MgsInputLogReadNextAny(&movie, &next, &next_reply);
        if (next_type != 1 && next_type != 3)
            return Fail("replay contains no input samples");
    }
    Psyz_PadsSetPollHook(InputSample, NULL);
    printf("[input] %s: %s\n", recording ? "Recording" : "Replaying", record ? record : replay);
    return 1;
}
