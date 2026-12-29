import 'package:flutter/material.dart';
import '../../../models/patient_model.dart';
import '../../../models/profile_policy.dart';
import '../../../models/booking_time.dart';
import '../../../services/api_service.dart';
import '../../../services/api_client.dart';
import '../../../widgets/api_error.dart';
import '../../../widgets/clinic_text_field.dart';
import '../../../debug/ime_diagnostics_screen.dart';
import '../../../widgets/patient_avatar.dart';
import '../../../widgets/profile_app_bar.dart';

class EditProfileScreen extends StatefulWidget {
  final Patient patient;
  final AvatarPicker? avatarPicker;
  const EditProfileScreen({
    super.key,
    required this.patient,
    this.avatarPicker,
  });
  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _controllers;
  late final Map<String, FocusNode> _focusNodes;
  ProfilePolicy? _policy;
  DateTime? _birth;
  String? _gender;
  late String _insurance;
  bool _insuranceChanged = false;
  bool _saving = false;
  bool _avatarBusy = false;
  String? _error;
  List<String> _serverFields = [];
  late Patient _avatarPatient;
  @override
  void initState() {
    super.initState();
    final p = widget.patient;
    _avatarPatient = p;
    _controllers = {
      for (final e in {
        'name': p.name,
        'phone': p.phone,
        'address': p.address,
        'cccd': p.cccd,
        'bhyt': p.bhyt,
        'email': p.email,
      }.entries)
        e.key: TextEditingController(text: e.value),
    };
    _focusNodes = {for (final name in _controllers.keys) name: FocusNode()};
    _policy = p.profilePolicy;
    _birth = p.birthDate;
    _gender = switch (p.gender) {
      Gender.male => 'male',
      Gender.female => 'female',
      Gender.other => 'other',
      _ => null,
    };
    _insurance = p.hasBhyt == null
        ? 'unknown'
        : p.hasBhyt!
        ? 'yes'
        : 'no';
    if (_policy == null) _loadPolicy();
  }

  Future<void> _loadPolicy() async {
    try {
      final p = await ApiService.getPatientProfile();
      if (mounted)
        setState(() {
          _policy = p.profilePolicy;
          _error = _policy == null
              ? 'Chưa thể tải thông tin hồ sơ. Vui lòng thử lại.'
              : null;
        });
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(e));
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  bool? get _hasBhyt => _insurance == 'unknown' ? null : _insurance == 'yes';
  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_saving ||
        _avatarBusy ||
        _policy == null ||
        !_form.currentState!.validate())
      return;
    setState(() {
      _saving = true;
      _error = null;
      _serverFields = [];
    });
    try {
      await ApiService.updatePatientProfile(widget.patient.id, {
        for (final e in _controllers.entries)
          if (e.key != 'bhyt')
            e.key: e.value.text.trim().isEmpty ? null : e.value.text.trim(),
        'gender': _gender,
        'birthDate': _birth == null ? null : profileDateString(_birth!),
        if (_insuranceChanged || _hasBhyt != null) 'hasBhyt': _hasBhyt,
        if (_hasBhyt == true)
          'bhyt': _controllers['bhyt']!.text.trim().toUpperCase()
        else if (_insuranceChanged)
          'bhyt': null,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          _error = apiErrorText(e);
          if (e is ProfileApiFailure) _serverFields = e.fields;
        });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(String name, {TextInputType? type, int lines = 1}) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: ClinicTextField(
      key: ValueKey('profile-$name'),
      controller: _controllers[name],
      focusNode: _focusNodes[name],
      enabled: !_saving,
      keyboardType:
          type ??
          (name == 'name'
              ? TextInputType.name
              : name == 'address'
              ? TextInputType.streetAddress
              : TextInputType.text),
      textCapitalization: name == 'name'
          ? TextCapitalization.words
          : TextCapitalization.sentences,
      maxLines: lines,
      maxLength: _policy?.limit(name),
      decoration: InputDecoration(
        labelText:
            '${profileLabels[name]}${['name', 'phone', 'address'].contains(name) ? ' *' : ''}',
        errorText: _serverFields.contains(name)
            ? 'Kiểm tra lại ${profileLabels[name]}'
            : null,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      validator: (v) => _policy?.validate(name, v, hasBhyt: _hasBhyt),
    ),
  );
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving && !_avatarBusy,
    child: Scaffold(
      backgroundColor: const Color(0xFFF4F9FF),
      appBar: profileAppBar(
        context,
        'Cập nhật hồ sơ',
        actions: [if (imeDiagnosticsEnabled) const ImeDiagnosticsButton()],
      ),
      body: SafeArea(
        top: false,
        child: _policy == null
            ? Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : ApiErrorPanel(message: _error!, retry: _loadPolicy),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: AvatarEditor(
                          patient: _avatarPatient,
                          enabled: !_saving,
                          picker: widget.avatarPicker,
                          onBusyChanged: (busy) =>
                              setState(() => _avatarBusy = busy),
                          onSaved: (p) => setState(() => _avatarPatient = p),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Bổ sung 5 thông tin có dấu * trước khi đặt lịch. Tuổi được tính từ ngày sinh.',
                      ),
                      const SizedBox(height: 16),
                      _field('name'),
                      FormField<DateTime>(
                        initialValue: _birth,
                        validator: (_) {
                          if (_birth == null) return 'Vui lòng chọn ngày sinh.';
                          return ageFromBirthDate(_birth) == null
                              ? 'Ngày sinh không hợp lệ.'
                              : null;
                        },
                        builder: (field) => Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: InkWell(
                            key: const ValueKey('profile-birthDate'),
                            onTap: _saving
                                ? null
                                : () async {
                                    final now = clinicNow();
                                    final today = DateTime(
                                      now.year,
                                      now.month,
                                      now.day,
                                    );
                                    final chosen = await showDatePicker(
                                      context: context,
                                      initialDate:
                                          _birth != null &&
                                              ageFromBirthDate(_birth) != null
                                          ? _birth!
                                          : DateTime(2000),
                                      firstDate: DateTime(1900),
                                      lastDate: today,
                                    );
                                    if (chosen != null && mounted) {
                                      setState(() => _birth = chosen);
                                      field.didChange(chosen);
                                    }
                                  },
                            child: InputDecorator(
                              decoration: InputDecoration(
                                labelText: 'Ngày sinh *',
                                errorText: field.errorText,
                                border: const OutlineInputBorder(),
                              ),
                              child: Text(
                                profileDisplayDate(
                                  _birth,
                                  missing: 'Chưa khai báo',
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Text(
                        'Tuổi: ${ageFromBirthDate(_birth)?.toString() ?? 'Chưa xác định'}',
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        key: const ValueKey('profile-gender'),
                        initialValue: _gender,
                        decoration: const InputDecoration(
                          labelText: 'Giới tính *',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'male', child: Text('Nam')),
                          DropdownMenuItem(value: 'female', child: Text('Nữ')),
                          DropdownMenuItem(value: 'other', child: Text('Khác')),
                        ],
                        onChanged: _saving
                            ? null
                            : (v) => setState(() => _gender = v),
                        validator: (v) =>
                            v == null ? 'Vui lòng chọn giới tính.' : null,
                      ),
                      const SizedBox(height: 16),
                      _field('phone', type: TextInputType.phone),
                      _field('address', lines: 2),
                      const Text('Bảo hiểm y tế'),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        key: const ValueKey('profile-insurance'),
                        initialValue: _insurance,
                        decoration: const InputDecoration(
                          labelText: 'Tình trạng BHYT',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'unknown',
                            child: Text('Chưa khai báo'),
                          ),
                          DropdownMenuItem(
                            value: 'yes',
                            child: Text('Có BHYT'),
                          ),
                          DropdownMenuItem(
                            value: 'no',
                            child: Text('Không có BHYT'),
                          ),
                        ],
                        onChanged: _saving
                            ? null
                            : (v) => setState(() {
                                _insurance = v!;
                                _insuranceChanged = true;
                              }),
                      ),
                      const SizedBox(height: 16),
                      if (_hasBhyt == true) _field('bhyt'),
                      const Text(
                        'Chỉ cần mã thẻ khi chọn Có BHYT. CCCD là thông tin tùy chọn.',
                      ),
                      const SizedBox(height: 16),
                      _field('cccd', type: TextInputType.number),
                      _field('email', type: TextInputType.emailAddress),
                      const Text(
                        'Số điện thoại liên hệ và email hồ sơ không thay đổi tài khoản đăng nhập.',
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            _error!,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _saving || _avatarBusy ? null : _save,
                          child: Text(
                            _saving
                                ? 'Đang lưu…'
                                : _avatarBusy
                                ? 'Đang xử lý ảnh…'
                                : 'Lưu hồ sơ',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    ),
  );
}
