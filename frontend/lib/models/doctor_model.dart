class Doctor {
  final String specialty, description, avatar;
  final num? experience;
  // Zero is the legacy database default, not evidence of declared experience.
  String? get experienceLabel => experience != null && experience! > 0
      ? '${experience!.toString().replaceFirst(RegExp(r"\.0$"), "")} năm kinh nghiệm'
      : null;
  bool get isDemo => isDemoDoctorName(name);
  String get displayName => doctorDisplayName(name, id);
  String get displaySpecialty => specialty
      .replaceFirst(
        RegExp(r'\s*[—–-]\s*dữ liệu tổng hợp\s*$', caseSensitive: false),
        '',
      )
      .trim();
  final int id;
  final String name;
  final int age;
  final DateTime? dateOfBirth;
  final String phone;
  final String address;
  final String email;
  final String gender;

  Doctor({
    this.specialty = '',
    this.description = '',
    this.avatar = '',
    this.experience,
    required this.id,
    required this.name,
    required this.age,
    required this.dateOfBirth,
    required this.phone,
    required this.address,
    required this.email,
    required this.gender,
  });

  // Hàm chuyển đổi từ JSON (NestJS) sang Object (Flutter)
  factory Doctor.fromJson(Map<String, dynamic> json) {
    return Doctor(
      specialty: json['specialty']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      avatar: json['avatar']?.toString() ?? '',
      experience: json['experience'] is num
          ? json['experience']
          : num.tryParse('${json['experience']}'),
      id: json['id'] ?? 0,
      name: json['name'] ?? 'Chưa cập nhật',
      age: json['age'] ?? 0,
      dateOfBirth: json['dateOfBirth'] != null
          ? DateTime.parse(json['dateOfBirth'])
          : null,
      phone: json['phone'] ?? '',
      address: json['address'] ?? '',
      email: json['email'] ?? '',
      gender: json['gender'] ?? '',
    );
  }

  // Hàm chuyển đổi ngược từ Object sang JSON (khi cần gửi dữ liệu lên)
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'age': age,
      'dateOfBirth': dateOfBirth?.toIso8601String(),
      'phone': phone,
      'address': address,
      'email': email,
      'gender': gender,
    };
  }
}

bool isDemoDoctorName(String name) =>
    RegExp(r'\b(DEMO|Synthetic)\b|^bk_', caseSensitive: false).hasMatch(name);
// Chuẩn hóa tên trình bày mà không thay giá trị hồ sơ lưu trên máy chủ.
String doctorDisplayName(String name, int id) {
  if (RegExp(r'^bk_|Synthetic', caseSensitive: false).hasMatch(name))
    return 'Bác sĩ BS-$id';
  final value = name
      .replaceAll(RegExp(r'\s*\([a-f0-9]{8,}\)\s*$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\(\s*DEMO\s*\)\s*$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\bDEMO\b\s*', caseSensitive: false), '')
      .trim();
  return value.isEmpty || value == 'Chưa cập nhật' ? 'Bác sĩ BS-$id' : value;
}
