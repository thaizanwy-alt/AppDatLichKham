import 'package:flutter/services.dart';

Future<Uint8List?> pickProof() => const MethodChannel(
  'healthcare/admin-proof',
).invokeMethod<Uint8List>('pick');
