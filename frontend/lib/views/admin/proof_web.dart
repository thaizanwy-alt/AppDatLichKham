import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/services.dart' show PlatformException;
import 'package:web/web.dart' as web;

// Chrome and Edge fire cancel when the user dismisses the file dialog.
Future<Uint8List?> pickProof() async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = '.pdf,.jpg,.jpeg,.png'
    ..style.display = 'none';
  final choice = Completer<web.File?>();
  void finish(web.File? file) {
    if (!choice.isCompleted) choice.complete(file);
  }

  input.onchange = ((web.Event _) => finish(input.files?.item(0))).toJS;
  input.oncancel = ((web.Event _) => finish(null)).toJS;
  web.document.body!.appendChild(input);
  try {
    input.click();
    final file = await choice.future;
    if (file == null) return null;
    if (file.size <= 0 ||
        file.size > 5 * 1024 * 1024 ||
        !RegExp(
          r'\.(pdf|jpe?g|png)$',
          caseSensitive: false,
        ).hasMatch(file.name)) {
      throw PlatformException(code: 'invalid_proof');
    }
    return (await file.arrayBuffer().toDart).toDart.asUint8List();
  } finally {
    input.remove();
  }
}
