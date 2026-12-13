import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'registry_service.dart';

class LicenseGeneratorService {
  static const String _permanentSalt = 'STUGRA_SCAN_SECRET_KEY_2026';
  static const String _privateSeedStorageKey = 'schoolapp_ed25519_private_seed_v1';
  static const int trialDays = 10;

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  LicenseGeneratorService({RegistryService? registry})
      : _registry = registry ?? RegistryService();

  final RegistryService _registry;
  final Ed25519 _ed25519 = Ed25519();

  String generatePermanentCode(String deviceId) {
    final cleanId = deviceId.trim();
    if (cleanId.isEmpty) throw Exception('معرّف الجهاز فارغ.');
    final digest = sha256
        .convert(utf8.encode(cleanId + _permanentSalt))
        .toString()
        .toUpperCase();
    return 'STUG-${digest.substring(0, 4)}-${digest.substring(4, 8)}';
  }

  Future<String> generateTrialCode(String deviceId, {int days = trialDays}) async {
    final cleanId = deviceId.trim();
    if (cleanId.isEmpty) throw Exception('معرّف الجهاز فارغ.');
    if (days < 1 || days > 10) throw Exception('مدة التجربة يجب أن تكون بين يوم و10 أيام.');
    if (await _registry.hasDevice(cleanId)) {
      throw Exception('هذا الجهاز سبق أن حصل على تجربة. لا يمكن إصدار تجربة أخرى له.');
    }

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final expires = now + (days * 24 * 60 * 60);
    final nonce = _randomBytes(16);
    final payload = jsonEncode({
      'v': 1,
      'd': cleanId,
      'iat': now,
      'exp': expires,
      'n': base64UrlEncode(nonce).replaceAll('=', ''),
    });
    final payloadBytes = utf8.encode(payload);
    final pair = await _loadOrCreateKeyPair();
    final signature = await _ed25519.sign(payloadBytes, keyPair: pair);
    final token = 'TRIAL2.'
        '${base64UrlEncode(payloadBytes).replaceAll('=', '')}.'
        '${base64UrlEncode(signature.bytes).replaceAll('=', '')}';

    // نسجل الجهاز قبل إظهار المفتاح حتى لا يصدر مفتاح ثانٍ عند تكرار الضغط.
    await _registry.add(
      deviceId: cleanId,
      issuedAt: now,
      expiresAt: expires,
      licenseId: base64UrlEncode(nonce).replaceAll('=', ''),
    );
    return token;
  }

  Future<String> recreateTrialCode(Map<String, dynamic> record) async {
    final deviceId = record['deviceId'];
    final issuedAt = record['issuedAt'];
    final expiresAt = record['expiresAt'];
    final licenseId = record['licenseId'];
    if (deviceId is! String || deviceId.trim().isEmpty ||
        issuedAt is! int || expiresAt is! int ||
        licenseId is! String || licenseId.isEmpty) {
      throw const FormatException('بيانات سجل التجربة لا تكفي لإعادة تكوين المفتاح.');
    }
    // ترتيب الحقول وصيغة JSON مطابقان تماماً لما استُخدما عند الإصدار الأصلي.
    final payload = jsonEncode({
      'v': 1,
      'd': deviceId,
      'iat': issuedAt,
      'exp': expiresAt,
      'n': licenseId,
    });
    final payloadBytes = utf8.encode(payload);
    final pair = await _loadOrCreateKeyPair();
    final signature = await _ed25519.sign(payloadBytes, keyPair: pair);
    return 'TRIAL2.'
        '${base64UrlEncode(payloadBytes).replaceAll('=', '')}.'
        '${base64UrlEncode(signature.bytes).replaceAll('=', '')}';
  }

  /// Reads the currently stored key without creating or replacing anything.
  /// Returns null when no signing seed exists on this installation.
  Future<String?> getExistingPublicKey() async {
    final pair = await _loadExistingKeyPair();
    if (pair == null) return null;
    final publicKey = await pair.extractPublicKey();
    return base64UrlEncode(publicKey.bytes).replaceAll('=', '');
  }

  /// Legacy key-generator entry point. Kept for the older activation flows.
  /// Community Contributions must use getExistingPublicKey instead.
  Future<String> getPublicKey() async {
    final pair = await _loadOrCreateKeyPair();
    final publicKey = await pair.extractPublicKey();
    return base64UrlEncode(publicKey.bytes).replaceAll('=', '');
  }

  Future<String> exportPrivateSeedForBackup() async {
    final pair = await _loadExistingKeyPair();
    if (pair == null) {
      throw StateError(
        'لا يوجد مفتاح توقيع محفوظ لنسخه احتياطياً. لن يتم إنشاء مفتاح بديل.',
      );
    }
    final seed = await pair.extractPrivateKeyBytes();
    return base64Encode(seed);
  }

  Future<void> restorePrivateSeed(
    String encodedSeed, {
    String? expectedPublicKey,
  }) async {
    final seed = base64Decode(encodedSeed);
    if (seed.length != 32) {
      throw const FormatException('مفتاح التوقيع في النسخة الاحتياطية غير صالح.');
    }
    final pair = await _ed25519.newKeyPairFromSeed(seed);
    final publicKey = await pair.extractPublicKey();
    final derivedPublicKey =
        base64UrlEncode(publicKey.bytes).replaceAll('=', '');
    if (publicKey.bytes.length != 32) {
      throw const FormatException('تعذر التحقق من مفتاح التوقيع المستعاد.');
    }
    if (expectedPublicKey != null && derivedPublicKey != expectedPublicKey) {
      throw StateError(
        'النسخة الاحتياطية لا تحتوي مفتاح التوقيع المعتمد للمساهمات المجتمعية. '
        'لم يتم تغيير المفتاح المحلي أو سجلات المولّد.',
      );
    }
    await _secureStorage.write(
      key: _privateSeedStorageKey,
      value: base64Encode(seed),
    );
  }

  Future<SimpleKeyPair?> _loadExistingKeyPair() async {
    final saved = await _secureStorage.read(key: _privateSeedStorageKey);
    if (saved == null || saved.isEmpty) return null;
    late final List<int> seed;
    try {
      seed = base64Decode(saved);
    } on FormatException {
      throw const FormatException(
        'بيانات مفتاح التوقيع المحلي تالفة. لا تحذفها ولا تنشئ مفتاحاً بديلاً؛ استعد النسخة الاحتياطية.',
      );
    }
    if (seed.length != 32) {
      throw const FormatException(
        'مفتاح التوقيع المحلي تالف. لا تنشئ مفتاحاً بديلاً؛ استعد النسخة الاحتياطية.',
      );
    }
    return _ed25519.newKeyPairFromSeed(seed);
  }

  Future<SimpleKeyPair> _loadOrCreateKeyPair() async {
    final existing = await _loadExistingKeyPair();
    if (existing != null) return existing;

    final pair = await _ed25519.newKeyPair();
    final seed = await pair.extractPrivateKeyBytes();
    await _secureStorage.write(
      key: _privateSeedStorageKey,
      value: base64Encode(seed),
    );
    return pair;
  }

  static const String communityContributionsKeyId =
      'community-contributions-issuer-2026';
  static const String communityContributionsExpectedPublicKey =
      'X-MM-HmVXwbGHPnsB5MeqxaAHCF_DqsHZ03Mg3jc-Nc';

  /// Issues the exact signed JSON envelope consumed by Community_contributions.
  Future<String> generateCommunityContributionsLicense({
    required String licenseId,
    required String institutionId,
    required String installationId,
    required List<String> allowedRoles,
    required List<String> permissionCeiling,
    required DateTime issuedAt,
    DateTime? expiresAt,
    required bool allowAdditionalAdmins,
  }) async {
    // This path is deliberately read-only: never create a replacement key here.
    final pair = await _loadExistingKeyPair();
    if (pair == null) {
      throw StateError(
        'لم يُعثر على مفتاح التوقيع الأصلي المحفوظ. تم إيقاف الإصدار دون إنشاء مفتاح جديد. '
        'استعد النسخة الاحتياطية التي تحتوي على المفتاح العام المعتمد.',
      );
    }
    final publicKey = await pair.extractPublicKey();
    final encodedPublicKey =
        base64UrlEncode(publicKey.bytes).replaceAll('=', '');
    if (encodedPublicKey != communityContributionsExpectedPublicKey) {
      throw StateError(
        'مفتاح التوقيع المحفوظ لا يطابق المفتاح العام المثبت في تطبيق المساهمات المجتمعية. '
        'تم إيقاف الإصدار دون تغيير المفتاح المحفوظ.',
      );
    }
    return CommunityLicenseEnvelope.encode(
      algorithm: _ed25519,
      keyPair: pair,
      keyId: communityContributionsKeyId,
      licenseId: licenseId,
      institutionId: institutionId,
      installationId: installationId,
      allowedRoles: allowedRoles,
      permissionCeiling: permissionCeiling,
      issuedAt: issuedAt,
      expiresAt: expiresAt,
      allowAdditionalAdmins: allowAdditionalAdmins,
    );
  }

  List<int> _randomBytes(int length) {
    final random = Random.secure();
    return List<int>.generate(length, (_) => random.nextInt(256));
  }
}

/// Shared envelope encoder, kept independently testable without secure storage.
class CommunityLicenseEnvelope {
  static const Set<String> allowedRoles = {
    'admin', 'accountant', 'data_entry', 'auditor', 'custom',
  };

  static const Set<String> allowedPermissions = {
    'users.manage', 'students.view', 'students.manage', 'payments.view',
    'payments.manage', 'sponsorship.manage', 'expenses.view', 'expenses.manage',
    'staff_finance.manage', 'reports.view', 'financial.close',
    'financial.reopen', 'settings.manage',
  };

  static Future<String> encode({
    required Ed25519 algorithm,
    required SimpleKeyPair keyPair,
    required String keyId,
    required String licenseId,
    required String institutionId,
    required String installationId,
    required List<String> allowedRoles,
    required List<String> permissionCeiling,
    required DateTime issuedAt,
    DateTime? expiresAt,
    required bool allowAdditionalAdmins,
  }) async {
    if (keyId != LicenseGeneratorService.communityContributionsKeyId ||
        licenseId.trim().isEmpty ||
        institutionId.trim().isEmpty ||
        installationId.trim().isEmpty ||
        allowedRoles.isEmpty ||
        !allowedRoles.contains('admin') ||
        allowedRoles.any((role) => !CommunityLicenseEnvelope.allowedRoles.contains(role)) ||
        permissionCeiling.any((permission) =>
            !CommunityLicenseEnvelope.allowedPermissions.contains(permission)) ||
        allowedRoles.toSet().length != allowedRoles.length ||
        permissionCeiling.toSet().length != permissionCeiling.length) {
      throw ArgumentError('بيانات الترخيص أو الأدوار أو الصلاحيات غير صالحة.');
    }
    final issuedUtc = issuedAt.toUtc();
    final expiresUtc = expiresAt?.toUtc();
    if (expiresUtc != null && !expiresUtc.isAfter(issuedUtc)) {
      throw ArgumentError('تاريخ انتهاء الترخيص يجب أن يكون بعد تاريخ إصداره.');
    }

    final claims = <String, dynamic>{
      'schemaVersion': 1,
      'licenseId': licenseId.trim(),
      'institutionId': institutionId.trim(),
      'installationId': installationId.trim(),
      'allowedRoles': List<String>.from(allowedRoles),
      'permissionCeiling': List<String>.from(permissionCeiling),
      'issuedAt': issuedUtc.toIso8601String(),
      'expiresAt': expiresUtc?.toIso8601String(),
      'allowAdditionalAdmins': allowAdditionalAdmins,
    };
    final payloadBytes = utf8.encode(jsonEncode(claims));
    final signature = await algorithm.sign(payloadBytes, keyPair: keyPair);
    return jsonEncode({
      'keyId': keyId,
      'payload': base64UrlEncode(payloadBytes).replaceAll('=', ''),
      'signature': base64UrlEncode(signature.bytes).replaceAll('=', ''),
    });
  }
}