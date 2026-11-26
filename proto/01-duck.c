// Experiment 1: AudioDeviceDuck(level 1.0) in a loop on output devices.
// Signature from Chromium media/audio/apple/audio_low_latency_input.cc (via WebKit CoreAudioSPI.h).
#include <CoreAudio/CoreAudio.h>
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <time.h>

typedef OSStatus (*DuckFn)(AudioDeviceID, Float32, const AudioTimeStamp *, Float32);

static AudioObjectPropertyAddress addr(AudioObjectPropertySelector s, AudioObjectPropertyScope sc) {
    AudioObjectPropertyAddress a = {s, sc, kAudioObjectPropertyElementMain};
    return a;
}

static AudioDeviceID defaultOutput(void) {
    AudioObjectPropertyAddress a = addr(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal);
    AudioDeviceID d = kAudioObjectUnknown;
    UInt32 sz = sizeof d;
    AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, 0, NULL, &sz, &d);
    return d;
}

static void deviceName(AudioDeviceID d, char *buf, size_t n) {
    AudioObjectPropertyAddress a = addr(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal);
    CFStringRef s = NULL;
    UInt32 sz = sizeof s;
    buf[0] = 0;
    if (AudioObjectGetPropertyData(d, &a, 0, NULL, &sz, &s) == noErr && s) {
        CFStringGetCString(s, buf, (CFIndex)n, kCFStringEncodingUTF8);
        CFRelease(s);
    }
}

static int hasOutput(AudioDeviceID d) {
    AudioObjectPropertyAddress a = addr(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput);
    UInt32 sz = 0;
    return AudioObjectGetPropertyDataSize(d, &a, 0, NULL, &sz) == noErr && sz > 0;
}

static int outputDevices(AudioDeviceID *out, int max) {
    AudioObjectPropertyAddress a = addr(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal);
    UInt32 sz = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &a, 0, NULL, &sz) != noErr) return 0;
    AudioDeviceID all[128];
    if (sz > sizeof all) sz = sizeof all;
    AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, 0, NULL, &sz, all);
    int n = 0;
    for (UInt32 i = 0; i < sz / sizeof(AudioDeviceID) && n < max; i++)
        if (hasOutput(all[i])) out[n++] = all[i];
    return n;
}

int main(int argc, char **argv) {
    int all = 0, intervalMs = 250;
    float level = 1.0f, ramp = 0.0f;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--all")) all = 1;
        else if (!strcmp(argv[i], "--interval") && i + 1 < argc) intervalMs = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--level") && i + 1 < argc) level = (float)atof(argv[++i]);
        else if (!strcmp(argv[i], "--ramp") && i + 1 < argc) ramp = (float)atof(argv[++i]);
        else { fprintf(stderr, "usage: %s [--all] [--interval ms] [--level 0..1] [--ramp s]\n", argv[0]); return 2; }
    }
    if (intervalMs < 10) intervalMs = 10;

    void *ca = dlopen("/System/Library/Frameworks/CoreAudio.framework/CoreAudio", RTLD_LAZY);
    DuckFn duck = ca ? (DuckFn)dlsym(ca, "AudioDeviceDuck") : NULL;
    if (!duck) { fprintf(stderr, "AudioDeviceDuck nicht gefunden (dlsym): %s\n", dlerror()); return 1; }
    setvbuf(stdout, NULL, _IOLBF, 0);
    printf("AudioDeviceDuck gefunden @ %p; level=%.2f ramp=%.2fs interval=%dms %s\n",
           (void *)duck, level, ramp, intervalMs, all ? "(alle Ausgabegeräte)" : "(Standard-Ausgabe)");

    unsigned long round = 0;
    int heartbeat = 10000 / intervalMs;
    char lastLine[2048] = "";
    for (;;) {
        AudioDeviceID devs[64];
        int n = all ? outputDevices(devs, 64) : (devs[0] = defaultOutput(), 1);
        char line[2048] = "";
        for (int i = 0; i < n; i++) {
            char name[256];
            deviceName(devs[i], name, sizeof name);
            OSStatus st = duck(devs[i], level, NULL, ramp);
            char part[320];
            snprintf(part, sizeof part, "%s[%u %s]=%d", i ? "  " : "", (unsigned)devs[i], name, (int)st);
            strncat(line, part, sizeof line - strlen(line) - 1);
        }
        round++;
        // Print only on change plus a heartbeat every ~10 s, so a long call stays readable.
        if (strcmp(line, lastLine) || round % (unsigned long)(heartbeat ? heartbeat : 1) == 0) {
            time_t t = time(NULL);
            char ts[16];
            strftime(ts, sizeof ts, "%H:%M:%S", localtime(&t));
            printf("%s #%lu %s\n", ts, round, line);
            strcpy(lastLine, line);
        }
        usleep((useconds_t)intervalMs * 1000);
    }
}
