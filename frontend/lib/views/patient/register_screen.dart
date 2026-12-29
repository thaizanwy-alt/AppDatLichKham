import '../../widgets/clinic_text_field.dart';
import 'package:flutter/material.dart';
import '../../services/api_service.dart'; // Lùi 2 cấp để vào services
import '../../widgets/api_error.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState(); // Đã sửa lỗi private type
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false, _hidden = true, _submitted = false;
  final _form = GlobalKey<FormState>();
  final _nodes = List.generate(3, (_) => FocusNode());
  String? _check(int i, String raw) {
    if (i == 0 && (raw.trim().isEmpty || raw.trim().length > 100))
      return 'Nhập họ tên từ 1 đến 100 ký tự.';
    if (i == 1 && !RegExp(r'^\+?[0-9]{8,15}$').hasMatch(raw.trim()))
      return 'Số điện thoại cần 8–15 chữ số.';
    if (i == 2 && (raw.length < 12 || raw.length > 128))
      return 'Mật khẩu cần 12–128 ký tự.';
    return null;
  }

  // Gửi thông tin đăng ký tối thiểu, các trường còn thiếu được kiểm trước đặt lịch.
  void _handleRegister() async {
    String name = _nameController.text.trim();
    String phone = _phoneController.text.trim();
    String password = _passwordController.text;

    if (_isLoading) return;
    setState(() => _submitted = true);
    if (!_form.currentState!.validate()) {
      for (final (i, s) in [name, phone, password].indexed) {
        if (_check(i, s) != null) {
          _nodes[i].requestFocus();
          break;
        }
      }
      return;
    }
    setState(() => _isLoading = true);
    try {
      await ApiService.auth.register(name, phone, password);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('🎉 Đăng ký thành công! Hãy đăng nhập.'),
            backgroundColor: Colors.green,
          ),
        );
        // Quay lại màn hình đăng nhập
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) {
        String errorMsg = apiErrorText(error);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errorMsg), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        _passwordController.clear();
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    _nameController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const teal = Color(0xff006b65);
    return Scaffold(
      backgroundColor: const Color(0xfff3f8f8),
      appBar: AppBar(backgroundColor: Colors.transparent),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: AutofillGroup(
                child: Form(
                  key: _form,
                  autovalidateMode: _submitted
                      ? AutovalidateMode.onUserInteraction
                      : AutovalidateMode.disabled,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 18,
                    children: [
                      const Text(
                        'Bệnh nhân',
                        style: TextStyle(
                          color: teal,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Text(
                        'Tạo tài khoản bệnh nhân',
                        style: TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w700,
                          color: Color(0xff10282d),
                        ),
                      ),
                      for (final (i, c) in [
                        _nameController,
                        _phoneController,
                        _passwordController,
                      ].indexed)
                        ClinicTextField(
                          controller: c,
                          focusNode: _nodes[i],
                          enabled: !_isLoading,
                          autofillHints: [
                            [
                              AutofillHints.name,
                              AutofillHints.telephoneNumber,
                              AutofillHints.newPassword,
                            ][i],
                          ],
                          keyboardType: i == 1
                              ? TextInputType.phone
                              : TextInputType.text,
                          obscureText: i == 2 && _hidden,
                          textInputAction: i == 2
                              ? TextInputAction.done
                              : TextInputAction.next,
                          onSubmitted: (_) {
                            if (i == 2) _handleRegister();
                          },
                          validator: (s) => _check(i, s ?? ''),
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: Colors.white,
                            floatingLabelBehavior: FloatingLabelBehavior.always,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            errorMaxLines: 3,
                            labelText: [
                              'Họ và tên',
                              'Số điện thoại',
                              'Mật khẩu',
                            ][i],
                            hintText: [
                              'Nhập họ tên',
                              '8–15 chữ số',
                              '12–128 ký tự',
                            ][i],
                            suffixIcon: i == 2
                                ? IconButton(
                                    tooltip: _hidden
                                        ? 'Hiện mật khẩu'
                                        : 'Ẩn mật khẩu',
                                    onPressed: () =>
                                        setState(() => _hidden = !_hidden),
                                    icon: Icon(
                                      _hidden
                                          ? Icons.visibility
                                          : Icons.visibility_off,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      FilledButton(
                        onPressed: _isLoading ? null : _handleRegister,
                        style: FilledButton.styleFrom(
                          backgroundColor: teal,
                          minimumSize: const Size.fromHeight(52),
                        ),
                        child: Text(_isLoading ? 'Đang đăng ký…' : 'Đăng ký'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
