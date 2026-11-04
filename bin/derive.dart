import 'dart:io';

import 'package:frameflow/derive/derive.dart';

Future<void> main(List<String> args) async {
  try {
    final config = CliConfig.parse(args);
    final code = await runDerive(config);
    exit(code);
  } on CliException catch (error) {
    final sink = error.exitCode == 0 ? stdout : stderr;
    sink.writeln(error.message);
    exit(error.exitCode);
  }
}
