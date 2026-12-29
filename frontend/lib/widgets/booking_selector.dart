import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/booking_availability.dart';
import '../models/booking_time.dart';
import '../models/doctor_model.dart';
import '../services/api_service.dart';
import 'api_error.dart';
import 'schedule_day_strip.dart';
import 'patient_surface.dart';

typedef AvailabilityLoader =
    Future<Map<String, dynamic>> Function(
      String date, {
      int? excludeAppointmentId,
    });

class BookingSelector extends StatefulWidget {
  final BookingChoice? initial;
  final int? excludeAppointmentId;
  final AvailabilityLoader? load;
  final int? preferredDoctorId;
  final String? preferredSpecialty;
  final DateTime? suggestedDay;
  final bool onlyActiveDoctors;
  const BookingSelector({
    super.key,
    this.initial,
    this.excludeAppointmentId,
    this.load,
    this.preferredDoctorId,
    this.preferredSpecialty,
    this.suggestedDay,
    this.onlyActiveDoctors = false,
  });
  @override
  State<BookingSelector> createState() => _BookingSelectorState();
}

class _BookingSelectorState extends State<BookingSelector> {
  late DateTime _day;
  BookingChoice? _choice;
  BookingAvailability? _data;
  int? _doctor;
  String _period = 'morning';
  bool _byDoctor = false, _loading = true, _confirming = false;
  late bool _specialtyOnly;
  String? _error, _notice;
  int _request = 0;
  final _cards = <int, GlobalKey>{};
  void _revealDoctor() {
    final id = _doctor;
    if (id == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || id != _doctor) return;
      final card = _cards[id]?.currentContext;
      if (card == null) return;
      final position = Scrollable.maybeOf(
        card,
        axis: Axis.horizontal,
      )?.position;
      final box = card.findRenderObject();
      if (position == null ||
          position.isScrollingNotifier.value ||
          box == null ||
          !box.attached) {
        return;
      }
      // Only the horizontal strip may move, never the form or keyboard focus.
      position.ensureVisible(box, alignment: .5);
    });
  }

  DateTime get _today {
    final n = clinicNow();
    return DateTime(n.year, n.month, n.day);
  }

  @override
  void initState() {
    super.initState();
    _day =
        widget.initial?.day ??
        widget.suggestedDay ??
        _today.add(const Duration(days: 1));
    if (_day.isBefore(_today)) _day = _today;
    if (_day.isAfter(_today.add(const Duration(days: 6)))) {
      _day = _today;
      _notice =
          'Đề nghị ngoài cửa sổ 7 ngày đang mở. Hãy chọn giờ hiện có; app sẽ nhắc nếu ngoài khoảng đề nghị.';
    }
    _choice = widget.initial;
    if (_choice != null && bookingDate(_choice!.day) != bookingDate(_day))
      _choice = null;
    _doctor = _choice?.doctorId ?? widget.preferredDoctorId;
    _byDoctor = widget.preferredDoctorId != null;
    _specialtyOnly = widget.preferredSpecialty != null && _choice == null;
    if (_choice != null)
      _period = _choice!.time.compareTo('12:00') < 0 ? 'morning' : 'afternoon';
    _load();
  }

  bool _matchesSpecialty(Map<String, dynamic> doctor) =>
      !_specialtyOnly ||
      (doctor['specialty'] as String?)?.trim().toLowerCase() ==
          widget.preferredSpecialty?.trim().toLowerCase();

  Map<String, dynamic>? get _selectedDoctor {
    for (final d in _data?.doctors ?? <Map<String, dynamic>>[]) {
      if (d['id'] == _doctor) return d;
    }
    return null;
  }

  bool _hasFree(BookingAvailability data, String period, {int? doctor}) => data
      .doctors
      .where(
        (d) => _matchesSpecialty(d) && (doctor == null || d['id'] == doctor),
      )
      .any(
        (d) => (d['slots'] as List).any(
          (s) =>
              s['status'] == 'free' &&
              data.visibleTime(s['time'], period, null, null),
        ),
      );
  void _preferAvailablePeriod(BookingAvailability data) {
    // Adjust the visible period only. Never pick a Doctor or a time for the user.
    if (_choice != null || _hasFree(data, _period, doctor: _doctor)) return;
    for (final period in ['morning', 'afternoon']) {
      if (_hasFree(data, period, doctor: _doctor)) {
        _period = period;
        return;
      }
    }
  }

  // Truy vấn khung giờ theo ngày từ máy chủ, không tự tạo chỗ trống ở thiết bị.
  Future<BookingAvailability> _fetch() async => BookingAvailability.fromJson(
    await (widget.load ?? ApiService.getAvailability)(
      bookingDate(_day),
      excludeAppointmentId: widget.excludeAppointmentId,
    ),
  );
  void _apply(BookingAvailability data) {
    if (widget.onlyActiveDoctors)
      data.doctors.removeWhere((d) => d['active'] != true);
    _data = data;
    if (_doctor != null && !data.doctors.any((d) => d['id'] == _doctor)) {
      _doctor = null;
      _notice =
          'Bác sĩ lần trước không hoạt động hoặc chưa có ca chuẩn khả dụng. Hãy chủ động chọn bác sĩ khác.';
    }
    if (_choice != null &&
        (!data.contains(_choice!) || _choice!.doctorId != _doctor)) {
      _choice = null;
      _notice =
          'Lựa chọn trước không còn hợp lệ. Vui lòng chọn lại bác sĩ và giờ khám.';
    }
    _preferAvailablePeriod(data);
    _revealDoctor();
    if (_doctor != null &&
        _doctor == widget.preferredDoctorId &&
        !_hasFree(data, 'morning', doctor: _doctor) &&
        !_hasFree(data, 'afternoon', doctor: _doctor)) {
      _notice ??=
          'Bác sĩ lần trước không còn giờ phù hợp ngày này. Đổi ngày hoặc chủ động chọn bác sĩ khác.';
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _fetch();
      if (mounted && request == _request) setState(() => _apply(data));
    } catch (e) {
      if (mounted && request == _request)
        setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  // Bỏ giờ không còn phù hợp mà không tự chọn giờ khác cho bệnh nhân.
  void _clearChoice(String message) {
    _notice = _choice != null ? message : null;
    _choice = null;
  }

  void _changeDay(String value) {
    if (value == bookingDate(_day)) return;
    setState(() {
      _clearChoice('Ngày đã đổi. Hãy chọn lại giờ khám.');
      _day = DateTime.parse(value);
      _data = null;
    });
    _load();
  }

  String _capacity(Map d, BookingAvailability data) {
    final slots = (d['slots'] as List).where(
      (s) => data.visibleTime(s['time'], _period, null, null),
    );
    final count = slots.where((s) => s['status'] == 'free').length;
    if (count > 0) return 'Còn $count khung giờ';
    return slots.every((s) => s['status'] == 'no_shift')
        ? 'Chưa có ca'
        : 'Hết chỗ';
  }

  void _selectDoctor(int id) {
    if (id == _doctor) return;
    setState(() {
      _clearChoice('Bác sĩ đã đổi. Hãy chọn lại giờ khám.');
      _doctor = id;
      _revealDoctor();
      if (_data != null) _preferAvailablePeriod(_data!);
    });
  }

  void _selectPeriod(String value) {
    if (value == _period) return;
    setState(() {
      _notice = null;
      _period = value;
      if (_choice != null &&
          !(_data?.visibleTime(_choice!.time, value, null, null) ?? false)) {
        _clearChoice('Buổi đã đổi. Hãy chọn lại giờ khám.');
      }
    });
  }

  Future<void> _calendar() async {
    final last = _today.add(const Duration(days: 6));
    final initial = _day.isBefore(_today)
        ? _today
        : _day.isAfter(last)
        ? last
        : _day;
    final day = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: _today,
      lastDate: last,
    );
    if (day != null && mounted) _changeDay(bookingDate(day));
  }

  // Trả lựa chọn cho form xem lại, thao tác này chưa giữ chỗ.
  Future<void> _confirm() async {
    final choice = _choice;
    if (choice == null || _loading || _confirming || _error != null) return;
    setState(() {
      _confirming = true;
      _error = null;
    });
    try {
      final data = await _fetch();
      if (!mounted) return;
      if (data.contains(choice) &&
          (!widget.onlyActiveDoctors ||
              data.doctors.any(
                (d) => d['id'] == choice.doctorId && d['active'] == true,
              ))) {
        Navigator.pop(context, choice);
        return;
      }
      setState(() {
        _choice = null;
        _apply(data);
        _notice = 'Lượt khám vừa hết chỗ hoặc đã qua. Vui lòng chọn lại.';
      });
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  Widget _dates() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              scheduleDate(bookingDate(_day)),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          IconButton(
            tooltip: 'Mở lịch 7 ngày',
            onPressed: _confirming ? null : _calendar,
            icon: const Icon(Icons.calendar_month),
          ),
        ],
      ),
      ScheduleDayStrip(
        days: List.generate(
          7,
          (i) => bookingDate(_today.add(Duration(days: i))),
        ),
        selected: bookingDate(_day),
        onChanged: _confirming ? null : _changeDay,
      ),
    ],
  );
  Widget _periods() => Wrap(
    spacing: 8,
    children: [
      for (final p in ['morning', 'afternoon'])
        ChoiceChip(
          key: ValueKey('period-$p'),
          label: Text(p == 'morning' ? 'Sáng' : 'Chiều'),
          selected: _period == p,
          onSelected: _confirming || _loading ? null : (_) => _selectPeriod(p),
        ),
    ],
  );
  Widget _doctors() {
    final data = _data;
    if (data == null) return const SizedBox.shrink();
    final doctors = data.doctors.where(_matchesSpecialty).toList();
    if (doctors.isEmpty)
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text(
          _specialtyOnly
              ? 'Chưa có bác sĩ ${widget.preferredSpecialty} phù hợp. Hãy đổi ngày hoặc xem tất cả chuyên khoa.'
              : 'Chưa có bác sĩ có ca phù hợp. Hãy đổi ngày.',
        ),
      );
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final d in doctors)
              Padding(
                key: _cards.putIfAbsent(d['id'] as int, () => GlobalKey()),
                padding: const EdgeInsets.only(right: 8),
                child: SizedBox(
                  width: (c.maxWidth * .65).clamp(176.0, 260.0),
                  child: Semantics(
                    selected: _doctor == d['id'],
                    button: true,
                    child: Card(
                      color: _doctor == d['id']
                          ? Theme.of(context).colorScheme.primaryContainer
                          : null,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          width: _doctor == d['id'] ? 2 : 1,
                          color: _doctor == d['id']
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).dividerColor,
                        ),
                      ),
                      child: InkWell(
                        key: ValueKey('doctor-${d['id']}'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: _confirming
                            ? null
                            : () => _selectDoctor(d['id'] as int),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                _doctor == d['id']
                                    ? Icons.check_circle
                                    : Icons.person_outline,
                                size: 22,
                              ),
                              Tooltip(
                                message: doctorDisplayName(
                                  d['name'].toString(),
                                  d['id'] as int,
                                ),
                                child: Text(
                                  doctorDisplayName(
                                    d['name'].toString(),
                                    d['id'] as int,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(_capacity(d, data)),
                              Text(
                                'BS-${d['id']}${isDemoDoctorName(d['name'].toString()) ? ' · DEMO' : ''}',
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                              if (_doctor == d['id'])
                                const Text(
                                  'Đang chọn',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                            ],
                          ),
                        ),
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

  Widget _grid() {
    final doctor = _selectedDoctor, data = _data;
    if (data == null) return const SizedBox.shrink();
    if (doctor == null)
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Text('Chọn bác sĩ để xem giờ khám.'),
      );
    final slots = (doctor['slots'] as List)
        .where((s) => data.visibleTime(s['time'], _period, null, null))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          doctorDisplayName(doctor['name'].toString(), doctor['id'] as int),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (doctor['specialty'] != null) Text(doctor['specialty'].toString()),
        if (slots.isEmpty || slots.every((s) => s['status'] == 'no_shift'))
          const Text('Chưa có ca làm phù hợp trong buổi này.'),
        if (slots.isNotEmpty &&
            !slots.any((s) => s['status'] == 'free') &&
            slots.any((s) => s['status'] == 'booked'))
          const Text('Đã hết chỗ trong buổi này. Hãy đổi ngày hoặc buổi.'),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, c) {
            final minWidth = math.max(
              72.0,
              MediaQuery.textScalerOf(context).scale(14) * 4.3,
            );
            final columns = ((c.maxWidth + 8) / (minWidth + 8)).floor().clamp(
              1,
              4,
            );
            final width = (c.maxWidth - (columns - 1) * 8) / columns;
            return Wrap(
              key: const ValueKey('slot-grid'),
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in slots)
                  SizedBox(
                    width: width,
                    child: ChoiceChip(
                      key: ValueKey('slot-${doctor['id']}-${s['time']}'),
                      showCheckmark: false,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                      label: SizedBox(
                        width: math.max(0, width - 18),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              s['time'],
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              _choice?.doctorId == doctor['id'] &&
                                      _choice?.time == s['time']
                                  ? 'Đang chọn'
                                  : s['status'] == 'free'
                                  ? 'Trống'
                                  : s['status'] == 'booked'
                                  ? 'Bận'
                                  : s['status'] == 'past'
                                  ? 'Đã qua'
                                  : 'Không ca',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      selected:
                          _choice?.doctorId == doctor['id'] &&
                          _choice?.time == s['time'],
                      onSelected: s['status'] != 'free' || _confirming
                          ? null
                          : (_) => setState(() {
                              _choice = BookingChoice(
                                doctor['id'],
                                doctorDisplayName(
                                  doctor['name'].toString(),
                                  doctor['id'] as int,
                                ),
                                _day,
                                s['time'],
                              );
                              _notice = null;
                            }),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PatientSurface(
    child: PopScope(
      canPop: !_confirming,
      child: Scaffold(
        backgroundColor: patientBackground,
        appBar: AppBar(
          toolbarHeight: math.max(
            kToolbarHeight,
            MediaQuery.textScalerOf(context).scale(20) * 2.6,
          ),
          title: const Text(
            'Chọn giờ khám',
            maxLines: 2,
            softWrap: true,
            style: TextStyle(fontSize: 20),
          ),
        ),
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                key: const ValueKey('selector-scroll'),
                padding: const EdgeInsets.all(16),
                children: [
                  const Text('Giờ Việt Nam · Mỗi lượt 15 phút'),
                  if (widget.preferredSpecialty case final specialty?)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilterChip(
                        label: Text(specialty),
                        selected: _specialtyOnly,
                        onSelected: _confirming
                            ? null
                            : (selected) => setState(() {
                                _specialtyOnly = selected;
                                final doctor = _selectedDoctor;
                                if (doctor != null &&
                                    !_matchesSpecialty(doctor)) {
                                  _doctor = null;
                                  _clearChoice(
                                    'Chuyên khoa đã đổi. Hãy chọn lại giờ khám.',
                                  );
                                }
                                if (_data case final data?)
                                  _preferAvailablePeriod(data);
                              }),
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final byDoctor in [false, true])
                        ChoiceChip(
                          label: Text(
                            byDoctor ? 'Theo bác sĩ' : 'Theo thời gian',
                          ),
                          selected: _byDoctor == byDoctor,
                          onSelected: _confirming
                              ? null
                              : (_) => setState(() {
                                  _byDoctor = byDoctor;
                                  _revealDoctor();
                                }),
                        ),
                    ],
                  ),
                  if (_byDoctor && !_loading) _doctors(),
                  _dates(),
                  _periods(),
                  if (_notice != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          _notice!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ),
                  if (_loading) const PatientSkeleton(heights: [74, 92]),
                  if (_error != null)
                    ApiErrorPanel(message: _error!, retry: _load),
                  if (!_loading && _error == null && _data != null) ...[
                    if (!_byDoctor) _doctors(),
                    const SizedBox(height: 12),
                    _grid(),
                  ],
                  if (_choice != null)
                    Card(
                      key: const ValueKey('selection-summary'),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Semantics(
                          liveRegion: true,
                          child: Text('Đang chọn: ${_choice!.doctorName}'),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_choice != null)
                  Text(
                    '${_error != null ? 'Chưa xác minh · ' : ''}${scheduleDate(bookingDate(_day))} · ${_choice!.time}–${slotEnd(_choice!.time)}',
                    textAlign: TextAlign.center,
                  ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('confirm-slot'),
                    onPressed:
                        _choice == null ||
                            _loading ||
                            _confirming ||
                            _error != null
                        ? null
                        : _confirm,
                    child: Text(
                      _confirming ? 'Đang kiểm tra…' : 'Dùng lựa chọn này',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
