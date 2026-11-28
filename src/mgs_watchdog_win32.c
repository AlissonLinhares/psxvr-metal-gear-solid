#define _CRT_SECURE_NO_WARNINGS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <dbghelp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "mgs_watchdog.h"
#include "mgs_input_movie.h"

/*
 * Freeze watchdog. The game thread beats once per VSync; when the beat stops for
 * MGS_WATCHDOG_STALL_MS, a report and minidumps of this process and of the Godot renderer
 * are written next to the input movie (or in logs/), so a freeze that does not repeat in a
 * replay still leaves its stacks behind. Nothing is written while the game runs normally.
 */
#define MGS_WATCHDOG_STALL_MS 2000u
#define MGS_WATCHDOG_REPORTS 5

static volatile LONG beats;
static volatile LONG reporting_stage_lock;
static char stage[16];
static char prefix[MAX_PATH];
static MgsWatchdogBlocked blocked_query;
static const char *(*stage_query)(void);

void MgsWatchdogBeat(void)
{
    InterlockedIncrement(&beats);
    if (stage_query && InterlockedCompareExchange(&reporting_stage_lock, 1, 0) == 0)
    {
        const char *area = stage_query();
        snprintf(stage, sizeof(stage), "%s", area ? area : "");
        InterlockedExchange(&reporting_stage_lock, 0);
    }
}

static int DumpProcess(HANDLE process, DWORD id, const char *path, MINIDUMP_TYPE type)
{
    HANDLE file = CreateFileA(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    BOOL written;
    if (file == INVALID_HANDLE_VALUE)
        return 0;
    written = MiniDumpWriteDump(process, id, file, type, NULL, NULL, NULL);
    CloseHandle(file);
    if (!written)
        DeleteFileA(path);
    return written != 0;
}

static void Report(unsigned number, DWORD stalled_ms, LONG beat)
{
    char path[MAX_PATH + 64], native_dump[MAX_PATH + 64], godot_dump[MAX_PATH + 64];
    const MINIDUMP_TYPE stacks = (MINIDUMP_TYPE)(MiniDumpWithThreadInfo | MiniDumpWithIndirectlyReferencedMemory |
                                                 MiniDumpScanMemory | MiniDumpWithDataSegs);
    const char *godot_pid = getenv("MGS_GODOT_PID");
    int native_ok, godot_ok = 0, sending = 0;
    unsigned operation = 0;
    unsigned long long blocked_ns = 0, now_ns = 0;
    char current_stage[16];
    SYSTEMTIME now;
    FILE *file;

    while (InterlockedCompareExchange(&reporting_stage_lock, 1, 0) != 0)
        Sleep(0);
    memcpy(current_stage, stage, sizeof(current_stage));
    InterlockedExchange(&reporting_stage_lock, 0);
    if (blocked_query)
        blocked_ns = blocked_query(&sending, &operation, &now_ns);

    snprintf(native_dump, sizeof(native_dump), "%s.freeze-%u-native.dmp", prefix, number);
    snprintf(godot_dump, sizeof(godot_dump), "%s.freeze-%u-godot.dmp", prefix, number);
    native_ok = DumpProcess(GetCurrentProcess(), GetCurrentProcessId(), native_dump, stacks);
    if (godot_pid && *godot_pid)
    {
        DWORD id = (DWORD)strtoul(godot_pid, NULL, 10);
        HANDLE godot = OpenProcess(PROCESS_QUERY_INFORMATION | PROCESS_VM_READ, FALSE, id);
        if (godot)
        {
            godot_ok = DumpProcess(godot, id, godot_dump,
                                   (MINIDUMP_TYPE)(MiniDumpWithThreadInfo | MiniDumpNormal));
            CloseHandle(godot);
        }
    }

    snprintf(path, sizeof(path), "%s.freeze-%u.txt", prefix, number);
    file = fopen(path, "w");
    GetSystemTime(&now);
    if (file)
    {
        fprintf(file, "RE:INTEGRAL freeze report %u\n", number);
        fprintf(file, "utc=%04u-%02u-%02uT%02u:%02u:%02u.%03uZ\n", now.wYear, now.wMonth, now.wDay,
                now.wHour, now.wMinute, now.wSecond, now.wMilliseconds);
        fprintf(file, "stalled_ms=%lu\nvsync_beats=%ld\nstage=%s\n", stalled_ms, beat, current_stage);
        fprintf(file, "movie_samples=%u\nmovie_vsyncs=%u\nmovie_journal=%d\n", MgsInputMovieSamples(),
                MgsInputMovieVSyncs(), MgsInputMovieJournal());
        if (blocked_ns)
            fprintf(file, "renderer_socket=blocked %s for %llu ms (last reply operation %u)\n",
                    sending ? "sending commands" : "waiting for a reply",
                    now_ns > blocked_ns ? (now_ns - blocked_ns) / 1000000ull : 0ull, operation);
        else
            fprintf(file, "renderer_socket=idle (the game thread is busy in native code)\n");
        fprintf(file, "native_dump=%s\n", native_ok ? native_dump : "(failed)");
        fprintf(file, "godot_dump=%s\n", godot_ok ? godot_dump : godot_pid ? "(failed)" : "(no MGS_GODOT_PID)");
        fclose(file);
    }
    fprintf(stderr, "[watchdog] Game frozen for %lu ms at vsync %ld (stage %s, movie sample %u): %s\n",
            stalled_ms, beat, current_stage, MgsInputMovieSamples(), path);
    fflush(NULL);
}

static DWORD WINAPI Watch(LPVOID unused)
{
    LONG last = beats;
    DWORD changed = GetTickCount();
    unsigned reports = 0;
    int frozen = 0;
    (void)unused;
    for (;;)
    {
        LONG beat;
        DWORD now;
        Sleep(200);
        beat = beats;
        now = GetTickCount();
        if (beat != last)
        {
            if (frozen)
            {
                fprintf(stderr, "[watchdog] Game resumed after %lu ms.\n", now - changed);
                fflush(NULL);
            }
            last = beat;
            changed = now;
            frozen = 0;
            continue;
        }
        /* Startup (disc checks, renderer connection) is not watched before the first VSync. */
        if (!beat || frozen || now - changed < MGS_WATCHDOG_STALL_MS)
            continue;
        frozen = 1;
        if (reports < MGS_WATCHDOG_REPORTS)
            Report(++reports, now - changed, beat);
    }
    return 0;
}

void MgsWatchdogStart(const char *movie, const char *(*stage_name)(void), MgsWatchdogBlocked blocked)
{
    HANDLE thread;
    stage_query = stage_name;
    blocked_query = blocked;
    if (movie)
        snprintf(prefix, sizeof(prefix), "%s", movie);
    else
    {
        SYSTEMTIME now;
        GetSystemTime(&now);
        CreateDirectoryA("logs", NULL);
        snprintf(prefix, sizeof(prefix), "logs/session-%04u%02u%02u-%02u%02u%02u-%lu", now.wYear,
                 now.wMonth, now.wDay, now.wHour, now.wMinute, now.wSecond, GetCurrentProcessId());
    }
    thread = CreateThread(NULL, 0, Watch, NULL, 0, NULL);
    if (thread)
        CloseHandle(thread);
}
