class ApiConfig {
  static String get baseUrl => const bool.fromEnvironment('SAME_ORIGIN_API')
      ? Uri.base.resolve('/api').toString()
      : const String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://127.0.0.1:3000',
  );
  static const timeout = Duration(seconds: 12);
  static const adminWebUrl = String.fromEnvironment('ADMIN_WEB_URL');
  static const adminWebLaptopUrl = String.fromEnvironment(
    'ADMIN_WEB_LAPTOP_URL',
    defaultValue: adminWebUrl,
  );

  static Uri? webAddress(String value) {
    final url = Uri.tryParse(value.trim());
    if (url == null ||
        !{'http', 'https'}.contains(url.scheme) ||
        url.host.isEmpty ||
        url.authority.contains('@') ||
        url.hasQuery ||
        url.hasFragment) {
      return null;
    }
    return url;
  }

  // Ghép đường dẫn tương đối để bản Web giữ tiền tố proxy và Android dùng cổng qua ADB.
  static Uri endpoint(String path, [Map<String, String>? query]) {
    final base = Uri.parse(baseUrl);
    if (!['http', 'https'].contains(base.scheme) ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        !path.startsWith('/') ||
        path.startsWith('//')) {
      throw const FormatException('Invalid API configuration');
    }
    return base.replace(
      path: '${base.path.replaceFirst(RegExp(r'/$'), '')}$path',
      queryParameters: query,
    );
  }
}
