package zip4cj.util

// Slice-by-8 lookup tables for CRC-32 (reflected polynomial 0xEDB88320), stored
// flat: table j occupies CRC_TABLES[j * 256 .. j * 256 + 256]. Table 0 is the
// classic byte-wise table (identical values to the previous literal table); the
// derived tables follow the canonical slicing-by-8 construction
// t[k][i] = t[0][t[k-1][i] & 0xFF] ^ (t[k-1][i] >> 8).
let CRC_TABLES: Array<UInt32> = initCrcTables()

/* Raw copy of the tables: the hot loop does eight lookups per eight input
 * bytes, and the managed-array reads carried bounds checks on every one of
 * them. The copy is populated once at package init and never freed
 * (process lifetime); the values are identical to CRC_TABLES. */
@C
foreign func malloc(size: UIntNative): CPointer<UInt8>

let CRC_TABLES_RAW: CPointer<UInt32> = initCrcTablesRaw()

func initCrcTablesRaw(): CPointer<UInt32> {
    let p = unsafe { CPointer<UInt32>(malloc(UIntNative(2048) * 4)) }
    if (p.isNull()) {
        // Package-init allocation failure: fail fast with a clear error
        // instead of segfaulting on the first table write.
        throw Exception("CRC_TABLES_RAW: native table allocation failed")
    }
    for (i in 0..2048) {
        unsafe { p.write(i, CRC_TABLES[i]) }
    }
    return p
}

func initCrcTables(): Array<UInt32> {
    let t = Array<UInt32>(2048, repeat: 0)
    for (i in 0..256) {
        var c = UInt32(i)
        for (_ in 0..8) {
            c = if ((c & 1) != 0) { 0xEDB88320 ^ (c >> 1) } else { c >> 1 }
        }
        t[i] = c
    }
    for (j in 1..8) {
        for (i in 0..256) {
            let prev = t[(j - 1) * 256 + i]
            t[j * 256 + i] = t[Int64(prev & 0xFF)] ^ (prev >> 8)
        }
    }
    return t
}

/*
 * The class is RarCRC class
 * @since 0.37.2
 */
public class CRC32 {
    private var globalCrc: UInt32

    public init() {
        globalCrc = 0
    }

    static func crc32(value: UInt32, buf: Array<UInt8>): UInt32 {
        let len: Int64 = buf.size
        if (len <= 0) {
            // An empty chunk must keep the running CRC unchanged. The previous
            // code returned 0, which would have zeroed the accumulator.
            return value
        }
        var crc: UInt32 = value ^ 0xFFFFFFFF
        var pos: Int64 = 0
        var remaining: Int64 = len
        // Slicing-by-8 main loop: 8 table lookups and a few XORs per 8 input
        // bytes instead of 8 (shift + lookup + xor) rounds.
        unsafe {
            let tables = CRC_TABLES_RAW
            while (remaining >= 8) {
                var one: UInt32 = UInt32(buf[pos]) | (UInt32(buf[pos + 1]) << 8) |
                    (UInt32(buf[pos + 2]) << 16) | (UInt32(buf[pos + 3]) << 24)
                one = one ^ crc
                let p = pos + 4
                var acc: UInt32 = tables.read(7 * 256 + Int64(one & 0xFF))
                acc = acc ^ tables.read(6 * 256 + Int64((one >> 8) & 0xFF))
                acc = acc ^ tables.read(5 * 256 + Int64((one >> 16) & 0xFF))
                acc = acc ^ tables.read(4 * 256 + Int64(one >> 24))
                acc = acc ^ tables.read(3 * 256 + Int64(buf[p]))
                acc = acc ^ tables.read(2 * 256 + Int64(buf[p + 1]))
                acc = acc ^ tables.read(1 * 256 + Int64(buf[p + 2]))
                crc = acc ^ tables.read(Int64(buf[p + 3]))
                pos += 8
                remaining -= 8
            }
            while (remaining > 0) {
                crc = (crc >> 8) ^ tables.read(Int64((UInt8(crc & 0xFF) ^ buf[pos])))
                pos++
                remaining--
            }
        }
        return crc ^ 0xFFFFFFFF
    }

    public func update(buff: Array<Byte>) {
        globalCrc = crc32(globalCrc, buff)
    }

    public func reset() {
        this.globalCrc = 0
    }

    public func getValue(): Int64 {
        return Int64(this.globalCrc) & 4294967295
    }

    func getFinalCRC() {
        globalCrc
    }
}

public class CrcUtil {
    private static let BUF_SIZE: Int64 = 1 << 14 //16384
    private static let crc32 = CRC32()
    private static let buff = Array<Byte>(BUF_SIZE, repeat: 0)
    private init(){}
    public static func computeFileCrc(fileInfo: FileInfo, progressMonitor: ProgressMonitor): UInt32 {
        if (!exists(fileInfo.path) || !fileInfo.canRead()) {
            throw ZipException(
                "input file is null or does not exist or cannot read.  Cannot calculate CRC for the file")
        }
        crc32.reset()
        try (inputStream = File(fileInfo.path, OpenMode.Read)){
            var readLen = inputStream.read(buff)
            while (readLen != 0) {
                crc32.update(buff[0..readLen])
                progressMonitor.updateWorkCompleted(readLen)
                if (progressMonitor.isCancelAllTasks()) {
                    progressMonitor.setResult(ProgressMonitorResult.CANCELLED)
                    progressMonitor.setState(ProgressMonitorState.READY)
                    return 0
                }
                readLen = inputStream.read(buff)
            }
        }
        return crc32.getFinalCRC()
    }
}
