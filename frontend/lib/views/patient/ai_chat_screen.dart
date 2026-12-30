import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../services/ai_api.dart';
import '../../services/api_service.dart';
import '../../services/skin_photo.dart';
import '../../widgets/api_error.dart';
import '../../widgets/ai_report_card.dart';
import '../../widgets/booking_form.dart';
import '../../widgets/symptom_summary.dart';
import 'booking_chat.dart';
import '../../models/booking_time.dart';

class AIChatScreen extends StatefulWidget {
  final ImagePicker? picker;
  final bool dermatology;
  const AIChatScreen({super.key, this.picker, this.dermatology = false});
  @override
  State<AIChatScreen> createState() => _AIChatScreenState();
}

class _AIChatScreenState extends State<AIChatScreen> {
  final _text = TextEditingController(), _scroll = ScrollController();
  final _api = AiApi();
  late final _picker = widget.picker ?? ImagePicker();
  List<dynamic> _messages = [];
  Map? _capabilities;
  int? _conversation;
  Uint8List? _photo;
  String? _uploaded, _error, _pendingKey, _pendingText;
  bool _imageMode = false, _busy = false, _loading = true;
  int _generation = 0;
  late int _epoch;
  bool get _allowed =>
      ApiService.auth.hasSession && _epoch == ApiService.auth.navigationEpoch;
  bool _valid(int g) => mounted && _allowed && g == _generation;
  bool get _mockSummary => _capabilities?['symptomSummary']?['mode'] == 'MOCK';
  bool get _currentWorkspace =>
      _capabilities?.containsKey('symptomSummary') ?? true;
  String _key() => List.generate(
    32,
    (_) => Random.secure().nextInt(16).toRadixString(16),
  ).join();
  @override
  void initState() {
    super.initState();
    _epoch = ApiService.auth.navigationEpoch;
    ApiService.auth.addListener(_session);
    _initial();
  }

  void _session() {
    if (!_allowed && mounted) {
      ++_generation;
      _text.clear();
      setState(() {
        _messages = [];
        _photo = null;
        _conversation = null;
        _uploaded = null;
        _pendingKey = null;
        _pendingText = null;
        _busy = false;
        _loading = false;
        _error = 'Phiên đã thay đổi. Vui lòng mở lại Trợ lý AI.';
      });
    }
  }

  @override
  void dispose() {
    ++_generation;
    ApiService.auth.removeListener(_session);
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _initial() async {
    final g = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final c = await _api.get('capabilities');
      if (!_valid(g)) return;
      _capabilities = c as Map;
      if (_currentWorkspace) return;
      final list = await _api.get('conversations') as List;
      if (!mounted || !_valid(g)) return;
      if (list.isNotEmpty) {
        final r = await _api.get('conversations/${list.first['id']}');
        if (!_valid(g)) return;
        _conversation = r['id'];
        _messages = r['messages'];
      }
    } catch (e) {
      if (_valid(g)) _error = apiErrorText(e);
    } finally {
      if (_valid(g)) setState(() => _loading = false);
    }
  }

  Future<void> _history() async {
    final g = ++_generation;
    setState(() => _busy = true);
    try {
      final list = await _api.get('conversations') as List;
      if (!_valid(g)) return;
      setState(() => _busy = false);
      final id = await showModalBottomSheet<int>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => ListenableBuilder(
          listenable: ApiService.auth,
          builder: (ctx, _) => !_allowed
              ? const SafeArea(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Phiên đã thay đổi.'),
                  ),
                )
              : SafeArea(
                  child: SizedBox(
                    height: MediaQuery.sizeOf(ctx).height * .65,
                    child: Column(
                      children: [
                        const ListTile(title: Text('Lịch sử hội thoại')),
                        Expanded(
                          child: list.isEmpty
                              ? const Center(child: Text('Chưa có hội thoại.'))
                              : ListView(
                                  children: [
                                    for (final c in list)
                                      ListTile(
                                        title: Text(c['title']),
                                        subtitle: Text(_time(c['createdAt'])),
                                        onTap: () =>
                                            Navigator.pop(ctx, c['id']),
                                      ),
                                  ],
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      );
      if (!_valid(g) || id == null) return;
      setState(() => _busy = true);
      final r = await _api.get('conversations/$id');
      if (!_valid(g)) return;
      setState(() {
        _conversation = id;
        _messages = r['messages'];
        _error = null;
        _resetDraft();
      });
    } catch (e) {
      if (_valid(g)) setState(() => _error = apiErrorText(e));
    } finally {
      if (_valid(g)) setState(() => _busy = false);
    }
  }

  void _resetDraft() {
    _text.clear();
    _photo = null;
    _uploaded = null;
    _pendingKey = null;
    _pendingText = null;
  }

  Future<void> _new({bool hide = false}) async {
    if (_busy || !_allowed) return;
    if (hide && _conversation != null) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Ẩn hội thoại này?'),
          content: const Text('Bản đánh giá đã đính kèm lịch vẫn được giữ.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Giữ lại'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Ẩn'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted || !_allowed) return;
      setState(() => _busy = true);
      try {
        await _api.hide(_conversation!);
        if (!_allowed || !mounted) return;
      } catch (e) {
        if (mounted && _allowed)
          setState(() {
            _error = apiErrorText(e);
            _busy = false;
          });
        return;
      }
    }
    if (!mounted || !_allowed) return;
    ++_generation;
    setState(() {
      _conversation = null;
      _messages = [];
      _error = null;
      _busy = false;
      _resetDraft();
    });
  }

  Future<void> _pick(ImageSource source) async {
    final g = _generation;
    try {
      final f = await _picker.pickImage(source: source);
      if (f == null || !_valid(g)) return;
      final ceiling = kIsWeb ? webPreNormalizeLimit : photoLimit;
      if (await f.length() > ceiling) {
        throw FormatException(
          kIsWeb ? 'Ảnh gốc tối đa 15 MB.' : 'Ảnh tối đa 5 MB.',
        );
      }
      final raw = await f.readAsBytes();
      if (!_valid(g)) return;
      final bytes = kIsWeb ? await privatePixels(raw) : raw;
      if (!_valid(g)) return;
      setState(() {
        _photo = bytes;
        _uploaded = null;
        _pendingKey = null;
        _pendingText = null;
      });
    } on FormatException catch (e) {
      if (_valid(g)) setState(() => _error = e.message);
    } catch (e) {
      if (_valid(g))
        setState(
          () => _error = e is Exception && e.toString().contains('5 MB')
              ? 'Ảnh tối đa 5 MB.'
              : 'Chưa thể chọn/chụp ảnh. Kiểm tra quyền truy cập rồi thử lại.',
        );
    }
  }

  Future<void> _reevaluate(Map m) async {
    if (_busy || !_allowed) return;
    final g = ++_generation;
    setState(() => _busy = true);
    try {
      final imageId = m['imageId'] as String?;
      final bytes = imageId == null ? null : await _api.image(imageId);
      if (!_valid(g)) return;
      setState(() {
        _text.text = m['text'];
        _imageMode = imageId != null;
        _photo = bytes;
        _uploaded = imageId;
        _pendingKey = null;
        _pendingText = null;
        _error = null;
      });
    } catch (e) {
      if (_valid(g)) setState(() => _error = apiErrorText(e));
    } finally {
      if (_valid(g)) setState(() => _busy = false);
    }
  }

  Future<void> _send({bool retry = false}) async {
    if (_busy || _loading || !_allowed) return;
    final text = retry ? _pendingText : _text.text.trim();
    if (text == null || text.isEmpty) {
      setState(() => _error = 'Hãy nhập mô tả trước khi gửi.');
      return;
    }
    if (_imageMode && _photo == null) {
      setState(
        () => _error = 'Chọn ảnh kèm mô tả, hoặc chuyển sang Triệu chứng.',
      );
      return;
    }
    final g = ++_generation;
    setState(() {
      _busy = true;
      _error = null;
    });
    _pendingText = text;
    _pendingKey = retry ? _pendingKey ?? _key() : _key();
    try {
      if (_conversation == null) {
        final c = await _api.post('conversations', {
          'title': _imageMode ? 'Ảnh da liễu' : 'Triệu chứng',
        });
        if (!_valid(g)) return;
        _conversation = c['id'];
      }
      if (_imageMode && _photo != null && _uploaded == null) {
        final id = await _api.upload(_photo!);
        if (!_valid(g)) return;
        _uploaded = id;
      }
      await _api.post('conversations/$_conversation/messages', {
        'text': text,
        'requestKey': _pendingKey,
        if (_imageMode && _uploaded != null) 'imageId': _uploaded,
      });
      if (!_valid(g)) return;
      final r = await _api.get('conversations/$_conversation');
      if (!_valid(g)) return;
      setState(() {
        _messages = r['messages'];
        _resetDraft();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients)
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
      });
    } catch (e) {
      if (_valid(g)) setState(() => _error = apiErrorText(e));
    } finally {
      if (_valid(g)) setState(() => _busy = false);
    }
  }

  String _time(dynamic value) {
    final d = clinicTime(DateTime.parse(value as String));
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => _currentWorkspace
      ? BookingChat(
          dermatology: widget.dermatology,
          mockSummary: _mockSummary,
          sampleProvider: summaryProviderLabel(
            _capabilities?['symptomSummary']?['sampleMode'],
          ),
          picker: widget.picker,
        )
      : Scaffold(
          appBar: AppBar(
            title: const Text('Trợ lý AI'),
            actions: [
              ...[
                IconButton(
                  tooltip: 'Hội thoại mới',
                  onPressed: _busy || _loading || !_allowed
                      ? null
                      : () => _new(),
                  icon: const Icon(Icons.add_comment_outlined),
                ),
                IconButton(
                  tooltip: 'Lịch sử',
                  onPressed: _busy || _loading || !_allowed ? null : _history,
                  icon: const Icon(Icons.history),
                ),
                if (_conversation != null)
                  IconButton(
                    tooltip: 'Ẩn hội thoại',
                    onPressed: _busy ? null : () => _new(hide: true),
                    icon: const Icon(Icons.archive_outlined),
                  ),
              ],
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : ListView(
                          controller: _scroll,
                          padding: const EdgeInsets.all(12),
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                              child: Column(
                                children: [
                                  Text(
                                    _imageMode &&
                                            _capabilities?['image'] == false
                                        ? 'AI ảnh đang nghiên cứu. Ảnh được lưu riêng tư.'
                                        : _capabilities?['status'] == 'BLOCKED'
                                        ? 'Model chưa sẵn sàng · chỉ lưu mô tả/ảnh, chưa tư vấn y tế'
                                        : 'Trạng thái model: ${_capabilities?['status'] ?? 'Đang kiểm tra'}',
                                  ),
                                  Wrap(
                                    spacing: 8,
                                    children: [
                                      ChoiceChip(
                                        label: Text('Triệu chứng'),
                                        selected: !_imageMode,
                                        onSelected: _busy || _pendingKey != null
                                            ? null
                                            : (_) => setState(
                                                () => _imageMode = false,
                                              ),
                                      ),
                                      ChoiceChip(
                                        label: Text('Ảnh da liễu'),
                                        selected: _imageMode,
                                        onSelected: _busy || _pendingKey != null
                                            ? null
                                            : (_) => setState(
                                                () => _imageMode = true,
                                              ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),

                            if (_messages.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(16),
                                child: Text(
                                  'Nhập triệu chứng hoặc chọn ảnh kèm mô tả. Hội thoại được lưu riêng theo tài khoản. Chưa có model đã kiểm chứng để tạo kết quả AI.',
                                ),
                              ),
                            if (_error != null)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      _error!,
                                      style: TextStyle(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.error,
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: _busy || !_allowed
                                          ? null
                                          : () => _pendingKey != null
                                                ? _send(retry: true)
                                                : _initial(),
                                      child: const Text('Thử lại'),
                                    ),
                                  ],
                                ),
                              ),

                            for (final m in _messages)
                              Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SelectableText(m['text']),
                                      Text(
                                        _time(m['createdAt']),
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                      if (m['imageId'] != null)
                                        AiPrivateImage(
                                          key: ValueKey(m['imageId']),
                                          id: m['imageId'],
                                        ),
                                      const Divider(),
                                      if (m['status'] == 'SUCCEEDED') ...[
                                        SelectableText(
                                          aiOutputText(m['output'] as Map),
                                        ),
                                        AiReportCard(
                                          assessmentId: m['assessmentId'],
                                        ),
                                        FilledButton(
                                          onPressed: () => openBookingForm(
                                            context,
                                            aiAssessmentId: m['assessmentId'],
                                          ),
                                          child: const Text(
                                            'Đặt lịch kèm kết quả AI',
                                          ),
                                        ),
                                      ] else
                                        Text(switch (m['status']) {
                                          'BLOCKED' =>
                                            'Chưa thể đánh giá: thiếu model đã kiểm chứng. Mô tả đã lưu; không có chẩn đoán hoặc điểm số.',
                                          'PROCESSING' =>
                                            'Đang xử lý trên máy chủ. Mở lại hội thoại để cập nhật.',
                                          _ =>
                                            'Đánh giá thất bại. Có thể gửi lại thành bản mới.',
                                        }),
                                      if (m['status'] == 'FAILED' ||
                                          m['status'] == 'BLOCKED')
                                        TextButton(
                                          onPressed: _busy
                                              ? null
                                              : () => _reevaluate(m),
                                          child: const Text(
                                            'Đánh giá lại thành bản mới',
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_photo != null && _imageMode)
                        Row(
                          children: [
                            Expanded(
                              child: Image.memory(
                                _photo!,
                                height:
                                    MediaQuery.viewInsetsOf(context).bottom > 0
                                    ? 40
                                    : 100,
                                fit: BoxFit.contain,
                              ),
                            ),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => setState(() {
                                      _photo = null;
                                      _uploaded = null;
                                      _pendingKey = null;
                                      _pendingText = null;
                                    }),
                              child: const Text('Hủy ảnh'),
                            ),
                          ],
                        ),
                      if (_imageMode)
                        Wrap(
                          spacing: 12,
                          children: [
                            TextButton.icon(
                              onPressed: _busy || _pendingKey != null
                                  ? null
                                  : () => _pick(ImageSource.camera),
                              icon: const Icon(Icons.camera_alt_outlined),
                              label: const Text('Chụp ảnh'),
                            ),
                            TextButton.icon(
                              onPressed: _busy || _pendingKey != null
                                  ? null
                                  : () => _pick(ImageSource.gallery),
                              icon: const Icon(Icons.photo_library_outlined),
                              label: const Text('Chọn / đổi ảnh'),
                            ),
                          ],
                        ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _text,
                              enabled:
                                  !_busy && _allowed && _pendingKey == null,
                              minLines: 1,
                              maxLines: 4,
                              maxLength: 10000,
                              keyboardType: TextInputType.multiline,
                              decoration: const InputDecoration(
                                labelText: 'Mô tả triệu chứng',
                                border: OutlineInputBorder(),
                                counterText: '',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filled(
                            tooltip: 'Gửi mô tả',
                            onPressed:
                                _busy ||
                                    _loading ||
                                    !_allowed ||
                                    _pendingKey != null
                                ? null
                                : () => _send(),
                            icon: _busy
                                ? const SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(),
                                  )
                                : const Icon(Icons.send),
                          ),
                        ],
                      ),
                      if (_pendingKey != null && !_busy)
                        TextButton(
                          onPressed: () => setState(() {
                            _pendingKey = null;
                            _pendingText = null;
                          }),
                          child: const Text(
                            'Sửa thành yêu cầu mới (có thể tạo bản đánh giá khác)',
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
}
