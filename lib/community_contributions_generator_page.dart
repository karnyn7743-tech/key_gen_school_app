import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'services/license_generator_service.dart';
import 'services/backup_service.dart';

class CommunityContributionsGeneratorPage extends StatefulWidget {
  const CommunityContributionsGeneratorPage({super.key});

  @override
  State<CommunityContributionsGeneratorPage> createState() =>
      _CommunityContributionsGeneratorPageState();
}

class _CommunityContributionsGeneratorPageState
    extends State<CommunityContributionsGeneratorPage> {
  final _generator = LicenseGeneratorService();
  final _backup = BackupService();
  final _backupPassword = TextEditingController();
  final _licenseId = TextEditingController();
  final _institutionId = TextEditingController();
  final _installationId = TextEditingController();

  static const _roles = <String, String>{
    'admin': 'مدير النظام',
    'accountant': 'محاسب',
    'data_entry': 'مدخل بيانات',
    'auditor': 'مراجع',
    'custom': 'مستخدم مخصص',
  };

  static const _permissions = <String, String>{
    'users.manage': 'إدارة المستخدمين',
    'students.view': 'عرض بيانات الطلاب',
    'students.manage': 'إدارة بيانات الطلاب',
    'payments.view': 'عرض سندات القبض',
    'payments.manage': 'إدارة سندات القبض',
    'sponsorship.manage': 'إدارة الكفالات',
    'expenses.view': 'عرض المصروفات',
    'expenses.manage': 'إدارة المصروفات والتحويلات',
    'staff_finance.manage': 'إدارة مستحقات العاملين',
    'reports.view': 'عرض التقارير',
    'financial.close': 'إقفال الأشهر المالية',
    'financial.reopen': 'إعادة فتح الأشهر المالية',
    'settings.manage': 'إدارة الإعدادات',
  };

  final Set<String> _selectedRoles = {'admin'};
  final Set<String> _selectedPermissions = Set<String>.from(_permissions.keys);
  DateTime? _expiresAt;
  bool _allowAdditionalAdmins = false;
  bool _busy = false;
  String? _publicKey;
  String? _licenseText;
  String? _error;

  bool get _keyMatches => _publicKey ==
      LicenseGeneratorService.communityContributionsExpectedPublicKey;

  @override
  void initState() {
    super.initState();
    _licenseId.text = 'CC-${DateTime.now().millisecondsSinceEpoch}';
    _loadPublicKey();
  }

  @override
  void dispose() {
    _licenseId.dispose();
    _institutionId.dispose();
    _installationId.dispose();
    _backupPassword.dispose();
    super.dispose();
  }

  Future<void> _loadPublicKey() async {
    try {
      final value = await _generator.getExistingPublicKey();
      if (mounted) setState(() => _publicKey = value);
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذر قراءة مفتاح التوقيع: $e');
    }
  }

  Future<void> _restoreMatchingBackup() async {
    if (_busy) return;
    final password = _backupPassword.text;
    if (password.length < 8) {
      setState(() => _error = 'أدخل كلمة مرور النسخة الاحتياطية (8 أحرف على الأقل).');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _licenseText = null;
    });
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final picked = result.files.single;
      final content = picked.bytes != null
          ? utf8.decode(picked.bytes!)
          : await File(picked.path!).readAsString();
      await _backup.restoreEncryptedBackup(
        content,
        password,
        requireCommunityContributionsKey: true,
      );
      final restoredPublicKey = await _generator.getExistingPublicKey();
      if (mounted) {
        setState(() {
          _publicKey = restoredPublicKey;
          _error = restoredPublicKey == LicenseGeneratorService.communityContributionsExpectedPublicKey
              ? null
              : 'لم يتم العثور بعد الاستعادة على المفتاح العام المعتمد.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseExpiry() async {
    final now = DateTime.now();
    final value = await showDatePicker(
      context: context,
      initialDate: _expiresAt ?? now.add(const Duration(days: 365)),
      firstDate: now,
      lastDate: DateTime(now.year + 30),
      helpText: 'حدد آخر يوم لصلاحية الترخيص',
      cancelText: 'إلغاء',
      confirmText: 'اعتماد التاريخ',
    );
    if (!mounted || value == null) return;
    setState(() => _expiresAt = value);
  }

  Future<void> _generate() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _licenseText = null;
    });
    try {
      if (!_keyMatches) {
        throw StateError('مفتاح التوقيع لا يطابق المفتاح العام المثبت في تطبيق المساهمات المجتمعية. لا تصدر ترخيصاً بهذا المفتاح.');
      }
      if (_licenseId.text.trim().isEmpty ||
          _institutionId.text.trim().isEmpty ||
          _installationId.text.trim().isEmpty) {
        throw ArgumentError('أدخل معرّف الترخيص ومعرّف المدرسة ومعرّف تثبيت التطبيق.');
      }
      if (_selectedRoles.isEmpty) {
        throw ArgumentError('اختر دوراً واحداً على الأقل.');
      }
      final json = await _generator.generateCommunityContributionsLicense(
        licenseId: _licenseId.text.trim(),
        institutionId: _institutionId.text.trim(),
        installationId: _installationId.text.trim(),
        allowedRoles: _selectedRoles.toList()..sort(),
        permissionCeiling: _selectedPermissions.toList()..sort(),
        issuedAt: DateTime.now().toUtc(),
        expiresAt: _expiresAt == null
            ? null
            : DateTime(_expiresAt!.year, _expiresAt!.month, _expiresAt!.day, 23, 59, 59).toUtc(),
        allowAdditionalAdmins: _allowAdditionalAdmins,
      );
      final formatted = const JsonEncoder.withIndent('  ').convert(jsonDecode(json));
      if (mounted) setState(() => _licenseText = formatted);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyLicense() async {
    final value = _licenseText;
    if (value == null) return;
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم نسخ ملف الترخيص الموقّع.')),
    );
  }

  Future<void> _shareLicenseFile() async {
    final value = _licenseText;
    if (value == null) return;
    final safeId = _licenseId.text.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/community_contributions_${safeId.isEmpty ? 'license' : safeId}.license');
    await file.writeAsString(value, flush: true);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/json')],
      text: 'ملف ترخيص تطبيق المساهمات المجتمعية. احتفظ به في مكان آمن.',
    );
  }

  Widget _sectionTitle(String title) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 6),
        child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تراخيص المساهمات المجتمعية')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('مفتاح التوقيع المعتمد', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    SelectableText(_publicKey ?? 'جارٍ قراءة المفتاح...', textDirection: TextDirection.ltr),
                    const SizedBox(height: 8),
                    Text(
                      _publicKey == null
                          ? 'لا يوجد مفتاح محفوظ على هذا الجهاز. الإصدار والنسخ الاحتياطي متوقفان حتى استعادة النسخة الأصلية؛ لن يتم إنشاء مفتاح بديل.'
                          : _keyMatches
                              ? 'المفتاح مطابق للتطبيق ويمكن إصدار التراخيص.'
                              : 'المفتاح غير مطابق. تم تعطيل الإصدار حتى استعادة المفتاح الصحيح.',
                      style: TextStyle(
                        color: _publicKey == null ? Colors.red.shade800 : _keyMatches ? Colors.green.shade800 : Colors.red.shade800,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'استعادة مفتاح التوقيع المعتمد',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'إذا كان المفتاح غير موجود أو غير مطابق، استعد النسخة الاحتياطية المشفّرة التي تحتوي على المفتاح العام المعتمد أعلاه. لن يُنشأ مفتاح بديل، ولن تُستعاد السجلات إذا كان مفتاح النسخة غير مطابق.',
                      style: TextStyle(fontSize: 12, color: Colors.blueGrey),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _backupPassword,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'كلمة مرور النسخة الاحتياطية',
                        prefixIcon: Icon(Icons.lock_outline),
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _restoreMatchingBackup,
                      icon: const Icon(Icons.settings_backup_restore),
                      label: const Text('استعادة نسخة احتياطية والتحقق من المفتاح'),
                    ),
                  ],
                ),
              ),
            ),
            _sectionTitle('المعرّفات الأربعة'),
            TextField(
              controller: _licenseId,
              decoration: const InputDecoration(labelText: 'معرّف الترخيص'),
              textDirection: TextDirection.ltr,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _institutionId,
              decoration: const InputDecoration(labelText: 'معرّف المدرسة'),
              textDirection: TextDirection.ltr,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _installationId,
              decoration: const InputDecoration(labelText: 'معرّف تثبيت التطبيق'),
              textDirection: TextDirection.ltr,
            ),
            const SizedBox(height: 8),
            const Text(
              'معرّف مفتاح التوقيع ثابت: ${LicenseGeneratorService.communityContributionsKeyId}',
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 12, color: Colors.blueGrey),
            ),
            _sectionTitle('الأدوار المسموح بها'),
            ..._roles.entries.map((entry) => CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.value),
                  value: _selectedRoles.contains(entry.key),
                  onChanged: (value) => setState(() {
                    if (value == true) {
                      _selectedRoles.add(entry.key);
                    } else {
                      _selectedRoles.remove(entry.key);
                      if (entry.key == 'admin') _allowAdditionalAdmins = false;
                    }
                  }),
                )),
            _sectionTitle('سقف الصلاحيات'),
            const Text('الصلاحيات التي يسمح الترخيص بمنحها للحسابات. لا تتجاوز الصلاحيات الافتراضية للدور.'),
            ..._permissions.entries.map((entry) => CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.value),
                  subtitle: Text(entry.key, textDirection: TextDirection.ltr),
                  value: _selectedPermissions.contains(entry.key),
                  onChanged: (value) => setState(() {
                    if (value == true) {
                      _selectedPermissions.add(entry.key);
                    } else {
                      _selectedPermissions.remove(entry.key);
                    }
                  }),
                )),
            _sectionTitle('مدة الترخيص وإدارة المديرين'),
            OutlinedButton.icon(
              onPressed: _chooseExpiry,
              icon: const Icon(Icons.calendar_month),
              label: Text(_expiresAt == null
                  ? 'ترخيص دائم (دون تاريخ انتهاء)'
                  : 'ينتهي في ${_expiresAt!.year}-${_expiresAt!.month.toString().padLeft(2, '0')}-${_expiresAt!.day.toString().padLeft(2, '0')}'),
            ),
            if (_expiresAt != null)
              TextButton(
                onPressed: () => setState(() => _expiresAt = null),
                child: const Text('إزالة تاريخ الانتهاء وجعل الترخيص دائماً'),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('السماح بإنشاء مديرين إضافيين'),
              value: _allowAdditionalAdmins,
              onChanged: _selectedRoles.contains('admin')
                  ? (value) => setState(() => _allowAdditionalAdmins = value)
                  : null,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy || !_keyMatches ? null : _generate,
              icon: const Icon(Icons.verified),
              label: const Text('توليد ملف الترخيص الموقّع'),
            ),
            if (_busy) const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
            if (_licenseText != null) ...[
              _sectionTitle('ملف الترخيص الناتج'),
              SelectableText(
                _licenseText!,
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _copyLicense,
                icon: const Icon(Icons.copy),
                label: const Text('نسخ محتوى الترخيص'),
              ),
              OutlinedButton.icon(
                onPressed: _shareLicenseFile,
                icon: const Icon(Icons.save_alt),
                label: const Text('مشاركة / حفظ ملف الترخيص'),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: Colors.red.shade800)),
            ],
          ],
        ),
      ),
    );
  }
}
