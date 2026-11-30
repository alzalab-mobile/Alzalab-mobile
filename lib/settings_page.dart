import 'package:flutter/material.dart';

import 'main.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  Future<void> _forget(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('نسيان بيانات الدخول'),
        content: const Text(
          'سيتم حذف رقم الجوال وكلمة المرور المحفوظين على هذا الجهاز.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await secureStorage.deleteAll();
    } catch (_) {}
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حذف البيانات المحفوظة')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            child: ListTile(
              leading: const Icon(Icons.lock_reset_outlined),
              title: const Text('نسيان بيانات الدخول المحفوظة'),
              subtitle: const Text('يلغي خيار «تذكرني» على هذا الجهاز'),
              onTap: () => _forget(context),
            ),
          ),
        ],
      ),
    );
  }
}
