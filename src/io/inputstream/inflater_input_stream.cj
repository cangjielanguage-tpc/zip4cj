package zip4cj.io.inputstream

// Native C-zlib inflate engine for every cangjie target: Linux gnu / ohos /
// macOS link the system libz, and Windows statically embeds zlib through the
// prebuilt libstdx.compress.zlibFFI.a in third_party/ (see native.cj).
class InflaterInputStream <: DecompressedInputStream {
    // The system C zlib inflate engine (raw deflate, windowBits -15).
    private var zlibStream: CPointer<ZlibStream> = CPointer<ZlibStream>()
    // Cipher layer the compressed stream is pulled from.
    private var input: ICipherInputStream
    // Raw read batch: one compressed chunk at a time is pulled from the
    // cipher layer and fed to zlib until fully consumed.
    private var b: Array<Byte>
    // True once inflate reported Z_STREAM_END: read() then reports EOF.
    private var finished: Bool = false

    public init(cipherInputStream: ICipherInputStream, bufferSize: Int64) {
        super(cipherInputStream)
        this.input = cipherInputStream
        this.b = Array<Byte>(if (bufferSize <= 0) {
            1024
        } else {
            bufferSize
        }, repeat: 0)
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
            let err = inflateInit2_(this.zlibStream, -15, version, Int32(sizeOf<ZlibStream>()))
            if (err != Z_OK) {
                free(this.zlibStream)
                this.zlibStream = CPointer<ZlibStream>()
                throw IOException("inflateInit2 failed: err=${err}")
            }
        }
    }

    public func read(b: Array<Byte>): Int64 {
        if (this.finished) {
            return 0
        }
        var produced: Int64 = 0
        unsafe {
            while (produced == 0) {
                var s = this.zlibStream.read()
                if (s.availIn == 0) {
                    // fill(): pull the next raw batch from the cipher layer.
                    // EOF from upstream is EOF for the caller (zlib4cj parity).
                    let n = this.input.read(this.b)
                    if (n <= 0) {
                        return 0
                    }
                    let inHandle = acquireArrayRawData(this.b)
                    s = this.zlibStream.read()
                    s.nextIn = inHandle.pointer
                    s.availIn = UInt32(n)
                    this.zlibStream.write(s)
                    releaseArrayRawData(inHandle)
                }
                // Inflate straight into the caller's buffer. The zlib4cj pump
                // keeps looping while there is both room and input: inflate
                // may consume whole batches while still decoding block
                // headers without emitting a byte, and returning 0 there
                // would be mistaken for EOF by callers.
                let outHandle = acquireArrayRawData(b)
                s = this.zlibStream.read()
                s.nextOut = outHandle.pointer
                s.availOut = UInt32(b.size)
                this.zlibStream.write(s)
                var cur = s
                while (true) {
                    cur = this.zlibStream.read()
                    if (!(cur.availOut > 0 && cur.availIn > 0)) {
                        break
                    }
                    let err = inflate(this.zlibStream, Z_NO_FLUSH)
                    cur = this.zlibStream.read()
                    if (err == Z_STREAM_END) {
                        this.finished = true
                        break
                    }
                    if (err == Z_BUF_ERROR) {
                        // Not enough input to make progress; pull another
                        // batch on the next outer round.
                        break
                    }
                    if (err != Z_OK) {
                        releaseArrayRawData(outHandle)
                        throw IOException("inflate error: err=${err}")
                    }
                }
                releaseArrayRawData(outHandle)
                produced = Int64(b.size) - Int64(cur.availOut)
                if (this.finished) {
                    break
                }
            }
        }
        return produced
    }

    // Unconsumed bytes of the current raw read batch — the zlib4cj
    // inputLimit - pos_in equivalent (zlib tracks it as avail_in).
    private func getRemaining(): Int64 {
        if (this.zlibStream.isNull()) {
            return 0
        }
        var s = unsafe { this.zlibStream.read() }
        return Int64(s.availIn)
    }

    public func endOfEntryReached(inputStream: InputStream, numberOfBytesPushedBack: Int64) {
        super.endOfEntryReached(inputStream, numberOfBytesPushedBack)
    }

    public func pushBackInputStreamIfNecessary(pushbackInputStream: InputStream): Int64 {
        let n = this.getRemaining()
        if (n > 0) {
            // Push back the unconsumed tail of the last raw read batch: the
            // bytes the inflater read past the deflate stream end (e.g. the
            // data descriptor of the next entry). The batch length comes from
            // the cipher stream, since zlib only exposes the unconsumed count.
            let rawDataCache = getLastReadRawDataCache()
            let cacheLen = getLastReadRawDataCacheLen()
            (pushbackInputStream as PushbackInputStream).getOrThrow().unread(rawDataCache[cacheLen - n..cacheLen])
        }
        return n
    }

    public func close(): Unit {
        unsafe {
            if (!this.zlibStream.isNull()) {
                let err = inflateEnd(this.zlibStream)
                free(this.zlibStream)
                this.zlibStream = CPointer<ZlibStream>()
                if (err != Z_OK) {
                    throw IOException("inflateEnd failed: err=${err}")
                }
            }
        }
        super.close()
    }
}
