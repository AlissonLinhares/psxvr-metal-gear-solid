#ifndef MGS_VR_RECORD_H
#define MGS_VR_RECORD_H

/*
 * Game audio for the launcher's "Record gameplay" option (renderers/godot/project/vr_recorder.gd).
 *
 * Godot encodes the video in 5-minute parts; the sound is made here. While Godot's reply
 * carries MGS_VR_RECORD, the part number is in the upper 16 bits of its flags, and the
 * samples sent to the audio device are written to <MGS_VR_RECORD_DIR>/.mgs-vr-audio-<part>.part
 * (16-bit stereo WAV). Gaps (device paused, skipped loading silence) are filled with silence
 * so the file keeps wall-clock time with the video. When the part number changes or the flag
 * clears, the file is closed and renamed to .mgs-vr-audio-<part>.wav: Godot then muxes it.
 */
#define MGS_VR_RECORD_PREFIX ".mgs-vr-audio-"

/* Records the given part (0 = stop); cheap to call every frame with the same value. */
void MgsVrRecordAudio(unsigned segment);

#endif
