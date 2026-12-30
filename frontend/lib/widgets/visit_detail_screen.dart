import 'dart:async';
import 'dart:convert';
import 'appointment_pdf_screen.dart';
import 'care_panel.dart';
import 'patient_offer.dart';
import 'coordination_page.dart' show labels;
import 'doctor_surface.dart';
import 'package:flutter/material.dart';
import 'skin_demo.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'ai_report_card.dart';
import 'symptom_summary.dart';
import '../services/api_service.dart';
import '../services/api_client.dart';
import '../models/booking_time.dart';
import '../models/appointment_model.dart';
import 'booking_actions.dart';
import 'api_error.dart';
import 'clinic_text_field.dart';
import 'result_versions.dart';
import 'status_notice.dart';
import 'pdf_download.dart';
import 'followup_screens.dart';
import 'patient_surface.dart';

class VisitDetailScreen extends StatefulWidget {
  final int appointmentId;
  final bool isDoctor;
  const VisitDetailScreen({
    super.key,
    required this.appointmentId,
    this.isDoctor = false,
  });
  @override
  State<VisitDetailScreen> createState() => _VisitDetailState();
}

class _VisitDetailState extends State<VisitDetailScreen>
    with WidgetsBindingObserver {
  Timer? _accessTimer;
  bool _checkingAccess = false;
  bool _foreground = true;

  // A handover or cancellation can happen on another device. Poll silently
  // while the screen is visible without replacing unsaved notes.
  // Kiểm lại quyền và trạng thái khi màn còn mở để đồng bộ ngay thay đổi từ máy chủ.
  Future<void> _checkAccess() async {
    if (!mounted ||
        _visit == null ||
        _loading ||
        _busy ||
        _checkingAccess ||
        !_foreground ||
        ModalRoute.of(context)?.isCurrent == false)
      return;
    final snapshot = _visit;
    final appointment = snapshot!['appointment'] as Map;
    final status =
        appointment['workflowStatus'] ?? appointment['confirmCondition'];
    if (widget.isDoctor &&
        const [2, 3, -1, -2].contains(appointment['confirmCondition'])) {
      return;
    }
    if (!widget.isDoctor &&
        ![0, 1, 4, 5, 6].contains(status) &&
        appointment['coordination'] == null &&
        (appointment['care'] == null || appointment['care'] == 'CLOSED')) {
      return;
    }
    final id = widget.appointmentId;
    final auth = ApiService.auth;
    final epoch = auth.navigationEpoch;
    final read = _read;
    _checkingAccess = true;
    try {
      final fresh = await ApiService.getVisit(id);
      if (!mounted ||
          !identical(auth, ApiService.auth) ||
          epoch != auth.navigationEpoch ||
          read != _read ||
          !identical(snapshot, _visit)) {
        return;
      }
      final next = fresh['appointment'] as Map?;
      if (next == null || next['id'] != id) return;
      final changed =
          next['revision'] != appointment['revision'] ||
          next['confirmCondition'] != appointment['confirmCondition'] ||
          next['workflowStatus'] != appointment['workflowStatus'] ||
          next['cancelSource'] != appointment['cancelSource'] ||
          next['apTime'] != appointment['apTime'] ||
          next['doctorId'] != appointment['doctorId'] ||
          next['care'] != appointment['care'] ||
          jsonEncode(next['coordination']) !=
              jsonEncode(appointment['coordination']) ||
          (fresh['events'] as List?)?.length !=
              (snapshot['events'] as List?)?.length;
      if (changed) {
        final prevCondition = appointment['confirmCondition'];
        final nextCondition = next['confirmCondition'];
        final nextCancelSource = next['cancelSource'];
        setState(() {
          _visit = fresh;
          _watchAccess();
          if (widget.isDoctor && _dirty) {
            _reviewServer = true;
          } else if (widget.isDoctor && !_dirty) {
            final e = fresh['encounter'] as Map?;
            _observations.text = e?['observations'] ?? '';
            _conclusion.text = e?['conclusion'] ?? '';
            _instructions.text = e?['instructions'] ?? '';
            _draftLoaded = true;
          }
        });
        if (prevCondition != nextCondition) {
          if (widget.isDoctor &&
              nextCondition == -2 &&
              nextCancelSource == 'SELF') {
            showStatusNotice(
              context,
              tone: NoticeTone.danger,
              title: 'Bệnh nhân đã hủy lịch #$id',
              detail: 'Trạng thái lượt khám đã được cập nhật.',
            );
          } else if (!widget.isDoctor) {
            if (prevCondition == 0 &&
                (nextCondition == 1 || nextCondition == 4)) {
              showStatusNotice(
                context,
                tone: NoticeTone.success,
                title: 'Bác sĩ đã chấp nhận lịch #$id',
                detail: 'Bạn có thể đến khám đúng khung giờ đã hẹn.',
              );
            } else if (prevCondition == 0 && nextCondition == -1) {
              showStatusNotice(
                context,
                tone: NoticeTone.danger,
                title: 'Bác sĩ đã từ chối lịch #$id',
                detail: 'Xem lý do từ chối trong chi tiết lượt khám.',
              );
            } else if (nextCondition == -2 && nextCancelSource != 'SELF') {
              showStatusNotice(
                context,
                tone: NoticeTone.danger,
                title: nextCancelSource == 'DOCTOR'
                    ? 'Bác sĩ đã hủy lịch #$id'
                    : 'Cơ sở khám đã hủy lịch #$id',
                detail: 'Xem lý do hủy trong chi tiết lượt khám.',
              );
            }
          }
        }
        ApiService.appointmentChanges.value++;
        if (!widget.isDoctor) unawaited(ApiService.notificationCount.refresh());
      }
    } on ApiFailure catch (e) {
      if (!mounted ||
          !widget.isDoctor ||
          !identical(auth, ApiService.auth) ||
          epoch != auth.navigationEpoch ||
          read != _read ||
          !identical(snapshot, _visit) ||
          ![401, 403, 404].contains(e.status))
        return;
      setState(() {
        _visit = null;
        _dirty = _reviewServer = _draftLoaded = _showRequired = false;
        for (final field in [_observations, _conclusion, _instructions]) {
          field.clear();
        }
        _error = 'Bạn không còn quyền xem lượt khám này.';
      });
    } catch (_) {
      // A transient network error is not proof of revocation.
    } finally {
      _checkingAccess = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _watchAccess();
      unawaited(_checkAccess());
    } else {
      _accessTimer?.cancel();
      _accessTimer = null;
    }
  }

  void _watchAccess() {
    _accessTimer?.cancel();
    _accessTimer = null;
    if (_visit == null || !_foreground) return;
    final appointment = _visit!['appointment'] as Map;
    if (widget.isDoctor) {
      if (const [2, 3, -1, -2].contains(appointment['confirmCondition'])) return;
      final transfer = appointment['care'];
      // Refresh more often once a handover is in progress. A full reload
      // already checks access, so start the interval again after each read.
      _accessTimer = Timer.periodic(
        Duration(seconds: transfer != null && transfer != 'PAUSED' ? 8 : 12),
        (_) => unawaited(_checkAccess()),
      );
      return;
    }
    final status =
        appointment['workflowStatus'] ?? appointment['confirmCondition'];
    final active =
        [0, 1, 4, 5, 6].contains(status) ||
        appointment['coordination'] != null ||
        (appointment['care'] != null && appointment['care'] != 'CLOSED');
    if (!active) return;
    _accessTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => unawaited(_checkAccess()),
    );
  }

  Map<String, dynamic>? _visit;
  final _observations = TextEditingController(),
      _conclusion = TextEditingController(),
      _instructions = TextEditingController();
  bool _loading = true, _busy = false, _draftLoaded = false;
  String? _error;
  final _validation = GlobalKey<FormState>();
  final _saveButton = GlobalKey();
  final _keys = List.generate(3, (_) => GlobalKey());
  bool _dirty = false, _showRequired = false, _reviewServer = false;
  bool _confirming = false;
  int _read = 0;

  @override
  void didUpdateWidget(VisitDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.appointmentId == oldWidget.appointmentId &&
        widget.isDoctor == oldWidget.isDoctor) {
      return;
    }
    _visit = null;
    _dirty = _reviewServer = _draftLoaded = _showRequired = false;
    _busy = _confirming = false;
    for (final c in [_observations, _conclusion, _instructions]) {
      c.clear();
    }
    _load();
  }

  // A pop resolves before the overlay is removed. Keep the underlying route
  // inert through dismissal AND the second tap of the same gesture.
  Future<void> _releaseDialog(DialogRoute<bool> route, int id) async {
    await Future.wait<void>([
      route.completed.then<void>((_) {}),
      Future<void>.delayed(kDoubleTapTimeout),
    ]);
    if (mounted && widget.appointmentId == id) {
      setState(() => _confirming = false);
    }
  }

  void _edited(String _) {
    setState(() => _dirty = true);
    if (_showRequired) _validation.currentState?.validate();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    _accessTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _observations.dispose();
    _conclusion.dispose();
    _instructions.dispose();
    super.dispose();
  }

  // Xác nhận thao tác với lượt đang dở trước khi gửi phiên bản hiện tại.
  Future<void> _care(String action) async {
    if (_busy ||
        _loading ||
        _confirming ||
        !widget.isDoctor ||
        _visit == null) {
      return;
    }
    final auth = ApiService.auth,
        epoch = auth.navigationEpoch,
        id = widget.appointmentId;
    bool current() =>
        mounted &&
        widget.appointmentId == id &&
        widget.isDoctor &&
        identical(auth, ApiService.auth) &&
        auth.navigationEpoch == epoch &&
        auth.hasSession;
    final a = _visit!['appointment'];
    if (action == 'request') {
      setState(() => _confirming = true);
      final dialog = DialogRoute<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text('Gửi yêu cầu chuyển giao lượt #${widget.appointmentId}?'),
          content: Text(
            '${Appointment.fromJson(Map<String, dynamic>.from(a)).scheduleLabel}\n'
            '${a['care'] == 'PAUSED' ? 'Lượt đang tạm dừng. Bản nháp vẫn được giữ.' : 'Lượt đã tiếp nhận sẽ chờ điều phối.'} '
            'Bạn chưa thể tiếp tục khám trong lúc chờ. Việc gửi yêu cầu chưa đổi bác sĩ phụ trách.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Quay lại'),
            ),
            FilledButton(
              onPressed: () {
                if (ModalRoute.of(ctx)?.isCurrent == true) {
                  Navigator.pop(ctx, true);
                }
              },
              child: const Text('Gửi yêu cầu'),
            ),
          ],
        ),
      );
      final ok = await Navigator.of(context, rootNavigator: true).push(dialog);
      _releaseDialog(dialog, id);
      if (!mounted ||
          !current() ||
          ok != true ||
          _busy ||
          _loading ||
          ModalRoute.of(context)?.isCurrent != true ||
          a['revision'] != _visit?['appointment']?['revision']) {
        return;
      }
    }
    String reason = '', note = '';
    if (action == 'pause') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
            title: const Text('Tạm gián đoạn khám'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    "#${widget.appointmentId} · ${_visit!['patient']?['name'] ?? '—'}\nBắt đầu: ${_stamp(a['startedAt'])}",
                  ),
                  TextField(
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Lý do nội bộ',
                    ),
                    onChanged: (s) => update(() => reason = s.trim()),
                  ),
                  TextField(
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Ghi chú (tùy chọn)',
                    ),
                    onChanged: (s) => note = s.trim(),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Quay lại'),
              ),
              FilledButton(
                onPressed: reason.isEmpty
                    ? null
                    : () => Navigator.pop(ctx, true),
                child: const Text('Xác nhận'),
              ),
            ],
          ),
        ),
      );
      if (ok != true || !current()) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ApiService.auth.api.json(
        'POST',
        '/care/$id',
        body: {
          'action': action,
          'revision': a['revision'],
          if (action == 'pause') ...{
            'reason': reason,
            'note': note,
            'observations': _observations.text,
            'conclusion': _conclusion.text,
            'instructions': _instructions.text,
          },
        },
      );
      if (current()) {
        _draftLoaded = false;
        await _load(reconcile: action == 'request');
      }
    } catch (e) {
      if (current()) {
        if (action == 'request') {
          if (e is ApiFailure && [401, 403, 404].contains(e.status)) {
            setState(() {
              _visit = null;
              _error = apiErrorText(e);
            });
            return;
          }
          await _load(reconcile: true);
          if (!mounted ||
              !current() ||
              _visit == null ||
              ModalRoute.of(context)?.isCurrent != true) {
            return;
          }
          final latest = _visit!['appointment'];
          final message = latest['care'] == 'REQUEST'
              ? 'Lượt #$id đang chờ chuyển giao. Chưa đổi bác sĩ.'
              : latest['revision'] != a['revision'] ||
                    e is ApiFailure && e.status == 409
              ? 'Lượt khám đã thay đổi. Hãy đối chiếu trạng thái mới.'
              : 'Chưa thấy yêu cầu trên máy chủ. Kiểm tra trước khi thử lại.';
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(message)));
          return;
        }
        setState(() {
          _error = e is ApiFailure && e.status == 409
              ? 'Lượt khám đã thay đổi hoặc chưa đủ điều kiện. Hãy đối chiếu trước khi thử lại.'
              : apiErrorText(e);
          if (e is ApiFailure && [403, 404].contains(e.status)) {
            _visit = null;
          }
        });
        final message = _error!;
        if (mounted)
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (current()) setState(() => _busy = false);
    }
  }

  // Nạp lại quyền và nội dung lượt khám sau khi máy chủ ghi thay đổi.
  Future<void> _load({bool reconcile = false}) async {
    final auth = ApiService.auth, epoch = auth.navigationEpoch;
    final id = widget.appointmentId, read = ++_read;
    bool current() =>
        mounted &&
        read == _read &&
        id == widget.appointmentId &&
        identical(auth, ApiService.auth) &&
        auth.navigationEpoch == epoch &&
        auth.hasSession;
    final previousRevision = _visit?['appointment']?['revision'];
    _accessTimer?.cancel();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ApiService.getVisit(id);
      if (!current()) return;
      if (data['appointment']?['id'] != id) throw const FormatException();
      setState(() {
        _visit = data;
        _watchAccess();
        if (_dirty && previousRevision != data['appointment']?['revision']) {
          _reviewServer = true;
        }
        if (!_dirty) _draftLoaded = false;
        if (!_draftLoaded) {
          final e = data['encounter'] as Map?;
          _observations.text = e?['observations'] ?? '';
          _conclusion.text = e?['conclusion'] ?? '';
          _instructions.text = e?['instructions'] ?? '';
          _draftLoaded = true;
        }
      });
    } catch (e) {
      if (current()) {
        setState(() {
          _visit = null;
          _error =
              reconcile &&
                  !(e is ApiFailure && [401, 403, 404].contains(e.status))
              ? 'Chưa xác minh được trạng thái lượt #$id. Tải lại để kiểm tra trước khi gửi lại.'
              : apiErrorText(e);
        });
      }
    } finally {
      if (current()) setState(() => _loading = false);
    }
  }

  // Gửi revision của lượt đang xem để ngăn thao tác trên bản cũ.
  Future<void> _action(String action, {String? reason}) async {
    if (_busy || _visit == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await ApiService.visitAction(widget.appointmentId, action, {
        'expectedRevision': _visit!['appointment']['revision'],
        'reason': ?reason,
        if (action == 'draft' || action == 'complete') ...{
          'observations': _observations.text,
          'conclusion': _conclusion.text,
          'instructions': _instructions.text,
        },
      });
      if (mounted) {
        setState(() {
          _visit = data;
          _dirty = _reviewServer = false;
          _showRequired = false;
        });
        _watchAccess();
        if (action == 'confirm') {
          showStatusNotice(
            context,
            tone: NoticeTone.success,
            title: 'Đã chấp nhận lịch hẹn #${widget.appointmentId}',
            detail: 'Đã gửi thông báo xác nhận cho bệnh nhân.',
          );
        } else if (action == 'reject') {
          showStatusNotice(
            context,
            tone: NoticeTone.danger,
            title: 'Đã từ chối lịch hẹn #${widget.appointmentId}',
            detail: 'Đã gửi thông báo kèm lý do cho bệnh nhân.',
          );
        } else if (action == 'cancel') {
          showStatusNotice(
            context,
            tone: NoticeTone.danger,
            title: 'Đã hủy lịch hẹn #${widget.appointmentId}',
            detail: 'Đã gửi thông báo hủy kèm lý do cho bệnh nhân.',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        if (action == 'cancel' && e is ApiFailure && e.status == 409) {
          await _load();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Lịch hẹn vừa thay đổi trên thiết bị khác. Đã tải lại trạng thái mới.',
                ),
              ),
            );
          }
          return;
        }
        setState(() {
          _error = apiErrorText(e);
          if (e is ApiFailure && e.status == 409) {
            _reviewServer = true;
            _error =
                'Thông tin đã thay đổi. Tải lại để đối chiếu trước khi lưu.';
          }
          if (e is ApiFailure && [403, 404].contains(e.status)) _visit = null;
        });
        if (action == 'draft' || action == 'complete') {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final target = _saveButton.currentContext;
            if (mounted && target != null) {
              Scrollable.ensureVisible(target, alignment: .85);
            }
          });
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Xác nhận vắng mặt riêng để không nhầm với từ chối lịch mới.
  Future<void> _missed() async {
    if (_busy) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Đánh dấu vắng mặt'),
        content: const Text(
          'Bạn có chắc chắn bệnh nhân không đến khám theo lịch hẹn này không?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xác nhận vắng mặt'),
          ),
        ],
      ),
    );
    if (yes == true && mounted) await _action('no-show');
  }

  Widget _intake(int state, Map a, Map p) {
    final waiting = state != 5;
    final ready = p[waiting ? 'canCheckIn' : 'canStart'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!ready)
          Text(
            p['shiftOpen'] != true
                ? 'Ngoài ca khám hoặc khác ngày hẹn. Vui lòng kiểm tra lịch và tải lại.'
                : waiting
                ? 'Bạn có thể tiếp nhận bệnh nhân từ ${_stamp(p["checkInFrom"])}.'
                : 'Bạn có thể bắt đầu khám từ ${_stamp(a["apTime"])}.',
          ),
        if (_visit?['otherActive'] == true)
          const Text(
            'Bạn đang có lượt khám khác chưa hoàn tất. Hãy kiểm tra trước khi bắt đầu.',
          ),
        FilledButton(
          onPressed: !ready || _busy
              ? null
              : () => _action(waiting ? 'check-in' : 'start'),
          child: Text(waiting ? 'Tiếp nhận bệnh nhân' : 'Bắt đầu khám'),
        ),
        if (waiting) ...[
          if (p['canMiss'] != true && p['sameDay'] == true)
            Text(
              'Nếu chưa đến, có thể ghi vắng từ ${_stamp(p["missFrom"])} trong ngày hẹn.',
            ),
          OutlinedButton(
            onPressed: _busy || p['canMiss'] != true ? null : _missed,
            child: const Text('Đánh dấu vắng mặt'),
          ),
          if (p['canDoctorCancel'] == true)
            OutlinedButton.icon(
              key: const ValueKey('doctor-cancel-confirmed'),
              onPressed: _busy ? null : _cancelConfirmed,
              style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              icon: const Icon(Icons.cancel_outlined),
              label: const Text('Hủy lịch hẹn'),
            ),
        ],
        if (!ready || waiting)
          TextButton(
            onPressed: _busy ? null : _load,
            child: const Text('Kiểm tra lại thời gian và trạng thái'),
          ),
      ],
    );
  }

  String _stamp(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return 'chưa cập nhật';
    final d = clinicTime(date);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.hour)}:${two(d.minute)} ngày ${two(d.day)}/${two(d.month)}/${d.year}';
  }

  // Yêu cầu lý do thực tế trước khi gửi phản hồi từ chối.
  Future<void> _reject() async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Lý do từ chối'),
        content: SingleChildScrollView(
          child: ClinicTextField(
            controller: controller,
            maxLength: 2000,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Bắt buộc ghi lý do'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                Navigator.pop(ctx, controller.text.trim());
              }
            },
            child: const Text('Xác nhận từ chối'),
          ),
        ],
      ),
    );
    // Dialog removal finishes before disposing the input controller.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    if (reason != null && mounted) await _action('reject', reason: reason);
  }

  // Cho phép bác sĩ hủy trực tiếp lịch đã xác nhận (chưa tiếp nhận) kèm lý do bắt buộc.
  Future<void> _cancelConfirmed() async {
    if (_busy || _confirming) return;
    _confirming = true;
    String? reason;
    try {
      reason = await showDialog<String>(
        context: context,
        builder: (_) => const _DoctorCancelDialog(),
      );
    } finally {
      _confirming = false;
    }
    if (reason != null && mounted) await _action('cancel', reason: reason);
  }

  Future<void> _proposal() async {
    final proposals = (_visit?['recommendations'] as List? ?? []);
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => FollowupProposalDialog(
        source: widget.appointmentId,
        proposal: proposals.isEmpty
            ? null
            : Map<String, dynamic>.from(proposals.first as Map),
      ),
    );
    if (changed == true && mounted) await _load();
  }

  Future<void> _source() async {
    try {
      if (!widget.isDoctor) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => VisitDetailScreen(
              appointmentId: _visit!['appointment']['parentAppointmentId'],
            ),
          ),
        );
        return;
      }
      final result = await ApiService.priorResult(widget.appointmentId);
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Kết quả lượt trước #${result['id']}'),
          content: SingleChildScrollView(
            child: SelectableText(
              'Bác sĩ: ${result['doctorName']}\n\nGhi nhận: ${result['observations']}\n\nKết luận: ${result['conclusion']}\n\nLời dặn: ${result['instructions']}',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Đóng'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(e));
    }
  }

  // Cho bác sĩ xem lại nội dung sẽ phát hành trước khi khóa kết quả.
  Future<void> _complete() async {
    if (_busy || _reviewServer) return;
    _showRequired = true;
    if (!(_validation.currentState?.validate() ?? false)) {
      final first = [
        _observations,
        _conclusion,
        _instructions,
      ].indexWhere((c) => c.text.trim().isEmpty);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = first < 0 ? null : _keys[first].currentContext;
        if (mounted && target != null)
          Scrollable.ensureVisible(target, alignment: .15);
      });
      return;
    }
    final yes = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _EncounterReview(
          patient: (_visit?['patient']?['name'] ?? '').toString(),
          appointmentId: widget.appointmentId,
          schedule: Appointment.fromJson(
            Map<String, dynamic>.from(_visit!['appointment']),
          ).scheduleLabel,
          observations: _observations.text,
          conclusion: _conclusion.text,
          instructions: _instructions.text,
        ),
      ),
    );
    if (yes == true && mounted) await _action('complete');
  }

  Widget _recommendationAction(Map recommendation, List children) {
    final links = children.where(
      (child) =>
          recommendation['id'] is int &&
          recommendation['sourceAppointmentId'] == widget.appointmentId &&
          child['followupRecommendationId'] == recommendation['id'] &&
          child['id'] is int &&
          [0, 1, 4].contains(child['confirmCondition']),
    );
    final id = links.length == 1 ? links.single['id'] as int : null;
    return FilledButton(
      onPressed: () async {
        final epoch = ApiService.auth.navigationEpoch;
        final source = widget.appointmentId;
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => id == null
                ? FollowupBookingScreen(recommendationId: recommendation['id'])
                : VisitDetailScreen(appointmentId: id),
          ),
        );
        if (mounted &&
            source == widget.appointmentId &&
            epoch == ApiService.auth.navigationEpoch) {
          await _load();
        }
      },
      child: Text(
        id == null ? 'Xem đề nghị tái khám' : 'Xem lịch tái khám #$id',
      ),
    );
  }

  Widget _field(String label, TextEditingController controller, String key) =>
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: ClinicTextField(
          key: ValueKey(key),
          controller: controller,
          onChanged: _edited,
          validator: (value) => _showRequired && (value?.trim().isEmpty ?? true)
              ? 'Vui lòng nhập ${label.toLowerCase()}.'
              : null,
          enabled: !_busy,
          maxLines: 4,
          maxLength: 10000,
          decoration: InputDecoration(
            labelText: label,
            helperText: 'Bắt buộc khi hoàn tất',
            errorMaxLines: 3,
            alignLabelWithHint: true,
          ),
        ),
      );
  @override
  Widget build(BuildContext context) {
    final auth = ApiService.auth,
        epoch = auth.navigationEpoch,
        id = widget.appointmentId;
    final v = _visit,
        a = v?['appointment'] as Map?,
        e = v?['encounter'] as Map?;
    final p = a?['permissions'] as Map? ?? const {};
    final state = a?['workflowStatus'] ?? a?['confirmCondition'],
        finalized = a?['confirmCondition'] == 2 && e?['finalizedAt'] != null;
    final page = PopScope(
      canPop: !_busy,
      child: Scaffold(
        backgroundColor: widget.isDoctor ? null : patientBackground,
        appBar: AppBar(
          title: Text(
            widget.isDoctor
                ? 'Lượt khám #${widget.appointmentId}'
                : 'Chi tiết lịch hẹn',
          ),
          actions: [
            IconButton(
              tooltip: 'Tải lại trạng thái, giữ nội dung đang nhập',
              onPressed: _busy ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: _loading
              ? (widget.isDoctor
                    ? const Center(child: CircularProgressIndicator())
                    : const Padding(
                        padding: EdgeInsets.all(20),
                        child: PatientSkeleton(heights: [72, 75, 92]),
                      ))
              : v == null
              ? ApiErrorPanel(
                  message: _error ?? 'Không có quyền xem lượt khám.',
                  retry: _load,
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        children: [
                        if (widget.isDoctor)
                          Text(
                            '${v['patient']?['name'] ?? ''}',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        if (finalized)
                          FilledButton.icon(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => e!['version'] == null
                                    ? AppointmentPdfScreen(
                                        appointmentId: widget.appointmentId,
                                        result: true,
                                      )
                                    : versionPdf(
                                        widget.appointmentId,
                                        e['version'],
                                      ),
                              ),
                            ),
                            icon: const Icon(Icons.picture_as_pdf),
                            label: const Text('Xem kết quả khám'),
                          ),

                        if (!widget.isDoctor && a?['coordination'] != null)
                          const Text(
                            'Đang điều phối · Xem phương án thay thế bên dưới.',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        if (!widget.isDoctor) ...[
                          Text(
                            'Mã lịch #${widget.appointmentId}',
                            style: const TextStyle(color: patientMuted),
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (widget.isDoctor) ...[
                          Text(
                            'Bác sĩ: ${Appointment.fromJson(Map<String, dynamic>.from(a!)).displayDoctorName} · BS-${a['doctorId']}',
                          ),
                          Text(
                            'Giờ Việt Nam: ${Appointment.fromJson(Map<String, dynamic>.from(a)).scheduleLabel}',
                          ),
                          Text(
                            'Trạng thái: ${appointmentStatus(state as int, a['cancelSource'], a['care'])}',
                          ),
                          const Divider(),
                          Text(
                            (a['note']?.toString().trim().isEmpty ?? true)
                                ? 'Không có ghi chú thêm.'
                                : 'Ghi chú thêm: ${a['note']}',
                          ),
                        ] else ...[
                          PatientPaper(
                            child: Text(
                              '${Appointment.fromJson(Map<String, dynamic>.from(a!)).displayDoctorName} · BS-${a['doctorId']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          PatientPaper(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 5,
                              children: [
                                Text(
                                  Appointment.fromJson(
                                    Map<String, dynamic>.from(a),
                                  ).scheduleLabel,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  [
                                    if ((a['address'] as String?)
                                            ?.trim()
                                            .isNotEmpty ==
                                        true)
                                      a['address'],
                                    appointmentStatus(
                                      state as int,
                                      a['cancelSource'],
                                      a['care'],
                                    ),
                                  ].join(' · '),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          PatientPaper(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 5,
                              children: [
                                const Text(
                                  'Thông tin khám',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  (a['note'] as String?)?.trim().isNotEmpty ==
                                          true
                                      ? a['note']
                                      : 'Không có ghi chú thêm.',
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (a['patientImageId'] case final String imageId) ...[
                          const SizedBox(height: 12),
                          const Text('Ảnh riêng tư bệnh nhân gửi khi đặt lịch'),
                          AiPrivateImage(key: ValueKey(imageId), id: imageId),
                          if (SkinResult.parse(v['skinResult'])
                              case final result?)
                            ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              title: const Text(
                                'Kết quả AI ảnh do bệnh nhân gửi',
                              ),
                              subtitle: const Text(
                                'Nghiên cứu · Tách riêng kết luận khám',
                              ),
                              children: [SkinReview(result)],
                            )
                          else
                            const Text(
                              'Không kèm kết quả AI ảnh. Kết luận khám do bác sĩ nhập.',
                            ),
                        ],
                        if (v['symptomIntake'] case final Map intake) ...[
                          if (intake['original'] case final Map original)
                            ExpansionTile(
                              title: const Text('Lời khai ban đầu'),
                              subtitle: const Text(
                                'Bệnh nhân cung cấp · Chỉ đọc',
                              ),
                              children: [
                                for (final entry in const {
                                  'symptoms': 'Vấn đề chính',
                                  'onset': 'Thời điểm bắt đầu',
                                  'progression': 'Diễn biến',
                                }.entries)
                                  ListTile(
                                    title: Text(entry.value),
                                    subtitle: SelectableText(
                                      original[entry.key] as String? ??
                                          'Chưa cung cấp',
                                    ),
                                  ),
                              ],
                            ),
                          Text(
                            'Tạo lúc ${_stamp(intake['generatedAt'])} · ${intake['model'] ?? 'Chưa rõ phiên bản'}',
                          ),
                          if (intake['outputEdited'] == false)
                            const Text('Bản tóm tắt giữ nguyên sau khi tạo.'),
                        ],
                        if (v['symptomSummary'] case final Map summary)
                          SymptomSummaryCard(
                            summary: SymptomSummary.fromJson(summary),
                            caption: switch (v['symptomSummaryMode']) {
                              'GROQ' || 'GEMINI' =>
                                '${summaryProviderLabel(v['symptomSummaryMode'])} · Bệnh nhân đã xác nhận.',
                              'MOCK' =>
                                'Mô phỏng nội bộ · Bệnh nhân đã xác nhận.',
                              _ => 'Bệnh nhân đã xác nhận khi đặt lịch.',
                            },
                          )
                        else if (v['aiReport'] != null)
                          AiReportCard(assessmentId: v['aiReport']['id']),
                        for (final event in v['events'] as List)
                          if (event['action'] == 'REJECTED')
                            Text('Lý do từ chối: ${event['reason']}'),
                        if (state == -2)
                          Text(
                            '${appointmentStatus(-2, a['cancelSource'])}.${a['cancelledAt'] == null ? '' : ' Đã ghi nhận thời điểm hủy.'}',
                          ),
                        for (final event in v['events'] as List)
                          if ((event['action'] == 'CANCELLED' ||
                                  event['action'] == 'CLINIC_CANCEL') &&
                              event['reason'] != null &&
                              event['reason'].toString().trim().isNotEmpty)
                            Text('Lý do hủy: ${event['reason']}'),
                        if (state == 1 && !widget.isDoctor)
                          const Text('Đang chờ tiếp nhận'),
                        if ((v['events'] as List).isNotEmpty)
                          ExpansionTile(
                            title: const Text('Lịch sử thao tác'),
                            children: [
                              for (final event in v['events'] as List)
                                ListTile(
                                  leading: const Icon(Icons.history),
                                  title: Text(
                                    event['action'] == 'CLINIC_CANCEL' ||
                                            event['action'] == 'CANCELLED'
                                        ? appointmentStatus(
                                            -2,
                                            a['cancelSource'],
                                          )
                                        : const {
                                                'CONFIRMED': 'Đã xác nhận',
                                                'REJECTED': 'Từ chối',
                                                'CANCELLED': 'Đã hủy',
                                                'RESCHEDULED': 'Đổi lịch',
                                                'UPDATED': 'Cập nhật lịch',
                                                'DRAFT': 'Lưu nháp',
                                                'CHECKED_IN': 'Đã tiếp nhận',
                                                'STARTED': 'Bắt đầu khám',
                                                'MISSED': 'Vắng mặt',
                                                'RESULT_CORRECTED':
                                                    'Đính chính kết quả',
                                                'RESULT_AVAILABLE':
                                                    'Hoàn thành khám',
                                              }[event['action']] ??
                                              labels[event['action']] ??
                                              'Cập nhật',
                                  ),
                                  subtitle: Text(_stamp(event['createdAt'])),
                                ),
                            ],
                          ),
                        if (a['care'] != null) ...[
                          Text(careTitle(a)),
                          if (!widget.isDoctor)
                            OutlinedButton(
                              onPressed: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        careDetail(widget.appointmentId),
                                  ),
                                );
                                if (mounted) await _load();
                              },
                              child: const Text(
                                'Chi tiết hỗ trợ và chuyển giao',
                              ),
                            ),
                          if (widget.isDoctor && a['care'] == 'PAUSED')
                            FilledButton(
                              onPressed: _busy ? null : () => _care('resume'),
                              child: const Text('Tiếp tục khám'),
                            ),
                          if (widget.isDoctor &&
                              state == 6 &&
                              v['encounter'] != null)
                            Text(
                              "Bản nháp đã lưu\n${v['encounter']['observations']}\n${v['encounter']['conclusion']}\n${v['encounter']['instructions']}",
                            ),
                        ] else if (a['coordination'] != null) ...[
                          const Text('Lịch đang được điều phối'),
                          if (!widget.isDoctor)
                            FilledButton(
                              onPressed: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        patientOffer(a['coordination']),
                                  ),
                                );
                                if (mounted) await _load();
                              },
                              child: const Text('Xem phương án thay thế'),
                            ),
                        ] else if (!widget.isDoctor)
                          BookingActions(
                            appointment: Appointment.fromJson(
                              Map<String, dynamic>.from(a),
                            ),
                            onChanged: _load,
                            showDetail: false,
                          ),
                        PdfDownloadButton(
                          appointmentId: widget.appointmentId,
                          label: 'Xem phiếu hẹn',
                          // The doctor may have been reassigned while the PDF route was open.
                          onClosed: !widget.isDoctor
                              ? null
                              : () {
                                  if (mounted &&
                                      widget.isDoctor &&
                                      widget.appointmentId == id &&
                                      identical(auth, ApiService.auth) &&
                                      epoch == auth.navigationEpoch &&
                                      auth.hasSession) {
                                    _load();
                                  }
                                },
                        ),
                        if (a['parentAppointmentId'] != null) ...[
                          Text('Tái khám từ lượt #${a['parentAppointmentId']}'),
                          TextButton(
                            onPressed: _busy ? null : _source,
                            child: const Text('Xem kết quả lần trước'),
                          ),
                        ],
                        for (final recommendation
                            in (v['recommendations'] as List? ?? []))
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Đề nghị tái khám: ${clinicDateLabel(recommendation['fromDate'])}–${clinicDateLabel(recommendation['toDate'])}\n${recommendation['advice']}',
                                  ),
                                  if (!widget.isDoctor)
                                    _recommendationAction(
                                      recommendation,
                                      v['followupAppointments'] as List? ??
                                          const [],
                                    ),
                                ],
                              ),
                            ),
                          ),
                        for (final child
                            in (v['followupAppointments'] as List? ?? []))
                          ListTile(
                            title: Text(
                              'Tái khám #${child['id']} · ${appointmentStatus(child['confirmCondition'])}',
                            ),
                            subtitle: Text(
                              '${child['doctorName']} · ${_stamp(child['apTime'])}',
                            ),
                            onTap:
                                widget.isDoctor &&
                                    child['doctorId'] != a['doctorId']
                                ? null
                                : () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => VisitDetailScreen(
                                        appointmentId: child['id'],
                                        isDoctor: widget.isDoctor,
                                      ),
                                    ),
                                  ),
                          ),
                        if (widget.isDoctor &&
                            a['coordination'] == null &&
                            state == 0)
                          Wrap(
                            spacing: 12,
                            children: [
                              FilledButton(
                                onPressed: _busy
                                    ? null
                                    : () => _action('confirm'),
                                child: const Text('Xác nhận lịch'),
                              ),
                              OutlinedButton(
                                onPressed: _busy ? null : _reject,
                                child: const Text('Từ chối và ghi lý do'),
                              ),
                            ],
                          ),
                        if (widget.isDoctor &&
                            a['coordination'] == null &&
                            a['care'] == null &&
                            [1, 4, 5].contains(state))
                          _intake(state, a, p),
                        if (widget.isDoctor &&
                            (a['care'] == 'PAUSED' ||
                                (state == 5 && a['care'] == null)))
                          OutlinedButton(
                            onPressed: _busy ? null : () => _care('request'),
                            child: const Text('Yêu cầu chuyển giao'),
                          ),
                        if (widget.isDoctor &&
                            state == 6 &&
                            p['canWrite'] == true &&
                            !finalized) ...[
                          const Text(
                            'Bản nháp riêng của bác sĩ. Lưu nháp chưa công bố cho bệnh nhân.',
                          ),
                          Form(
                            key: _validation,
                            child: Column(
                              children: [
                                const Text(
                                  'Cần đủ ba mục khi hoàn tất. Có thể lưu nháp từng phần.',
                                ),
                                KeyedSubtree(
                                  key: _keys[0],
                                  child: _field(
                                    'Triệu chứng / ghi nhận thăm khám',
                                    _observations,
                                    'visit-observations',
                                  ),
                                ),
                                KeyedSubtree(
                                  key: _keys[1],
                                  child: _field(
                                    'Kết luận của bác sĩ',
                                    _conclusion,
                                    'visit-conclusion',
                                  ),
                                ),
                                KeyedSubtree(
                                  key: _keys[2],
                                  child: _field(
                                    'Hướng xử trí / lời dặn',
                                    _instructions,
                                    'visit-instructions',
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_reviewServer)
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Đối chiếu bản trên máy chủ trước khi lưu tiếp',
                                    ),
                                    if (_error == null) ...[
                                      Text(
                                        [
                                          e?['observations'],
                                          e?['conclusion'],
                                          e?['instructions'],
                                        ].whereType<String>().join('\n'),
                                      ),
                                      TextButton(
                                        onPressed: () => setState(
                                          () => _reviewServer = false,
                                        ),
                                        child: const Text(
                                          'Đã đối chiếu, giữ nội dung đang nhập',
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () {
                                          _dirty = _reviewServer =
                                              _draftLoaded = false;
                                          _load();
                                        },
                                        child: const Text(
                                          'Thay bằng bản trên máy chủ',
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          if (_error != null) ...[
                            Text(
                              _error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                            TextButton(
                              onPressed: _busy ? null : _load,
                              child: const Text(
                                'Tải lại trạng thái, giữ nội dung đang nhập',
                              ),
                            ),
                          ],
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _dirty
                                  ? 'Chưa lưu'
                                  : (e != null ? 'Đã lưu' : 'Chưa có bản nháp'),
                            ),
                          ),
                          Wrap(
                            spacing: 12,
                            children: [
                              OutlinedButton(
                                key: _saveButton,
                                onPressed: _busy || _reviewServer
                                    ? null
                                    : () => _action('draft'),
                                child: const Text('Lưu nháp'),
                              ),
                              OutlinedButton(
                                onPressed: _busy || _reviewServer
                                    ? null
                                    : () => _care('pause'),
                                child: const Text('Tạm gián đoạn khám'),
                              ),
                              FilledButton(
                                onPressed: _busy || _reviewServer
                                    ? null
                                    : _complete,
                                child: const Text('Hoàn tất lượt khám'),
                              ),
                            ],
                          ),
                        ],
                        if (finalized) ...[
                          if (e?['version'] != null) ...[
                            Text(
                              'V${e!["version"]} · ${e["version"] == 1 ? "Phát hành" : "Đã đính chính"} · ${issueTime(e["issued"])}',
                            ),
                            Text('Hoàn thành: ${issueTime(e["finalizedAt"])}'),
                            if (e['explanation'] != null)
                              Text('Giải thích: ${e["explanation"]}'),
                            OutlinedButton(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      ResultHistory(widget.appointmentId),
                                ),
                              ),
                              child: const Text('Lịch sử phiên bản'),
                            ),
                            if (widget.isDoctor &&
                                e['author'] != null &&
                                e['author'] == a['doctorId'])
                              OutlinedButton(
                                onPressed: () async {
                                  final saved = await Navigator.push<bool>(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => CorrectResult(
                                        widget.appointmentId,
                                        a['revision'],
                                        e,
                                      ),
                                    ),
                                  );
                                  if (saved == true && mounted) await _load();
                                },
                                child: const Text('Đính chính kết quả'),
                              ),
                          ],
                          if (widget.isDoctor)
                            OutlinedButton(
                              onPressed: _busy ? null : _proposal,
                              child: Text(
                                (v['recommendations'] as List? ?? []).isEmpty
                                    ? 'Đề nghị tái khám'
                                    : 'Sửa đề nghị tái khám',
                              ),
                            ),
                          const Divider(),
                          const Text(
                            'Kết quả khám đã hoàn tất · Nội dung đã khóa',
                          ),
                          SelectableText(
                            'Ghi nhận: ${e!['observations']}\n\nKết luận của bác sĩ: ${e['conclusion']}\n\nLời dặn: ${e['instructions']}',
                          ),
                        ] else if (!widget.isDoctor)
                          const Text(
                            'Chưa có kết quả khám chính thức. Hồ sơ bệnh nhân gồm lịch sử nhiều lượt khám.',
                          ),
                        if (_busy) const LinearProgressIndicator(),
                        if (_error != null &&
                            !(widget.isDoctor &&
                                state == 6 &&
                                p['canWrite'] == true &&
                                !finalized)) ...[
                          Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                          TextButton(
                            onPressed: _busy ? null : _load,
                            child: const Text(
                              'Tải lại trạng thái, giữ nội dung đang nhập',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
        ),
      ),
    );
    return widget.isDoctor
        ? DoctorSurface(
            child: AbsorbPointer(absorbing: _confirming || _busy, child: page),
          )
        : PatientSurface(child: page);
  }
}

class _EncounterReview extends StatelessWidget {
  final String patient, schedule, observations, conclusion, instructions;
  final int appointmentId;
  const _EncounterReview({
    required this.patient,
    required this.appointmentId,
    required this.schedule,
    required this.observations,
    required this.conclusion,
    required this.instructions,
  });

  @override
  Widget build(BuildContext context) => DoctorSurface(
    child: Scaffold(
      appBar: AppBar(title: const Text('Xem lại kết quả')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Kiểm tra bản kết quả trước khi khóa',
            style: TextStyle(color: doctorMuted),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$patient · #$appointmentId',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(schedule),
                ],
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final section in [
                    ('Quan sát', observations),
                    ('Kết luận khám', conclusion),
                    ('Lời dặn', instructions),
                  ]) ...[
                    Text(
                      section.$1,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    SelectableText(section.$2),
                    const SizedBox(height: 20),
                  ],
                ],
              ),
            ),
          ),
          const Card(
            color: doctorMint,
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Kết quả đã khóa sẽ hiển thị trên phiếu khám. Kiểm tra trước khi xác nhận.',
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Hoàn tất và khóa'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Quay lại chỉnh nội dung'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DoctorCancelDialog extends StatefulWidget {
  const _DoctorCancelDialog();

  @override
  State<_DoctorCancelDialog> createState() => _DoctorCancelDialogState();
}

class _DoctorCancelDialogState extends State<_DoctorCancelDialog> {
  final _controller = TextEditingController();
  bool _valid = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Hủy lịch hẹn đã xác nhận'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        const Text(
          'Lịch hẹn sẽ chuyển sang trạng thái Đã hủy và gửi thông báo kèm lý do cho bệnh nhân.',
        ),
        ClinicTextField(
          key: const ValueKey('doctor-cancel-reason'),
          controller: _controller,
          maxLength: 2000,
          maxLines: 3,
          onChanged: (value) {
            final next = value.trim().isNotEmpty;
            if (next != _valid) setState(() => _valid = next);
          },
          decoration: const InputDecoration(
            labelText: 'Lý do hủy (bắt buộc)',
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Quay lại'),
      ),
      FilledButton(
        onPressed: !_valid
            ? null
            : () => Navigator.pop(context, _controller.text.trim()),
        child: const Text('Xác nhận hủy lịch'),
      ),
    ],
  );
}
