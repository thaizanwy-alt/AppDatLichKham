import 'dart:ui' show ViewFocusEvent;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../widgets/clinic_text_field.dart';

// Explicit opt-in in the test APK only. Release builds have no entry point.
const imeDiagnosticsEnabled =
    kDebugMode && bool.fromEnvironment('IME_DIAGNOSTICS');

class ImeDiagnosticsButton extends StatelessWidget {
  const ImeDiagnosticsButton({super.key});

  @override
  Widget build(BuildContext context) => !imeDiagnosticsEnabled
      ? const SizedBox.shrink()
      : IconButton(
          tooltip: 'Thử bộ gõ (debug)',
          icon: const Icon(Icons.keyboard_alt_outlined),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const ImeDiagnosticsScreen(),
            ),
          ),
        );
}

class ImeDiagnosticsScreen extends StatefulWidget {
  const ImeDiagnosticsScreen({super.key});

  @override
  State<ImeDiagnosticsScreen> createState() => _ImeDiagnosticsScreenState();
}

class _ImeDiagnosticsScreenState extends State<ImeDiagnosticsScreen>
    with WidgetsBindingObserver {
  // Lifetime is the route, including keyboard/view-inset and parent rebuilds.
  final _controllers = List.generate(3, (_) => TextEditingController());
  final _focus = List.generate(3, (_) => FocusNode());
  final _events = ValueNotifier<List<String>>([]);
  int _sequence = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    for (var i = 0; i < _controllers.length; i++) {
      final index = i;
      _controllers[i].addListener(() {
        final v = _controllers[index].value;
        // Metadata only, kept in this route's memory. Never record text,
        // credentials, patient values, or a platform input-channel payload.
        _record(
          '${index + 1}: length=${v.text.length} '
          'selection=${v.selection.baseOffset}:${v.selection.extentOffset} '
          'composing=${v.composing.start}:${v.composing.end}',
        );
      });
      _focus[i].addListener(
        () => _record('${index + 1}: focus=${_focus[index].hasFocus}'),
      );
    }
  }

  void _record(String metadata) {
    if (!mounted) return;
    _events.value = [
      ..._events.value,
      '${++_sequence} $metadata',
    ].reversed.take(12).toList().reversed.toList();
  }

  @override
  void didChangeMetrics() {
    _record('view metrics changed');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _record('lifecycle=${state.name}');
  }

  @override
  void didChangeViewFocus(ViewFocusEvent event) {
    _record('window focus=${event.state.name}');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final node in _focus) {
      node.dispose();
    }
    for (final controller in _controllers) {
      controller.dispose();
    }
    _events.dispose();
    super.dispose();
  }

  InputDecoration _label(String label) =>
      InputDecoration(labelText: label, border: const OutlineInputBorder());

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Thử bộ gõ (debug)')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Chỉ gõ câu tổng hợp, không nhập mật khẩu hoặc dữ liệu thật. '
            'Thử cùng một câu, cùng bộ gõ ở cả ba ô; sửa giữa câu, xóa và đổi bàn phím. '
            'Không lưu hoặc gửi nội dung lên server.',
          ),
          const SizedBox(height: 16),
          // Control: standard TextField, default input configuration, no
          // Form, validator, formatter, listener writing text, or autofocus.
          TextField(
            key: const ValueKey('ime-plain'),
            controller: _controllers[0],
            focusNode: _focus[0],
            decoration: _label('1. TextField mặc định'),
          ),
          const SizedBox(height: 16),
          // B/C differ only in autocorrect, isolating the candidate change.
          ClinicTextField(
            key: const ValueKey('ime-previous'),
            controller: _controllers[1],
            focusNode: _focus[1],
            keyboardType: TextInputType.name,
            textCapitalization: TextCapitalization.words,
            maxLength: 100,
            autocorrect: true,
            decoration: _label('2. Ô tên cấu hình cũ'),
          ),
          const SizedBox(height: 16),
          ClinicTextField(
            key: const ValueKey('ime-candidate'),
            controller: _controllers[2],
            focusNode: _focus[2],
            keyboardType: TextInputType.name,
            textCapitalization: TextCapitalization.words,
            maxLength: 100,
            decoration: _label('3. Ô tên bản thử mới'),
          ),
          const SizedBox(height: 16),
          const Text(
            'Thông số tạm thời: chỉ độ dài, con trỏ, composing và focus. '
            'Không ghi log file; đóng màn này sẽ xóa nội dung thử.',
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder<List<String>>(
            valueListenable: _events,
            builder: (_, events, _) => Text(
              events.join('\n'),
              key: const ValueKey('ime-metadata'),
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    ),
  );
}
