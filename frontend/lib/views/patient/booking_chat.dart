import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../services/ai_api.dart';
import 'skin_chat.dart';
import '../../services/api_service.dart';
import '../../services/skin_photo.dart';
import '../../widgets/booking_form.dart';
import '../../widgets/skin_demo.dart';
import '../../widgets/symptom_summary.dart';
import '../admin/admin_image_research_screen.dart';

enum _Page { home, chat, photo, review }

class _IntakeDraft {
  final booking = BookingChatDraft();
  final answers = List<String?>.filled(3, null);
  SymptomSummaryResult? result;
  String? imageName, imageFormat;
  String typed = '';
  int step = 0;
  String? sampleId;
}

class BookingChat extends StatefulWidget {
  final bool dermatology;
  final bool mockSummary;
  final String? sampleProvider;
  final ImagePicker? picker;
  const BookingChat({
    super.key,
    required this.dermatology,
    required this.mockSummary,
    this.sampleProvider,
    this.picker,
  });

  @override
  State<BookingChat> createState() => _BookingChatState();
}

class _BookingChatState extends State<BookingChat> {
  static const _background = Color(0xfff3f8f7);
  static const _ink = Color(0xff142b2b);
  static const _muted = Color(0xff475e60);
  static const _border = Color(0xffd8e6e3);
  static const _teal = Color(0xff00685f);
  static const _mint = Color(0xffd9f0e9);
  static const _blue = Color(0xff243f77);
  static const _lavender = Color(0xffe9efff);
  static const _questions = [
    'Bạn muốn khám vì vấn đề gì?',
    'Bạn thấy triệu chứng bắt đầu khi nào?',
    'Từ lúc bắt đầu, triệu chứng thay đổi thế nào?',
  ];

  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _api = AiApi();
  late final _auth = ApiService.auth;
  late final int _epoch;
  late bool _skin;
  late _Page _page;
  _Page _photoReturn = _Page.chat;
  var _branches = {true: _IntakeDraft(), false: _IntakeDraft()};
  _IntakeDraft get _intake => _branches[_skin]!;
  BookingChatDraft get _draft => _intake.booking;
  List<String?> get _answers => _intake.answers;
  SymptomSummaryResult? get _result => _intake.result;
  set _result(SymptomSummaryResult? value) => _intake.result = value;
  String? get _imageName => _intake.imageName;
  set _imageName(String? value) => _intake.imageName = value;
  String? get _imageFormat => _intake.imageFormat;
  set _imageFormat(String? value) => _intake.imageFormat = value;
  int get _step => _intake.step;
  set _step(int value) => _intake.step = value;
  String? _error;
  bool _busy = false, _previewFailed = false, _asking = false;
  bool get _allowed =>
      mounted && _auth.hasSession && _epoch == _auth.navigationEpoch;
  String get _branch => _skin ? 'Bệnh da liễu' : 'Triệu chứng khác';
  SymptomSummary? get _source => _answers.first == null
      ? null
      : SymptomSummary(
          symptoms: _answers.first!,
          onset: _answers[1],
          progression: _answers[2],
        );

  @override
  void initState() {
    super.initState();
    _epoch = _auth.navigationEpoch;
    _skin = widget.dermatology;
    _page = _skin ? _Page.chat : _Page.home;
    _auth.addListener(_sessionChanged);
  }

  @override
  void didUpdateWidget(BookingChat oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.dermatology != oldWidget.dermatology) {
      _switchBranch(widget.dermatology);
      _page = _skin ? _Page.chat : _Page.home;
    }
  }

  void _reset() {
    _branches = {true: _IntakeDraft(), false: _IntakeDraft()};
    _error = null;
    _previewFailed = false;
    _text.clear();
  }

  void _sessionChanged() {
    if (mounted && !_allowed) setState(_reset);
  }

  @override
  void dispose() {
    _auth.removeListener(_sessionChanged);
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _back() {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _page = switch (_page) {
        _Page.photo => _photoReturn,
        _Page.review => _Page.chat,
        _ => _Page.home,
      };
    });
  }

  void _switchBranch(bool skin) {
    if (_skin == skin) return;
    _intake.typed = _text.text;
    _skin = skin;
    _text.text = _intake.typed;
    _previewFailed = false;
  }

  void _start(bool skin) => setState(() {
    _switchBranch(skin);
    _page = _Page.chat;
    _error = null;
  });

  void _latest() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_allowed && _page == _Page.chat && _scroll.hasClients) {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
  });

  Future<void> _answer({String? quick, bool skip = false}) async {
    if (_busy || !_allowed || _step == 3) return;
    final value = (quick ?? _text.text).trim();
    if (!skip && value.isEmpty) return;
    if (!skip && value.runes.length > (_step == 1 ? 500 : 2000)) {
      setState(() => _error = 'Câu trả lời quá dài. Hãy rút ngắn nội dung.');
      return;
    }
    setState(() {
      _error = null;
      _answers[_step] = skip ? null : value;
      _step = _step == 0 && skip ? 3 : _step + 1;
      _text.clear();
    });
    if (_step == 3) {
      await _review();
    } else {
      _latest();
    }
  }

  Future<void> _review() async {
    if (_busy || !_allowed) return;
    FocusScope.of(context).unfocus();
    setState(() {
      final typed = _text.text.trim();
      if (_step < 3 &&
          typed.isNotEmpty &&
          typed.runes.length <= (_step == 1 ? 500 : 2000)) {
        _answers[_step++] = typed;
        _text.clear();
      }
      _page = _Page.review;
    });
    if (_result == null && _source != null) await _generate();
  }

  Future<bool> _consent(String provider, SymptomSummary source) async {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text('Gửi ca mẫu đến $provider?'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Chỉ gửi ba mục của ca tổng hợp bên dưới để chuẩn hóa, có thể dùng bản có dấu đã duyệt. Không gửi hồ sơ, ảnh hoặc lời khai tự nhập. Bạn có thể từ chối và vẫn đặt lịch.',
            ),
            _details(source),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Không gửi'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Đồng ý gửi ca mẫu'),
          ),
        ],
      ),
    );
    return agreed == true && _allowed;
  }

  // Tách kết quả chỉ đọc khỏi phần lời khai để người bệnh có thể tạo lại.
  Future<void> _generate() async {
    final source = _source;
    if (_busy || !_allowed || source == null || _result != null) return;
    setState(() {
      _busy = true;
      _previewFailed = false;
      _error = null;
    });
    try {
      final draft = _intake;
      final sampleId = draft.sampleId;
      final provider = widget.sampleProvider?.toUpperCase();
      if (sampleId != null) {
        _asking = true;
        final approved =
            provider != null && await _consent(widget.sampleProvider!, source);
        _asking = false;
        if (!approved || !_allowed) return;
        setState(() {});
      }
      if (!_allowed || draft != _intake) return;
      final json = sampleId == null
          ? await _api.post('symptom-summary/preview', source.toJson())
          : await _api.post('symptom-summary/cases/$sampleId/preview', {
              'consent': true,
              'provider': provider,
            });
      if (_allowed &&
          draft == _intake &&
          draft.sampleId == sampleId &&
          _answers[0] == source.symptoms &&
          _answers[1] == source.onset &&
          _answers[2] == source.progression) {
        setState(() {
          _result = SymptomSummaryResult.fromJson(json as Map);
          _step = 3;
        });
      }
    } catch (_) {
      if (_allowed) setState(() => _previewFailed = true);
    } finally {
      if (_allowed) setState(() => _busy = false);
    }
  }

  Future<void> _chooseSample() async {
    if (!_allowed || _busy || _source != null || _result != null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    List<dynamic> cases;
    try {
      cases = await _api.get('symptom-summary/cases') as List;
    } catch (_) {
      if (_allowed)
        setState(() => _error = 'Không tải được ca mẫu cho tài khoản này.');
      return;
    } finally {
      if (_allowed) setState(() => _busy = false);
    }
    if (!mounted || !_allowed) return;
    final selected = await showModalBottomSheet<Map>(
      context: context,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text('Ca tổng hợp gửi đến ${widget.sampleProvider}'),
            ),
            for (final sample in cases)
              ListTile(
                title: Text(sample['label'] as String),
                subtitle: Text(sample['symptoms'] as String),
                onTap: () => Navigator.pop(sheet, sample as Map),
              ),
          ],
        ),
      ),
    );
    if (!_allowed || selected == null) return;
    final source = SymptomSummary.fromJson(selected);
    setState(() {
      _intake.sampleId = selected['id'] as String;
      _answers.setAll(0, [source.symptoms, source.onset, source.progression]);
      _step = 3;
      _text.clear();
    });
    await _review();
  }

  // Khi đổi lời kể phải bỏ tham chiếu cũ trước khi cho chọn gửi lại.
  Future<void> _editSource() async {
    final edited = await editSymptomSummary(
      context,
      initial: _source,
      sourceOnly: true,
    );
    if (!_allowed || edited == null) return;
    final previous = _result;
    if (previous != null) {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        await _api.discardSummaryResult(previous.id);
      } catch (_) {
        if (_allowed)
          setState(() => _error = 'Chưa thể cập nhật nguồn. Hãy thử lại.');
        return;
      } finally {
        if (_allowed) setState(() => _busy = false);
      }
    }
    if (!_allowed) return;
    setState(() {
      _result = null;
      _intake.sampleId = null;
      _draft.summaryResult = null;
      _previewFailed = false;
      _answers.setAll(0, [edited.symptoms, edited.onset, edited.progression]);
      _step = 3;
    });
  }

  String? _format(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 255 &&
        bytes[1] == 216 &&
        bytes[2] == 255)
      return 'JPEG';
    const png = [137, 80, 78, 71, 13, 10, 26, 10];
    if (bytes.length >= png.length &&
        List.generate(
          png.length,
          (i) => bytes[i] == png[i],
        ).every((same) => same))
      return 'PNG';
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.take(4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP')
      return 'WebP';
    return null;
  }

  Future<void> _pickPhoto() async {
    if (_busy || !_allowed) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await (widget.picker ?? ImagePicker()).pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (file == null || !_allowed) return;
      final size = await file.length();
      if (!_allowed) return;
      final ceiling = kIsWeb ? webPreNormalizeLimit : photoLimit;
      if (size < 1 || size > ceiling) {
        setState(
          () => _error = kIsWeb
              ? 'Chọn ảnh gốc có dung lượng tối đa 15 MB.'
              : 'Chọn ảnh có dung lượng tối đa 5 MB.',
        );
        return;
      }
      final raw = await file.readAsBytes();
      if (!_allowed) return;
      final bytes = kIsWeb ? await privatePixels(raw) : raw;
      if (!_allowed) return;
      final format = _format(bytes);
      if (format == null) {
        setState(() => _error = 'Chỉ hỗ trợ ảnh JPEG, PNG hoặc WebP.');
        return;
      }
      setState(() {
        _draft.photo = bytes;
        _draft.uploadedPhoto = null;
        _imageName = file.name;
        _imageFormat = format;
        if (_page != _Page.photo) _photoReturn = _page;
        _page = _Page.photo;
      });
    } on FormatException catch (e) {
      if (_allowed) setState(() => _error = e.message);
    } catch (_) {
      if (_allowed)
        setState(() => _error = 'Không mở được ảnh. Hãy thử chọn lại.');
    } finally {
      if (_allowed) setState(() => _busy = false);
    }
  }

  void _openPhoto() => setState(() {
    _photoReturn = _page;
    _page = _Page.photo;
  });

  void _removePhoto() => setState(() {
    _draft.photo = null;
    _draft.uploadedPhoto = null;
    _imageName = _imageFormat = null;
  });

  // Chuyển lựa chọn chia sẻ sang form chung, chưa tạo lịch khi chỉ mở màn.
  Future<void> _book({bool include = false, bool direct = false}) async {
    if (_busy || !_allowed) return;
    setState(() => _busy = true);
    try {
      String? specialty;
      if (_skin && !direct) {
        try {
          for (final doctor in await ApiService.getClinicDoctors()) {
            if (doctor.displaySpecialty.trim().toLowerCase() == 'da liễu') {
              specialty = doctor.displaySpecialty.trim();
              break;
            }
          }
        } catch (_) {
          // The original booking screen can still load its own availability.
        }
      }
      if (!mounted || !_allowed) return;
      _draft.summaryResult = include ? _result : null;
      _draft.intakeSource = _source;
      final photoBeforeBooking = _draft.photo;
      final saved = await openBookingForm(
        context,
        preferredSpecialty: specialty,
        chatDraft: direct ? null : _draft,
        picker: widget.picker,
      );
      if (_allowed && !identical(photoBeforeBooking, _draft.photo)) {
        _imageName = _imageFormat = null;
      }
      if (saved && _allowed && !direct)
        setState(() {
          _reset();
          _page = _Page.home;
        });
    } finally {
      if (_allowed) setState(() => _busy = false);
    }
  }

  TextStyle _style(double size, {bool bold = false, Color color = _ink}) =>
      TextStyle(
        fontFamily: 'Roboto',
        fontSize: size,
        color: color,
        height: 1.4,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
      );
  Widget _textLine(
    String text, {
    double size = 14,
    bool bold = false,
    Color color = _ink,
  }) => Text(
    text,
    style: _style(size, bold: bold, color: color),
  );

  Widget _panel(List<Widget> children, {Color color = Colors.white}) =>
      Container(
        margin: const EdgeInsets.only(bottom: 13),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );

  Widget _tag(String label, Color bg, Color color) => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
      margin: const EdgeInsets.only(bottom: 13),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(9),
      ),
      child: _textLine(label, size: 11, bold: true, color: color),
    ),
  );
  Widget get _branchTag => _tag(
    _skin ? 'DA LIỄU' : 'TRIỆU CHỨNG KHÁC',
    _skin ? _mint : _lavender,
    _skin ? _teal : _blue,
  );

  Widget _outline(String text, VoidCallback action) =>
      OutlinedButton(onPressed: _busy ? null : action, child: Text(text));
  Widget _footer(String label, VoidCallback action, {String? hint}) =>
      ColoredBox(
        color: Colors.white,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hint != null) _textLine(hint, size: 12, color: _muted),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: _teal,
                    minimumSize: const Size(0, 47),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: _busy ? null : action,
                  child: Text(label, textAlign: TextAlign.center),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _entry(bool skin, String title, String description) => Padding(
    padding: const EdgeInsets.only(bottom: 13),
    child: Material(
      color: skin ? _mint : _lavender,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: _busy ? null : () => _start(skin),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (skin)
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Icon(Icons.image_outlined, size: 21, color: _ink),
                ),
              _textLine(
                title,
                size: 22,
                bold: true,
                color: skin ? _ink : _blue,
              ),
              const SizedBox(height: 6),
              _textLine(description, color: _muted),
              const SizedBox(height: 7),
              _textLine('Bắt đầu  →', bold: true, color: skin ? _teal : _blue),
            ],
          ),
        ),
      ),
    ),
  );

  List<Widget> _home() => [
    _textLine('Bạn muốn khám về vấn đề gì?', size: 27, bold: true),
    const SizedBox(height: 14),
    _textLine('Chọn một mục để chuẩn bị thông tin gửi bác sĩ.', color: _muted),
    const SizedBox(height: 13),
    _entry(
      true,
      'Bệnh da liễu',
      const bool.fromEnvironment('MEDAI_CHAT_V3')
          ? 'Chụp hoặc chọn một ảnh. Bạn có thể kể thêm nếu muốn.'
          : 'Mô tả vấn đề về da và đính kèm ảnh nếu muốn.',
    ),
    _entry(
      false,
      'Triệu chứng khác',
      'Mô tả vấn đề bằng lời của bạn để chuẩn bị buổi khám.',
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: _outline('Đặt lịch trực tiếp', () => _book(direct: true)),
    ),
  ];

  String _question(int index) => _skin
      ? switch (index) {
          0 =>
            'Vùng da nào khiến bạn khó chịu? Bạn có thể thêm một ảnh để bác sĩ xem.',
          _ => _questions[index],
        }
      : _questions[index];

  Widget _bubble(String message, {bool own = false}) => Align(
    alignment: own ? Alignment.centerRight : Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: own ? .76 : .83,
      child: Container(
        margin: const EdgeInsets.only(bottom: 13),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
        decoration: BoxDecoration(
          color: own ? _mint : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: own ? null : Border.all(color: _border),
        ),
        child: _textLine(message),
      ),
    ),
  );

  Widget _thumbnail({double width = 64, double height = 52}) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: Image.memory(
      _draft.photo!,
      width: width,
      height: height,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => SizedBox(
        width: width,
        height: height,
        child: const Icon(Icons.broken_image_outlined),
      ),
    ),
  );

  List<Widget> _chat() => [
    _branchTag,
    if (_step == 0)
      _textLine(
        widget.mockSummary
            ? 'Lời khai tự nhập dùng mô phỏng nội bộ. Không nhập thông tin định danh. Bạn có thể bỏ qua tóm tắt.'
            : 'Bạn có thể đặt lịch không cần tóm tắt.',
        color: _muted,
      ),
    if (widget.sampleProvider != null && _step == 0)
      Align(
        alignment: Alignment.centerLeft,
        child: _outline('Chọn ca mẫu ${widget.sampleProvider}', _chooseSample),
      ),
    for (var i = 0; i < _step && _answers.first != null; i++) ...[
      _bubble(_question(i)),
      _bubble(_answers[i] ?? 'Chưa cung cấp', own: true),
    ],
    if (_step < 3) _bubble(_question(_step)),
    if (_skin && _draft.photo == null && _step == 0)
      _panel([
        _textLine('Chọn ảnh da', bold: true),
        _textLine(
          'Thêm một ảnh từ thiết bị. Bạn có thể xem, thay hoặc gỡ trước khi đặt lịch.',
          color: _muted,
        ),
        _outline('Chọn ảnh', _pickPhoto),
      ]),
    if (_step < 3)
      Wrap(
        spacing: 12,
        runSpacing: 6,
        children: [
          if (_step == 1)
            _outline('Ba ngày trước', () => _answer(quick: 'Ba ngày trước')),
          if (_step == 2)
            _outline('Nặng hơn', () => _answer(quick: 'Nặng hơn')),
          if (_step > 0)
            _outline(
              _step == 1 ? 'Không nhớ' : 'Bỏ qua',
              () => _answer(skip: true),
            ),
          _outline('Chọn giờ khám', _review),
        ],
      )
    else
      Align(
        alignment: Alignment.centerLeft,
        child: _outline('Xem lại thông tin', _review),
      ),
    if (_skin && _draft.photo != null) ...[
      const SizedBox(height: 12),
      _panel([
        InkWell(
          onTap: _busy ? null : _openPhoto,
          child: Row(
            children: [
              _thumbnail(),
              const SizedBox(width: 12),
              Expanded(
                child: _textLine(
                  _draft.skin.share
                      ? 'Ảnh và kết quả AI · Xem lại'
                      : _draft.skin.result != null
                      ? 'Chỉ gửi ảnh · Xem lại'
                      : '1 ảnh đính kèm · Xem ảnh',
                  color: _teal,
                  bold: true,
                ),
              ),
            ],
          ),
        ),
      ]),
    ],
    if (_skin)
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: _busy
              ? null
              : () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) =>
                        AdminImageResearchScreen.patient(api: _auth.api),
                  ),
                ),
          child: const Text('Thử AI trên ảnh mẫu'),
        ),
      ),
  ];

  Widget _composer() => ColoredBox(
    color: Colors.white,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _background,
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: _border),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            child: Row(
              children: [
                if (_skin)
                  IconButton.filledTonal(
                    tooltip: 'Chọn ảnh',
                    onPressed: _busy ? null : _pickPhoto,
                    style: IconButton.styleFrom(
                      backgroundColor: _mint,
                      foregroundColor: _teal,
                    ),
                    icon: const Icon(Icons.add),
                  )
                else
                  const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const ValueKey('booking-chat-input'),
                    controller: _text,
                    style: _style(14),
                    enabled: !_busy && _step < 3,
                    minLines: 1,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText:
                          MediaQuery.viewInsetsOf(context).bottom > 0 &&
                              _step < 3
                          ? [
                              _skin ? 'Vùng da nào?' : 'Vấn đề chính',
                              'Bắt đầu khi nào?',
                              'Diễn biến',
                            ][_step]
                          : null,
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      hintText: _step == 0
                          ? (_skin
                                ? 'Mô tả vấn đề về da…'
                                : 'Mô tả triệu chứng…')
                          : 'Nhập câu trả lời…',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                IconButton.filled(
                  tooltip: 'Gửi',
                  onPressed: _busy || _step == 3 ? null : _answer,
                  style: IconButton.styleFrom(backgroundColor: _teal),
                  icon: const Icon(Icons.arrow_upward),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _photo() => [
    if (skinDemoEnabled && _skin && _draft.photo != null) ...[
      _textLine('Bác sĩ nhận ảnh khi bạn xác nhận đặt lịch.', color: _muted),
      const SizedBox(height: 8),
    ] else ...[
      _textLine('Ảnh sẽ gửi bác sĩ', size: 27, bold: true),
      const SizedBox(height: 12),
      _textLine('Bác sĩ nhận ảnh khi bạn xác nhận đặt lịch.', color: _muted),
      const SizedBox(height: 13),
    ],
    _panel([
      if (_draft.photo case final bytes?)
        Row(
          children: [
            _thumbnail(width: 80, height: 72),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _textLine(_imageName ?? 'Ảnh đã chọn', bold: true),
                  _textLine(
                    [
                      if (_imageFormat != null) _imageFormat!,
                      '${(bytes.length / 1024).ceil()} KB',
                    ].join(' · '),
                    size: 12,
                    color: _muted,
                  ),
                ],
              ),
            ),
          ],
        )
      else
        _textLine('Chưa chọn ảnh.', color: _muted),
      const SizedBox(height: 10),
      Wrap(
        spacing: 12,
        children: [
          _outline(_draft.photo == null ? 'Chọn ảnh' : 'Thay ảnh', _pickPhoto),
          if (_draft.photo != null) _outline('Gỡ ảnh', _removePhoto),
        ],
      ),
    ]),
    if (skinDemoEnabled && _skin && _draft.photo != null)
      SkinDemoPanel(
        key: ObjectKey(_draft.photo), photo: _draft.photo!, selection:_draft.skin,
        enabled: !_busy, onChanged:()=>setState((){}),
      ),
    _panel([
      _textLine('Ảnh rõ và đủ sáng', bold: true),
      _textLine('Giữ vùng da cần khám trong khung hình.', color: _muted),
    ]),
  ];

  Widget _details(SymptomSummary? data) => _textLine(
    data == null
        ? 'Chưa cung cấp.'
        : [
            data.symptoms,
            'Bắt đầu: ${data.onset ?? 'Chưa cung cấp'}',
            'Diễn biến: ${data.progression ?? 'Chưa cung cấp'}',
          ].join('\n'),
    color: _muted,
  );

  List<Widget> _reviewBody() => [
    if (_previewFailed) ...[
      _tag('CÓ THỂ THỬ LẠI', const Color(0xffffefd6), const Color(0xff744414)),
      _textLine('Bạn vẫn có thể đặt lịch', size: 27, bold: true),
      const SizedBox(height: 12),
      _textLine('Triệu chứng đã nhập vẫn có trong bản nháp.', color: _muted),
      const SizedBox(height: 13),
    ] else
      _branchTag,
    _panel([
      _textLine('Thông tin bạn cung cấp', bold: true),
      const SizedBox(height: 4),
      _details(_source),
      _outline('Sửa thông tin', _editSource),
    ]),
    if (_skin && _draft.photo != null)
      _panel([
        _textLine('Ảnh đính kèm', bold: true),
        _textLine('1 ảnh đã chọn · gửi riêng cho bác sĩ', color: _muted),
        Row(
          children: [
            _thumbnail(width: 56, height: 46),
            const SizedBox(width: 12),
            Flexible(child: _outline('Xem / thay ảnh', _openPhoto)),
          ],
        ),
        if (_draft.skin.result case final result?)
          SkinReview(result,editable:true,shared:_draft.skin.share,
            onShare:_busy?null:(v)=>setState(()=>_draft.skin.share=v)),
      ]),
    if (_result case final result?) ...[
      _panel([
        _textLine('Bản tóm tắt của AI', bold: true),
        const SizedBox(height: 4),
        _details(result.summary),
        _tag(
          summaryProviderLabel(result.mode) != null
              ? 'TÓM TẮT DO AI TẠO · ${summaryProviderLabel(result.mode)!.toUpperCase()} · CHỈ ĐỌC'
              : widget.mockSummary || result.mode == 'MOCK'
              ? 'CHỈ ĐỌC · MÔ PHỎNG NỘI BỘ'
              : 'CHỈ ĐỌC',
          _mint,
          _teal,
        ),
      ]),
      Align(
        alignment: Alignment.centerLeft,
        child: _outline('Tiếp tục không kèm tóm tắt', _book),
      ),
    ] else if (_source != null)
      Align(
        alignment: Alignment.centerLeft,
        child: _outline(
          _previewFailed ? 'Thử tạo lại' : 'Tạo bản tóm tắt mới',
          _generate,
        ),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    if (!_allowed) return const Center(child: Text('Phiên đã thay đổi.'));
    if (const bool.fromEnvironment('MEDAI_CHAT_V3') && _skin && _page == _Page.chat) {
      return SkinChat(key: ValueKey(_epoch), onBack:_back, picker:widget.picker);
    }
    final (title, subtitle) = switch (_page) {
      _Page.home => ('Trợ lý AI', 'Smart Healthcare · Bệnh nhân'),
      _Page.chat => (
        _branch,
        _skin
            ? 'Trợ lý đặt lịch · ${_draft.photo == null ? 'Ảnh tùy chọn' : 'Ảnh đã chọn'}'
            : 'Trợ lý đặt lịch · Mô tả bằng lời của bạn',
      ),
      _Page.photo => ('Chọn ảnh da', 'Da liễu · Xem trước ảnh đính kèm'),
      _Page.review =>
        _previewFailed
            ? (
                'Chưa tạo được tóm tắt',
                'Trợ lý đặt lịch · Nội dung đã nhập được giữ',
              )
            : ('Thông tin gửi bác sĩ', '$_branch · Xem lại trước khi chọn giờ'),
    };
    return PopScope(
      canPop: _page == _Page.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: _background,
        bottomNavigationBar: switch (_page) {
          _Page.photo => _footer(
            _draft.photo == null ? 'Xong' : 'Dùng ảnh này',
            _back,
          ),
          _Page.review => _footer(
            _previewFailed ? 'Tiếp tục không kèm tóm tắt' : 'Tiếp tục đặt lịch',
            () => _book(include: !_previewFailed),
            hint: _result == null
                ? 'Chọn bác sĩ và giờ khám ở bước tiếp theo.'
                : 'Tiếp tục để dùng bản tóm tắt và lời khai gốc. Chỉ gửi khi xác nhận đặt lịch.',
          ),
          _ => null,
        },
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      key: ValueKey(_page),
                      controller: _page == _Page.chat ? _scroll : null,
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_page != _Page.chat ||
                              MediaQuery.viewInsetsOf(context).bottom == 0)
                            ColoredBox(
                              color: Colors.white,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  0,
                                  12,
                                  0,
                                  18,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (_page != _Page.home) ...[
                                          IconButton.filledTonal(
                                            tooltip: 'Quay lại',
                                            onPressed: _busy ? null : _back,
                                            style: IconButton.styleFrom(
                                              backgroundColor: _background,
                                              foregroundColor: _ink,
                                            ),
                                            icon: const Icon(
                                              Icons.chevron_left,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                        ],
                                        Expanded(
                                          child: _textLine(
                                            title,
                                            size: 21,
                                            bold: true,
                                          ),
                                        ),
                                      ],
                                    ),
                                    _textLine(
                                      subtitle,
                                      size: 12,
                                      color: _muted,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          const SizedBox(height: 16),
                          ...switch (_page) {
                            _Page.home => _home(),
                            _Page.chat => _chat(),
                            _Page.photo => _photo(),
                            _Page.review => _reviewBody(),
                          },
                          if (_error case final error?)
                            _textLine(error, color: const Color(0xff8a221a)),
                        ],
                      ),
                    ),
                  ),
                  if (_busy && !_asking) const LinearProgressIndicator(),
                  if (_page == _Page.chat) _composer(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
