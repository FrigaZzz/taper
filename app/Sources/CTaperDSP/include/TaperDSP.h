#ifndef TAPER_DSP_H
#define TAPER_DSP_H

#include <stdint.h>
#include <stdbool.h>
#include <stdatomic.h>

#ifdef __APPLE__
#include <CoreAudio/CoreAudio.h>
#else
/* Minimal CoreAudio ABI stubs for non-macOS C11 unit-test compilation */
typedef uint32_t AudioObjectID;
typedef uint32_t UInt32;
typedef int32_t  OSStatus;
enum { noErr = 0 };
typedef struct { double mSampleTime; } AudioTimeStamp;
typedef struct {
    UInt32 mNumberChannels;
    UInt32 mDataByteSize;
    void  *mData;
} AudioBuffer;
typedef struct {
    UInt32 mNumberBuffers;
    AudioBuffer mBuffers[1];
} AudioBufferList;
#endif

#ifdef __cplusplus
extern "C" {
#endif

/// Lock-free telemetry snapshot consumed by UI meters and taper-mcp.
typedef struct {
    float    preGainPeak;
    float    postGainPeak;
    float    preGainRMS;
    float    postGainRMS;
    float    effectiveGain;
    uint64_t softLimitClipCount;
    uint64_t silentFrameCount;
    uint64_t totalFrameCount;
} TaperDSPTelemetry;

/// Lock-free, real-time-safe DSP state shared between control thread and HAL IOProc.
/// Invariant: ZERO heap allocations, ZERO locks, ZERO Swift/Obj-C calls inside IOProc.
typedef struct {
    _Atomic float targetGain;           /* Desired linear gain (0.0 .. 1.5) */
    _Atomic float targetDuck;           /* Desired ducking multiplier (0.0 .. 1.0) */
    _Atomic bool  muted;                /* Mute flag */
    _Atomic bool  softLimitEnabled;     /* Engage tanh soft-limiter when gain > 1.0 */

    /* Audio-thread-owned smoothing state (only mutated on HAL thread) */
    float currentGain;
    float currentDuck;
    float gainSmoothingCoeff;           /* ~15ms de-click ramp */
    float duckAttackCoeff;              /* Configurable attack (default 150ms) */
    float duckReleaseCoeff;             /* Configurable release (default 600ms) */

    /* Lock-free atomic telemetry */
    _Atomic float    preGainPeak;
    _Atomic float    postGainPeak;
    _Atomic float    preGainRMS;
    _Atomic float    postGainRMS;
    _Atomic float    lastEffectiveGain;
    _Atomic uint64_t softLimitClipCount;
    _Atomic uint64_t silentFrameCount;  /* Consecutive exact-zero input frames */
    _Atomic uint64_t totalFrameCount;
} TaperDSPState;

void taper_dsp_init(TaperDSPState * _Nullable state, double sampleRate, double duckAttackMs, double duckReleaseMs);
void taper_dsp_set_target_gain(TaperDSPState * _Nullable state, float gain);
void taper_dsp_set_duck_multiplier(TaperDSPState * _Nullable state, float multiplier);
void taper_dsp_set_muted(TaperDSPState * _Nullable state, bool muted);
void taper_dsp_set_soft_limit(TaperDSPState * _Nullable state, bool enabled);

float taper_dsp_consume_peak(TaperDSPState * _Nullable state);
TaperDSPTelemetry taper_dsp_consume_telemetry(TaperDSPState * _Nullable state);
uint64_t taper_dsp_silent_frames(const TaperDSPState * _Nullable state);
/// Frames processed since init. `silent == total` (and total > 0) means the tap has
/// NEVER delivered a non-zero sample: the signature of a missing audio-capture permission.
uint64_t taper_dsp_total_frames(const TaperDSPState * _Nullable state);
/// Jump the smoothed gain/duck straight to their targets. Call only while NO IOProc is
/// running on this state (e.g. right before AudioDeviceStart) so a freshly (re)built tap
/// starts at the user's level instead of ramping down from unity (an audible burst).
void taper_dsp_snap_to_targets(TaperDSPState * _Nullable state);
float taper_dsp_soft_limit(float sample, bool * _Nullable didAttenuate);

OSStatus taper_dsp_io_proc(
    AudioObjectID inDevice,
    const AudioTimeStamp * _Nullable inNow,
    const AudioBufferList * _Nullable inInputData,
    const AudioTimeStamp * _Nullable inInputTime,
    AudioBufferList * _Nullable outOutputData,
    const AudioTimeStamp * _Nullable inOutputTime,
    void * _Nullable inClientData
);

#ifdef __APPLE__
/// `taper_dsp_io_proc` typed as the HAL's nonnull `AudioDeviceIOProc`. Pass THIS to
/// `AudioDeviceCreateIOProcID` from Swift: it avoids a nullability-mismatch error and
/// guarantees no Swift thunk ever runs on the real-time thread.
extern const AudioDeviceIOProc _Nonnull taper_dsp_io_proc_ptr;
#endif

#ifdef __cplusplus
}
#endif

#endif /* TAPER_DSP_H */
