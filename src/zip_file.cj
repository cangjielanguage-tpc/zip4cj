package zip4cj

import std.io.InputStream
import std.io.IOException
import std.fs.exists
import std.fs.canonicalize
import std.fs.Path
import std.fs.FileInfo
import std.fs.OpenMode
import std.sync.Mutex
import std.collection.Map

public import zip4cj.io.inputstream.*
public import zip4cj.io.outputstream.*
public import zip4cj.util.*
public import zip4cj.model.*
public import zip4cj.tasks.*
public import zip4cj.util.*
public import zip4cj.crypto.*
public import zip4cj.headers.*
public import zip4cj.progress.*
public import zip4cj.exception.*
public import zip4cj.model.enums.*
import zip4cj.util.internals.*


let zipParameters = ZipParameters()
let unZipParameters = UnzipParameters()

public class ZipFile <: Resource {
    private let zipFile: Path
    private var isClose = false
    private var zipModelOpt: ZipModel = unsafe { zeroValue<ZipModel>() }

    private prop zipModel: ZipModel {
        get() {
            if (isNullzipModel) {
                throw NoneValueException("ZipModel not initialized.")
            }
            this.zipModelOpt
        }
    }
    private var isNullzipModel: Bool = true
    private var isEncrypte: Bool = false
    private var progressMonitor: ProgressMonitor
    private var runInThread: Bool
    private var password: ?Array<Rune>
    private let headerWriter = HeaderWriter()
    private var executorService: ?ExecutorService = None
    private var bufferSize: Int64 = InternalZipConstants.BUFF_SIZE
    private let openInputStreams = ArrayList<Resource>()
    // Shared read-only handle used by all entry streams of non-split archives.
    // Opened lazily on the first getInputStream() call instead of once per
    // call; entry streams seek/read it concurrently, so access is guarded by
    // the lock below (mirrors java.util.zip.ZipFile's single shared raf).
    private var sharedRandomAccessFile: ?RandomAccessFile = None
    private let sharedRandomAccessFileLock = Mutex()
    // Registry prune threshold: pruning scans the list linearly, so it runs
    // amortized O(1) per registration and keeps the list at ~O(live streams).
    private static let PRUNE_OPEN_INPUT_STREAMS_THRESHOLD: Int64 = 1024
    private var useUtf8CharsetForPasswords = InternalZipConstants.USE_UTF8_FOR_PASSWORD_ENCODING_DECODING

    public init(zipFile: String) {
        this(Path(zipFile), None)
    }

    public init(zipFile: Path) {
        this(zipFile, None)
    }

    public init(zipFile: String, password: Array<Rune>) {
        this(Path(zipFile), password)
    }

    public init(zipFile: Path, password: ?Array<Rune>) {
        this.zipFile = if (exists(zipFile)) {
            canonicalize(zipFile)
        } else {
            if (zipFile.isAbsolute()) {
                zipFile
            } else {
                InternalZipConstants.FILE_CURRENT_PATH.join(zipFile)
            }
        }
        this.password = password
        this.runInThread = false
        this.progressMonitor = ProgressMonitor()
    }

    ~init() {
        // Finalizer cannot propagate errors: same guaranteed-cleanup order as
        // close(), with failures swallowed best-effort.
        synchronized(sharedRandomAccessFileLock) {
            for (i in 0..openInputStreams.size) {
                try {
                    openInputStreams[i].close()
                } catch (e: Exception) {
                    // Best-effort in a finalizer.
                }
            }
            this.openInputStreams.clear()
            if (let Some(v) <- this.sharedRandomAccessFile) {
                try {
                    v.close()
                } catch (e: Exception) {
                    // Best-effort in a finalizer.
                }
                this.sharedRandomAccessFile = None
            }
        }
        if (let Some(v) <- this.executorService) {
            try {
                v.close()
            } catch (e: Exception) {
                // Best-effort in a finalizer.
            }
        }
    }

    public func createSplitZipFile(
        filesToAdd: Collection<Path>,
        parameters: ZipParameters,
        splitArchive: Bool,
        splitLength: Int64) {
        if (let Some(v) <- (filesToAdd as ArrayList<Path>)) {
            createSplitZipFile(unsafe{v.getRawArray()[0..v.size]}, parameters, splitArchive, splitLength)
        } else if (let Some(v) <- (filesToAdd as Array<Path>)) {
            createSplitZipFile(v, parameters, splitArchive, splitLength)
        } else {
            createSplitZipFile(filesToAdd.toArray(), parameters, splitArchive, splitLength)
        }
    }

    public func createSplitZipFile(
        filesToAdd: Array<Path>,
        parameters: ZipParameters,
        splitArchive: Bool,
        splitLength: Int64
    ) {
        if (exists(zipFile)) {
            throw ZipException(
                "zip file: ${zipFile} already exists. To add files to existing zip file use addFile method")
        }
        if (filesToAdd.size == 0) {
            throw ZipException("input file List is None, cannot create zip file")
        }
        createNewZipModel()
        zipModel.setSplitArchive(splitArchive)
        zipModel.setSplitLength(if (splitArchive) {
            splitLength
        } else {
            -1
        })
        AddFilesToZipTask(zipModel, password, headerWriter, buildAsyncParameters()).execute(
            AddFilesToZipTaskParameters(filesToAdd, parameters, buildConfig()))
    }

    public func createSplitZipFile(
        inputStream: InputStream,
        parameters: ZipParameters,
        splitArchive: Bool,
        splitLength: Int64
    ) {
        if (exists(zipFile)) {
            throw ZipException(
                "zip file: ${zipFile} already exists. To add files to existing zip file use addFile method")
        }
        createNewZipModel()
        zipModel.setSplitArchive(splitArchive)
        zipModel.setSplitLength(if (splitArchive) {
            splitLength
        } else {
            -1
        })
        AddStreamToZipTask(zipModel, password, headerWriter, buildAsyncParameters()).execute(
        AddStreamToZipTaskParameters(inputStream, parameters, buildConfig()))
    }

    public func createSplitZipFileFromFolder(
        folderToAdd: Path,
        parameters: ZipParameters,
        splitArchive: Bool,
        splitLength: Int64
    ) {
        createNewZipModel()
        zipModel.setSplitArchive(splitArchive)
        if (splitArchive) {
            zipModel.setSplitLength(splitLength)
        }
        addFolder(folderToAdd, parameters, false)
    }

    public func addFile(fileToAdd: String) {
        this.addFile(fileToAdd, zipParameters)
    }
    public func addFile(fileToAdd: String, parameters: ZipParameters) {
        if (!Zip4cjUtil.isStringNotNullAndNotEmpty(fileToAdd)) {
            throw ZipException("file to add is None or empty")
        }
        addFiles([Path(fileToAdd)], parameters)
    }

    public func addFile(fileToAdd: Path) {
        this.addFiles([fileToAdd], zipParameters)
    }
    public func addFile(fileToAdd: Path, parameters: ZipParameters) {
        addFiles([fileToAdd], parameters)
    }

    public func addFiles(filesToAdd: Collection<Path>) {
        addFiles(filesToAdd, zipParameters)
    }
    public func addFiles(filesToAdd: Collection<Path>, parameters: ZipParameters ) {
        if (let Some(v) <- (filesToAdd as ArrayList<Path>)) {
            addFiles(unsafe{v.getRawArray()[0..v.size]}, parameters)
        } else if (let Some(v) <- (filesToAdd as Array<Path>)) {
            addFiles(v, parameters)
        } else {
            addFiles(filesToAdd.toArray(), parameters)
        }
    }

    public func addFiles(filesToAdd: Array<Path>) {
        this.addFiles(filesToAdd, zipParameters)
    }
    public func addFiles(filesToAdd: Array<Path>, parameters: ZipParameters) {
        if (filesToAdd.size == 0) {
            throw ZipException("input file List is None or empty")
        }
        this.readZipInfo()
        if (exists(zipFile) && zipModel.isSplitArchive()) {
            throw ZipException("Zip file already exists. Zip file format does not allow updating split/spanned files")
        }
        invalidateSharedRandomAccessFile()
        AddFilesToZipTask(zipModel, password, headerWriter, buildAsyncParameters()).execute(
            AddFilesToZipTaskParameters(filesToAdd, parameters, buildConfig()))
    }

    public func addFolder(folderToAdd: Path) {
        this.addFolder(folderToAdd, zipParameters, true)
    }
    public func addFolder(folderToAdd: Path, parameters: ZipParameters ) {
        this.addFolder(folderToAdd, parameters, true)
    }
    public func addFolder(folderToAdd: Path, parameters: ZipParameters, checkSplitArchive: Bool) {
        if (!FileInfo(folderToAdd).isDirectory()) {
            throw ZipException("input folder is not a directory")
        }
        this.readZipInfo()
        if (checkSplitArchive) {
            if (zipModel.isSplitArchive()) {
                throw ZipException(
                    "This is a split archive. Zip file format does not allow updating split/spanned files")
            }
        }
        invalidateSharedRandomAccessFile()
        AddFolderToZipTask(zipModel, password, headerWriter, buildAsyncParameters()).execute(
            AddFolderToZipTaskParameters(folderToAdd, parameters, buildConfig()))
    }

    public func addStream(inputStream: InputStream, parameters: ZipParameters) {
        this.setRunInThread(false)
        this.readZipInfo()
        if (exists(zipFile) && zipModel.isSplitArchive()) {
            throw ZipException("Zip file already exists. Zip file format does not allow updating split/spanned files")
        }
        invalidateSharedRandomAccessFile()
        AddStreamToZipTask(zipModel, password, headerWriter, buildAsyncParameters()).execute(
            AddStreamToZipTaskParameters(inputStream, parameters, buildConfig()))
    }

    public func extractAll(destinationPath: String) {
        this.extractAll(destinationPath, unZipParameters)
    }
    public func extractAll(destinationPath: String, unzipParameters: UnzipParameters ) {
        if (!Zip4cjUtil.isStringNotNullAndNotEmpty(destinationPath)) {
            throw ZipException("output path is None or invalid")
        }
        if (!Zip4cjUtil.createDirectoryIfNotExists(Path(destinationPath))) {
            throw ZipException("invalid output path")
        }
        if (isNullzipModel) {
            this.readZipInfo()
        }
        // Throw an exception if zipModel is still None
        if (isNullzipModel) {
            throw ZipException("Internal error occurred when extracting zip file")
        }
        ExtractAllFilesTask(zipModel, password, unzipParameters, buildAsyncParameters()).execute(
            ExtractAllFilesTaskParameters(destinationPath, buildConfig()))
    }

    public func extractFile(fileHeader: FileHeader, destinationPath: String) {
        this.extractFile(fileHeader, destinationPath, None, unZipParameters)
    }

    public func extractFile(fileHeader: FileHeader, destinationPath: String, newFileName: ?String) {
        this.extractFile(fileHeader, destinationPath, newFileName, unZipParameters)
    }

    public func extractFile(fileHeader: FileHeader, destinationPath: String, parameters: UnzipParameters) {
        this.extractFile(fileHeader, destinationPath, None, parameters)
    }
    public func extractFile(fileHeader: FileHeader, destinationPath: String, newFileName: ?String, parameters: UnzipParameters) {
        extractFile(fileHeader.getFileName().getOrThrow(), destinationPath, newFileName, parameters)
    }
    public func extractFile(fileName: String, destinationPath: String) {
        this.extractFile(fileName, destinationPath, None, unZipParameters)
    }
    public func extractFile(fileName: String, destinationPath: String, newFileName: ?String) {
        this.extractFile(fileName, destinationPath, newFileName, unZipParameters)
    }
    public func extractFile(fileName: String, destinationPath: String, parameters: UnzipParameters) {
        this.extractFile(fileName, destinationPath, None, parameters)
    }
    public func extractFile(fileName: String, destinationPath: String, newFileName: ?String, parameters: UnzipParameters) {
        if (!Zip4cjUtil.isStringNotNullAndNotEmpty(fileName)) {
            throw ZipException("file to extract is None or empty, cannot extract file")
        }
        if (!Zip4cjUtil.isStringNotNullAndNotEmpty(destinationPath)) {
            throw ZipException("destination path is empty or None, cannot extract file")
        }
        this.readZipInfo()
        ExtractFileTask(zipModel, password, parameters, buildAsyncParameters()).execute(
            ExtractFileTaskParameters(destinationPath, fileName, newFileName, buildConfig()))
    }

    public func getFileHeaders(): ArrayList<FileHeader> {
        readZipInfo()
        match(zipModel.getCentralDirectory()) {
            case Some(v) => v.getFileHeaders()
            case None => ArrayList<FileHeader>()
        }
    }

    public func getFileHeader(fileName: String ): ?FileHeader {
        if (!Zip4cjUtil.isStringNotNullAndNotEmpty(fileName)) {
            throw ZipException("file name is empty or None, cannot remove file")
        }
        readZipInfo()
        if (zipModel.getCentralDirectory().isNone()) {
            return None
        }
        return HeaderUtil.getFileHeader(zipModel, fileName)
    }

    public func isEncrypted(): Bool {
        if (isNullzipModel) {
            readZipInfo()
            if (isNullzipModel) {
                throw ZipException("Zip Model is null")
            }
        }
        match (zipModel.getCentralDirectory()) {
            case Some(v) => 
                let fileHeaders = v.getFileHeaders()
                for (i in 0..fileHeaders.size where fileHeaders[i].isEncrypted()) {
                    isEncrypte = true
                    break
                }
            case None => throw ZipException("invalid zip file")
        }
        return isEncrypte
    }

    public func isSplitArchive(): Bool {
        if (isNullzipModel) {
            this.readZipInfo()
            if (isNullzipModel) {
                throw ZipException("Zip Model is None")
            }
        }
        return zipModel.isSplitArchive()
    }

    public func removeFile(fileHeader: FileHeader) {
        removeFile(fileHeader.getFileName().getOrThrow())
    }

    public func removeFile(fileName: String) {
        if (!Zip4cjUtil.isStringNotNullAndNotEmpty(fileName)) {
            throw ZipException("file name is empty or None, cannot remove file")
        }
        removeFiles([fileName])
    }

    public func removeFiles(fileNames: Collection<String>) {
        if (let Some(v) <- (fileNames as ArrayList<String>)) {
            removeFiles(unsafe {v.getRawArray()[0..v.size]})
        } else if (let Some(v) <- (fileNames as Array<String>)) {
            removeFiles(v)
        } else {
            removeFiles(fileNames.toArray())
        }
    }
    public func removeFiles(fileNames: Array<String>) {
        if (fileNames.isEmpty()) {
            return
        }
        if (isNullzipModel) {
            this.readZipInfo()
        }
        if (zipModel.isSplitArchive()) {
            throw ZipException("Zip file format does not allow updating split/spanned files")
        }
        invalidateSharedRandomAccessFile()
        RemoveFilesFromZipTask(zipModel, headerWriter, buildAsyncParameters()).execute(
            RemoveFilesFromZipTaskParameters(fileNames, buildConfig()))
    }

    public func renameFile(fileHeader: FileHeader, newFileName: String) {
        if (let Some(v) <- fileHeader.getFileName()) {
            renameFile(v, newFileName)
        } else {
            throw NoneValueException("The fileName of the FileHeader class is None.")
        }
    }

    public func renameFile(fileNameToRename: String, newFileName: String) {
        if (Zip4cjUtil.isStringNullOrEmpty(fileNameToRename)) {
            throw ZipException("file name to be changed is None or empty")
        }
        if (Zip4cjUtil.isStringNullOrEmpty(newFileName)) {
            throw ZipException("newFileName is None or empty")
        }
        renameFiles(HashMap<String, String>([(fileNameToRename, newFileName)]))
    }

    public func renameFiles(fileNamesMap: Map<String, String>) {
        if (fileNamesMap.size == 0) {
            return
        }
        this.readZipInfo()
        if (zipModel.isSplitArchive()) {
            throw ZipException("Zip file format does not allow updating split/spanned files")
        }
        var asyncTaskParameters: AsyncTaskParameters = buildAsyncParameters()
        RenameFilesTask(zipModel, headerWriter, RawIO(), asyncTaskParameters).execute(
            RenameFilesTaskParameters(fileNamesMap, buildConfig()))
    }

    public func mergeSplitFiles(outputZipFile: Path) {
        if (exists(outputZipFile)) {
            throw ZipException("output Zip File already exists")
        }
        this.readZipInfo()
        if (this.isNullzipModel) {
            throw ZipException("zip model is None, corrupt zip file?")
        }
        invalidateSharedRandomAccessFile()
        MergeSplitZipFileTask(zipModel, buildAsyncParameters()).execute(
            MergeSplitZipFileTaskParameters(outputZipFile, buildConfig()))
    }

    public func setComment(comment: String): Unit {
        if (!exists(this.zipFile)) {
            throw ZipException("zip file does not exist, cannot set comment for zip file")
        }
        readZipInfo()
        invalidateSharedRandomAccessFile()
        SetCommentTask(zipModel, buildAsyncParameters()).execute(
            SetCommentTaskTaskParameters(comment, buildConfig()))
    }

    public func getComment(): String {
        if (!exists(this.zipFile)) {
            throw ZipException("zip file does not exist, cannot read comment")
        }
        readZipInfo()
        return zipModel.getEndOfCentralDirectoryRecord().getComment()
    }


    public func getInputStream(fileHeader: FileHeader): ZipInputStream {
        this.readZipInfo()
        if (isNullzipModel) {
            throw ZipException("zip model is None, cannot get inputstream")
        }
        // Non-split archives share one read-only handle across all entry
        // streams, so the zip file is opened once instead of once per entry;
        // split archives keep opening per-stream handles (reading them
        // switches between files).
        // Lifecycle serialization with close(): isClose is checked and the
        // stream registered under the same mutex close() holds, so a close()
        // completing in between can neither lazily re-open a handle on a
        // closed instance nor leave a registered stream unowned. (A lock-free
        // pre-check here would read isClose unguarded — deliberately omitted.)
        synchronized(sharedRandomAccessFileLock) {
            if (isClose) {
                throw ZipException("zip file is closed")
            }
            // Prune already-closed streams: the registry only shrinks on
            // ZipFile.close() otherwise, and unbounded getInputStream()/close()
            // cycles accumulate dead entries (~12KB each; 65600 of them OOM a
            // 256MB heap). Resource.isClosed() makes this possible without
            // identity comparison, which cangjie does not provide for classes
            // without an operator== overload.
            if (openInputStreams.size >= PRUNE_OPEN_INPUT_STREAMS_THRESHOLD) {
                var i = 0
                while (i < openInputStreams.size) {
                    if (openInputStreams[i].isClosed()) {
                        openInputStreams.remove(at: i)
                    } else {
                        i++
                    }
                }
            }
            var zipInputStream = UnzipUtil.createZipInputStream(zipModel, fileHeader, password,
                sharedRandomAccessFile: getSharedRandomAccessFileLocked(),
                sharedFileLock: sharedRandomAccessFileLock)
            openInputStreams.add(zipInputStream)
            return zipInputStream
        }
    }

    // Caller must hold sharedRandomAccessFileLock.
    private func getSharedRandomAccessFileLocked(): RandomAccessFile {
        if (isClose) {
            throw ZipException("zip file is closed")
        }
        if (let Some(v) <- sharedRandomAccessFile) {
            return v
        }
        let raf = RandomAccessFile(this.zipFile, OpenMode.Read)
        this.sharedRandomAccessFile = raf
        return raf
    }

    // Modify operations rewrite the archive via temp file + rename, which
    // unlinks the inode the cached shared read-only handle points at; keeping
    // the cached handle would read the OLD file with the NEW offsets. Drop it
    // before the rewrite so the next getInputStream() re-opens the rewritten
    // file. This also releases the handle before remove(zipFile), which would
    // otherwise fail on platforms without delete-while-open (Windows).
    private func invalidateSharedRandomAccessFile(): Unit {
        synchronized(sharedRandomAccessFileLock) {
            if (let Some(v) <- this.sharedRandomAccessFile) {
                v.close()
                this.sharedRandomAccessFile = None
            }
        }
    }

    public func isValidZipFile(): Bool {
        if (!exists(zipFile)) {
            return false
        }
        try {
            this.readZipInfo()
            if (zipModel.isSplitArchive() && !this.verifyAllSplitFilesOfZipExists(this.getSplitZipFiles())) {
                return false
            }
            return true
        } catch (e: Exception) {
            return false
        }
    }
    public func getSplitZipFiles(): ArrayList<Path> {
        this.readZipInfo()
        return FileUtils.getSplitZipFiles(zipModel)
    }

    public func close(): Unit {
        // Whole-cleanup mutual exclusion with getInputStream(): a concurrent
        // call either completes registration before close starts (its stream
        // is closed here) or is rejected by the in-lock isClose check.
        // Stream closes and the shared-handle close never acquire this mutex,
        // so holding it across the cleanup cannot deadlock. executorService
        // close stays OUTSIDE on purpose: async tasks acquire this mutex on
        // every read; waiting for them while holding the lock would deadlock.
        // isClose is set first, so a throw mid-cleanup would make every later
        // close() call return early and leak the shared handle for good:
        // close every stream even if one close() fails, remember the first
        // error, run the remaining cleanup unconditionally, and rethrow that
        // first error only after everything (executorService included)
        // has been shut down.
        var firstError: ?Exception = None
        synchronized(sharedRandomAccessFileLock) {
            if (isClose) {
                return
            }
            this.isClose = true
            for (i in 0..openInputStreams.size) {
                try {
                    openInputStreams[i].close()
                } catch (e: Exception) {
                    if (firstError.isNone()) {
                        firstError = e
                    }
                }
            }
            this.openInputStreams.clear()
            if (let Some(v) <- this.sharedRandomAccessFile) {
                try {
                    v.close()
                } catch (e: Exception) {
                    if (firstError.isNone()) {
                        firstError = e
                    }
                }
                this.sharedRandomAccessFile = None
            }
        }
        if (let Some(v) <- this.executorService) {
            try {
                v.close()
            } catch (e: Exception) {
                if (firstError.isNone()) {
                    firstError = e
                }
            }
        }
        if (let Some(e) <- firstError) {
            throw e
        }
    }

    public func isClosed(): Bool {
        return this.isClose
    }

    public func setPassword(password: ?Array<Rune>) {
        this.password = password
    }

    public func getBufferSize() {
        return bufferSize
    }

    public func setBufferSize(bufferSize: Int64) {
        if (bufferSize < InternalZipConstants.MIN_BUFF_SIZE) {
            throw IllegalArgumentException(
                "Buffer size cannot be less than ${InternalZipConstants.MIN_BUFF_SIZE} bytes")
        }
        this.bufferSize = bufferSize
    }

    private func readZipInfo() {
        if (!isNullzipModel) {
            return 
        }
        
        // 如果文件不存在，创建新的 ZipModel
        if (!exists(zipFile)) {
            createNewZipModel()
            return
        }
        
        // 文件大小校验由 HeaderReader.readAllHeaders 统一裁决:
        // 0 字节视为空 zip 返回空 ZipModel(与 zip4j 2.11.6+ 对齐), 小于 ENDHDR(22) 字节抛异常
        try (randomAccessFile = initializeRandomAccessFileForHeaderReading(zipFile)) {
            var headerReader = HeaderReader()
            this.zipModelOpt = headerReader.readAllHeaders(randomAccessFile, buildConfig())
            isNullzipModel = false
            zipModel.setZipFile(zipFile)
        } catch (e: ZipException) {
            throw e
        } catch (e: IOException | ZipIOException) {
            throw ZipException(e.message)
        }
    }

    private func createNewZipModel() {
        this.zipModelOpt = ZipModel()
        isNullzipModel = false
        zipModel.setZipFile(zipFile)
    }

    private func buildAsyncParameters(): AsyncTaskParameters {
        if (runInThread) {
            executorService = ExecutorService.new()
        }
        return AsyncTaskParameters(executorService, runInThread, progressMonitor)
    }

    private func verifyAllSplitFilesOfZipExists(allSplitFiles: ArrayList<Path>): Bool {
        for (i in 0..allSplitFiles.size where !exists(allSplitFiles[i])) {
            return false
        }
        return true
    }

    public func getProgressMonitor(): ProgressMonitor {
        return progressMonitor
    }

    public func isRunInThread(): Bool {
        return runInThread
    }

    public func setRunInThread(runInThread: Bool) {
        this.runInThread = runInThread
    }

    public func getFile() {
        return zipFile
    }

    public func getExecutorService(): ?ExecutorService {
        return executorService
    }

    public func toString(): String {
        return zipFile.toString()
    }

    private func buildConfig(): Zip4cjConfig {
        return Zip4cjConfig(bufferSize, useUtf8CharsetForPasswords)
    }

    public func isUseUtf8CharsetForPasswords(): Bool {
        return useUtf8CharsetForPasswords
    }

    public func setUseUtf8CharsetForPasswords(useUtf8CharsetForPasswords: Bool) {
        this.useUtf8CharsetForPasswords = useUtf8CharsetForPasswords
    }
}

