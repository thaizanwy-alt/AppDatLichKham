import 'dart:async';
import '../../widgets/admin_coordination.dart';
import 'package:flutter/material.dart';

import '../../services/api_client.dart';
import '../../services/api_service.dart';
import '../../models/booking_availability.dart';
import '../../models/booking_time.dart';
import '../../widgets/api_error.dart';
import 'admin_doctors_screen.dart';
import 'admin_image_research_screen.dart';
import 'admin_records_screen.dart';
import 'admin_surface.dart';

class AdminMainScreen extends StatefulWidget {
  const AdminMainScreen({super.key});

  @override
  State<AdminMainScreen> createState() => _AdminMainScreenState();
}

class _AdminMainScreenState extends State<AdminMainScreen>
    with WidgetsBindingObserver {
  Map? _data;
  Object? _error;
  bool _loading = true;
  bool _foreground = true;
  bool _polling = false;
  int _request = 0;
  Timer? _pollTimer;
  String? _date;

  Future<dynamic> _fetchSummary() => ApiService.auth.api.json(
    'GET',
    '/admin/summary',
    query: _date == null ? null : {'date': _date!},
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedulePoll();
    unawaited(_load());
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
    if (_foreground) unawaited(_load(silent: _data != null));
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!mounted || !_foreground) return;
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted &&
          _foreground &&
          ModalRoute.of(context)?.isCurrent != false) {
        unawaited(_load(silent: true));
      }
    });
  }

  Future<void> _load({bool silent = false}) async {
    if (!mounted) return;
    if (silent && (_loading || _polling)) return;
    final auth = ApiService.auth;
    if (!auth.hasSession) return;
    final epoch = auth.navigationEpoch;
    final request = ++_request;
    if (silent) {
      _polling = true;
    } else {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final result = await _fetchSummary();
      if (!mounted ||
          request != _request ||
          !auth.hasSession ||
          auth.navigationEpoch != epoch) {
        return;
      }
      setState(() {
        _data = result as Map?;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      if (!silent) {
        setState(() {
          _data = null;
          _error = error;
          _loading = false;
        });
      }
    } finally {
      if (silent) _polling = false;
    }
  }

  void _reload() => unawaited(_load());

  // Dùng ngày vừa chọn để tải lại tổng quan theo cùng mốc lọc.
  Future<void> _pickDate() async {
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
    _reload();
  }

  // Làm mới số liệu khi quay về từ danh sách có thao tác quản lý.
  Future<void> _open(Widget screen) async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => screen));
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _loading;
    final data = waiting || _error != null ? null : _data;
    final today = bookingDate(clinicNow());
    final date = data?['date'] as String? ?? _date ?? today;
    final dayLabel = date.split('-').reversed.join('/');
    final statuses = data?['statuses'] as List? ?? const [];
    final type = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: adminBackground,
      body: AdminContentWidth(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: adminPagePadding,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Tổng quan Admin',
                          style: type.titleLarge?.copyWith(
                            color: adminInk,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Làm mới tổng quan',
                        onPressed: _loading ? null : _reload,
                        icon: const Icon(Icons.refresh),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _pickDate,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: adminTeal,
                      side: const BorderSide(color: adminBorder),
                      backgroundColor: Colors.white,
                      alignment: Alignment.centerLeft,
                    ),
                    icon: const Icon(Icons.calendar_today_outlined, size: 16),
                    label: Text('$dayLabel (giờ Việt Nam)'),
                  ),
                  const SizedBox(height: 10),
                  if (waiting) const LinearProgressIndicator(color: adminTeal),
                  if (_error != null)
                    ApiErrorPanel(
                      message: apiErrorText(_error!),
                      retry: _reload,
                    ),
                  _OverviewTile(
                    icon: Icons.calendar_month_outlined,
                    label: date == today
                        ? 'Lịch khám hôm nay'
                        : 'Lịch khám ngày đã chọn',
                    count: data?['appointments']?.toString(),
                    featured: true,
                    onTap: () => _open(AdminAppointmentsScreen(date: date)),
                  ),
                  if (data != null) ...[
                    const SizedBox(height: 8),
                    if (statuses.isEmpty)
                      Text(
                        'Chưa có lịch trong ngày này.',
                        style: type.bodyMedium?.copyWith(color: adminMuted),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final row in statuses)
                            ActionChip(
                              backgroundColor: Colors.white,
                              label: Text(
                                '${appointmentStatus(row['status'] as int)} (${row['count']})',
                              ),
                              onPressed: () => _open(
                                AdminAppointmentsScreen(
                                  date: date,
                                  status: row['status'] as int,
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      const gap = 12.0;
                      final useColumns =
                          constraints.maxWidth >= 320 &&
                          MediaQuery.textScalerOf(context).scale(16) <= 20;
                      final width = useColumns
                          ? (constraints.maxWidth - gap) / 2
                          : constraints.maxWidth;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          SizedBox(
                            width: width,
                            child: _OverviewTile(
                              icon: Icons.medical_services_outlined,
                              label: 'Bác sĩ',
                              count: data?['doctors']?.toString(),
                              onTap: () => _open(const AdminDoctorsScreen()),
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _OverviewTile(
                              icon: Icons.people_outline,
                              label: 'Bệnh nhân',
                              count: data?['patients']?.toString(),
                              onTap: () => _open(const AdminPatientsScreen()),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 20),
          AdminSurface(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.event_busy),
                  title: const Text('Yêu cầu nghỉ'),
                  onTap: () => _open(const LeaveQueue()),
                ),
                ListTile(
                  leading: const Icon(Icons.swap_horiz),
                  title: const Text('Điều phối lịch'),
                  onTap: () => _open(queue()),
                ),
                ListTile(
                  textColor: adminInk,
                  iconColor: adminMuted,
                  leading: const Icon(Icons.date_range_outlined),
                  title: const Text('Tất cả lịch khám'),
                  onTap: () => _open(const AdminAppointmentsScreen()),
                ),
                const Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: adminBorder,
                ),
                ListTile(
                  textColor: adminInk,
                  iconColor: adminMuted,
                  leading: const Icon(Icons.science_outlined),
                  title: const Text('AI ảnh nghiên cứu'),
                  onTap: () =>
                      _open(AdminImageResearchScreen(api: ApiService.auth.api)),
                ),
                const Divider(
                  height: 1,
                  indent: 16,
                  endIndent: 16,
                  color: adminBorder,
                ),
                ListTile(
                  textColor: adminInk,
                  iconColor: adminMuted,
                  leading: const Icon(Icons.manage_accounts_outlined),
                  title: const Text('Tài khoản của tôi'),
                  onTap: () => _open(const AdminAccountScreen()),
                ),
              ],
            ),
          ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OverviewTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? count;
  final bool featured;
  final VoidCallback onTap;

  const _OverviewTile({
    required this.icon,
    required this.label,
    required this.count,
    this.featured = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    final marker = DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFE3F2EF),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Icon(icon, size: 20, color: adminTeal),
      ),
    );
    const arrow = Icon(Icons.chevron_right, size: 20, color: adminMuted);
    final metric = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: adminTitle(context)),
        if (count case final value?)
          Text(
            value,
            style: type.headlineSmall?.copyWith(
              color: featured ? adminTeal : adminInk,
              fontWeight: FontWeight.w800,
              height: 1.12,
            ),
          ),
      ],
    );
    return AdminSurface(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: featured
            ? Row(
                children: [
                  marker,
                  const SizedBox(width: 12),
                  Expanded(child: metric),
                  arrow,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [marker, arrow],
                  ),
                  const SizedBox(height: 8),
                  metric,
                ],
              ),
      ),
    );
  }
}

class AdminAccountScreen extends StatefulWidget {
  const AdminAccountScreen({super.key});

  @override
  State<AdminAccountScreen> createState() => _AdminAccountScreenState();
}

class _AdminAccountScreenState extends State<AdminAccountScreen> {
  final _form = GlobalKey<FormState>();
  final _login = TextEditingController();
  final _current = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  String? _loadedLogin;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loadedLogin = null;
      _error = null;
    });
    try {
      final data = await ApiService.auth.api.json('GET', '/auth/admin-account');
      if (!mounted) return;
      setState(() {
        _loadedLogin = data['login'] as String;
        _login.text = _loadedLogin!;
      });
    } catch (error) {
      if (mounted) setState(() => _error = apiErrorText(error));
    }
  }

  // Chỉ gửi thay đổi đăng nhập sau khi biểu mẫu tài khoản quản trị hợp lệ.
  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    final auth = ApiService.auth;
    final epoch = auth.navigationEpoch;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await auth.api.json(
        'PATCH',
        '/auth/admin-account',
        body: {
          'currentPassword': _current.text,
          if (_login.text.trim().toLowerCase() != _loadedLogin)
            'login': _login.text.trim(),
          if (_password.text.isNotEmpty) ...{
            'newPassword': _password.text,
            'confirmPassword': _confirm.text,
          },
        },
      );
      if (auth.navigationEpoch == epoch && auth.hasSession) await auth.logout();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = switch (error) {
          ApiFailure(status: 403) => 'Mật khẩu hiện tại không đúng.',
          ApiFailure(status: 409) => 'Tên đăng nhập đã được sử dụng.',
          _ => apiErrorText(error),
        };
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    for (final controller in [_login, _current, _password, _confirm]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: adminBackground,
    appBar: adminAppBar('Tài khoản của tôi'),
    body: _loadedLogin == null
        ? _error == null
              ? const Center(child: CircularProgressIndicator())
              : ApiErrorPanel(message: _error!, retry: _load)
        : Form(
            key: _form,
            child: ListView(
              padding: adminPagePadding,
              children: [
                AdminSection(
                  title: 'Thông tin đăng nhập',
                  children: [
                    const Text(
                      'Sau khi lưu, hãy đăng nhập lại bằng thông tin mới.',
                      style: TextStyle(color: adminMuted),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _login,
                      enabled: !_busy,
                      decoration: adminInput.copyWith(
                        labelText: 'Tên đăng nhập',
                      ),
                      validator: (value) {
                        final login = value!.trim();
                        if (login.toLowerCase() == _loadedLogin) return null;
                        return RegExp(
                              r'^[a-zA-Z0-9_+@.\-]{3,100}$',
                            ).hasMatch(login)
                            ? null
                            : 'Tên đăng nhập cần 3–100 ký tự hợp lệ.';
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _current,
                      enabled: !_busy,
                      obscureText: true,
                      decoration: adminInput.copyWith(
                        labelText: 'Mật khẩu hiện tại',
                      ),
                      validator: (value) =>
                          value!.isEmpty ? 'Nhập mật khẩu hiện tại.' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _password,
                      enabled: !_busy,
                      obscureText: true,
                      decoration: adminInput.copyWith(
                        labelText: 'Mật khẩu mới',
                      ),
                      validator: (value) {
                        if (value!.isEmpty) {
                          return _login.text.trim().toLowerCase() ==
                                  _loadedLogin
                              ? 'Nhập mật khẩu mới hoặc đổi tên đăng nhập.'
                              : null;
                        }
                        return value.length >= 12 && value.length <= 128
                            ? null
                            : 'Mật khẩu mới cần 12–128 ký tự.';
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _confirm,
                      enabled: !_busy,
                      obscureText: true,
                      decoration: adminInput.copyWith(
                        labelText: 'Xác nhận mật khẩu mới',
                      ),
                      validator: (value) => value == _password.text
                          ? null
                          : 'Mật khẩu không khớp.',
                    ),
                    if (_error case final String error) Text(error),
                    const SizedBox(height: 16),
                    FilledButton(
                      style: adminPrimaryButton,
                      onPressed: _busy ? null : _save,
                      child: const Text('Lưu thay đổi'),
                    ),
                  ],
                ),
              ],
            ),
          ),
  );
}
