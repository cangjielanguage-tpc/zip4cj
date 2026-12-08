package zip4cj.io.inputstream

import std.sync.Mutex

// Even though this abstract class has only abstract method definitions, it is not implemented as an interface because
// implementations of this class has to be used as an inputstream to ZipInputStream
public abstract class SplitFileInputStream <: InputStream & Resource {
    public func prepareExtractionForFileHeader(fileHeader: FileHeader): Unit
}

/**
 * A SplitFileInputStream that reads through a RandomAccessFile owned by the
 * ZipFile and shared by all entry input streams of that ZipFile.
 *
 * Each stream keeps its own logical position and seeks the shared handle to
 * that position before every read batch (serialized by the handle lock), so
 * several entry streams may be open at the same time without disturbing each
 * other. This mirrors java.util.zip.ZipFile, where all entry streams share
 * one synchronized RandomAccessFile, and lets ZipFile.getInputStream() avoid
 * re-opening the zip file (and the exists/stat/readlink work inside File
 * construction) on every call.
 *
 * close() does NOT close the shared handle: its lifetime is managed by the
 * owning ZipFile, which closes it once for all entry streams.
 */
class SharedRandomAccessInputStream <: SplitFileInputStream {
    private let randomAccessFile: RandomAccessFile
    private let handleLock: Mutex
    private var position: Int64 = 0

    public init(randomAccessFile: RandomAccessFile, handleLock: Mutex) {
        this.randomAccessFile = randomAccessFile
        this.handleLock = handleLock
    }

    public func prepareExtractionForFileHeader(fileHeader: FileHeader): Unit {
        // Only record the target offset; read() always seeks to the tracked
        // position first, so a handle position left behind by another entry
        // stream is corrected automatically.
        position = fileHeader.getOffsetLocalHeader()
    }

    func read(b: Array<Byte>, off: Int64, len: Int64): Int64 {
        if (len <= 0) {
            return 0
        }
        synchronized(handleLock) {
            // Skip the lseek when the handle already sits at this stream's
            // logical position (the common single-stream-at-a-time case);
            // RandomAccessFile maintains its position across reads.
            if (randomAccessFile.getFilePointer() != position) {
                randomAccessFile.seek(position)
            }
            let readLen = randomAccessFile.read(b, off, len)
            if (readLen > 0) {
                position += readLen
            }
            return readLen
        }
    }

    public func read(b: Array<Byte>): Int64 {
        if (b.isEmpty()) {
            return 0
        }
        return read(b, 0, b.size)
    }

    public func isClosed(): Bool {
        randomAccessFile.isClosed()
    }

    public func close(): Unit {
        // The shared handle belongs to the ZipFile; nothing to release here.
    }
}
