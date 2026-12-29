import '../../widgets/doctor_leave.dart';
import '../../widgets/doctor_surface.dart';
import 'package:flutter/material.dart';
import '../../services/api_service.dart';
import '../../widgets/api_error.dart';
import '../../widgets/schedule_day_strip.dart';

class ClinicShiftScreen extends StatefulWidget {
  final Future<Map<String, dynamic>> Function()? load;
  final Future<void> Function(String, String)? save;
  final Future<void> Function(int)? cancel;
  const ClinicShiftScreen({super.key, this.load, this.save, this.cancel});
  @override
  State<ClinicShiftScreen> createState() => _ClinicShiftState();
}

class _ClinicShiftState extends State<ClinicShiftScreen>
    with WidgetsBindingObserver {
  Map<String, dynamic>? _data;
  String? _error, _day;
  String _period = 'morning';
  bool _busy = false, _loading = true;
  int _request = 0;
  bool _showAll = false;
  final _registrationKey = GlobalKey();
  List<Map<String, dynamic>> get _assignments =>
      (_data?['assignments'] as List? ?? [])
          .map((a) => Map<String, dynamic>.from(a as Map))
          .toList();
  List<Map<String, dynamic>> _own(String day) => _assignments
      .where(
        (a) =>
            a['clinicManaged'] == true &&
            a['status'] == 'ACTIVE' &&
            a['date'] == day,
      )
      .toList();
  Map get _policy => _data?['policy'] as Map? ?? {};
  int get _max => (_policy['maxDoctors'] as num?)?.toInt() ?? 3;
  List<Map<String, dynamic>> get _periods =>
      (_policy['periods'] as List? ??
              [
                {
                  'id': 'morning',
                  'label': 'Sáng',
                  'start': '08:00',
                  'end': '12:00',
                },
                {
                  'id': 'afternoon',
                  'label': 'Chiều',
                  'start': '13:00',
                  'end': '17:00',
                },
              ])
          .map((p) => Map<String, dynamic>.from(p as Map))
          .toList();
  List<String> get _days => (_data?['days'] as List? ?? []).cast<String>();
  int _count(String day) {
    for (final row in _data?['roster'] as List? ?? []) {
      if (row['date'] == day) return (row['count'] as num).toInt();
    }
    return 0;
  }

  bool _closed(String day) =>
      !((_policy['weekdays'] as List?) ?? [1, 2, 3, 4, 5]).contains(
        DateTime.parse(day).weekday,
      );
  bool _full(String day) => _count(day) >= _max && _own(day).isEmpty;
  String _status(String day) => _closed(day)
      ? 'Đóng cửa'
      : _own(day).isNotEmpty
      ? 'Đã đăng ký'
      : _full(day)
      ? 'Đã đủ'
      : 'Còn chỗ';
  Map? _registrationOption(String day, String period) {
    for (final row in _data?['registration'] as List? ?? []) {
      if (row['date'] == day) return row['periods']?[period] as Map?;
    }
    return null;
  }

  bool _allowed(String day, String period) {
    final option = _registrationOption(day, period);
    if (option != null) return option['allowed'] == true;
    if (_closed(day) || _full(day)) return false;
    final wanted = _periods.where((p) => period == 'all' || p['id'] == period);
    return wanted.isNotEmpty &&
        wanted.every(
          (p) =>
              _own(day).any((a) => a['type'] == p['id']) ||
              DateTime.parse(
                '${day}T${p['start']}:00+07:00',
              ).isAfter(DateTime.now()),
        );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _load();
  }

  // Tách ngày đang xem khỏi thao tác đăng ký để đổi ngày không ghi ca.
  void _selectDay(String day) {
    _day = day;
    final own = _own(day);
    _period = own.length >= 2
        ? 'all'
        : own.isNotEmpty
        ? own.first['type'] as String
        : 'morning';
    if (!_allowed(day, _period) && _allowed(day, 'afternoon'))
      _period = 'afternoon';
  }

  // Đồng bộ ca của bác sĩ và số người đã đăng ký mỗi ngày.
  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final value = await (widget.load ?? ApiService.clinicShifts)();
      if (mounted && request == _request)
        setState(() {
          _data = value;
          if (_day == null || !_days.contains(_day)) {
            final initial = _days.where((d) => !_closed(d));
            if (_days.isNotEmpty)
              _selectDay(initial.isEmpty ? _days.first : initial.first);
          }
        });
    } catch (e) {
      if (mounted && request == _request)
        setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  // Tải lại quyền đăng ký sau thao tác vì người khác cũng có thể vừa đổi ca.
  Future<void> _act(Future<void> Function() action) async {
    if (_busy || _loading) return;
    setState(() => _busy = true);
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(apiErrorText(e))));
        await _load();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Yêu cầu xác nhận trước khi gửi lệnh hủy ca đã đăng ký.
  Future<void> _cancel(Map<String, dynamic> a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Hủy ca này?'),
        content: Text(
          '${scheduleDate(a['date'])} · ${a['start']}–${a['end']}\nCa có lịch giữ chỗ sẽ được giữ nguyên.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Giữ ca'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(c).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Xác nhận hủy'),
          ),
        ],
      ),
    );
    if (ok == true && mounted)
      await _act(
        () => widget.cancel != null
            ? widget.cancel!(a['id'] as int)
            : ApiService.cancelClinicShift(a['id'] as int),
      );
  }

  Widget _mine() {
    final ended = _assignments
        .where(
          (a) =>
              a['clinicManaged'] == true &&
              a['status'] == 'ACTIVE' &&
              leaveLabel(a) == 'Đã kết thúc',
        )
        .toList();
    final own =
        _assignments
            .where(
              (a) =>
                  a['clinicManaged'] == true &&
                  a['status'] == 'ACTIVE' &&
                  DateTime.parse(
                    '${a['date']}T${a['end']}:00+07:00',
                  ).isAfter(DateTime.now()),
            )
            .toList()
          ..sort(
            (a, b) => '${a['date']} ${a['start']}'.compareTo(
              '${b['date']} ${b['start']}',
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Ca của tôi', style: Theme.of(context).textTheme.titleLarge),
        const Text('Sắp tới · giờ Việt Nam'),
        if (own.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Bạn chưa có ca sắp tới.'),
          ),
        for (final a in (_showAll ? own : own.take(2)))
          Card(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${scheduleDate(a['date'])} · ${leaveLabel(a)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${a['type'] == 'morning' ? 'Sáng' : 'Chiều'} · ${a['start']}–${a['end']}',
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton.icon(
                        key: ValueKey('manage-${a['id']}'),
                        onPressed: a['leaveState'] != null || _busy || _loading
                            ? null
                            : () {
                                setState(() => _selectDay(a['date']));
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  final target =
                                      _registrationKey.currentContext;
                                  if (mounted && target != null)
                                    Scrollable.ensureVisible(
                                      target,
                                      duration: const Duration(
                                        milliseconds: 200,
                                      ),
                                    );
                                });
                              },
                        icon: const Icon(Icons.edit_calendar),
                        label: const Text('Đổi buổi làm'),
                      ),
                      TextButton.icon(
                        key: ValueKey('cancel-${a['id']}'),
                        style: TextButton.styleFrom(
                          foregroundColor: Theme.of(context).colorScheme.error,
                        ),
                        onPressed: a['leaveState'] != null || _busy || _loading
                            ? null
                            : () => _cancel(a),
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Hủy ca'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (ended.isNotEmpty)
          ExpansionTile(
            title: const Text('Ca đã kết thúc'),
            children: [
              for (final a in ended)
                ListTile(
                  title: Text(
                    "${scheduleDate(a['date'])} · ${a['start']}–${a['end']}",
                  ),
                  subtitle: Text(
                    a['leaveState'] == 'APPROVED' ? 'Đã nghỉ' : 'Đã kết thúc',
                  ),
                ),
            ],
          ),
        if (own.length > 2)
          TextButton(
            onPressed: () => setState(() => _showAll = !_showAll),
            child: Text(
              _showAll ? 'Thu gọn ca của tôi' : 'Xem thêm ${own.length - 2} ca',
            ),
          ),
      ],
    );
  }

  Widget _registration() {
    final day = _day;
    return Column(
      key: _registrationKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Đăng ký ca', style: Theme.of(context).textTheme.titleLarge),
        ScheduleDayStrip(
          keyPrefix: 'shift-day',
          days: _days,
          selected: day ?? '',
          onChanged: _busy || _loading
              ? null
              : (d) => setState(() => _selectDay(d)),
          status: (d) =>
              _closed(d) ? 'Đóng cửa' : '${_count(d)}/$_max · ${_status(d)}',
        ),
        if (day != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    scheduleDate(day),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    _closed(day)
                        ? 'Đóng cửa'
                        : '${_status(day)} · ${_count(day)}/$_max bác sĩ',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _full(day)
                          ? Theme.of(context).colorScheme.error
                          : null,
                    ),
                  ),
                  if (!_closed(day) &&
                      _count(day) <
                          ((_policy['minDoctors'] as num?)?.toInt() ?? 2))
                    const Text(
                      'Chưa đủ 2 bác sĩ trong ngày.',
                      style: TextStyle(color: Colors.deepOrange),
                    ),
                  if (_full(day))
                    const Text('Ngày này đã đủ bác sĩ. Hãy chọn ngày khác.'),
                  if (!_closed(day)) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final p in [
                          ..._periods,
                          {
                            'id': 'all',
                            'label': 'Cả ngày',
                            'start': _periods.first['start'],
                            'end': _periods.last['end'],
                          },
                        ])
                          ChoiceChip(
                            key: ValueKey('shift-period-${p['id']}'),
                            selected: _period == p['id'],
                            label: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(p['label'] as String),
                                if (p['id'] == 'all')
                                  for (final period in _periods)
                                    Text(
                                      '${period['start']}–${period['end']}',
                                      maxLines: 2,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.labelSmall,
                                    )
                                else
                                  Text(
                                    '${p['start']}–${p['end']}',
                                    maxLines: 2,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.labelSmall,
                                  ),
                              ],
                            ),
                            onSelected:
                                _busy || _loading || !_allowed(day, p['id'])
                                ? null
                                : (_) => setState(() => _period = p['id']),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const ValueKey('save-shift'),
                        onPressed: _busy || _loading || !_allowed(day, _period)
                            ? null
                            : () => _act(
                                () => widget.save != null
                                    ? widget.save!(day, _period)
                                    : ApiService.saveClinicShift(day, _period),
                              ),
                        child: Text(
                          _busy
                              ? 'Đang lưu…'
                              : _full(day)
                              ? 'Đã đủ $_max/$_max bác sĩ'
                              : _own(day).isEmpty
                              ? 'Đăng ký ca'
                              : 'Lưu thay đổi',
                        ),
                      ),
                    ),
                    if (!_full(day) && !_allowed(day, _period))
                      Text(
                        (_registrationOption(day, _period)?['reason']
                                as String?) ??
                            'Buổi đã bắt đầu không thể đăng ký thêm. Chọn buổi hoặc ngày khác.',
                      ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Ca làm'),
      actions: [
        TextButton(
          onPressed: () async {
            await Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => myLeave()),
            );
            if (mounted) await _load();
          },
          child: const Text('Nghỉ ca'),
        ),
        IconButton(
          tooltip: 'Làm mới ca',
          onPressed: _busy || _loading ? null : _load,
          icon: const DoctorIcon('refresh'),
        ),
      ],
    ),
    body: SafeArea(
      child: _error != null
          ? ApiErrorPanel(message: _error!, retry: _load)
          : _data == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    key: const ValueKey('shift-scroll'),
                    padding: const EdgeInsets.all(16),
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      if (_busy || _loading) const LinearProgressIndicator(),
                      _mine(),
                      const SizedBox(height: 16),
                      _registration(),
                      ExpansionTile(
                        title: const Text('Quy định ca làm'),
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              'Thứ Hai–thứ Sáu · giờ Việt Nam\n${_periods.map((p) => '${p['start']}–${p['end']}').join(' và ')}\n7 ngày lịch gồm hôm nay. Mục tiêu 2–3 bác sĩ/ngày. Nghỉ trưa giữa hai buổi. Không đổi/hủy ca đang có lịch giữ chỗ. Mỗi lượt khám 15 phút.',
                            ),
                          ),
                        ],
                      ),
                      if (_assignments.any((a) => a['clinicManaged'] != true))
                        ExpansionTile(
                          title: const Text('Ca cũ · chỉ đọc'),
                          subtitle: const Text('Dành cho lịch đã có'),
                          children: [
                            for (final a in _assignments.where(
                              (a) => a['clinicManaged'] != true,
                            ))
                              ListTile(
                                title: Text(
                                  '${scheduleDate(a['date'])} · ${a['start']}–${a['end']}',
                                ),
                                subtitle: Text(a['status'].toString()),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
    ),
  );
}

String leaveLabel(Map a) {
  final end = DateTime.tryParse("${a['date']}T${a['end']}:00+07:00");
  if (end != null && !end.isAfter(DateTime.now())) return 'Đã kết thúc';
  if (a['leaveState'] == 'APPROVED') return 'Đã nghỉ';
  if (a['leaveState'] == 'PENDING') {
    return a['leaveKind'] == 'URGENT'
        ? 'Tạm ngừng nhận lịch'
        : 'Chờ duyệt nghỉ';
  }
  return 'Đã đăng ký · Đang hoạt động';
}
