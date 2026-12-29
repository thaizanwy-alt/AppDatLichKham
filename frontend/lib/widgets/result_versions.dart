import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/api_client.dart';
import 'appointment_pdf_screen.dart';
import 'pdf_download.dart';

const _labels = {
  'observations': 'Ghi nhận',
  'conclusion': 'Kết luận',
  'instructions': 'Lời dặn',
};
String issueTime(dynamic iso) {
  final d = DateTime.tryParse('$iso')?.toUtc().add(const Duration(hours: 7));
  if (d == null) return 'Chưa ghi nhận';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} · ${two(d.hour)}:${two(d.minute)}';
}

Widget versionPdf(int id, int v, {bool old = false}) => AppointmentPdfScreen(
  appointmentId: id,
  result: true,
  title: 'Kết quả khám V$v${old ? " · Bản cũ" : ""} · #$id',
  protectedLoad: true,
  load: (i) => ApiService.downloadResultPdf(i, version: v),
  save: (i, bytes) => saveVersionPdf(i, v, bytes),
);

class ResultHistory extends StatefulWidget {
  final int id;
  final int? focus;
  const ResultHistory(this.id, {super.key, this.focus});
  @override
  State<ResultHistory> createState() => _HistoryState();
}

class _HistoryState extends State<ResultHistory> {
  late Future<List> rows = load();
  Future<List> load() async =>
      await ApiService.auth.api.json('GET', '/visits/${widget.id}/versions')
          as List;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Phiên bản · #${widget.id}')),
    body: SafeArea(
      child: FutureBuilder<List>(
        future: rows,
        builder: (context, s) {
          if (s.hasError) {
            return Center(
              child: TextButton(
                onPressed: () => setState(() => rows = load()),
                child: const Text('Không mở được kết quả. Thử lại'),
              ),
            );
          }
          if (!s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final all = s.data!,
              visible = all
                  .where(
                    (r) => widget.focus == null || widget.focus == r['version'],
                  )
                  .toList();
          if (visible.isEmpty) {
            return const Center(child: Text('Không tìm thấy phiên bản này.'));
          }
          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: visible.length,
            itemBuilder: (_, i) {
              final r = visible[i],
                  v = r['version'] as int,
                  old = v != all.first['version'];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'V$v · ${old ? "Phiên bản cũ" : "Hiện hành"}',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        '${v > 1 ? "Đính chính" : "Phát hành"} · ${issueTime(r["issued"])}',
                      ),
                      Text(
                        '${r["authorName"] ?? "Bác sĩ"} · BS-${r["author"] ?? "—"}',
                      ),
                      if (r['explanation'] != null)
                        Text('Giải thích: ${r["explanation"]}'),
                      for (final entry in _labels.entries)
                        SelectableText(
                          '\n${entry.value}: ${r[entry.key] ?? "—"}',
                        ),
                      TextButton.icon(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => versionPdf(widget.id, v, old: old),
                          ),
                        ),
                        icon: const Icon(Icons.picture_as_pdf),
                        label: Text('Mở PDF V$v'),
                      ),
                      if (widget.focus != null)
                        TextButton(
                          onPressed: () => Navigator.pushReplacement(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ResultHistory(widget.id),
                            ),
                          ),
                          child: const Text('Tất cả phiên bản'),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    ),
  );
}

class CorrectResult extends StatefulWidget {
  final int id, revision;
  final Map original;
  const CorrectResult(this.id, this.revision, this.original, {super.key});
  @override
  State<CorrectResult> createState() => _CorrectionState();
}

class _CorrectionState extends State<CorrectResult> {
  late final fields = {
    for (final k in _labels.keys)
      k: TextEditingController(text: widget.original[k]),
    'reason': TextEditingController(),
    'explanation': TextEditingController(),
  };
  bool busy = false, conflict = false, dirty = false;
  bool _validated = false;
  String? _fieldError(String key) =>
      _validated && key != 'explanation' && fields[key]!.text.trim().isEmpty
      ? (key == 'reason'
            ? 'Nhập lý do đính chính nội bộ.'
            : 'Không được để trống mục này.')
      : null;
  String? error;
  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> leave(bool refresh) async {
    if (busy) return;
    if (!dirty ||
        await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Bỏ thay đổi chưa lưu?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Ở lại'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Bỏ thay đổi'),
                  ),
                ],
              ),
            ) ==
            true) {
      if (mounted) Navigator.pop(context, refresh);
    }
  }

  // Gửi lý do và phiên bản đang xem cùng nội dung bác sĩ đã đính chính.
  Future<void> send() async {
    if (busy || conflict) return;
    setState(() => _validated = true);
    final body = fields.map((k, c) => MapEntry(k, c.text.trim()));
    final changes = _labels.keys
        .where((k) => widget.original[k] != body[k])
        .toList();
    if ([..._labels.keys, 'reason'].any((k) => body[k]!.isEmpty) ||
        changes.isEmpty) {
      setState(
        () => error = changes.isEmpty
            ? 'Nội dung chưa thay đổi.'
            : 'Nhập đủ nội dung và lý do đính chính.',
      );
      return;
    }
    final v = widget.original['version'] as int;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text('Tạo V${v + 1}, giữ nguyên V$v?'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final k in changes)
              Text(
                '${_labels[k]}\nTrước: ${widget.original[k]}\nSau: ${body[k]}\n',
              ),
            Text('Lý do nội bộ: ${body["reason"]}'),
            Text('Giải thích cho bệnh nhân: ${body["explanation"]}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Xác nhận đính chính'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ApiService.auth.api.json(
        'POST',
        '/visits/${widget.id}/corrections',
        body: {...body, 'expectedRevision': widget.revision, 'version': v},
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          conflict = e is ApiFailure && e.status == 409;
          error = conflict
              ? 'Kết quả đã thay đổi. Tải lại trước khi chỉnh.'
              : 'Chưa xác nhận được thay đổi. Kiểm tra kết nối và thử lại.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
    canPop: !dirty && !busy,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) leave(false);
    },
    child: Scaffold(
      appBar: AppBar(title: const Text('Đính chính kết quả')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Lượt #${widget.id} · V${widget.original["version"]} · ${issueTime(widget.original["issued"])}',
            ),
            ExpansionTile(
              title: const Text('Kết quả gốc (chỉ đọc)'),
              children: [
                for (final e in _labels.entries)
                  SelectableText('${e.value}: ${widget.original[e.key]}'),
              ],
            ),
            for (final e in {
              ..._labels,
              'reason': 'Lý do đính chính (nội bộ) *',
              'explanation': 'Giải thích cho bệnh nhân (tùy chọn)',
            }.entries)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: TextField(
                  enabled: !busy,
                  controller: fields[e.key],
                  maxLines: null,
                  minLines: 2,
                  maxLength: _labels.containsKey(e.key) ? 10000 : 1000,
                  onChanged: (_) {
                    setState(() {
                      dirty = true;
                      if (!conflict &&
                          _validated &&
                          (error == 'Nội dung chưa thay đổi.' ||
                              error == 'Nhập đủ nội dung và lý do đính chính.'))
                        error = null;
                    });
                  },
                  decoration: InputDecoration(
                    errorText: _fieldError(e.key),
                    errorMaxLines: 2,
                    label: Text(e.value, maxLines: 2),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (busy) const LinearProgressIndicator(),
            FilledButton(
              onPressed: busy
                  ? null
                  : conflict
                  ? () => leave(true)
                  : send,
              child: Text(
                conflict ? 'Tải lại kết quả' : 'So sánh trước khi lưu',
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
