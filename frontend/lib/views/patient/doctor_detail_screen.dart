import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/doctor_model.dart';
import '../../services/api_service.dart';
import '../../widgets/api_error.dart';
import '../../widgets/booking_form.dart';
import '../../widgets/profile_app_bar.dart';
import 'widgets/doctor_public_avatar.dart';

class DoctorDetailScreen extends StatefulWidget {
  final int doctorId;
  const DoctorDetailScreen({super.key, required this.doctorId});
  @override
  State<DoctorDetailScreen> createState() => _DoctorDetailState();
}

class _DoctorDetailState extends State<DoctorDetailScreen> {
  Doctor? _doctor;
  Future<List<dynamic>>? _credentials;
  String? _error;
  bool _loading = true;
  int _request = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant DoctorDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.doctorId != widget.doctorId) _load();
  }

  Future<List<dynamic>> _loadCredentials(int doctorId) async {
    try {
      return await ApiService.getPublicDoctorCredentials(doctorId);
    } catch (_) {
      // Optional credentials must not hide the public profile or booking CTA.
      return const [];
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _doctor = null;
      _credentials = null;
      _error = null;
    });
    try {
      final d = await ApiService.getPublicDoctor(widget.doctorId);
      if (mounted && request == _request) {
        setState(() {
          _doctor = d;
          if (d != null) {
            _credentials = _loadCredentials(d.id);
          }
          if (d == null) {
            _error =
                'Bác sĩ không tồn tại, đã ngừng hoạt động hoặc chưa thuộc danh mục nhận lịch của phòng khám.';
          }
        });
      }
    } catch (e) {
      if (mounted && request == _request) {
        setState(() => _error = apiErrorText(e));
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  // Chuyển bác sĩ đã chọn sang form chung và để bệnh nhân tự chọn giờ.
  Future<void> _book() async {
    final doctor = _doctor;
    if (doctor == null || _loading) return;
    await openBookingForm(context, preferredDoctorId: doctor.id);
    if (mounted) await _load();
  }

  Widget _section(String title, Widget child) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final d = _doctor;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F8F7),
      appBar: profileAppBar(
        context,
        'Thông tin bác sĩ',
        systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: Colors.white,
        ),
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? ApiErrorPanel(message: _error!, retry: _load)
            : d == null
            ? const SizedBox()
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    _section(
                      'Bác sĩ phòng khám',
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          DoctorPublicAvatar(doctor: d, size: 80),
                          const SizedBox(height: 12),
                          Text(
                            d.displayName,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(color: const Color(0xFF163C44)),
                          ),
                          const SizedBox(height: 4),
                          Text('Mã bác sĩ BS-${d.id}'),
                          if (d.isDemo)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text(
                                'Dữ liệu DEMO tổng hợp — không phải hồ sơ của người thật.',
                                style: TextStyle(color: Color(0xFF00695C)),
                              ),
                            ),
                          const SizedBox(height: 12),
                          Text(
                            d.displaySpecialty.isEmpty
                                ? 'Chuyên khoa chưa cập nhật'
                                : d.displaySpecialty,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (d.experienceLabel != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(d.experienceLabel!),
                            ),
                        ],
                      ),
                    ),
                    _section(
                      'Giới thiệu và chuyên môn',
                      Text(
                        d.description.trim().isEmpty
                            ? 'Thông tin giới thiệu và quá trình chuyên môn chưa cập nhật.'
                            : d.description.trim(),
                      ),
                    ),
                    FutureBuilder<List<dynamic>>(
                      future: _credentials,
                      builder: (context, snapshot) {
                        final credentials = snapshot.data ?? const [];
                        if (credentials.isEmpty) return const SizedBox.shrink();
                        return _section(
                          'Bằng cấp và chứng chỉ',
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final row in credentials)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(row['title'] as String),
                                  subtitle: Text(
                                    [
                                      row['kind'] == 'DEGREE'
                                          ? 'Bằng cấp'
                                          : 'Chứng chỉ',
                                      if (row['issuer'] != null)
                                        row['issuer'] as String,
                                      if (row['issuedOn'] != null)
                                        row['issuedOn'] as String,
                                    ].join(' · '),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                    _section(
                      'Lịch khám',
                      const Text(
                        'Chọn ngày và giờ trong bộ chọn lịch chung (7 ngày đang mở). Mỗi lượt 15 phút, theo giờ Việt Nam.\n\n'
                        'Nếu ngày đang xem chưa có ca hoặc hết giờ trống, hãy đổi ngày hoặc chủ động chọn bác sĩ khác. '
                        'Xem hồ sơ chưa giữ chỗ; lịch chỉ được tạo sau khi hồ sơ bệnh nhân hợp lệ và bạn xác nhận.',
                      ),
                    ),
                  ],
                ),
              ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            key: ValueKey('detail-book-${widget.doctorId}'),
            onPressed: _loading || _error != null || d == null ? null : _book,
            icon: const Icon(Icons.calendar_month_outlined),
            label: const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Đặt lịch với bác sĩ này',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
