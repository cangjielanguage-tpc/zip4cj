package zip4cj.io.outputstream

// Fallback engine for non-Linux-x86_64/aarch64 targets (Windows/macOS/ohos/
// 32-bit): the cangjie-implemented zlib4cj deflate engine. The native C-zlib
// FFI variant lives in deflater_output_stream.cj behind the mirrored @When.
@When[os != "Linux" || (arch != "x86_64" && arch != "aarch64")]
class DeflaterOutputStream <: CompressedOutputStream {
    // level=0 (STORE): plain buffering around the cipher stream, no compressor.
    private var deflater1: BufferedOutputStream<ICipherOutputStream> = unsafe { zeroValue<BufferedOutputStream<ICipherOutputStream>>() }
    // level>0: the zlib4cj deflate engine, reused across entries via
    // resetForEntry (window/hash/table stay resident through deflateReset).
    private var deflater2: Zlib4cjDeflaterOutputStream = unsafe { zeroValue<Zlib4cjDeflaterOutputStream>() }
    private var compressionLevel: CompressionLevel
    private var level: Int64

    public init(cipherOutputStream: ICipherOutputStream, compressionLevel: CompressionLevel, bufferSize: Int64) {
        super(cipherOutputStream)
        this.compressionLevel = compressionLevel
        this.level = Int64(compressionLevel.getLevel())
        if (this.level == 0) {
            this.deflater1 = BufferedOutputStream<ICipherOutputStream>(cipherOutputStream)
        } else {
            this.deflater2 = Zlib4cjDeflaterOutputStream(cipherOutputStream, bufferSize: bufferSize, level: level)
        }
    }

    public func write(b: Array<UInt8>): Unit {
        if (this.level == 0) {
            this.deflater1.write(b)
        } else {
            this.deflater2.write(b)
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
        if (this.level == 0) {
            this.deflater1.flush()
        } else {
            this.deflater2.finish()
        }
        super.closeEntry()
    }

    public func resetForEntry(newCipherOutputStream: ICipherOutputStream): Unit {
        if (this.level == 0) {
            // STORE has no engine: flush pending bytes and rewrap the new
            // cipher stream.
            this.deflater1.flush()
            this.deflater1 = BufferedOutputStream<ICipherOutputStream>(newCipherOutputStream)
        } else {
            this.deflater2.resetForEntry(newCipherOutputStream)
        }
        super.resetForEntry(newCipherOutputStream)
    }

    /**
     * Final teardown: finish the deflate stream, close the cipher layer and
     * release the compression engine (deflateEnd). Only called by
     * ZipOutputStream.close() at archive end.
     */
    public func close(): Unit {
        if (this.level == 0) {
            this.deflater1.close()
        } else {
            this.deflater2.close()
        }
        super.close()
    }

    public func canReuseFor(zipParameters: ZipParameters): Bool {
        return zipParameters.getCompressionMethod() == CompressionMethod.DEFLATE &&
            Int64(zipParameters.getCompressionLevel().getLevel()) == this.level
    }
}
