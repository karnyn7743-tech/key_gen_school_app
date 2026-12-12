import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract interface class CommunitySigningSeedStore {
  Future<String?> readSeed();
  Future<void> writeSeed(String value);
}

class FlutterCommunitySigningSeedStore implements CommunitySigningSeedStore {
  FlutterCommunitySigningSeedStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _storage;
  static const _key = 'community_contributions_ed25519_private_seed_v1';
  @override
  Future<String?> readSeed() => _storage.read(key: _key);
  @override
  Future<void> writeSeed(String value) => _storage.write(key: _key, value: value);
}

class CommunityLicenseRegistry {
  static const _storageKey = 'community_contributions_license_registry_v1';

  Future<List<Map<String, dynamic>>> readAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    final decoded = jsonDecode(raw);
    if (decoded is! List) throw const FormatException('سجل تراخيص المساهمات المجتمعية غير صالح.');
    return decoded.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<void> add(Map<String, dynamic> record) async {
    final records = await readAll();
    final id = record['licenseId'];
    if (id is! String || id.trim().isEmpty || records.any((item) => item['licenseId'] == id)) {
      throw StateError('معرّف الترخيص مستخدم مسبقاً في سجل المساهمات المجتمعية.');
    }
    records.add(record);
    await replaceAll(records);
  }

  Future<void> replaceAll(List<Map<String, dynamic>> records) async {
    final seen = <String>{};
    for (final record in records) {
      final id = record['licenseId'];
      final envelope = record['envelope'];
      if (id is! String || id.trim().isEmpty || !seen.add(id) ||
          record['institutionId'] is! String || record['installationId'] is! String ||
          envelope is! String || envelope.isEmpty) {
        throw const FormatException('سجل ترخيص المساهمات المجتمعية في النسخة الاحتياطية غير صالح.');
      }
      final decoded = jsonDecode(envelope);
      if (decoded is! Map || decoded.length != 3 ||
          !decoded.keys.toSet().containsAll({'keyId', 'payload', 'signature'})) {
        throw const FormatException('غلاف أحد التراخيص المحفوظة غير صالح.');
      }
    }
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_storageKey, jsonEncode(records))) {
      throw Exception('تعذر حفظ سجل تراخيص المساهمات المجتمعية.');
    }
  }
}

class CommunityLicenseIssuerService {
  CommunityLicenseIssuerService({
    CommunitySigningSeedStore? seedStore,
    CommunityLicenseRegistry? registry,
    DateTime Function()? clock,
  }) : _seedStore = seedStore ?? FlutterCommunitySigningSeedStore(),
       _registry = registry ?? CommunityLicenseRegistry(),
       _clock = clock ?? DateTime.now;

  static const roles = <String>{'admin', 'accountant', 'data_entry', 'auditor', 'custom'};
  static const permissions = <String>{
    'users.manage', 'students.view', 'students.manage', 'payments.view',
    'payments.manage', 'sponsorship.manage', 'expenses.view', 'expenses.manage',
    'staff_finance.manage', 'reports.view', 'financial.close', 'financial.reopen',
    'settings.manage',
  };

  final CommunitySigningSeedStore _seedStore;
  final CommunityLicenseRegistry _registry;
  final DateTime Function() _clock;
  final Ed25519 _algorithm = Ed25519();

  Future<SimpleKeyPair> _keyPair() async {
    final saved = await _seedStore.readSeed();
    if (saved != null && saved.isNotEmpty) {
      final seed = base64Decode(saved);
      if (seed.length != 32) {
        throw const FormatException('مفتاح توقيع المساهمات المجتمعية تالف؛ استعد النسخة الاحتياطية.');
      }
      return _algorithm.newKeyPairFromSeed(seed);
    }
    final pair = await _algorithm.newKeyPair();
    await _seedStore.writeSeed(base64Encode(await pair.extractPrivateKeyBytes()));
    return pair;
  }

  Future<String> getPublicKey() async {
    final publicKey = await (await _keyPair()).extractPublicKey();
    return base64UrlEncode(publicKey.bytes).replaceAll('=', '');
  }

  Future<String> exportPrivateSeedForBackup() async =>
      base64Encode(await (await _keyPair()).extractPrivateKeyBytes());

  Future<void> restorePrivateSeed(String encodedSeed) async {
    final seed = base64Decode(encodedSeed);
    if (seed.length != 32) {
      throw const FormatException('مفتاح توقيع المساهمات المجتمعية في النسخة الاحتياطية غير صالح.');
    }
    final pair = await _algorithm.newKeyPairFromSeed(seed);
    if ((await pair.extractPublicKey()).bytes.length != 32) {
      throw const FormatException('تعذر التحقق من مفتاح التوقيع المستعاد.');
    }
    await _seedStore.writeSeed(base64Encode(seed));
  }

  Future<List<Map<String, dynamic>>> readAllLicenses() => _registry.readAll();

  Future<String> issueLicense({
    required String keyId,
    required String licenseId,
    required String institutionId,
    required String installationId,
    required Set<String> allowedRoles,
    required Set<String> permissionCeiling,
    DateTime? expiresAt,
    bool allowAdditionalAdmins = false,
  }) async {
    final cleanKeyId = keyId.trim();
    final cleanLicenseId = licenseId.trim();
    final cleanInstitutionId = institutionId.trim();
    final cleanInstallationId = installationId.trim();
    if ([cleanKeyId, cleanLicenseId, cleanInstitutionId, cleanInstallationId].any((v) => v.isEmpty)) {
      throw ArgumentError('أكمل معرّف المفتاح والترخيص والمؤسسة والتثبيت.');
    }
    if (allowedRoles.isEmpty || !roles.containsAll(allowedRoles)) {
      throw ArgumentError('اختر دوراً واحداً على الأقل من الأدوار المعتمدة.');
    }
    if (!permissions.containsAll(permissionCeiling)) {
      throw ArgumentError('تتضمن الصلاحيات المختارة قيمة غير معروفة.');
    }
    final issued = _clock().toUtc();
    final expiry = expiresAt?.toUtc();
    if (expiry != null && !expiry.isAfter(issued)) {
      throw ArgumentError('تاريخ انتهاء الترخيص يجب أن يكون بعد تاريخ إصداره.');
    }
    final existing = await _registry.readAll();
    if (existing.any((record) => record['licenseId'] == cleanLicenseId)) {
      throw StateError('معرّف الترخيص موجود مسبقاً؛ استخدم معرّفاً جديداً.');
    }

    final claims = <String, Object?>{
      'schemaVersion': 1,
      'licenseId': cleanLicenseId,
      'institutionId': cleanInstitutionId,
      'installationId': cleanInstallationId,
      'allowedRoles': allowedRoles.toList()..sort(),
      'permissionCeiling': permissionCeiling.toList()..sort(),
      'issuedAt': issued.toIso8601String(),
      'expiresAt': expiry?.toIso8601String(),
      'allowAdditionalAdmins': allowAdditionalAdmins,
    };
    final payloadBytes = utf8.encode(jsonEncode(claims));
    final signature = await _algorithm.sign(payloadBytes, keyPair: await _keyPair());
    final envelope = jsonEncode({
      'keyId': cleanKeyId,
      'payload': base64UrlEncode(payloadBytes).replaceAll('=', ''),
      'signature': base64UrlEncode(signature.bytes).replaceAll('=', ''),
    });
    await _registry.add({
      'licenseId': cleanLicenseId,
      'institutionId': cleanInstitutionId,
      'installationId': cleanInstallationId,
      'allowedRoles': claims['allowedRoles'],
      'permissionCeiling': claims['permissionCeiling'],
      'issuedAt': issued.toIso8601String(),
      'expiresAt': expiry?.toIso8601String(),
      'allowAdditionalAdmins': allowAdditionalAdmins,
      'keyId': cleanKeyId,
      'envelope': envelope,
    });
    return envelope;
  }
}
