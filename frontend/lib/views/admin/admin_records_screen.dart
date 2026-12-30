import 'dart:async';
import '../../widgets/result_versions.dart';
import 'package:flutter/material.dart';

import '../../models/appointment_model.dart';
import '../../models/booking_availability.dart';
import '../../models/booking_time.dart';
import '../../services/api_service.dart';
import '../../widgets/api_error.dart';
import '../../widgets/clinic_text_field.dart';
import '../../widgets/clinic_status.dart';
import 'admin_surface.dart';

String? _dateLabel(dynamic value) {
  final d = DateTime.tryParse(value?.toString() ?? '');
  if (d == null) return null;
  return [
    d.day.toString().padLeft(2, '0'),
    d.month.toString().padLeft(2, '0'),
    d.year,
  ].join('/');
}

String _accountLabel(String? value) => switch (value) {
  'ACTIVE' => 'Hoạt động',
  'LOCKED' => 'Đã khóa',
  _ => 'Chưa liên kết tài khoản',
};

ClinicStatus _accountBadge(Map row) {
  final status = row['accountStatus'] as String?;
  return ClinicStatus(
    _accountLabel(status),
    tone: switch (status) {
      'ACTIVE' => ClinicStatusTone.positive,
      'LOCKED' => ClinicStatusTone.warning,
      _ => ClinicStatusTone.neutral,
    },
  );
}

String _schedule(Map row) => row['apTime'] == null
    ? 'Chưa cập nhật'
    : Appointment.fromJson(Map<String, dynamic>.from(row)).scheduleLabel;

class AdminPatientsScreen extends StatefulWidget {
  const AdminPatientsScreen({super.key});

  @override
  State<AdminPatientsScreen> createState() => _AdminPatientsScreenState();
}

class _AdminPatientsScreenState extends State<AdminPatientsScreen> {
  final _search = TextEditingController();
  late Future<dynamic> _page;
  int _offset = 0;
  String _query = '';

  Future<dynamic> _load() => ApiService.auth.api.json(
    'GET',
    '/admin/patients',
    query: {'offset': '$_offset', if (_query.isNotEmpty) 'q': _query},
  );

  @override
  void initState() {
    super.initState();
    _page = _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _reload({int? offset}) {
    setState(() {
      if (offset != null) _offset = offset;
      _page = _load()..ignore();
    });
  }

  String _applied = '';
  void _find() {
    _applied = _search.text.trim();
    _query = _search.text.trim().replaceFirst(
      RegExp(r'^(?:pn|bn)[\s-]*(?=\d+$)', caseSensitive: false),
      'BN-',
    );
    _reload(offset: 0);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: adminBackground,
    appBar: adminAppBar('Quản lý bệnh nhân'),
    body: AdminContentWidth(
      child: CustomScrollView(
        key: ValueKey(_offset),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: adminPagePadding,
            sliver: SliverToBoxAdapter(
              child: AdminSection(
                children: [
                  ClinicTextField(
                    controller: _search,
                    maxLength: 100,
                    onSubmitted: (_) => _find(),
                    onChanged: (s) {
                      if (s.trim().isEmpty) {
                        _find();
                      } else {
                        setState(() {});
                      }
                    },
                    decoration: adminInput.copyWith(
                      labelText: 'Tìm tên hoặc mã bệnh nhân',
                      helperText: 'Mã PN hoặc BN · Nhấn Enter để tìm',
                      suffixIcon: IconButton(
                        onPressed: _find,
                        tooltip: 'Tìm bệnh nhân',
                        icon: const Icon(Icons.search),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_applied != _search.text.trim())
            const SliverToBoxAdapter(
              child: Center(
                child: Text('Nhấn Enter hoặc kính lúp để áp dụng tìm kiếm.'),
              ),
            )
          else
            _AdminPage(
              page: _page,
              offset: _offset,
              reload: () => _reload(),
              changePage: (offset) => _reload(offset: offset),
              buildRow: (row) => _AdminRecordRow(
                title: row['name'] as String? ?? 'Chưa cập nhật',
                details: ['PN-${row['id']}'],
                status: _accountBadge(row),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => _AdminRecord(
                      title: 'Hành chính bệnh nhân PN-${row['id']}',
                      path: '/admin/patients/${row['id']}',
                      fields: (record) => {
                        'Họ tên': record['name'],
                        'Ngày sinh': _dateLabel(record['birthDate']),
                        'Giới tính': switch (record['gender']
                            ?.toString()
                            .toLowerCase()) {
                          'female' => 'Nữ',
                          'male' => 'Nam',
                          'other' => 'Khác',
                          _ => record['gender'],
                        },
                        'Điện thoại': record['phone'],
                        'Email': record['email'],
                        'Tài khoản': _accountBadge(record),
                      },
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

Widget adminAppointmentRecordScreen(int id) => _AdminRecord(
  title: 'Hành chính lịch #$id',
  path: '/admin/appointments/$id',
  fields: (record) => {
    'Bệnh nhân': record['patientName'],
    'Bác sĩ': record['doctorName'],
    if (record['resultMeta'] case final Map r) ...{
      'Kết quả': 'V${r["version"]} · BS-${r["author"] ?? "—"}',
      'Phát hành': issueTime(r['first']),
      'Cập nhật': issueTime(r['issued']),
      'PDF': switch (r['status']) {
        'ready' => 'Sẵn sàng',
        'failed' => 'Tạo thất bại',
        _ => 'Chờ tạo',
      },
    },
    'Giờ khám': _schedule(record),
    'Trạng thái': ClinicStatus.appointment(
      (record['workflowStatus'] ?? record['confirmCondition']) as int,
      source: record['cancelSource'],
      care: record['care'],
    ),
    if (record['cancelReason'] case final String reason
        when reason.trim().isNotEmpty)
      (record['confirmCondition'] == -1 ? 'Lý do từ chối' : 'Lý do hủy'):
          reason.trim(),
    'Nơi khám': record['address'],
  },
);

class AdminAppointmentsScreen extends StatefulWidget {
  final String? date;
  final int? status;
  const AdminAppointmentsScreen({super.key, this.date, this.status});

  @override
  State<AdminAppointmentsScreen> createState() =>
      _AdminAppointmentsScreenState();
}

class _AdminAppointmentsScreenState extends State<AdminAppointmentsScreen>
    with WidgetsBindingObserver {
  late Future<dynamic> _page, _doctors;
  final _lookup = TextEditingController();
  String? _invalidId;
  bool _opening = false;
  bool _foreground = true;
  bool _polling = false;
  Timer? _pollTimer;
  @override
  void dispose() {
    _pollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _lookup.dispose();
    super.dispose();
  }

  Widget _appointment(int id) => adminAppointmentRecordScreen(id);
  // Tra thẳng mã lịch thay vì tìm trong một trang có thể chưa chứa lịch đó.
  Future<void> _openId() async {
    if (_opening) return;
    final digits = RegExp(
      r'^#?\s*([0-9]{1,10})$',
    ).firstMatch(_lookup.text.trim())?.group(1);
    final id = int.tryParse(digits ?? '');
    if (id == null || id <= 0 || id > 2147483647) {
      setState(() => _invalidId = 'Nhập mã lịch hợp lệ, ví dụ #110.');
      return;
    }
    _opening = true;
    try {
      await Navigator.of(
        context,
      ).push<void>(MaterialPageRoute(builder: (_) => _appointment(id)));
      if (mounted) _reload();
    } finally {
      _opening = false;
    }
  }

  String? _date;
  int? _status, _doctorId;
  int _offset = 0;

  Future<dynamic> _load() => ApiService.auth.api.json(
    'GET',
    '/admin/appointments',
    query: {
      'offset': '$_offset',
      if (_date != null) 'date': _date!,
      if (_status != null) 'status': '$_status',
      if (_doctorId != null) 'doctorId': '$_doctorId',
    },
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _date = widget.date;
    _status = widget.status;
    _page = _load();
    _doctors = ApiService.auth.api.json('GET', '/admin/doctors');
    _schedulePoll();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _schedulePoll();
    if (_foreground) unawaited(_silentPoll());
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!mounted || !_foreground) return;
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted &&
          _foreground &&
          ModalRoute.of(context)?.isCurrent != false) {
        unawaited(_silentPoll());
      }
    });
  }

  Future<void> _silentPoll() async {
    if (!mounted || _polling || !ApiService.auth.hasSession) return;
    final epoch = ApiService.auth.navigationEpoch;
    final date = _date, status = _status, doctorId = _doctorId, offset = _offset;
    _polling = true;
    try {
      final fresh = await _load();
      if (!mounted ||
          !ApiService.auth.hasSession ||
          ApiService.auth.navigationEpoch != epoch ||
          date != _date ||
          status != _status ||
          doctorId != _doctorId ||
          offset != _offset) {
        return;
      }
      setState(() {
        _page = Future<dynamic>.value(fresh);
      });
    } catch (_) {
      // Keep current list on transient background poll failure.
    } finally {
      _polling = false;
    }
  }

  void _reload({int? offset}) {
    setState(() {
      if (offset != null) _offset = offset;
      _page = _load()..ignore();
    });
  }

  Future<void> _refresh() async {
    final future = _load();
    setState(() {
      _page = future..ignore();
    });
    try {
      await future;
    } catch (_) {
      // Handled by FutureBuilder.
    }
  }

  // Giữ ngày đang lọc để khi đổi trang vẫn tra đúng khoảng khám.
  Future<void> _pick() async {
    final now = clinicNow();
    final date = await showDatePicker(
      context: context,
      initialDate: _date == null
          ? DateTime(now.year, now.month, now.day)
          : DateTime.parse(_date!),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (!mounted || date == null) return;
    _date = bookingDate(date);
    _reload(offset: 0);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: adminBackground,
    appBar: adminAppBar(
      'Lịch khám phòng khám',
      actions: [
        IconButton(
          tooltip: 'Làm mới danh sách',
          onPressed: _reload,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: AdminContentWidth(
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(
          key: ValueKey(_offset),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
          SliverPadding(
            padding: adminPagePadding,
            sliver: SliverToBoxAdapter(
              child: AdminSection(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: ClinicTextField(
                      controller: _lookup,
                      onSubmitted: (_) => _openId(),
                      onChanged: (_) {
                        if (_invalidId != null)
                          setState(() => _invalidId = null);
                      },
                      decoration: adminInput.copyWith(
                        labelText: 'Mở theo mã lịch',
                        hintText: '#110',
                        errorText: _invalidId,
                        suffixIcon: IconButton(
                          tooltip: 'Mở lịch',
                          icon: const Icon(Icons.arrow_forward),
                          onPressed: _openId,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Trạng thái áp dụng cho cả lịch khám lần đầu và tái khám.',
                  ),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton(
                        onPressed: _pick,
                        child: Text(
                          _date?.split('-').reversed.join('/') ?? 'Chọn ngày',
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          _date = bookingDate(clinicNow());
                          _reload(offset: 0);
                        },
                        child: const Text('Hôm nay'),
                      ),
                      if (_date != null)
                        TextButton(
                          onPressed: () {
                            _date = null;
                            _reload(offset: 0);
                          },
                          child: const Text('Tất cả ngày'),
                        ),
                      const Text(
                        'Giờ Việt Nam',
                        style: TextStyle(color: adminMuted),
                      ),
                    ],
                  ),
                  FutureBuilder(
                    future: _doctors,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return TextButton(
                          onPressed: () {
                            final future = ApiService.auth.api.json(
                              'GET',
                              '/admin/doctors',
                            );
                            setState(() {
                              _doctors = future..ignore();
                            });
                          },
                          child: const Text('Thử lại danh sách bác sĩ'),
                        );
                      }
                      final doctors = snapshot.data as List? ?? const [];
                      return DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          value: _doctorId,
                          isExpanded: true,
                          hint: Text(
                            snapshot.hasData
                                ? 'Tất cả bác sĩ'
                                : 'Đang tải bác sĩ…',
                          ),
                          items: [
                            const DropdownMenuItem(
                              child: Text('Tất cả bác sĩ'),
                            ),
                            for (final doctor in doctors)
                              DropdownMenuItem<int>(
                                value: doctor['id'] as int,
                                child: Text(
                                  'BS-${doctor['id']} · ${doctor['name']}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: snapshot.hasData
                              ? (value) {
                                  _doctorId = value;
                                  _reload(offset: 0);
                                }
                              : null,
                        ),
                      );
                    },
                  ),
                  const Divider(height: 1, color: adminBorder),
                  DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: _status,
                      isExpanded: true,
                      hint: const Text('Tất cả trạng thái'),
                      items: [
                        const DropdownMenuItem(
                          child: Text('Tất cả trạng thái'),
                        ),
                        for (final status in [0, 1, 2, 3, 4, 5, 6, 7, -1, -2])
                          DropdownMenuItem(
                            value: status,
                            child: Text(appointmentStatus(status)),
                          ),
                      ],
                      onChanged: (value) {
                        _status = value;
                        _reload(offset: 0);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          _AdminPage(
            page: _page,
            offset: _offset,
            reload: () => _reload(),
            changePage: (offset) => _reload(offset: offset),
            buildRow: (row) => _AdminRecordRow(
              title: row['patientName']?.toString() ?? 'Bệnh nhân chưa rõ',
              details: [
                '#${row['id']}  ${_schedule(row)}',
                row['doctorName']?.toString() ?? 'Chưa phân công',
              ],
              status: ClinicStatus.appointment(
                (row['workflowStatus'] ?? row['confirmCondition']) as int,
                source: row['cancelSource'],
                care: row['care'],
              ),
              onTap: () async {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => _appointment(row['id'] as int),
                  ),
                );
                if (mounted) _reload();
              },
            ),
          ),
        ],
      ),
      ),
    ),
  );
}

class _AdminPage extends StatelessWidget {
  final Future<dynamic> page;
  final int offset;
  final VoidCallback reload;
  final ValueChanged<int> changePage;
  final Widget Function(Map row) buildRow;
  const _AdminPage({
    required this.page,
    required this.offset,
    required this.reload,
    required this.changePage,
    required this.buildRow,
  });

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: page,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CircularProgressIndicator(color: adminTeal)),
        );
      }
      if (snapshot.hasError) {
        return SliverFillRemaining(
          hasScrollBody: false,
          child: ApiErrorPanel(
            message: apiErrorText(snapshot.error!),
            retry: reload,
          ),
        );
      }
      final rows = snapshot.data['rows'] as List;
      return SliverMainAxisGroup(
        slivers: [
          if (rows.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: Text('Không có dữ liệu phù hợp.')),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              sliver: SliverList.separated(
                itemCount: rows.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, index) => buildRow(rows[index] as Map),
              ),
            ),
          if (offset > 0 || snapshot.data['hasMore'] == true)
            SliverToBoxAdapter(
              child: Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton(
                    onPressed: offset == 0
                        ? null
                        : () => changePage(offset - 50),
                    child: const Text('Trang trước'),
                  ),
                  TextButton(
                    onPressed: snapshot.data['hasMore'] == true
                        ? () => changePage(offset + 50)
                        : null,
                    child: const Text('Trang sau'),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _AdminRecordRow extends StatelessWidget {
  final String title;
  final List<String> details;
  final Widget status;
  final VoidCallback onTap;

  const _AdminRecordRow({
    required this.title,
    required this.details,
    required this.status,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => AdminSurface(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: adminTitle(context)),
                const SizedBox(height: 4),
                for (final line in details)
                  Text(line, style: TextStyle(color: adminMuted)),
                const SizedBox(height: 8),
                status,
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.chevron_right, color: adminMuted, size: 20),
        ],
      ),
    ),
  );
}

class _AdminRecord extends StatefulWidget {
  final String title, path;
  final Map<String, Object?> Function(Map row) fields;
  const _AdminRecord({
    required this.title,
    required this.path,
    required this.fields,
  });

  @override
  State<_AdminRecord> createState() => _AdminRecordState();
}

class _AdminRecordState extends State<_AdminRecord>
    with WidgetsBindingObserver {
  late Future<dynamic> _record;
  bool _foreground = true;
  bool _polling = false;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _record = ApiService.auth.api.json('GET', widget.path);
    _schedulePoll();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _schedulePoll();
    if (_foreground) unawaited(_silentPoll());
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!mounted || !_foreground) return;
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted &&
          _foreground &&
          ModalRoute.of(context)?.isCurrent != false) {
        unawaited(_silentPoll());
      }
    });
  }

  Future<void> _silentPoll() async {
    if (!mounted || _polling || !ApiService.auth.hasSession) return;
    final epoch = ApiService.auth.navigationEpoch;
    _polling = true;
    try {
      final fresh = await ApiService.auth.api.json('GET', widget.path);
      if (!mounted ||
          !ApiService.auth.hasSession ||
          ApiService.auth.navigationEpoch != epoch) {
        return;
      }
      setState(() {
        _record = Future<dynamic>.value(fresh);
      });
    } catch (_) {
      // Keep last rendered record on transient poll error.
    } finally {
      _polling = false;
    }
  }

  void _reload() {
    final record = ApiService.auth.api.json('GET', widget.path);
    record.ignore();
    setState(() {
      _record = record;
    });
  }

  Future<void> _refresh() async {
    final record = ApiService.auth.api.json('GET', widget.path);
    setState(() {
      _record = record..ignore();
    });
    try {
      await record;
    } catch (_) {
      // Handled by FutureBuilder.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: adminBackground,
    appBar: adminAppBar(
      widget.title,
      actions: [
        IconButton(
          tooltip: 'Làm mới',
          onPressed: _reload,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: AdminContentWidth(
      maxWidth: 820,
      child: FutureBuilder(
        future: _record,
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
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: adminPagePadding,
              children: [
                AdminSection(
                  children: [
                    for (final field
                        in widget.fields(snapshot.data as Map).entries)
                      AdminFact(field.key, field.value),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
