import 'dart:io';

import 'package:r2gui_ffi/r2gui_ffi.dart';

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('Usage: dart run example/inspect.dart <local file>');
    exitCode = 64;
    return;
  }
  try {
    final result = await Radare2.inspectFile(args.single);
    stdout
      ..writeln('radare2 ${Radare2.version}')
      ..writeln(result.information)
      ..writeln(result.disassembly);
  } on Radare2Exception catch (error) {
    stderr.writeln(error);
    exitCode = 1;
  }
}
