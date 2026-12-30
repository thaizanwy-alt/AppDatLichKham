import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../debug/ime_diagnostics_screen.dart';
import '../../models/auth_model.dart';
import '../../services/api_config.dart';
import '../../services/api_service.dart';
import '../../services/auth_service.dart';
import '../../widgets/api_error.dart';
import 'register_screen.dart';

const _background = Color(0xFFF4F8F7);
const _ink = Color(0xFF122A31);
const _muted = Color(0xFF476066);
const _border = Color(0xFFCDDEDB);
const _teal = Color(0xFF00665E);
const _blue = Color(0xFF24467D);
const _navy = Color(0xFF18334E);
const _mint = Color(0xFFE1F3ED);
const _paleBlue = Color(0xFFE8F0FE);

extension _PortalRole on AccountRole {
  String get label => switch (this) {
    AccountRole.patient => 'Bệnh nhân',
    AccountRole.doctor => 'Bác sĩ',
    AccountRole.admin => 'Quản trị viên',
  };

  Color get color => switch (this) {
    AccountRole.patient => _teal,
    AccountRole.doctor => _blue,
    AccountRole.admin => _navy,
  };
}

class LoginPortal extends StatelessWidget {
  final bool adminWeb;
  final bool allowAdminLogin;
  const LoginPortal({
    super.key,
    required this.adminWeb,
    this.allowAdminLogin = false,
  });

  @override
  Widget build(BuildContext context) => adminWeb
      ? const LoginScreen(role: AccountRole.admin)
      : RoleSelectionScreen(allowAdminLogin: allowAdminLogin);
}

class RoleSelectionScreen extends StatefulWidget {
  final bool allowAdminLogin;
  const RoleSelectionScreen({super.key, this.allowAdminLogin = false});

  @override
  State<RoleSelectionScreen> createState() => _RoleSelectionScreenState();
}

class _RoleSelectionScreenState extends State<RoleSelectionScreen> {
  Future<void> _configureServer() async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => const _ServerConfigDialog(),
    );
    if (changed == true && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => _MobilePage(
    gap: 55,
    diagnostics: imeDiagnosticsEnabled,
    children: [
      const _Heading('Chọn vai trò', 'Mở khu vực phù hợp để đăng nhập.'),
      if (ApiService.auth.message case final message?) _StatusMessage(message),
      for (final (role, symbol, subtitle, background) in [
        (AccountRole.patient, 'B', 'Đặt lịch và xem kết quả khám.', _mint),
        (
          AccountRole.doctor,
          '+',
          'Xem lịch khám và xử lý lượt khám.',
          _paleBlue,
        ),
        (
          AccountRole.admin,
          'Q',
          widget.allowAdminLogin
              ? 'Quản lý bác sĩ, lịch khám và điều phối.'
              : 'Mở cổng Admin Web.',
          Colors.white,
        ),
      ])
        Material(
          color: background,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    role == AccountRole.admin && !widget.allowAdminLogin
                    ? const AdminWebGuide()
                    : LoginScreen(
                        role: role,
                        allowAdminLogin: widget.allowAdminLogin,
                      ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 42,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Center(
                        child: Text(symbol, style: _bold(18, role.color)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(role.label, style: _bold(16, role.color)),
                        const SizedBox(height: 3),
                        Text(subtitle, style: _body(12)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 21, color: role.color),
                ],
              ),
            ),
          ),
        ),
      if (!kIsWeb)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('server-config-button'),
            onPressed: _configureServer,
            icon: const Icon(Icons.dns_outlined, size: 18),
            label: Text(
              ApiConfig.hasCustomBaseUrl
                  ? 'Máy chủ: ${ApiConfig.baseUrl}'
                  : 'Cấu hình máy chủ (LAN / Tunnel)',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
    ],
  );
}

class _ServerConfigDialog extends StatefulWidget {
  const _ServerConfigDialog();

  @override
  State<_ServerConfigDialog> createState() => _ServerConfigDialogState();
}

class _ServerConfigDialogState extends State<_ServerConfigDialog> {
  late final TextEditingController _url = TextEditingController(
    text: ApiConfig.baseUrl,
  );
  bool _testing = false;
  String? _status;
  bool _ok = false;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _status = null;
      _ok = false;
    });
    try {
      final result = await ApiConfig.probeServer(_url.text);
      if (!mounted) return;
      if (result.resolvedUrl != null && result.resolvedUrl != _url.text.trim()) {
        _url.text = result.resolvedUrl!;
      }
      setState(() {
        _ok = result.ok;
        _status = result.message;
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _save() async {
    final normalized = ApiConfig.normalizeServerUrl(_url.text);
    if (normalized == null) {
      setState(() {
        _ok = false;
        _status = 'Địa chỉ máy chủ không hợp lệ.';
      });
      return;
    }
    await ApiConfig.setOverride(normalized);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _reset() async {
    await ApiConfig.setOverride(null);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Cấu hình địa chỉ máy chủ'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        const Text(
          'Nhập địa chỉ IP LAN (ví dụ http://192.168.1.10:3396) hoặc đường dẫn Cloudflare Tunnel kèm /api (ví dụ https://xxx.trycloudflare.com/api).',
        ),
        TextField(
          key: const ValueKey('server-url-input'),
          controller: _url,
          enabled: !_testing,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Địa chỉ API',
            hintText: 'http://192.168.1.10:3396',
            border: OutlineInputBorder(),
          ),
        ),
        if (_status != null)
          Text(
            _status!,
            style: TextStyle(
              color: _ok ? _teal : Theme.of(context).colorScheme.error,
              fontSize: 13,
            ),
          ),
      ],
    ),
    actions: [
      if (ApiConfig.hasCustomBaseUrl)
        TextButton(
          onPressed: _testing ? null : _reset,
          child: const Text('Mặc định'),
        ),
      TextButton(
        onPressed: _testing ? null : _test,
        child: Text(_testing ? 'Đang thử…' : 'Kiểm tra kết nối'),
      ),
      TextButton(
        onPressed: _testing ? null : () => Navigator.pop(context, false),
        child: const Text('Đóng'),
      ),
      FilledButton(
        onPressed: _testing ? null : _save,
        child: const Text('Lưu'),
      ),
    ],
  );
}

class LoginScreen extends StatefulWidget {
  final AccountRole role;
  final bool allowAdminLogin;
  const LoginScreen({
    super.key,
    required this.role,
    this.allowAdminLogin = false,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final role = widget.role;
    final form = _CredentialsForm(
      key: _formKey,
      role: role,
      allowAdminLogin: widget.allowAdminLogin,
    );
    if (role == AccountRole.admin) return _AdminPage(form: form);
    return _MobilePage(gap: 38, children: [form]);
  }
}

class AdminWebGuide extends StatefulWidget {
  const AdminWebGuide({super.key});

  @override
  State<AdminWebGuide> createState() => _AdminWebGuideState();
}

class _AdminWebGuideState extends State<AdminWebGuide> {
  bool _opening = false;
  String? _error;

  Future<void> _open() async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _error = null;
    });
    final uri = ApiConfig.webAddress(ApiConfig.adminWebUrl);
    final client = http.Client();
    try {
      if (uri == null) throw const FormatException('Missing Admin Web URL');
      final request = http.Request('GET', uri)..followRedirects = false;
      final reachable = await (() async {
        final response = await client.send(request);
        return response.statusCode == 200;
      })().timeout(const Duration(seconds: 4));
      if (!mounted) return;
      if (!reachable ||
          !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('Admin Web unavailable');
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = uri == null
              ? 'Chưa cấu hình địa chỉ Admin Web cho thiết bị.'
              : 'Thiết bị chưa mở được Admin Web. Hãy mở địa chỉ bên trên trên laptop.',
        );
      }
    } finally {
      client.close();
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final laptop = ApiConfig.webAddress(ApiConfig.adminWebLaptopUrl);
    return _MobilePage(
      gap: 38,
      children: [
        _BackToRoles(onPressed: () => Navigator.of(context).pop()),
        const _Heading(
          'Cổng quản trị',
          'Dùng Admin Web trên laptop để quản lý bác sĩ, lịch khám và tài khoản.',
        ),
        _Paper(
          radius: 16,
          padding: 17,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 7,
            children: [
              Text('Mở trên laptop', style: _bold(16)),
              const Text(
                'Mở địa chỉ Admin Web được cấu hình cho buổi demo trên trình duyệt laptop.',
              ),
              if (laptop != null) SelectableText(laptop.toString()),
            ],
          ),
        ),
        if (_error case final error?) _StatusMessage(error),
        if (ApiConfig.webAddress(ApiConfig.adminWebUrl) != null)
          _PrimaryButton(
            color: _navy,
            label: _opening ? 'Đang mở Admin Web…' : 'Mở Admin Web',
            busy: _opening,
            action: _open,
          ),
      ],
    );
  }
}

class _CredentialsForm extends StatefulWidget {
  final AccountRole role;
  final bool allowAdminLogin;
  const _CredentialsForm({
    super.key,
    required this.role,
    this.allowAdminLogin = false,
  });

  @override
  State<_CredentialsForm> createState() => _CredentialsFormState();
}

class _CredentialsFormState extends State<_CredentialsForm> {
  // Chờ xác nhận đăng nhập đúng vai trò trước khi rời cổng đã chọn.
  final _login = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _obscured = true;
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    if (_busy) return;
    final login = _login.text.trim();
    final password = _password.text;
    if (login.isEmpty || password.isEmpty) {
      setState(() {
        _error = 'Vui lòng nhập tài khoản và mật khẩu.';
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _obscured = true;
    });
    try {
      await ApiService.auth.login(login, password, expectedRole: widget.role);
    } on LoginRoleMismatch catch (error) {
      if (!mounted) return;
      setState(() {
        _error = widget.allowAdminLogin
            ? 'Tài khoản thuộc vai trò ${error.actualRole.label}. Hãy chọn đúng vai trò để đăng nhập.'
            : widget.role == AccountRole.admin
            ? 'Tài khoản thuộc vai trò ${error.actualRole.label}. Hãy mở ứng dụng trên điện thoại và chọn vai trò này.'
            : error.actualRole == AccountRole.admin
            ? 'Tài khoản quản trị dùng cổng Admin Web. Chọn Quản trị viên để xem cách mở.'
            : 'Tài khoản thuộc vai trò ${error.actualRole.label}. Hãy chọn đúng vai trò để đăng nhập.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = apiErrorText(error));
    } finally {
      if (mounted) {
        _password.clear();
        setState(() => _busy = false);
      }
    }
  }

  @override
  void dispose() {
    _login.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  InputDecoration _input(String hint, {Widget? suffix}) => InputDecoration(
    hintText: hint,
    hintStyle: _body(15),
    fillColor: Colors.white,
    filled: true,
    suffixIcon: suffix,
    contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: _border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: widget.role.color, width: 2),
    ),
  );

  Widget _field(String label, Widget field) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      Text(label, style: _bold(14)),
      Semantics(label: label, child: field),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final role = widget.role;
    final admin = role == AccountRole.admin;
    final patient = role == AccountRole.patient;
    final loginLabel = patient
        ? 'Số điện thoại hoặc tên đăng nhập'
        : 'Tên đăng nhập';
    final message = _error ?? ApiService.auth.message;
    return PopScope(
      canPop: !_busy,
      child: FocusTraversalGroup(
        child: AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: admin ? 18 : 15,
            children: [
              if (Navigator.canPop(context))
                _BackToRoles(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  constraints: BoxConstraints(minWidth: admin ? 136 : 115),
                  decoration: BoxDecoration(
                    color: patient ? _mint : _paleBlue,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    admin ? 'QUẢN TRỊ VIÊN' : role.label,
                    textAlign: TextAlign.center,
                    style: _bold(admin ? 11 : 13, role.color),
                  ),
                ),
              ),
              _Heading(
                admin ? 'Đăng nhập quản trị' : 'Đăng nhập',
                switch (role) {
                  AccountRole.patient =>
                    'Đăng nhập để đặt lịch và xem kết quả khám.',
                  AccountRole.doctor =>
                    'Đăng nhập để xem lịch và xử lý lượt khám.',
                  AccountRole.admin =>
                    'Dùng tài khoản quản trị được cấp cho phòng khám.',
                },
              ),
              _field(
                loginLabel,
                TextField(
                  key: const ValueKey('role-login-identity'),
                  controller: _login,
                  enabled: !_busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: const [AutofillHints.username],
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _passwordFocus.requestFocus(),
                  decoration: _input(
                    patient ? 'Nhập tài khoản' : 'Nhập tên đăng nhập',
                  ),
                ),
              ),
              _field(
                'Mật khẩu',
                TextField(
                  key: const ValueKey('role-login-password'),
                  controller: _password,
                  focusNode: _passwordFocus,
                  enabled: !_busy,
                  obscureText: _obscured,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: const [AutofillHints.password],
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  decoration: _input(
                    'Nhập mật khẩu',
                    suffix: TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() => _obscured = !_obscured),
                      style: TextButton.styleFrom(foregroundColor: _teal),
                      child: Text(_obscured ? 'Hiện' : 'Ẩn'),
                    ),
                  ),
                ),
              ),
              if (message != null) _StatusMessage(message),
              _PrimaryButton(
                color: role.color,
                label: _busy ? 'Đang đăng nhập…' : 'Đăng nhập',
                busy: _busy,
                action: _submit,
              ),
              if (patient)
                _Paper(
                  radius: 14,
                  padding: 10,
                  child: Column(
                    children: [
                      const Text(
                        'Chưa có tài khoản bệnh nhân?',
                        textAlign: TextAlign.center,
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () {
                                _password.clear();
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const RegisterScreen(),
                                  ),
                                );
                              },
                        child: const Text('Đăng ký tài khoản'),
                      ),
                    ],
                  ),
                )
              else
                Text(
                  admin
                      ? 'Cần hỗ trợ đăng nhập? Liên hệ người phụ trách hệ thống.'
                      : 'Dùng tài khoản do quản trị viên cấp.',
                  style: _body(13),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdminPage extends StatelessWidget {
  final Widget form;
  const _AdminPage({required this.form});

  @override
  Widget build(BuildContext context) => _PortalTheme(
    child: Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 950;
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                wide ? 48 : 24,
                25,
                wide ? 48 : 24,
                32,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1344),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _Brand(),
                      SizedBox(height: wide ? 74 : 26),
                      if (wide)
                        Row(
                          children: [
                            const Expanded(
                              flex: 43,
                              child: _AdminIntro(wide: true),
                            ),
                            Expanded(
                              flex: 57,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 28,
                                ),
                                child: Center(child: _formCard(wide)),
                              ),
                            ),
                          ],
                        )
                      else
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 484),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 22,
                              children: [
                                _formCard(wide),
                                const _AdminIntro(wide: false),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );

  Widget _formCard(bool wide) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 484),
    child: _Paper(padding: wide ? 36 : 20, radius: 23, child: form),
  );
}

class _AdminIntro extends StatelessWidget {
  final bool wide;
  const _AdminIntro({required this.wide});

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(28),
    child: Stack(
      children: [
        Positioned.fill(child: ColoredBox(color: const Color(0xFF102A3E))),
        Positioned(
          right: -82,
          bottom: -93,
          child: Image.asset(
            'assets/auth/admin-decoration.png',
            width: 365,
            height: 365,
            excludeFromSemantics: true,
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: wide ? 650 : 0),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: wide ? 60 : 22,
              vertical: wide ? 72 : 26,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 18,
              children: [
                const _ClinicMark(size: 56),
                Text(
                  'Cổng quản trị',
                  style: _bold(wide ? 46 : 30, Colors.white),
                ),
                const Text(
                  'Quản lý hoạt động phòng khám từ một nơi.',
                  style: TextStyle(fontSize: 19, color: Color(0xFFBBE3DF)),
                ),
                for (final item in [
                  'Quản lý hồ sơ bác sĩ',
                  'Theo dõi lịch khám',
                  'Quản lý tài khoản quản trị',
                ])
                  Text(
                    '•   $item',
                    style: const TextStyle(
                      fontSize: 16,
                      color: Colors.white,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _MobilePage extends StatelessWidget {
  final double gap;
  final List<Widget> children;
  final bool diagnostics;
  const _MobilePage({
    required this.gap,
    required this.children,
    this.diagnostics = false,
  });

  @override
  Widget build(BuildContext context) => _PortalTheme(
    child: Scaffold(
      backgroundColor: _background,
      appBar: diagnostics
          ? AppBar(actions: const [ImeDiagnosticsButton()])
          : null,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Brand(),
                  SizedBox(height: gap),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: children,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _PortalTheme extends StatelessWidget {
  final Widget child;
  const _PortalTheme({required this.child});

  @override
  Widget build(BuildContext context) => Theme(
    data: ThemeData(
      useMaterial3: true,
      fontFamily: 'Roboto',
      colorScheme: ColorScheme.fromSeed(seedColor: _teal),
    ),
    child: DefaultTextStyle(style: _body(14), child: child),
  );
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const _ClinicMark(size: 34),
      const SizedBox(width: 10),
      Expanded(child: Text('Phòng khám thông minh', style: _bold(15))),
    ],
  );
}

class _ClinicMark extends StatelessWidget {
  final double size;
  const _ClinicMark({required this.size});

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(size / 4),
      child: Image.asset('assets/brand/medai.png', fit: BoxFit.contain),
    ),
  );
}

class _Heading extends StatelessWidget {
  final String title;
  final String subtitle;
  const _Heading(this.title, this.subtitle);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 7,
    children: [
      Text(title, style: _bold(32)),
      Text(subtitle, style: _body(14)),
    ],
  );
}

class _BackToRoles extends StatelessWidget {
  final VoidCallback? onPressed;
  const _BackToRoles({required this.onPressed});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: OutlinedButton(
      onPressed: onPressed,
      child: const Text('‹  Đổi vai trò'),
    ),
  );
}

class _PrimaryButton extends StatelessWidget {
  final Color color;
  final String label;
  final bool busy;
  final VoidCallback action;
  const _PrimaryButton({
    required this.color,
    required this.label,
    required this.busy,
    required this.action,
  });

  @override
  Widget build(BuildContext context) => FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: color,
      foregroundColor: Colors.white,
      minimumSize: const Size.fromHeight(49),
      padding: const EdgeInsets.all(14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    ),
    onPressed: busy ? null : action,
    child: Text(label),
  );
}

class _Paper extends StatelessWidget {
  final double radius;
  final double padding;
  final Widget child;
  const _Paper({
    required this.radius,
    required this.padding,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: _border),
      borderRadius: BorderRadius.circular(radius),
    ),
    padding: EdgeInsets.all(padding),
    child: child,
  );
}

class _StatusMessage extends StatelessWidget {
  final String message;
  const _StatusMessage(this.message);

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}

TextStyle _bold(double size, [Color color = _ink]) => TextStyle(
  fontSize: size,
  height: 1.35,
  fontWeight: FontWeight.w700,
  color: color,
);
TextStyle _body(double size) =>
    TextStyle(fontSize: size, height: 1.4, color: _muted);
