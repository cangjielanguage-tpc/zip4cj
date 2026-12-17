/*
 * C glue layer for zip4cj's native zlib deflate FFI.
 *
 * Self-contained on purpose: the z_stream layout and the zlib prototypes are
 * declared here so building does not require zlib.h (only libz at link time).
 * deflateInit2_ validates the version string and the struct size against the
 * compiled-in zlib, so instead of hard-coding ZLIB_VERSION we pass
 * zlibVersion() — the string reported by the very library we link against.
 *
 * CJ_ZlibStreamReset is the addition over stdx.compress.zlib's glue: zip4cj
 * reuses one deflate engine across entries via deflateReset.
 */

#include <stdlib.h>

/* z_stream — full layout so sizeof matches what deflateInit2_ expects. */
typedef struct z_stream_s {
    const unsigned char *next_in;
    unsigned int avail_in;
    unsigned long total_in;
    unsigned char *next_out;
    unsigned int avail_out;
    unsigned long total_out;
    const char *msg;
    void *state;
    void *(*zalloc)(void *, unsigned int, unsigned int);
    void (*zfree)(void *, void *);
    void *opaque;
    int data_type;
    unsigned long adler;
    unsigned long reserved;
} z_stream;

extern const char *zlibVersion(void);
extern int deflateInit2_(z_stream *strm, int level, int method, int windowBits,
    int memLevel, int strategy, const char *version, int stream_size);
extern int deflate(z_stream *strm, int flush);
extern int deflateReset(z_stream *strm);
extern int deflateEnd(z_stream *strm);

#define CJ_Z_DEFLATED 8

extern z_stream *CJ_CreateZlibStream(void)
{
    z_stream *stream = (z_stream *)malloc(sizeof(z_stream));
    if (stream == NULL) {
        return NULL;
    }
    stream->zalloc = (void *(*)(void *, unsigned int, unsigned int))0;
    stream->zfree = (void (*)(void *, void *))0;
    stream->opaque = (void *)0;
    stream->next_in = (const unsigned char *)0;
    stream->avail_in = 0;
    stream->next_out = (unsigned char *)0;
    stream->avail_out = 0;
    stream->total_in = 0;
    stream->total_out = 0;
    stream->msg = (const char *)0;
    stream->state = (void *)0;
    stream->data_type = 0;
    stream->adler = 0;
    stream->reserved = 0;
    return stream;
}

extern void CJ_SetInput(const unsigned char *nextIn, unsigned int availIn, z_stream *zlibStream)
{
    zlibStream->next_in = nextIn;
    zlibStream->avail_in = availIn;
}

extern void CJ_SetOutput(unsigned char *nextOut, unsigned int availOut, z_stream *zlibStream)
{
    zlibStream->next_out = nextOut;
    zlibStream->avail_out = availOut;
}

extern void CJ_FreeZlibStream(z_stream *zlibStream)
{
    if (zlibStream != (z_stream *)0) {
        free(zlibStream);
    }
}

extern int CJ_ZlibStreamEncodeInit(int level, int winBits, int memLevel, int strategy, z_stream *zlibStream)
{
    return deflateInit2_(zlibStream, level, CJ_Z_DEFLATED, winBits, memLevel, strategy,
        zlibVersion(), (int)sizeof(z_stream));
}

extern int CJ_ZlibStreamEncode(z_stream *zlibStream, int flushType)
{
    return deflate(zlibStream, flushType);
}

/* Cross-entry engine reuse: deflateReset rewinds the LZ77 state while the
 * window/hash/tree allocations stay resident. */
extern int CJ_ZlibStreamReset(z_stream *zlibStream)
{
    return deflateReset(zlibStream);
}

extern int CJ_ZlibStreamEncodeFini(z_stream *zlibStream)
{
    return deflateEnd(zlibStream);
}
