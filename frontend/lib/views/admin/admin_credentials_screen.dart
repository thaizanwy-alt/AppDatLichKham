import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/api_service.dart';
import '../../services/api_client.dart';
import '../../widgets/api_error.dart';
import '../../widgets/appointment_pdf_screen.dart';
import '../../widgets/clinic_text_field.dart';
import '../../widgets/clinic_status.dart';
import 'admin_surface.dart';
import 'proof_native.dart' if (dart.library.js_interop) 'proof_web.dart';

enum _CredentialAction { edit, replaceProof, removeProof, remove }

class AdminCredentialsScreen extends StatefulWidget {
  final int doctorId;
  final bool archived;
  const AdminCredentialsScreen({
    super.key,
    required this.doctorId,
    required this.archived,
  });

  @override
  State<AdminCredentialsScreen> createState() => _AdminCredentialsScreenState();
}

class _AdminCredentialsScreenState extends State<AdminCredentialsScreen> {
  late Future<List<dynamic>> _rows;
  bool _busy = false;
  String? _error;
  String get _base => '/admin/doctors/${widget.doctorId}/credentials';

  Future<List<dynamic>> _load() async =>
      await ApiService.auth.api.json('GET', _base) as List<dynamic>;

  @override
  void initState() {
    super.initState();
    _rows = _load();
  }

  void _reload() {
    final rows = _load();
    rows.ignore();
    setState(() {
      _rows = rows;
      _error = null;
    });
  }

  // Tách trạng thái bận và tải lại danh sách sau khi sửa minh chứng.
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      _proofId = null;
      _viewing = false;
      await action();
    } catch (error) {
      if (mounted)
        setState(() {
          _error =
              _proofId != null &&
                  error is ApiFailure &&
                  [400, 413, 415].contains(error.status)
              ? 'Tệp không hợp lệ. Chọn PDF, JPEG, PNG hoặc WebP đọc được, tối đa 5 MB.'
              : error is PlatformException || error is MissingPluginException
              ? 'Không mở được tệp. Chọn PDF, JPEG, PNG hoặc WebP tối đa 5 MB.'
              : apiErrorText(error);
        });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit([Map<String, dynamic>? row]) async {
    final dto = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _CredentialForm(row: row),
    );
    if (!mounted || dto == null) return;
    await _run(() async {
      await ApiService.auth.api.json(
        row == null ? 'POST' : 'PUT',
        row == null ? _base : '$_base/${row['id']}',
        body: dto,
      );
      if (mounted) _reload();
    });
  }

  int? _proofId;
  bool _viewing = false;
  // Chỉ tải tệp đã chọn vào chứng chỉ của bác sĩ đang mở.
  Future<void> _upload(int id) => _run(() async {
    _proofId = id;
    final auth = ApiService.auth;
    final epoch = auth.navigationEpoch;
    final bytes = await pickProof();
    if (!mounted ||
        bytes == null ||
        !auth.hasSession ||
        auth.navigationEpoch != epoch) {
      return;
    }
    await ApiService.auth.api.json(
      'PUT',
      '$_base/$id/proof',
      fileBytes: bytes,
      fileField: 'proof',
    );
    if (mounted) _reload();
  });

  // Lấy nội dung có xác thực trước khi chuyển cho trình xem ảnh hoặc PDF.
  Future<void> _view(int id) => _run(() async {
    _proofId = id;
    _viewing = true;
    final auth = ApiService.auth;
    final epoch = auth.navigationEpoch;
    final response = await auth.api.request('GET', '$_base/$id/proof');
    if (!mounted || !auth.hasSession || epoch != auth.navigationEpoch) return;
    var initial = true;
    if ((response.headers['content-type'] ?? '').startsWith(
      'application/pdf',
    )) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => AppointmentPdfScreen(
            appointmentId: id,
            title: 'Minh chứng riêng tư',
            protectedLoad: true,
            load: (_) async {
              if (initial) {
                initial = false;
                return response.bodyBytes;
              }
              if (!auth.hasSession || epoch != auth.navigationEpoch)
                throw StateError('session');
              final fresh = await auth.api.request('GET', '$_base/$id/proof');
              if (!(fresh.headers['content-type'] ?? '').startsWith(
                'application/pdf',
              )) {
                throw const FormatException('PDF');
              }
              return fresh.bodyBytes;
            },
          ),
        ),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Minh chứng riêng tư'),
          content: Image.memory(
            response.bodyBytes,
            errorBuilder: (_, error, stack) =>
                const Text('Không đọc được ảnh.'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Đóng'),
            ),
          ],
        ),
      );
    }
  });

  // Tách việc gỡ tệp khỏi thao tác xóa cả chứng chỉ.
  Future<void> _remove(int id, {required bool proofOnly}) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
          proofOnly ? 'Gỡ tệp minh chứng?' : 'Gỡ bằng cấp hoặc chứng chỉ?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Gỡ'),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    await _run(() async {
      await ApiService.auth.api.json(
        'DELETE',
        '$_base/$id${proofOnly ? '/proof' : ''}',
      );
      if (mounted) _reload();
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: adminBackground,
    appBar: adminAppBar(
      'Bằng cấp và chứng chỉ',
      actions: [
        IconButton(
          onPressed: _busy ? null : _reload,
          tooltip: 'Làm mới',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    bottomNavigationBar: widget.archived
        ? null
        : SafeArea(
            minimum: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: FilledButton.icon(
              style: adminPrimaryButton,
              onPressed: _busy ? null : () => _edit(),
              icon: const Icon(Icons.add),
              label: const Text('Thêm bằng cấp hoặc chứng chỉ'),
            ),
          ),
    body: Column(
      children: [
        if (widget.archived)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              'Hồ sơ đã lưu trữ. Chỉ có thể xem bằng cấp và minh chứng.',
            ),
          ),
        if (_busy) const LinearProgressIndicator(),
        if (_error case final String error when _proofId == null)
          Padding(padding: const EdgeInsets.all(12), child: Text(error)),
        Expanded(
          child: FutureBuilder<List<dynamic>>(
            future: _rows,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return ApiErrorPanel(
                  message: apiErrorText(snapshot.error!),
                  retry: _reload,
                );
              }
              final rows = snapshot.data!;
              if (rows.isEmpty) {
                return const Center(
                  child: Text('Chưa có bằng cấp hoặc chứng chỉ.'),
                );
              }
              return ListView.separated(
                padding: adminPagePadding,
                itemCount: rows.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (_, index) =>
                    _card(Map<String, dynamic>.from(rows[index] as Map)),
              );
            },
          ),
        ),
      ],
    ),
  );

  Widget _card(Map<String, dynamic> row) {
    final id = row['id'] as int;
    final hasProof = row['hasProof'] == true;
    return AdminSection(
      children: [
        Text(row['title'] as String, style: adminTitle(context)),
        if (_proofId == id && _error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (!widget.archived)
          const Text(
            'Minh chứng riêng tư · PDF, JPEG, PNG hoặc WebP tối đa 5 MB',
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ClinicStatus(row['kind'] == 'DEGREE' ? 'Bằng cấp' : 'Chứng chỉ'),
            ClinicStatus(
              row['isPublic'] == true ? 'Công khai mô tả' : 'Riêng tư',
              tone: row['isPublic'] == true
                  ? ClinicStatusTone.info
                  : ClinicStatusTone.neutral,
            ),
          ],
        ),
        if (row['issuer'] case final String issuer)
          AdminFact('Đơn vị cấp', issuer),
        if (row['issuedOn'] case final String issued)
          AdminFact(
            'Ngày cấp',
            issued.split('T').first.split('-').reversed.join('/'),
          ),
        if (widget.archived && !hasProof) const Text('Chưa có minh chứng.'),
        if (!widget.archived || hasProof) ...[
          const Divider(color: adminBorder),
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => hasProof ? _view(id) : _upload(id),
                icon: Icon(
                  hasProof
                      ? Icons.visibility_outlined
                      : Icons.upload_file_outlined,
                ),
                label: Text(
                  _viewing && _proofId == id && _error != null
                      ? 'Thử lại'
                      : hasProof
                      ? 'Xem minh chứng'
                      : 'Tải minh chứng',
                ),
              ),
              if (!widget.archived)
                PopupMenuButton<_CredentialAction>(
                  tooltip: 'Thao tác bằng cấp',
                  enabled: !_busy,
                  onSelected: (action) async {
                    switch (action) {
                      case _CredentialAction.edit:
                        await _edit(row);
                      case _CredentialAction.replaceProof:
                        await _upload(id);
                      case _CredentialAction.removeProof:
                        await _remove(id, proofOnly: true);
                      case _CredentialAction.remove:
                        await _remove(id, proofOnly: false);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: _CredentialAction.edit,
                      child: Text('Sửa thông tin'),
                    ),
                    if (hasProof) ...[
                      const PopupMenuItem(
                        value: _CredentialAction.replaceProof,
                        child: Text('Thay tệp'),
                      ),
                      const PopupMenuItem(
                        value: _CredentialAction.removeProof,
                        child: Text('Gỡ tệp minh chứng'),
                      ),
                    ],
                    const PopupMenuItem(
                      value: _CredentialAction.remove,
                      child: Text('Xóa bản ghi chứng chỉ'),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _CredentialForm extends StatefulWidget {
  final Map<String, dynamic>? row;
  const _CredentialForm({this.row});

  @override
  State<_CredentialForm> createState() => _CredentialFormState();
}

class _CredentialFormState extends State<_CredentialForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _title, _issuer, _date;
  late String _kind;
  late bool _public;

  @override
  void initState() {
    super.initState();
    final row = widget.row;
    _title = TextEditingController(text: row?['title'] as String?);
    _issuer = TextEditingController(text: row?['issuer'] as String?);
    _date = TextEditingController(text: row?['issuedOn'] as String?);
    _kind = row?['kind'] as String? ?? 'DEGREE';
    _public = row?['isPublic'] == true;
  }

  @override
  void dispose() {
    _title.dispose();
    _issuer.dispose();
    _date.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: Colors.white,
    title: const Text('Bằng cấp hoặc chứng chỉ'),
    constraints: const BoxConstraints(minWidth: 520, maxWidth: 560),
    content: Form(
      autovalidateMode: AutovalidateMode.onUserInteraction,
      key: _form,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            DropdownButton<String>(
              value: _kind,
              isExpanded: true,
              items: const [
                DropdownMenuItem(value: 'DEGREE', child: Text('Bằng cấp')),
                DropdownMenuItem(
                  value: 'CERTIFICATE',
                  child: Text('Chứng chỉ'),
                ),
              ],
              onChanged: (value) => setState(() => _kind = value!),
            ),
            ClinicTextField(
              controller: _title,
              maxLength: 200,
              decoration: adminInput.copyWith(labelText: 'Tên'),
              validator: (value) => value!.trim().isEmpty ? 'Nhập tên.' : null,
            ),
            ClinicTextField(
              controller: _issuer,
              maxLength: 200,
              decoration: adminInput.copyWith(labelText: 'Đơn vị cấp'),
            ),
            AdminCalendarField(controller: _date, label: 'Ngày cấp'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _public,
              onChanged: (value) => setState(() => _public = value),
              title: const Text('Công khai mô tả'),
              subtitle: const Text('Tệp minh chứng luôn riêng tư.'),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Quay lại'),
      ),
      FilledButton(
        style: adminPrimaryButton,
        onPressed: () {
          if (!_form.currentState!.validate()) return;
          Navigator.pop(context, {
            'kind': _kind,
            'title': _title.text.trim(),
            if (_issuer.text.trim().isNotEmpty) 'issuer': _issuer.text.trim(),
            if (_date.text.trim().isNotEmpty) 'issuedOn': _date.text.trim(),
            'isPublic': _public,
          });
        },
        child: const Text('Lưu'),
      ),
    ],
  );
}
