import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/api_service.dart';
import '../models/booking_time.dart';
import 'api_error.dart';
import 'clinic_text_field.dart';
import 'booking_form.dart';
import 'visit_detail_screen.dart';

class FollowupBookingScreen extends StatefulWidget {
  final int recommendationId;
  const FollowupBookingScreen({super.key, required this.recommendationId});
  @override
  State<FollowupBookingScreen> createState() => _FollowupBookingState();
}

class _FollowupBookingState extends State<FollowupBookingScreen> {
  Map<String, dynamic>? _data;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await ApiService.getFollowup(widget.recommendationId);
      if (mounted) setState(() => _data = data);
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = (_data?['appointments'] as List? ?? [])
        .where((a) => [0, 1, 4].contains(a['confirmCondition']))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Đặt lịch tái khám')),
      body: SafeArea(
        child: _error != null
            ? ApiErrorPanel(
                message: _error!,
                retry: () {
                  setState(() => _error = null);
                  _load();
                },
              )
            : _data == null
            ? const Center(child: CircularProgressIndicator())
            : active.isNotEmpty
            ? SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Đề nghị #${_data!['id']} · Lượt nguồn #${_data!['sourceAppointmentId']}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        'Khoảng đề nghị: ${clinicDateLabel(_data!['fromDate'])}–${clinicDateLabel(_data!['toDate'])}',
                      ),
                      Text(_data!['advice'] as String),
                      TextButton(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => VisitDetailScreen(
                              appointmentId: _data!['sourceAppointmentId'],
                            ),
                          ),
                        ),
                        child: const Text('Xem lượt nguồn'),
                      ),
                      const Text(
                        'Đề nghị đã có một lịch tái khám đang hoạt động.',
                      ),
                      TextButton(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => VisitDetailScreen(
                              appointmentId: active.first['id'],
                            ),
                          ),
                        ),
                        child: Text('Mở lượt #${active.first['id']}'),
                      ),
                    ],
                  ),
                ),
              )
            : BookingForm(
                followup: _data,
                onSaved: () async {
                  if (mounted) Navigator.pop(context, true);
                },
              ),
      ),
    );
  }
}

class FollowupProposalDialog extends StatefulWidget {
  final int source;
  final Map<String, dynamic>? proposal;
  const FollowupProposalDialog({
    super.key,
    required this.source,
    this.proposal,
  });
  @override
  State<FollowupProposalDialog> createState() => _ProposalState();
}

class _ProposalState extends State<FollowupProposalDialog> {
  late DateTime _from, _to;
  late final TextEditingController _advice;
  final _adviceFocus = FocusNode();
  final _adviceArea = GlobalKey();
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    MediaQuery.textScalerOf(context);
    if (keyboard > 0 && _adviceFocus.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final field = _adviceArea.currentContext;
        if (mounted && field != null && _adviceFocus.hasFocus) {
          Scrollable.ensureVisible(field, alignment: .05);
        }
      });
    }
  }

  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    final n = clinicNow();
    _from = widget.proposal == null
        ? DateTime(n.year, n.month, n.day + 7)
        : DateTime.parse(widget.proposal!['fromDate']);
    _to = widget.proposal == null
        ? DateTime(n.year, n.month, n.day + 14)
        : DateTime.parse(widget.proposal!['toDate']);
    _advice = TextEditingController(text: widget.proposal?['advice'] ?? '');
  }

  @override
  void dispose() {
    _adviceFocus.dispose();
    _advice.dispose();
    super.dispose();
  }

  String date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  Future<void> _range() async {
    final today = DateTime(
      clinicNow().year,
      clinicNow().month,
      clinicNow().day,
    );
    final range = await showDateRangePicker(
      context: context,
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          datePickerTheme: DatePickerTheme.of(context).copyWith(
            rangePickerHeaderHeadlineStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          appBarTheme: const AppBarTheme(
            backgroundColor: Colors.white,
            foregroundColor: Colors.black87,
            systemOverlayStyle: SystemUiOverlayStyle.dark,
          ),
        ),
        child: child!,
      ),
      firstDate: today,
      lastDate: DateTime(2100, 12, 31),
      initialDateRange: _from.isBefore(today)
          ? null
          : DateTimeRange(start: _from, end: _to),
    );
    if (range != null && mounted)
      setState(() {
        _from = range.start;
        _to = range.end;
      });
  }

  // Lưu đề nghị gắn với lượt gốc, không tạo lịch mới thay người bệnh.
  Future<void> _save() async {
    if (_busy) return;
    if (_advice.text.trim().isEmpty) {
      setState(() => _error = 'Vui lòng ghi lý do/lời dặn tái khám.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ApiService.saveFollowup(widget.source, {
        'fromDate': date(_from),
        'toDate': date(_to),
        'advice': _advice.text.trim(),
        if (widget.proposal != null)
          'expectedRevision': widget.proposal!['revision'],
      }, recommendationId: widget.proposal?['id']);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Đề nghị tái khám'),
          systemOverlayStyle: SystemUiOverlayStyle.dark,
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Chỉ gửi đề nghị, chưa tạo lịch hoặc giữ chỗ. Không thay đổi kết quả đã chốt.',
                ),
                TextButton.icon(
                  onPressed: _busy ? null : _range,
                  icon: const Icon(Icons.calendar_month),
                  label: Text(
                    'Từ ${clinicDateLabel(date(_from))}\nĐến ${clinicDateLabel(date(_to))}\nChọn khoảng ngày',
                  ),
                ),
                Padding(
                  key: _adviceArea,
                  padding: const EdgeInsets.only(top: 12),
                  child: ClinicTextField(
                    key: const ValueKey('followup-advice'),
                    controller: _advice,
                    focusNode: _adviceFocus,
                    enabled: !_busy,
                    maxLength: 4000,
                    maxLines:
                        MediaQuery.viewInsetsOf(context).bottom > 0 &&
                            MediaQuery.textScalerOf(context).scale(16) > 20
                        ? 3
                        : 4,
                    onChanged: (s) {
                      if (_error != null && s.trim().isNotEmpty)
                        setState(() => _error = null);
                    },
                    decoration: const InputDecoration(
                      labelText: 'Lý do / lời dặn tái khám',
                      alignLabelWithHint: true,
                    ),
                  ),
                ),
                if (_error != null) Text(_error!),
                FilledButton(
                  onPressed: _busy ? null : _save,
                  child: Text(_busy ? 'Đang lưu…' : 'Gửi đề nghị'),
                ),
                TextButton(
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  child: const Text('Hủy'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
