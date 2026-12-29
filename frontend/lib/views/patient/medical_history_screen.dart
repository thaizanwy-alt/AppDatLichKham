import 'package:flutter/material.dart';
import '../../models/appointment_model.dart';
import '../../services/api_service.dart';
import '../../services/auth_service.dart';
import '../../widgets/api_error.dart';
import '../../widgets/clinic_status.dart';
import '../../widgets/profile_app_bar.dart';
import '../../widgets/visit_detail_screen.dart';

class MedicalHistoryScreen extends StatefulWidget {
  const MedicalHistoryScreen({super.key});
  @override
  State<MedicalHistoryScreen> createState() => _MedicalHistoryScreenState();
}

class _MedicalHistoryScreenState extends State<MedicalHistoryScreen>
    with WidgetsBindingObserver {
  List<Map<String, dynamic>> _results = [];
  bool _loading = true;
  String? _error;
  int _request = 0;
  int? _patient;
  late final AuthService _auth;
  @override
  void initState() {
    super.initState();
    _auth = ApiService.auth;
    _patient = _auth.account?.patientId;
    _auth.addListener(_sessionChanged);
    WidgetsBinding.instance.addObserver(this);
    ApiService.appointmentChanges.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _auth.removeListener(_sessionChanged);
    WidgetsBinding.instance.removeObserver(this);
    ApiService.appointmentChanges.removeListener(_load);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  void _sessionChanged() {
    final id = _auth.account?.patientId;
    if (id == _patient) return;
    ++_request;
    setState(() {
      _patient = id;
      _results = [];
      _error = null;
    });
    if (id != null) _load();
  }

  Future<void> _load() async {
    final request = ++_request, patient = _patient;
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await ApiService.getOfficialResults();
      if (mounted && request == _request && patient == _auth.account?.patientId)
        setState(() => _results = results);
    } catch (e) {
      if (mounted && request == _request)
        setState(() => _error = apiErrorText(e));
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: profileAppBar(context, 'Kết quả khám'),
    backgroundColor: const Color(0xFFF4F8F7),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Danh sách kết quả đã được bác sĩ hoàn tất.',
                  style: TextStyle(color: Color(0xFF4B6470)),
                ),
              ),
            ),
            if (_loading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: ApiErrorPanel(message: _error!, retry: _load),
              )
            else if (_results.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Text(
                    'Chưa có kết quả khám chính thức.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else
              SliverList.builder(
                itemCount: _results.length,
                itemBuilder: (_, i) {
                  final v = _results[i],
                      a = Appointment.fromJson(
                        Map<String, dynamic>.from(v['appointment'] as Map),
                      );
                  final conclusion = (v['encounter']['conclusion'] as String?)
                      ?.trim();
                  return Card(
                    key: ValueKey('official-result-${a.id}'),
                    color: Colors.white,
                    elevation: 0,
                    margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            a.displayDoctorName,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  color: const Color(0xFF142E3D),
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            a.scheduleLabel,
                            style: const TextStyle(color: Color(0xFF4B6470)),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Lượt #${a.id} · BS-${a.doctorId}',
                                style: const TextStyle(
                                  color: Color(0xFF4B6470),
                                ),
                              ),
                              if (a.isFollowup)
                                const ClinicStatus(
                                  'Tái khám',
                                  tone: ClinicStatusTone.info,
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (v['encounter']['version'] case final int version)
                            Text(
                              version == 1
                                  ? 'Phiên bản V1'
                                  : 'Đã đính chính · V$version',
                            ),
                          if (conclusion?.isNotEmpty == true)
                            Text(
                              conclusion!,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                          TextButton.icon(
                            onPressed: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      VisitDetailScreen(appointmentId: a.id),
                                ),
                              );
                              if (mounted) await _load();
                            },
                            icon: const Icon(
                              Icons.assignment_turned_in_outlined,
                            ),
                            label: const Text('Xem kết quả khám'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    ),
  );
}
