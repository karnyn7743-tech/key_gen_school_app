import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'license_history_section.dart';
import 'services/backup_service.dart';
import 'services/license_generator_service.dart';
import 'services/registry_service.dart';

class RaqeebGeneratorPage extends StatefulWidget {
  const RaqeebGeneratorPage({super.key});

  @override
  State<RaqeebGeneratorPage> createState() => _RaqeebGeneratorPageState();
}

class _RaqeebGeneratorPageState extends State<RaqeebGeneratorPage> {
  // يجب أن يطابق المفتاح العام المثبت داخل تطبيق رقيب.
  // يُملأ بالمفتاح العام الجديد بعد تهيئة المولّد وتحديث تطبيق رقيب.
  static const String _raqeebExpectedPublicKey = '';

  final _deviceController = TextEditingController();
  final _backupPasswordController = TextEditingController();
  final _backup = BackupService();
  final _registry = RegistryService(namespace: 'raqeeb');
  late final _generator = LicenseGeneratorService(registry: _registry);

  String? _generatedKey;
  String? _error;
  String? _publicKey;
  String? _signingKeyStatusError;
  int _registeredDevices = 0;
  bool _busy = false;
  bool _backupConfirmed = false;

  bool get _trialSigningKeyMatches =>
      _publicKey != null && _raqeebExpectedPublicKey.isNotEmpty &&
      _publicKey == _raqeebExpectedPublicKey && _backupConfirmed;

  @override
  void initState() {
    super.initState();
    _refreshStatus();
  }

  @override
  void dispose() {
    _deviceController.dispose();
    _backupPasswordController.dispose();
    super.dispose();
  }

  Future<void> _refreshStatus() async {
    try {
      final count = await _registry.count();
      final hasKey = await _generator.hasSigningKey();
      final publicKey = hasKey ? await _generator.getPublicKey() : null;
      final backupConfirmed = hasKey && await _generator.isBackupConfirmed();
      if (!mounted) return;
      setState(() {
        _registeredDevices = count;
        _publicKey = publicKey;
        _backupConfirmed = backupConfirmed;
        _signingKeyStatusError = null;
        if (!hasKey) _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _publicKey = null;
        _backupConfirmed = false;
        _signingKeyStatusError = e.toString();
        _error = 'تعذر تهيئة مفاتيح رقيب: $e';
      });
    }
  }

  Future<void> _initializeNewKey() => _run(() async {
        final publicKey = await _generator.initializeNewSigningKey();
        setState(() {
          _publicKey = publicKey;
          _backupConfirmed = false;
          _generatedKey = null;
        });
      });

  Future<void> _createEncryptedBackup() => _run(() async {
        final password = _backupPasswordController.text;
        if (password.length < 8) {
          throw Exception('أدخل كلمة مرور لا تقل عن 8 أحرف للنسخة الاحتياطية.');
        }
        final backupText = await _backup.createEncryptedBackup(password);
        final savedPath = await FilePicker.platform.saveFile(
          dialogTitle: 'احفظ النسخة الاحتياطية المشفّرة لمفتاح رقيب',
          fileName: 'raqeeb_signing_key_backup.json',
          type: FileType.custom,
          allowedExtensions: ['json'],
          bytes: Uint8List.fromList(utf8.encode(backupText)),
        );
        if (savedPath == null || savedPath.isEmpty) {
          throw Exception('لم يتم حفظ النسخة الاحتياطية. أعد المحاولة واختر مكاناً لحفظ الملف.');
        }
        await _generator.markCurrentKeyBackedUp();
        if (mounted) {
          setState(() {
            _backupConfirmed = true;
            _error = null;
          });
        }
      });

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        await _refreshStatus();
      }
    }
  }

  String _deviceId() {
    final id = _deviceController.text.trim();
    if (id.isEmpty) throw Exception('أدخل معرّف جهاز رقيب أولاً.');
    return id;
  }

  Future<void> _makePermanent() => _run(() async {
        final id = _deviceId();
        final code = _generator.generatePermanentCode(id);
        await _registry.addPermanent(
          deviceId: id,
          code: code,
          createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        );
        setState(() => _generatedKey = code);
      });

  Future<void> _makeTrial() => _run(() async {
        if (!_backupConfirmed) {
          throw Exception('أنشئ النسخة الاحتياطية المشفّرة للمفتاح الجديد أولاً.');
        }
        if (!_trialSigningKeyMatches) {
          throw Exception('لم يُحدّث تطبيق رقيب بعد بالمفتاح العام الجديد. تم إيقاف إصدار التجارب حتى اكتمال تحديث التطبيق والتحقق منه.');
        }
        final id = _deviceId();
        final code = await _generator.generateTrialCode(id, days: 10);
        setState(() => _generatedKey = code);
      });

  Future<void> _copy(String value, String label) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تم نسخ $label')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مفاتيح تفعيل تطبيق رقيب'),
        actions: [
          IconButton(
            tooltip: 'تحديث البيانات',
            onPressed: _busy ? null : _refreshStatus,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.shield, color: Color(0xFF0F766E), size: 28),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'إصدار مفاتيح أجهزة رقيب',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'الأجهزة التي سبق إصدار تجربة لها في رقيب: $_registeredDevices',
                      style: const TextStyle(color: Colors.blueGrey, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _deviceController,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      decoration: const InputDecoration(
                        labelText: 'معرّف جهاز رقيب Device ID',
                        hintText: 'ألصق معرّف الجهاز الظاهر في تطبيق رقيب',
                        prefixIcon: Icon(Icons.phone_android),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_publicKey == null) ...[
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _busy ? null : _initializeNewKey,
                        icon: const Icon(Icons.vpn_key),
                        label: const Text('إنشاء مفتاح توقيع جديد لرقيب'),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'ينشأ المفتاح مرة واحدة ويحفظ في التخزين الآمن على هذا الهاتف. لا تحذف التطبيق أو بياناته، ولا تنتقل إلى هاتف آخر قبل إنشاء النسخة الاحتياطية المشفّرة.',
                        style: TextStyle(fontSize: 12, color: Colors.deepOrange),
                      ),
                    ],
                    if (_publicKey != null && !_backupConfirmed) ...[
                      const SizedBox(height: 14),
                      TextField(
                        controller: _backupPasswordController,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'كلمة مرور النسخة الاحتياطية (8 أحرف على الأقل)',
                          prefixIcon: Icon(Icons.lock_outline),
                        ),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.tonalIcon(
                        onPressed: _busy ? null : _createEncryptedBackup,
                        icon: const Icon(Icons.enhanced_encryption),
                        label: const Text('حفظ نسخة احتياطية مشفّرة للمفتاح'),
                      ),
                    ],
                    if (_publicKey != null && _backupConfirmed)
                      const Text(
                        'تم تجهيز النسخة الاحتياطية المشفّرة. إصدار التجارب سيبقى معطلاً حتى تحديث تطبيق رقيب بالمفتاح العام الجديد.',
                        style: TextStyle(color: Colors.green, fontWeight: FontWeight.w600),
                      ),
                    FilledButton.icon(
                      onPressed: _busy ? null : _makePermanent,
                      icon: const Icon(Icons.workspace_premium),
                      label: const Text('توليد مفتاح دائم لرقيب STUG'),
                    ),
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: _busy || !_trialSigningKeyMatches ? null : _makeTrial,
                      icon: const Icon(Icons.timer_outlined),
                      label: const Text('إصدار تجربة رقيب لمدة 10 أيام'),
                    ),
                    if (_generatedKey != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEAF2FF),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFF9BBBE8)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'مفتاح رقيب الناتج',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            SelectableText(
                              _generatedKey!,
                              textAlign: TextAlign.center,
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.3,
                              ),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: () => _copy(_generatedKey!, 'مفتاح رقيب'),
                              icon: const Icon(Icons.copy),
                              label: const Text('نسخ المفتاح'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'التحقق من مفتاح التوقيع',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _publicKey == null
                          ? (_signingKeyStatusError ?? 'لم يُنشأ مفتاح توقيع رقيب الجديد بعد.')
                          : _trialSigningKeyMatches
                              ? 'المفتاح العام مطابق للنسخة المحدّثة من تطبيق رقيب.'
                              : _backupConfirmed
                                  ? 'المفتاح الجديد محفوظ والنسخة الاحتياطية جاهزة؛ انتظار تحديث تطبيق رقيب بالمفتاح العام.'
                                  : 'المفتاح الجديد مهيأ؛ أنشئ نسخة احتياطية مشفّرة قبل المتابعة.',
                      style: TextStyle(
                        color: _publicKey == null
                            ? Colors.blueGrey
                            : _trialSigningKeyMatches
                                ? Colors.green.shade800
                                : Colors.orange.shade800,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SelectableText(
                      _publicKey ?? '...',
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                    ),
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed: _publicKey == null
                          ? null
                          : () => _copy(_publicKey!, 'مفتاح التوقيع العام'),
                      icon: const Icon(Icons.copy),
                      label: const Text('نسخ المفتاح العام'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            LicenseHistorySection(
              key: ValueKey('raqeeb-$_generatedKey'),
              registry: _registry,
              generator: _generator,
              title: 'سجل مفاتيح رقيب السابقة',
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(_error!, style: TextStyle(color: Colors.red.shade900)),
              ),
            ],
            if (_busy)
              const Padding(
                padding: EdgeInsets.all(18),
                child: Center(child: CircularProgressIndicator()),
              ),
            const SizedBox(height: 10),
            const Text(
              'مفاتيح هذا القسم وسجل التجارب مستقلان عن كنترول الأتمتة. وتُحفظ بيانات القسمين معاً في النسخة الاحتياطية المشفّرة.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: Colors.blueGrey),
            ),
          ],
        ),
      ),
    );
  }
}
