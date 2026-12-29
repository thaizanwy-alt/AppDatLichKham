import 'dart:typed_data';
import '../models/patient_model.dart';
import '../models/doctor_model.dart';
import '../models/appointment_model.dart';
import '../models/auth_model.dart';
import 'api_client.dart';
import 'auth_service.dart';

class HealthcareApi {
  final AuthService auth;
  HealthcareApi(this.auth);
  ApiClient get client => auth.api;
  Future<Patient> uploadAvatar(Uint8List bytes) async => Patient.fromJson(
    Map<String, dynamic>.from(
      await client.json('POST', '/patient/$patientId/avatar', fileBytes: bytes)
          as Map,
    ),
  );
  Future<Uint8List?> avatar(String reference) async {
    if (!RegExp(
      '^/patient/$patientId/avatar/[a-f0-9]{32}\\.jpg\$',
    ).hasMatch(reference))
      return null;
    final r = await client.request('GET', reference);
    if (!(r.headers['content-type'] ?? '').startsWith('image/jpeg')) {
      throw const ApiFailure(
        ApiFailureKind.protocol,
        'Ảnh đại diện không hợp lệ.',
      );
    }
    return r.bodyBytes;
  }

  int get patientId {
    final account = auth.account;
    if (account?.role != AccountRole.patient || account?.patientId == null)
      throw const ApiFailure(
        ApiFailureKind.unauthorized,
        'Cần phiên Bệnh nhân đã xác minh.',
      );
    return account!.patientId!;
  }

  int get doctorId {
    final account = auth.account;
    if (account?.role != AccountRole.doctor || account?.doctorId == null)
      throw const ApiFailure(
        ApiFailureKind.unauthorized,
        'Cần phiên Bác sĩ đã xác minh.',
      );
    return account!.doctorId!;
  }

  Future<Patient> profile() async => Patient.fromJson(
    await client.json('GET', '/patient/$patientId') as Map<String, dynamic>,
  );
  Future<bool> updateProfile(Map<String, dynamic> data) async {
    await client.json('PATCH', '/patient/$patientId', body: data);
    return true;
  }

  Future<List<dynamic>> patientAppointments() async =>
      await client.json('GET', '/patient/$patientId/appointments')
          as List<dynamic>;
  Future<List<Appointment>> appointments() async =>
      (await patientAppointments())
          .map((row) => Appointment.fromJson(row as Map<String, dynamic>))
          .toList();
  Future<bool> book(Map<String, dynamic> data) async {
    await submitBooking(data);
    return true;
  }

  // Chuyển bản xác nhận từ form sang API và giữ mã lịch do máy chủ trả.
  Future<Map<String, dynamic>> submitBooking(Map<String, dynamic> data) async {
    // Patient identity is supplied from the verified session, never navigation arguments.
    final result = await client.json(
      'POST',
      '/patient/create-appointment',
      body: {...data, 'patientId': patientId},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  Future<List<String>> timeSlots() async =>
      (await client.json('GET', '/patient/time-slots', authorized: false)
              as List)
          .cast<String>();
  Future<Map<String, dynamic>> availability(
    String date, {
    int? excludeAppointmentId,
  }) async => Map<String, dynamic>.from(
    await client.json(
          'GET',
          '/patient/availability',
          query: {
            'date': date,
            if (excludeAppointmentId != null)
              'excludeAppointmentId': '$excludeAppointmentId',
          },
        )
        as Map,
  );
  Future<List<dynamic>> availableDoctors(
    String dateTime, {
    int? excludeAppointmentId,
  }) async =>
      await client.json(
            'GET',
            '/patient/available-doctors',
            query: {
              'dateTime': dateTime,
              if (excludeAppointmentId != null)
                'excludeAppointmentId': '$excludeAppointmentId',
            },
          )
          as List<dynamic>;
  Future<void> updateBooking(int id, Map<String, dynamic> data) async {
    patientId;
    await client.json('PUT', '/patient/edit-appointment/$id', body: data);
  }

  Future<void> cancelBooking(int id, {int? revision}) async {
    patientId;
    await client.json(
      'POST',
      '/patient/cancel-appointment/$id',
      body: {if (revision != null) 'expectedRevision': revision},
    );
  }

  Future<List<dynamic>> doctorAppointments() async =>
      await client.json('GET', '/doctor/list-appointments/$doctorId')
          as List<dynamic>;
  Future<Doctor> doctorProfile() async {
    final id = doctorId;
    final profile = Doctor.fromJson(
      await client.json('GET', '/doctor/profile/$id') as Map<String, dynamic>,
    );
    if (profile.id != id) {
      throw const ApiFailure(
        ApiFailureKind.protocol,
        'Hồ sơ trả về không khớp với tài khoản bác sĩ.',
      );
    }
    return profile;
  }

  Future<List<dynamic>> publicDoctorCredentials(int id) async =>
      await client.json('GET', '/doctor/$id/credentials', authorized: false)
          as List<dynamic>;

  Future<List<Doctor>> doctors() async =>
      (await client.json('GET', '/doctor/list', authorized: false) as List)
          .map((row) => Doctor.fromJson(row as Map<String, dynamic>))
          .toList();
  Future<List<dynamic>> doctorShifts() async =>
      await client.json('GET', '/doctor/list-shift/$doctorId') as List<dynamic>;
  Future<List<dynamic>> pending() async =>
      await client.json('GET', '/doctor/list-unAcpappointment/$doctorId')
          as List<dynamic>;
  Future<List<dynamic>> accepted() async =>
      await client.json('GET', '/doctor/list-appointment/$doctorId')
          as List<dynamic>;
  Future<bool> doctorAction(
    String action,
    int id, [
    Map<String, dynamic>? data,
  ]) async {
    doctorId; // Require a verified Doctor identity before making the request; backend checks assignment.
    await client.json('POST', '/doctor/$action/$id', body: data);
    return true;
  }

  // Phân biệt phiếu theo phiên bản đã chọn với kết quả mới nhất.
  Future<Uint8List> pdf(
    int appointmentId, {
    bool result = false,
    int? version,
  }) async {
    if (appointmentId < 1)
      throw const ApiFailure(
        ApiFailureKind.validation,
        'Mã lịch hẹn không hợp lệ.',
      );
    final epoch = auth.navigationEpoch;
    final response = await client.request(
      'GET',
      result
          ? version == null
                ? '/visits/$appointmentId/result-pdf'
                : '/visits/$appointmentId/versions/$version/result-pdf'
          : '/appointments/$appointmentId/pdf',
    );
    if (epoch != auth.navigationEpoch || !auth.hasSession)
      throw const ApiFailure(
        ApiFailureKind.unauthorized,
        'Phiên đã thay đổi. Vui lòng tải lại tài liệu.',
      );
    final bytes = response.bodyBytes;
    if (!(response.headers['content-type'] ?? '').toLowerCase().startsWith(
          'application/pdf',
        ) ||
        bytes.length < 5 ||
        bytes.length > 20 * 1024 * 1024 ||
        String.fromCharCodes(bytes.take(5)) != '%PDF-') {
      throw const ApiFailure(
        ApiFailureKind.protocol,
        'Tài liệu PDF không hợp lệ hoặc vượt quá 20 MB.',
      );
    }
    return bytes;
  }

  Future<Map<String, dynamic>> visit(int id) async =>
      Map<String, dynamic>.from(await client.json('GET', '/visits/$id') as Map);
  Future<int> pendingCount() async {
    doctorId;
    final value = await client.json('GET', '/doctor/pending-count') as Map;
    final count = value['count'];
    if (count is! int || count < 0)
      throw const FormatException('Invalid count');
    return count;
  }

  Future<Map<String, dynamic>> followup(int id) async =>
      Map<String, dynamic>.from(
        await client.json('GET', '/followups/$id') as Map,
      );
  Future<Map<String, dynamic>> saveFollowup(
    int source,
    Map<String, dynamic> body, {
    int? recommendationId,
  }) async => Map<String, dynamic>.from(
    await client.json(
          recommendationId == null ? 'POST' : 'PATCH',
          recommendationId == null
              ? '/visits/$source/followup-recommendation'
              : '/followups/$recommendationId',
          body: body,
        )
        as Map,
  );
  Future<Map<String, dynamic>> priorResult(int child) async =>
      Map<String, dynamic>.from(
        await client.json('GET', '/visits/$child/prior-result') as Map,
      );
  // Chuyển thao tác của bác sĩ tới lượt cụ thể kèm phiên bản đang hiển thị.
  Future<Map<String, dynamic>> visitAction(
    int id,
    String action,
    Map<String, dynamic> data,
  ) async => Map<String, dynamic>.from(
    await client.json('POST', '/visits/$id/$action', body: data) as Map,
  );
  Future<List<dynamic>> notifications({
    int? beforeId,
    int? limit,
    bool unread = false,
  }) async =>
      await client.json(
            'GET',
            '/notifications',
            query: {
              if (beforeId != null) 'beforeId': '$beforeId',
              if (limit != null) 'limit': '$limit',
              if (unread) 'unread': 'true',
            },
          )
          as List<dynamic>;
  Future<int> unreadNotifications() async {
    final result =
        await client.json('GET', '/notifications/unread-count') as Map;
    if (result['count'] is! int || result['count'] < 0)
      throw const FormatException('Invalid unread count');
    return result['count'] as int;
  }

  Future<void> readAllNotifications() async {
    await client.json('PATCH', '/notifications/read-all');
  }

  Future<Map<String, dynamic>> readNotification(int id) async {
    return Map<String, dynamic>.from(
      await client.json('PATCH', '/notifications/$id/read') as Map,
    );
  }
}
