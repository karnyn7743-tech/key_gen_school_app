import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'services/license_generator_service.dart';
import 'services/registry_service.dart';

class LicenseHistorySection extends StatefulWidget {
  final RegistryService? registry;
  final LicenseGeneratorService? generator;
  final String title;

  const LicenseHistorySection({
    super.key,
    this.registry,
    this.generator,
    this.title = 'سجل مفاتيح التفعيل السابقة',
  });

  @override
  State<LicenseHistorySection> createState() => _LicenseHistorySectionState();
}

class _LicenseHistorySectionState extends State<LicenseHistorySection> {
  late final RegistryService _registry = widget.registry ?? RegistryService();
  late final LicenseGeneratorService _generator =
      widget.generator ?? LicenseGeneratorService();
  final _legacyDeviceController = TextEditingController();
  List<Map<String, dynamic>> _permanent = [];
  bool _loading = true;
  String? _error;

  @override
  void dispose() {
    _legacyDeviceController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final permanent = await _registry.readPermanentAll();
      if (!mounted) return;
      setState(() {
        _permanent = permanent.reversed.toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم نسخ المفتاح')),
    );
  }

  Future<void> _copyAll() async {
    final keys = <String>[];
    for (final record in _permanent) {
      final code = record['code'];
      if (code is String && code.isNotEmpty) keys.add(code);
    }
    if (keys.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا توجد مفاتيح محفوظة لنسخها')),
      );
      return;
    }
    await _copy(keys.join('\n'));
  }

  Future<void> _restorePermanentFromDeviceId() async {
    final id = _legacyDeviceController.text.trim();
    if (id.isEmpty) return;
    try {
      final code = _generator.generatePermanentCode(id);
      await _registry.addPermanent(
        deviceId: id,
        code: code,
        createdAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      );
      _legacyDeviceController.clear();
      await _load();
      await _copy(code);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر استعادة المفتاح الدائم: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('سجل مفاتيح التفعيل الدائمة السابقة',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                ),
                IconButton(
                  tooltip: 'تحديث السجل',
                  onPressed: _loading ? null : _load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            const Text(
              'تُحفظ المفاتيح الدائمة الجديدة تلقائياً، ويمكنك إعادة توليد مفتاح دائم قديم من معرّف الجهاز.',
              style: TextStyle(color: Colors.blueGrey, fontSize: 12),
            ),
            const SizedBox(height: 10),
            if (_loading) const Center(child: CircularProgressIndicator()),
            if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
            if (!_loading && _error == null) ...[
              Text('المفاتيح الدائمة: ${_permanent.length}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              const Text('استعادة مفتاح دائم قديم من معرّف الجهاز',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              TextField(
                controller: _legacyDeviceController,
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.center,
                decoration: const InputDecoration(
                  hintText: 'أدخل Device ID القديم',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: _restorePermanentFromDeviceId,
                icon: const Icon(Icons.restore),
                label: const Text('إعادة توليد المفتاح الدائم ونسخه'),
              ),
              const Divider(height: 20),
              if (_permanent.isEmpty)
                const Text('لا توجد مفاتيح دائمة مسجلة حتى الآن.'),
              ..._permanent.map((record) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.workspace_premium),
                    title: Text('دائم — ${record['deviceId'] ?? ''}',
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontSize: 13)),
                    subtitle: SelectableText(record['code']?.toString() ?? '',
                        textDirection: TextDirection.ltr),
                    trailing: IconButton(
                      tooltip: 'نسخ المفتاح',
                      icon: const Icon(Icons.copy),
                      onPressed: () => _copy(record['code'].toString()),
                    ),
                  )),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _permanent.isEmpty ? null : _copyAll,
                icon: const Icon(Icons.copy_all),
                label: const Text('نسخ جميع المفاتيح الدائمة'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
