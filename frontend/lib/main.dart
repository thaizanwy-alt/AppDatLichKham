import 'widgets/care_panel.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'widgets/notifications_screen.dart';
// import 'package:flutter/material.dart';
// import 'package:google_fonts/google_fonts.dart';
// // import 'package:shared_preferences/shared_preferences.dart'; // 🌟 Tạm ẩn: Bộ nhớ đệm để check đăng nhập

// import 'services/api_service.dart';

// // --- TẠM ẨN CÁC MÀN HÌNH BỆNH NHÂN ---
// // import 'views/patient/main_screen.dart';
// // import 'views/patient/login_screen.dart';
// // import 'views/patient/patient_home_screen.dart';

// // 🌟 MỞ IMPORT MÀN HÌNH BÁC SĨ
// import 'views/doctor/doctor_main_screen.dart';

// void main() async {
//   WidgetsFlutterBinding.ensureInitialized();

//   // Test kết nối API
//   await ApiService.testConnection();

//   // 🌟 Tạm ẩn logic check login bệnh nhân để vô thẳng app Bác sĩ
//   // final prefs = await SharedPreferences.getInstance();
//   // final bool isLoggedIn = prefs.getBool('isLoggedIn') ?? false;

//   runApp(const MyApp()); // Đã gỡ biến isLoggedIn ra
// }

// class MyApp extends StatelessWidget {
//   const MyApp({super.key});

//   @override
//   Widget build(BuildContext context) {
//     return MaterialApp(
//       title: 'Medical App - Doctor Portal',
//       debugShowCheckedModeBanner: false,
//       theme: ThemeData(
//         useMaterial3: true,
//         colorScheme: ColorScheme.fromSeed(
//           seedColor: Colors.teal,
//           primary: Colors.teal,
//         ),
//         textTheme: GoogleFonts.beVietnamProTextTheme(
//           Theme.of(context).textTheme,
//         ),
//       ),
//       // 🌟 ÉP LUÔN VÀO MÀN HÌNH BÁC SĨ KHI MỞ APP
//       home: const DoctorMainScreen(),
//     );
//   }
// }
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:async';
import 'models/auth_model.dart';
import 'services/api_client.dart';
import 'services/api_config.dart';
import 'services/auth_service.dart';
import 'services/token_store.dart';
import 'views/doctor/doctor_main_screen.dart';
import 'widgets/api_error.dart';
import 'widgets/patient_surface.dart';

import 'services/api_service.dart';

//--- CÁC MÀN HÌNH BỆNH NHÂN ---
import 'views/patient/main_screen.dart';
import 'views/patient/login_screen.dart';
import 'views/admin/admin_main_screen.dart';

// Dùng vai trò máy chủ xác nhận để mở đúng trang sau khi đăng nhập hoặc khôi phục phiên.
Widget verifiedRoleHome(AccountIdentity account) => switch (account.role) {
  AccountRole.patient => const MainScreen(),
  AccountRole.doctor => const DoctorMainScreen(),
  AccountRole.admin => const AdminMainScreen(),
};

const patientWeb = kIsWeb && bool.fromEnvironment('PATIENT_WEB');
const adminOnlyWeb = kIsWeb && bool.fromEnvironment('ADMIN_ONLY_WEB');

class _MedAiScrollBehavior extends MaterialScrollBehavior {
  const _MedAiScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.trackpad,
  };
}

// Khởi tạo Flutter trước khi ứng dụng đọc phiên và kết nối dịch vụ.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiConfig.loadOverride();

  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  final AuthService? auth;
  final Widget Function(AccountIdentity)? roleHomeBuilder;
  final bool adminWeb;
  final bool allowAdminLogin;
  const MyApp({
    super.key,
    this.auth,
    this.roleHomeBuilder,
    this.adminWeb = adminOnlyWeb,
    this.allowAdminLogin = kIsWeb && !patientWeb,
  });
  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final AuthService auth;
  bool _patientOwnHeader = true;
  @override
  void initState() {
    super.initState();
    auth =
        widget.auth ??
        AuthService(api: ApiClient(), store: platformTokenStore());
    ApiService.configure(auth);
    unawaited(_restore());
  }

  // Giới hạn vai trò khôi phục theo cổng Web hoặc ứng dụng di động.
  Future<void> _restore() => auth.restore(
    allowedRoles: widget.adminWeb
        ? const {AccountRole.admin}
        : patientWeb
        ? const {AccountRole.patient}
        : widget.allowAdminLogin
        ? const {AccountRole.patient, AccountRole.doctor, AccountRole.admin}
        : const {AccountRole.patient, AccountRole.doctor},
  );

  @override
  void dispose() {
    if (widget.auth == null) auth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: auth,
      builder: (context, _) => MaterialApp(
        key: ValueKey(auth.navigationEpoch),
        scrollBehavior: const _MedAiScrollBehavior(),
        locale: const Locale('vi', 'VN'),
        supportedLocales: const [Locale('vi', 'VN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        ),
        title: 'MedAI · Phòng khám thông minh',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.teal,
            primary: Colors.teal,
          ),
          // All three portals must start without a font CDN.
          fontFamily: 'Roboto',
        ),
        home: _sessionHome(),
      ),
    );
  }

  // Hiển thị đúng điểm vào trong lúc chờ xác thực và khi phiên không còn hợp lệ.
  Widget _sessionHome() {
    if (auth.status == AuthStatus.loading) {
      if (!widget.adminWeb) return const MedAiStartup();
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Đang xác minh phiên…'),
            ],
          ),
        ),
      );
    }
    if (auth.status == AuthStatus.unavailable) {
      return Scaffold(
        body: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ApiErrorPanel(
              message: auth.message ?? 'Không thể xác minh phiên.',
              retry: () => unawaited(_restore()),
            ),
            TextButton(
              onPressed: () => unawaited(auth.logout()),
              child: const Text('Đăng xuất'),
            ),
          ],
        ),
      );
    }
    final account = auth.account;
    if (account == null) {
      _patientOwnHeader = true;
      if (patientWeb) return const LoginScreen(role: AccountRole.patient);
      return LoginPortal(
        adminWeb: widget.adminWeb,
        allowAdminLogin: widget.allowAdminLogin,
      );
    }
    final home =
        widget.roleHomeBuilder?.call(account) ??
        (account.role == AccountRole.patient
            ? MainScreen(
                onOwnHeaderChanged: (ownHeader) {
                  if (mounted) setState(() => _patientOwnHeader = ownHeader);
                },
              )
            : verifiedRoleHome(account));
    return Scaffold(
      // The Patient shell needs the original keyboard inset to hide its tabs.
      resizeToAvoidBottomInset:
          account.role != AccountRole.patient || widget.roleHomeBuilder != null,
      appBar:
          (account.role == AccountRole.doctor ||
                  account.role == AccountRole.patient && _patientOwnHeader) &&
              widget.roleHomeBuilder == null
          ? null
          : AppBar(
              title: Text(switch (account.role) {
                AccountRole.patient => 'Bệnh nhân',
                AccountRole.doctor => 'Bác sĩ',
                AccountRole.admin => 'Quản trị viên',
              }),
              actions: [
                if (account.role == AccountRole.admin &&
                    widget.roleHomeBuilder == null)
                  const StaffBell(admin: true),
                if (account.role == AccountRole.patient)
                  const PatientNotificationBell(),
                IconButton(
                  tooltip: 'Đăng xuất',
                  onPressed: () => unawaited(auth.logout()),
                  icon: const Icon(Icons.logout),
                ),
              ],
            ),
      body: home,
    );
  }
}
