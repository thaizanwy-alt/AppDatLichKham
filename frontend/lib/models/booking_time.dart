// Clinic wall clock is always Vietnam UTC+7, independent of device timezone.
const appointmentDuration = Duration(minutes: 15);
DateTime clinicTime(DateTime instant) =>
    instant.toUtc().add(const Duration(hours: 7));
DateTime clinicNow() => clinicTime(DateTime.now());
String bookingInstant(DateTime day, String slot) {
  final parts = slot.split(':');
  return DateTime.utc(
    day.year,
    day.month,
    day.day,
    int.parse(parts[0]) - 7,
    int.parse(parts[1]),
  ).toIso8601String();
}

// A date-only calendar value is not an instant. Never shift it via device time.
String clinicDateLabel(Object? iso) {
  final parts = iso?.toString().split('-');
  if (parts == null || parts.length != 3) return 'Chưa cập nhật';
  return parts.reversed.join('/');
}

String appointmentStatus(int code, [String? source, String? care]) =>
    switch (care) {
      'PAUSED' => 'Tạm gián đoạn',
      'PATIENT' => 'Chờ bệnh nhân',
      'DOCTOR' => 'Chờ nhận chuyển giao',
      'REQUEST' => 'Cần chuyển giao',
      'SUPPORT' => 'Cần hỗ trợ',
      'CLOSED' => 'Kết thúc chưa hoàn thành',
      _ => switch (code) {
        0 => 'Chờ duyệt',
        1 => 'Đã xác nhận',
        2 => 'Đã khám xong',
        5 => 'Đã tiếp nhận',
        6 => 'Đang khám',
        3 => 'Vắng mặt',
        4 => 'Hẹn tái khám',
        -1 => 'Bác sĩ từ chối',
        7 => 'Kết thúc chưa hoàn thành',
        -2 => switch (source) {
          'SELF' => 'Bệnh nhân đã hủy',
          'ADMIN' => 'Cơ sở khám đã hủy',
          'CHANGE' => 'Bệnh nhân hủy do đổi ca',
          'DOCTOR' => 'Bác sĩ đã hủy',
          _ => 'Đã hủy',
        },
        _ => 'Trạng thái chưa xác định',
      },
    };
bool canChangeAppointment(int code, DateTime instant) =>
    [0, 1, 4].contains(code) && instant.isAfter(DateTime.now());

// Every new selection invalidates all older availability responses.
class LatestBookingRequest {
  int _version = 0;
  int begin() => ++_version;
  bool isCurrent(int version) => version == _version;
}
