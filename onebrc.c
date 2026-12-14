#define _POSIX_C_SOURCE 200809L
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#if __BYTE_ORDER__ != __ORDER_LITTLE_ENDIAN__
#error "The packed temperature decoder requires little-endian byte order"
#endif
#if defined(__aarch64__)
#include <arm_neon.h>
#if defined(__ARM_FEATURE_CRC32)
#include <arm_acle.h>
#endif
#elif defined(__SSE2__)
#include <immintrin.h>
#endif

typedef unsigned char Byte;
enum {
    MAX_NAME = 100, MAX_RECORD = MAX_NAME + 7, MAX_STATIONS = 10000,
    SLOTS = 32768, GUARD = 128, CURSORS = 6
};

typedef struct {
    uint64_t lo, hi;
} Key;

typedef struct {
    Key key;
    int64_t sum;
    uint32_t count;
    int32_t min, max;
    const Byte *name;
    size_t len;
    Byte padding[8];
} Station;

_Alignas(128) static Station table[SLOTS];
static Station *used[MAX_STATIONS];
static size_t nstations;

static inline uint64_t load64(const Byte *p)
{
    uint64_t x;
    memcpy(&x, p, sizeof x);
    return x;
}

static inline uint32_t mix(uint32_t h, uint64_t x)
{
#if defined(__aarch64__) && defined(__ARM_FEATURE_CRC32)
    return __crc32cd(h, x);
#elif defined(__x86_64__) && defined(__SSE4_2__)
    return (uint32_t)_mm_crc32_u64(h, x);
#else
    x ^= h;
    x ^= x >> 32;
    return (uint32_t)((x * UINT64_C(0x9e3779b97f4a7c15)) >> 32);
#endif
}

#if defined(__aarch64__)
static inline uint64_t separators(uint8x16_t raw)
{
    uint8x16_t matches = vceqq_u8(raw, vdupq_n_u8(';'));
    uint8x8_t packed = vshrn_n_u16(vreinterpretq_u16_u8(matches), 4);
    return vget_lane_u64(vreinterpret_u64_u8(packed), 0);
}
#endif

static inline unsigned read_key(const Byte *p, Key *key)
{
#if defined(__aarch64__) || defined(__SSE2__)
    static const Byte masks[32] = {
        255,255,255,255,255,255,255,255,255,255,255,255,255,255,255,255
    };
#if defined(__aarch64__)
    uint8x16_t raw = vld1q_u8(p);
    uint64_t bits = separators(raw);
    if (__builtin_expect(bits == 0, 0))
        return 16;
    unsigned len = (unsigned)__builtin_ctzll(bits) / 4;
    uint8x16_t k = vandq_u8(raw, vld1q_u8(masks + 15 - len));
    memcpy(key, &k, 16);
#else
    __m128i raw = _mm_loadu_si128((const __m128i *)p);
    unsigned bits = (unsigned)_mm_movemask_epi8(_mm_cmpeq_epi8(raw, _mm_set1_epi8(';')));
    if (__builtin_expect(bits == 0, 0))
        return 16;
    unsigned len = (unsigned)__builtin_ctz(bits);
    __m128i k = _mm_and_si128(raw, _mm_loadu_si128((const __m128i *)(masks + 15 - len)));
    memcpy(key, &k, 16);
#endif
    return len;
#else
    const Byte *sep = memchr(p, ';', 16);
    if (!sep)
        return 16;
    unsigned len = (unsigned)(sep - p);
    *key = (Key){0};
    memcpy(key, p, len + 1);
    return len;
#endif
}

static __attribute__((noinline)) Station *
probe(const Byte *p, size_t len, Key key, uint32_t hash)
{
    for (unsigned i = hash & (SLOTS - 1); ; i = (i + 1) & (SLOTS - 1)) {
        Station *s = &table[i];
        if (!s->name) {
            if (nstations == MAX_STATIONS) {
                fputs("Too many distinct stations\n", stderr);
                exit(EXIT_FAILURE);
            }
            s->key = key;
            s->name = p;
            s->len = len;
            s->min = INT32_MAX;
            s->max = INT32_MIN;
            used[nstations++] = s;
            return s;
        }
        if (s->key.lo == key.lo && s->key.hi == key.hi && s->len == len &&
            (len < 16 || memcmp(s->name + 16, p + 16, len - 16) == 0))
            return s;
    }
}

static __attribute__((noinline)) Station *long_name(const Byte *p)
{
#if defined(__aarch64__)
    uint64_t bits = separators(vld1q_u8(p + 16));
    const Byte *sep = bits ? p + 16 + __builtin_ctzll(bits) / 4
                           : memchr(p + 32, ';', MAX_NAME - 32 + 1);
#else
    const Byte *sep = memchr(p + 16, ';', MAX_NAME - 16 + 1);
#endif
    if (!sep) {
        fputs("Missing station delimiter within 100 bytes\n", stderr);
        exit(EXIT_FAILURE);
    }
    size_t len = (size_t)(sep - p);
    Key key = {load64(p), load64(p + 8)};
    uint32_t hash = mix(mix((uint32_t)len, key.lo), key.hi);
    for (size_t i = 16; i + 8 <= len; i += 8)
        hash = mix(hash, load64(p + i));
    if (len % 8)
        hash = mix(hash, load64(sep - 8));
    return probe(p, len, key, hash);
}

static inline const Byte *consume(const Byte *p)
{
    Key key;
    unsigned len = read_key(p, &key);
    Station *s;
    if (__builtin_expect(len < 16, 1)) {
        uint32_t hash = mix(0, key.lo ^ key.hi);
        s = &table[hash & (SLOTS - 1)];
        if (__builtin_expect(((s->key.lo ^ key.lo) | (s->key.hi ^ key.hi)) != 0, 0))
            s = probe(p, len, key, hash);
    } else {
        s = long_name(p);
        len = (unsigned)s->len;
    }

    const Byte *number = p + len + 1;
    uint64_t word = load64(number);
    unsigned dot = (unsigned)__builtin_ctz((~(uint32_t)word & 0x101000u) | 0x10000000u);
    int negative = !(word & 16);
    if (negative)
        word &= ~UINT64_C(255);
    uint64_t digits = (word << (28 - dot)) & UINT64_C(0x0f000f0f00);
    int value = (int)((digits * UINT64_C(0x640a0001) >> 32) & 1023);
    value = negative ? -value : value;
    s->sum += value;
    s->count++;
    s->min = value < s->min ? value : s->min;
    s->max = value > s->max ? value : s->max;
    return number + (dot >> 3) + 3;
}

static const Byte *boundary(const Byte *p, const Byte *end)
{
    const Byte *lf = memchr(p, '\n', (size_t)(end - p));
    return lf ? lf + 1 : end;
}

static void aggregate(const Byte *data, size_t size)
{
    const Byte *end = data + size;
    const Byte *p = data;
    if (size >= GUARD * 2) {
        const Byte *limit = end - GUARD;
        size_t step = (size - 2 * GUARD) / CURSORS;
        const Byte *cursor[CURSORS], *stop[CURSORS];
        cursor[0] = data;
        for (size_t i = 1; i < CURSORS; i++) {
            cursor[i] = boundary(data + i * step, limit);
            stop[i - 1] = cursor[i];
        }
        stop[CURSORS - 1] = limit;

        for (;;) {
            size_t remaining = (size_t)(stop[0] - cursor[0]);
            for (size_t i = 1; i < CURSORS; i++) {
                size_t bytes = (size_t)(stop[i] - cursor[i]);
                if (bytes < remaining)
                    remaining = bytes;
            }
            size_t rows = remaining / MAX_RECORD;
            if (!rows)
                break;
            do {
#if defined(__clang__)
#pragma clang loop unroll(full)
#elif defined(__GNUC__)
#pragma GCC unroll 6
#endif
                for (size_t i = 0; i < CURSORS; i++)
                    cursor[i] = consume(cursor[i]);
            } while (--rows);
        }
        for (size_t i = 0; i < CURSORS; i++)
            while (cursor[i] < stop[i])
                cursor[i] = consume(cursor[i]);
        p = cursor[CURSORS - 1];
    }

    static Byte tail[3 * GUARD];
    size_t left = (size_t)(end - p);
    memcpy(tail, p, left);
    p = tail;
    while (p < tail + left)
        p = consume(p);
}

static int compare_names(const void *a, const void *b)
{
    const Station *x = *(Station *const *)a;
    const Station *y = *(Station *const *)b;
    size_t n = x->len < y->len ? x->len : y->len;
    int result = memcmp(x->name, y->name, n);
    return result ? result : (int)x->len - (int)y->len;
}

static void print_tenths(int t)
{
    int a = abs(t);
    printf("%s%d.%d", t < 0 ? "-" : "", a / 10, a % 10);
}

static void print_results(void)
{
    qsort(used, nstations, sizeof *used, compare_names);
    putchar('{');
    for (size_t i = 0; i < nstations; i++) {
        const Station *s = used[i];
        int64_t n = s->count;
        int64_t bias = s->sum < 0 ? -((n - 1) / 2) : n / 2;
        int mean = (int)((s->sum + bias) / n);
        if (i)
            fputs(", ", stdout);
        fwrite(s->name, 1, s->len, stdout);
        putchar('=');
        print_tenths(s->min);
        putchar('/');
        print_tenths(mean);
        putchar('/');
        print_tenths(s->max);
    }
    puts("}");
}

int main(int argc, char **argv)
{
    if (argc != 2) {
        fprintf(stderr, "Usage: %s <filename>\n", argv[0]);
        return EXIT_FAILURE;
    }
    const char *path = argv[1];
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        perror(path);
        return EXIT_FAILURE;
    }
    struct stat st;
    if (fstat(fd, &st) < 0) {
        perror("fstat");
        close(fd);
        return EXIT_FAILURE;
    }
    size_t size = (size_t)st.st_size;
    if (!size) {
        close(fd);
        puts("{}");
        return EXIT_SUCCESS;
    }
    void *data = mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0);
    if (data == MAP_FAILED) {
        perror("mmap");
        close(fd);
        return EXIT_FAILURE;
    }
    close(fd);
    aggregate(data, size);
    print_results();
    munmap(data, size);
    return EXIT_SUCCESS;
}
