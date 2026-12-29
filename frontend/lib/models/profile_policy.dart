import 'package:flutter/widgets.dart' show StringCharacters;
import 'booking_time.dart';

const profileLabels = {
  'name': 'Họ và tên',
  'birthDate': 'Ngày sinh',
  'gender': 'Giới tính',
  'phone': 'Số điện thoại',
  'address': 'Địa chỉ liên hệ',
  'cccd': 'CCCD',
  'hasBhyt': 'Tình trạng BHYT',
  'bhyt': 'Mã thẻ BHYT',
  'email': 'Email',
  'avatar': 'Ảnh đại diện',
};
DateTime? profileBirthDate(dynamic value) {
  if (value == null) return null;
  final day = value.toString().split('T').first;
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day))
    throw const FormatException('Ngày sinh không hợp lệ.');
  final d = DateTime.parse('${day}T00:00:00Z');
  if (d.toIso8601String().substring(0, 10) != day)
    throw const FormatException('Ngày sinh không hợp lệ.');
  return DateTime(d.year, d.month, d.day);
}

String profileDisplayDate(DateTime? date, {String missing = 'Chưa cập nhật'}) => date == null
    ? missing
    : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

String profileDateString(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
// Tính tuổi theo ngày sinh thực để hồ sơ thiếu ngày không thành trẻ sơ sinh.
int? ageFromBirthDate(DateTime? day, {DateTime? today}) {
  if (day == null) return null;
  final now = today ?? clinicNow();
  if (day.year < 1900 ||
      profileDateString(day).compareTo(profileDateString(now)) > 0)
    return null;
  return now.year -
      day.year -
      ((now.month < day.month || now.month == day.month && now.day < day.day)
          ? 1
          : 0);
}

class ProfilePolicy {
  final Map<String, dynamic> json;
  ProfilePolicy(this.json) {
    if (json['version'] != 1)
      throw const FormatException('Phiên bản quy tắc hồ sơ chưa được hỗ trợ.');
  }
  int? limit(String field) => (json['maxLengths'] as Map)[field] as int?;
  String? validate(String field, String? raw, {bool? hasBhyt}) {
    final value = (raw ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
    final required = (json['required'] as List).contains(field);
    if (value.isEmpty)
      return required || field == 'bhyt' && hasBhyt == true
          ? 'Vui lòng bổ sung ${profileLabels[field]}.'
          : null;
    if (limit(field) != null && value.characters.length > limit(field)!)
      return 'Tối đa ${limit(field)} ký tự.';
    if (field == 'name' &&
        (value.characters.length < 2 ||
            !RegExp(
              json['namePattern'] as String,
              unicode: true,
            ).hasMatch(value) ||
            !RegExp(r'\p{L}', unicode: true).hasMatch(value)))
      return 'Nhập họ tên bằng chữ; có thể dùng tiếng Việt có dấu.';
    if (field == 'address' &&
        (value.characters.length < 5 ||
            !RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(value)))
      return 'Nhập địa chỉ từ5–255 ký tự.';
    final pattern = json['${field}Pattern'];
    final checked = field == 'phone'
        ? value.replaceAll(RegExp(r'[\s()-]'), '')
        : field == 'bhyt'
        ? value.toUpperCase()
        : value;
    if (pattern is String &&
        !RegExp(pattern, unicode: field == 'name').hasMatch(checked))
      return switch (field) {
        'phone' => 'Số điện thoại cần8–15 chữ số, cho phép + đầu.',
        'cccd' => 'CCCD nếu khai cần12 chữ số.',
        'bhyt' => 'Mã BHYT cần10 chữ số hoặc15 ký tự chữ/số.',
        _ => 'Thông tin chưa hợp lệ.',
      };
    return null;
  }
}
