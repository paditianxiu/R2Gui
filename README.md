# R2Gui

R2Gui 在 Flutter 内嵌入 radare2，界面使用 Material 3 Expressive。用「打开文件」选择本机文件后，「结构」显示入口点、节区、段、导入和导出。「函数」和「字符串」支持搜索。函数页可切换反汇编、r2ghidra 的 C 伪代码和控制流图。Linux 上右键函数、Android 上长按函数，或单击字符串，可在 Material 3 Expressive 底部面板中查看交叉引用并跳转到来源函数。

Android 文件选择器返回 `content://` URI 时，应用会流式创建私有临时副本，供后续函数分析使用。打开另一个文件或退出分析界面时，已排队的分析完成后会删除该副本。
<p align="center">
  <img src="./images/asm.png" width="30%" />
  <img src="./images/c.png" width="30%" />
  <img src="./images/flow.png" width="30%" />
</p>

## 构建配置

| 选项 | 配置 |
| --- | --- |
| unified | radare2 的 PIC 静态对象与 C Bridge 链接成一个 `libr2gui.so`，每个目标 ABI 一份 |
| Android both | `arm64-v8a` 和 `x86_64`，最低 API 24，NDK `30.0.16248370`（r30） |
| Arch Linux | 本机构建。Arch Linux 使用 `x86_64`，CMake 也支持在 AArch64 Linux 主机上本机构建 |
| stable | 锁定 radare2 `6.2.6` 官方发布归档及 SHA-256。版本与摘要保存在 [`Radare2Release.cmake`](packages/r2gui_ffi/native/cmake/Radare2Release.cmake) |
| r2ghidra | 锁定兼容的 `6.2.6` 官方归档，内嵌 x86、ARM、AArch64 和 Dalvik 的 Sleigh 资源。WebAssembly 可查看反汇编和流程图。版本与摘要见 [`R2GhidraRelease.cmake`](packages/r2gui_ffi/native/cmake/R2GhidraRelease.cmake) |

构建从 radare2 的 unified Meson target 生成共享库，保留 ELF、PE、Apple、Dalvik、WebAssembly、ARM 和 x86 插件组，关闭 CLI、动态插件、调试器、GProbe 串口驱动、网络与 Web UI，并将系统调用和部分格式数据库嵌入共享库。Android 链接使用 16 KiB ELF 段对齐。应用通过 Dart 原生资产 build hook 调用相同的 CMake 入口，Flutter 将对应 ABI 的共享库随应用打包。

## 从零安装工具

在 Arch Linux 或 CachyOS 上，安装编译和 Flutter Linux 桌面所需的系统包。项目使用 Flutter 3.50.3 / Dart 3.14.3。

```bash
sudo pacman -S --needed base-devel clang cmake git gtk3 meson ninja python zlib
flutter doctor -v
flutter pub get
```

Linux IDE 点击 Run 时也会编译 radare2。如果 build hook 报找不到 Meson，请确认
`meson --version` 能运行。CMake 会在 IDE 的 `PATH` 和 `~/.local/bin` 中查找 Meson。

Android 构建需在 Linux x86-64 主机上准备 Android Studio 或 Android SDK 命令行工具。以下使用 Android Studio 默认 SDK 路径和它自带的 JDK。

```bash
export ANDROID_HOME="$HOME/Android/Sdk"
export JAVA_HOME=/opt/android-studio/jbr
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$JAVA_HOME/bin:$PATH"
sdkmanager 'platform-tools' 'platforms;android-36' 'build-tools;36.0.0' 'ndk;30.0.16248370'
flutter config --android-sdk "$ANDROID_HOME"
flutter config --jdk-dir "$JAVA_HOME"
flutter doctor --android-licenses
```

## 构建和运行

```bash
# 独立编译 C Bridge 和 radare2，Linux 会同时运行 CTest。
./tool/build-native.sh linux
./tool/build-native.sh android

# Linux Flutter 应用。
flutter run -d linux
flutter build linux --release
flutter test

# 同时包含两个 Android ABI 的 release APK 或 App Bundle。
./tool/build-android.sh apk --release
./tool/build-android.sh appbundle --release

# 在已连接的 Android 设备或模拟器上调试。
flutter devices
flutter run -d <设备ID>
```

独立编译的库位于 `build/r2gui-native/linux/libr2gui.so` 与 `build/r2gui-native/android-<ABI>/libr2gui.so`。如需直接使用 CMake，例如交叉编译 ARM64：

```bash
cmake -S packages/r2gui_ffi/native -B build/native-arm64 -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="$ANDROID_HOME/ndk/30.0.16248370/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-24 -DBUILD_TESTING=OFF
cmake --build build/native-arm64 --target r2gui
cmake --install build/native-arm64 --prefix "$PWD/build/native-arm64-install"
```

Linux 应用发布目录为 `build/linux/<架构>/release/bundle/`。Android 产物位于 `build/app/outputs/`，项目沿用 Flutter 模板的调试签名用于本地 release APK 安装验证。可以用以下命令检查 APK 是否包含两份库：

```bash
unzip -l build/app/outputs/flutter-apk/app-release.apk | grep -E 'lib/(arm64-v8a|x86_64)/libr2gui\.so'
```

Linux 可直接运行 bundle 内的 `r2gui`。如需从桌面应用菜单启动，将该可执行文件的软链接放到桌面会话的 `PATH` 中，并将 bundle 内 `share/applications/` 和 `share/icons/` 的内容复制到 `${XDG_DATA_HOME:-$HOME/.local/share}` 下的对应目录。

### 分发 Linux x86-64 版本

从全新的源码目录在通用 x86-64 环境中构建发行包。例如，在 Ubuntu 24.04 x86-64 或使用标准软件包的 Arch Linux x86-64 中安装 Flutter 和构建依赖。在 Ubuntu 24.04 上运行：

```bash
sudo apt install binutils clang cmake g++ git libgtk-3-dev liblzma-dev meson ninja-build pkg-config python3 unzip xz-utils zip zlib1g-dev
./tool/build-linux.sh
```

将 `build/R2Gui-linux-x86_64.tar.gz` 发给用户。解压完整目录后运行 `./bundle/r2gui`，目标机需要 GTK 3 和与包中 ELF 兼容的 glibc。脚本会打印最高引用的 glibc 版本。

CachyOS 的 `x86-64-v4` 工具链可通过 glibc 的 `Scrt1.o` 把该 ISA 要求写入主程序。目标 CPU 无法满足时，Linux 动态加载器会报 `CPU ISA level is lower than required`。检查已有的 bundle：

```bash
./tool/build-linux.sh --check build/linux/x64/release/bundle
```

首次 native 构建从 GitHub Releases 下载 `radare2-6.2.6.tar.xz` 和 `r2ghidra-6.2.6.tar.xz`。离线构建可指定本地官方归档，构建仍会校验两份归档的 SHA-256。

```bash
R2GUI_SOURCE_ARCHIVE=/绝对路径/radare2-6.2.6.tar.xz \
R2GUI_GHIDRA_ARCHIVE=/绝对路径/r2ghidra-6.2.6.tar.xz \
./tool/build-native.sh linux
```

Flutter 构建可以在根 `pubspec.yaml` 中用以下配置指定同一归档。可选的 `android_ndk` 指定 Flutter build hook 的 NDK 路径。Gradle 仍按 Android SDK 中固定的 NDK 版本解析工具链。完全离线运行 Flutter 构建还需要现有 Dart、SDK 和 Gradle 依赖缓存。

```yaml
hooks:
  user_defines:
    r2gui_ffi:
      radare2_archive: /绝对路径/radare2-6.2.6.tar.xz
      r2ghidra_archive: /绝对路径/r2ghidra-6.2.6.tar.xz
      android_ndk: /绝对路径/Android/Sdk/ndk/30.0.16248370
```

## C 和 Dart API

[`r2gui.h`](packages/r2gui_ffi/native/r2gui.h) 定义 C ABI、返回状态和字符串所有权。`r2gui_run_file()` 通过同一个 `RCore` 顺序执行一批命令，调用方用 `r2gui_buffer_free()` 释放每个输出。`r2gui_run_file_with_tmpdir()` 可指定应用可写的临时目录，供 r2ghidra 读取随库打包的 Sleigh 资源。`Radare2.runFile()` 可执行应用自身提供的受信命令序列，`Radare2.analyzeFile()` 返回结构化的文件信息、函数和字符串。`Radare2.readCode()` 按地址返回反汇编和 r2ghidra `pdg` 的 C 伪代码。`Radare2.readFunctionCode()` 同时提供结构化指令和控制流图。`Radare2.inspectFile()` 提供简短的文件预览。

```dart
import 'package:r2gui_ffi/r2gui_ffi.dart';

Future<void> inspect(String path) async {
  final inspection = await Radare2.inspectFile(path);
  print('radare2 ${Radare2.version}');
  print(inspection.information);
  print(inspection.disassembly);
}
```

可在 Arch Linux 上运行独立 Dart 示例：

```bash
cd packages/r2gui_ffi
dart pub get
dart run example/inspect.dart /usr/bin/ls
```
