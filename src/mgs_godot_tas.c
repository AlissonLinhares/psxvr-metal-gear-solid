#include "mgs_godot_tas.h"
#include "mgs_input_movie.h"
#include "transport.h"
#include <SDL3/SDL_timer.h>
#include <stdio.h>
#include <string.h>

/*
 * Input movies (TAS) with the Godot renderer. Deferred replies change game state: VR poses,
 * hand requests and the Godot menu actions. Their arrival time depends on the headset and
 * the socket, so while a movie runs they are held here and handed to the game at the next
 * pad sample, where the movie records them (and, when replaying, replaces them with the
 * recorded ones: the live replies of a replay are dropped).
 */
enum { QUEUE_LIMIT = 256 };

typedef struct {
    uint32_t operation, bytes;
    void (*complete)(const void *);
    uint32_t data[MGS_GODOT_REPLY_WORDS];
} HeldReply;

static HeldReply queue[QUEUE_LIMIT];
static unsigned queued;

static void Deliver(const HeldReply *reply)
{
    reply->complete(reply->data);
}

/* Replies still held when the movie stops reach the game in their original order. */
static void Release(void)
{
    for (unsigned index = 0; index < queued; ++index)
        Deliver(&queue[index]);
    queued = 0;
}

static void Hold(uint32_t operation, void (*complete)(const void *), const void *result,
                 uint32_t bytes)
{
    const int journal = MgsInputMovieJournal();
    HeldReply *reply;

    if (journal == 2)
        return;
    if (journal == 0 || queued == QUEUE_LIMIT || bytes > sizeof(queue[0].data))
    {
        if (journal != 0)
            fputs("[input] Too many renderer replies before the next pad sample; delivered live.\n", stderr);
        Release();
        complete(result);
        return;
    }
    reply = &queue[queued++];
    reply->operation = operation;
    reply->bytes = bytes;
    reply->complete = complete;
    memset(reply->data, 0, sizeof(reply->data));
    memcpy(reply->data, result, bytes);
}

static void Flush(void)
{
    for (unsigned index = 0; index < queued; ++index)
    {
        if (queue[index].bytes && !MgsInputMovieRecordReply(queue[index].operation, queue[index].data,
                                                             queue[index].bytes))
            fputs("[input] A renderer reply could not be recorded.\n", stderr);
        Deliver(&queue[index]);
    }
    queued = 0;
}

static void Apply(unsigned operation, const void *data, unsigned bytes)
{
    uint32_t result[MGS_GODOT_REPLY_WORDS] = {0};
    void (*complete)(const void *) = MgsGodotRequestCallback(operation);

    if (!complete || bytes > sizeof(result))
    {
        fprintf(stderr, "[input] Recorded renderer reply %u has no request in this replay.\n", operation);
        return;
    }
    memcpy(result, data, bytes);
    complete(result);
}

void MgsGodotTasInstall(void)
{
    if (!MgsInputMovieJournal())
        return;
    MgsGodotSetReplyHook(Hold);
    MgsInputMovieSetReplyBridge(Flush, Apply);
}

unsigned long long MgsGodotTasBlocked(int *sending, unsigned *operation, unsigned long long *now)
{
    uint32_t last = 0;
    unsigned long long since = MgsGodotBlockedSinceNs(sending, &last);
    if (operation)
        *operation = last;
    if (now)
        *now = SDL_GetTicksNS();
    return since;
}
