import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/models/booking_time.dart';
import 'package:frontend/views/doctor/clinic_shift_screen.dart';
import 'package:frontend/widgets/care_panel.dart';

void main() {
  test('cancellation requires evidence', () {
    expect(appointmentStatus(-2), 'Đã hủy');
    expect(appointmentStatus(-2, 'SELF'), 'Bệnh nhân đã hủy');
    expect(appointmentStatus(-2, 'ADMIN'), 'Cơ sở khám đã hủy');
    expect(appointmentStatus(-2, 'CHANGE'), 'Bệnh nhân hủy do đổi ca');
  });
  test('leave and care labels', () {
    expect(leaveLabel({'leaveState': 'APPROVED'}), 'Đã nghỉ');
    expect(leaveLabel({'leaveState': 'PENDING'}), 'Chờ duyệt nghỉ');
    expect(
      leaveLabel({'leaveState': 'PENDING', 'leaveKind': 'URGENT'}),
      'Tạm ngừng nhận lịch',
    );
    expect(leaveLabel({'date': '2001-01-01', 'end': '17:00'}), 'Đã kết thúc');
    expect(careTitle({'care': 'CLOSED'}), 'Kết thúc chưa hoàn thành');
    expect(careTitle({'care': 'PAUSED'}), 'Tạm gián đoạn');
  });
}
