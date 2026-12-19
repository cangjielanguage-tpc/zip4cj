// Native zlib inflate FFI for all cangjie targets — straight bindings to the
// zlib exports, no C glue layer. Every target statically embeds zlib through
// libstdx.compress.zlibFFI.a shipped in its platform's cangjie stdx release
// (see the cjpm.toml link-options); no system libz is required at build or
// run time. Mirrors the deflate bindings in
// zip4cj.io.outputstream/native.cj; the z_stream layout is declared here in
// full so inflateInit2_'s version/stream_size validation passes with
// zlibVersion() — the version string reported by the very library we link
// against — and sizeOf<ZlibStream>().
//
// Two layout variants, mirroring stdx.compress.zlib's officially shipped
// ones (the @When split avoids hard-coding the per-target os string):
//   - LP64 (Linux gnu / ohos / macOS, 64-bit): uLong is 8 bytes,
//     sizeof == 112;
//   - Windows (LLP64) and 32-bit arm: uLong is 32 bits —
//     total_in/total_out/adler/reserved shrink to UInt32, sizeof == 88.
// The inflate pump only reads avail_in/avail_out (identical in both
// variants), so the engine code is layout-agnostic.
//
// malloc's return type is declared as CPointer<ZlibStream> (ABI-identical to
// void*), so no pointer conversion is needed at the call site. The stream
// must be zero-filled before inflateInit2_: zalloc/zfree == NULL makes zlib
// install its default zcalloc/zcfree allocators.
package zip4cj.io.inputstream

// zlib constants (zlib.h), self-declared so the inflate engine has no
// dependency on zlib4cj at all.
const Z_OK: Int32 = 0
const Z_STREAM_END: Int32 = 1
const Z_NEED_DICT: Int32 = 2
const Z_BUF_ERROR: Int32 = -5
const Z_DATA_ERROR: Int32 = -3
const Z_NO_FLUSH: Int32 = 0

// LP64 variant: Linux gnu / ohos / macOS 64-bit (uLong = 8 bytes, sizeof == 112).
@When[os != "Windows" && arch != "arm"]
@C
struct ZlibStream {
    var nextIn: CPointer<UInt8>   // z_const Bytef *next_in
    var availIn: UInt32           // uInt
    var totalIn: UInt64           // uLong
    var nextOut: CPointer<UInt8>  // Bytef *next_out
    var availOut: UInt32          // uInt
    var totalOut: UInt64          // uLong
    var msg: CPointer<UInt8>      // z_const char *
    var state: CPointer<UInt8>    // internal_state * (never dereferenced here)
    var zalloc: CFunc<(CPointer<UInt8>, UInt32, UInt32) -> CPointer<UInt8>>  // alloc_func
    var zfree: CFunc<(CPointer<UInt8>, CPointer<UInt8>) -> Unit>             // free_func
    var opaque: CPointer<UInt8>   // voidpf
    var dataType: Int32           // int
    var adler: UInt64             // uLong
    var reserved: UInt64          // uLong

    init(
        nextIn!: CPointer<UInt8>,
        availIn!: UInt32,
        totalIn!: UInt64,
        nextOut!: CPointer<UInt8>,
        availOut!: UInt32,
        totalOut!: UInt64,
        msg!: CPointer<UInt8>,
        state!: CPointer<UInt8>,
        zalloc!: CFunc<(CPointer<UInt8>, UInt32, UInt32) -> CPointer<UInt8>>,
        zfree!: CFunc<(CPointer<UInt8>, CPointer<UInt8>) -> Unit>,
        opaque!: CPointer<UInt8>,
        dataType!: Int32,
        adler!: UInt64,
        reserved!: UInt64
    ) {
        this.nextIn = nextIn
        this.availIn = availIn
        this.totalIn = totalIn
        this.nextOut = nextOut
        this.availOut = availOut
        this.totalOut = totalOut
        this.msg = msg
        this.state = state
        this.zalloc = zalloc
        this.zfree = zfree
        this.opaque = opaque
        this.dataType = dataType
        this.adler = adler
        this.reserved = reserved
    }
}

// Windows / 32-bit arm variant: uLong = 32 bits, sizeof == 88 — mirrors
// stdx.compress.zlib's officially shipped Windows layout.
@When[os == "Windows" || arch == "arm"]
@C
struct ZlibStream {
    var nextIn: CPointer<UInt8>   // z_const Bytef *next_in
    var availIn: UInt32           // uInt
    var totalIn: UInt32           // uLong (32-bit on Windows)
    var nextOut: CPointer<UInt8>  // Bytef *next_out
    var availOut: UInt32          // uInt
    var totalOut: UInt32          // uLong (32-bit on Windows)
    var msg: CPointer<UInt8>      // z_const char *
    var state: CPointer<UInt8>    // internal_state * (never dereferenced here)
    var zalloc: CFunc<(CPointer<UInt8>, UInt32, UInt32) -> CPointer<UInt8>>  // alloc_func
    var zfree: CFunc<(CPointer<UInt8>, CPointer<UInt8>) -> Unit>             // free_func
    var opaque: CPointer<UInt8>   // voidpf
    var dataType: Int32           // int
    var adler: UInt32             // uLong (32-bit on Windows)
    var reserved: UInt32          // uLong (32-bit on Windows)

    init(
        nextIn!: CPointer<UInt8>,
        availIn!: UInt32,
        totalIn!: UInt32,
        nextOut!: CPointer<UInt8>,
        availOut!: UInt32,
        totalOut!: UInt32,
        msg!: CPointer<UInt8>,
        state!: CPointer<UInt8>,
        zalloc!: CFunc<(CPointer<UInt8>, UInt32, UInt32) -> CPointer<UInt8>>,
        zfree!: CFunc<(CPointer<UInt8>, CPointer<UInt8>) -> Unit>,
        opaque!: CPointer<UInt8>,
        dataType!: Int32,
        adler!: UInt32,
        reserved!: UInt32
    ) {
        this.nextIn = nextIn
        this.availIn = availIn
        this.totalIn = totalIn
        this.nextOut = nextOut
        this.availOut = availOut
        this.totalOut = totalOut
        this.msg = msg
        this.state = state
        this.zalloc = zalloc
        this.zfree = zfree
        this.opaque = opaque
        this.dataType = dataType
        this.adler = adler
        this.reserved = reserved
    }
}

// libc — malloc/free/memset resolved from the C runtime at link time; the
// zlib bindings below resolve from the zlib code statically embedded into
// libzip4cj via libstdx.compress.zlibFFI.a from the platform's cangjie stdx
// release (see the cjpm.toml link-options — no system libz is needed at
// build or run time). One declaration set serves both layout variants
// (CPointer<ZlibStream> refers to the platform's variant); declared
// unconditionally like stdx.compress.zlib does — a foreign func declaration
// binds nothing until linked.
@FastNative
foreign func malloc(size: UIntNative): CPointer<ZlibStream>

@FastNative
foreign func memset(dest: CPointer<ZlibStream>, value: Int32, count: UIntNative): CPointer<ZlibStream>

@FastNative
foreign func free(ptr: CPointer<ZlibStream>): Unit

@FastNative
foreign func zlibVersion(): CPointer<UInt8>

@FastNative
foreign func inflateInit2_(strm: CPointer<ZlibStream>, windowBits: Int32,
    version: CPointer<UInt8>, streamSize: Int32): Int32

foreign func inflate(strm: CPointer<ZlibStream>, flushType: Int32): Int32

// Resyncs to the next flush point after corrupted data (zlib4cj parity).
foreign func inflateSync(strm: CPointer<ZlibStream>): Int32

@FastNative
foreign func inflateEnd(strm: CPointer<ZlibStream>): Int32
