import 'profile_policy.dart';
enum Gender { male, female, other, unknown }

class Patient {
  final int id;
  final String name;
  final Gender gender;
  int? get age => ageFromBirthDate(birthDate);
  final DateTime? birthDate;
  final String email;
  final String phone;
  final String address;
  final String avatar;
  // Thêm theo yêu cầu của Quý
  final String cccd;
  final String bhyt;
  final bool? hasBhyt;
  final ProfilePolicy? profilePolicy;
  final bool? readyToBook;
  final List<String> missingProfileFields;
  final DateTime? bhytExpiry;

  Patient({
    required this.id,
    required this.name,
    required this.gender,
    int? age,
    required this.birthDate,
    required this.email,
    required this.phone,
    required this.address,
    required this.avatar,
    required this.cccd,
    required this.bhyt,
    this.hasBhyt,
    this.profilePolicy,
    this.readyToBook,
    this.missingProfileFields=const [],
    this.bhytExpiry,
  });

  // Hàm chuyển từ JSON (Backend) sang Object (Flutter)
  factory Patient.fromJson(Map<String, dynamic> json) {
    return Patient(
      id: json['id'],
      name: json['name'],
      gender: switch (json['gender']) { 'male' || 'Nam' || 'Gender.male' => Gender.male,
        'female' || 'Nữ' || 'Gender.female' => Gender.female, 'other' || 'Khác' => Gender.other, _ => Gender.unknown },
      birthDate: profileBirthDate(json['birthDate']),
      email: json['email'] ?? '',
      phone: json['phone'] ?? '',
      address: json['address'] ?? '',
      avatar: json['avatar'] ?? '',
      cccd: json['cccd'] ?? '', // Phòng hờ backend chưa có
      bhyt: json['bhyt'] ?? '',
      hasBhyt: json['hasBhyt'] as bool?,
      profilePolicy: json['profilePolicy'] is Map ? ProfilePolicy(Map<String,dynamic>.from(json['profilePolicy'])) : null,
      readyToBook: json['bookingReadiness']?['complete'] as bool?,
      missingProfileFields: (json['bookingReadiness']?['fields'] as List? ?? []).map((f)=>f['field'] as String).toList(),
      bhytExpiry: json['bhytExpiry'] != null
          ? DateTime.parse(json['bhytExpiry'])
          : null,
    );
  }
}
