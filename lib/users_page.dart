import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'app_drawer.dart';
import 'main.dart';
import 'utils.dart';

class UsersPage extends StatefulWidget {
  final bool embedded;
  const UsersPage({super.key, this.embedded = false});

  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  String _myRole = '';

  @override
  void initState() {
    super.initState();
    _loadMyRole();
  }

  Future<void> _loadMyRole() async {
    try {
      final p = await supabase
          .from('profiles')
          .select('role')
          .eq('id', supabase.auth.currentUser!.id)
          .single();
      if (!mounted) return;
      setState(() {
        _myRole = '${p['role']}';
      });
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final r = await supabase.rpc('list_users');
    return (r as List).cast<Map<String, dynamic>>();
  }

  void _reload() => setState(() {
      _future = _load();
    });

  Future<void> _showDeleted() async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const Directionality(
          textDirection: TextDirection.rtl, child: _DeletedUsersSheet()),
    );
    if (changed == true) _reload();
  }

  Future<void> _openForm([Map<String, dynamic>? user]) async {
    if (_myRole == 'deputy' && user != null && user['role'] == 'manager') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('لا يمكن للنائب تعديل حساب المدير')));
      return;
    }
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: _UserForm(user: user, viewerRole: _myRole),
      ),
    );
    if (changed == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(title: const Text('إدارة المستخدمين')),
      floatingActionButton: liftFab(FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('إضافة مستخدم'),
      )),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (s.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(errText(s.error!),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFB91C1C))),
              ),
            );
          }
          final users = s.data!;
          return RefreshIndicator(
            onRefresh: () async {
              _reload();
              await _future;
            },
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
              itemCount: users.length + (_myRole == 'manager' ? 1 : 0),
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                if (i == users.length) {
                  return Align(
                    alignment: Alignment.center,
                    child: TextButton.icon(
                      onPressed: _showDeleted,
                      icon: const Icon(Icons.restore_from_trash_outlined),
                      label: const Text('المستخدمون المحذوفون (استعادة)'),
                    ),
                  );
                }
                final u = users[i];
                final active = u['active'] != false;
                return Card(
                  color: Colors.white,
                  child: ListTile(
                    leading: userAvatar(
                        u['avatar'] as String?, '${u['full_name'] ?? ''}'),
                    title: Text('${u['full_name'] ?? ''}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                        '${roleNames[u['role']] ?? u['role']} • ${u['phone'] ?? ''}'),
                    trailing: active
                        ? const Icon(Icons.edit_outlined)
                        : const Chip(label: Text('معطّل')),
                    onTap: () => _openForm(u),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _UserForm extends StatefulWidget {
  final Map<String, dynamic>? user;
  final String viewerRole;
  const _UserForm({this.user, required this.viewerRole});

  @override
  State<_UserForm> createState() => _UserFormState();
}

class _UserFormState extends State<_UserForm> {
  late final _name =
      TextEditingController(text: '${widget.user?['full_name'] ?? ''}');
  late final _phone =
      TextEditingController(text: '${widget.user?['phone'] ?? ''}');
  final _pass = TextEditingController();
  late String _role = (widget.user?['role'] as String?) ?? 'employee';
  late bool _active = widget.user?['active'] != false;
  bool _busy = false;
  String? _error;

  bool get _isEdit => widget.user != null;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final pass = _pass.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'أدخل اسم المستخدم');
      return;
    }
    const num? cap = null; // السقف صار بالصلاحيات (تجاوز السقف) فقط
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_isEdit) {
        final id = widget.user!['id'];
        await supabase.rpc('manager_update_user', params: {
          'p_user': id,
          'p_name': name,
          'p_role': _role,
          'p_active': _active,
          'p_cap': cap,
        });
        if (pass.isNotEmpty) {
          await supabase.rpc('manager_set_password',
              params: {'p_user': id, 'p_password': pass});
        }
      } else {
        await supabase.rpc('manager_create_user', params: {
          'p_phone': _phone.text.trim(),
          'p_name': name,
          'p_password': pass,
          'p_role': _role,
          'p_cap': cap,
        });
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _canDelete =>
      _isEdit &&
      widget.viewerRole == 'manager' &&
      widget.user!['id'] != supabase.auth.currentUser!.id &&
      widget.user!['role'] != 'manager';

  Future<void> _delete() async {
    final name = '${widget.user!['full_name'] ?? ''}';
    final ok = await confirmDialog(
      context,
      title: 'حذف المستخدم',
      message: 'هل تريد حذف المستخدم «$name»؟\n\n'
          '• إن لم تكن له أي عمليات: يُحذف نهائياً ويمكن لرقمه التسجيل من جديد.\n'
          '• إن كانت له عمليات: يُعطَّل ويُخفى من القوائم ويُمنع من الدخول، '
          'وتبقى عملياته السابقة محفوظة باسمه.',
      confirmText: 'حذف',
      confirmColor: const Color(0xFFB91C1C),
    );
    if (!ok) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await supabase
          .rpc('manager_delete_user', params: {'p_user': widget.user!['id']});
      if (!mounted) return;
      final hard = '$r' == 'hard';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(hard
              ? 'تم حذف المستخدم نهائياً'
              : 'للمستخدم عمليات سابقة، فتم تعطيله وإخفاؤه ومنعه من الدخول')));
      Navigator.of(context).pop(true);
    } on PostgrestException catch (e) {
      if (mounted) setState(() => _error = arabicError(e));
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر الاتصال. تحقق من الإنترنت وحاول مرة أخرى');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_isEdit ? 'تعديل مستخدم' : 'مستخدم جديد',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 14),
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                  labelText: 'الاسم', isDense: true, border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phone,
              enabled: !_isEdit,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                  labelText: 'رقم الجوال (اسم المستخدم)',
                  isDense: true,
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _role,
              decoration: const InputDecoration(
                  labelText: 'الدور', isDense: true, border: OutlineInputBorder()),
              items: [
                for (final e in roleNames.entries)
                  if (!(widget.viewerRole == 'deputy' && e.key == 'manager'))
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _role = v ?? _role),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pass,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
              ],
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: _isEdit
                    ? 'كلمة مرور جديدة (اتركها فارغة بدون تغيير)'
                    : 'كلمة المرور (حروف إنجليزية أو أرقام، 5 فأكثر)',
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            if (_isEdit)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('الحساب فعّال'),
                value: _active,
                onChanged: (v) => setState(() => _active = v),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!,
                    style: const TextStyle(color: Color(0xFFB91C1C))),
              ),
            const SizedBox(height: 16),
            SizedBox(
              height: 50,
              child: FilledButton(
                onPressed: _busy ? null : _save,
                child: _busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('حفظ'),
              ),
            ),
            if (_canDelete)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFB91C1C),
                      side: const BorderSide(color: Color(0xFFFCA5A5))),
                  onPressed: _busy ? null : _delete,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('حذف المستخدم'),
                ),
              ),
            SizedBox(height: 56 + MediaQuery.of(context).padding.bottom),
          ],
        ),
      ),
    );
  }
}


/// قائمة المستخدمين المحذوفين (المخفيين) مع زر استعادة.
class _DeletedUsersSheet extends StatefulWidget {
  const _DeletedUsersSheet();
  @override
  State<_DeletedUsersSheet> createState() => _DeletedUsersSheetState();
}

class _DeletedUsersSheetState extends State<_DeletedUsersSheet> {
  List<Map<String, dynamic>>? _rows;
  String? _err;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await supabase.rpc('deleted_users_list');
      if (!mounted) return;
      setState(() => _rows = (r as List).cast<Map<String, dynamic>>());
    } catch (e) {
      if (mounted) setState(() => _err = errText(e));
    }
  }

  Future<void> _restore(Map<String, dynamic> u) async {
    final ok = await confirmDialog(
      context,
      title: 'استعادة المستخدم',
      message: 'سيعود «${u['full_name']}» إلى القوائم ويستطيع الدخول بكلمة مروره '
          'السابقة (يمكنك تغييرها من شاشة تعديله).',
      confirmText: 'استعادة',
    );
    if (!ok) return;
    try {
      await supabase.rpc('manager_restore_user', params: {'p_user': u['id']});
      _changed = true;
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تمت استعادة المستخدم')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errText(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.7),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('المستخدمون المحذوفون',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            if (_err != null)
              Text(_err!, style: const TextStyle(color: Color(0xFFB91C1C)))
            else if (_rows == null)
              const Padding(
                  padding: EdgeInsets.all(20),
                  child: CircularProgressIndicator())
            else if (_rows!.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                      'لا يوجد مستخدمون مخفيون.\nمن حُذف نهائياً (بلا عمليات) يمكن لرقمه التسجيل من جديد.',
                      textAlign: TextAlign.center))
            else
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final u in _rows!)
                    Card(
                      child: ListTile(
                        title: Text('${u['full_name'] ?? ''}'),
                        subtitle: Text(
                            '${roleNames[u['role']] ?? u['role']} • ${u['phone'] ?? ''}'),
                        trailing: FilledButton(
                            onPressed: () => _restore(u),
                            child: const Text('استعادة')),
                      ),
                    ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}
