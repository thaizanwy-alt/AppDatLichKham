import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../models/patient_model.dart';
import '../services/api_service.dart';
import '../services/skin_photo.dart';
import 'api_error.dart';

const avatarMaxBytes = 2 * 1024 * 1024;
const _webAvatarPreLimit = 10 * 1024 * 1024;

abstract class AvatarPicker {
  Future<Uint8List?> choose();
}

class DeviceAvatarPicker implements AvatarPicker {
  @override
  Future<Uint8List?> choose() async {
    final picker = ImagePicker();
    XFile? file;
    // Recover only on an explicit avatar tap, never auto-upload after restart.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final lost = await picker.retrieveLostData();
      if (lost.exception != null) throw lost.exception!;
      if (lost.files?.isNotEmpty == true) file = lost.files!.first;
    }
    file ??= await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    if (kIsWeb) {
      if (await file.length() > _webAvatarPreLimit) {
        throw const FormatException('Ảnh tối đa 2 MB. Hãy chọn ảnh nhỏ hơn.');
      }
      return privatePixels(
        await file.readAsBytes(),
        maxDimension: 1024,
        maxBytes: avatarMaxBytes,
        tooLargeMessage: 'Ảnh tối đa 2 MB. Hãy chọn ảnh nhỏ hơn.',
      );
    }
    if (await file.length() > avatarMaxBytes)
      throw const FormatException('Ảnh tối đa 2 MB. Hãy chọn ảnh nhỏ hơn.');
    return file.readAsBytes();
  }
}

class PatientAvatar extends StatefulWidget {
  final String reference;
  const PatientAvatar({super.key, required this.reference});
  @override
  State<PatientAvatar> createState() => _PatientAvatarState();
}

class _PatientAvatarState extends State<PatientAvatar> {
  late Future<Uint8List?> _bytes;
  @override
  void initState() {
    super.initState();
    _load();
  }

  // Tải ảnh bằng phiên hiện tại và giữ ảnh thay thế khi tệp không còn truy cập được.
  void _load() {
    _bytes = widget.reference.isEmpty
        ? Future.value(null)
        : ApiService.getAvatar(widget.reference);
  }

  @override
  void didUpdateWidget(PatientAvatar old) {
    super.didUpdateWidget(old);
    if (old.reference != widget.reference) _load();
  }

  Widget _fallback() =>
      const Icon(Icons.person, size: 44, color: Colors.blueGrey);
  @override
  Widget build(BuildContext context) => Container(
    width: 88,
    height: 88,
    decoration: const BoxDecoration(
      color: Color(0xFFE4EFF8),
      shape: BoxShape.circle,
    ),
    child: ClipOval(
      child: FutureBuilder<Uint8List?>(
        future: _bytes,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null) return _fallback();
          return Image.memory(
            bytes,
            width: 88,
            height: 88,
            fit: BoxFit.cover,
            cacheWidth: 256,
            errorBuilder: (_, _, _) => _fallback(),
          );
        },
      ),
    ),
  );
}

class AvatarEditor extends StatefulWidget {
  final Patient patient;
  final ValueChanged<Patient> onSaved;
  final AvatarPicker? picker;
  final bool enabled;
  final ValueChanged<bool>? onBusyChanged;
  const AvatarEditor({
    super.key,
    required this.patient,
    required this.onSaved,
    this.picker,
    this.enabled = true,
    this.onBusyChanged,
  });
  @override
  State<AvatarEditor> createState() => _AvatarEditorState();
}

class _AvatarEditorState extends State<AvatarEditor> {
  bool _busy = false;
  Future<void> _choose() async {
    if (_busy || !widget.enabled) return;
    setState(() => _busy = true);
    widget.onBusyChanged?.call(true);
    try {
      final bytes = await (widget.picker ?? DeviceAvatarPicker()).choose();
      if (bytes == null || !mounted) return;
      if (bytes.isEmpty || bytes.length > avatarMaxBytes)
        throw const FormatException('Ảnh tối đa 2 MB và phải là ảnh hợp lệ.');
      final save = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Ảnh đại diện mới'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.memory(
                  bytes,
                  height: 220,
                  width: 240,
                  fit: BoxFit.contain,
                  cacheWidth: 512,
                  errorBuilder: (_, _, _) => const Text(
                    'Không đọc được ảnh. Hãy hủy và chọn ảnh khác.',
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'JPEG, PNG hoặc WebP, tối đa 2 MB. Chỉ lưu khi bạn xác nhận.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Lưu ảnh'),
            ),
          ],
        ),
      );
      if (save != true || !mounted) return;
      final updated = await ApiService.uploadAvatar(bytes);
      if (mounted) {
        widget.onSaved(updated);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Đã lưu ảnh đại diện.')));
      }
    } catch (e) {
      if (mounted) {
        final message = e is FormatException
            ? e.message
            : e is PlatformException
            ? 'Chưa mở được thư viện ảnh. Hãy kiểm tra quyền truy cập hoặc thử lại.'
            : apiErrorText(e);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        widget.onBusyChanged?.call(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Chọn ảnh đại diện',
    child: InkWell(
      key: const ValueKey('choose-avatar'),
      onTap: _busy || !widget.enabled ? null : _choose,
      borderRadius: BorderRadius.circular(48),
      child: Stack(
        children: [
          PatientAvatar(reference: widget.patient.avatar),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: const BoxDecoration(
                color: Colors.blue,
                shape: BoxShape.circle,
              ),
              child: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.camera_alt, size: 18, color: Colors.white),
            ),
          ),
        ],
      ),
    ),
  );
}
