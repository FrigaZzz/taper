#include "TaperDSP.h"
#include <math.h>
#include <string.h>

#ifdef __APPLE__
const AudioDeviceIOProc taper_dsp_io_proc_ptr = taper_dsp_io_proc;
#endif

static void zero_buffer_from(AudioBuffer *buf, UInt32 fromByte) {
    if (buf->mData && buf->mDataByteSize > fromByte) {
        memset((char *)buf->mData + fromByte, 0, buf->mDataByteSize - fromByte);
    }
}

static float one_pole_coeff(double timeMs, double sampleRate) {
    double sr = sampleRate > 0.0 ? sampleRate : 48000.0;
    double sec = (timeMs > 1.0 ? timeMs : 1.0) / 1000.0;
    /* Reach ~63% in tau; use tau = sec / 3.0 so ~95% completes within timeMs */
    double tau = sec / 3.0;
    return (float)(1.0 - exp(-1.0 / (tau * sr)));
}

void taper_dsp_init(TaperDSPState *state, double sampleRate, double duckAttackMs, double duckReleaseMs) {
    if (!state) return;
    atomic_init(&state->targetGain, 1.0f);
    atomic_init(&state->targetDuck, 1.0f);
    atomic_init(&state->muted, false);
    atomic_init(&state->softLimitEnabled, true);

    atomic_init(&state->preGainPeak, 0.0f);
    atomic_init(&state->postGainPeak, 0.0f);
    atomic_init(&state->preGainRMS, 0.0f);
    atomic_init(&state->postGainRMS, 0.0f);
    atomic_init(&state->lastEffectiveGain, 1.0f);
    atomic_init(&state->softLimitClipCount, 0);
    atomic_init(&state->silentFrameCount, 0);
    atomic_init(&state->totalFrameCount, 0);

    state->currentGain = 1.0f;
    state->currentDuck = 1.0f;
    state->gainSmoothingCoeff = one_pole_coeff(15.0, sampleRate);
    state->duckAttackCoeff = one_pole_coeff(duckAttackMs > 0.0 ? duckAttackMs : 150.0, sampleRate);
    state->duckReleaseCoeff = one_pole_coeff(duckReleaseMs > 0.0 ? duckReleaseMs : 600.0, sampleRate);
}

void taper_dsp_set_target_gain(TaperDSPState *state, float gain) {
    if (!state) return;
    if (!(gain >= 0.0f)) gain = 0.0f; /* also rejects NaN */
    if (gain > 1.5f) gain = 1.5f;
    atomic_store_explicit(&state->targetGain, gain, memory_order_relaxed);
}

void taper_dsp_set_duck_multiplier(TaperDSPState *state, float multiplier) {
    if (!state) return;
    if (!(multiplier >= 0.0f)) multiplier = 0.0f;
    if (multiplier > 1.0f) multiplier = 1.0f;
    atomic_store_explicit(&state->targetDuck, multiplier, memory_order_relaxed);
}

void taper_dsp_set_muted(TaperDSPState *state, bool muted) {
    if (!state) return;
    atomic_store_explicit(&state->muted, muted, memory_order_relaxed);
}

void taper_dsp_set_soft_limit(TaperDSPState *state, bool enabled) {
    if (!state) return;
    atomic_store_explicit(&state->softLimitEnabled, enabled, memory_order_relaxed);
}

float taper_dsp_consume_peak(TaperDSPState *state) {
    if (!state) return 0.0f;
    return atomic_exchange_explicit(&state->postGainPeak, 0.0f, memory_order_relaxed);
}

TaperDSPTelemetry taper_dsp_consume_telemetry(TaperDSPState *state) {
    TaperDSPTelemetry out;
    memset(&out, 0, sizeof(out));
    if (!state) return out;
    out.preGainPeak = atomic_exchange_explicit(&state->preGainPeak, 0.0f, memory_order_relaxed);
    out.postGainPeak = atomic_exchange_explicit(&state->postGainPeak, 0.0f, memory_order_relaxed);
    out.preGainRMS = atomic_load_explicit(&state->preGainRMS, memory_order_relaxed);
    out.postGainRMS = atomic_load_explicit(&state->postGainRMS, memory_order_relaxed);
    out.effectiveGain = atomic_load_explicit(&state->lastEffectiveGain, memory_order_relaxed);
    out.softLimitClipCount = atomic_exchange_explicit(&state->softLimitClipCount, 0, memory_order_relaxed);
    out.silentFrameCount = atomic_load_explicit(&state->silentFrameCount, memory_order_relaxed);
    out.totalFrameCount = atomic_load_explicit(&state->totalFrameCount, memory_order_relaxed);
    return out;
}

uint64_t taper_dsp_silent_frames(const TaperDSPState *state) {
    if (!state) return 0;
    return atomic_load_explicit(&state->silentFrameCount, memory_order_relaxed);
}

uint64_t taper_dsp_total_frames(const TaperDSPState *state) {
    if (!state) return 0;
    return atomic_load_explicit(&((TaperDSPState *)state)->totalFrameCount, memory_order_relaxed);
}

void taper_dsp_snap_to_targets(TaperDSPState *state) {
    if (!state) return;
    const bool muted = atomic_load_explicit(&state->muted, memory_order_relaxed);
    state->currentGain = muted ? 0.0f : atomic_load_explicit(&state->targetGain, memory_order_relaxed);
    state->currentDuck = atomic_load_explicit(&state->targetDuck, memory_order_relaxed);
    atomic_store_explicit(&state->lastEffectiveGain, state->currentGain * state->currentDuck, memory_order_relaxed);
}

float taper_dsp_soft_limit(float sample, bool *didAttenuate) {
    const float knee = 0.85f;
    float absVal = fabsf(sample);
    if (absVal <= knee) {
        if (didAttenuate) *didAttenuate = false;
        return sample;
    }
    if (didAttenuate) *didAttenuate = true;
    float sign = sample < 0.0f ? -1.0f : 1.0f;
    float excess = (absVal - knee) / (1.0f - knee);
    return sign * (knee + (1.0f - knee) * tanhf(excess));
}

OSStatus taper_dsp_io_proc(
    AudioObjectID inDevice,
    const AudioTimeStamp *inNow,
    const AudioBufferList *inInputData,
    const AudioTimeStamp *inInputTime,
    AudioBufferList *outOutputData,
    const AudioTimeStamp *inOutputTime,
    void *inClientData
) {
    (void)inDevice;
    (void)inNow;
    (void)inInputTime;
    (void)inOutputTime;

    if (!outOutputData) {
        return noErr;
    }
    if (!inClientData) {
        for (UInt32 b = 0; b < outOutputData->mNumberBuffers; ++b) zero_buffer_from(&outOutputData->mBuffers[b], 0);
        return noErr;
    }

    TaperDSPState *state = (TaperDSPState *)inClientData;

    const bool isMuted = atomic_load_explicit(&state->muted, memory_order_relaxed);
    const float rawGain = atomic_load_explicit(&state->targetGain, memory_order_relaxed);
    const float targetDuck = atomic_load_explicit(&state->targetDuck, memory_order_relaxed);
    const bool softLimit = atomic_load_explicit(&state->softLimitEnabled, memory_order_relaxed);
    const float targetGain = isMuted ? 0.0f : rawGain;

    if (!inInputData || inInputData->mNumberBuffers == 0) {
        for (UInt32 b = 0; b < outOutputData->mNumberBuffers; ++b) {
            if (outOutputData->mBuffers[b].mData) {
                memset(outOutputData->mBuffers[b].mData, 0, outOutputData->mBuffers[b].mDataByteSize);
            }
        }
        return noErr;
    }

    UInt32 bufCount = outOutputData->mNumberBuffers;
    if (inInputData->mNumberBuffers < bufCount) {
        bufCount = inInputData->mNumberBuffers;
    }

    float blockPrePeak = 0.0f;
    float blockPostPeak = 0.0f;
    double preSqSum = 0.0;
    double postSqSum = 0.0;
    uint64_t totalSamples = 0;
    uint64_t clipCount = 0;
    uint64_t framesInBlock = 0;
    bool blockAllExactZero = true;

    const float gCoeff = state->gainSmoothingCoeff;
    const float dAttack = state->duckAttackCoeff;
    const float dRelease = state->duckReleaseCoeff;

    float endGain = state->currentGain;
    float endDuck = state->currentDuck;

    for (UInt32 b = 0; b < bufCount; ++b) {
        const AudioBuffer inBuf = inInputData->mBuffers[b];
        AudioBuffer *outBuf = &outOutputData->mBuffers[b];
        if (!inBuf.mData || !outBuf->mData) { zero_buffer_from(outBuf, 0); continue; }

        /* Map input channels onto output channels per frame: the output device may have
           a different channel count than the stereo tap (e.g. a multichannel interface). */
        const UInt32 inCh  = inBuf.mNumberChannels  > 0 ? inBuf.mNumberChannels  : 1;
        const UInt32 outCh = outBuf->mNumberChannels > 0 ? outBuf->mNumberChannels : 1;
        const UInt32 inFrames  = inBuf.mDataByteSize  / ((UInt32)sizeof(float) * inCh);
        const UInt32 outFrames = outBuf->mDataByteSize / ((UInt32)sizeof(float) * outCh);
        const UInt32 frameCount = inFrames < outFrames ? inFrames : outFrames;
        if (b == 0) {
            framesInBlock = frameCount;
        }

        const float *src = (const float *)inBuf.mData;
        float *dst = (float *)outBuf->mData;

        float g = state->currentGain;
        float d = state->currentDuck;

        for (UInt32 f = 0; f < frameCount; ++f) {
            g += gCoeff * (targetGain - g);
            float dCoeff = (targetDuck < d) ? dAttack : dRelease;
            d += dCoeff * (targetDuck - d);
            float eff = g * d;

            for (UInt32 c = 0; c < outCh; ++c) {
                float x = c < inCh ? src[f * inCh + c] : 0.0f;
                if (x != 0.0f) {
                    blockAllExactZero = false;
                }
                float ax = fabsf(x);
                if (ax > blockPrePeak) blockPrePeak = ax;
                preSqSum += (double)x * (double)x;

                float y = x * eff;
                if (softLimit && eff > 1.0f) {
                    bool clipped = false;
                    y = taper_dsp_soft_limit(y, &clipped);
                    if (clipped) clipCount++;
                }
                dst[f * outCh + c] = y;

                float ay = fabsf(y);
                if (ay > blockPostPeak) blockPostPeak = ay;
                postSqSum += (double)y * (double)y;
                totalSamples++;
            }
        }
        zero_buffer_from(outBuf, frameCount * outCh * (UInt32)sizeof(float)); /* never emit stale HAL memory */
        endGain = g;
        endDuck = d;
    }
    for (UInt32 b = bufCount; b < outOutputData->mNumberBuffers; ++b) {
        zero_buffer_from(&outOutputData->mBuffers[b], 0);
    }

    state->currentGain = endGain;
    state->currentDuck = endDuck;

    float prevPre = atomic_load_explicit(&state->preGainPeak, memory_order_relaxed);
    if (blockPrePeak > prevPre) {
        atomic_store_explicit(&state->preGainPeak, blockPrePeak, memory_order_relaxed);
    }
    float prevPost = atomic_load_explicit(&state->postGainPeak, memory_order_relaxed);
    if (blockPostPeak > prevPost) {
        atomic_store_explicit(&state->postGainPeak, blockPostPeak, memory_order_relaxed);
    }

    if (totalSamples > 0) {
        atomic_store_explicit(&state->preGainRMS, (float)sqrt(preSqSum / (double)totalSamples), memory_order_relaxed);
        atomic_store_explicit(&state->postGainRMS, (float)sqrt(postSqSum / (double)totalSamples), memory_order_relaxed);
    }
    atomic_store_explicit(&state->lastEffectiveGain, endGain * endDuck, memory_order_relaxed);
    if (clipCount > 0) {
        atomic_fetch_add_explicit(&state->softLimitClipCount, clipCount, memory_order_relaxed);
    }

    atomic_fetch_add_explicit(&state->totalFrameCount, framesInBlock, memory_order_relaxed);
    if (blockAllExactZero && framesInBlock > 0) {
        atomic_fetch_add_explicit(&state->silentFrameCount, framesInBlock, memory_order_relaxed);
    } else if (!blockAllExactZero) {
        atomic_store_explicit(&state->silentFrameCount, 0, memory_order_relaxed);
    }

    return noErr;
}
