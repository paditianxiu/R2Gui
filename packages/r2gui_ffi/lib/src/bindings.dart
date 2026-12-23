import 'dart:ffi';

import 'package:ffi/ffi.dart';

// The native asset ID is derived from this library's package URI. Keep these
// declarations in sync with native/r2gui.h and the asset name in hook/build.dart.
@Native<Pointer<Utf8> Function()>(symbol: 'r2gui_version')
external Pointer<Utf8> version();

@Native<Pointer<Utf8> Function(Int32)>(symbol: 'r2gui_status_message')
external Pointer<Utf8> statusMessage(int status);

@Native<
  Int32 Function(
    Pointer<Utf8>,
    Pointer<Pointer<Utf8>>,
    Size,
    Pointer<Pointer<Utf8>>,
    Pointer<Size>,
    Pointer<Utf8>,
  )
>(symbol: 'r2gui_run_file_with_tmpdir')
external int runFile(
  Pointer<Utf8> path,
  Pointer<Pointer<Utf8>> commands,
  int count,
  Pointer<Pointer<Utf8>> outputs,
  Pointer<Size> failedCommand,
  Pointer<Utf8> temporaryDirectory,
);

@Native<Void Function(Pointer<Utf8>)>(symbol: 'r2gui_buffer_free')
external void bufferFree(Pointer<Utf8> buffer);
