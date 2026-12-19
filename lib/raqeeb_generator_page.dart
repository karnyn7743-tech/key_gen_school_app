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
  final _deviceController = TextEditingController();
  final _registry = RegistryService(namespace: 'raqeeb');
  final _generator = LicenseGeneratorService();

  String? _generatedKey;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _deviceController.dispose();
    super.dispose();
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
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _makePermanent() => _run(() async {
        final id = _deviceController.text.trim();
        if (id.isEmpty) throw Exception('أدخل معرّف جهاز رقيب أولاً.');
        final code = _generator.generatePermanentCode(id);
        await _registry.addPermanent(
          deviceId: id,
          code: code,
          createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        );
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
      appBar: AppBar(title: const Text('مفاتيح التفعيل الدائمة - رقيب')),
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
                            'إصدار المفاتيح الدائمة لأجهزة رقيب',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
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
            LicenseHistorySection(
              key: ValueKey('raqeeb-$_generatedKey'),
              registry: _registry,
              generator: _generator,
              title: 'سجل المفاتيح الدائمة لرقيب',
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
              'هذه الشاشة مخصصة للمفاتيح الدائمة فقط. مفاتيح التجربة تصدر من الأداة المستقلة المخصصة لها.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: Colors.blueGrey),
            ),
          ],
        ),
      ),
    );
  }
}
