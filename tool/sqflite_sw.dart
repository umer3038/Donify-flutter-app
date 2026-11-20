// Source for the sqflite web shared worker.
//
// Compiled to `web/sqflite_sw.js` with:
//   dart compile js tool/sqflite_sw.dart -o web/sqflite_sw.js
//
// `dart run sqflite_common_ffi_web:setup` normally does this for us, but the
// generator also edits pubspec.yaml and needs network access for sqlite3.wasm.
import 'package:sqflite_common_ffi_web/src/sw/shared_worker.dart';

void main(List<String> args) {
  mainSharedWorker(args);
}
