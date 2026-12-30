import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import '../models/appointment_model.dart';
import '../models/doctor_model.dart';
import '../models/booking_availability.dart';
import '../models/booking_time.dart';
import '../models/patient_model.dart';
import 'api_config.dart';
import 'auth_service.dart';
import 'healthcare_api.dart';
import 'patient_notification_count.dart';

// Active Patient shell handles explicit receipt navigation, even from nested routes.
class BookingDestination extends ChangeNotifier {
  int _id = 0;
  int get value => _id;
  bool get active => hasListeners;
  set value(int id) {
    _id = id;
    notifyListeners();
  }
}

class ApiService {
  static bool get hasBookingDestination => showNewBooking.active;
  static final showNewBooking = BookingDestination();
  static final appointmentChanges = ValueNotifier<int>(0);
  static Future<Map<String, dynamic>> clinicShifts() async =>
      Map<String, dynamic>.from(
        await auth.api.json('GET', '/doctor/clinic-shifts') as Map,
      );
  // Gửi ngày và buổi, máy chủ quyết định khung giờ và số bác sĩ còn nhận.
  static Future<void> saveClinicShift(String date, String period) async {
    await auth.api.json(
      'POST',
      '/doctor/clinic-shifts',
      body: {'date': date, 'period': period},
    );
  }

  static Future<void> cancelClinicShift(int id) async {
    await auth.api.json('DELETE', '/doctor/clinic-shifts/$id');
  }

  static String get baseUrl => ApiConfig.baseUrl;
  static late AuthService auth;
  static late HealthcareApi _api;
  static PatientNotificationCount? _notificationCount;
  static PatientNotificationCount get notificationCount => _notificationCount!;
  static void configure(AuthService service) {
    _notificationCount?.dispose();
    auth = service;
    _api = HealthcareApi(service);
    final api = _api;
    _notificationCount = PatientNotificationCount(
      service,
      api.unreadNotifications,
    );
  }

  static int get patientId => _api.patientId;
  static Future<Patient> uploadAvatar(Uint8List bytes) =>
      _api.uploadAvatar(bytes);
  static Future<Uint8List?> getAvatar(String reference) =>
      _api.avatar(reference);
  static int get doctorId => _api.doctorId;
  static Future<Patient> getPatientProfile([int? ignoredNavigationId]) =>
      _api.profile();
  static Future<bool> updatePatientProfile(
    int ignoredNavigationId,
    Map<String, dynamic> data,
  ) => _api.updateProfile(data);
  static Future<List<Appointment>> getAppointments([
    int? ignoredNavigationId,
  ]) => _api.appointments();

  /// The existing list is complete/unpaginated. Read only completed candidates
  /// and require a finalized encounter; status 2 alone is not a result.
  // Đọc chi tiết kết quả theo từng nhóm lịch để giới hạn số yêu cầu đồng thời.
  static Future<List<Map<String, dynamic>>> getOfficialResults() async {
    final patient = patientId;
    final candidates = (await _api.appointments())
        .where((a) => a.confirmCondition == 2)
        .toList();
    if (auth.account?.patientId != patient) return [];
    final results = <Map<String, dynamic>>[];
    for (var offset = 0; offset < candidates.length; offset += 4) {
      final batch = candidates.skip(offset).take(4);
      final visits = await Future.wait(batch.map((a) => getVisit(a.id)));
      if (auth.account?.patientId != patient) return [];
      for (final visit in visits) {
        if (visit['appointment']['confirmCondition'] == 2 &&
            visit['encounter']?['finalizedAt'] != null)
          results.add(visit);
      }
    }
    results.sort((a, b) {
      final aa = Appointment.fromJson(
        Map<String, dynamic>.from(a['appointment'] as Map),
      );
      final bb = Appointment.fromJson(
        Map<String, dynamic>.from(b['appointment'] as Map),
      );
      final date = bb.apTime.compareTo(aa.apTime);
      return date != 0 ? date : bb.id.compareTo(aa.id);
    });
    return results;
  }

  static Future<List<dynamic>> getPatientAppointments([
    int? ignoredNavigationId,
  ]) => _api.patientAppointments();
  static Future<bool> createAppointment(Map<String, dynamic> data) =>
      _api.book(data);
  static Future<Map<String, dynamic>> submitBooking(
    Map<String, dynamic> data,
  ) async {
    final result = await _api.submitBooking(data);
    appointmentChanges.value++;
    return result;
  }
  static Future<List<String>> getTimeSlots() => _api.timeSlots();
  static Future<Map<String, dynamic>> getAvailability(
    String date, {
    int? excludeAppointmentId,
  }) => _api.availability(date, excludeAppointmentId: excludeAppointmentId);
  static Future<List<dynamic>> getAvailableDoctors(
    String dateTime, {
    int? excludeAppointmentId,
  }) => _api.availableDoctors(
    dateTime,
    excludeAppointmentId: excludeAppointmentId,
  );
  static Future<void> updateBooking(int id, Map<String, dynamic> data) async {
    await _api.updateBooking(id, data);
    appointmentChanges.value++;
  }

  static Future<void> cancelBooking(int id, {int? revision}) async {
    await _api.cancelBooking(id, revision: revision);
    appointmentChanges.value++;
  }
  // Coalesce only concurrent readers for the exact same session and revision.
  static final _pendingLists =
      <(HealthcareApi, int, int, int), Future<List<dynamic>>>{};
  // Dùng chung yêu cầu đang chờ trong phạm vi phiên hiện tại.
  static Future<List<dynamic>> getDoctorAppointments() {
    final key = (
      _api,
      auth.navigationEpoch,
      doctorId,
      appointmentChanges.value,
    );
    return _pendingLists.putIfAbsent(
      key,
      () => _api.doctorAppointments().whenComplete(() {
        _pendingLists.remove(key);
      }),
    );
  }

  static Future<Doctor> getDoctorProfile() => _api.doctorProfile();
  static Future<List<dynamic>> getPublicDoctorCredentials(int id) =>
      _api.publicDoctorCredentials(id);
  static Future<List<Doctor>> getAllDoctors() => _api.doctors();
  // Giới hạn danh sách được giới thiệu ở các màn dành cho bệnh nhân.
  static Future<List<Doctor>> getClinicDoctors() async {
    final doctors = await _api.doctors();
    final availability = await getAvailability(bookingDate(clinicNow()));
    final ids = (availability['doctors'] as List)
        .where((d) => d['active'] == true)
        .map((d) => d['id'])
        .toSet();
    return doctors.where((d) => d.id > 0 && ids.contains(d.id)).toList();
  }

  static Future<Doctor?> getPublicDoctor(int id) async {
    // Match the same active, managed clinic catalog used by the directory.
    // A legacy public row alone must not enable the booking CTA.
    for (final doctor in await getClinicDoctors()) {
      if (doctor.id == id) return doctor;
    }
    return null;
  }

  static Future<List<dynamic>> getDoctorShifts([int? ignoredNavigationId]) =>
      _api.doctorShifts();
  static Future<List<dynamic>> getUnacceptedAppointments([
    int? ignoredNavigationId,
  ]) => _api.pending();
  static Future<List<dynamic>> getAcceptedAppointments([
    int? ignoredNavigationId,
  ]) => _api.accepted();
  static Future<bool> confirmAppointment(int id, String note) =>
      _api.doctorAction('confirm-appointment', id, {
        'note': note,
        'confirmDate': DateTime.now().toIso8601String(),
      });
  static Future<bool> rejectAppointment(int id) =>
      _api.doctorAction('reject-appointment', id);
  static Future<bool> completeAppointment(int id) =>
      _api.doctorAction('complete-appointment', id);
  static Future<bool> missedAppointment(int id) =>
      _api.doctorAction('missed-appointment', id);
  static Future<bool> scheduleFollowUp({
    required int appointmentId,
    required String date,
    required String time,
    required String note,
  }) => _api.doctorAction('follow-up-appointment', appointmentId, {
    'date': date,
    'time': time,
    'note': note,
  });
  static Future<Uint8List> downloadPdf(int appointmentId) =>
      _api.pdf(appointmentId);
  static Future<Uint8List> downloadResultPdf(int id, {int? version}) =>
      _api.pdf(id, result: true, version: version);
  static Future<Map<String, dynamic>> getVisit(int id) => _api.visit(id);
  static Future<Map<String, dynamic>> visitAction(
    int id,
    String action,
    Map<String, dynamic> data,
  ) async {
    final result = await _api.visitAction(id, action, data);
    appointmentChanges.value++;
    return result;
  }

  static Future<int> pendingCount() => _api.pendingCount();
  static Future<Map<String, dynamic>> getFollowup(int id) => _api.followup(id);
  static Future<Map<String, dynamic>> saveFollowup(
    int source,
    Map<String, dynamic> body, {
    int? recommendationId,
  }) => _api.saveFollowup(source, body, recommendationId: recommendationId);
  static Future<Map<String, dynamic>> priorResult(int child) =>
      _api.priorResult(child);
  static Future<List<dynamic>> notifications({
    int? beforeId,
    int? limit,
    bool unread = false,
  }) => _api.notifications(beforeId: beforeId, limit: limit, unread: unread);
  static Future<Map<String, dynamic>> readNotification(int id) async {
    final read = await _api.readNotification(id);
    await notificationCount.refresh(invalidate: true);
    return read;
  }

  static Future<void> readAllNotifications() async {
    await _api.readAllNotifications();
    await notificationCount.refresh(invalidate: true);
  }
}
