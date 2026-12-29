// Only dispose of a picker copy within this application's private cache.
import 'dart:io';

Future<void> releaseCapture(String path) async {
  if (!Platform.isAndroid && !Platform.isIOS) return;
  try {
    final file = File(path);
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.file) {
      return;
    }
    final root = await Directory.systemTemp.resolveSymbolicLinks();
    final actual = await file.resolveSymbolicLinks();
    if (actual.startsWith('$root/') && !actual.contains('/../')) {
      await file.delete();
    }
  } on FileSystemException {
    // Android/iOS may already have evicted this transient file.
  }
}
