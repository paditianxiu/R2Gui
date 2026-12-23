import 'dart:ffi';
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

// Keep this in sync with android/app/build.gradle.kts. Flutter may pass the
// newest installed NDK's compiler even when Gradle has pinned another NDK.
const _androidNdkVersion = '30.0.16248370';

Future<void> main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;

    final code = input.config.code;
    final target = code.targetOS;
    if (target != OS.linux && target != OS.android) return;
    if (!Platform.isLinux) {
      throw UnsupportedError(
        'Building the radare2 asset requires a Linux host',
      );
    }
    final abi = switch (code.targetArchitecture) {
      Architecture.arm64 => 'arm64-v8a',
      Architecture.x64 => 'x86_64',
      _ => throw UnsupportedError(
        'Unsupported ${target.name} architecture '
        '${code.targetArchitecture.name}. Use arm64 or x64.',
      ),
    };

    final source = input.packageRoot.resolve('native/');
    // Dart invalidates the hook result when any CMake or bridge input changes.
    for (final file in Directory.fromUri(source).listSync(recursive: true)) {
      if (file is File) output.dependencies.add(file.uri);
    }
    final archive = input.userDefines.path('radare2_archive');
    if (archive != null) output.dependencies.add(archive);
    final ghidraArchive = input.userDefines.path('r2ghidra_archive');
    if (ghidraArchive != null) output.dependencies.add(ghidraArchive);

    final buildDirectory = input.outputDirectory.resolve('cmake/');
    final configure = [
      '-S',
      source.toFilePath(),
      '-B',
      buildDirectory.toFilePath(),
      '-G',
      'Ninja',
      '-DBUILD_TESTING=OFF',
      '-DCMAKE_BUILD_TYPE=Release',
      '-DR2GUI_DOWNLOAD_DIR=${input.outputDirectoryShared.resolve('downloads/').toFilePath()}',
      '-DR2GUI_SOURCE_ARCHIVE=${archive?.toFilePath() ?? ''}',
      '-DR2GUI_GHIDRA_ARCHIVE=${ghidraArchive?.toFilePath() ?? ''}',
    ];
    if (target == OS.android) {
      final ndk = _resolveNdk(input);
      final toolchain = ndk.resolve('build/cmake/android.toolchain.cmake');
      output.dependencies.add(ndk.resolve('source.properties'));
      output.dependencies.add(toolchain);
      configure.addAll([
        '-DCMAKE_TOOLCHAIN_FILE=${toolchain.toFilePath()}',
        '-DANDROID_ABI=$abi',
        '-DANDROID_PLATFORM=android-${code.android.targetNdkApi}',
      ]);
    } else {
      final host = Abi.current();
      final architecture = code.targetArchitecture;
      if ((host, architecture) != (Abi.linuxX64, Architecture.x64) &&
          (host, architecture) != (Abi.linuxArm64, Architecture.arm64)) {
        throw UnsupportedError(
          'Linux native assets must be built on their target architecture',
        );
      }
    }

    await _cmake(configure);
    await _cmake(['--build', buildDirectory.toFilePath(), '--target', 'r2gui']);
    final library = buildDirectory.resolve('libr2gui.so');
    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: 'src/bindings.dart',
        linkMode: DynamicLoadingBundled(),
        file: library,
      ),
    );
  });
}

/// Resolve the pinned NDK next to Flutter's chosen compiler or via a hook setting.
Uri _resolveNdk(BuildInput input) {
  final explicit = input.userDefines.path('android_ndk');
  final compiler = input.config.code.cCompiler?.compiler;
  final candidates = <Directory>[];
  if (explicit != null) {
    candidates.add(Directory.fromUri(explicit));
  } else if (compiler != null) {
    // <sdk>/ndk/<rev>/toolchains/llvm/prebuilt/linux-x86_64/bin/clang
    var directory = File.fromUri(compiler).parent;
    for (var level = 0; level < 5; level++) {
      directory = directory.parent;
    }
    candidates.add(directory);
    candidates.add(Directory('${directory.parent.path}/$_androidNdkVersion'));
  }
  final revision = RegExp(
    '^Pkg\\.Revision\\s*=\\s*${RegExp.escape(_androidNdkVersion)}\\s*\$',
    multiLine: true,
  );
  for (final candidate in candidates) {
    final manifest = File.fromUri(candidate.uri.resolve('source.properties'));
    if (manifest.existsSync() &&
        revision.hasMatch(manifest.readAsStringSync())) {
      return candidate.uri;
    }
  }
  throw StateError(
    'Install NDK $_androidNdkVersion in the Android SDK or set '
    'hooks.user_defines.r2gui_ffi.android_ndk in pubspec.yaml.',
  );
}

Future<void> _cmake(List<String> arguments) async {
  final result = await Process.run('cmake', arguments);
  if (result.exitCode != 0) {
    throw StateError(
      'cmake ${arguments.join(' ')} exited ${result.exitCode}\n'
      '${result.stdout}${result.stderr}',
    );
  }
}
