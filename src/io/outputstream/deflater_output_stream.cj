package zip4cj.io.outputstream

import std.io.IOException

// Native C-zlib engine for every cangjie target: Linux gnu / ohos / macOS
// link the system libz, and Windows statically embeds zlib through the
// prebuilt libstdx.compress.zlibFFI.a in third_party/ (see native.cj).
class DeflaterOutputStream <: CompressedOutputStream {
    // level=0 (STORE): plain buffering around the cipher stream, no compressor.
    private var deflater1: ?BufferedOutputStream<ICipherOutputStream> = None
    // level>0: the system C zlib deflate engine, driven through the FFI
    // glue in native.cj. The zlib4cj stream wrappers and the cangjie-implemented
    // zlib engine are both bypassed: the write path is this class -> C zlib
    // -> cipher stream.
    private var zlibStream: CPointer<ZlibStream> = CPointer<ZlibStream>()
    // Cipher layer the deflate pump writes into; swapped on resetForEntry,
    // closed on close() (the old zlib4cj wrapper closed it via aotuOutClose).
    private var deflateOut: ?ICipherOutputStream = None
    // Output buffer the deflate pump packs compressed bytes into before
    // handing them to the cipher layer in one write.
    private var deflateBuf: Array<Byte> = InternalZipConstants.NULL_BYTE_ARRAY
    private var compressionLevel: CompressionLevel

    public init(cipherOutputStream: ICipherOutputStream, compressionLevel: CompressionLevel, bufferSize: Int64) {
        super(cipherOutputStream)
        this.compressionLevel = compressionLevel
        let level = Int64(compressionLevel.getLevel())
        if (level == 0) {
            this.deflater1 = BufferedOutputStream<ICipherOutputStream>(cipherOutputStream)
            return
        }
        // Same parameters as zlib4cj.DeflaterOutputStream: raw deflate stream
        // (windowBits -15), level clamped to 1..9, default memLevel/strategy.
        // The stream is zero-filled before deflateInit2_: zalloc/zfree == NULL
        // makes zlib install its default allocators.
        let lev = if (level < 0 || level > 9) {
            6
        } else {
            level
        }
        unsafe {
            this.zlibStream = malloc(sizeOf<ZlibStream>())
            if (this.zlibStream.isNull()) {
                throw IOException("Failed to allocate memory for zlib stream.")
            }
            memset(this.zlibStream, 0, sizeOf<ZlibStream>())
            let version = zlibVersion()
            if (version.isNull()) {
                free(this.zlibStream)
                this.zlibStream = CPointer<ZlibStream>()
                throw IOException("zlibVersion returned null.")
            }
            let err = deflateInit2_(this.zlibStream, Int32(lev), Z_DEFLATED, -15,
                DEF_MEM_LEVEL, Z_DEFAULT_STRATEGY, version, Int32(sizeOf<ZlibStream>()))
            if (err != Z_OK) {
                free(this.zlibStream)
                this.zlibStream = CPointer<ZlibStream>()
                throw IOException("deflateInit2 failed: err=${err}")
            }
        }
        // zlib4cj falls back to 1024 for non-positive sizes; mirror that.
        this.deflateBuf = Array<Byte>(if (bufferSize <= 0) {
            1024
        } else {
            bufferSize
        }, repeat: 0)
        this.deflateOut = cipherOutputStream
    }

    private func isStore(): Bool {
        return Int64(this.compressionLevel.getLevel()) == 0
    }

    public func write(b: Array<UInt8>): Unit {
        if (this.isStore()) {
            this.deflater1?.write(b)
            return
        }
        // The zlib4cj pump, inlined over the FFI. The `finished` guard of the
        // original is omitted on purpose: zip4cj finishes the stream in
        // closeEntry() and resets it in resetForEntry() before any further
        // write, so the engine can never be finished here. syncFlush is never
        // armed by zip4cj either, so the flush mode is Z_NO_FLUSH.
        let out = this.deflateOut.getOrThrow()
        unsafe {
            let inHandle = acquireArrayRawData(b)
            var s = this.zlibStream.read()
            s.nextIn = inHandle.pointer
            s.availIn = UInt32(b.size)
            this.zlibStream.write(s)
            var remaining = true
            while (remaining) {
                let outHandle = acquireArrayRawData(this.deflateBuf)
                s = this.zlibStream.read()
                s.nextOut = outHandle.pointer
                s.availOut = UInt32(this.deflateBuf.size)
                this.zlibStream.write(s)
                let err = deflate(this.zlibStream, Z_NO_FLUSH)
                let z = this.zlibStream.read()
                releaseArrayRawData(outHandle)
                let produced = this.deflateBuf.size - Int64(z.availOut)
                if (produced > 0) {
                    out.write(this.deflateBuf[0..produced])
                }
                if (err == Z_STREAM_END) {
                    remaining = false
                } else if (err == Z_BUF_ERROR) {
                    // zlib4cj semantics: stop only when the output buffer is
                    // exhausted; the leftover input is re-set wholesale by the
                    // next write()'s CJ_SetInput. With a fresh output buffer
                    // armed above, this branch is unreachable.
                    if (z.availOut == 0) {
                        remaining = false
                    } else {
                        releaseArrayRawData(inHandle)
                        throw IOException("zlib deflate made no progress")
                    }
                } else if (err != Z_OK) {
                    releaseArrayRawData(inHandle)
                    throw IOException("zlib deflate failed: err=${err}")
                }
                if (z.availIn == 0) {
                    remaining = false
                }
            }
            releaseArrayRawData(inHandle)
        }
    }

    /**
     * Finish the current entry's compressed stream (EOB marker) so the
     * compressor sits at a clean end-of-stream state, then let the cipher
     * layer close this entry. We deliberately do NOT close the compression
     * engine here — it is reused across entries via resetForEntry, saving
     * a full deflateInit2 (window/hash/tree allocation) per entry.
     */
    public func closeEntry(): Unit {
        if (this.isStore()) {
            this.deflater1?.flush()
        } else {
            this.deflateFinish()
        }
        super.closeEntry()
    }

    // The zlib4cj finish pump, inlined over the FFI: drive the engine with
    // Z_FINISH until Z_STREAM_END, flushing every produced chunk to the
    // cipher layer.
    private func deflateFinish(): Unit {
        let out = this.deflateOut.getOrThrow()
        unsafe {
            let outHandle = acquireArrayRawData(this.deflateBuf)
            while (true) {
                // Fresh output space every round: the zlib4cj finish loop
                // re-arms the buffer (resetOutBuf) after each flushed chunk;
                // without this the second round runs with avail_out == 0,
                // deflate cannot advance, and produced stays == bufsize.
                var s = this.zlibStream.read()
                s.nextOut = outHandle.pointer
                s.availOut = UInt32(this.deflateBuf.size)
                this.zlibStream.write(s)
                let err = deflate(this.zlibStream, Z_FINISH)
                let z = this.zlibStream.read()
                let produced = this.deflateBuf.size - Int64(z.availOut)
                if (produced > 0) {
                    out.write(this.deflateBuf[0..produced])
                }
                if (err == Z_STREAM_END) {
                    break
                }
                if (err != Z_OK && err != Z_BUF_ERROR) {
                    releaseArrayRawData(outHandle)
                    throw IOException("zlib deflate failed: err=${err}")
                }
            }
            releaseArrayRawData(outHandle)
        }
    }

    public func resetForEntry(newCipherOutputStream: ICipherOutputStream): Unit {
        if (this.isStore()) {
            // STORE has no engine: flush pending bytes and rewrap the new
            // cipher stream.
            this.deflater1?.flush()
            this.deflater1 = BufferedOutputStream<ICipherOutputStream>(newCipherOutputStream)
        } else {
            unsafe {
                // deflateReset rewinds the LZ77 match-finder and bit-buffer
                // state; window/hash/table stay resident, so the next entry
                // compresses identically to a freshly initialized engine.
                let err = deflateReset(this.zlibStream)
                if (err != Z_OK) {
                    throw IOException("deflateReset failed: err=${err}")
                }
            }
            this.deflateOut = newCipherOutputStream
        }
        super.resetForEntry(newCipherOutputStream)
    }

    /**
     * Final teardown: finish the deflate stream, close the cipher layer and
     * release the compression engine (deflateEnd). Only called by
     * ZipOutputStream.close() at archive end.
     */
    public func close(): Unit {
        if (this.isStore()) {
            this.deflater1?.close()
            return
        }
        // Already released by a prior close(): no-op, keeping repeated
        // close()/rebuild paths safe.
        if (this.zlibStream.isNull()) {
            return
        }
        // Mirror zlib4cj CompressOutputStream.close(): finish the stream and
        // close the cipher layer, then release the engine. deflateFinish and
        // the cipher close may throw (IO errors) — but the zlib window/hash/
        // tree are malloc'ed native memory the GC cannot reclaim, so the
        // engine teardown runs in finally on every path. deflateEnd's error
        // code is deliberately ignored: after a prior exception it carries no
        // extra signal, and leaking is the worse failure.
        try {
            this.deflateFinish()
            this.deflateOut?.close()
        } finally {
            unsafe {
                if (!this.zlibStream.isNull()) {
                    deflateEnd(this.zlibStream)
                    free(this.zlibStream)
                    this.zlibStream = CPointer<ZlibStream>()
                }
            }
            this.deflateOut = None
        }
    }

    public func canReuseFor(zipParameters: ZipParameters): Bool {
        return zipParameters.getCompressionMethod() == CompressionMethod.DEFLATE &&
            Int64(zipParameters.getCompressionLevel().getLevel()) == Int64(compressionLevel.getLevel())
    }
}
