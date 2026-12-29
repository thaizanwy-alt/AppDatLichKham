import 'dart:convert';

import 'package:flutter/material.dart';

import '../../services/api_client.dart';
import '../../widgets/api_error.dart';
import 'admin_surface.dart';

class AdminImageResearchScreen extends StatefulWidget {
  const AdminImageResearchScreen({super.key, required this.api})
    : samplesPath = '/admin/image-research/samples';

  const AdminImageResearchScreen.patient({super.key, required this.api})
    : samplesPath = '/ai/image-research/samples';

  final ApiClient api;
  final String samplesPath;

  @override
  State<AdminImageResearchScreen> createState() =>
      _AdminImageResearchScreenState();
}

class _AdminImageResearchScreenState extends State<AdminImageResearchScreen> {
  late Future<dynamic> _catalog;
  String? _sampleId;
  Future<dynamic>? _prediction;

  @override
  void initState() {
    super.initState();
    _catalog = _load();
  }

  Future<dynamic> _load() => widget.api.json('GET', widget.samplesPath);

  // Chỉ gửi mã mẫu được chọn, không gửi tệp trong hồ sơ khám.
  void _predict() {
    final id = _sampleId;
    if (id == null) return;
    setState(() {
      _prediction = widget.api.json(
        'POST',
        '${widget.samplesPath}/${Uri.encodeComponent(id)}/predict',
        requestTimeout: const Duration(seconds: 95),
      )..ignore();
    });
  }

  String _error(Object error) => error is ApiFailure && error.status == 503
      ? 'Chưa thể chạy thử trên ảnh mẫu. Bạn vẫn có thể đặt lịch.'
      : apiErrorText(error);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: adminAppBar('AI ảnh nghiên cứu'),
    backgroundColor: adminBackground,
    body: ListView(
      padding: adminPagePadding,
      children: [
        const AdminSection(
          title: 'Kết quả nghiên cứu',
          children: [
            Text(
              'Demo dùng ảnh đồ họa tổng hợp. Mô hình luôn chọn một trong hai '
              'nhãn, kể cả với ảnh ngoài phạm vi. Điểm mô hình không phải '
              'xác suất mắc bệnh. Kết quả không dùng để chẩn đoán.',
            ),
          ],
        ),
        const SizedBox(height: 12),
        FutureBuilder(
          future: _catalog,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) {
              return ApiErrorPanel(
                message: _error(snapshot.error!),
                retry: () => setState(() => _catalog = _load()..ignore()),
              );
            }
            final catalog = snapshot.data as Map;
            final samples = catalog['samples'] as List;
            return FutureBuilder(
              future: _prediction,
              builder: (context, prediction) {
                final busy =
                    prediction.connectionState == ConnectionState.waiting;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AdminSection(
                      title: 'Chọn ảnh mẫu',
                      children: [
                        DropdownButtonFormField<String>(
                          initialValue: _sampleId,
                          itemHeight: null,
                          isExpanded: true,
                          decoration: adminInput.copyWith(
                            labelText: 'Ảnh mẫu nghiên cứu',
                          ),
                          items: [
                            for (final sample in samples)
                              DropdownMenuItem(
                                value: sample['id'] as String,
                                child: Text(
                                  '${sample['title']} · ${sample['id']}',
                                  softWrap: true,
                                ),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (value) => setState(() {
                                  _sampleId = value;
                                  _prediction = null;
                                }),
                        ),
                        if (_sampleId != null)
                          for (final sample in samples)
                            if (sample['id'] == _sampleId)
                              Text("Đã chọn: ${sample['title']}"),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          style: adminPrimaryButton,
                          onPressed: busy || _sampleId == null
                              ? null
                              : _predict,
                          icon: const Icon(Icons.science_outlined),
                          label: Text(busy ? 'Đang dự đoán…' : 'Chạy dự đoán'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (busy) const LinearProgressIndicator(),
                    if (prediction.hasError && !busy)
                      ApiErrorPanel(
                        message: _error(prediction.error!),
                        retry: _predict,
                      ),
                    if (prediction.data case final Map result when !busy)
                      AdminSection(
                        title: 'Kết quả dự đoán nghiên cứu',
                        children: [
                          Image.memory(
                            base64Decode(result['previewPngBase64'] as String),
                            height: 140,
                            fit: BoxFit.contain,
                            semanticLabel: 'Ảnh đồ họa tổng hợp',
                          ),
                          AdminFact('ID ảnh mẫu', result['sampleId']),
                          AdminFact('Nhãn dự đoán', result['predictedLabel']),
                          for (final row in result['modelScores'] as List)
                            AdminFact(
                              'Điểm mô hình · ${row['label']}',
                              (row['score'] as num).toStringAsFixed(4),
                            ),
                          AdminFact(
                            'Phiên bản checkpoint',
                            result['checkpointVersion'],
                          ),
                          AdminFact(
                            'SHA256 checkpoint',
                            result['checkpointSha256'],
                          ),
                        ],
                      ),
                  ],
                );
              },
            );
          },
        ),
      ],
    ),
  );
}
