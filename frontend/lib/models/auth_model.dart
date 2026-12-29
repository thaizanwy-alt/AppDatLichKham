import 'dart:convert';

enum AccountRole { patient, doctor, admin }

class AccountIdentity {
  final String id;
  final AccountRole role;
  final int? patientId;
  final int? doctorId;
  const AccountIdentity({
    required this.id,
    required this.role,
    this.patientId,
    this.doctorId,
  });

  factory AccountIdentity.fromJson(Map<String, dynamic> json) {
    final role = switch (json['role']) {
      'PATIENT' => AccountRole.patient,
      'DOCTOR' => AccountRole.doctor,
      'ADMIN' => AccountRole.admin,
      _ => throw const FormatException('Unknown account role'),
    };
    final id = json['id'];
    final patient = json['patientId'];
    final doctor = json['doctorId'];
    if (id is! String ||
        id.isEmpty ||
        (role == AccountRole.patient &&
            (patient is! int || patient < 1 || doctor != null)) ||
        (role == AccountRole.doctor &&
            (doctor is! int || doctor < 1 || patient != null)) ||
        (role == AccountRole.admin && (patient != null || doctor != null))) {
      throw const FormatException('Invalid account identity');
    }
    return AccountIdentity(
      id: id,
      role: role,
      patientId: patient as int?,
      doctorId: doctor as int?,
    );
  }
  Map<String, dynamic> toJson() => {
    'id': id,
    'role': role.name.toUpperCase(),
    'patientId': patientId,
    'doctorId': doctorId,
  };
}

class AuthSession {
  final String accessToken;
  final AccountIdentity account;
  final DateTime expiresAt;
  const AuthSession({
    required this.accessToken,
    required this.account,
    required this.expiresAt,
  });

  // This is only an expiry precheck. The backend verifies the token signature and identity.
  static DateTime tokenExpiry(String token) {
    final parts = token.split('.');
    if (parts.length != 3) throw const FormatException('Invalid access token');
    final claims =
        jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))))
            as Map<String, dynamic>;
    final exp = claims['exp'];
    if (exp is! int) throw const FormatException('Missing token expiry');
    return DateTime.fromMillisecondsSinceEpoch(exp * 1000, isUtc: true);
  }

  factory AuthSession.fromJson(Map<String, dynamic> json, DateTime now) {
    final token = json['accessToken'];
    final ttl = json['expiresIn'];
    if (token is! String ||
        ttl is! int ||
        ttl <= 0 ||
        json['tokenType'] != 'Bearer') {
      throw const FormatException('Invalid auth session');
    }
    final jwtExpiry = tokenExpiry(token);
    final ttlExpiry = now.toUtc().add(Duration(seconds: ttl));
    return AuthSession(
      accessToken: token,
      account: AccountIdentity.fromJson(
        json['account'] as Map<String, dynamic>,
      ),
      expiresAt: jwtExpiry.isBefore(ttlExpiry) ? jwtExpiry : ttlExpiry,
    );
  }
}
