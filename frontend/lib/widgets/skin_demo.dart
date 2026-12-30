import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/api_client.dart';

const skinDemoEnabled = bool.fromEnvironment('MEDAI_SKIN_DEMO');
const _teal = Color(0xff00665f);
const _ink = Color(0xff153a3c);

class SkinResult {
  final double tinea;
  final double psoriasis;
  final bool consistent;
  final String? ref;
  const SkinResult(this.tinea, this.psoriasis, this.consistent, this.ref);
  static SkinResult? parse(dynamic data, {bool preview = false}) {
    if (data is! Map ||
        data['researchOnly'] != true ||
        data['version'] != 'finetune-v3-best-epoch3' ||
        data['consistent'] is! bool) {
      return null;
    }
    final values = data['scores'];
    if (values is! List ||
        values.length != 2 ||
        !values.every((v) => v is num && v.isFinite && v >= 0 && v <= 1)) {
      return null;
    }
    final a = (values.first as num).toDouble();
    final b = (values.last as num).toDouble();
    if ((a + b - 1).abs() > 1e-5) return null;
    if (preview &&
        (data['ref'] is! String || (data['ref'] as String).length != 36)) {
      return null;
    }
    return SkinResult(
      a,
      b,
      data['consistent'] as bool,
      preview ? data['ref'] as String : null,
    );
  }
}

class SkinReview extends StatelessWidget {
  const SkinReview(
    this.result, {
    super.key,
    this.onShare,
    this.shared = false,
    this.editable = false,
  });
  final SkinResult result;
  final ValueChanged<bool>? onShare;
  final bool shared;
  final bool editable;
  @override
  Widget build(BuildContext context) {
    Widget score(String label, double value) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(color: _ink)),
          ),
          Text(
            value.toStringAsFixed(3).replaceFirst('.', ','),
            style: const TextStyle(fontWeight: FontWeight.bold, color: _ink),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        const Text(
          'So sánh ảnh · V3 nghiên cứu',
          style: TextStyle(
            fontSize: 16,
            color: _ink,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Chưa đủ cơ sở để xác định bệnh.',
          style: TextStyle(
            color: Color(0xff8a4000),
            fontWeight: FontWeight.bold,
          ),
        ),
        if (!result.consistent)
          const Text(
            bool.fromEnvironment('MEDAI_CHAT_55')
                ? 'Kết quả đổi nhóm khi lật ngang hoặc xoay ảnh. Không thể phân biệt ổn định.'
                : 'Khi lật ngang ảnh, mô hình đổi nhóm có điểm cao hơn.',
          ),
        score('Nấm da thân', result.tinea),
        score('Vảy nến', result.psoriasis),
        const SizedBox(height: 8),
        const Text(
          'Điểm mô hình 0–1, không phải xác suất mắc bệnh. AI chỉ so sánh hai nhóm và vẫn cho điểm với ảnh ngoài phạm vi.',
        ),
        const SizedBox(height: 5),
        const Text(
          'Điểm chỉ mô tả ảnh gốc theo hướng đã gửi. Kết quả ổn định vẫn có thể sai. Cần bác sĩ đánh giá độc lập.',
          style: TextStyle(color: Color(0xff78400b)),
        ),
        if (editable)
          CheckboxListTile(
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            activeColor: _teal,
            title: const Text('Gửi kèm kết quả này cho bác sĩ'),
            subtitle: const Text('Bỏ chọn vẫn gửi ảnh khi đặt lịch.'),
            value: shared,
            onChanged: onShare == null
                ? null
                : (value) => onShare!(value == true),
          ),
      ],
    );
  }
}

/// Lives only as long as the booking draft and is reset on photo replacement.
class SkinSelection {
  SkinResult? result;
  bool share = false;
  void clear() {
    result = null;
    share = false;
  }
}

class SkinDemoPanel extends StatefulWidget {
  const SkinDemoPanel({
    super.key,
    required this.photo,
    required this.selection,
    required this.onChanged,
    this.enabled = true,
  });
  final Uint8List photo;
  final SkinSelection selection;
  final VoidCallback onChanged;
  final bool enabled;
  @override
  State<SkinDemoPanel> createState() => _SkinDemoPanelState();
}

class _SkinDemoPanelState extends State<SkinDemoPanel> {
  bool _loading = false;
  String? _error;
  Future<void> _compare() async {
    if (!widget.enabled || _loading) return;
    final epoch = ApiService.auth.navigationEpoch;
    final photo = widget.photo;
    bool applicable() =>
        mounted &&
        identical(widget.photo, photo) &&
        epoch == ApiService.auth.navigationEpoch;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ApiService.auth.api.json(
        'POST',
        '/ai/skin-demo/preview',
        query: const {'consent': 'research-v3'},
        fileBytes: photo,
        fileField: 'image',
        requestTimeout: const Duration(seconds: 15),
      );
      if (!applicable()) return;
      final parsed = SkinResult.parse(data, preview: true);
      if (parsed == null) throw const FormatException();
      widget.selection.result = parsed;
      widget.selection.share = false;
      widget.onChanged();
    } catch (e) {
      if (applicable()) {
        setState(
          () => _error = e is ApiFailure && e.status == 422
              ? 'Ảnh quá nhỏ, thiếu sáng hoặc ít chi tiết. Chọn ảnh khác rõ hơn.'
              : 'Chưa so sánh được ảnh. Bạn có thể thử lại hoặc tiếp tục đặt lịch.',
        );
      }
    } finally {
      if (applicable()) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selection;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Material(
        color: const Color(0xffeff8f6),
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (selected.result case final result?)
                SkinReview(
                  result,
                  editable: true,
                  shared: selected.share,
                  onShare: !widget.enabled
                      ? null
                      : (v) {
                          setState(() => selected.share = v);
                          widget.onChanged();
                        },
                )
              else ...[
                const Text(
                  'AI ảnh da liễu · Thử nghiệm',
                  style: TextStyle(
                    color: _ink,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Bấm để đồng ý xử lý ảnh minh họa trên máy demo. Không dùng để chẩn đoán.',
                ),
                const SizedBox(height: 10),
                if (_loading)
                  const LinearProgressIndicator()
                else
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: _teal),
                    onPressed: widget.enabled ? _compare : null,
                    icon: const Icon(Icons.manage_search_rounded),
                    label: Text(_error == null ? 'So sánh ảnh bằng AI' : 'Thử lại'),
                  ),
                if (_error != null)
                  Text(_error!, style: const TextStyle(color: Color(0xff913607))),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
