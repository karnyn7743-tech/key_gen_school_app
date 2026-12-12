import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:key_gen_school_app/services/community_license_issuer_service.dart';

class MemorySeedStore implements CommunitySigningSeedStore {
  String? value;
  @override
  Future<String?> readSeed() async => value;
  @override
  Future<void> writeSeed(String value) async { this.value = value; }
}

class MemoryRegistry extends CommunityLicenseRegistry {
  final records = <Map<String, dynamic>>[];
  @override
  Future<List<Map<String, dynamic>>> readAll() async => records.map((r) => Map<String, dynamic>.from(r)).toList();
  @override
  Future<void> add(Map<String, dynamic> record) async {
    if (records.any((r) => r['licenseId'] == record['licenseId'])) throw StateError('duplicate');
    records.add(Map<String, dynamic>.from(record));
  }
}

void main() {
  late MemorySeedStore seeds;
  late MemoryRegistry registry;
  late CommunityLicenseIssuerService issuer;

  setUp(() {
    seeds = MemorySeedStore();
    registry = MemoryRegistry();
    issuer = CommunityLicenseIssuerService(
      seedStore: seeds, registry: registry,
      clock: () => DateTime.utc(2026, 12, 12, 10),
    );
  });

  test('issues a signed envelope with the exact app claim vocabulary', () async {
    final publicKey = await issuer.getPublicKey();
    final text = await issuer.issueLicense(
      keyId: 'cc-key-1', licenseId: 'CC-TEST-001',
      institutionId: 'SCHOOL-001', installationId: 'install-123',
      allowedRoles: {'admin', 'accountant'},
      permissionCeiling: {'users.manage', 'students.view', 'payments.manage'},
      expiresAt: DateTime.utc(2027, 12, 12, 10),
    );
    final envelope = jsonDecode(text) as Map<String, dynamic>;
    expect(envelope.keys.toSet(), {'keyId', 'payload', 'signature'});
    final payload = base64Url.decode(base64Url.normalize(envelope['payload'] as String));
    final signature = base64Url.decode(base64Url.normalize(envelope['signature'] as String));
    final valid = await Ed25519().verify(
      payload,
      signature: Signature(signature, publicKey: SimplePublicKey(
        base64Url.decode(base64Url.normalize(publicKey)), type: KeyPairType.ed25519,
      )),
    );
    expect(valid, isTrue);
    final claims = jsonDecode(utf8.decode(payload)) as Map<String, dynamic>;
    expect(claims.keys.toSet(), {
      'schemaVersion', 'licenseId', 'institutionId', 'installationId',
      'allowedRoles', 'permissionCeiling', 'issuedAt', 'expiresAt', 'allowAdditionalAdmins',
    });
    expect(claims['installationId'], 'install-123');
    expect(claims['allowedRoles'], ['accountant', 'admin']);
    expect(claims['permissionCeiling'], ['payments.manage', 'students.view', 'users.manage']);
    expect(registry.records, hasLength(1));
  });

  test('keeps its private signing key separate and stable', () async {
    final first = await issuer.getPublicKey();
    expect(await issuer.getPublicKey(), first);
    expect(base64Decode(seeds.value!).length, 32);
  });

  test('rejects unknown roles, permissions and empty roles', () async {
    await expectLater(issuer.issueLicense(
      keyId: 'k', licenseId: 'L1', institutionId: 'S', installationId: 'I',
      allowedRoles: {'root'}, permissionCeiling: {'students.view'},
    ), throwsArgumentError);
    await expectLater(issuer.issueLicense(
      keyId: 'k', licenseId: 'L2', institutionId: 'S', installationId: 'I',
      allowedRoles: {'admin'}, permissionCeiling: {'system.root'},
    ), throwsArgumentError);
    await expectLater(issuer.issueLicense(
      keyId: 'k', licenseId: 'L3', institutionId: 'S', installationId: 'I',
      allowedRoles: {}, permissionCeiling: {'students.view'},
    ), throwsArgumentError);
  });

  test('rejects duplicate license IDs and expiry before issue time', () async {
    Future<String> issue(String id, {DateTime? expiry}) => issuer.issueLicense(
      keyId: 'k', licenseId: id, institutionId: 'S', installationId: 'I',
      allowedRoles: {'admin'}, permissionCeiling: {'students.view'}, expiresAt: expiry,
    );
    await issue('L1');
    await expectLater(issue('L1'), throwsStateError);
    await expectLater(issue('L2', expiry: DateTime.utc(2026, 12, 12, 9)), throwsArgumentError);
  });

  test('restoring the encrypted-backup seed reproduces the same public key', () async {
    final original = await issuer.getPublicKey();
    final seed = await issuer.exportPrivateSeedForBackup();
    final restored = CommunityLicenseIssuerService(seedStore: MemorySeedStore(), registry: MemoryRegistry());
    await restored.restorePrivateSeed(seed);
    expect(await restored.getPublicKey(), original);
  });
}
