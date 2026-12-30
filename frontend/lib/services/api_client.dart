import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'api_config.dart';

enum ApiFailureKind {
  credentials,
  unauthorized,
  forbidden,
  notFound,
  validation,
  retired,
  network,
  server,
  protocol,
  storage,
}

class ApiFailure implements Exception {
  final ApiFailureKind kind;
  final String message;
  final int? status;
  final String? code;
  const ApiFailure(this.kind, this.message, [this.status, this.code]);
  @override
  String toString() => message;
}

class ProfileApiFailure extends ApiFailure {
  final List<String> fields;
  ProfileApiFailure(this.fields, {bool incomplete = false})
    : super(
        ApiFailureKind.validation,
        incomplete
            ? 'Vui lòng bổ sung hồ sơ trước khi đặt lịch.'
            : 'Hồ sơ có thông tin chưa hợp lệ.',
        400,
      );
}

class DoctorArchiveFailure extends ApiFailure {
  final List<int> appointmentIds;
  DoctorArchiveFailure(this.appointmentIds)
    : super(ApiFailureKind.validation, 'Bác sĩ còn lịch cần xử lý.', 409);
}

class ApiClient {
  final http.Client client;
  final Uri Function(String, [Map<String, String>?]) endpoint;
  final Duration timeout;
  String? Function()? token;
  Future<void> Function(String)? onUnauthorized;
  ApiClient({
    http.Client? client,
    Uri Function(String, [Map<String, String>?])? endpoint,
    this.timeout = ApiConfig.timeout,
  }) : client = client ?? http.Client(),
       endpoint = endpoint ?? ApiConfig.endpoint;

  // Gom xác thực và xử lý lỗi HTTP để một phiên hết hạn được phát hiện ở mọi màn.
  Future<http.Response> request(
    String method,
    String path, {
    Object? body,
    bool authorized = true,
    Map<String, String>? query,
    List<int>? fileBytes,
    String fileField = 'avatar',
    Duration? requestTimeout,
  }) async {
    final accessToken = authorized ? token?.call() : null;
    if (authorized && accessToken == null)
      throw const ApiFailure(
        ApiFailureKind.unauthorized,
        'Phiên đã hết hạn. Vui lòng đăng nhập lại.',
        401,
      );
    final http.BaseRequest request;
    if (fileBytes != null) {
      request = http.MultipartRequest(method, endpoint(path, query))
        ..fields.addAll(body == null ? const <String, String>{} : body as Map<String, String>)
        ..files.add(
          http.MultipartFile.fromBytes(
            fileField,
            fileBytes,
            filename: fileField,
          ),
        );
    } else {
      request = http.Request(method, endpoint(path, query));
    }
    request.followRedirects =
        false; // Never forward credentials to another URL.
    request.headers['Accept'] = 'application/json, application/pdf';
    if (accessToken != null)
      request.headers['Authorization'] = 'Bearer $accessToken';
    if (body != null && fileBytes == null) {
      request.headers['Content-Type'] = 'application/json; charset=UTF-8';
      (request as http.Request).body = jsonEncode(body);
    }
    late http.Response response;
    try {
      response = await (() async => http.Response.fromStream(
        await client.send(request),
      ))().timeout(requestTimeout ?? timeout);
    } on TimeoutException {
      throw const ApiFailure(
        ApiFailureKind.network,
        'Kết nối quá thời gian. Vui lòng thử lại.',
      );
    } on http.ClientException {
      throw const ApiFailure(
        ApiFailureKind.network,
        'Không thể kết nối máy chủ. Kiểm tra mạng rồi thử lại.',
      );
    }
    if (response.statusCode >= 200 && response.statusCode < 300)
      return response;
    if (response.statusCode == 401 && authorized)
      await onUnauthorized?.call(accessToken!);
    if ([400, 404, 409, 413, 415, 429, 503].contains(response.statusCode)) {
      const messages = {
        'AI_EMPTY': 'Hãy nhập mô tả trước khi gửi.',
        'AI_NOT_SUCCESSFUL':
            'Bản đánh giá chưa có kết quả thành công; chưa thể đính kèm hoặc xuất PDF.',
        'AI_REQUEST_REUSED':
            'Nội dung thử lại đã thay đổi. Hãy gửi thành đánh giá mới.',
        'AI_BUSY': 'Đang xử lý yêu cầu khác. Vui lòng chờ rồi thử lại.',
        'SKIN_RESULT_INVALID': 'Kết quả AI ảnh không còn hiệu lực.',
        'AI_SUMMARY_STALE':
            'Bản tóm tắt đã hết hiệu lực. Hãy quay lại để tạo bản mới hoặc bỏ chọn gửi.',
        'AI_IMAGE_FORMAT': 'Chỉ hỗ trợ ảnh JPEG, PNG hoặc WebP.',
        'AI_IMAGE_INVALID': 'Không đọc được ảnh. Hãy chọn một ảnh hợp lệ.',
        'AI_IMAGE_TOO_LARGE': 'Ảnh AI tối đa 5 MB.',
        'SHIFT_WINDOW':
            'Chỉ chọn trong 7 ngày lịch gồm hôm nay theo giờ Việt Nam.',
        'CLINIC_CLOSED': 'Phòng khám đóng cửa thứ Bảy và Chủ nhật.',
        'CLINIC_HOURS': 'Chọn giờ khám 08:00–11:45 hoặc 13:00–16:45.',
        'SHIFT_CAPACITY': 'Ngày này đã đủ 3 bác sĩ khác nhau.',
        'SHIFT_HAS_BOOKINGS': 'Ca còn lịch giữ chỗ; không thể sửa hoặc hủy.',
        'SHIFT_STARTED': 'Không đăng ký thêm buổi đã bắt đầu.',
        'INVALID_PERIOD': 'Chọn sáng, chiều hoặc cả ngày.',
        'AVATAR_INVALID':
            'Không đọc được ảnh. Hãy chọn ảnh JPEG, PNG hoặc WebP hợp lệ.',
        'AVATAR_FORMAT': 'Chỉ hỗ trợ ảnh JPEG, PNG hoặc WebP.',
        'AVATAR_TOO_LARGE': 'Ảnh tối đa 2 MB. Hãy chọn ảnh nhỏ hơn.',
        'AVATAR_BUSY': 'Máy chủ đang xử lý ảnh. Vui lòng thử lại sau.',
        'AVATAR_UNAVAILABLE':
            'Chưa thể lưu ảnh. Ảnh cũ vẫn được giữ; vui lòng thử lại.',
        'INVALID_APPOINTMENT_TIME':
            'Ngày giờ không hợp lệ. Chọn giờ Việt Nam trong khung khám, mỗi 15 phút.',
        'PAST_APPOINTMENT': 'Giờ khám phải ở trong tương lai.',
        'OUTSIDE_SCHEDULE': 'Bác sĩ không có ca phù hợp cho lượt khám này.',
        'APPOINTMENT_CONFLICT':
            'Bác sĩ hoặc bạn đã có lịch trùng. Vui lòng chọn lại.',
        'APPOINTMENT_NOT_EDITABLE':
            'Không thể tự đổi hoặc hủy lịch này. Vui lòng liên hệ phòng khám.',
        'DOCTOR_NOT_FOUND': 'Không tìm thấy bác sĩ phù hợp.',
        'ADMIN_SCHEMA_PENDING': 'Chức năng này đang chờ migration Admin.',
        'INVALID_FOLLOWUP':
            'Khoảng ngày tái khám không hợp lệ hoặc thiếu lời dặn.',
        'FOLLOWUP_EXISTS':
            'Lượt này đã có đề nghị. Hãy mở đề nghị hiện có để sửa.',
        'FOLLOWUP_ACTIVE':
            'Đề nghị đã có lịch tái khám đang hoạt động. Hãy mở lịch đó.',
        'FOLLOWUP_LINK_IMMUTABLE':
            'Không thể đổi liên kết tái khám của lịch đã tạo.',
        'FOLLOWUP_DOCTOR_INACTIVE':
            'Bác sĩ chưa hoạt động. Hãy chủ động chọn bác sĩ khác.',
        'FOLLOWUP_REQUEST_REUSED':
            'Lần gửi trước đã có kết quả. Tải lại đề nghị và mở lịch đã tạo.',
        'STALE_APPOINTMENT':
            'Lịch hoặc bản nháp vừa thay đổi. Tải lại trạng thái rồi kiểm tra trước khi thao tác; nội dung đang nhập được giữ.',
        'RETRYABLE_TRANSACTION':
            'Có thao tác đồng thời. Tải lại trạng thái và kiểm tra trước khi thử lại; nội dung đang nhập được giữ.',
        'VISIT_NOT_READY':
            'Chưa đủ điều kiện hoặc đã quá giờ. Tải lại trạng thái để kiểm tra.',
        'INVALID_VISIT_STATE': 'Trạng thái lịch không cho phép thao tác này.',
        'REJECTION_REASON_REQUIRED': 'Vui lòng ghi lý do từ chối.',
        'CANCEL_REASON_REQUIRED': 'Vui lòng ghi lý do hủy lịch.',
        'INCOMPLETE_ENCOUNTER':
            'Nhập đủ ghi nhận thăm khám, kết luận và hướng xử trí/lời dặn.',
        'ENCOUNTER_LOCKED':
            'Lượt khám đã bắt đầu hoặc kết quả đã hoàn tất; nội dung này đang khóa.',
      };
      try {
        final data = jsonDecode(response.body);
        if (response.statusCode == 409 &&
            data is Map &&
            data['code'] == 'DOCTOR_HAS_UPCOMING_APPOINTMENTS') {
          final rows = data['appointments'];
          throw DoctorArchiveFailure(
            rows is List
                ? rows
                      .whereType<Map>()
                      .map((row) => row['id'])
                      .whereType<int>()
                      .toList()
                : [],
          );
        }
        if (data is Map &&
            ['PROFILE_INCOMPLETE', 'PROFILE_INVALID'].contains(data['code'])) {
          const allowed = [
            'name',
            'birthDate',
            'gender',
            'phone',
            'address',
            'cccd',
            'hasBhyt',
            'bhyt',
            'email',
            'avatar',
          ];
          final fields = (data['fields'] is List ? data['fields'] as List : [])
              .whereType<Map>()
              .map((f) => f['field'])
              .whereType<String>()
              .where(allowed.contains)
              .toList();
          throw ProfileApiFailure(
            fields,
            incomplete: data['code'] == 'PROFILE_INCOMPLETE',
          );
        }
        final message = data is Map ? messages[data['code']] : null;
        if (message != null)
          throw ApiFailure(
            ApiFailureKind.validation,
            message,
            response.statusCode,
            data['code'] as String,
          );
      } on FormatException {
        /* Untrusted body falls through to static messages. */
      }
    }
    throw switch (response.statusCode) {
      401 => ApiFailure(
        authorized ? ApiFailureKind.unauthorized : ApiFailureKind.credentials,
        authorized
            ? 'Phiên đã hết hạn. Vui lòng đăng nhập lại.'
            : 'Thông tin đăng nhập không đúng.',
        401,
      ),
      403 => const ApiFailure(
        ApiFailureKind.forbidden,
        'Bạn không có quyền thực hiện thao tác này.',
        403,
      ),
      404 => const ApiFailure(
        ApiFailureKind.notFound,
        'Không tìm thấy dữ liệu hoặc bạn không có quyền truy cập.',
        404,
      ),
      400 => const ApiFailure(
        ApiFailureKind.validation,
        'Dữ liệu không hợp lệ. Vui lòng kiểm tra lại.',
        400,
      ),
      413 => const ApiFailure(
        ApiFailureKind.validation,
        'Ảnh tối đa 2 MB. Hãy chọn ảnh nhỏ hơn.',
        413,
      ),
      415 => const ApiFailure(
        ApiFailureKind.validation,
        'Chỉ hỗ trợ ảnh JPEG, PNG hoặc WebP.',
        415,
      ),
      409 => const ApiFailure(
        ApiFailureKind.validation,
        'Định danh hoặc hồ sơ đã được sử dụng.',
        409,
      ),
      410 => const ApiFailure(
        ApiFailureKind.retired,
        'Chức năng này hiện chưa được hỗ trợ.',
        410,
      ),
      429 => const ApiFailure(
        ApiFailureKind.server,
        'Có quá nhiều yêu cầu. Vui lòng chờ rồi thử lại.',
        429,
      ),
      _ => ApiFailure(
        ApiFailureKind.server,
        'Máy chủ chưa xử lý được yêu cầu. Vui lòng thử lại.',
        response.statusCode,
      ),
    };
  }

  // Dùng chung bước gửi yêu cầu trước khi giải mã dữ liệu cho từng màn hình.
  Future<dynamic> json(
    String method,
    String path, {
    Object? body,
    bool authorized = true,
    Map<String, String>? query,
    List<int>? fileBytes,
    String fileField = 'avatar',
    Duration? requestTimeout,
  }) async {
    final response = await request(
      method,
      path,
      body: body,
      authorized: authorized,
      query: query,
      fileBytes: fileBytes,
      fileField: fileField,
      requestTimeout: requestTimeout,
    );
    if (response.bodyBytes.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const ApiFailure(
        ApiFailureKind.protocol,
        'Phản hồi máy chủ không hợp lệ.',
      );
    }
  }

  void close() => client.close();
}
