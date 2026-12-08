import 'package:package_info_plus/package_info_plus.dart';
import 'update_service.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'app_lock.dart' show AppLock, AppLockController, AppLockTile;
import 'app_state.dart' show can;
import 'helper_page.dart';
import 'logo_data.dart';
import 'returns_page.dart' show SystemDataPage;
import 'main.dart';
import 'push_service.dart';
import 'register_page.dart' show passwordRegex, passwordRule;
import 'employees_hub.dart';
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
                  if (canOpenEmployeesHub())
                    ListTile(
                      leading: const Icon(Icons.badge_outlined),
                      title: const Text('إدارة الموظفين'),
                      onTap: () => _go(context,
                          EmployeesHubPage(role: '${profile['role']}')),
                    ),
                  if (can('sysdata_view'))
                    ListTile(
                      leading: const Icon(Icons.storage_outlined),
                      title: const Text('بيانات النظام'),
                      onTap: () => _go(context, const SystemDataPage()),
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
              leading: const Icon(Icons.lock_outline, color: Color(0xFF9A7818)),
              title: const Text('قفل الجلسة'),
              onTap: () {
                Navigator.of(context).pop();
                AppLock.lockSession(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.logout, color: Color(0xFFB91C1C)),
              title: const Text('تسجيل الخروج',
                  style: TextStyle(color: Color(0xFFB91C1C))),
              onTap: () {
                Navigator.of(context).pop();
                () async {
                  await PushService.instance.unregister();
                  AppLockController.instance.reset();
                  await supabase.auth.signOut();
                }();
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
  bool _busy = false;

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
    final oldC = TextEditingController();
    final newC = TextEditingController();
    final repC = TextEditingController();
    String? err;
    bool busy = false;
    bool hide = true;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(builder: (ctx, setS) {
          InputDecoration dec(String l, {String? helper}) => InputDecoration(
                labelText: l,
                helperText: helper,
                border: const OutlineInputBorder(),
                isDense: true,
              );
          return AlertDialog(
            title: const Text('تغيير كلمة المرور'),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                  controller: oldC,
                  obscureText: hide,
                  autocorrect: false,
                  enableSuggestions: false,
                  textDirection: TextDirection.ltr,
                  decoration: dec('كلمة المرور الحالية'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: newC,
                  obscureText: hide,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.none,
                  textDirection: TextDirection.ltr,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
                  ],
                  decoration: dec('كلمة المرور الجديدة',
                      helper: 'حروف إنجليزية أو أرقام فقط، ولا تقل عن 5'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: repC,
                  obscureText: hide,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.none,
                  textDirection: TextDirection.ltr,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
                  ],
                  decoration: dec('تأكيد كلمة المرور الجديدة'),
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => setS(() => hide = !hide),
                    icon: Icon(hide ? Icons.visibility : Icons.visibility_off,
                        size: 18),
                    label: Text(hide ? 'إظهار' : 'إخفاء'),
                  ),
                ),
                if (err != null)
                  Text(err!,
                      style: const TextStyle(
                          color: Color(0xFFB91C1C), fontSize: 12.5)),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: busy ? null : () => Navigator.pop(ctx, false),
                  child: const Text('إلغاء')),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        final o = oldC.text;
                        final n = newC.text.trim();
                        if (o.isEmpty) {
                          return setS(() => err = 'اكتب كلمة المرور الحالية');
                        }
                        if (!passwordRegex.hasMatch(n)) {
                          return setS(() => err = 'كلمة المرور: $passwordRule');
                        }
                        if (n != repC.text.trim()) {
                          return setS(() => err = 'تأكيد كلمة المرور غير مطابق');
                        }
                        if (n == o) {
                          return setS(() => err =
                              'كلمة المرور الجديدة مطابقة للحالية');
                        }
                        setS(() {
                          busy = true;
                          err = null;
                        });
                        try {
                          // التحقق من كلمة المرور الحالية
                          final email = supabase.auth.currentUser?.email;
                          if (email == null) throw 'no email';
                          try {
                            await supabase.auth
                                .signInWithPassword(email: email, password: o);
                          } catch (_) {
                            setS(() {
                              busy = false;
                              err = 'كلمة المرور الحالية غير صحيحة';
                            });
                            return;
                          }
                          await supabase
                              .rpc('change_my_password', params: {'p_password': n});
                          try {
                            if (await secureStorage.read(key: 'pass') != null) {
                              await secureStorage.write(key: 'pass', value: n);
                            }
                          } catch (_) {}
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } catch (e) {
                          setS(() {
                            busy = false;
                            err = errText(e);
                          });
                        }
                      },
                child: busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('حفظ'),
              ),
            ],
          );
        }),
      ),
    );
    oldC.dispose();
    newC.dispose();
    repC.dispose();
    if (ok == true && mounted) _msg('تم تغيير كلمة المرور');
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
          const SizedBox(height: 20),
          Card(
            elevation: 0,
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              const AppLockTile(),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.lock_reset_outlined),
                title: const Text('تغيير كلمة المرور'),
                subtitle: const Text('تُطلب كلمتك الحالية ثم الجديدة مرتين',
                    style: TextStyle(fontSize: 12)),
                trailing: const Icon(Icons.chevron_left),
                onTap: _busy ? null : _changePass,
              ),
            ]),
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
