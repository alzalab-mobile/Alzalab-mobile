import 'package:package_info_plus/package_info_plus.dart';
import 'update_service.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'app_state.dart' show can;
import 'helper_page.dart';
import 'logo_data.dart';
import 'main.dart';
import 'register_page.dart' show passwordRegex, passwordRule;
import 'salaries_page.dart';
import 'staff_entries_page.dart';
import 'statement_page.dart';
import 'suggestions_page.dart';
import 'users_admin_page.dart';

const developerName = 'علي الزلب';


Widget userAvatar(String? b64, String name, {double radius = 28}) {
  if (b64 != null && b64.isNotEmpty) {
    try {
      return CircleAvatar(
        radius: radius,
        backgroundImage: MemoryImage(base64Decode(b64)),
      );
    } catch (_) {}
  }
  return CircleAvatar(
    radius: radius,
    backgroundColor: const Color(0xFFCCE7E3),
    child: Text(
      name.trim().isEmpty ? '؟' : name.trim()[0],
      style: TextStyle(
        fontSize: radius * 0.8,
        fontWeight: FontWeight.bold,
        color: const Color(0xFF9A7818),
      ),
    ),
  );
}

String errText(Object e) {
  final s = e.toString();
  if (s.contains('phone already registered')) return 'رقم الجوال مسجّل مسبقاً';
  if (s.contains('password must be')) {
    return 'كلمة المرور: $passwordRule';
  }
  if (s.contains('invalid phone')) return 'رقم الجوال غير صحيح';
  if (s.contains('not allowed')) return 'ليست لديك صلاحية لهذا الإجراء';
  if (s.contains('cannot demote')) return 'لا يمكنك تعطيل نفسك أو تغيير دورك';
  return 'حدث خطأ: $s';
}

class AppDrawer extends StatelessWidget {
  final Map<String, dynamic> profile;
  final VoidCallback onChanged;
  const AppDrawer({super.key, required this.profile, required this.onChanged});

  void _go(BuildContext context, Widget page) {
    Navigator.of(context).pop();
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => page))
        .then((_) => onChanged());
  }

  @override
  Widget build(BuildContext context) {
    final name = (profile['full_name'] as String?)?.trim() ?? '';
    final phone = (profile['phone'] as String?) ?? '';
    final role = roleNames[profile['role']] ?? '${profile['role']}';
    final manageUsers = can('manage_users');
    final isTheManager = profile['role'] == 'manager';
    final unreadSug = (profile['suggestions_unread'] as int?) ?? 0;

    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
              color: Colors.white,
              child: Column(
                children: [
                  userAvatar(profile['avatar'] as String?, name, radius: 44),
                  const SizedBox(height: 12),
                  Text(
                    name,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(role, style: const TextStyle(color: Color(0xFF5B6572))),
                  if (phone.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'رقم المستخدم: $phone',
                        style: const TextStyle(
                            color: Color(0xFF9A7818),
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  ListTile(
                    leading: const Icon(Icons.home_outlined),
                    title: const Text('الرئيسية'),
                    selected: true,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: const Text('حسابي'),
                    onTap: () => _go(context, AccountPage(profile: profile)),
                  ),
                  ListTile(
                    leading: const Icon(Icons.receipt_long_outlined),
                    title: const Text('كشف الحساب'),
                    onTap: () => _go(
                        context,
                        StatementPage(role: '${profile['role']}', name: name)),
                  ),
                  if (can('entries_add'))
                    ListTile(
                      leading: const Icon(Icons.post_add_outlined),
                      title: const Text('إضافة قيد لموظف'),
                      onTap: () => _go(context, const AddStaffEntryPage()),
                    ),
                  if (can('salaries_manage'))
                    ListTile(
                      leading: const Icon(Icons.payments_outlined),
                      title: const Text('الرواتب'),
                      onTap: () => _go(context, const SalariesPage()),
                    ),
                  if (can('help_colleague'))
                    ListTile(
                      leading: const Icon(Icons.support_agent_outlined),
                      title: const Text('مساعدة زميل'),
                      onTap: () => _go(context, const HelperPage()),
                    ),
                  if (can('submit_suggestion'))
                    ListTile(
                      leading: const Icon(Icons.lightbulb_outline),
                      title: const Text('اقتراحاتي'),
                      onTap: () => _go(context, const SuggestionPage()),
                    ),
                  if (can('view_suggestions'))
                    ListTile(
                      leading: const Icon(Icons.inbox_outlined),
                      title: const Text('الاقتراحات'),
                      trailing: unreadSug > 0
                          ? Badge(label: Text('$unreadSug'))
                          : null,
                      onTap: () => _go(context, const SuggestionsAdminPage()),
                    ),
                  if (manageUsers)
                    ListTile(
                      leading: const Icon(Icons.group_outlined),
                      title: const Text('إدارة المستخدمين'),
                      trailing: ((profile['pending_regs'] as int?) ?? 0) > 0
                          ? Badge(label: Text('${profile['pending_regs']}'))
                          : null,
                      onTap: () => _go(
                          context,
                          UsersAdminPage(
                              isManager: isTheManager,
                              pendingRegs:
                                  (profile['pending_regs'] as int?) ?? 0)),
                    ),
                  ListTile(
                    leading: const Icon(Icons.system_update_alt),
                    title: const Text('التحقق من التحديث'),
                    onTap: () {
                      Navigator.of(context).pop();
                      UpdateService.check(context, manual: true);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: const Text('حول التطبيق'),
                    onTap: () => _go(context, const AboutPage()),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.logout, color: Color(0xFFB91C1C)),
              title: const Text('تسجيل الخروج',
                  style: TextStyle(color: Color(0xFFB91C1C))),
              onTap: () {
                Navigator.of(context).pop();
                supabase.auth.signOut();
              },
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: FutureBuilder<PackageInfo>(
                future: PackageInfo.fromPlatform(),
                builder: (c, s) => Text(
                    s.hasData
                        ? 'الإصدار ${s.data!.version} (${UpdateService.cleanBuild(s.data!.buildNumber)})'
                        : '',
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFF5B6572))),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AccountPage extends StatefulWidget {
  final Map<String, dynamic> profile;
  const AccountPage({super.key, required this.profile});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  late String? _avatar = widget.profile['avatar'] as String?;
  final _newPass = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _newPass.dispose();
    super.dispose();
  }

  void _msg(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _pickPhoto() async {
    try {
      final f = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 256,
        maxHeight: 256,
        imageQuality: 70,
      );
      if (f == null) return;
      final b64 = base64Encode(await f.readAsBytes());
      setState(() => _busy = true);
      await supabase.rpc('set_my_avatar', params: {'p_avatar': b64});
      if (!mounted) return;
      setState(() => _avatar = b64);
      _msg('تم تحديث الصورة');
    } catch (e) {
      if (mounted) _msg(errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changePass() async {
    final p = _newPass.text.trim();
    if (!passwordRegex.hasMatch(p)) {
      _msg('كلمة المرور: $passwordRule');
      return;
    }
    setState(() => _busy = true);
    try {
      await supabase.rpc('change_my_password', params: {'p_password': p});
      try {
        if (await secureStorage.read(key: 'pass') != null) {
          await secureStorage.write(key: 'pass', value: p);
        }
      } catch (_) {}
      _newPass.clear();
      if (mounted) _msg('تم تغيير كلمة المرور');
    } catch (e) {
      if (mounted) _msg(errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = (widget.profile['full_name'] as String?)?.trim() ?? '';
    final phone = (widget.profile['phone'] as String?) ?? '';
    final role = roleNames[widget.profile['role']] ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('حسابي')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: Stack(
              children: [
                userAvatar(_avatar, name, radius: 56),
                PositionedDirectional(
                  end: 0,
                  bottom: 0,
                  child: Material(
                    color: const Color(0xFF9A7818),
                    shape: const CircleBorder(),
                    child: IconButton(
                      icon: const Icon(Icons.camera_alt,
                          color: Colors.white, size: 20),
                      onPressed: _busy ? null : _pickPhoto,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: Text(name,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          ),
          Center(
            child: Text('$role • $phone',
                style: const TextStyle(color: Color(0xFF5B6572))),
          ),
          const SizedBox(height: 28),
          const Text('تغيير كلمة المرور',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          TextField(
            controller: _newPass,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'كلمة المرور الجديدة',
              helperText: 'حرفان + 4 أو 5 أرقام + رمز واحد اختياري',
              border: OutlineInputBorder(),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: _busy ? null : _changePass,
              child: const Text('حفظ كلمة المرور'),
            ),
          ),
        ],
      ),
    );
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    Widget row(String k, String v) => ListTile(
          title: Text(k, style: const TextStyle(color: Color(0xFF5B6572))),
          trailing: Text(v,
              style: const TextStyle(fontWeight: FontWeight.bold)),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('حول التطبيق')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: Image.memory(base64Decode(logoBase64),
                width: 110, height: 110, gaplessPlayback: true),
          ),
          const SizedBox(height: 14),
          const Text(
            'نظام إدارة مؤسسة الزلب موبايل',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 20),
          Card(
            color: Colors.white,
            child: Column(
              children: [
                FutureBuilder<PackageInfo>(
                  future: PackageInfo.fromPlatform(),
                  builder: (c, s) => row(
                      'الإصدار',
                      s.hasData
                          ? '${s.data!.version} (${UpdateService.cleanBuild(s.data!.buildNumber)})'
                          : '...'),
                ),
                const Divider(height: 1),
                row('العملة', 'الريال اليمني (ر.ي)'),
                const Divider(height: 1),
                row('المطوّر', developerName),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
