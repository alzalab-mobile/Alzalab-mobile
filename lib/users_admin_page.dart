import 'package:flutter/material.dart';

import 'app_state.dart' show can;
import 'brand_tabs.dart';
import 'permissions_page.dart';
import 'registrations_page.dart';
import 'salaries_page.dart';
import 'users_page.dart';

/// «إدارة المستخدمين»: طلبات التسجيل + صلاحيات المستخدمين + إدارة المستخدمين
/// في صفحة واحدة بثلاثة تبويبات.
class UsersAdminPage extends StatelessWidget {
  final bool isManager;
  final int pendingRegs;
  const UsersAdminPage(
      {super.key, required this.isManager, this.pendingRegs = 0});

  @override
  Widget build(BuildContext context) {
    final labels = <String>[];
    final icons = <IconData>[];
    final views = <Widget>[];
    var usersIndex = 0;

    if (can('manage_users')) {
      labels.add(pendingRegs > 0 ? 'التسجيل ($pendingRegs)' : 'التسجيل');
      icons.add(Icons.how_to_reg_outlined);
      views.add(const RegistrationsPage(embedded: true));
    }
    if (isManager) {
      labels.add('الصلاحيات');
      icons.add(Icons.admin_panel_settings_outlined);
      views.add(const PermissionsPage(embedded: true));
    }
    if (can('manage_users')) {
      usersIndex = views.length;
      labels.add('المستخدمون');
      icons.add(Icons.group_outlined);
      views.add(const UsersPage(embedded: true));
    }

    if (can('salaries_manage')) {
      labels.add('الرواتب');
      icons.add(Icons.payments_outlined);
      views.add(const SalariesPage(embedded: true));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('إدارة المستخدمين')),
      body: views.isEmpty
          ? const Center(child: Text('ليست لديك صلاحية لهذه الصفحة'))
          : BrandSegmentedTabs(
              // تُفتح على «التسجيل» إن وُجدت طلبات جديدة، وإلا على «المستخدمون»
              initialIndex: pendingRegs > 0 ? 0 : usersIndex,
              labels: labels,
              icons: icons,
              views: views,
            ),
    );
  }
}
