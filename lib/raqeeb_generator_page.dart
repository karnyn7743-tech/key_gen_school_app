import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'license_history_section.dart';
import 'services/license_generator_service.dart';
import 'services/registry_service.dart';

class RaqeebGeneratorPage extends StatefulWidget {
  const RaqeebGeneratorPage({super.key});

  @override
  State<RaqeebGeneratorPage> createState() => _RaqeebGeneratorPageState();
}

class _RaqeebGeneratorPageState extends State<RaqeebGeneratorPage> {
  // يجب أن يطابق المفتاح العام المثبت داخل تطبيق رقيب.
  static const String _raqeebExpectedPublicKey =
      'EtXGQQsylTZwTs1ZBsQxhPujIzjKDrDZQUpvNltTKlU';

  final _deviceController = TextEditingController();
  final _registry = RegistryService(namespace: 'raqeeb');
  late final _generator = LicenseGeneratorService(registry: _registry);

  String? _generatedKey;
  String? _error;
  String? _publicKey;
  String? _signingKeyStatusError;
  int _registeredDevices = 0;
  bool _busy = false;

  bool get _trialSigningKeyMatches =>
      _publicKey == _raqeebExpectedPublicKey;

  @override
  void initState() {
    super.initState();
    _refreshStatus();
  }

  @override
  void dispose() {
    _deviceController.dispose();
    super.dispose();
  }

  Future<void> _refreshStatus() async {
    try {
      final count = await _registry.count();
      final publicKey = await _generator.getPublicKey();
      if (!mounted) return;
      setState(() {
        _registeredDevices = count;
        _publicKey = publicKey;
        _signingKeyStatusError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _publicKey = null;
        _signingKeyStatusError = e.toString();
        _error = 'تعذر تهيئة مفاتيح رقيب: $e';
      });
    }
  }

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
        if (!_trialSigningKeyMatches) {
          throw Exception(
            'مفتاح التوقيع الحالي لا يطابق المفتاح العام المثبت في تطبيق رقيب. '
            'لا يمكن إصدار مفتاح تجربة قبل استعادة النسخة الاحتياطية الصحيحة لمولّد المفاتيح.',
          );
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
                          ? (_signingKeyStatusError ?? 'جارٍ قراءة مفتاح التوقيع...')
                          : _trialSigningKeyMatches
                              ? 'مفتاح التوقيع متوافق مع تطبيق رقيب.'
                              : 'تحذير: مفتاح التوقيع لا يطابق تطبيق رقيب؛ تم تعطيل إصدار مفاتيح التجربة.',
                      style: TextStyle(
                        color: _publicKey == null
                            ? Colors.blueGrey
                            : _trialSigningKeyMatches
                                ? Colors.green.shade800
                                : Colors.red.shade800,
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
