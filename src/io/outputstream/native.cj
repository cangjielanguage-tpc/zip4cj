// Native zlib deflate FFI for the Linux x86_64/aarch64 builds. The CJ_* glue is
// compiled from native/zlib_ffi.c into libzlib_ffi.a (see native/build.sh,
// uname -m decides the target architecture) and linked into libzip4cj.so via
// the cjpm.toml link-option; zlib itself is resolved from the system libz at
// link time (-l:libz.so.1), so no bundled copy ships with the repository.
//
// The ZlibStream layout mirrors zlib.h's z_stream (LP64 platforms — x86_64 and
// aarch64 alike: uLong is 8 bytes). Non-LP64 targets are excluded by the @When
// guards — they use the cangjie-engine fallback in
// deflater_output_stream_fallback.cj.
package zip4cj.io.outputstream

@When[os == "Linux" && (arch == "x86_64" || arch == "aarch64")]
@C
struct ZlibStream {
    var nextIn: CPointer<UInt8>
    var availIn: UInt32
    var totalIn: UInt64
    var nextOut: CPointer<UInt8>
    var availOut: UInt32
    var totalOut: UInt64
    init(
        nextIn!: CPointer<UInt8>,
        availIn!: UInt32,
        totalIn!: UInt64,
        nextOut!: CPointer<UInt8>,
        availOut!: UInt32,
        totalOut!: UInt64
    ) {
        this.nextIn = nextIn
        this.availIn = availIn
        this.totalIn = totalIn
        this.nextOut = nextOut
        this.availOut = availOut
        this.totalOut = totalOut
    }
}

@When[os == "Linux" && (arch == "x86_64" || arch == "aarch64")]
@FastNative
foreign func CJ_CreateZlibStream(): CPointer<ZlibStream>

@When[os == "Linux" && (arch == "x86_64" || arch == "aarch64")]
@FastNative
foreign func CJ_SetInput(nextIn: CPointer<UInt8>, availIn: UInt32, zlibStream: CPointer<ZlibStream>): Unit

@When[os == "Linux" && (arch == "x86_64" || arch == "aarch64")]
@FastNative
foreign func CJ_SetOutput(nextOut: CPointer<UInt8>, availOut: UInt32, zlibStream: CPointer<ZlibStream>): Unit

@When[os == "Linux" && (arch == "x86_64" || arch == "aarch64")]
@FastNative
foreign func CJ_FreeZlibStream(zlibStream: CPointer<ZlibStream>): Unit

@When[os == "Linux" && (arch == "x86_64" || arch == "aarch64")]
@FastNative
foreign func CJ_ZlibStreamEncodeInit(level: Int32, winBits: Int32, memLevel: Int32, strategy: Int32,
    zlibStream: CPointer<ZlibStream>): Int32

@When[os == "Linux" && (arch == "x86_64" || arch == "aarch64")]
foreign func CJ_ZlibStreamEncode(zlibStream: CPointer<ZlibStream>, flushType: Int32): Int32

// stdx.compress.zlib's glue lacks this one; it is what makes the cross-entry
// engine reuse (deflateReset) possible.
@When[os == "Linux" && (arch == "x86_64" || arch == "aarch64")]
@FastNative
foreign func CJ_ZlibStreamReset(zlibStream: CPointer<ZlibStream>): Int32

@When[os == "Linux" && (arch == "x86_64" || arch == "aarch64")]
@FastNative
foreign func CJ_ZlibStreamEncodeFini(zlibStream: CPointer<ZlibStream>): Int32
