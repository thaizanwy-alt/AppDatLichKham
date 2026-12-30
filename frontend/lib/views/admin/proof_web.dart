import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/services.dart' show PlatformException;
import 'package:web/web.dart' as web;

const _allowedMimes = {
  'application/pdf',
  'image/jpeg',
  'image/png',
  'image/webp',
};

// Chrome and Edge fire cancel when the user dismisses the file dialog;
// older mobile Safari relies on focus returning to the window.
Future<Uint8List?> pickProof() async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept =
        '.pdf,.jpg,.jpeg,.png,.webp,application/pdf,image/jpeg,image/png,image/webp'
    ..style.display = 'none';
  final choice = Completer<web.File?>();
  Timer? focusTimer;
  void finish(web.File? file) {
    focusTimer?.cancel();
    if (!choice.isCompleted) choice.complete(file);
  }

  late final JSFunction onWindowFocus;
  onWindowFocus = ((web.Event _) {
    focusTimer?.cancel();
    focusTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!choice.isCompleted && (input.files?.length ?? 0) == 0) {
        finish(null);
      }
    });
  }).toJS;

  input.onchange = ((web.Event _) => finish(input.files?.item(0))).toJS;
  input.oncancel = ((web.Event _) => finish(null)).toJS;
  web.window.addEventListener('focus', onWindowFocus);
  web.document.body!.appendChild(input);
  try {
    input.click();
    final file = await choice.future;
    if (file == null) return null;
    final hasAllowedExt = RegExp(
      r'\.(pdf|jpe?g|png|webp)$',
      caseSensitive: false,
    ).hasMatch(file.name);
    final hasAllowedMime = _allowedMimes.contains(file.type.toLowerCase());
    if (file.size <= 0 ||
        file.size > 5 * 1024 * 1024 ||
        (!hasAllowedExt && !hasAllowedMime)) {
      throw PlatformException(code: 'invalid_proof');
    }
    return (await file.arrayBuffer().toDart).toDart.asUint8List();
  } finally {
    focusTimer?.cancel();
    web.window.removeEventListener('focus', onWindowFocus);
    input.remove();
  }
}
