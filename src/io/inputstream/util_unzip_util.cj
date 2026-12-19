package zip4cj.io.inputstream

import std.sync.Mutex

public class UnzipUtil {
    private init() {}
    public static func createZipInputStream(zipModel: ZipModel, fileHeader: FileHeader, password: ?Array<Rune>,
        sharedRandomAccessFile!: ?RandomAccessFile = None, sharedFileLock!: ?Mutex = None): ZipInputStream {
        var splitInputStream: ?SplitFileInputStream = None
        try {
            let split = createSplitInputStream(zipModel, sharedRandomAccessFile: sharedRandomAccessFile,
                sharedFileLock: sharedFileLock)
            splitInputStream = split
            split.prepareExtractionForFileHeader(fileHeader)
            let zipInputStream = ZipInputStream(split, password: password)
            if (zipInputStream.getNextEntry(fileHeader, false).isNone()) {
                throw ZipException("Could not locate local file header for corresponding file header")
            }
            return zipInputStream
        } catch (e: IOException | ZipIOException | ZipException) {
            // ZipException included: LFH parse failures on truncated archives
            // throw ZipException too (e.g. "Could not fill buffer"), and the
            // split stream must not be left open behind a failed lookup.
            if (let Some(v) <- splitInputStream) {
                v.close()
            }
            throw e
        }
    }

    public static func applyFileAttributes(fileHeader: FileHeader, path: Path) {
        try {
            FileUtils.setFileAttributes(path, fileHeader.getExternalFileAttributes().getOrThrow())
            FileUtils.setFileLastModifiedTime(path, fileHeader.getLastModifiedTime())
        } catch (e: Exception) {
            FileUtils.setFileLastModifiedTimeWithoutNio(path, fileHeader.getLastModifiedTime())
        }
    }

    public static func createSplitInputStream(zipModel: ZipModel, sharedRandomAccessFile!: ?RandomAccessFile = None,
        sharedFileLock!: ?Mutex = None): SplitFileInputStream {
        let zipFile = zipModel.getZipFile()
        if (zipFile.fileName.endsWith(InternalZipConstants.SEVEN_ZIP_SPLIT_FILE_EXTENSION_PATTERN)) {
            return NumberedSplitFileInputStream(zipFile)
        }

        // Non-split archives read through the ZipFile-owned shared handle so
        // that getInputStream() no longer re-opens the zip file for every
        // entry. Split archives keep per-stream handles because reading them
        // switches between files.
        if (let Some(raf) <- sharedRandomAccessFile) {
            if (let Some(lock) <- sharedFileLock && !zipModel.isSplitArchive()) {
                return SharedRandomAccessInputStream(raf, lock)
            }
        }

        return ZipStandardSplitFileInputStream(zipFile, zipModel.isSplitArchive(),
            Int64(zipModel.getEndOfCentralDirectoryRecord().getNumberOfThisDisk()))

    }
}
