import '../../widgets/doctor_surface.dart';
import 'package:flutter/material.dart';

import '../../models/doctor_model.dart';
import '../../services/api_service.dart';
import '../../widgets/api_error.dart';
import '../patient/widgets/doctor_public_avatar.dart';

class DoctorProfileScreen extends StatefulWidget {
  final bool active;
  const DoctorProfileScreen({super.key, this.active = true});

  @override
  State<DoctorProfileScreen> createState() => _DoctorProfileScreenState();
}

class _DoctorProfileScreenState extends State<DoctorProfileScreen> {
  Future<Doctor>? _profile;

  @override
  void initState() {
    super.initState();
    if (widget.active) _profile = ApiService.getDoctorProfile();
  }

  @override
  void didUpdateWidget(DoctorProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _profile = ApiService.getDoctorProfile();
    }
  }

  // Nạp hồ sơ của phiên bác sĩ hiện tại cho màn chỉ đọc.
  void _reload() {
    final profile = ApiService.getDoctorProfile();
    setState(() {
      _profile = profile;
    });
  }

  String _display(String value) =>
      value.trim().isEmpty ? 'Chưa cập nhật' : value.trim();

  String _gender(String value) =>
      switch (value.trim().toLowerCase().split('.').last) {
        'male' => 'Nam',
        'female' => 'Nữ',
        'other' => 'Khác',
        _ => _display(value),
      };

  String _birthDate(DateTime? date) {
    if (date == null) return 'Chưa cập nhật';
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${pad(date.day)}/${pad(date.month)}/${date.year}';
  }

  Widget _section(String title, List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );

  Widget _field(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        SelectableText(value),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (_profile == null) return const SizedBox.shrink();
    return Scaffold(
      backgroundColor: const Color(0xFFF3F7F7),
      appBar: AppBar(
        title: const Text('Hồ sơ của tôi'),
        backgroundColor: doctorBackground,
        foregroundColor: doctorInk,
        actions: [
          IconButton(
            tooltip: 'Làm mới hồ sơ bác sĩ',
            onPressed: _reload,
            icon: const DoctorIcon('refresh'),
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<Doctor>(
          future: _profile,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return ApiErrorPanel(
                message: apiErrorText(snapshot.error!),
                retry: _reload,
              );
            }
            final doctor = snapshot.data!;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _section('Thông tin chuyên môn công khai', [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: DoctorPublicAvatar(doctor: doctor, size: 80),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    doctor.displayName,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text('Mã bác sĩ BS-${doctor.id}'),
                  _field('Chuyên khoa', _display(doctor.displaySpecialty)),
                  if (doctor.experienceLabel case final String label)
                    _field('Kinh nghiệm', label),
                  _field(
                    'Giới thiệu và chuyên môn',
                    _display(doctor.description),
                  ),
                ]),
                const SizedBox(height: 8),
                _section('Thông tin cá nhân', [
                  const Text('Dành cho tài khoản bác sĩ này.'),
                  _field('Ngày sinh', _birthDate(doctor.dateOfBirth)),
                  _field('Giới tính', _gender(doctor.gender)),
                  _field('Điện thoại', _display(doctor.phone)),
                  _field('Email', _display(doctor.email)),
                  _field('Địa chỉ', _display(doctor.address)),
                ]),
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'Hồ sơ hiện chỉ đọc. Các trường định danh, liên hệ và '
                    'thông tin công khai do quản trị viên cập nhật.',
                  ),
                ),
              ],
            );
          },
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: OutlinedButton.icon(
            onPressed: () async => ApiService.auth.logout(),
            icon: const DoctorIcon('logout'),
            label: const Text('Đăng xuất tài khoản'),
          ),
        ),
      ),
    );
  }
}
