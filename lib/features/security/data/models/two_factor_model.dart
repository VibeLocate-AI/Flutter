class TwoFactorModel {
  const TwoFactorModel({
    required this.method,
    required this.isEnabled,
    required this.verifiedAt,
  });

  final String? method;
  final bool isEnabled;
  final String? verifiedAt;

  factory TwoFactorModel.fromJson(
    Map<String, dynamic> json,
  ) {
    final nested = json['data'] is Map ? json['data'] as Map : json;
    final status = nested['two_factor'] is Map
        ? nested['two_factor'] as Map
        : nested;
    final raw = status['is_enabled'] ?? status['enabled'] ??
        status['two_factor_enabled'] ?? status['active'];
    final enabledFlag = raw == true || raw == 1 ||
        raw?.toString().toLowerCase() == 'true' || raw?.toString() == '1';
    final verified = (status['verified_at'] ?? status['confirmed_at'] ??
        status['two_factor_confirmed_at'])?.toString();
    final pendingFlag = status['pending'] == true ||
        status['is_pending'] == true || status['confirmed'] == false;
    final hasVerificationTimestamp = status.containsKey('verified_at') ||
        status.containsKey('confirmed_at') || status.containsKey('two_factor_confirmed_at');
    return TwoFactorModel(
      method: (status['method'] ?? status['type'])?.toString(),
      isEnabled: enabledFlag && !pendingFlag &&
          (!hasVerificationTimestamp || (verified?.trim().isNotEmpty == true)),
      verifiedAt: verified,
    );
  }
}

class TwoFactorSetupModel {
  const TwoFactorSetupModel({
    required this.secret,
    required this.otpauthUrl,
    required this.message,
  });

  final String secret;
  final String otpauthUrl;
  final String message;

  factory TwoFactorSetupModel.fromJson(
    Map<String, dynamic> json,
  ) {
    String? findString(dynamic value, List<String> keys) {
      if (value is Map) {
        for (final key in keys) {
          final candidate = value[key];
          if (candidate is String && candidate.trim().isNotEmpty) {
            return candidate.trim();
          }
        }
        for (final nestedKey in const ['data', 'setup', 'two_factor', 'result', 'payload']) {
          final found = findString(value[nestedKey], keys);
          if (found != null) return found;
        }
      }
      return null;
    }

    final secret = findString(
          json,
          const ['secret', 'two_factor_secret', 'otp_secret'],
        ) ??
        '';

    final uri = findString(
      json,
      const [
        'otpauth_url',
        'otpauth',
        'provisioning_uri',
        'uri',
        'otp_auth_url',
        'otp_uri',
        'qr_code',
        'qr_url',
      ],
    ) ?? '';

    return TwoFactorSetupModel(
      secret: secret,
      otpauthUrl: uri,
      message: findString(json, const ['message']) ?? '',
    );
  }
}
