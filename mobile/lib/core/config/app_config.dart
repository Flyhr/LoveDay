const String lovedayApiBaseUrl = String.fromEnvironment('LOVEDAY_API_BASE_URL');

const bool _isDebugBuild =
    !bool.fromEnvironment('dart.vm.product') &&
    !bool.fromEnvironment('dart.vm.profile');

class AppConfig {
  const AppConfig._(this.apiOrigin);

  final Uri apiOrigin;

  String get apiBaseUrl => apiOrigin.toString();

  factory AppConfig.fromEnvironment() {
    final raw = lovedayApiBaseUrl;
    if (raw.isEmpty || raw.trim() != raw) {
      throw const AppConfigException();
    }

    final uri = Uri.tryParse(raw);
    if (uri == null ||
        !uri.hasScheme ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.path.isNotEmpty ||
        (uri.hasPort && (uri.port < 1 || uri.port > 65535))) {
      throw const AppConfigException();
    }

    if (uri.scheme == 'https') {
      return AppConfig._(uri);
    }
    if (uri.scheme == 'http' && _isDebugBuild && uri.host == '127.0.0.1') {
      return AppConfig._(uri);
    }
    throw const AppConfigException();
  }
}

class AppConfigException implements Exception {
  const AppConfigException();

  @override
  String toString() => 'AppConfigException';
}
