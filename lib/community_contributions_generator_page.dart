import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'services/community_license_issuer_service.dart';

class CommunityContributionsGeneratorPage extends StatefulWidget {
  const CommunityContributionsGeneratorPage({super.key});
  @override
  State<CommunityContributionsGeneratorPage> createState() => _CommunityContributionsGeneratorPageState();
}

class _CommunityContributionsGeneratorPageState extends State<CommunityContributionsGeneratorPage> {
  final _service = CommunityLicenseIssuerService();
  final _keyId = TextEditingController(text: 'community-contributions-issuer-2026');
  final _licenseId = TextEditingController();
  final _institutionId = TextEditingController();
  final _installationId = TextEditingController();

  static const _roleLabels = <String, String>{
    'admin': 'مدير النظام', 'accountant': 'المحاسب', 'data_entry': 'مدخل البيانات',
    'auditor': 'المراجع', 'custom': 'الصلاحيات المخصصة',
  };
  static const _permissionLabels = <String, String>{
    'users.manage': 'إدارة حسابات المستخدمين',
    'students.view': 'عرض بيانات الطلاب',
    'students.manage': 'إضافة وتعديل بيانات الطلاب',
    'payments.view': 'عرض سندات القبض',
    'payments.manage': 'تسجيل وإدارة سندات القبض',
    'sponsorship.manage': 'إدارة الكفالات',
    'expenses.view': 'عرض المصروفات',
    'expenses.manage': 'إدارة المصروفات والتحويلات',
    'staff_finance.manage': 'إدارة مستحقات العاملين والسلف',
    'reports.view': 'عرض التقارير',
    'financial.close': 'إقفال الأشهر المالية',
    'financial.reopen': 'إعادة فتح الأشهر المقفلة',
    'settings.manage': 'إدارة إعدادات النظام',
  };

  final Set<String> _roles = {'admin'};
  final Set<String> _permissions = CommunityLicenseIssuerService.permissions.toSet();
  DateTime? _expiresAt;
  bool _allowAdditionalAdmins = false;
  bool _busy = false;
  String? _publicKey;
  String? _generatedEnvelope;
  String? _error;
  List<Map<String, dynamic>> _history = [];

  @override
  void initState() {
    super.initState();
    _licenseId.text = 'CC-${DateTime.now().millisecondsSinceEpoch}';
    _load();
  }

  @override
  void dispose() {
    _keyId.dispose();
    _licenseId.dispose();
    _institutionId.dispose();
    _installationId.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final publicKey = await _service.getPublicKey();
      final history = await _service.readAllLicenses();
      if (!mounted) return;
      setState(() {
        _publicKey = publicKey;
        _history = history.reversed.toList();
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _copy(String value, String label) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم نسخ $label')));
  }

  Future<void> _issue() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; _generatedEnvelope = null; });
    try {
      final envelope = await _service.issueLicense(
        keyId: _keyId.text,
        licenseId: _licenseId.text,
        institutionId: _institutionId.text,
        installationId: _installationId.text,
        allowedRoles: _roles,
        permissionCeiling: _permissions,
        expiresAt: _expiresAt == null ? null :
            DateTime(_expiresAt!.year, _expiresAt!.month, _expiresAt!.day, 23, 59, 59),
        allowAdditionalAdmins: _allowAdditionalAdmins,
      );
      final history = await _service.readAllLicenses();
      if (!mounted) return;
      setState(() {
        _generatedEnvelope = const JsonEncoder.withIndent('  ').convert(jsonDecode(envelope));
        _history = history.reversed.toList();
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareEnvelope(String envelope, String licenseId) async {
    final dir = await getTemporaryDirectory();
    final safeId = licenseId.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    final file = File('${dir.path}/$safeId.license');
    await file.writeAsString(envelope, flush: true);
    await Share.shareXFiles([XFile(file.path)], text: 'ترخيص تطبيق المساهمات المجتمعية. لا تعدّل محتوى الملف.');
  }

  Future<void> _chooseExpiry() async {
    final now = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: _expiresAt ?? now.add(const Duration(days: 365)),
      firstDate: now,
      lastDate: DateTime(now.year + 20),
      helpText: 'تاريخ انتهاء الترخيص',
      cancelText: 'إلغاء',
      confirmText: 'اعتماد',
    );
    if (selected != null) setState(() => _expiresAt = selected);
  }

  Widget _section(String title, List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ...children,
      ]),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('مفاتيح المساهمات المجتمعية')),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(14), children: [
        _section('مفتاح التوقيع العام', [
          const Text('هذا المفتاح يُضمّن في نسخة تطبيق المساهمات المجتمعية للتحقق من ملفات الترخيص. المفتاح الخاص يبقى في التخزين الآمن، ولا يُصدّر إلا داخل النسخة الاحتياطية المشفّرة.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
          const SizedBox(height: 8),
          SelectableText(_publicKey ?? 'جارٍ إنشاء مفتاح التوقيع...', textDirection: TextDirection.ltr, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          OutlinedButton.icon(onPressed: _publicKey == null ? null : () => _copy(_publicKey!, 'المفتاح العام'), icon: const Icon(Icons.copy), label: const Text('نسخ المفتاح العام')),
          const Text('احتفظ بنسخة احتياطية مشفّرة للمولّد. لا تحذف بيانات التطبيق ولا تنشئ مفتاحاً جديداً بعد إصدار تراخيص إنتاجية.', style: TextStyle(color: Colors.redAccent, fontSize: 12)),
        ]),
        _section('بيانات الترخيص والجهاز', [
          TextField(controller: _keyId, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'معرّف مفتاح التوقيع keyId')),
          const SizedBox(height: 10),
          TextField(controller: _licenseId, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'معرّف الترخيص licenseId')),
          const SizedBox(height: 10),
          TextField(controller: _institutionId, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'معرّف المدرسة / المؤسسة institutionId')),
          const SizedBox(height: 10),
          TextField(controller: _installationId, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'معرّف تثبيت التطبيق installationId', helperText: 'انسخه من شاشة تفعيل تطبيق المساهمات المجتمعية في هاتف المستفيد.')),
          const SizedBox(height: 10),
          Row(children: [
            const Expanded(child: Text('انتهاء الترخيص')),
            Text(_expiresAt == null ? 'دون تاريخ انتهاء' : '${_expiresAt!.year}-${_expiresAt!.month.toString().padLeft(2, '0')}-${_expiresAt!.day.toString().padLeft(2, '0')}'),
            IconButton(onPressed: _chooseExpiry, icon: const Icon(Icons.calendar_month)),
            IconButton(tooltip: 'إزالة تاريخ الانتهاء', onPressed: () => setState(() => _expiresAt = null), icon: const Icon(Icons.clear)),
          ]),
        ]),
        _section('الأدوار المسموح بها', [
          const Text('هذه هي الأدوار الحالية نفسها في التطبيق؛ الترخيص يحدد الأدوار التي يمكن استخدامها ولا يغيّر صلاحياتها الافتراضية.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
          ..._roleLabels.entries.map((entry) => CheckboxListTile(
            dense: true, contentPadding: EdgeInsets.zero, title: Text(entry.value),
            value: _roles.contains(entry.key),
            onChanged: (value) => setState(() { if (value == true) { _roles.add(entry.key); } else { _roles.remove(entry.key); } }),
          )),
        ]),
        _section('سقف الصلاحيات', [
          const Text('الصلاحيات الفعلية للمستخدم تبقى محكومة بدوره وصلاحيات حسابه، ولا تتجاوز هذه القائمة.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
          ..._permissionLabels.entries.map((entry) => CheckboxListTile(
            dense: true, contentPadding: EdgeInsets.zero, title: Text(entry.value),
            value: _permissions.contains(entry.key),
            onChanged: (value) => setState(() { if (value == true) { _permissions.add(entry.key); } else { _permissions.remove(entry.key); } }),
          )),
        ]),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('السماح بإنشاء مدير إضافي'), subtitle: const Text('يظل إنشاء المدير الإضافي خاضعاً لفحص الصلاحية والترخيص داخل التطبيق.'), value: _allowAdditionalAdmins, onChanged: (value) => setState(() => _allowAdditionalAdmins = value)),
        FilledButton.icon(onPressed: _busy ? null : _issue, icon: const Icon(Icons.verified), label: const Text('إصدار ملف الترخيص الموقّع')),
        if (_busy) const Padding(padding: EdgeInsets.all(14), child: Center(child: CircularProgressIndicator())),
        if (_generatedEnvelope != null) _section('ملف الترخيص الناتج', [
          SelectableText(_generatedEnvelope!, textDirection: TextDirection.ltr, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          OutlinedButton.icon(onPressed: () => _copy(_generatedEnvelope!, 'ملف الترخيص'), icon: const Icon(Icons.copy), label: const Text('نسخ محتوى الترخيص')),
          OutlinedButton.icon(onPressed: () => _shareEnvelope(_generatedEnvelope!, _licenseId.text.trim()), icon: const Icon(Icons.file_download_outlined), label: const Text('مشاركة / حفظ ملف .license')),
        ]),
        if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(_error!, style: TextStyle(color: Colors.red.shade900))),
        _section('سجل تراخيص المساهمات المجتمعية', [
          if (_history.isEmpty) const Text('لا توجد تراخيص صادرة حتى الآن.'),
          ..._history.map((record) => ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(record['licenseId']?.toString() ?? ''),
            subtitle: Text('المؤسسة: ${record['institutionId']}\nالتثبيت: ${record['installationId']}', textDirection: TextDirection.ltr),
            trailing: IconButton(tooltip: 'نسخ ملف الترخيص', icon: const Icon(Icons.copy), onPressed: () => _copy(record['envelope'] as String, 'ملف الترخيص')),
          )),
          OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('تحديث السجل')),
        ]),
      ])),
    );
  }
}
