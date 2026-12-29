import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../models/doctor_model.dart';
import '../../../models/vietnamese_search.dart';
import '../../../services/api_service.dart';
import '../../../widgets/api_error.dart';
import '../../../widgets/profile_app_bar.dart';
import '../../../widgets/booking_form.dart';
import '../../../widgets/patient_surface.dart';
import '../doctor_detail_screen.dart';
import 'doctor_public_avatar.dart';

class FeaturedDoctors extends StatelessWidget {
  final List<Doctor> doctors;
  final ValueChanged<Doctor> onSelected;
  final VoidCallback? onViewAll;
  final bool compact;
  final bool showHeader;
  const FeaturedDoctors({
    super.key,
    required this.doctors,
    required this.onSelected,
    this.onViewAll,
    this.compact = true,
    this.showHeader = true,
  });
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (showHeader)
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Text(
              'Bác sĩ phòng khám',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (onViewAll != null)
              TextButton(onPressed: onViewAll, child: const Text('Xem tất cả')),
          ],
        ),
      if (doctors.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text('Chưa có thông tin bác sĩ.'),
        ),
      for (final doctor in (compact ? doctors.take(3) : doctors))
        Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          color: compact ? Colors.white : null,
          elevation: compact ? 0 : null,
          shape: compact
              ? RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: const BorderSide(color: patientBorder),
                )
              : null,
          child: InkWell(
            key: ValueKey('public-doctor-${doctor.id}'),
            onTap: () => onSelected(doctor),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DoctorPublicAvatar(doctor: doctor),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          doctor.displayName,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          doctor.displaySpecialty.isEmpty
                              ? 'Chuyên khoa chưa cập nhật'
                              : doctor.displaySpecialty,
                        ),
                        if (!compact || doctor.isDemo)
                          Text(
                            'BS-${doctor.id}${doctor.isDemo ? ' · Dữ liệu DEMO' : ''}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        if (!compact && doctor.experienceLabel != null)
                          Text(doctor.experienceLabel!),
                        if (!compact)
                          Wrap(
                            spacing: 8,
                            children: [
                              TextButton(
                                key: ValueKey('doctor-detail-${doctor.id}'),
                                onPressed: () => onSelected(doctor),
                                child: const Text('Xem chi tiết'),
                              ),
                              FilledButton.tonal(
                                key: ValueKey('doctor-book-${doctor.id}'),
                                onPressed: () => openBookingForm(
                                  context,
                                  preferredDoctorId: doctor.id,
                                ),
                                child: const Text('Đặt lịch'),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: Colors.teal),
                ],
              ),
            ),
          ),
        ),
    ],
  );
}

class DoctorDirectoryScreen extends StatefulWidget {
  const DoctorDirectoryScreen({super.key});
  @override
  State<DoctorDirectoryScreen> createState() => _DirectoryState();
}

class _DirectoryState extends State<DoctorDirectoryScreen> {
  late Future<List<Doctor>> _future;
  final _search = TextEditingController();
  String _query = '';
  String? _specialty;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _future = ApiService.getClinicDoctors();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: profileAppBar(
      context,
      'Bác sĩ phòng khám',
      systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.white,
      ),
    ),
    body: SafeArea(
      child: FutureBuilder<List<Doctor>>(
        future: _future,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done)
            return const Center(child: CircularProgressIndicator());
          if (s.hasError)
            return ApiErrorPanel(
              message: apiErrorText(s.error!),
              retry: () {
                setState(() {
                  _future = ApiService.getClinicDoctors();
                });
              },
            );
          final all = s.data ?? const <Doctor>[];
          final specialties =
              all
                  .map((d) => d.displaySpecialty)
                  .where((s) => s.isNotEmpty)
                  .toSet()
                  .toList()
                ..sort();
          final selected = specialties.contains(_specialty) ? _specialty : null;
          final matches = all
              .where(
                (d) =>
                    (selected == null || d.displaySpecialty == selected) &&
                    vietnameseSearchKey(d.displayName).contains(_query),
              )
              .toList();
          return RefreshIndicator(
            onRefresh: () async {
              final next = ApiService.getClinicDoctors();
              setState(() {
                _future = next;
              });
              try {
                await next;
              } catch (_) {
                /* FutureBuilder renders the error and retry. */
              }
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(16),
              children: [
                if (all.isNotEmpty) ...[
                  TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    onChanged: (text) =>
                        setState(() => _query = vietnameseSearchKey(text)),
                    decoration: InputDecoration(
                      labelText: 'Tìm theo tên bác sĩ',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Xóa từ khóa',
                              icon: const Icon(Icons.clear),
                              onPressed: () => setState(() {
                                _search.clear();
                                _query = '';
                              }),
                            ),
                    ),
                  ),
                  if (specialties.isNotEmpty)
                    DropdownButton<String>(
                      isExpanded: true,
                      itemHeight: null,
                      value: selected ?? '',
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('Tất cả chuyên khoa'),
                        ),
                        for (final name in specialties)
                          DropdownMenuItem(value: name, child: Text(name)),
                      ],
                      onChanged: (s) => setState(() => _specialty = s),
                    ),
                  const SizedBox(height: 8),
                ],
                if (all.isNotEmpty && matches.isEmpty)
                  const Text('Không có bác sĩ khớp bộ lọc.')
                else
                  FeaturedDoctors(
                    doctors: matches,
                    compact: false,
                    showHeader: false,
                    onSelected: (d) => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => DoctorDetailScreen(doctorId: d.id),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
