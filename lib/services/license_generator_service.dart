import 'dart:convert';

import 'package:crypto/crypto.dart';

class LicenseGeneratorService {
  static const String _permanentSalt = 'STUGRA_SCAN_SECRET_KEY_2026';

  String generatePermanentCode(String deviceId) {
    final cleanId = deviceId.trim();
    if (cleanId.isEmpty) throw Exception('معرّف الجهاز فارغ.');
    final digest = sha256
        .convert(utf8.encode(cleanId + _permanentSalt))
        .toString()
        .toUpperCase();
    return 'STUG-${digest.substring(0, 4)}-${digest.substring(4, 8)}';
  }
}
