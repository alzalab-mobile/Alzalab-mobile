import 'package:flutter/material.dart';

import 'app_state.dart';
import 'brand.dart';
<<<<<<< HEAD
=======
import 'salaries_page.dart';
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
import 'staff_entries_page.dart';
import 'staff_schedule_page.dart';
import 'users_admin_page.dart';

/// هل يملك المستخدم ما يخوّله دخول «إدارة الموظفين»؟
bool canOpenEmployeesHub() =>
    can('manage_users') ||
    can('salaries_manage') ||
    can('entries_add') ||
    can('entries_journal') ||
    can('entries_view_all');

/// «إدارة الموظفين»: نقطة دخول واحدة لكل ما يخص المستخدمين والموظفين.
class EmployeesHubPage extends StatelessWidget {
  final String role;
  const EmployeesHubPage({super.key, required this.role});

  void _go(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  Widget _tile(BuildContext context, IconData icon, String title, String sub,
      Widget page) {
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
              color: brandDark, borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: brandGold),
        ),
        title: Text(title,
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900)),
        subtitle: Text(sub, style: const TextStyle(fontSize: 12)),
        trailing: const Icon(Icons.chevron_left),
        onTap: () => _go(context, page),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isManager = role == 'manager';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: brandBg,
        appBar: AppBar(
          backgroundColor: brandDark,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: Colors.white),
          title: const Text('إدارة الموظفين',
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Colors.white)),
        ),
        body: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (can('manage_users') || isManager)
              _tile(
                  context,
                  Icons.group_outlined,
                  'المستخدمون والتسجيل والصلاحيات',
                  'طلبات التسجيل • الصلاحيات • بيانات المستخدمين',
                  UsersAdminPage(isManager: isManager)),
<<<<<<< HEAD
            if (can('salaries_manage') || can('entries_journal'))
              _tile(
                  context,
                  Icons.payments_outlined,
                  'الرواتب والسلف',
                  'الراتب وخطة الأقساط • إنزال قسط الآن • سلفة طارئة • تراجع',
                  const StaffSchedulePage()),
            if (can('entries_view_all') ||
                can('entries_add') ||
                can('entries_journal'))
              _tile(
                  context,
                  Icons.receipt_long_outlined,
                  'قيود الموظفين',
                  'إضافة قيد (إضافي • خصم • قيد • نقل) لموظف أو عدة موظفين • عرض القيود وتأكيدها ✓',
                  const StaffEntriesPage()),
=======
            if (can('salaries_manage'))
              _tile(context, Icons.payments_outlined, 'الرواتب',
                  'تحديد الراتب الشهري لكل موظف', const SalariesPage()),
            if (can('salaries_manage') || can('entries_journal'))
              _tile(
                  context,
                  Icons.event_repeat_outlined,
                  'جدولة الرواتب والسلف',
                  'عدد الأقساط ومواعيد الإنزال • إنزال قسط الآن',
                  const StaffSchedulePage()),
            if (can('entries_add') || can('entries_journal'))
              _tile(
                  context,
                  Icons.post_add_outlined,
                  'إضافة قيد لموظف',
                  'إضافي • خصم • قسط سلفة • قيد عادي ونقل بين الحسابات',
                  const AddStaffEntryPage()),
            if (can('entries_view_all'))
              _tile(context, Icons.receipt_long_outlined, 'قيود الموظفين',
                  'كل القيود مع تأكيد القيد المحاسبي ✓', const StaffEntriesPage()),
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
          ],
        ),
      ),
    );
  }
}
