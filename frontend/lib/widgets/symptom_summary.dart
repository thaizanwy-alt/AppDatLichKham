import 'package:flutter/material.dart';

import '../services/api_service.dart';
import 'clinic_text_field.dart';

String? summaryProviderLabel(Object? mode) => switch (mode) {
  'GEMINI' => 'Gemini',
  'GROQ' => 'Groq',
  _ => null,
};

class SymptomSummary {
  final String symptoms;
  final String? onset, progression;

  const SymptomSummary({required this.symptoms, this.onset, this.progression});

  factory SymptomSummary.fromJson(Map json) => SymptomSummary(
    symptoms: json['symptoms'] as String,
    onset: json['onset'] as String?,
    progression: json['progression'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'symptoms': symptoms,
    'onset': onset,
    'progression': progression,
  };
}

class SymptomSummaryResult {
  final int id;
  final String sourceVersion;
  final SymptomSummary summary;
  final String? mode;

  const SymptomSummaryResult(
    this.id,
    this.sourceVersion,
    this.summary, {
    this.mode,
  });

  factory SymptomSummaryResult.fromJson(Map json) {
    final id = json['resultId'] as int;
    final version = json['sourceVersion'] as String;
    if (id < 1 || !RegExp(r'^[a-f0-9]{64}$').hasMatch(version)) {
      throw const FormatException('Invalid summary reference');
    }
    return SymptomSummaryResult(
      id,
      version,
      SymptomSummary.fromJson(json),
      mode: json['mode'] as String?,
    );
  }
}

class SymptomSummaryCard extends StatelessWidget {
  final SymptomSummary summary;
  final String caption;

  const SymptomSummaryCard({
    super.key,
    required this.summary,
    required this.caption,
  });

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Tóm tắt triệu chứng',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(caption),
          const SizedBox(height: 12),
          for (final (label, value) in [
            ('Triệu chứng', summary.symptoms),
            ('Thời điểm bắt đầu', summary.onset),
            ('Diễn biến', summary.progression),
          ]) ...[
            Text(label, style: Theme.of(context).textTheme.labelLarge),
            SelectableText(value ?? 'Chưa cung cấp'),
            const SizedBox(height: 8),
          ],
        ],
      ),
    ),
  );
}

Future<SymptomSummary?> editSymptomSummary(
  BuildContext context, {
  SymptomSummary? initial,
  bool preview = false,
  bool sourceOnly = false,
}) {
  final auth = ApiService.auth;
  final epoch = auth.navigationEpoch;
  return showDialog<SymptomSummary>(
    context: context,
    builder: (_) => ListenableBuilder(
      listenable: auth,
      builder: (context, _) => auth.hasSession && auth.navigationEpoch == epoch
          ? _SymptomEditor(
              initial: initial,
              preview: preview,
              sourceOnly: sourceOnly,
            )
          : AlertDialog(
              content: const Text('Phiên đã thay đổi.'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Đóng'),
                ),
              ],
            ),
    ),
  );
}

class _SymptomEditor extends StatefulWidget {
  final SymptomSummary? initial;
  final bool preview;
  final bool sourceOnly;

  const _SymptomEditor({
    required this.initial,
    required this.preview,
    required this.sourceOnly,
  });

  @override
  State<_SymptomEditor> createState() => _SymptomEditorState();
}

class _SymptomEditorState extends State<_SymptomEditor> {
  final _form = GlobalKey<FormState>();
  late final _symptoms = TextEditingController(text: widget.initial?.symptoms);
  late final _onset = TextEditingController(text: widget.initial?.onset);
  late final _progression = TextEditingController(
    text: widget.initial?.progression,
  );

  @override
  void dispose() {
    _symptoms.dispose();
    _onset.dispose();
    _progression.dispose();
    super.dispose();
  }

  String? _optional(String value) => value.trim().isEmpty ? null : value.trim();

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.sourceOnly ? 'Sửa thông tin' : 'Nhập triệu chứng'),
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClinicTextField(
            key: const ValueKey('intake-symptoms'),
            controller: _symptoms,
            maxLength: 2000,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Vấn đề chính',
              counterText: '',
            ),
            validator: (value) => value?.trim().isNotEmpty == true
                ? null
                : 'Hãy mô tả vấn đề chính.',
          ),
          ClinicTextField(
            key: const ValueKey('intake-onset'),
            controller: _onset,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Thời điểm bắt đầu',
              counterText: '',
            ),
          ),
          ClinicTextField(
            key: const ValueKey('intake-progression'),
            controller: _progression,
            maxLength: 2000,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Diễn biến',
              counterText: '',
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: () {
          if (!_form.currentState!.validate()) return;
          Navigator.pop(
            context,
            SymptomSummary(
              symptoms: _symptoms.text.trim(),
              onset: _optional(_onset.text),
              progression: _optional(_progression.text),
            ),
          );
        },
        child: Text(widget.preview ? 'Tạo bản xem trước' : 'Lưu chỉnh sửa'),
      ),
    ],
  );
}
