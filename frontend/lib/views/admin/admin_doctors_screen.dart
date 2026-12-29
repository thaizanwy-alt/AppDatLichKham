import '../../widgets/care_panel.dart';
import 'package:flutter/material.dart';

import '../../models/doctor_model.dart';
import '../../models/vietnamese_search.dart';
import '../../services/api_client.dart';
import '../../services/api_service.dart';
import '../../widgets/api_error.dart';
import '../../widgets/clinic_text_field.dart';
import '../../widgets/clinic_status.dart';
import '../patient/widgets/doctor_public_avatar.dart';
import 'admin_credentials_screen.dart';
import 'admin_surface.dart';

class AdminDoctorsScreen extends StatefulWidget {
  const AdminDoctorsScreen({super.key});

  @override
  State<AdminDoctorsScreen> createState() => _AdminDoctorsScreenState();
}

String _doctorStatus(Map row) => row['archivedAt'] != null
    ? 'Lưu trữ'
    : row['active'] == true
    ? 'Hoạt động'
    : 'Đã khóa';

ClinicStatus _doctorBadge(Map row) => ClinicStatus(
  _doctorStatus(row),
  tone: row['archivedAt'] != null
      ? ClinicStatusTone.neutral
      : row['active'] == true
      ? ClinicStatusTone.positive
      : ClinicStatusTone.warning,
);

class _AdminDoctorsScreenState extends State<AdminDoctorsScreen> {
  late Future<List<dynamic>> _rows;
  String _query = '';
  String _status = 'Tất cả';

  Future<List<dynamic>> _load() async =>
      await ApiService.auth.api.json('GET', '/admin/doctors') as List<dynamic>;

  @override
  void initState() {
    super.initState();
    _rows = _load();
  }

  void _reload() {
    final rows = _load();
    // FutureBuilder still receives the error if the request fails before rebuild.
    rows.ignore();
    setState(() {
      _rows = rows;
    });
  }

  // Mở đúng hồ sơ được chọn và cập nhật danh mục sau khi quay lại.
  Future<void> _open(Widget screen) async {
    await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => screen));
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: adminBackground,
    appBar: adminAppBar(
      'Quản lý bác sĩ',
      actions: [
        IconButton(
          onPressed: _reload,
          tooltip: 'Làm mới',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    bottomNavigationBar: SafeArea(
      minimum: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: FilledButton.icon(
        style: adminPrimaryButton,
        onPressed: () => _open(const _DoctorForm()),
        icon: const Icon(Icons.person_add_alt_outlined),
        label: const Text('Thêm bác sĩ'),
      ),
    ),
    body: AdminContentWidth(
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            sliver: SliverToBoxAdapter(
              child: AdminSurface(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClinicTextField(
                        decoration: adminInput.copyWith(
                          prefixIcon: const Icon(
                            Icons.search,
                            color: adminMuted,
                          ),
                          labelText: 'Tên hoặc mã bác sĩ',
                        ),
                        textInputAction: TextInputAction.search,
                        onChanged: (value) =>
                            setState(() => _query = vietnameseSearchKey(value)),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: _status,
                        decoration: adminInput.copyWith(
                          labelText: 'Trạng thái',
                        ),
                        isExpanded: true,
                        items: [
                          for (final status in [
                            'Tất cả',
                            'Hoạt động',
                            'Đã khóa',
                            'Lưu trữ',
                          ])
                            DropdownMenuItem(
                              value: status,
                              child: Text(status),
                            ),
                        ],
                        onChanged: (value) => setState(() => _status = value!),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          FutureBuilder<List<dynamic>>(
            future: _rows,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: CircularProgressIndicator(color: adminTeal),
                  ),
                );
              }
              if (snapshot.hasError) {
                return SliverFillRemaining(
                  hasScrollBody: false,
                  child: ApiErrorPanel(
                    message: apiErrorText(snapshot.error!),
                    retry: _reload,
                  ),
                );
              }
              final rows = snapshot.data!.where((row) {
                final idQuery = _query.replaceFirst(RegExp(r'^bs\s*-\s*'), '');
                final matches =
                    vietnameseSearchKey(
                      row['name'] as String,
                    ).contains(_query) ||
                    (idQuery.isNotEmpty && '${row['id']}'.contains(idQuery));
                return matches &&
                    (_status == 'Tất cả' || _doctorStatus(row) == _status);
              }).toList();
              if (rows.isEmpty) {
                return const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text(
                      'Không có bác sĩ phù hợp.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }
              return SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                sliver: SliverList.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final row = Map<String, dynamic>.from(rows[index] as Map);
                    return _DoctorListRow(
                      row: row,
                      onTap: () => _open(_DoctorDetail(initial: row)),
                    );
                  },
                ),
              );
            },
          ),
        ],
      ),
    ),
  );
}

class _DoctorListRow extends StatelessWidget {
  final Map<String, dynamic> row;
  final VoidCallback onTap;

  const _DoctorListRow({required this.row, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final doctor = Doctor.fromJson(row);
    final type = Theme.of(context).textTheme;
    return AdminSurface(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DoctorPublicAvatar(doctor: doctor),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    doctor.name,
                    style: type.titleMedium?.copyWith(
                      color: adminInk,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    doctor.specialty.trim().isEmpty
                        ? 'Chưa có chuyên khoa'
                        : doctor.specialty,
                    style: type.bodyMedium?.copyWith(color: adminMuted),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'BS-${doctor.id}',
                        style: type.labelMedium?.copyWith(color: adminMuted),
                      ),
                      _doctorBadge(row),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right, size: 20, color: adminMuted),
          ],
        ),
      ),
    );
  }
}

const _profileFields = {
  'name': 'Họ tên',
  'specialty': 'Chuyên khoa',
  'experience': 'Số năm kinh nghiệm',
  'description': 'Giới thiệu',
  'avatar': 'URL ảnh đại diện',
  'dateOfBirth': 'Ngày sinh',
  'gender': 'Giới tính',
  'phone': 'Điện thoại',
  'email': 'Email',
  'address': 'Địa chỉ',
};
const _professionalFields = [
  'specialty',
  'experience',
  'description',
  'avatar',
];
const _contactFields = ['dateOfBirth', 'gender', 'phone', 'email', 'address'];

class _DoctorDetail extends StatefulWidget {
  final Map<String, dynamic> initial;
  const _DoctorDetail({required this.initial});

  @override
  State<_DoctorDetail> createState() => _DoctorDetailState();
}

class _DoctorDetailState extends State<_DoctorDetail> {
  late Map<String, dynamic> _row;
  bool _busy = false;
  String? _error;

  int get _id => _row['id'] as int;

  @override
  void initState() {
    super.initState();
    _row = widget.initial;
  }

  Future<void> _edit() async {
    final row = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => _DoctorForm(initial: _row)),
    );
    if (!mounted || row == null) return;
    setState(() {
      _row = row;
    });
  }

  // Phân biệt khóa tạm và lưu trữ để hiển thị xác nhận đúng trước khi ghi.
  Future<void> _change({required bool archive}) async {
    if (_busy) return;
    final active = _row['active'] != true;
    if (!active && !archive) {
      try {
        final rows = await ApiService.auth.api.json('GET', '/care/locks/$_id');
        if (!mounted) return;
        if (rows.isNotEmpty) {
          await Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => lockReview(_id)),
          );
          return;
        }
      } catch (e) {
        if (mounted) setState(() => _error = e.toString());
        return;
      }
    }
    final action = archive
        ? 'Lưu trữ bác sĩ'
        : active
        ? 'Mở khóa bác sĩ'
        : 'Khóa bác sĩ';
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('$action · Bác sĩ #${_row['id']}'),
        content: Text(
          archive
              ? 'Giữ lịch sử khám, ngừng nhận lịch mới và thu hồi truy cập.'
              : active
              ? 'Cho phép tài khoản đăng nhập trở lại.'
              : 'Tạm ngừng đăng nhập và nhận lịch mới.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(action),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ApiService.auth.api;
      if (archive) {
        await api.json('DELETE', '/admin/doctors/$_id');
        if (mounted) Navigator.pop(context, true);
      } else {
        final row = await api.json(
          'PATCH',
          '/admin/doctors/$_id/active',
          body: {'active': active},
        );
        if (mounted)
          setState(() {
            _row = Map<String, dynamic>.from(row as Map);
          });
      }
    } catch (error) {
      if (mounted)
        setState(() {
          _error = error is DoctorArchiveFailure
              ? '${error.message} Mã lịch ${error.appointmentIds.map((id) => '#$id').join(', ')}'
              : apiErrorText(error);
        });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      backgroundColor: adminBackground,
      appBar: adminAppBar('Bác sĩ BS-$_id'),
      body: ListView(
        padding: adminPagePadding,
        children: [
          AdminSection(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DoctorPublicAvatar(doctor: Doctor.fromJson(_row)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _row['name'] as String? ?? 'Chưa cập nhật',
                          style: adminTitle(context),
                        ),
                        const SizedBox(height: 6),
                        _doctorBadge(_row),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              AdminFact('Tài khoản', _row['login'] ?? 'Chưa cấp'),
              if (_row['archivedAt'] == null) ...[
                const SizedBox(height: 6),
                FilledButton(
                  style: adminPrimaryButton,
                  onPressed: _busy ? null : _edit,
                  child: const Text('Sửa hồ sơ'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          AdminSurface(
            child: ListTile(
              textColor: adminInk,
              leading: const Icon(
                Icons.workspace_premium_outlined,
                color: adminTeal,
              ),
              trailing: const Icon(Icons.chevron_right, color: adminMuted),
              title: const Text('Bằng cấp và chứng chỉ'),
              onTap: _busy
                  ? null
                  : () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => AdminCredentialsScreen(
                          doctorId: _id,
                          archived: _row['archivedAt'] != null,
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 12),
          AdminSection(
            title: 'Chuyên môn',
            children: [
              for (final key in _professionalFields)
                AdminFact(_profileFields[key]!, _row[key]),
            ],
          ),
          const SizedBox(height: 12),
          AdminSection(
            title: 'Cá nhân và liên hệ',
            children: [
              for (final key in _contactFields)
                AdminFact(
                  key == 'dateOfBirth' ? 'Ngày sinh' : _profileFields[key]!,
                  switch (key) {
                    'dateOfBirth' =>
                      _row[key]
                          ?.toString()
                          .split('T')
                          .first
                          .split('-')
                          .reversed
                          .join('/'),
                    'gender' => switch (_row[key]?.toString().toLowerCase()) {
                      'male' => 'Nam',
                      'female' => 'Nữ',
                      'other' => 'Khác',
                      _ => _row[key],
                    },
                    _ => _row[key],
                  },
                ),
            ],
          ),
          if (_error case final String error)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(error),
            ),
          if (_row['archivedAt'] == null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (_row['login'] != null)
                  OutlinedButton(
                    onPressed: _busy ? null : () => _change(archive: false),
                    child: Text(_row['active'] == true ? 'Khóa' : 'Mở khóa'),
                  ),
                if (_row['active'] == true)
                  TextButton(
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => lockReview(_id),
                        ),
                      );
                      if (context.mounted) Navigator.pop(context, true);
                    },
                    child: const Text('Kiểm tra / khóa khẩn cấp'),
                  ),
                OutlinedButton(
                  onPressed: _busy ? null : () => _change(archive: true),
                  child: const Text('Lưu trữ bác sĩ'),
                ),
              ],
            ),
          ],
        ],
      ),
    ),
  );
}

class _DoctorForm extends StatefulWidget {
  final Map<String, dynamic>? initial;
  const _DoctorForm({this.initial});

  @override
  State<_DoctorForm> createState() => _DoctorFormState();
}

class _DoctorFormState extends State<_DoctorForm> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _fields;
  String? _error;
  bool _busy = false;

  bool get _create => widget.initial == null;

  @override
  void initState() {
    super.initState();
    _fields = {
      for (final key in _profileFields.keys)
        key: TextEditingController(
          text: widget.initial?[key]?.toString() ?? '',
        ),
      if (_create) ...{
        'login': TextEditingController(),
        'password': TextEditingController(),
      },
    };
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  // Chọn tạo mới hoặc cập nhật theo mã hồ sơ thay vì suy từ tên bác sĩ.
  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    final body = <String, dynamic>{};
    for (final field in _fields.entries) {
      final key = field.key;
      final text = key == 'password'
          ? field.value.text
          : field.value.text.trim();
      if (_create
          ? text.isEmpty
          : text == (widget.initial?[key]?.toString() ?? ''))
        continue;
      body[key] = text.isEmpty
          ? null
          : key == 'experience'
          ? int.parse(text)
          : text;
    }
    if (body.isEmpty) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final row = await ApiService.auth.api.json(
        _create ? 'POST' : 'PATCH',
        _create ? '/admin/doctors' : '/admin/doctors/${widget.initial!['id']}',
        body: body,
      );
      if (mounted) {
        if (_create) {
          Navigator.pop(context, true);
        } else {
          Navigator.pop(context, Map<String, dynamic>.from(row as Map));
        }
      }
    } catch (error) {
      if (mounted)
        setState(() {
          _error = error is ApiFailure && error.status == 409
              ? 'Tên đăng nhập, điện thoại hoặc email đã được sử dụng.'
              : apiErrorText(error);
        });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _validate(String key, String value) {
    if (key == 'name' || (_create && key == 'specialty')) {
      if (value.trim().isEmpty) return 'Trường bắt buộc.';
    }
    if (key == 'login' &&
        !RegExp(r'^[a-zA-Z0-9_+@.\-]{3,100}$').hasMatch(value.trim())) {
      return 'Tên đăng nhập cần 3–100 ký tự hợp lệ.';
    }
    if (key == 'password' && (value.length < 12 || value.length > 128)) {
      return 'Mật khẩu cần 12–128 ký tự.';
    }
    if (key == 'experience' && value.trim().isNotEmpty) {
      final years = int.tryParse(value.trim());
      if (years == null || years < 0 || years > 100)
        return 'Nhập số năm từ 0 đến 100.';
    }
    return null;
  }

  Widget _input(String key, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: key == 'dateOfBirth'
        ? AdminCalendarField(
            controller: _fields[key]!,
            label: label,
            enabled: !_busy,
          )
        : ClinicTextField(
            controller: _fields[key],
            enabled: !_busy,
            obscureText: key == 'password',
            maxLines: key == 'description' ? 3 : 1,
            decoration: adminInput.copyWith(labelText: label),
            validator: (value) => _validate(key, value ?? ''),
          ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: adminBackground,
    appBar: adminAppBar(_create ? 'Thêm bác sĩ' : 'Sửa hồ sơ bác sĩ'),
    body: Form(
      key: _form,
      child: ListView(
        padding: adminPagePadding,
        children: [
          if (_create) ...[
            AdminSection(
              title: 'Tài khoản đăng nhập',
              children: [
                _input('login', 'Tên đăng nhập'),
                _input('password', 'Mật khẩu ban đầu'),
              ],
            ),
            const SizedBox(height: 12),
          ],
          AdminSection(
            title: 'Hồ sơ bác sĩ',
            children: [
              _input('name', _profileFields['name']!),
              for (final key in _professionalFields)
                _input(key, _profileFields[key]!),
            ],
          ),
          const SizedBox(height: 12),
          AdminSection(
            title: 'Cá nhân và liên hệ',
            children: [
              for (final key in _contactFields)
                _input(key, _profileFields[key]!),
            ],
          ),
          const SizedBox(height: 12),
          if (_error case final String error) Text(error),
          FilledButton(
            style: adminPrimaryButton,
            onPressed: _busy ? null : _save,
            child: const Text('Lưu'),
          ),
        ],
      ),
    ),
  );
}
