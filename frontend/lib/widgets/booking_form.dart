import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'dart:math';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import '../models/appointment_model.dart';
import '../models/booking_time.dart';
import '../models/booking_availability.dart';
import '../models/doctor_model.dart';
import '../services/api_service.dart';
import '../services/ai_api.dart';
import '../services/api_client.dart';
import '../services/skin_photo.dart';
import 'api_error.dart';
import 'booking_selector.dart';
import 'clinic_text_field.dart';
import 'profile_booking_gate.dart';
import 'ai_report_card.dart';
import 'symptom_summary.dart';
import 'skin_demo.dart';
import 'patient_surface.dart';
import '../views/patient/widgets/doctor_public_avatar.dart';

/// In-memory draft shared by chat and the booking route in one session.
class BookingChatDraft {
  final skin = SkinSelection();
  String? skinChatId;
  int? skinChatRevision;
  Uint8List? _photo;
  Uint8List? get photo => _photo;
  set photo(Uint8List? value) {
    if (!identical(value, _photo)) {
      skin.clear();
      skinChatId = null;
      skinChatRevision = null;
      uploadedPhoto = null;
    }
    _photo = value;
  }
  String? uploadedPhoto;
  SymptomSummaryResult? summaryResult;
  SymptomSummary? intakeSource;
  BookingChoice? choice;
  DateTime? suggestedDay;
  String note = '';
  String address = 'Phòng khám Smart Healthcare';
}

/// The same draft and validation path is used by the tab, home, mock-chat entry
/// and rescheduling. Navigating to the selector/profile editor keeps this State.
class BookingForm extends StatefulWidget {
  final int? preferredDoctorId;
  final String? preferredSpecialty;
  final int? aiAssessmentId;
  final Appointment? appointment;
  final String? aiDraft;
  final Map<String, dynamic>? followup;
  final ImagePicker? picker;
  final BookingChatDraft? chatDraft;
  final Future<void> Function() onSaved;
  final VoidCallback? onHome;
  final VoidCallback? onBookingClosed;
  final bool allowSummaryEntry;
  const BookingForm({
    super.key,
    this.preferredDoctorId,
    this.preferredSpecialty,
    this.aiAssessmentId,
    this.appointment,
    this.aiDraft,
    this.followup,
    this.picker,
    this.chatDraft,
    required this.onSaved,
    this.onHome,
    this.onBookingClosed,
    this.allowSummaryEntry = true,
  });
  @override
  State<BookingForm> createState() => _BookingFormState();
}

class _BookingFormState extends State<BookingForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _note, _address;
  late final BookingChatDraft _draft;
  BookingChoice? get _choice => _draft.choice;
  set _choice(BookingChoice? value) => _draft.choice = value;
  bool _busy = false;
  bool _booked = false;
  bool _leaving = false;
  BookingChoice? _uncertain;
  int? _existing;
  bool _matchedFollowup = false;
  Future<void> _viewBooked() async {
    if (_leaving || !_sameSession(_draftEpoch)) return;
    _leaving = true;
    final id = _existing ?? _receipt?['id'];
    await widget.onSaved();
    if (id is int && ApiService.auth.navigationEpoch == _draftEpoch) {
      ApiService.showNewBooking.value = id;
    }
  }

  int _step = 0;
  Map<String, dynamic>? _receipt;
  Doctor? _doctor;
  BookingChoice? _submittedChoice;
  final _scroll = ScrollController();
  Uint8List? get _photo => _draft.photo;
  set _photo(Uint8List? value) => _draft.photo = value;
  String? get _uploadedPhoto => _draft.uploadedPhoto;
  set _uploadedPhoto(String? value) => _draft.uploadedPhoto = value;
  SymptomSummary? get _summary => _draft.summaryResult?.summary;
  late final int _draftEpoch;
  String? _error;
  late final String _requestKey = List.generate(
    32,
    (_) => Random.secure().nextInt(16).toRadixString(16),
  ).join();
  Map<String, dynamic>? get _followup =>
      widget.followup ?? widget.appointment?.followupContext;
  @override
  void initState() {
    super.initState();
    _draftEpoch = ApiService.auth.navigationEpoch;
    ApiService.auth.addListener(_clearPrivateDraft);
    final a = widget.appointment;
    _draft = widget.chatDraft ?? BookingChatDraft();
    _note = TextEditingController(text: a?.note ?? _draft.note);
    _address = TextEditingController(text: a?.address ?? _draft.address);
    if (a != null) {
      final vn = clinicTime(a.apTime);
      _choice = BookingChoice(
        a.doctorId,
        a.doctorName,
        DateTime(vn.year, vn.month, vn.day),
        '${vn.hour.toString().padLeft(2, '0')}:${vn.minute.toString().padLeft(2, '0')}',
      );
    }
    final preferred = widget.preferredDoctorId;
    if (preferred != null && _choice?.doctorId != preferred) _choice = null;
    final id = _choice?.doctorId ?? preferred;
    if (id != null) _loadDoctor(id);
  }

  Future<void> _loadDoctor(int id) async {
    try {
      final doctors = await ApiService.getClinicDoctors();
      if (!mounted || (_choice?.doctorId ?? widget.preferredDoctorId) != id)
        return;
      setState(
        () => _doctor = doctors.where((doctor) => doctor.id == id).firstOrNull,
      );
    } catch (_) {
      // Availability owns the selection; a missing public profile is optional.
    }
  }

  @override
  void dispose() {
    ApiService.auth.removeListener(_clearPrivateDraft);
    if (ApiService.auth.navigationEpoch == _draftEpoch) {
      _draft.note = _note.text;
      _draft.address = _address.text;
    }
    _scroll.dispose();
    _note.dispose();
    _address.dispose();
    super.dispose();
  }

  // Bỏ dữ liệu riêng tư khỏi nháp khi chủ phiên đã thay đổi.
  void _clearPrivateDraft() {
    if (mounted &&
        !_sameSession(_draftEpoch) &&
        (_photo != null || _summary != null || _draft.intakeSource != null)) {
      setState(() {
        _photo = null;
        _uploadedPhoto = null;
        _draft.summaryResult = null;
        _draft.intakeSource = null;
      });
    }
  }

  // Giữ phần khai khám khi mở lại bộ chọn bác sĩ và giờ.
  Future<void> _pick() async {
    final choice = await Navigator.push<BookingChoice>(
      context,
      MaterialPageRoute(
        builder: (_) => BookingSelector(
          initial: _choice,
          excludeAppointmentId: widget.appointment?.id,
          preferredDoctorId:
              (_followup?['doctorId'] as int?) ?? widget.preferredDoctorId,
          preferredSpecialty: widget.preferredSpecialty,
          suggestedDay: _followup == null
              ? _draft.suggestedDay
              : DateTime.parse(_followup!['fromDate'] as String),
          onlyActiveDoctors:
              _followup != null || widget.preferredDoctorId != null,
        ),
      ),
    );
    if (mounted && choice != null) {
      setState(() {
        _existing = null;
        _matchedFollowup = false;
        _choice = choice;
        if (_doctor?.id != choice.doctorId) _doctor = null;
        _draft.suggestedDay = choice.day;
        _error = null;
      });
      _loadDoctor(choice.doctorId);
    }
  }

  bool _sameSession(int epoch) =>
      mounted &&
      ApiService.auth.hasSession &&
      _draftEpoch == epoch &&
      ApiService.auth.navigationEpoch == epoch;

  Future<void> _pickPhoto() async {
    final epoch = ApiService.auth.navigationEpoch;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await (widget.picker ?? ImagePicker()).pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (file == null || !_sameSession(epoch)) return;
      final size = await file.length();
      if (!_sameSession(epoch)) return;
      final ceiling = kIsWeb ? webPreNormalizeLimit : photoLimit;
      if (size == 0 || size > ceiling) {
        setState(
          () => _error = kIsWeb
              ? 'Chọn tệp ảnh gốc tối đa 15 MB.'
              : 'Chọn tệp ảnh có dung lượng từ 1 byte đến 5 MB.',
        );
        return;
      }
      final raw = await file.readAsBytes();
      if (!_sameSession(epoch)) return;
      final bytes = kIsWeb ? await privatePixels(raw) : raw;
      if (!_sameSession(epoch)) return;
      setState(() {
        _photo = bytes;
        _uploadedPhoto = null;
      });
    } on FormatException catch (e) {
      if (_sameSession(epoch)) {
        setState(() => _error = e.message);
      }
    } catch (_) {
      if (_sameSession(epoch)) {
        setState(() => _error = 'Không mở được ảnh. Hãy thử chọn lại.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _photoPreview() => Image.memory(
    _photo!,
    height: 140,
    fit: BoxFit.contain,
    errorBuilder: (_, _, _) => const Text('Không xem trước được ảnh này.'),
  );

  Future<void> _editSummary() async {
    if (_busy) return;
    final source = await editSymptomSummary(
      context,
      initial: _draft.intakeSource,
      preview: true,
    );
    if (source == null || !_sameSession(_draftEpoch)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final old = _draft.summaryResult;
    if (_draft.skinChatId != null) {
      _draft.skin.clear();
      _draft.skinChatId = null;
      _draft.skinChatRevision = null;
    }
    _draft.summaryResult = null;
    _draft.intakeSource = source;
    try {
      if (old != null) await AiApi().discardSummaryResult(old.id);
      if (!_sameSession(_draftEpoch)) return;
      final result = await AiApi().post(
        'symptom-summary/preview',
        source.toJson(),
      );
      if (mounted && _sameSession(_draftEpoch)) {
        final preview = SymptomSummaryResult.fromJson(result as Map);
        final accepted = await showDialog<bool>(
          context: context,
          builder: (dialog) => ListenableBuilder(
            listenable: ApiService.auth,
            builder: (context, _) => !_sameSession(_draftEpoch)
                ? AlertDialog(
                    content: const Text('Phiên đã thay đổi.'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog, false),
                        child: const Text('Đóng'),
                      ),
                    ],
                  )
                : AlertDialog(
                    scrollable: true,
                    content: SymptomSummaryCard(
                      summary: preview.summary,
                      caption:
                          'Mô phỏng nội bộ · Chỉ đọc. Gửi cùng lời khai gốc khi xác nhận lịch.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog, false),
                        child: const Text('Bỏ bản tóm tắt'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(dialog, true),
                        child: const Text('Sử dụng bản tóm tắt'),
                      ),
                    ],
                  ),
          ),
        );
        if (!_sameSession(_draftEpoch)) return;
        if (accepted == true) {
          setState(() => _draft.summaryResult = preview);
        } else {
          await AiApi().discardSummaryResult(preview.id);
        }
      }
    } catch (_) {
      if (_sameSession(_draftEpoch)) {
        setState(
          () => _error = 'Chưa tạo được bản tóm tắt. Bạn vẫn có thể đặt lịch.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Quay về chọn lại giờ mà không làm mất lý do, ảnh và tóm tắt còn hợp lệ.
  void _slotUnavailable() => setState(() {
    _step = 0;
    _draft.suggestedDay = _choice?.day;
    _choice = null;
    _error = 'Giờ khám không còn trống. Hãy chọn lại; nội dung nháp được giữ.';
    if (_scroll.hasClients) _scroll.jumpTo(0);
  });

  // A lost POST response is not proof that the slot is free.
  // Đối chiếu lại thông tin đặt lịch khi chưa rõ lần gửi trước đã thành công chưa.
  Future<void> _reconcile(BookingChoice choice, int epoch) async {
    try {
      final rows = await ApiService.getAppointments();
      if (!_sameSession(epoch)) return;
      final hit = rows
          .where(
            (a) =>
                a.doctorId == choice.doctorId &&
                a.apTime.isAtSameMomentAs(DateTime.parse(choice.instant)) &&
                [0, 1, 4, 5, 6].contains(a.confirmCondition),
          )
          .firstOrNull;
      setState(() {
        _uncertain = null;
        _matchedFollowup =
            hit != null &&
            widget.followup != null &&
            hit.followupRecommendationId != null &&
            hit.parentAppointmentId != null &&
            hit.followupRecommendationId == widget.followup!['id'] &&
            hit.parentAppointmentId == widget.followup!['sourceAppointmentId'];
        _error = hit == null
            ? 'Chưa thấy lịch trên máy chủ. Kiểm tra lại trước khi gửi.'
            : _matchedFollowup
            ? 'Đã tìm thấy lịch tái khám #${hit.id} của đề nghị này.'
            : 'Đã có lịch #${hit.id} cùng bác sĩ và giờ. Hãy kiểm tra Lịch hẹn, không gửi lại.';
        if (hit != null) {
          _existing = hit.id;
          _step = 0;
          _choice = null;
        }
      });
    } catch (_) {
      if (_sameSession(epoch))
        setState(
          () => _error =
              'Chưa kết nối được để kiểm tra kết quả gửi. Bản nháp vẫn được giữ.',
        );
    }
  }

  // Chỉ chuyển sang xác nhận thành công sau khi có bằng chứng lịch đã được tạo.
  Future<void> _save() async {
    if (_busy) return;
    final epoch = ApiService.auth.navigationEpoch;
    setState(() {
      _busy = true;
      _error = null;
    });
    var sent = false;
    try {
      if (_uncertain case final pending?) {
        await _reconcile(pending, epoch);
        return;
      }
      // Missing-profile navigation never submits automatically on return.
      if (!await ensureBookingProfile(context) || !_sameSession(epoch)) return;

      final choice = _choice;
      if (choice == null) {
        setState(() => _error = 'Vui lòng chọn bác sĩ và giờ khám.');
        return;
      }
      final data = BookingAvailability.fromJson(
        await ApiService.getAvailability(
          bookingDate(choice.day),
          excludeAppointmentId: widget.appointment?.id,
        ),
      );
      if (!mounted || !_sameSession(epoch)) return;
      if (!data.contains(choice)) {
        _slotUnavailable();
        return;
      }
      final body = {
        if (widget.appointment == null && widget.aiAssessmentId != null)
          'aiAssessmentId': widget.aiAssessmentId,
        'doctorId': choice.doctorId,
        'apTime': choice.instant,
        'address': _address.text.trim(),
        'note': _note.text.trim(),
        if (widget.appointment == null && widget.followup != null) ...{
          'followupRecommendationId': widget.followup!['id'],
          'followupRequestKey': _requestKey,
        },
      };
      final f = _followup;
      if (f != null &&
          (bookingDate(choice.day).compareTo(f['fromDate']) < 0 ||
              bookingDate(choice.day).compareTo(f['toDate']) > 0)) {
        final yes = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Ngoài khoảng ngày đề nghị'),
            content: Text(
              'Đề nghị ${clinicDateLabel(f['fromDate'])}–${clinicDateLabel(f['toDate'])}. Bạn chọn ${clinicDateLabel(bookingDate(choice.day))}. Đây là hướng dẫn, bạn vẫn có thể tiếp tục.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Chọn lại'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Vẫn tiếp tục'),
              ),
            ],
          ),
        );
        if (yes != true || !_sameSession(epoch)) return;
      }
      if (widget.appointment == null) {
        final photo = _photo;
        final result = _draft.summaryResult;
        if (result != null) {
          body['symptomSummaryResultId'] = result.id;
          body['symptomSummarySourceVersion'] = result.sourceVersion;
        }
        if (photo != null) {
          final photoId = _uploadedPhoto ?? await AiApi().upload(photo);
          if (!_sameSession(epoch)) return;
          _uploadedPhoto = photoId;
          body['patientImageId'] = photoId;
          if (_draft.skin.share && _draft.skin.result?.ref != null) {
            body['skinPreviewRef'] = _draft.skin.result!.ref;
            if (_draft.skinChatId != null) {
              body['skinChatId'] = _draft.skinChatId!;
              body['skinChatRevision'] = _draft.skinChatRevision!;
            }
          }
        }
        sent = true;
        final receipt = await ApiService.submitBooking(body);
        if (!_sameSession(epoch)) return;
        _submittedChoice = choice;
        _receipt = receipt;
        _booked = true;
      } else {
        if (widget.appointment!.revision != null) {
          body['expectedRevision'] = widget.appointment!.revision;
        }
        await ApiService.updateBooking(widget.appointment!.id, body);
      }
      if (!mounted || !_sameSession(epoch)) return;
      if (widget.appointment == null) {
        _note.clear();
        setState(() {
          _choice = null;
          _photo = null;
          _uploadedPhoto = null;
          _draft.summaryResult = null;
          _draft.intakeSource = null;
        });
      }
      if (widget.appointment == null) {
        ApiService.appointmentChanges.value++;
        if (_scroll.hasClients) _scroll.jumpTo(0);
      } else {
        await widget.onSaved();
      }
    } catch (e) {
      if (_sameSession(epoch)) {
        if (e is ApiFailure && e.code == 'SKIN_RESULT_INVALID') {
          setState(() {
            _draft.skin.clear();
            _step = 1;
            _error = 'Kết quả AI hết hiệu lực. So sánh lại hoặc tiếp tục chỉ với ảnh.';
          });
          if (_scroll.hasClients) _scroll.jumpTo(0);
        } else if (sent &&
            _choice != null &&
            (e is! ApiFailure ||
                [
                  ApiFailureKind.network,
                  ApiFailureKind.server,
                  ApiFailureKind.protocol,
                ].contains(e.kind))) {
          setState(() {
            _uncertain = _choice;
            _error = 'Đang kiểm tra kết quả gửi…';
          });
          await _reconcile(_choice!, epoch);
        } else if (e is ApiFailure &&
            e.status == 409 &&
            const {
              'APPOINTMENT_CONFLICT',
              'OUTSIDE_SCHEDULE',
              'PAST_APPOINTMENT',
            }.contains(e.code)) {
          _slotUnavailable();
        } else {
          setState(() => _error = apiErrorText(e));
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Dùng chung bản nháp qua ba bước để quay lại không làm mất phần đã nhập.
  void _go(int step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _step = step;
      _error = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Widget _panel(String title, String description) => PatientPaper(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        Text(description, style: const TextStyle(color: patientMuted)),
      ],
    ),
  );

  Widget _doctorAndTime() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      if (_followup case final followup?)
        _panel(
          'Tái khám từ lượt #${followup['sourceAppointmentId']}',
          '${clinicDateLabel(followup['fromDate'])}–${clinicDateLabel(followup['toDate'])} · ${followup['advice']}',
        ),
      if (widget.preferredSpecialty case final specialty?)
        Text('Ưu tiên chuyên khoa $specialty'),
      if (_choice == null && widget.preferredDoctorId != null)
        _panel(
          _doctor?.displayName ?? 'Bác sĩ #${widget.preferredDoctorId}',
          [
            _doctor?.displaySpecialty,
            'Chọn giờ hoặc đổi bác sĩ trong bộ chọn.',
          ].whereType<String>().join(' · '),
        ),
      if (_choice case final choice?)
        _selectedDoctor(choice, onTap: _busy ? null : _pick)
      else
        OutlinedButton.icon(
          key: const ValueKey('booking-selector'),
          onPressed: _busy ? null : _pick,
          icon: const Icon(Icons.calendar_month),
          label: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              _choice?.label ?? 'Chọn bác sĩ, ngày và lượt khám 15 phút',
            ),
          ),
        ),
      if (_choice case final choice?)
        _panel('Ngày và giờ', _choiceSchedule(choice)),
      _panel('Mỗi lượt khám 15 phút', 'Giờ Việt Nam. Chọn giờ chưa giữ chỗ.'),
    ],
  );

  String _choiceSchedule(BookingChoice choice) =>
      choice.label.substring(choice.label.indexOf('\n') + 1);

  Widget _selectedDoctor(BookingChoice choice, {VoidCallback? onTap}) =>
      PatientPaper(
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: onTap == null ? null : const ValueKey('booking-selector'),
            onTap: onTap,
            borderRadius: BorderRadius.circular(15),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  if (_doctor case final doctor?)
                    DoctorPublicAvatar(doctor: doctor, size: 46)
                  else
                    const CircleAvatar(
                      radius: 23,
                      backgroundColor: patientMint,
                      child: Icon(Icons.person_outline, color: patientTeal),
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          doctorDisplayName(choice.doctorName, choice.doctorId),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        if (_doctor?.displaySpecialty case final specialty?
                            when specialty.isNotEmpty)
                          Text(
                            specialty,
                            style: const TextStyle(color: patientMuted),
                          ),
                      ],
                    ),
                  ),
                  if (onTap != null)
                    const Icon(Icons.chevron_right, color: patientTeal),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _medicalInfo() => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        ClinicTextField(
          controller: _address,
          enabled: !_busy,
          maxLength: 255,
          decoration: _field('Nơi khám'),
          validator: (value) =>
              (value ?? '').trim().isEmpty ? 'Vui lòng nhập nơi khám' : null,
        ),
        const Text(
          'Ghi chú thêm',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
        ),
        ClinicTextField(
          controller: _note,
          enabled: !_busy,
          maxLength: 10000,
          maxLines: 4,
          decoration: _field('Ghi chú thêm (tùy chọn)'),
        ),
        if (widget.appointment == null)
          PatientPaper(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                const Text(
                  'Ảnh đính kèm · Tùy chọn',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Text(
                  'JPEG, PNG hoặc WebP · tối đa 5 MB. Ảnh gửi riêng cho bác sĩ.',
                ),
                if (_photo != null) _photoPreview(),
                if (skinDemoEnabled && _photo != null && widget.aiAssessmentId == null)
                  SkinDemoPanel(
                    key: ObjectKey(_photo), photo: _photo!, selection: _draft.skin,
                    enabled: !_busy, onChanged: () => setState(() {}),
                  ),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _pickPhoto,
                      icon: const Icon(Icons.photo_outlined),
                      label: Text(_photo == null ? 'Chọn ảnh' : 'Đổi ảnh'),
                    ),
                    if (_photo != null)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _photo = null;
                                _uploadedPhoto = null;
                                _error = null;
                              }),
                        child: const Text('Bỏ ảnh'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        if (_summary case final summary?) ...[
          SymptomSummaryCard(
            summary: summary,
            caption: 'Chỉ đọc · Bạn có thể bỏ chọn gửi.',
          ),
          if (widget.allowSummaryEntry)
            TextButton(
              onPressed: _busy ? null : _editSummary,
              child: const Text('Chỉnh sửa triệu chứng'),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final old = _draft.summaryResult;
                      setState(() => _draft.summaryResult = null);
                      if (old != null && widget.allowSummaryEntry) {
                        try {
                          await AiApi().discardSummaryResult(old.id);
                        } catch (_) {
                          if (_sameSession(_draftEpoch)) {
                            setState(
                              () => _error =
                                  'Đã bỏ khỏi lịch. Chưa thể vô hiệu hóa bản xem trước trên máy chủ.',
                            );
                          }
                        }
                      }
                    },
              child: const Text('Bỏ tóm tắt'),
            ),
          ),
        ] else if (widget.appointment == null &&
            widget.aiAssessmentId == null &&
            widget.allowSummaryEntry)
          OutlinedButton(
            onPressed: _busy ? null : _editSummary,
            child: Text(
              _draft.intakeSource == null
                  ? 'Thêm tóm tắt triệu chứng'
                  : 'Xem lại lời khai và tóm tắt lại',
            ),
          ),
        if (widget.appointment?.hasSymptomSummary == true)
          const Text(
            'Bản tóm tắt triệu chứng đã xác nhận được giữ khi đổi lịch.',
          )
        else if (widget.aiAssessmentId != null ||
            widget.appointment?.aiAssessmentId != null)
          AiReportCard(
            assessmentId:
                widget.aiAssessmentId ?? widget.appointment!.aiAssessmentId!,
          ),
        if (widget.aiDraft case final draft?)
          _panel(
            'Nội dung chatbot mô phỏng · chỉ đọc',
            '$draft\nNội dung này không được gửi cùng lịch.',
          ),
      ],
    ),
  );

  InputDecoration _field(String label) => InputDecoration(
    labelText: label,
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: patientBorder),
    ),
  );

  Widget _review() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      if (_choice case final choice?) ...[
        _selectedDoctor(choice),
        _panel('Ngày và giờ', '${_choiceSchedule(choice)} · Giờ Việt Nam'),
        if (widget.appointment case final old?)
          _panel('Giờ cũ', old.scheduleLabel),
      ],
      if (_summary != null || _photo != null)
        Text(
          'Đã kèm ' +
              [
                if (_summary != null) 'lời khai và tóm tắt',
                if (_photo != null) '1 ảnh riêng tư',
              ].join(', '),
        ),
      _panel('Nơi khám', _address.text.trim()),
      _panel(
        'Ghi chú thêm',
        _note.text.trim().isEmpty
            ? 'Không có ghi chú thêm.'
            : _note.text.trim(),
      ),
      if (_photo != null)
        PatientPaper(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('1 ảnh riêng tư gửi bác sĩ'),
              _photoPreview(),
              if (_draft.skin.result case final result?)
                SkinReview(result,editable:true,shared:_draft.skin.share,
                  onShare:_busy?null:(value)=>setState(()=>_draft.skin.share=value)),
            ],
          ),
        ),
      if (_summary case final summary?)
        SymptomSummaryCard(
          summary: summary,
          caption:
              'Tóm tắt sẽ gửi · Chỉ đọc · ${summaryProviderLabel(_draft.summaryResult?.mode) ?? 'Mô phỏng nội bộ'} · Kèm lời khai gốc',
        )
      else if (widget.appointment?.hasSymptomSummary == true)
        const Text('Giữ tóm tắt đã gửi trước đó.')
      else if (widget.aiAssessmentId != null ||
          widget.appointment?.aiAssessmentId != null)
        AiReportCard(
          assessmentId:
              widget.aiAssessmentId ?? widget.appointment!.aiAssessmentId!,
        ),
      if (_photo == null &&
          _summary == null &&
          widget.appointment == null &&
          widget.aiAssessmentId == null)
        const Text('Không kèm ảnh hoặc tóm tắt triệu chứng.'),
    ],
  );

  Widget _success() {
    final receipt = _receipt!;
    final status = receipt['confirmCondition'];
    final id = receipt['id'];
    final schedule = receipt['apTime'] is String
        ? Appointment.fromJson(receipt)
        : null;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Đã gửi yêu cầu',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          status == 0
              ? 'Phòng khám sẽ thông báo khi bác sĩ duyệt.'
              : 'Lịch đã được ghi nhận.',
        ),
        const SizedBox(height: 16),
        _panel(
          [
            if (status is int) appointmentStatus(status),
            if (id is int) 'Lịch #$id',
          ].join(' · '),
          schedule == null
              ? _submittedChoice!.label
              : '${schedule.displayDoctorName}\n${schedule.scheduleLabel}',
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _viewBooked,
          child: const Text('Xem lịch của tôi'),
        ),
        if (widget.onHome case final goHome?) ...[
          const SizedBox(height: 12),
          OutlinedButton(onPressed: goHome, child: const Text('Về trang chủ')),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      widget.appointment == null ? 'Đặt lịch khám' : 'Đổi lịch khám',
      'Thông tin khám',
      'Xem lại lịch khám',
    ];
    return PatientSurface(
      child: ColoredBox(
        color: patientBackground,
        child: PopScope(
          canPop: !_busy,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop && _booked) widget.onBookingClosed?.call();
          },
          child: _receipt != null
              ? _success()
              : Column(
                  children: [
                    Expanded(
                      child: ListView(
                        controller: _scroll,
                        padding: const EdgeInsets.all(20),
                        children: [
                          if (_step > 0)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton(
                                onPressed: _busy || _uncertain != null
                                    ? null
                                    : () => _go(_step - 1),
                                child: const Text('‹ Quay lại'),
                              ),
                            ),
                          Text(
                            titles[_step],
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${_step + 1} / 3   ${['Bác sĩ và giờ khám', 'Bổ sung nội dung', 'Kiểm tra trước khi gửi'][_step]}',
                            style: const TextStyle(color: patientMuted),
                          ),
                          const SizedBox(height: 16),
                          switch (_step) {
                            0 => _doctorAndTime(),
                            1 => _medicalInfo(),
                            _ => _review(),
                          },
                        ],
                      ),
                    ),
                    ColoredBox(
                      color: Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 5,
                          children: [
                            if (_error case final error?)
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight:
                                      MediaQuery.sizeOf(context).height * .23,
                                ),
                                child: SingleChildScrollView(
                                  child: Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      error,
                                      style: TextStyle(
                                        color: _matchedFollowup
                                            ? Theme.of(
                                                context,
                                              ).colorScheme.primary
                                            : Theme.of(
                                                context,
                                              ).colorScheme.error,
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            else if (_step == 2 && widget.appointment == null)
                              const Text(
                                'Lịch mới giữ chỗ khi đã gửi và chờ bác sĩ duyệt.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: patientMuted,
                                ),
                              ),
                            FilledButton(
                              onPressed:
                                  _busy ||
                                      (_step == 0 &&
                                          _choice == null &&
                                          _existing == null)
                                  ? null
                                  : () {
                                      if (_existing != null) {
                                        _viewBooked();
                                      } else if (_step == 0) {
                                        _go(1);
                                      } else if (_step == 1) {
                                        if (_form.currentState!.validate())
                                          _go(2);
                                      } else {
                                        _save();
                                      }
                                    },
                              child: Text(
                                _existing != null
                                    ? 'Xem lịch đã có'
                                    : _uncertain != null
                                    ? 'Kiểm tra kết quả gửi'
                                    : _busy
                                    ? 'Đang kiểm tra và lưu…'
                                    : switch (_step) {
                                        0 => 'Tiếp tục',
                                        1 => 'Xem lại lịch',
                                        _ =>
                                          widget.appointment == null
                                              ? 'Gửi yêu cầu đặt lịch'
                                              : 'Lưu thay đổi',
                                      },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class PatientBookingNavigation extends InheritedWidget {
  final ValueChanged<int> onTab;
  final BookingChatDraft draft;
  const PatientBookingNavigation({
    super.key,
    required this.onTab,
    required this.draft,
    required super.child,
  });
  static PatientBookingNavigation? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PatientBookingNavigation>();
  @override
  bool updateShouldNotify(PatientBookingNavigation oldWidget) =>
      onTab != oldWidget.onTab;
}

/// Shared entry for home and public Doctor details. The form retains the draft
/// while selector/profile routes are open; only its explicit confirmation writes.
Future<bool> openBookingForm(
  BuildContext context, {
  int? preferredDoctorId,
  String? preferredSpecialty,
  int? aiAssessmentId,
  BookingChatDraft? chatDraft,
  ImagePicker? picker,
  BookingChatDraft? draft,
  String? aiDraft,
  ValueChanged<int>? onTab,
}) async {
  final portal = PatientBookingNavigation.of(context);
  final navigate = onTab ?? portal?.onTab;
  int? destination;
  var booked = false;
  final saved =
      await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (routeContext) => Scaffold(
            appBar: AppBar(
              backgroundColor: patientBackground,
              toolbarHeight: 42,
            ),
            body: SafeArea(
              child: BookingForm(
                preferredDoctorId: preferredDoctorId,
                preferredSpecialty: preferredSpecialty,
                aiAssessmentId: aiAssessmentId,
                chatDraft: chatDraft ?? portal?.draft ?? draft,
                allowSummaryEntry: chatDraft == null,
                onBookingClosed: () => booked = true,
                aiDraft: aiDraft,
                onHome: navigate == null
                    ? null
                    : () {
                        destination = 0;
                        Navigator.pop(routeContext, true);
                      },
                picker: picker,
                onSaved: () async {
                  if (navigate != null && !ApiService.hasBookingDestination)
                    destination = 1;
                  Navigator.pop(routeContext, true);
                },
              ),
            ),
          ),
        ),
      ) ??
      false;
  if (saved && context.mounted && destination != null) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    navigate!(destination!);
  }
  return saved || booked;
}
