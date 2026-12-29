import 'booking_time.dart';
import 'doctor_model.dart';

class Appointment {
  final String? cancelSource, care;
  final int? coordination;
  final int id;
  final int? revision;
  final bool canCancel, canReschedule;
  final int? aiAssessmentId;
  final bool hasSymptomSummary;
  final int doctorId;
  final int? parentAppointmentId, followupRecommendationId;
  final Map<String, dynamic>? followupContext;
  final DateTime apTime;
  final DateTime? confirmDate;
  final String address;
  final String? note;
  final int confirmCondition;
  final String doctorName;
  final String? aiDiagnosticPdf;

  Appointment({
    required this.id,
    this.coordination,
    this.cancelSource,
    this.care,
    this.revision,
    this.canCancel = false,
    this.canReschedule = false,
    this.aiAssessmentId,
    this.hasSymptomSummary = false,
    this.doctorId = 0,
    this.parentAppointmentId,
    this.followupRecommendationId,
    this.followupContext,
    required this.apTime,
    this.confirmDate,
    required this.address,
    this.note,
    required this.confirmCondition,
    required this.doctorName,
    this.aiDiagnosticPdf,
  });

  DateTime get endsAt => apTime.add(appointmentDuration);
  bool get isFollowup =>
      parentAppointmentId != null || followupRecommendationId != null;
  String get displayDoctorName => doctorDisplayName(doctorName, doctorId);
  bool isUpcomingAt(DateTime now) =>
      [0, 1, 4, 5, 6].contains(confirmCondition) && endsAt.isAfter(now);
  bool isHistoryAt(DateTime now) =>
      [2, 3, -1, -2].contains(confirmCondition) ||
      ([0, 1, 4, 5, 6].contains(confirmCondition) && !endsAt.isAfter(now));
  String? timeLabel(DateTime now) {
    if (![0, 1, 4, 5, 6].contains(confirmCondition)) return null;
    if (!endsAt.isAfter(now)) return 'Đã qua khung giờ · chưa hoàn tất';
    if (!apTime.isAfter(now)) return 'Đang trong khung khám';
    return null;
  }

  String get calendarDay {
    final vn = clinicTime(apTime);
    return '${vn.year.toString().padLeft(4, '0')}-${vn.month.toString().padLeft(2, '0')}-${vn.day.toString().padLeft(2, '0')}';
  }

  String get scheduleLabel {
    final vn = clinicTime(apTime), end = clinicTime(endsAt);
    String hh(DateTime d) =>
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return '${vn.day.toString().padLeft(2, '0')}/${vn.month.toString().padLeft(2, '0')}/${vn.year} · ${hh(vn)}–${hh(end)}';
  }

  factory Appointment.fromJson(Map<String, dynamic> json) => Appointment(
    cancelSource: json['cancelSource'],
    care: json['care'],
    revision: json['revision'],
    coordination: json['coordination'] as int?,
    id: json['id'] ?? 0,
    aiAssessmentId: json['aiAssessmentId'],
    hasSymptomSummary: json['hasSymptomSummary'] == true,
    doctorId: json['doctorId'] ?? 0,
    parentAppointmentId: json['parentAppointmentId'],
    followupRecommendationId: json['followupRecommendationId'],
    followupContext: json['followupContext'] == null
        ? null
        : Map<String, dynamic>.from(json['followupContext'] as Map),
    apTime: DateTime.parse(json['apTime'] as String).toLocal(),
    confirmDate: json['confirmDate'] == null
        ? null
        : DateTime.parse(json['confirmDate'] as String).toLocal(),
    address: json['address'] ?? '',
    note: json['note'],
    canCancel: json['permissions']?['canCancel'] == true,
    canReschedule: json['permissions']?['canReschedule'] == true,
    confirmCondition: json['workflowStatus'] ?? json['confirmCondition'] ?? 0,
    doctorName: json['doctorName'] ?? 'Bác sĩ chưa cập nhật',
    aiDiagnosticPdf: json['aiDiagnosticPdf'] as String?,
  );
}

enum AppointmentGroup { upcoming, history, all }

enum AppointmentKind { all, first, followup }

/// Pure display/query rules over the full, authenticated, unpaginated list.
class AppointmentFilter {
  final int? status, doctorId;
  final AppointmentKind kind;
  final String? from, to; // Vietnam calendar dates, inclusive.
  const AppointmentFilter({
    this.status,
    this.doctorId,
    this.kind = AppointmentKind.all,
    this.from,
    this.to,
  });
  bool get isEmpty =>
      status == null &&
      doctorId == null &&
      kind == AppointmentKind.all &&
      from == null &&
      to == null;
  List<Appointment> apply(
    List<Appointment> source,
    AppointmentGroup group,
    DateTime now,
  ) {
    final rows = source
        .where(
          (a) =>
              (group == AppointmentGroup.all ||
                  (group == AppointmentGroup.upcoming
                      ? a.isUpcomingAt(now)
                      : a.isHistoryAt(now))) &&
              (status == null || a.confirmCondition == status) &&
              (doctorId == null || a.doctorId == doctorId) &&
              (kind == AppointmentKind.all ||
                  (kind == AppointmentKind.followup
                      ? a.isFollowup
                      : !a.isFollowup)) &&
              (from == null || a.calendarDay.compareTo(from!) >= 0) &&
              (to == null || a.calendarDay.compareTo(to!) <= 0),
        )
        .toList();
    rows.sort((a, b) {
      final date = group == AppointmentGroup.upcoming
          ? a.apTime.compareTo(b.apTime)
          : b.apTime.compareTo(a.apTime);
      return date != 0
          ? date
          : (group == AppointmentGroup.upcoming
                ? a.id.compareTo(b.id)
                : b.id.compareTo(a.id));
    });
    return rows;
  }
}
