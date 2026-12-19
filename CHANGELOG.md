## 1.0.10
- 依赖包zlib4cj的版本由v1.3.0更新为v1.3.1
- 输入流热路径性能优化：解密零拷贝、中央目录/LocalFileHeader 整块读+内存解析(16MiB 上限, 超限回退逐字段解析)、CRC32 slicing-by-8 查表、非分卷归档条目流共享只读句柄
- 修正中央目录 EncryptionMethod 映射(基线沿袭缺陷)：AES extra data record(0x9901)存在上报 AES，否则上报 ZIP_STANDARD
- 行为变更：ZipFile.close() 在清理失败时可能抛出异常；已关闭实例调用 getInputStream() 抛出 ZipException("zip file is closed")（此前关闭后仍可重新打开句柄）
- 归档修改操作(addFile/addFiles/addFolder/addStream/removeFile(s)/setComment/mergeSplitFiles)前使缓存的共享只读句柄失效，重写后 getInputStream() 读取新文件内容
- getInputStream() 打开条目流时周期性清理注册表中已关闭的流，避免大量 getInputStream()/close() 循环下内存线性增长；截断归档失败路径保证 splitInputStream 关闭(createZipInputStream 的 catch 纳入 ZipException)
- 修复 inflater pushback 回退切片：按最近一次原始读批长度截取
- 输出流 DEFLATE 引擎替换为系统 zlib（全平台统一：各目标链接其 cangjie stdx 发行包自带的 libstdx.compress.zlibFFI.a，zlib 静态编入产物，构建与运行时均零 libz 环境依赖；布局镜像 stdx.compress.zlib 官方变体——LP64 sizeof=112、Windows/32 位 arm uLong 为 32 位 sizeof=88；deflateReset 直连支撑跨条目引擎复用），压缩吞吐显著提升
- 输入流 INFLATE 引擎同步替换为系统 zlib（与输出流同一套直连模式与布局变体；inflateSync 直连保留损坏数据重同步语义；getRemaining 等价实现为 avail_in），解压吞吐显著提升
- 移除 zlib4cj 包依赖：全部 cangjie 目标统一走 native zlib 直连，zlib 常量按 zlib.h 官方值自声明，无 fallback 引擎
- ELF 目标(linux-gnu/linux-ohos)链接加固 -z relro -z now -z noexecstack

## 1.0.9
- 依赖包zlib4cj的版本更新为v1.3.0

## 1.0.8
- zip4cj编译版本升级到1.2.0
- 符号链接解压支持(含 Zip Slip 防护)
- 符号链接条目名修正
- 空文件视为空 zip（对齐 zip4j-v2.11.6）

## 1.0.7
- zip4cj编译版本升级到1.1.3
- 修复 文件句柄未关闭问题

## 1.0.6
- zip4cj编译版本升级到1.1.0

## 1.0.5
- zip4cj编译版本升级到1.0.0

## 1.0.4
- 升级zip4cj到0.60.5

## 1.0.3
- zip4cj编译版本升级到0.59.6

## 1.0.2
- zip4cj编译版本升级到0.58.3

## 1.0.1
- zip4cj编译版本升级到0.57.3
- 修改bug

## 1.0.0
- 三方库依赖加密库换标准库依赖
- 支持AES解密和加密
- 支持ZIP标准解密和加密
- 支持压缩和解压进度监控
- 支持子线程压缩和解压


## 0.0.2
- 三方库依赖加密库换标准库依赖
- 支持AES解密和加密
- 支持ZIP标准解密和加密
- 支持压缩和解压进度监控
- 支持子线程压缩和解压


## 0.0.1
- 功能支持扩展
- 文件夹级别解压和压缩
- 支持Zip64
- 支持zip文件中重命名
- 支持zip文件中删除文件
- 支持zip文件中添加文件
- 支持子线程解压和压缩
- 支持分包压缩和解压
