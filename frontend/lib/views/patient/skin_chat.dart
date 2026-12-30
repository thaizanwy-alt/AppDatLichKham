import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:image_picker/image_picker.dart';
import '../../services/ai_api.dart';
import '../../services/api_client.dart';
import '../../services/api_service.dart';
import '../../services/skin_photo.dart';
import '../../widgets/booking_form.dart';
import '../../widgets/skin_demo.dart';
import '../../widgets/symptom_summary.dart';

const _chat55 = bool.fromEnvironment('MEDAI_CHAT_55');
const _teal = Color(0xff006b61),
    _ink = Color(0xff123643),
    _mist = Color(0xffeff6f6);
String _id() => List.generate(
  32,
  (_) => Random.secure().nextInt(16).toRadixString(16),
).join();
typedef _Line = ({String text, bool mine, Uint8List? image});
const _credit = [
  'CDC / Dr. Lucille K. Georg · phạm vi công cộng · cánh tay',
  'Mohammad3021 · CC0 · bụng',
  'Haley Otman · CC BY 3.0 · khuỷu tay',
  'Alborz Fallah · CC BY-SA 3.0 · khuỷu tay',
];
const _sources = [
  'Ringworm_on_the_arm,_or_tinea_corporis_due_to_Trichophyton_mentagrophytes_PHIL_2938_lores.jpg',
  'Tinea_corporis.jpg',
  'Psoriasis_on_elbow.jpg',
  'Psoriasis_in_elbow.jpg',
];

// Partition only literal text already recognized by the server and still
// present after the last correction. Never infer symptoms from model scores.
SymptomSummary reviewSkinStory(Map story) {
  final lines = (story['narrative'] as List).whereType<String>().toList();
  final onset = story['since'] as String?;
  final course = story['course'] as String?;
  String? progression;
  final timeline = RegExp(
    r'(?:^|[\s,;.])((?:(?:không|khong|chưa|chua|ko|kh|k|vẫn|van|đã|da|đang|dang|còn|con|không còn|khong con|bắt đầu|bat dau)\s+)?(?:lan|giảm|giam|tăng|tang|bớt|bot|nặng hơn|nang hon|đỡ hơn|do hon|thay đổi|thay doi|rộng hơn|rong hon|ổn định|on dinh|vẫn vậy|van vay|không đổi|khong doi|như cũ|nhu cu|to hơn|to hon)(?:[\s,.!;].*)?)$',
    caseSensitive: false,
  );
  // QA56 can return just the course clause. Preserve its time and
  // negation, and only remove the literal suffix at a clause boundary.
  if (course != null && course.isNotEmpty && !lines.contains(course)) {
    final boundary = RegExp(
      '[,;.\\n]\\s*' + RegExp.escape(course) + r'[.!; ]*$',
    );
    final index = lines.lastIndexWhere(boundary.hasMatch);
    if (index >= 0) {
      progression = course;
      lines[index] = lines[index].replaceFirst(boundary, '').trim();
    }
  }
  if (course != null && lines.contains(course)) {
    final i = lines.indexOf(course);
    final match = timeline.firstMatch(course);
    final timedCourse = RegExp(
      r'^(?:\d+|một|mot|hai|ba|vài|vai) (?:ngày|ngay|tuần|tuan|hôm|hom) nay ',
      caseSensitive: false,
    ).hasMatch(course);
    if (!timedCourse && match != null && match.start > 0) {
      final prefix = course.substring(0, match.start).trim();
      final afterTime = RegExp(
        r'(?:ngày|ngay|tuần|tuan|tháng|thang|giờ|gio|năm|nam|qua|nay)[,; ]*$',
        caseSensitive: false,
      ).hasMatch(prefix);
      if (prefix.isNotEmpty &&
          (afterTime || RegExp(r'[,;.]').hasMatch(course[match.start]))) {
        progression = match.group(1);
        lines[i] = prefix;
      }
    }
    if (progression == null) {
      // Leave an indivisible sentence quoted in full to preserve negation.
      progression = course;
      if (lines.length > 1) lines.removeAt(i);
    }
  }
  if (onset != null) {
    final ascii = onset
        .replaceAll('ngày', 'ngay')
        .replaceAll('tuần', 'tuan')
        .replaceAll('tháng', 'thang')
        .replaceAll('năm', 'nam')
        .replaceAll('giờ', 'gio')
        .replaceAll('hôm', 'hom');
    for (var i = 0; i < lines.length; i++) {
      final suffix = RegExp(
        '(?:^|\\s+)(?:từ |tu )?(?:${RegExp.escape(onset)}|${RegExp.escape(ascii)})[,.; ]*\$',
        caseSensitive: false,
      );
      final shorter = lines[i].replaceFirst(suffix, '').trim();
      if (shorter.isNotEmpty || lines.length > 1) lines[i] = shorter;
    }
  }
  final description = lines.where((s) => s.isNotEmpty).join('\n');
  return SymptomSummary(
    symptoms: description.isEmpty
        ? (story['narrative'] as List).join('\n')
        : description,
    onset: onset,
    progression: progression,
  );
}

class SkinChat extends StatefulWidget {
  const SkinChat({
    super.key,
    required this.onBack,
    this.picker,
    this.directGalleryOnWeb = kIsWeb,
  });
  final VoidCallback onBack;
  final ImagePicker? picker;
  final bool directGalleryOnWeb;
  @override
  State<SkinChat> createState() => _SkinChatState();
}

class _SkinChatState extends State<SkinChat> {
  final text = TextEditingController(),
      scroll = ScrollController(),
      focus = FocusNode();
  final lines = <_Line>[];
  var booking = BookingChatDraft();
  late final photos = SkinPhotos(widget.picker);
  final epoch = ApiService.auth.navigationEpoch;
  bool get alive =>
      mounted &&
      ApiService.auth.hasSession &&
      ApiService.auth.navigationEpoch == epoch;
  int gen = 0, rev = 0;
  String chat = _id(), phase = '', sample = '', notice = '';
  String? retryKey, retryAction;
  Uint8List? image;
  SkinResult? result;
  Map story = {};
  bool working = false, picking = false, bookingNow = false, dirty = false;
  Timer? cameraGuard;
  bool safetyPending = false;
  bool get terminal => [
    if (!_chat55) 'UNVERIFIED_IMAGE',
    'RETAKE',
    'EMERGENCY',
    'URGENT',
    'CLARIFY_SAFETY',
  ].contains(phase);
  bool get safeToShare => ![
    'EMERGENCY',
    'URGENT',
    'CLARIFY_SAFETY',
    'RETAKE',
    'CHECK_MATCH',
  ].contains(phase);
  bool get available => !working && !picking && !bookingNow;
  bool get canSharePhoto =>
      image != null && rev > 0 && safeToShare && !['3', '4'].contains(sample);
  @override
  void initState() {
    super.initState();
    photos.orphaned().then((lost) {
      if (alive && lost && !picking) {
        setState(
          () => notice =
              'Phiên chọn ảnh bị gián đoạn. Vui lòng chọn lại để bảo vệ riêng tư.',
        );
      }
    });
  }

  Future<void> clearRemote(String id) async {
    try {
      await ApiService.auth.api.json(
        'POST',
        '/ai/skin-chat/turn',
        body: {'chat': id, 'key': _id(), 'revision': '0', 'action': 'CLEAR'},
      );
    } catch (_) {
      /* server also expires unused previews */
    }
  }

  // Bỏ liên kết kết quả cũ khi đổi ảnh và giữ lời nhắn theo lựa chọn của người dùng.
  void reset({Uint8List? next, String reference = '', bool keepText = true}) {
    if (rev > 0 || working) unawaited(clearRemote(chat));
    gen++;
    chat = _id();
    rev = 0;
    image = next;
    sample = reference;
    working = dirty = false;
    result = null;
    phase = notice = '';
    story = {};
    retryKey = retryAction = null;
    lines.clear();
    booking.photo = null;
    booking.skinChatId = null;
    booking.skinChatRevision = null;
    booking.skin.result = null;
    booking.skin.share = false;
    booking.summaryResult = null;
    booking.intakeSource = null;
    if (!keepText) text.clear();
  }

  @override
  void dispose() {
    if ((working || rev > 0) && ApiService.auth.navigationEpoch == epoch) {
      unawaited(clearRemote(chat));
    }
    gen++;
    cameraGuard?.cancel();
    text.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void latest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) {
        scroll.jumpTo(scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> menu() async {
    if (picking || bookingNow) return;
    if (widget.directGalleryOnWeb) {
      await pick(ImageSource.gallery);
      return;
    }
    final selection = await showModalBottomSheet<ImageSource>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final source in ImageSource.values)
                ListTile(
                  leading: Icon(
                    source == ImageSource.camera
                        ? Icons.photo_camera_outlined
                        : Icons.photo_library_outlined,
                  ),
                  title: Text(
                    source == ImageSource.camera
                        ? 'Chụp ảnh'
                        : 'Chọn từ thư viện',
                  ),
                  onTap: () => Navigator.pop(ctx, source),
                ),
            ],
          ),
        ),
      ),
    );
    if (alive && selection != null) await pick(selection);
  }

  // Chỉ thay ảnh trong nháp sau khi người dùng đồng ý ở màn xem trước.
  Future<void> pick(ImageSource source, {String ref = ''}) async {
    if (!alive || picking || bookingNow || (cameraGuard?.isActive ?? false)) {
      return;
    }
    cameraGuard = Timer(const Duration(milliseconds: 300), () {});
    focus.unfocus();
    setState(() {
      picking = true;
      notice = '';
    });
    final turn = gen;
    try {
      while (alive && gen == turn) {
        final value = ref.isEmpty
            ? await photos.choose(source)
            : (await ApiService.auth.api.request(
                'GET',
                '/ai/skin-chat/samples/$ref',
              )).bodyBytes;
        if (!mounted || !alive || gen != turn || value == null) return;
        final choice = await Navigator.push<String>(
          context,
          MaterialPageRoute(
            builder: (_) => _Preview(value, ref, source == ImageSource.camera),
          ),
        );
        if (!alive || gen != turn) return;
        if (choice == 'again') continue;
        if (choice == 'use') {
          setState(() => reset(next: value, reference: ref));
          latest();
        }
        return;
      }
    } catch (e) {
      if (!alive || turn != gen) return;
      final denied =
          e is PlatformException &&
          (e.code.contains('denied') || e.code.contains('restricted'));
      setState(
        () => notice = e is FormatException
            ? e.message
            : ref.isNotEmpty
            ? 'Không tải được ảnh nghiên cứu. Hãy thử lại.'
            : denied
            ? 'Chưa có quyền camera. Bạn có thể cấp quyền trong Cài đặt hoặc chọn từ thư viện.'
            : 'Không mở được ảnh hoặc camera. Hãy thử lại hoặc chọn từ thư viện.',
      );
    } finally {
      if (alive) setState(() => picking = false);
    }
  }

  // Tách danh mục nghiên cứu có ghi công khỏi nhánh ảnh cá nhân.
  Future<void> samples() async {
    if (!available) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(18),
          children: [
            const Text(
              'Thử riêng trên ảnh nghiên cứu',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 19),
            ),
            const Text(
              'Ảnh công khai được tuyển thủ công. Hãy dùng lời kể giả lập. V3 chỉ so hai nhóm, có thể nhầm.',
            ),
            for (int i = 0; i < 4; i++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(child: Text('${i + 1}')),
                title: Text('Ảnh tham chiếu ${i + 1}'),
                subtitle: Text(_credit[i]),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(ctx, '${i + 1}'),
              ),
          ],
        ),
      ),
    );
    if (alive && selected != null) {
      await pick(ImageSource.gallery, ref: selected);
    }
  }

  // Gửi mã hội thoại và phiên bản để máy chủ phân biệt lượt mới với lần gửi lại.
  Future<Map> invoke(String action, String raw, String key) async {
    final fields = {
      'action': action,
      'text': raw,
      'chat': chat,
      'key': key,
      'revision': '$rev',
      if (action == 'REFERENCE') 'sample': sample,
    };
    return await ApiService.auth.api.json(
          'POST',
          '/ai/skin-chat/turn',
          body: fields,
          fileBytes: action == 'PHOTO' ? image : null,
          fileField: 'image',
        )
        as Map;
  }

  void changed(String value) {
    if (!alive) return;
    retryKey = retryAction = null;
    if (result != null && !dirty) {
      dirty = true;
      result = null;
      unawaited(send('EDIT'));
    }
    if (notice.isNotEmpty ||
        (_chat55 && transcript.isNotEmpty) ||
        phase == 'OFFER' ||
        phase == 'ASK_ONE' ||
        phase == 'CLARIFY') {
      setState(() => notice = '');
    }
    if (working && value.trim().isNotEmpty) setState(() {});
  }

  Future<void> safetyWhileBusy() async {
    if (safetyPending || !working || text.text.trim().isEmpty) return;
    final current = chat;
    safetyPending = true;
    try {
      final res = await invoke('SAFETY', text.text.trim(), _id());
      if (!alive || current != chat || res['state'] == 'PHOTO_REQUIRED') return;
      setState(() {
        gen++;
        working = false;
        result = null;
        phase = res['state'] as String;
        lines.add((mine: false, text: res['message'] as String, image: null));
      });
      latest();
    } catch (_) {
      if (alive) {
        setState(
          () => notice =
              'Nếu khó thở, khó nuốt hoặc sưng mắt, môi, hãy tìm cấp cứu ngay. Đừng chờ trợ lý.',
        );
      }
    } finally {
      safetyPending = false;
    }
  }

  String get transcript =>
      (story['narrative'] as List? ?? const []).whereType<String>().join('\n');

  Future<void> revise() async {
    if (!available || !alive || text.text.trim().isNotEmpty) return;
    final current = chat;
    var edited = transcript;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Sửa lời kể'),
        content: TextFormField(
          initialValue: transcript,
          minLines: 3,
          maxLines: 7,
          maxLength: 1200,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Kể lại đầy đủ điều bạn muốn gửi',
          ),
          onChanged: (v) => edited = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cập nhật'),
          ),
        ],
      ),
    );
    if (accepted != true ||
        !alive ||
        current != chat ||
        edited.trim().isEmpty ||
        edited.trim() == transcript) {
      return;
    }
    text.text = edited;
    result = null;
    await send('REPLACE');
  }

  // Xử lý từng lượt và chỉ cập nhật hội thoại nếu phản hồi vẫn còn phù hợp.
  Future<void> send([String? requested]) async {
    if (!alive || picking || bookingNow) return;
    final typing = text.text.trim();
    final action =
        requested ??
        (image == null || terminal
            ? 'SAFETY'
            : rev == 0
            ? (sample.isEmpty ? 'PHOTO' : 'REFERENCE')
            : 'MESSAGE');
    final raw = action == 'EDIT' ? '' : typing;
    // A composing value belongs to the IME until committed. Never edit it
    // or send an unfinished word on a regular tap.
    if (requested == null &&
        text.value.composing.isValid &&
        !text.value.composing.isCollapsed) {
      focus.unfocus();
      setState(() => notice = 'Hãy kiểm tra từ đang gõ rồi nhấn gửi lại.');
      return;
    }
    if (raw.length > 1200) {
      setState(() => notice = 'Hãy gửi từng đoạn tối đa 1.200 ký tự.');
      return;
    }
    if (action == 'SAFETY' && raw.isEmpty && image == null) {
      setState(
        () => notice = 'Hãy chụp ảnh hoặc chọn từ thư viện trước khi gửi.',
      );
      return;
    }
    if ((action == 'MESSAGE' || action == 'SAFETY') && raw.isEmpty) return;
    if (working && (action != 'SAFETY' || raw.isEmpty)) return;
    final turn = ++gen;
    final key = retryAction == action && retryKey != null ? retryKey! : _id();
    final initial = rev == 0;
    setState(() {
      working = true;
      notice = '';
    });
    try {
      final reply = await invoke(action, raw, key);
      if (!alive || turn != gen) return;
      final state = reply['state'] as String;
      if (_chat55 && reply['app_activation_allowed'] == true) {
        throw const FormatException();
      }
      final parsed = SkinResult.parse(reply['result'], preview: true);
      if (reply['result'] != null && parsed == null) {
        throw const FormatException();
      }
      final outdated = _chat55 && parsed != null && typing != text.text.trim();
      if (outdated) {
        setState(() {
          rev = reply['revision'] as int;
          story = reply['story'] as Map;
          result = null;
          working = false;
          retryKey = retryAction = null;
        });
        await send('EDIT');
        return;
      }
      setState(() {
        retryKey = retryAction = null;
        if (state == 'PHOTO_REQUIRED') {
          notice = terminal
              ? 'Hãy đổi ảnh để bắt đầu lượt khác.'
              : reply['message'];
          return;
        }
        if (action != 'EDIT') {
          if (raw.isNotEmpty ||
              initial ||
              action == 'SKIP' ||
              action == 'DESCRIBE') {
            final label = action == 'SKIP'
                ? (_chat55 && sample.isEmpty
                      ? 'Bỏ qua mô tả'
                      : 'Xem ngay từ ảnh')
                : action == 'DESCRIBE'
                ? 'Mô tả thêm'
                : raw;
            lines.add((text: label, mine: true, image: initial ? image : null));
          }
          lines.add((
            text: reply['message'] as String,
            mine: false,
            image: null,
          ));
          if (text.text.trim() == raw &&
              action != 'SKIP' &&
              action != 'DESCRIBE') {
            text.clear();
          }
        }
        story = reply['story'] as Map;
        rev = reply['revision'] as int;
        result = parsed;
        dirty = false;
        if (action != 'EDIT') phase = state;
        if (action == 'EDIT') phase = 'ASK_ONE';
      });
      latest();
    } catch (e) {
      if (!alive || turn != gen) return;
      setState(() {
        final status = e is ApiFailure ? e.status : null;
        retryKey = key;
        retryAction = action;
        result = null;
        notice = switch (status) {
          409 => 'Lượt chat đã thay đổi. Hãy chọn lại ảnh để bắt đầu lượt mới.',
          400 ||
          413 ||
          415 ||
          422 => 'Không xử lý được ảnh hoặc nội dung. Hãy kiểm tra và thử lại.',
          429 => 'Đang có nhiều lượt thử. Vui lòng chờ một chút.',
          _ =>
            'Chưa kết nối được trợ lý. Nháp vẫn còn, bạn có thể đặt lịch thường. Nếu khó thở, khó nuốt hoặc sưng mắt, môi, hãy tìm cấp cứu ngay.',
        };
      });
    } finally {
      if (alive && gen == turn) setState(() => working = false);
    }
  }

  Future<void> leaveChat() async {
    if (!alive || bookingNow || picking) return;
    if (focus.hasFocus) {
      focus.unfocus();
      return;
    }
    if (image != null || text.text.trim().isNotEmpty || lines.isNotEmpty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: const Text('Rời cuộc trò chuyện?'),
          content: const Text(
            'Nếu rời, ảnh và lời kể đang soạn trong chat sẽ mất.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Rời và bỏ nháp'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Tiếp tục chat'),
            ),
          ],
        ),
      );
      if (!alive || discard != true) return;
    }
    widget.onBack();
  }

  // Chỉ đưa các mục người bệnh chọn chia sẻ sang bước xem lại lịch.
  Future<void> book() async {
    if (!alive || !available) return;
    focus.unfocus();
    final parts = <String>{
      for (final k in ['original', 'signs', 'course', 'notes', 'correction'])
        if (story[k] != null) story[k] as String,
    };
    final reviewed = _chat55 && story.containsKey('narrative')
        ? reviewSkinStory(story)
        : SymptomSummary(
            symptoms: parts.join('\n'),
            onset: story['since'] as String?,
            progression: story['course'] as String?,
          );
    final symptoms = reviewed.symptoms;
    final progression = reviewed.progression;
    final safeForReview =
        !_chat55 ||
        (rev > 0 &&
            phase != 'CLARIFY' &&
            phase != 'CHECK_MATCH' &&
            notice.isEmpty);

    final canSummarize =
        safeToShare &&
        safeForReview &&
        symptoms.isNotEmpty &&
        symptoms.length <= 2000 &&
        text.text.trim().isEmpty;
    bool photo = false, share = false, summary = false;
    SymptomSummaryResult? preview;
    final loaded = _chat55 && (!safeForReview || text.text.trim().isNotEmpty)
        ? null
        : result;
    final accepted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (context, update) {
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Xem lại trước khi đặt lịch',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: _ink,
                    ),
                  ),
                  const Text(
                    'Chỉ mục bạn đánh dấu mới được gửi cho bác sĩ khi bạn xác nhận lịch. Có thể bỏ qua tất cả.',
                  ),
                  if (!canSharePhoto && !canSummarize && sample.isEmpty)
                    const Text(
                      'Bạn có thể đặt lịch thường. Ảnh và lời kể trong chat chưa được đính kèm.',
                    ),
                  if (sample.isNotEmpty)
                    const Text(
                      'Ảnh mẫu chỉ dùng trong lịch mô phỏng. Ảnh 3 và 4 chỉ xem tại đây.',
                      style: TextStyle(color: Color(0xff875010)),
                    ),
                  if (canSharePhoto)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: Image.memory(
                        image!,
                        width: 52,
                        fit: BoxFit.contain,
                      ),
                      title: Text(
                        sample.isEmpty
                            ? 'Ảnh đã gửi trong chat'
                            : 'Ảnh mẫu nghiên cứu',
                      ),
                      value: photo,
                      onChanged: (v) => update(() {
                        photo = v!;
                        if (!photo) share = false;
                      }),
                    ),
                  if (canSummarize)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Tóm tắt lời kể · Mô phỏng nội bộ'),
                      subtitle: Text(
                        [
                          symptoms,
                          if (story['since'] != null)
                            'Bắt đầu · ${story["since"]}',
                          if (progression != null) 'Diễn biến · $progression',
                        ].join('\n'),
                      ),
                      value: summary,
                      onChanged: (v) => update(() => summary = v!),
                    ),
                  if (loaded != null && canSharePhoto) ...[
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Nhận xét nghiên cứu V3'),
                      subtitle: Text(
                        photo ? 'Chỉ dựa trên ảnh' : 'Cần chọn gửi ảnh trước',
                      ),
                      value: share,
                      onChanged: !photo
                          ? null
                          : (v) => update(() => share = v!),
                    ),
                    ExpansionTile(
                      title: const Text('Xem điểm sẽ gửi'),
                      children: [SkinReview(loaded)],
                    ),
                  ],
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Tiếp tục đặt lịch'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Quay lại chat'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (accepted != true || !alive) return;
    setState(() => bookingNow = true);
    try {
      final source = summary ? reviewed : null;
      if (source != null) {
        try {
          preview = SymptomSummaryResult.fromJson(
            await AiApi().post('symptom-summary/preview', source.toJson())
                as Map,
          );
        } catch (_) {
          if (alive) {
            setState(
              () => notice =
                  'Chưa tạo được tóm tắt. Bạn có thể thử lại hoặc bỏ chọn phần này để đặt khám.',
            );
          }
          return;
        }
      }
      if (!alive) return;
      // Returning from the form must never silently keep a previous selection.
      booking.photo = photo ? image : null;
      booking.skinChatId = _chat55 && share ? chat : null;
      booking.skinChatRevision = _chat55 && share ? rev : null;
      booking.skin.result = share ? loaded : null;
      booking.skin.share = share;
      booking.summaryResult = preview;
      booking.intakeSource = source;
      String? specialty;
      try {
        for (final doctor in await ApiService.getClinicDoctors()) {
          if (doctor.displaySpecialty.trim().toLowerCase() == 'da liễu') {
            specialty = doctor.displaySpecialty.trim();
            break;
          }
        }
      } catch (_) {}
      if (!mounted || !alive) return;
      final saved = await openBookingForm(
        context,
        chatDraft: booking,
        preferredSpecialty: specialty,
        picker: widget.picker,
      );
      if (alive && saved) {
        setState(() {
          reset(keepText: false);
          booking = BookingChatDraft();
        });
        widget.onBack();
      }
    } finally {
      if (alive) setState(() => bookingNow = false);
    }
  }

  Widget bubble(
    String message, {
    bool mine = false,
    Uint8List? bytes,
    Widget? extra,
  }) {
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: EdgeInsets.only(
          left: mine ? 32 : 0,
          right: mine ? 0 : 10,
          bottom: 10,
        ),
        decoration: BoxDecoration(
          color: mine ? _teal : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(mine ? 18 : 4),
            bottomRight: Radius.circular(mine ? 4 : 18),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (bytes != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(
                  bytes,
                  height: 125,
                  fit: BoxFit.contain,
                  cacheHeight: 300,
                ),
              ),
            if (message.isNotEmpty)
              Text(
                message,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.36,
                  color: mine ? Colors.white : _ink,
                ),
              ),
            ?extra,
          ],
        ),
      ),
    );
  }

  Widget compose() {
    final compact = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Material(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (working || bookingNow || picking)
              const LinearProgressIndicator(semanticsLabel: 'Đang xử lý'),
            if (image != null)
              Row(
                children: [
                  const SizedBox(width: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      image!,
                      width: 44,
                      height: 44,
                      fit: BoxFit.contain,
                      cacheWidth: 140,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      sample.isNotEmpty
                          ? 'Mẫu $sample · nghiên cứu'
                          : rev == 0
                          ? 'Ảnh nháp'
                          : 'Ảnh trong chat',
                      style: const TextStyle(fontSize: 13, color: _ink),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Thay ảnh',
                    icon: const Icon(Icons.swap_horiz),
                    onPressed: picking || bookingNow ? null : menu,
                  ),
                  IconButton(
                    tooltip: 'Gỡ ảnh',
                    icon: const Icon(Icons.close),
                    onPressed: picking || bookingNow
                        ? null
                        : () => setState(() => reset()),
                  ),
                ],
              ),
            if (notice.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: compact ? 72 : 124),
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            notice,
                            style: const TextStyle(
                              color: Color(0xff81420d),
                              fontSize: 13,
                            ),
                          ),
                        ),
                        if (retryAction != null)
                          TextButton(
                            onPressed: available
                                ? () => send(retryAction)
                                : null,
                            child: const Text('Thử lại'),
                          )
                        else if (notice.contains('thư viện'))
                          TextButton(
                            onPressed: available
                                ? () => pick(ImageSource.gallery)
                                : null,
                            child: const Text('Thư viện'),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Thêm ảnh',
                  onPressed: picking || bookingNow ? null : menu,
                  icon: const Icon(Icons.add_circle_outline, color: _teal),
                ),
                IconButton(
                  tooltip: 'Chụp ảnh',
                  onPressed: picking || bookingNow
                      ? null
                      : () => pick(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined, color: _teal),
                ),
                Expanded(
                  child: TextField(
                    controller: text,
                    focusNode: focus,
                    onChanged: changed,
                    minLines: 1,
                    maxLines: compact ? 2 : 4,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    decoration: InputDecoration(
                      hintText: 'Nhắn tin…',
                      isDense: true,
                      filled: true,
                      fillColor: _mist,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(21),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                IconButton.filled(
                  tooltip: 'Gửi',
                  onPressed: available
                      ? () => send()
                      : working && text.text.trim().isNotEmpty
                      ? safetyWhileBusy
                      : null,
                  icon: const Icon(Icons.arrow_upward_rounded),
                  style: IconButton.styleFrom(
                    backgroundColor: _teal,
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!alive) return const SizedBox.shrink();
    final loaded = result;
    final offer = phase == 'OFFER';
    final describing = ['ASK_ONE', 'CLARIFY'].contains(phase);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) leaveChat();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        backgroundColor: _mist,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          foregroundColor: _ink,
          leading: BackButton(onPressed: leaveChat),
          titleSpacing: 0,
          title: const FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              'Bệnh da liễu',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 19),
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: available ? book : null,
              icon: const Icon(Icons.calendar_month_outlined, size: 18),
              label: const Text('Đặt lịch'),
              style: TextButton.styleFrom(foregroundColor: _teal),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    const Row(
                      children: [
                        CircleAvatar(
                          radius: 14,
                          backgroundColor: _teal,
                          child: Icon(
                            Icons.spa_outlined,
                            size: 18,
                            color: Colors.white,
                          ),
                        ),
                        SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'MedAI  ·  Nghiên cứu',
                            style: TextStyle(
                              color: _teal,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    bubble(
                      'Bạn chụp ảnh hoặc chọn từ thư viện nhé. Nếu muốn, bạn có thể kể thêm điều làm mình khó chịu.',
                      extra: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 8),
                          const Text(
                            'Ảnh của bạn chỉ được kiểm tra độ sáng và độ rõ. Bạn tự chọn nội dung gửi cho bác sĩ khi đặt lịch.',
                            style: TextStyle(
                              color: Color(0xff405967),
                              fontSize: 13,
                            ),
                          ),
                          if (image == null)
                            Wrap(
                              spacing: 6,
                              children: [
                                TextButton.icon(
                                  onPressed: available
                                      ? () => pick(ImageSource.gallery)
                                      : null,
                                  icon: const Icon(
                                    Icons.collections_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Chọn từ thư viện'),
                                ),
                                TextButton(
                                  onPressed: available ? samples : null,
                                  child: const Text('Thử trên ảnh nghiên cứu'),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    if (sample.isNotEmpty)
                      Text(
                        'Mẫu $sample · ${_credit[int.parse(sample) - 1]}\nẢnh đã tuyển thủ công, chỉ dùng mô phỏng.\n',
                        style: const TextStyle(color: _teal, fontSize: 13),
                      ),
                    for (final item in lines)
                      bubble(item.text, mine: item.mine, bytes: item.image),
                    if (working)
                      const Text(
                        'Đang kiểm tra…',
                        style: TextStyle(color: _teal),
                      ),
                    if (offer || describing)
                      Wrap(
                        spacing: 8,
                        children: [
                          if (offer)
                            OutlinedButton(
                              onPressed: available && text.text.trim().isEmpty
                                  ? () => send('DESCRIBE')
                                  : null,
                              child: const Text('Mô tả thêm'),
                            ),
                          FilledButton(
                            onPressed: available && text.text.trim().isEmpty
                                ? () => send('SKIP')
                                : null,
                            style: FilledButton.styleFrom(
                              backgroundColor: _teal,
                            ),
                            child: Text(
                              _chat55 && sample.isEmpty
                                  ? 'Bỏ qua mô tả'
                                  : 'Xem ngay từ ảnh',
                            ),
                          ),
                        ],
                      ),
                    if (_chat55 && phase == 'URGENT' && transcript.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'Lời bạn kể được giữ trong chat. Chưa gửi cho bác sĩ.',
                        ),
                      ),
                    if (_chat55 && transcript.isNotEmpty && safeToShare)
                      Card(
                        color: Colors.white,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Lời bạn kể',
                                style: TextStyle(
                                  color: _ink,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(transcript),
                              if (story['itchStatus'] != null)
                                Text(
                                  'Cảm giác ngứa · ${story['itchStatus']}',
                                  style: const TextStyle(color: _teal),
                                ),
                              const Text(
                                'Kiểm tra lại trước khi chọn gửi cho bác sĩ.',
                              ),
                              TextButton.icon(
                                onPressed: available && text.text.trim().isEmpty
                                    ? revise
                                    : null,
                                icon: const Icon(Icons.edit_outlined),
                                label: const Text('Sửa lời kể'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (!_chat55 && story.isNotEmpty && phase != 'CHECK_MATCH')
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: const Text('Lời bạn kể'),
                        children: [
                          for (final item in {
                            'where': 'Vùng',
                            'since': 'Bắt đầu',
                            'signs': 'Dấu hiệu',
                            'course': 'Diễn biến',
                            'notes': 'Bổ sung',
                            'correction': 'Đính chính gần nhất',
                          }.entries)
                            if (story[item.key] != null)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(item.value),
                                subtitle: Text(story[item.key] as String),
                              ),
                        ],
                      ),
                    if (loaded != null)
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: const Text('Chi tiết kỹ thuật · Chỉ ảnh'),
                        children: [
                          const Text(
                            'Điểm so sánh giữa 2 lớp, không phải xác suất mắc bệnh',
                          ),
                          SkinReview(loaded),
                        ],
                      ),
                    if (terminal)
                      TextButton.icon(
                        onPressed: available ? menu : null,
                        icon: const Icon(Icons.add_a_photo_outlined),
                        label: const Text('Chọn ảnh khác'),
                      ),
                  ],
                ),
              ),
              compose(),
            ],
          ),
        ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview(this.image, this.sample, this.camera);
  final Uint8List image;
  final String sample;
  final bool camera;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xff102329),
    appBar: AppBar(
      title: const Text('Xem trước ảnh'),
      backgroundColor: Colors.transparent,
      foregroundColor: Colors.white,
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: InteractiveViewer(
                child: Image.memory(image, fit: BoxFit.contain),
              ),
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  if (sample.isNotEmpty)
                    ExpansionTile(
                      textColor: Colors.white,
                      collapsedTextColor: Colors.white,
                      iconColor: Colors.white,
                      collapsedIconColor: Colors.white,
                      title: Text(_credit[int.parse(sample) - 1]),
                      children: [
                        SelectableText(
                          'Ảnh đã nén · https://commons.wikimedia.org/wiki/File:${_sources[int.parse(sample) - 1]}\n${sample == "3"
                              ? "https://creativecommons.org/licenses/by/3.0/"
                              : sample == "4"
                              ? "https://creativecommons.org/licenses/by-sa/3.0/"
                              : ""}',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  const Text(
                    'Dùng ảnh chỉ thêm vào nháp. Bạn vẫn có thể thay hoặc gỡ trước khi gửi.',
                    style: TextStyle(color: Colors.white),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text(
                          'Hủy',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                      if (camera)
                        TextButton(
                          onPressed: () => Navigator.pop(context, 'again'),
                          child: const Text(
                            'Chụp lại',
                            style: TextStyle(color: Colors.white),
                          ),
                        ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, 'use'),
                        style: FilledButton.styleFrom(backgroundColor: _teal),
                        child: const Text('Dùng ảnh'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
