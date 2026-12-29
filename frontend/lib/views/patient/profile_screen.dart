import 'package:flutter/material.dart';
import '../../models/profile_policy.dart';
import '../../models/patient_model.dart';
import '../../services/api_service.dart';
import '../../widgets/api_error.dart';
import '../../widgets/patient_avatar.dart';
import '../../widgets/profile_app_bar.dart';
import 'widgets/edit_profile_screen.dart';

class ProfileScreen extends StatefulWidget {
  final AvatarPicker? avatarPicker;
  const ProfileScreen({super.key, this.avatarPicker});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  Patient? _patient;
  String? _error;
  bool _loading = true;
  bool _avatarBusy = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await ApiService.getPatientProfile();
      if (mounted)
        setState(() {
          _patient = p;
          _error = null;
        });
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // Đọc lại hồ sơ khi đóng màn sửa để phản ánh dữ liệu đã lưu.
  Future<void> _edit() async {
    if (_patient == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => EditProfileScreen(patient: _patient!),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = _patient;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Scaffold(
      backgroundColor: const Color(0xFFF4F9FF),
      appBar: profileAppBar(
        context,
        'Hồ sơ cá nhân',
        actions: [
          IconButton(
            tooltip: 'Chỉnh sửa hồ sơ',
            onPressed: p == null || _avatarBusy ? null : _edit,
            icon: const Icon(Icons.edit_note),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? ApiErrorPanel(message: _error!, retry: _load)
            : p == null
            ? const Center(child: Text('Chưa tải được hồ sơ.'))
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    LayoutBuilder(
                      builder: (context, box) {
                        final avatar = AvatarEditor(
                          patient: p,
                          picker: widget.avatarPicker,
                          onBusyChanged: (busy) =>
                              setState(() => _avatarBusy = busy),
                          onSaved: (updated) =>
                              setState(() => _patient = updated),
                        );
                        final identity = Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name.isEmpty ? 'Chưa cập nhật họ tên' : p.name,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text('Mã bệnh nhân: PN-${p.id}'),
                          ],
                        );
                        if (box.maxWidth < 360 || scale > 1.3)
                          return Column(
                            children: [
                              avatar,
                              const SizedBox(height: 12),
                              identity,
                            ],
                          );
                        return Row(
                          children: [
                            avatar,
                            const SizedBox(width: 16),
                            Expanded(child: identity),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    _section('Thông tin cá nhân và liên hệ', [
                      _row('Ngày sinh', profileDisplayDate(p.birthDate)),
                      _row('Tuổi', p.age?.toString() ?? 'Chưa xác định'),
                      _row('Giới tính', switch (p.gender) {
                        Gender.male => 'Nam',
                        Gender.female => 'Nữ',
                        Gender.other => 'Khác',
                        _ => 'Chưa cập nhật',
                      }),
                      _row('Số điện thoại', p.phone),
                      _row('Email', p.email),
                      _row('Địa chỉ liên hệ', p.address),
                    ]),
                    const SizedBox(height: 12),
                    _section('Giấy tờ và bảo hiểm', [
                      _row('CCCD', p.cccd),
                      _row(
                        'Tình trạng BHYT',
                        p.hasBhyt == null
                            ? 'Chưa khai báo'
                            : p.hasBhyt!
                            ? 'Có BHYT'
                            : 'Không có BHYT',
                      ),
                      if (p.hasBhyt == true) _row('Mã thẻ BHYT', p.bhyt),
                    ]),
                    const SizedBox(height: 16),
                    TextButton.icon(
                      key: const ValueKey('profile-logout'),
                      onPressed: () => ApiService.auth.logout(),
                      icon: const Icon(Icons.logout),
                      label: const Text('Đăng xuất'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.red,
                        padding: const EdgeInsets.all(16),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _section(String title, List<Widget> rows) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.blue,
            ),
          ),
          const SizedBox(height: 8),
          ...rows,
        ],
      ),
    ),
  );
  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.blueGrey)),
        const SizedBox(height: 2),
        Text(
          value.trim().isEmpty ? 'Chưa cập nhật' : value,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        ),
      ],
    ),
  );
}
