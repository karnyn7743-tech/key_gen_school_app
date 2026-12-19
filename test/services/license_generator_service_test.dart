import 'package:flutter_test/flutter_test.dart';
import 'package:key_gen_school_app/services/license_generator_service.dart';

void main() {
  group('LicenseGeneratorService permanent keys', () {
    final generator = LicenseGeneratorService();

    test('preserves the established permanent key algorithm', () {
      expect(
        generator.generatePermanentCode('device-123'),
        'STUG-257C-B921',
      );
    });

    test('trims device identifiers before generating a permanent key', () {
      expect(
        generator.generatePermanentCode('  device-123  '),
        generator.generatePermanentCode('device-123'),
      );
    });

    test('rejects an empty device identifier', () {
      expect(
        () => generator.generatePermanentCode('   '),
        throwsException,
      );
    });
  });
}
