/// Embedded radare2 commands and binary inspection for Linux and Android.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import 'src/binary_analysis.dart';
import 'src/bindings.dart' as native;

export 'src/binary_analysis.dart';

/// A failure reported by the embeddable C bridge.
final class Radare2Exception implements Exception {
  const Radare2Exception(this.status, this.message, {this.commandIndex});

  final int status;
  final String message;
  final int? commandIndex;

  @override
  String toString() {
    final index = commandIndex;
    return index == null
        ? '$message (radare2 status $status)'
        : '$message (radare2 status $status, command ${index + 1})';
  }
}

/// File information and the first 16 instructions at radare2's initial seek.
typedef BinaryInspection = ({String information, String disassembly});

/// Runs radare2 in process using the native asset bundled with this package.
abstract final class Radare2 {
  static bool get isSupported => Platform.isLinux || Platform.isAndroid;

  /// The version of the loaded radare2 library.
  static String get version {
    _checkPlatform();
    return native.version().toDartString();
  }

  /// Read file metadata and disassemble at the initial offset, off the UI isolate.
  static Future<BinaryInspection> inspectFile(String path) async {
    final output = await runFile(path, const ['i', 'pd 16']);
    return (information: output[0], disassembly: output[1]);
  }

  /// Read binary layout, discover functions and scan for printable strings.
  static Future<BinaryAnalysis> analyzeFile(String path) async {
    final results = await runFile(path, const [
      'e cfg.json.num=hex',
      'ij',
      'iSj',
      'iSSj',
      'iej',
      'iij',
      'iEj',
      'aa',
      'aflj',
      'izzj',
      'axlj',
      'ilj',
      'irj',
      'isj',
    ]);
    return Isolate.run(
      () => BinaryAnalysis.fromRadare2(
        infoJson: results[1],
        sectionsJson: results[2],
        segmentsJson: results[3],
        entriesJson: results[4],
        importsJson: results[5],
        exportsJson: results[6],
        functionsJson: results[8],
        stringsJson: results[9],
        referencesJson: results[10],
        librariesJson: results[11],
        relocationsJson: results[12],
        symbolsJson: results[13],
      ),
    );
  }

  /// Disassemble a function and decompile it with the bundled r2ghidra plugin.
  /// Without [address], analyze at the binary's initial seek position.
  static Future<BinaryCode> readCode(String path, {BigInt? address}) async =>
      (await _readCode(
        path,
        address: address,
        includeInstructions: false,
      )).text;

  /// Read code, individual instructions, and the function's control-flow graph.
  static Future<FunctionCode> readFunctionCode(
    String path, {
    BigInt? address,
  }) => _readCode(path, address: address, includeInstructions: true);

  static Future<FunctionCode> _readCode(
    String path, {
    required BigInt? address,
    required bool includeInstructions,
  }) async {
    if (address != null && (address.isNegative || address.bitLength > 64)) {
      throw ArgumentError.value(
        address,
        'address',
        'Expected a 64-bit address',
      );
    }
    // Only a typed numeric address is interpolated in the command batch.
    final results = await runFile(path, [
      if (address != null) 's 0x${address.toRadixString(16)}',
      'af',
      'pdf',
      'pdg',
      'pd 32',
      if (includeInstructions) ...[
        'e cfg.json.num=hex',
        'pdfj',
        'pdj 32',
        'agfj',
      ],
    ]);
    final first = address == null ? 0 : 1;
    final disassembly = results[first + 1].trimRight();
    final text = (
      disassembly: disassembly.trim().isEmpty
          ? results[first + 3].trimRight()
          : disassembly,
      decompilation: results[first + 2].trimRight(),
    );
    if (!includeInstructions) {
      return FunctionCode(text: text, instructions: const []);
    }
    return Isolate.run(
      () => FunctionCode.fromRadare2(
        text,
        functionJson: results[first + 5],
        previewJson: results[first + 6],
        graphJson: results[first + 7],
      ),
    );
  }

  /// Open [path] read-only and execute [commands] in order on a worker isolate.
  /// A batch shares seek and analysis state. Each call owns a fresh core.
  /// Pass only trusted commands. radare2 commands can change process state.
  static Future<List<String>> runFile(String path, List<String> commands) {
    _checkPlatform();
    _checkCString(path, 'path');
    final commandBatch = List<String>.of(commands, growable: false);
    for (final command in commandBatch) {
      _checkCString(command, 'commands');
    }
    final absolutePath = File(path).absolute.path;
    return Isolate.run(() => _runFile(absolutePath, commandBatch));
  }

  static List<String> _runFile(String path, List<String> commands) {
    return using((arena) {
      final count = commands.length;
      final arguments = arena<Pointer<Utf8>>(count == 0 ? 1 : count);
      final outputs = arena<Pointer<Utf8>>(count == 0 ? 1 : count);
      final failedCommand = arena<Size>();
      for (var i = 0; i < count; i++) {
        arguments[i] = commands[i].toNativeUtf8(allocator: arena);
      }
      final status = native.runFile(
        path.toNativeUtf8(allocator: arena),
        arguments,
        count,
        outputs,
        failedCommand,
        Directory.systemTemp.path.toNativeUtf8(allocator: arena),
      );
      if (status != 0) {
        final index = failedCommand.value;
        throw Radare2Exception(
          status,
          native.statusMessage(status).toDartString(),
          commandIndex: index >= 0 && index < count ? index : null,
        );
      }
      try {
        // Some commands include file-derived bytes. Preserve the rest of the
        // output if a byte sequence is invalid UTF-8.
        return List<String>.generate(count, (i) {
          final output = outputs[i];
          return utf8.decode(
            output.cast<Uint8>().asTypedList(output.length),
            allowMalformed: true,
          );
        }, growable: false);
      } finally {
        for (var i = 0; i < count; i++) {
          native.bufferFree(outputs[i]);
        }
      }
    });
  }

  static void _checkCString(String value, String name) {
    if (value.isEmpty || value.contains('\u0000')) {
      throw ArgumentError.value(
        value,
        name,
        'Expected nonempty text without NUL',
      );
    }
  }

  static void _checkPlatform() {
    if (!isSupported) {
      throw UnsupportedError('R2Gui FFI supports Linux and Android');
    }
  }
}
