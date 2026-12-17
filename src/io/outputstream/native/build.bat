@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"

REM 构建 zip4cj 输出流 zlib FFI 桥接库 (Windows/MinGW, 对应 Linux 侧的 build.sh)。
REM 仅依赖 MinGW-w64 工具链 (gcc/ar); 不需要 zlib.h —— zlib_ffi.c 自带 z_stream
REM 布局声明, 与 build.sh 的自包含策略一致。
REM zlib 库文件 (libz.a / libz.dll.a / zlib1.dll) 不参与本编译, 只在最终链接测试
REM 可执行文件时使用: msys2 环境自动从 %MINGW_PREFIX% 拷入本目录, 供
REM epub4cj/build.cj 的 stageZipNativeLibs 与 cjpm.toml 的 link-option 使用;
REM 非 msys2 环境请手动将上述文件放入本目录。

where gcc >nul 2>nul || (echo [ERROR] gcc not found in PATH, MinGW-w64 required & exit /b 1)

gcc -O2 -c zlib_ffi.c -o zlib_ffi.o || exit /b 1
if exist libzlib_ffi.a del libzlib_ffi.a
ar rcs libzlib_ffi.a zlib_ffi.o || exit /b 1

if defined MINGW_PREFIX (
  for %%F in (libz.a libz.dll.a) do if exist "%MINGW_PREFIX%\lib\%%F" copy /y "%MINGW_PREFIX%\lib\%%F" . >nul
  for %%F in (zlib1.dll zlib.dll) do if exist "%MINGW_PREFIX%\bin\%%F" copy /y "%MINGW_PREFIX%\bin\%%F" . >nul
)

echo built libzlib_ffi.a
endlocal
