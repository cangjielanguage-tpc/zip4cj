/*
 * Copyright (c) Huawei Technologies Co., Ltd. 2022-2024. All rights reserved.
 */
package zip4cj.io.outputstream

open class CompressedOutputStream <: OutputStream & Resource {
    private var cipherOutputStream: ICipherOutputStream
    public init(cipherOutputStream: ICipherOutputStream) {
        this.cipherOutputStream = cipherOutputStream
    }

    public open func write(b: Array<UInt8>): Unit {
        cipherOutputStream.write(b)
    }

    public open func closeEntry(): Unit {
        cipherOutputStream.closeEntry()
    }

    public open func close(): Unit {
        cipherOutputStream.close()
    }

    public open func isClosed(): Bool {
        (cipherOutputStream as Resource).getOrThrow().isClosed()
    }

    public open func getCompressedSize(): Int64 {
        return cipherOutputStream.getNumberOfBytesWrittenForThisEntry()
    }

    public open func flush(): Unit {}

    /**
     * Whether this stream can be reconfigured (resetForEntry) for an entry
     * with the given parameters instead of being rebuilt. Overridden by
     * DeflaterOutputStream (method DEFLATE + same level) and
     * StoreOutputStream (method STORE).
     */
    public open func canReuseFor(zipParameters: ZipParameters): Bool {
        return false
    }

    /**
     * Reconfigure the compressed stream for a new entry without destroying
     * it: swap in the freshly created cipher layer. Subclasses override to
     * also reset their compression engine (Deflate deflateReset, ...).
     */
    public open func resetForEntry(newCipherOutputStream: ICipherOutputStream): Unit {
        // The replaced cipher layer's per-entry trailer is already on the
        // wire (AesCipherOutputStream.closeEntry writes the final MAC during
        // closeEntry()); its close() here merely releases it.
        cipherOutputStream.close()
        cipherOutputStream = newCipherOutputStream
    }
}
