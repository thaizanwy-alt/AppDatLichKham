import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../services/ai_api.dart';
import '../services/api_service.dart';
import 'api_error.dart';
import 'appointment_pdf_screen.dart';
import 'pdf_download.dart' show saveAiPdfBytes;

/// Used by booking and visit detail. Always re-fetches the authorized report.
class AiReportCard extends StatefulWidget {
  final int assessmentId;
  const AiReportCard({super.key, required this.assessmentId});
  @override
  State<AiReportCard> createState() => _AiReportCardState();
}

class _AiReportCardState extends State<AiReportCard> {
  Map<String, dynamic>? _report;
  String? _error;
  int _generation = 0;
  late int _epoch;
  @override
  void initState() {
    super.initState();
    _epoch = ApiService.auth.navigationEpoch;
    ApiService.auth.addListener(_session);
    _load();
  }

  bool get _allowed =>
      ApiService.auth.hasSession && _epoch == ApiService.auth.navigationEpoch;
  void _session() {
    if (!_allowed && mounted) {
      ++_generation;
      setState(() {
        _report = null;
        _error = 'Phiên đã thay đổi.';
      });
    }
  }

  @override
  void dispose() {
    ++_generation;
    ApiService.auth.removeListener(_session);
    super.dispose();
  }

  Future<void> _load() async {
    final g = ++_generation;
    try {
      final r = Map<String, dynamic>.from(
        await AiApi().get('assessments/${widget.assessmentId}'),
      );
      if (mounted && g == _generation && _allowed)
        setState(() {
          _report = r;
          _error = null;
        });
    } catch (e) {
      if (mounted && g == _generation && _allowed)
        setState(() => _error = apiErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Báo cáo AI #${widget.assessmentId} · chỉ đọc',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (_error != null)
              ApiErrorPanel(message: _error!, retry: _load)
            else if (r == null)
              const LinearProgressIndicator()
            else ...[
              Text('Trạng thái: ${r['status']}'),
              if (r['status'] == 'SUCCEEDED') ...[
                SelectableText(r['input']['text'] as String),
                if (r['input']['imageId'] != null)
                  AiPrivateImage(
                    key: ValueKey(r['input']['imageId']),
                    id: r['input']['imageId'],
                  ),
                SelectableText(aiOutputText(r['output'] as Map)),
                Text('${r['source']} · ${r['modelVersion']}'),
                TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AppointmentPdfScreen(
                        appointmentId: widget.assessmentId,
                        title: 'Báo cáo AI PDF',
                        protectedLoad: true,
                        load: AiApi().pdf,
                        save: saveAiPdfBytes,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.picture_as_pdf),
                  label: const Text('Xem báo cáo AI PDF'),
                ),
              ] else
                const Text(
                  'Chưa có kết quả. Không dùng để đính kèm lịch hoặc xuất PDF.',
                ),
            ],
          ],
        ),
      ),
    );
  }
}

String aiOutputText(Map r) => [
  r['summary'],
  ...(r['findings'] as List).map((s) => 'Ghi nhận: $s'),
  ...(r['missingInformation'] as List).map((s) => 'Cần bổ sung: $s'),
  ...(r['limitations'] as List).map((s) => 'Giới hạn: $s'),
  ...(r['labels'] as List).map(
    (s) =>
        '${s['label']}: ${s['score']} (${s['scoreKind']}, không phải xác suất mắc bệnh đã kiểm chứng)',
  ),
].join('\n');

class AiPrivateImage extends StatefulWidget {
  final String id;
  const AiPrivateImage({super.key, required this.id});
  @override
  State<AiPrivateImage> createState() => AiPrivateImageState();
}

class AiPrivateImageState extends State<AiPrivateImage> {
  Uint8List? _bytes;
  bool _error = false;
  late int _epoch;
  @override
  void initState() {
    super.initState();
    _epoch = ApiService.auth.navigationEpoch;
    ApiService.auth.addListener(_session);
    _load();
  }

  void _session() {
    if (mounted &&
        (!ApiService.auth.hasSession ||
            _epoch != ApiService.auth.navigationEpoch))
      setState(() => _bytes = null);
  }

  Future<void> _load() async {
    try {
      final b = await AiApi().image(widget.id);
      if (mounted &&
          _epoch == ApiService.auth.navigationEpoch &&
          ApiService.auth.hasSession)
        setState(() => _bytes = b);
    } catch (_) {
      if (mounted) setState(() => _error = true);
    }
  }

  @override
  void dispose() {
    ApiService.auth.removeListener(_session);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _bytes != null
      ? Image.memory(
          _bytes!,
          height: 160,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const Text('Không hiển thị được ảnh.'),
        )
      : Text(
          _error ? 'Không tải được ảnh riêng tư.' : 'Ảnh riêng tư đang tải…',
        );
}
