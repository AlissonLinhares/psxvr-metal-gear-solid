/*
 * mgs-vr-encoder: the video encoder of the launcher's "Record gameplay" option, built on
 * Windows' own Media Foundation (hardware H.264 when the GPU has it, AAC audio): nothing
 * to download.
 *
 *   mgs-vr-encoder.exe <width> <height> <fps> <audio.part> <output.mp4>
 *
 * Raw RGBA frames (width * height * 4 bytes each, top-down) arrive on stdin from
 * renderers/godot/project/vr_recorder.gd, one per 1/fps second. The game audio is read as
 * the native side writes it (src/mgs_vr_record.c: 16-bit stereo 44.1 kHz WAV, renamed from
 * .part to .wav when finished) and interleaved by time, so the MP4 is complete as soon as
 * stdin closes: no separate mux step and no temporary video file.
 */
#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <io.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>
#include <stdarg.h>

#define AUDIO_RATE 44100
#define AUDIO_FRAME 4
#define WAV_HEADER 44
/* After the last frame, wait this long for the native side to finish the audio part. */
#define AUDIO_WAIT_MS 5000
/* Raw frames the sink writer may hold before reading more from stdin (8 MB each at 1080p). */
#define MAX_QUEUED_FRAMES 16

static IMFSinkWriter *writer;
static DWORD video_stream, audio_stream;
static HANDLE audio_file = INVALID_HANDLE_VALUE;
static wchar_t audio_part[1024], audio_wav[1024];
static unsigned long long audio_frames;
static int audio_header_skipped;

/* Appends to %LOCALAPPDATA%\RE-INTEGRAL\logs\mgs-vr-encoder.log (the launcher's log folder). */
static void Log(const char *format, ...)
{
    static FILE *log;
    va_list args;
    SYSTEMTIME now;
    if (!log)
    {
        wchar_t path[1024];
        const wchar_t *local = _wgetenv(L"LOCALAPPDATA");
        if (!local)
            return;
        _snwprintf(path, 1023, L"%ls\\RE-INTEGRAL\\logs\\mgs-vr-encoder.log", local);
        path[1023] = 0;
        log = _wfopen(path, L"a");
        if (!log)
            return;
    }
    GetLocalTime(&now);
    fprintf(log, "%02d:%02d:%02d.%03d [%lu] ", now.wHour, now.wMinute, now.wSecond, now.wMilliseconds, GetCurrentProcessId());
    va_start(args, format);
    vfprintf(log, format, args);
    va_end(args);
    fputc('\n', log);
    fflush(log);
}

static int Fail(const char *what, HRESULT result)
{
    fprintf(stderr, "mgs-vr-encoder: %s failed (0x%08lx)\n", what, (unsigned long)result);
    Log("%s failed (0x%08lx)", what, (unsigned long)result);
    return 1;
}

static HRESULT SetSize(IMFMediaType *type, REFGUID key, UINT32 high, UINT32 low)
{
    return IMFMediaType_SetUINT64(type, key, ((UINT64)high << 32) | low);
}

static HRESULT AddVideo(UINT32 width, UINT32 height, UINT32 fps)
{
    IMFMediaType *out = NULL, *in = NULL;
    HRESULT hr = MFCreateMediaType(&out);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetGUID(out, &MF_MT_MAJOR_TYPE, &MFMediaType_Video);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetGUID(out, &MF_MT_SUBTYPE, &MFVideoFormat_H264);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetUINT32(out, &MF_MT_AVG_BITRATE, width * height * fps / 4);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetUINT32(out, &MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
    if (SUCCEEDED(hr)) hr = SetSize(out, &MF_MT_FRAME_SIZE, width, height);
    if (SUCCEEDED(hr)) hr = SetSize(out, &MF_MT_FRAME_RATE, fps, 1);
    if (SUCCEEDED(hr)) hr = SetSize(out, &MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
    if (SUCCEEDED(hr)) hr = IMFSinkWriter_AddStream(writer, out, &video_stream);
    if (SUCCEEDED(hr)) hr = MFCreateMediaType(&in);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetGUID(in, &MF_MT_MAJOR_TYPE, &MFMediaType_Video);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetGUID(in, &MF_MT_SUBTYPE, &MFVideoFormat_RGB32);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetUINT32(in, &MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetUINT32(in, &MF_MT_DEFAULT_STRIDE, width * 4);
    if (SUCCEEDED(hr)) hr = SetSize(in, &MF_MT_FRAME_SIZE, width, height);
    if (SUCCEEDED(hr)) hr = SetSize(in, &MF_MT_FRAME_RATE, fps, 1);
    if (SUCCEEDED(hr)) hr = SetSize(in, &MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
    if (SUCCEEDED(hr)) hr = IMFSinkWriter_SetInputMediaType(writer, video_stream, in, NULL);
    if (in) IMFMediaType_Release(in);
    if (out) IMFMediaType_Release(out);
    return hr;
}

static HRESULT AddAudio(void)
{
    IMFMediaType *out = NULL, *in = NULL;
    HRESULT hr = MFCreateMediaType(&out);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetGUID(out, &MF_MT_MAJOR_TYPE, &MFMediaType_Audio);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetGUID(out, &MF_MT_SUBTYPE, &MFAudioFormat_AAC);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetUINT32(out, &MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetUINT32(out, &MF_MT_AUDIO_SAMPLES_PER_SECOND, AUDIO_RATE);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetUINT32(out, &MF_MT_AUDIO_NUM_CHANNELS, 2);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetUINT32(out, &MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 24000);
    if (SUCCEEDED(hr)) hr = IMFSinkWriter_AddStream(writer, out, &audio_stream);
    if (SUCCEEDED(hr)) hr = MFCreateMediaType(&in);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetGUID(in, &MF_MT_MAJOR_TYPE, &MFMediaType_Audio);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetGUID(in, &MF_MT_SUBTYPE, &MFAudioFormat_PCM);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetUINT32(in, &MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetUINT32(in, &MF_MT_AUDIO_SAMPLES_PER_SECOND, AUDIO_RATE);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetUINT32(in, &MF_MT_AUDIO_NUM_CHANNELS, 2);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetUINT32(in, &MF_MT_AUDIO_BLOCK_ALIGNMENT, AUDIO_FRAME);
    if (SUCCEEDED(hr)) hr = IMFMediaType_SetUINT32(in, &MF_MT_AUDIO_AVG_BYTES_PER_SECOND, AUDIO_RATE * AUDIO_FRAME);
    if (SUCCEEDED(hr)) hr = IMFSinkWriter_SetInputMediaType(writer, audio_stream, in, NULL);
    if (in) IMFMediaType_Release(in);
    if (out) IMFMediaType_Release(out);
    return hr;
}

static HRESULT WriteSample(DWORD stream, const BYTE *data, DWORD size, LONGLONG time, LONGLONG duration, int swap_red_blue)
{
    IMFMediaBuffer *buffer = NULL;
    IMFSample *sample = NULL;
    BYTE *target = NULL;
    HRESULT hr = MFCreateMemoryBuffer(size, &buffer);
    if (SUCCEEDED(hr)) hr = IMFMediaBuffer_Lock(buffer, &target, NULL, NULL);
    if (SUCCEEDED(hr))
    {
        if (swap_red_blue)
        {
            /* RGBA (Godot) -> BGRA (MFVideoFormat_RGB32). */
            for (DWORD at = 0; at < size; at += 4)
            {
                target[at] = data[at + 2];
                target[at + 1] = data[at + 1];
                target[at + 2] = data[at];
                target[at + 3] = 255;
            }
        }
        else
            memcpy(target, data, size);
        IMFMediaBuffer_Unlock(buffer);
        hr = IMFMediaBuffer_SetCurrentLength(buffer, size);
    }
    if (SUCCEEDED(hr)) hr = MFCreateSample(&sample);
    if (SUCCEEDED(hr)) hr = IMFSample_AddBuffer(sample, buffer);
    if (SUCCEEDED(hr)) hr = IMFSample_SetSampleTime(sample, time);
    if (SUCCEEDED(hr)) hr = IMFSample_SetSampleDuration(sample, duration);
    if (SUCCEEDED(hr)) hr = IMFSinkWriter_WriteSample(writer, stream, sample);
    if (sample) IMFSample_Release(sample);
    if (buffer) IMFMediaBuffer_Release(buffer);
    return hr;
}

/* Opens the audio part as soon as the native side has created it. The handle allows the
 * native side to rename the file (.part -> .wav) while it is read. */
static void OpenAudio(void)
{
    if (audio_file != INVALID_HANDLE_VALUE)
        return;
    audio_file = CreateFileW(audio_part, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                             NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (audio_file == INVALID_HANDLE_VALUE)
        audio_file = CreateFileW(audio_wav, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                                 NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
}

/* Writes the audio written so far, up to `until` frames; returns how many were added. */
static unsigned long long PumpAudio(unsigned long long until)
{
    static BYTE chunk[AUDIO_RATE / 10 * AUDIO_FRAME];
    unsigned long long added = 0;

    OpenAudio();
    if (audio_file == INVALID_HANDLE_VALUE)
        return 0;
    if (!audio_header_skipped)
    {
        LARGE_INTEGER size;
        if (!GetFileSizeEx(audio_file, &size) || size.QuadPart < WAV_HEADER)
            return 0;
        SetFilePointer(audio_file, WAV_HEADER, NULL, FILE_BEGIN);
        audio_header_skipped = 1;
    }
    while (audio_frames < until)
    {
        unsigned long long want = until - audio_frames;
        DWORD bytes = 0, read = 0;
        if (want > sizeof(chunk) / AUDIO_FRAME)
            want = sizeof(chunk) / AUDIO_FRAME;
        bytes = (DWORD)want * AUDIO_FRAME;
        if (!ReadFile(audio_file, chunk, bytes, &read, NULL))
            break;
        /* A partial sample frame stays for the next read. */
        if (read % AUDIO_FRAME)
        {
            SetFilePointer(audio_file, -(LONG)(read % AUDIO_FRAME), NULL, FILE_CURRENT);
            read -= read % AUDIO_FRAME;
        }
        if (read == 0)
            break;
        WriteSample(audio_stream, chunk, read,
                    (LONGLONG)(audio_frames * 10000000ull / AUDIO_RATE),
                    (LONGLONG)((read / AUDIO_FRAME) * 10000000ull / AUDIO_RATE), 0);
        audio_frames += read / AUDIO_FRAME;
        added += read / AUDIO_FRAME;
        if (read < bytes)
            break;
    }
    return added;
}

/* The MP4 writer interleaves the streams: video waits for audio. When the game audio lags
 * (not started yet, a hitch), silence keeps the audio at most AUDIO_LAG behind the video, or
 * the encoder stalls and the MP4 stays an empty header. */
#define AUDIO_LAG (AUDIO_RATE / 2)
static void KeepAudioUp(unsigned long long video_frames_as_audio)
{
    static BYTE silence[AUDIO_RATE / 10 * AUDIO_FRAME];
    while (audio_frames + AUDIO_LAG < video_frames_as_audio)
    {
        unsigned long long missing = video_frames_as_audio - AUDIO_LAG / 2 - audio_frames;
        DWORD frames = (DWORD)(missing > AUDIO_RATE / 10 ? AUDIO_RATE / 10 : missing);
        WriteSample(audio_stream, silence, frames * AUDIO_FRAME,
                    (LONGLONG)(audio_frames * 10000000ull / AUDIO_RATE),
                    (LONGLONG)(frames * 10000000ull / AUDIO_RATE), 0);
        audio_frames += frames;
        /* The game's own samples for this stretch are skipped, so sound stays in step. */
        if (audio_file != INVALID_HANDLE_VALUE && audio_header_skipped)
            SetFilePointer(audio_file, (LONG)(frames * AUDIO_FRAME), NULL, FILE_CURRENT);
    }
}

static int ReadFrame(BYTE *frame, size_t size)
{
    size_t done = 0;
    while (done < size)
    {
        int got = _read(0, frame + done, (unsigned)(size - done > 1 << 30 ? 1 << 30 : size - done));
        if (got <= 0)
            return 0;
        done += (size_t)got;
    }
    return 1;
}

int wmain(int argc, wchar_t **argv)
{
    UINT32 width, height, fps;
    size_t frame_size;
    BYTE *frame;
    IMFAttributes *attributes = NULL;
    HRESULT hr;
    unsigned long long index = 0;
    size_t length;

    if (argc != 6)
    {
        fputs("usage: mgs-vr-encoder <width> <height> <fps> <audio.part> <output.mp4>\n", stderr);
        return 2;
    }
    width = (UINT32)_wtoi(argv[1]) & ~1u;
    height = (UINT32)_wtoi(argv[2]) & ~1u;
    fps = (UINT32)_wtoi(argv[3]);
    if (width < 16 || height < 16 || fps < 1 || fps > 120)
        return 2;
    wcsncpy(audio_part, argv[4], 1023);
    wcsncpy(audio_wav, argv[4], 1023);
    length = wcslen(audio_wav);
    if (length > 5 && _wcsicmp(audio_wav + length - 5, L".part") == 0)
        wcscpy(audio_wav + length - 5, L".wav");
    _setmode(0, _O_BINARY);
    frame_size = (size_t)width * height * 4;
    frame = (BYTE *)malloc(frame_size);
    if (!frame)
        return 1;

    hr = CoInitializeEx(NULL, COINIT_MULTITHREADED);
    if (SUCCEEDED(hr)) hr = MFStartup(MF_VERSION, MFSTARTUP_LITE);
    if (FAILED(hr)) return Fail("MFStartup", hr);
    hr = MFCreateAttributes(&attributes, 2);
    /* Software H.264 (CPU): SteamVR's Quest streaming already uses the GPU's video encoder. */
    if (SUCCEEDED(hr)) hr = IMFAttributes_SetUINT32(attributes, &MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS, FALSE);
    if (SUCCEEDED(hr)) hr = IMFAttributes_SetUINT32(attributes, &MF_SINK_WRITER_DISABLE_THROTTLING, FALSE);
    if (SUCCEEDED(hr)) hr = MFCreateSinkWriterFromURL(argv[5], NULL, attributes, &writer);
    if (FAILED(hr)) return Fail("creating the MP4", hr);
    hr = AddVideo(width, height, fps);
    if (FAILED(hr)) return Fail("H.264 video", hr);
    hr = AddAudio();
    if (FAILED(hr)) return Fail("AAC audio", hr);
    hr = IMFSinkWriter_BeginWriting(writer);
    if (FAILED(hr)) return Fail("BeginWriting", hr);
    Log("started %ux%u %u fps -> %ls", width, height, fps, argv[5]);

    while (ReadFrame(frame, frame_size))
    {
        hr = WriteSample(video_stream, frame, (DWORD)frame_size,
                         (LONGLONG)(index * 10000000ull / fps), (LONGLONG)(10000000ull / fps), 1);
        if (FAILED(hr)) return Fail("writing a frame", hr);
        ++index;
        PumpAudio(index * AUDIO_RATE / fps);
        KeepAudioUp(index * AUDIO_RATE / fps);
        /* Bursts of repeated frames from Godot: let the encoder catch up (at most 0.5 s) so
         * raw frames do not pile up in memory. */
        {
            ULONGLONG until = GetTickCount64() + 500;
            for (;;)
            {
                MF_SINK_WRITER_STATISTICS stats = {sizeof(stats)};
                if (FAILED(IMFSinkWriter_GetStatistics(writer, video_stream, &stats)) ||
                    stats.qwNumSamplesReceived - stats.qwNumSamplesEncoded <= MAX_QUEUED_FRAMES ||
                    GetTickCount64() >= until)
                    break;
                Sleep(2);
            }
        }
        if (index % (fps * 60) == 0)
            Log("%llu frames, %.1f s of audio", index, audio_frames / (double)AUDIO_RATE);
    }
    Log("input closed after %llu frames, %.1f s of audio", index, audio_frames / (double)AUDIO_RATE);
    /* Video done: take the rest of the audio once the native side has finished it. */
    {
        ULONGLONG deadline = GetTickCount64() + AUDIO_WAIT_MS;
        unsigned long long target = index * AUDIO_RATE / fps;
        while ((audio_frames < target || GetFileAttributesW(audio_wav) == INVALID_FILE_ATTRIBUTES) &&
               GetTickCount64() < deadline)
        {
            if (!PumpAudio(target))
                Sleep(50);
        }
    }
    hr = IMFSinkWriter_Finalize(writer);
    IMFSinkWriter_Release(writer);
    if (audio_file != INVALID_HANDLE_VALUE)
    {
        CloseHandle(audio_file);
        DeleteFileW(audio_wav);
        DeleteFileW(audio_part);
    }
    MFShutdown();
    CoUninitialize();
    if (FAILED(hr)) return Fail("finishing the MP4", hr);
    Log("saved %ls", argv[5]);
    return 0;
}
