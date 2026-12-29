import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'private_pdf_native.dart'
    if (dart.library.js_interop) 'private_pdf_web.dart';
import '../services/api_service.dart';
import 'pdf_download.dart' show savePdfBytes, saveResultPdfBytes;
import 'api_error.dart';

class AppointmentPdfScreen extends StatefulWidget {
  final int appointmentId;
  final bool result;
  final bool protectedLoad;
  final String? title;
  final Future<Uint8List> Function(int)? load;
  final Future<void> Function(int, Uint8List)? save;
  final Widget Function(Uint8List)? render;
  const AppointmentPdfScreen({
    super.key,
    required this.appointmentId,
    this.result = false,
    this.protectedLoad = false,
    this.title,
    this.load,
    this.save,
    this.render,
  });
  @override
  State<AppointmentPdfScreen> createState() => _AppointmentPdfScreenState();
}

class _AppointmentPdfScreenState extends State<AppointmentPdfScreen> {
  Uint8List? _bytes;
  String? _error, _saveError;
  bool _loading = true, _saving = false;
  int _request = 0;
  int? _epoch;
  bool get _allowed =>
      (widget.load != null && !widget.protectedLoad) ||
      (ApiService.auth.hasSession && _epoch == ApiService.auth.navigationEpoch);
  @override
  void initState() {
    super.initState();
    if (widget.load == null || widget.protectedLoad) {
      _epoch = ApiService.auth.navigationEpoch;
      ApiService.auth.addListener(_sessionChanged);
    }
    _load();
  }

  void _sessionChanged() {
    if (!_allowed && mounted) {
      ++_request;
      setState(() {
        _bytes = null;
        _loading = false;
        _error = 'Phiên đã thay đổi. Vui lòng đăng nhập lại.';
      });
    }
  }

  @override
  void dispose() {
    ++_request;
    if (widget.load == null || widget.protectedLoad)
      ApiService.auth.removeListener(_sessionChanged);
    super.dispose();
  }

  // Tải đúng phiếu theo loại và phiên bản trong phạm vi phiên đang hoạt động.
  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _bytes = null;
      _error = null;
    });
    try {
      final bytes =
          await (widget.load ??
              (widget.result
                  ? ApiService.downloadResultPdf
                  : ApiService.downloadPdf))(widget.appointmentId);
      if (mounted && request == _request && _allowed)
        setState(() => _bytes = bytes);
    } catch (e) {
      if (mounted && request == _request)
        setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final bytes = _bytes;
    if (_saving || bytes == null || !_allowed) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await (widget.save ??
          (widget.result ? saveResultPdfBytes : savePdfBytes))(
        widget.appointmentId,
        bytes,
      );
      // A cancelled native save dialog leaves this viewer and bytes intact.
    } catch (_) {
      if (mounted)
        setState(() => _saveError = 'Chưa lưu được PDF. Bạn có thể thử lại.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.title ??
            (widget.result ? 'Phiếu kết quả khám' : 'Phiếu hẹn PDF'),
        maxLines: 2,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
    ),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  kIsWeb
                      ? 'Dùng chuột để cuộn và thanh công cụ để phóng to'
                      : 'Kéo để cuộn, chụm hai ngón để phóng to',
                ),
                FilledButton.icon(
                  onPressed: _bytes == null || _saving || !_allowed
                      ? null
                      : _save,
                  icon: const Icon(Icons.save_alt),
                  label: Text(
                    _saving ? 'Đang mở nơi lưu…' : 'Lưu PDF vào thiết bị',
                  ),
                ),
              ],
            ),
          ),
          if (_saveError != null) Text(_saveError!),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? ApiErrorPanel(
                    message: _error!,
                    retry: _allowed ? _load : () async {},
                  )
                : _bytes == null
                ? const Center(child: Text('Không có tài liệu.'))
                : widget.render?.call(_bytes!) ??
                      PlatformPdf(
                        key: ObjectKey(_bytes),
                        bytes: _bytes!,
                        reload: _load,
                      ),
          ),
        ],
      ),
    ),
  );
}
