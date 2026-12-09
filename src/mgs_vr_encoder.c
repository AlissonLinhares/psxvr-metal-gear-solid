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
 *
 * With MGS_VR_RECORD_VOICE=1 (launcher "Record my voice too") the default recording device
 * (the microphone Windows uses) is saved beside the video as "<video name> - voz.wav", 16-bit
 * PCM at the device's own rate, starting with the video: the two line up in an editor.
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

/* Microphone ("Record my voice too"). */
static IMFMediaSource *voice_source;
static IMFSourceReader *voice_reader;
static HANDLE voice_thread;
static FILE *voice_file;
static volatile LONG voice_stop;
static UINT32 voice_rate, voice_channels, voice_bits, voice_float;
static unsigned long long voice_frames;
static ULONGLONG voice_started_at;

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

static void PutLe32(BYTE *at, UINT32 value)
{
    at[0] = (BYTE)value; at[1] = (BYTE)(value >> 8); at[2] = (BYTE)(value >> 16); at[3] = (BYTE)(value >> 24);
}

/* 16-bit PCM WAV header for `frames` sample frames of the microphone. */
static void VoiceHeader(unsigned long long frames)
{
    BYTE header[WAV_HEADER];
    unsigned long long data = frames * voice_channels * 2;
    UINT32 size = data > 0xffffffd3ull ? 0xffffffd3u : (UINT32)data;
    memcpy(header, "RIFF", 4);
    PutLe32(header + 4, size + 36);
    memcpy(header + 8, "WAVEfmt ", 8);
    PutLe32(header + 16, 16);
    header[20] = 1; header[21] = 0;
    header[22] = (BYTE)voice_channels; header[23] = 0;
    PutLe32(header + 24, voice_rate);
    PutLe32(header + 28, voice_rate * voice_channels * 2);
    header[32] = (BYTE)(voice_channels * 2); header[33] = 0;
    header[34] = 16; header[35] = 0;
    memcpy(header + 36, "data", 4);
    PutLe32(header + 40, size);
    fseek(voice_file, 0, SEEK_SET);
    fwrite(header, 1, sizeof(header), voice_file);
    fseek(voice_file, 0, SEEK_END);
}

static void VoiceSilence(unsigned long long frames)
{
    static const short zero[4096];
    unsigned long long values = frames * voice_channels;
    while (values > 0)
    {
        size_t batch = values > 4096 ? 4096 : (size_t)values;
        fwrite(zero, 2, batch, voice_file);
        values -= batch;
    }
    voice_frames += frames;
}

/* Device samples (float, 16/24/32-bit integer) to 16-bit PCM. */
static void VoiceWrite(const BYTE *data, DWORD bytes)
{
    short out[4096];
    UINT32 step = voice_bits / 8;
    DWORD values = step ? bytes / step : 0, done = 0;
    while (done < values)
    {
        DWORD batch = values - done > 4096 ? 4096 : values - done;
        for (DWORD i = 0; i < batch; ++i)
        {
            const BYTE *at = data + (size_t)(done + i) * step;
            int value;
            if (voice_float)
            {
                float f;
                memcpy(&f, at, 4);
                f = f > 1.0f ? 1.0f : f < -1.0f ? -1.0f : f;
                value = (int)(f * 32767.0f);
            }
            else if (step == 2)
                value = (short)(at[0] | at[1] << 8);
            else
                value = (short)(at[step - 2] | at[step - 1] << 8);
            out[i] = (short)value;
        }
        fwrite(out, 2, batch, voice_file);
        done += batch;
    }
    voice_frames += values / voice_channels;
}

/* Reads the microphone until the video ends. Gaps (device hiccups) and the moment it took the
 * device to start are filled with silence, so the voice keeps the video's clock. */
static DWORD WINAPI VoiceLoop(LPVOID unused)
{
    LONGLONG first = -1;
    unsigned long long offset = 0;
    (void)unused;
    CoInitializeEx(NULL, COINIT_MULTITHREADED);
    while (!voice_stop)
    {
        DWORD flags = 0;
        LONGLONG time = 0;
        IMFSample *sample = NULL;
        IMFMediaBuffer *buffer = NULL;
        BYTE *data = NULL;
        DWORD length = 0;
        HRESULT hr = IMFSourceReader_ReadSample(voice_reader, (DWORD)MF_SOURCE_READER_FIRST_AUDIO_STREAM, 0, NULL, &flags, &time, &sample);
        if (FAILED(hr) || (flags & (MF_SOURCE_READERF_ERROR | MF_SOURCE_READERF_ENDOFSTREAM)))
        {
            Log("microphone stopped (0x%08lx, flags 0x%lx)", (unsigned long)hr, (unsigned long)flags);
            if (sample) IMFSample_Release(sample);
            break;
        }
        if (!sample)
            continue;
        if (first < 0)
        {
            first = time;
            offset = (GetTickCount64() - voice_started_at) * voice_rate / 1000;
            VoiceSilence(offset);
        }
        {
            unsigned long long due = offset + (unsigned long long)((time - first) * (LONGLONG)voice_rate / 10000000);
            if (due > voice_frames + voice_rate / 20)
                VoiceSilence(due - voice_frames);
        }
        if (SUCCEEDED(IMFSample_ConvertToContiguousBuffer(sample, &buffer)) &&
            SUCCEEDED(IMFMediaBuffer_Lock(buffer, &data, NULL, &length)))
        {
            VoiceWrite(data, length);
            IMFMediaBuffer_Unlock(buffer);
        }
        if (buffer) IMFMediaBuffer_Release(buffer);
        IMFSample_Release(sample);
    }
    CoUninitialize();
    return 0;
}

/* Opens the default recording device and starts saving it to `path`. */
static void StartVoice(const wchar_t *path)
{
    IMFAttributes *attributes = NULL;
    IMFMediaType *type = NULL, *wanted = NULL;
    GUID subtype = {0};
    HRESULT hr = MFCreateAttributes(&attributes, 2);
    if (SUCCEEDED(hr)) hr = IMFAttributes_SetGUID(attributes, &MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE, &MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_AUDCAP_GUID);
    /* Role 0 = eConsole: the device Windows records from by default. */
    if (SUCCEEDED(hr)) hr = IMFAttributes_SetUINT32(attributes, &MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_AUDCAP_ROLE, 0);
    if (SUCCEEDED(hr)) hr = MFCreateDeviceSource(attributes, &voice_source);
    if (SUCCEEDED(hr)) hr = MFCreateSourceReaderFromMediaSource(voice_source, NULL, &voice_reader);
    /* Ask for 16-bit PCM; the device's own format is used if the reader cannot convert. */
    if (SUCCEEDED(hr) && SUCCEEDED(MFCreateMediaType(&wanted)))
    {
        IMFMediaType_SetGUID(wanted, &MF_MT_MAJOR_TYPE, &MFMediaType_Audio);
        IMFMediaType_SetGUID(wanted, &MF_MT_SUBTYPE, &MFAudioFormat_PCM);
        IMFMediaType_SetUINT32(wanted, &MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
        IMFSourceReader_SetCurrentMediaType(voice_reader, (DWORD)MF_SOURCE_READER_FIRST_AUDIO_STREAM, NULL, wanted);
        IMFMediaType_Release(wanted);
    }
    if (SUCCEEDED(hr)) hr = IMFSourceReader_GetCurrentMediaType(voice_reader, (DWORD)MF_SOURCE_READER_FIRST_AUDIO_STREAM, &type);
    if (SUCCEEDED(hr)) hr = IMFMediaType_GetGUID(type, &MF_MT_SUBTYPE, &subtype);
    if (SUCCEEDED(hr)) hr = IMFMediaType_GetUINT32(type, &MF_MT_AUDIO_SAMPLES_PER_SECOND, &voice_rate);
    if (SUCCEEDED(hr)) hr = IMFMediaType_GetUINT32(type, &MF_MT_AUDIO_NUM_CHANNELS, &voice_channels);
    if (SUCCEEDED(hr)) hr = IMFMediaType_GetUINT32(type, &MF_MT_AUDIO_BITS_PER_SAMPLE, &voice_bits);
    if (type) IMFMediaType_Release(type);
    if (attributes) IMFAttributes_Release(attributes);
    voice_float = IsEqualGUID(&subtype, &MFAudioFormat_Float);
    if (SUCCEEDED(hr) && (voice_rate == 0 || voice_channels == 0 || voice_channels > 8 ||
                          (voice_float ? voice_bits != 32 : (voice_bits < 16 || voice_bits > 32 || voice_bits % 8))))
        hr = E_FAIL;
    if (SUCCEEDED(hr))
    {
        voice_file = _wfopen(path, L"wb");
        if (!voice_file)
            hr = E_ACCESSDENIED;
    }
    if (FAILED(hr))
    {
        Log("microphone not recorded (0x%08lx): no recording device, or Windows privacy settings block microphone access for desktop apps", (unsigned long)hr);
        if (voice_reader) { IMFSourceReader_Release(voice_reader); voice_reader = NULL; }
        if (voice_source) { IMFMediaSource_Shutdown(voice_source); IMFMediaSource_Release(voice_source); voice_source = NULL; }
        return;
    }
    VoiceHeader(0);
    voice_thread = CreateThread(NULL, 0, VoiceLoop, NULL, 0, NULL);
    Log("microphone %u Hz, %u channel(s), %u-bit%s -> %ls", voice_rate, voice_channels, voice_bits, voice_float ? " float" : "", path);
}

/* Stops the microphone with the video and closes its WAV at the video's length. */
static void StopVoice(unsigned long long video_frames, UINT32 fps)
{
    if (!voice_file)
        return;
    InterlockedExchange(&voice_stop, 1);
    if (voice_thread)
    {
        WaitForSingleObject(voice_thread, 3000);
        CloseHandle(voice_thread);
    }
    if (voice_source) IMFMediaSource_Shutdown(voice_source);
    {
        unsigned long long length = video_frames * voice_rate / fps;
        if (voice_frames < length)
            VoiceSilence(length - voice_frames);
    }
    VoiceHeader(voice_frames);
    fclose(voice_file);
    voice_file = NULL;
    Log("microphone saved: %.1f s", voice_frames / (double)voice_rate);
    if (voice_reader) IMFSourceReader_Release(voice_reader);
    if (voice_source) IMFMediaSource_Release(voice_source);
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
    voice_started_at = GetTickCount64();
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
    {
        const wchar_t *voice = _wgetenv(L"MGS_VR_RECORD_VOICE");
        if (voice && wcscmp(voice, L"1") == 0)
        {
            wchar_t path[1100];
            size_t name = wcslen(argv[5]);
            if (name > 4 && _wcsicmp(argv[5] + name - 4, L".mp4") == 0)
                name -= 4;
            _snwprintf(path, 1099, L"%.*ls - voz.wav", (int)name, argv[5]);
            path[1099] = 0;
            StartVoice(path);
        }
    }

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
    StopVoice(index, fps);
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
