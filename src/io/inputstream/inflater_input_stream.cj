package zip4cj.io.inputstream



class InflaterInputStream <: DecompressedInputStream {
    private var inflater: Zlib4cjInflaterInputStream
    private var buff: Array<Byte>

    public init(cipherInputStream: ICipherInputStream, bufferSize: Int64) {
        super(cipherInputStream)
        this.inflater = Zlib4cjInflaterInputStream(cipherInputStream, bufferSize)
        buff = Array<Byte>(bufferSize, repeat: 0)
    }

    public func read(b: Array<Byte>): Int64 {
        return this.inflater.read(b)
    }

    public func endOfEntryReached(inputStream: InputStream, numberOfBytesPushedBack: Int64) {
        //inflater.end()
        super.endOfEntryReached(inputStream, numberOfBytesPushedBack)
    }

    public func pushBackInputStreamIfNecessary(pushbackInputStream: InputStream): Int64 {
        let n = this.inflater.getRemaining()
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
        inflater.close()
        super.close()
    }
}
