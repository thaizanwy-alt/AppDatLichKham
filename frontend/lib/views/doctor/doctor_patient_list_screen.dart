import '../../widgets/doctor_surface.dart';
import 'package:flutter/material.dart';

import '../../models/appointment_model.dart';
import '../../models/booking_time.dart';
import '../../models/vietnamese_search.dart';
import '../../services/api_service.dart';
import '../../widgets/api_error.dart';
import '../../widgets/clinic_text_field.dart';
import '../../widgets/visit_detail_screen.dart';

const _background = Color(0xFFF3F7F7);
typedef _DoctorVisit = ({
  Appointment appointment,
  int patientId,
  String patientName,
  String encounterState,
});

Future<List<_DoctorVisit>> _loadDoctorVisits() async {
  final auth = ApiService.auth;
  final doctorId = ApiService.doctorId;
  final epoch = auth.navigationEpoch;
  final rows = await ApiService.getDoctorAppointments();
  if (!identical(auth, ApiService.auth) ||
      !auth.hasSession ||
      auth.navigationEpoch != epoch ||
      auth.account?.doctorId != doctorId) {
    return [];
  }

  final visits = <_DoctorVisit>[];
  for (final row in rows) {
    if (row['doctorId'] != doctorId) continue;
    final patientId = row['patientId'];
    final patient = row['patient'];
    if (patientId is! int || patientId < 1 || patient?['id'] != patientId) {
      continue;
    }
    final name = (patient['name'] as String?)?.trim() ?? '';
    visits.add((
      appointment: Appointment.fromJson(row as Map<String, dynamic>),
      patientId: patientId,
      patientName: name.isEmpty ? 'Bệnh nhân #$patientId' : name,
      encounterState: row['encounterState'] as String? ?? 'BOOKING',
    ));
  }
  visits.sort((a, b) {
    final time = b.appointment.apTime.compareTo(a.appointment.apTime);
    return time == 0 ? b.appointment.id.compareTo(a.appointment.id) : time;
  });
  return visits;
}

class DoctorPatientListScreen extends StatefulWidget {
  final bool active;
  const DoctorPatientListScreen({super.key, this.active = true});

  @override
  State<DoctorPatientListScreen> createState() =>
      _DoctorPatientListScreenState();
}

class _DoctorPatientListScreenState extends State<DoctorPatientListScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Future<List<_DoctorVisit>>? _visits;

  @override
  void initState() {
    super.initState();
    if (widget.active) _visits = _loadDoctorVisits();
  }

  @override
  void didUpdateWidget(DoctorPatientListScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _visits = _loadDoctorVisits();
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _reload() {
    final visits = _loadDoctorVisits();
    setState(() {
      _visits = visits;
    });
  }

  // Giữ nguyên trang tìm kiếm khi mở các lượt được phép xem của một bệnh nhân.
  Future<void> _openHistory(int patientId) async {
    FocusScope.of(context).unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _DoctorPatientHistoryScreen(patientId: patientId),
      ),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _background,
    appBar: AppBar(
      title: const Text('Bệnh nhân của tôi'),
      backgroundColor: doctorBackground,
      foregroundColor: doctorInk,
      actions: [
        IconButton(
          tooltip: 'Làm mới bệnh nhân',
          onPressed: _reload,
          icon: const DoctorIcon('refresh'),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: ClinicTextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Tìm theo tên bệnh nhân',
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Xóa từ khóa',
                        onPressed: () => setState(_search.clear),
                        icon: const Icon(Icons.clear),
                      ),
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder(
              future: _visits,
              builder: (context, snapshot) {
                if (_visits == null) return const SizedBox.shrink();
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return ApiErrorPanel(
                    message: apiErrorText(snapshot.error!),
                    retry: _reload,
                  );
                }
                final visits = snapshot.data;
                if (visits == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                final byPatient = <int, List<_DoctorVisit>>{};
                for (final visit in visits) {
                  (byPatient[visit.patientId] ??= []).add(visit);
                }
                final query = vietnameseSearchKey(_search.text);
                final code = RegExp(
                  r'^(?:bn|pn)[\s-]*(\d+)$',
                  caseSensitive: false,
                ).firstMatch(_search.text.trim())?.group(1);
                final patients = byPatient.values
                    .where(
                      (rows) => code != null
                          ? rows.first.patientId.toString() == code
                          : vietnameseSearchKey(
                              rows.first.patientName,
                            ).contains(query),
                    )
                    .toList();
                if (patients.isEmpty) {
                  return Center(
                    child: Text(
                      byPatient.isEmpty
                          ? 'Chưa có bệnh nhân trong danh sách.'
                          : 'Không tìm thấy bệnh nhân phù hợp.',
                    ),
                  );
                }
                return ListView.builder(
                  key: const PageStorageKey('doctor-patient-list'),
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  itemCount: patients.length,
                  itemBuilder: (context, index) {
                    final rows = patients[index];
                    final patient = rows.first;
                    return Card(
                      child: ListTile(
                        key: ValueKey('doctor-patient-${patient.patientId}'),
                        leading: const Icon(Icons.person_outline),
                        title: Text(patient.patientName),
                        subtitle: Text(
                          'PN-${patient.patientId} · ${rows.length} lượt',
                        ),
                        trailing: const DoctorIcon('arrow'),
                        onTap: () => _openHistory(patient.patientId),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

class _DoctorPatientHistoryScreen extends StatefulWidget {
  final int patientId;
  const _DoctorPatientHistoryScreen({required this.patientId});

  @override
  State<_DoctorPatientHistoryScreen> createState() =>
      _DoctorPatientHistoryScreenState();
}

class _DoctorPatientHistoryScreenState
    extends State<_DoctorPatientHistoryScreen> {
  late Future<List<_DoctorVisit>> _visits;

  @override
  void initState() {
    super.initState();
    _visits = _loadDoctorVisits();
  }

  void _reload() {
    final visits = _loadDoctorVisits();
    setState(() {
      _visits = visits;
    });
  }

  Future<void> _openVisit(int appointmentId) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            VisitDetailScreen(appointmentId: appointmentId, isDoctor: true),
      ),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _background,
    appBar: AppBar(
      title: const Text('Lịch sử khám'),
      backgroundColor: doctorBackground,
      foregroundColor: doctorInk,
      actions: [
        IconButton(
          tooltip: 'Làm mới lịch sử',
          onPressed: _reload,
          icon: const DoctorIcon('refresh'),
        ),
      ],
    ),
    body: SafeArea(
      child: FutureBuilder(
        future: _visits,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ApiErrorPanel(
              message: apiErrorText(snapshot.error!),
              retry: _reload,
            );
          }
          final visits = snapshot.data
              ?.where((visit) => visit.patientId == widget.patientId)
              .toList();
          if (visits == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (visits.isEmpty) {
            return const Center(
              child: Text('Không có lượt khám trong phạm vi.'),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: visits.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    visits.first.patientName,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                );
              }
              final visit = visits[index - 1];
              final appointment = visit.appointment;
              final label = switch (visit.encounterState) {
                'FINALIZED' => 'Kết quả chính thức',
                'DRAFT' => 'Bản nháp của bác sĩ',
                _ => 'Lịch hẹn',
              };
              return Card(
                child: ListTile(
                  key: ValueKey('doctor-patient-visit-${appointment.id}'),
                  title: Text('$label · #${appointment.id}'),
                  subtitle: Text(
                    '${appointment.scheduleLabel}\n'
                    '${appointmentStatus(appointment.confirmCondition, appointment.cancelSource, appointment.care)}',
                  ),
                  trailing: const DoctorIcon('arrow'),
                  onTap: () => _openVisit(appointment.id),
                ),
              );
            },
          );
        },
      ),
    ),
  );
}
