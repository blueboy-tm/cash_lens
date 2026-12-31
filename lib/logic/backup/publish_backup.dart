import 'dart:io';

/// Reserve the destination exclusively before copying a completed staging
/// snapshot. Unlike rename on POSIX, this cannot overwrite an existing
/// destination, including a file that appeared after the picker closed.
void publishNewBackupSync(String source, String destination) {
  final target = File(destination);
  target.createSync(exclusive: true);
  RandomAccessFile? input, output;
  try {
    input = File(source).openSync();
    output = target.openSync(mode: FileMode.writeOnly);
    while (true) {
      final chunk = input.readSync(64 * 1024);
      if (chunk.isEmpty) break;
      output.writeFromSync(chunk);
    }
    output.flushSync();
  } catch (_) {
    input?.closeSync();
    input = null;
    output?.closeSync();
    output = null;
    if (target.existsSync()) target.deleteSync();
    rethrow;
  } finally {
    input?.closeSync();
    output?.closeSync();
  }
}

Future<void> publishNewBackup(String source, String destination) async {
  final target = File(destination);
  await target.create(exclusive: true);
  try {
    await File(source).openRead().pipe(target.openWrite());
  } catch (_) {
    if (await target.exists()) await target.delete();
    rethrow;
  }
}
