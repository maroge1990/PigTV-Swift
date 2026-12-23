// The screenshots' fixed clock (Tools/snapshots.sh). A small library for the simulator, loaded into the app when a
// screenshot run launches it (DYLD_INSERT_LIBRARIES in the run's own .xctestrun): never linked, never in the project, so
// it cannot be in the app that ships. Every launch starts at PIGTV_CLOCK_AT (seconds since 1970) and runs on from there at
// the normal speed. Only the time of day is changed: the monotonic clocks (animations, waits, playback) are not touched.
// It appends one line to PIGTV_CLOCK_PROOF per launch, the time CoreFoundation then reads and the screen, so the run can check
// that the app really had this clock.
#include <CoreFoundation/CoreFoundation.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

#define SECOND 1000000000ull

static uint64_t start_ns; // 0: no PIGTV_CLOCK_AT, the real clock
static uint64_t loaded_ns;

// From the monotonic clock, never from the real time: a function here that another one calls cannot shift it twice.
static uint64_t pinned_ns(void) { return start_ns + (clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - loaded_ns); }

static int pig_gettimeofday(struct timeval *tv, void *tz) {
    int result = gettimeofday(tv, tz);
    if (start_ns && tv && result == 0) {
        uint64_t now = pinned_ns();
        tv->tv_sec = (time_t)(now / SECOND);
        tv->tv_usec = (suseconds_t)(now % SECOND / 1000);
    }
    return result;
}

static int pig_clock_gettime(clockid_t id, struct timespec *ts) {
    int result = clock_gettime(id, ts);
    if (start_ns && id == CLOCK_REALTIME && ts && result == 0) {
        uint64_t now = pinned_ns();
        ts->tv_sec = (time_t)(now / SECOND);
        ts->tv_nsec = (long)(now % SECOND);
    }
    return result;
}

static uint64_t pig_clock_gettime_nsec_np(clockid_t id) {
    return start_ns && id == CLOCK_REALTIME ? pinned_ns() : clock_gettime_nsec_np(id);
}

static time_t pig_time(time_t *out) {
    if (!start_ns) return time(out);
    time_t now = (time_t)(pinned_ns() / SECOND);
    if (out) *out = now;
    return now;
}

#define INTERPOSE(replacement, original) \
    __attribute__((used)) static const struct { const void *new_; const void *old_; } interpose_##original \
        __attribute__((section("__DATA,__interpose"))) = { (const void *)&replacement, (const void *)&original }

INTERPOSE(pig_gettimeofday, gettimeofday);
INTERPOSE(pig_clock_gettime, clock_gettime);
INTERPOSE(pig_clock_gettime_nsec_np, clock_gettime_nsec_np);
INTERPOSE(pig_time, time);

__attribute__((constructor)) static void begin(void) {
    const char *at = getenv("PIGTV_CLOCK_AT");
    if (!at || !*at) return;
    loaded_ns = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    start_ns = strtoull(at, NULL, 10) * SECOND;
    const char *proof = getenv("PIGTV_CLOCK_PROOF");
    int file = proof && *proof ? open(proof, O_WRONLY | O_CREAT | O_APPEND, 0644) : -1;
    if (file < 0) return;
    // Through CoreFoundation, as the app reads the time: this library's own calls would not show that it works. With the
    // screen, so that every picture's own launch is accounted for (Tools/snapshot-store.py).
    const char *screen = getenv("PIGTV_UI_TEST_SCREEN"), *appearance = getenv("PIGTV_UI_TEST_APPEARANCE");
    char line[256];
    int length = snprintf(line, sizeof line, "%.0f %s %s\n", CFAbsoluteTimeGetCurrent() + kCFAbsoluteTimeIntervalSince1970,
                          screen && *screen ? screen : "-", appearance && *appearance ? appearance : "-");
    if (length > 0 && length < (int)sizeof line) (void)!write(file, line, (size_t)length);
    close(file);
}
