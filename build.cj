// cjpm 构建脚本 (cjpm 约定自动执行项目根目录的 build.cj, --skip-script 可跳过,
// 无需在 cjpm.toml 中注册): 自动产出输出流 zlib FFI 桥接库
// (src/io/outputstream/native/), 免去手工执行 build.sh / build.bat。
// 桥接库为架构相关目标码, 按当前系统环境分派构建方式:
//   Linux (x86_64/aarch64): build.sh — gcc 编译, uname -m 决定目标架构;
//                           无 gcc 时回退已入库的架构标记产物 libzlib_ffi_<arch>.a
//   Windows (MinGW):        build.bat — gcc 编译, zlib 库文件取自同目录
//   macOS:                  暂跳过 (系统 C zlib 引擎暂不支持 macOS 本地构建)
import std.env.getCommandLine
import std.fs.{Path, exists}
import std.process.execute

func nativeDir(): Path {
    return Path(".${Path.Separator}src${Path.Separator}io${Path.Separator}outputstream${Path.Separator}native")
}

// 幂等: build.sh / build.bat 覆盖式产出 canonical libzlib_ffi.a 与架构标记副本,
// 多相位重复调用无副作用 (单次编译仅一个 C 文件, 耗时可忽略)。
@When[os == "Linux"]
func buildZlibFfi(): Int64 {
    let dir = nativeDir()
    if (!exists(dir.join("zlib_ffi.c")) || !exists(dir.join("build.sh"))) {
        return 0
    }
    return execute("bash", [dir.join("build.sh").toString()])
}

@When[os == "Windows"]
func buildZlibFfi(): Int64 {
    let dir = nativeDir()
    if (!exists(dir.join("zlib_ffi.c")) || !exists(dir.join("build.bat"))) {
        return 0
    }
    return execute("cmd", ["/c", dir.join("build.bat").toString()])
}

@When[os == "macOS"]
func buildZlibFfi(): Int64 {
    return 0 // TODO: macOS 本地构建待支持
}

main(): Int64 {
    // 覆盖 cjpm 全部构建相位, 保证测试二进制链接前桥接库已就绪
    match (getCommandLine()[1]) {
        case "pre-build" => buildZlibFfi()
        case "post-build" => buildZlibFfi()
        case "pre-test" => buildZlibFfi()
        case "post-test" => buildZlibFfi()
        case _ => 0
    }
}
