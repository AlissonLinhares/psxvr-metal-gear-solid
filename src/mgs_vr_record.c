#define _CRT_SECURE_NO_WARNINGS
#include "mgs_vr_record.h"
#include <psyz/audio.h>
#include <psyz/spu.h>
#include <SDL3/SDL_mutex.h>
#include <SDL3/SDL_timer.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#define CHANNELS 2
#define FRAME_BYTES (CHANNELS * 2)
/* Fall this far behind the wall clock (device paused, skipped loading silence) before
 * silence is inserted; the normal device queue never lags this much. */
#define MAX_LAG_FRAMES (PSYZ_SPU_SAMPLE_RATE / 4)

static SDL_Mutex *lock;
static FILE *file;
static unsigned active;
static uint64_t written, started_ns;
static wchar_t part_path[1024], wav_path[1024];

static void PutU32(unsigned char *at, uint32_t value)
{
    at[0] = (unsigned char)value;
    at[1] = (unsigned char)(value >> 8);
    at[2] = (unsigned char)(value >> 16);
    at[3] = (unsigned char)(value >> 24);
}

static void WriteHeader(uint64_t frames)
{
    unsigned char header[44];
    uint64_t data = frames * FRAME_BYTES;
    uint32_t size = data > 0xffffffd3u ? 0xffffffd3u : (uint32_t)data;

    memcpy(header, "RIFF", 4);
    PutU32(header + 4, size + 36);
    memcpy(header + 8, "WAVEfmt ", 8);
    PutU32(header + 16, 16);
    header[20] = 1; header[21] = 0;                 /* PCM */
    header[22] = CHANNELS; header[23] = 0;
    PutU32(header + 24, PSYZ_SPU_SAMPLE_RATE);
    PutU32(header + 28, PSYZ_SPU_SAMPLE_RATE * FRAME_BYTES);
    header[32] = FRAME_BYTES; header[33] = 0;
    header[34] = 16; header[35] = 0;
    memcpy(header + 36, "data", 4);
    PutU32(header + 40, size);
    fseek(file, 0, SEEK_SET);
    fwrite(header, 1, sizeof(header), file);
    fseek(file, 0, SEEK_END);
}

static uint64_t DueFrames(void)
{
    return (SDL_GetTicksNS() - started_ns) * PSYZ_SPU_SAMPLE_RATE / 1000000000ull;
}

static void WriteSilence(uint64_t frames)
{
    static const short zero[1024 * CHANNELS];
    while (frames > 0)
    {
        size_t batch = frames > 1024 ? 1024 : (size_t)frames;
        fwrite(zero, FRAME_BYTES, batch, file);
        written += batch;
        frames -= batch;
    }
}

static void Tap(const short *samples, int frames)
{
    if (frames <= 0)
        return;
    SDL_LockMutex(lock);
    if (file)
    {
        uint64_t due = DueFrames();
        if (written + (uint64_t)frames + MAX_LAG_FRAMES < due)
            WriteSilence(due - written - (uint64_t)frames);
        fwrite(samples, FRAME_BYTES, (size_t)frames, file);
        written += (uint64_t)frames;
        /* mgs-vr-encoder reads the part while it grows. */
        fflush(file);
    }
    SDL_UnlockMutex(lock);
}

static int Paths(unsigned segment)
{
#ifdef _WIN32
    const wchar_t *dir = _wgetenv(L"MGS_VR_RECORD_DIR");
    if (!dir || !dir[0])
        return 0;
    /* "\\" is the folder separator: a lone "\%" is not an escape, so the compiler dropped it and
     * the audio went to "<Videos>\RE-INTEGRAL.mgs-vr-audio-N.wav", where mgs-vr-encoder never
     * found it (the MP4 got a silent track and the WAV stayed behind). */
    _snwprintf(part_path, 1023, L"%ls\\%hs%u.part", dir, MGS_VR_RECORD_PREFIX, segment);
    _snwprintf(wav_path, 1023, L"%ls\\%hs%u.wav", dir, MGS_VR_RECORD_PREFIX, segment);
    part_path[1023] = wav_path[1023] = 0;
    return 1;
#else
    (void)segment;
    return 0;
#endif
}

static void Start(unsigned segment)
{
    if (!Paths(segment))
    {
        fputs("[vr-record] MGS_VR_RECORD_DIR is not set: the video is recorded without sound.\n", stderr);
        return;
    }
#ifdef _WIN32
    _wremove(wav_path);
    file = _wfopen(part_path, L"wb");
#endif
    if (!file)
    {
        fprintf(stderr, "[vr-record] cannot write %ls\n", part_path);
        return;
    }
    written = 0;
    started_ns = SDL_GetTicksNS();
    WriteHeader(0);
    printf("[vr-record] game audio part %u started\n", segment);
}

static void Stop(void)
{
    if (!file)
        return;
    {
        /* Close up to the wall clock, so a pause at the end keeps the sound in step. */
        uint64_t due = DueFrames();
        if (written + MAX_LAG_FRAMES < due)
            WriteSilence(due - written);
    }
    WriteHeader(written);
    fclose(file);
    file = NULL;
#ifdef _WIN32
    _wremove(wav_path);
    if (_wrename(part_path, wav_path) != 0)
        fprintf(stderr, "[vr-record] cannot finish %ls\n", wav_path);
#endif
    printf("[vr-record] game audio part finished (%.1f s)\n", written / (double)PSYZ_SPU_SAMPLE_RATE);
}

static void StopAtExit(void)
{
    MgsVrRecordAudio(0u);
}

void MgsVrRecordAudio(unsigned segment)
{
    if (segment == active)
        return;
    active = segment;
    if (!lock)
    {
        lock = SDL_CreateMutex();
        if (!lock)
            return;
        Psyz_AudioSetTap(Tap);
        atexit(StopAtExit);
    }
    SDL_LockMutex(lock);
    Stop();
    if (segment)
        Start(segment);
    SDL_UnlockMutex(lock);
    fflush(stdout);
}
