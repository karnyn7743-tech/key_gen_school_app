import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_gen_school_app/services/license_generator_service.dart';

void main() {
  final algorithm = Ed25519();

  test('creates the exact signed JSON envelope expected by Community Contributions', () async {
    final pair = await algorithm.newKeyPair();
    final issuedAt = DateTime.utc(2026, 12, 13, 10);
    final expiresAt = issuedAt.add(const Duration(days: 365));

    final text = await CommunityLicenseEnvelope.encode(
      algorithm: algorithm,
      keyPair: pair,
      keyId: LicenseGeneratorService.communityContributionsKeyId,
      licenseId: 'CC-LIC-001',
      institutionId: 'SCHOOL-001',
      installationId: 'INSTALL-001',
      allowedRoles: ['admin', 'accountant'],
      permissionCeiling: ['users.manage', 'payments.view'],
      issuedAt: issuedAt,
      expiresAt: expiresAt,
      allowAdditionalAdmins: false,
    );

    final envelope = jsonDecode(text) as Map<String, dynamic>;
    expect(envelope.keys.toSet(), {'keyId', 'payload', 'signature'});
    expect(envelope['keyId'], 'community-contributions-issuer-2026');

    final payloadBytes = base64Url.decode(
      base64Url.normalize(envelope['payload'] as String),
    );
    final signatureBytes = base64Url.decode(
      base64Url.normalize(envelope['signature'] as String),
    );
    final publicKey = await pair.extractPublicKey();
    final valid = await algorithm.verify(
      payloadBytes,
      signature: Signature(
        signatureBytes,
        publicKey: publicKey,
      ),
    );
    expect(valid, isTrue);

    final claims = jsonDecode(utf8.decode(payloadBytes)) as Map<String, dynamic>;
    expect(claims, {
      'schemaVersion': 1,
      'licenseId': 'CC-LIC-001',
      'institutionId': 'SCHOOL-001',
      'installationId': 'INSTALL-001',
      'allowedRoles': ['admin', 'accountant'],
      'permissionCeiling': ['users.manage', 'payments.view'],
      'issuedAt': issuedAt.toIso8601String(),
      'expiresAt': expiresAt.toIso8601String(),
      'allowAdditionalAdmins': false,
    });
  });

  test('supports a permanent license with null expiry', () async {
    final pair = await algorithm.newKeyPair();
    final issuedAt = DateTime.utc(2026, 12, 13);

    final text = await CommunityLicenseEnvelope.encode(
      algorithm: algorithm,
      keyPair: pair,
      keyId: LicenseGeneratorService.communityContributionsKeyId,
      licenseId: 'CC-PERM-001',
      institutionId: 'SCHOOL-001',
      installationId: 'INSTALL-001',
      allowedRoles: ['admin'],
      permissionCeiling: [],
      issuedAt: issuedAt,
      allowAdditionalAdmins: false,
    );

    final envelope = jsonDecode(text) as Map<String, dynamic>;
    final payload = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(envelope['payload'] as String))),
    ) as Map<String, dynamic>;
    expect(payload['expiresAt'], isNull);
  });

  test('rejects unsupported roles and permissions', () async {
    final pair = await algorithm.newKeyPair();
    final issuedAt = DateTime.utc(2026, 12, 13);

    expect(
      () => CommunityLicenseEnvelope.encode(
        algorithm: algorithm,
        keyPair: pair,
        keyId: LicenseGeneratorService.communityContributionsKeyId,
        licenseId: 'CC-INVALID',
        institutionId: 'SCHOOL-001',
        installationId: 'INSTALL-001',
        allowedRoles: ['super_admin'],
        permissionCeiling: ['users.manage'],
        issuedAt: issuedAt,
        allowAdditionalAdmins: false,
      ),
      throwsArgumentError,
    );

    expect(
      () => CommunityLicenseEnvelope.encode(
        algorithm: algorithm,
        keyPair: pair,
        keyId: LicenseGeneratorService.communityContributionsKeyId,
        licenseId: 'CC-INVALID',
        institutionId: 'SCHOOL-001',
        installationId: 'INSTALL-001',
        allowedRoles: ['admin'],
        permissionCeiling: ['system.root'],
        issuedAt: issuedAt,
        allowAdditionalAdmins: false,
      ),
      throwsArgumentError,
    );
  });

  test('rejects expiry earlier than or equal to issue time', () async {
    final pair = await algorithm.newKeyPair();
    final issuedAt = DateTime.utc(2026, 12, 13);

    expect(
      () => CommunityLicenseEnvelope.encode(
        algorithm: algorithm,
        keyPair: pair,
        keyId: LicenseGeneratorService.communityContributionsKeyId,
        licenseId: 'CC-INVALID-DATE',
        institutionId: 'SCHOOL-001',
        installationId: 'INSTALL-001',
        allowedRoles: ['admin'],
        permissionCeiling: [],
        issuedAt: issuedAt,
        expiresAt: issuedAt,
        allowAdditionalAdmins: false,
      ),
      throwsArgumentError,
    );
  });
}
