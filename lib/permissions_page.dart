import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_state.dart';
import 'brand.dart';
import 'main.dart' show supabase, roleNames;
import 'utils.dart';

/// صلاحيات المستخدمين (للمدير فقط): اختر مستخدماً أو أكثر ثم عدّل صلاحياتهم.
class PermissionsPage extends StatefulWidget {
  final bool embedded;
  const PermissionsPage({super.key, this.embedded = false});

  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends State<PermissionsPage> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  final Set<String> _selected = {};

  Future<List<Map<String, dynamic>>> _load() async {
    final me = supabase.auth.currentUser!.id;
    final r = await supabase.rpc('list_users');
    return [
      for (final u in (r as List))
        if (u['id'] != me && u['role'] != 'manager' && u['active'] != false)
          Map<String, dynamic>.from(u as Map),
    ];
  }

  void _open(List<Map<String, dynamic>> users) {
    final chosen = [
      for (final u in users)
        if (_selected.contains(u['id'])) u,
    ];
    if (chosen.isEmpty) return;
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PermissionEditorPage(users: chosen)));
  }

  Widget selectAllBtn(List<Map<String, dynamic>> users) => TextButton(
        onPressed: () => setState(() {
          if (_selected.length == users.length) {
            _selected.clear();
          } else {
            _selected
              ..clear()
              ..addAll([for (final u in users) u['id'] as String]);
          }
        }),
        child: Text(
            _selected.length == users.length ? 'إلغاء التحديد' : 'تحديد الكل'),
      );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, s) {
        final users = s.data ?? const <Map<String, dynamic>>[];
        return Scaffold(
          appBar: widget.embedded
              ? null
              : AppBar(
                  title: const Text('صلاحيات المستخدمين'),
                  actions: [
                    if (users.isNotEmpty) selectAllBtn(users),
                  ],
                ),
          bottomNavigationBar: _selected.isEmpty
              ? null
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: FilledButton(
                      style: brandButton(),
                      onPressed: () => _open(users),
                      child: Text('عرض صلاحيات المحدَّدين (${_selected.length})'),
                    ),
                  ),
                ),
          body: s.connectionState != ConnectionState.done
              ? const Center(child: CircularProgressIndicator())
              : s.hasError
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(arabicError(s.error!),
                            style: const TextStyle(color: Color(0xFFB91C1C))),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.all(14),
                      children: [
                        if (widget.embedded && users.isNotEmpty)
                          Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: selectAllBtn(users)),
                        const Padding(
                          padding: EdgeInsets.only(bottom: 10),
                          child: Text(
                            'حدّد مستخدماً أو أكثر، ثم افتح صلاحياتهم لتشغيل أو إيقاف أي صلاحية. '
                            'المدير يملك كل الصلاحيات دائماً.',
                            style: TextStyle(
                                color: Color(0xFF6B7280),
                                fontSize: 12.5,
                                height: 1.6),
                          ),
                        ),
                        if (users.isEmpty)
                          emptyNoteWidget('لا يوجد مستخدمون'),
                        for (final u in users)
                          Card(
                            elevation: 0,
                            color: Colors.white,
                            margin: const EdgeInsets.only(bottom: 8),
                            child: CheckboxListTile(
                              value: _selected.contains(u['id']),
                              activeColor: brandDark,
                              checkColor: brandGold,
                              onChanged: (v) => setState(() {
                                if (v == true) {
                                  _selected.add(u['id'] as String);
                                } else {
                                  _selected.remove(u['id']);
                                }
                              }),
                              title: Text('${u['full_name']}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800)),
                              subtitle: Text(
                                  '${roleNames[u['role']] ?? u['role']} • ${u['phone'] ?? ''}'),
                            ),
                          ),
                      ],
                    ),
        );
      },
    );
  }
}

Widget emptyNoteWidget(String t) => Padding(
      padding: const EdgeInsets.all(32),
      child: Center(
          child: Text(t, style: const TextStyle(color: Color(0xFF5B6572)))),
    );

class PermissionEditorPage extends StatefulWidget {
  final List<Map<String, dynamic>> users;
  const PermissionEditorPage({super.key, required this.users});

  @override
  State<PermissionEditorPage> createState() => _PermissionEditorPageState();
}

class _PermissionEditorPageState extends State<PermissionEditorPage> {
  // الصلاحية -> قيمة كل مستخدم محدَّد
  final Map<String, List<bool>> _vals = {};
  final Map<String, List<bool>> _defaults = {};
  bool _loading = true;
  String? _error;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        for (final u in widget.users)
          supabase.rpc('user_permissions_of', params: {'p_user': u['id']}),
      ]);
      final vals = <String, List<bool>>{};
      final defs = <String, List<bool>>{};
      for (final res in results) {
        for (final row in (res as List)) {
          final m = Map<String, dynamic>.from(row as Map);
          final k = '${m['perm']}';
          (vals[k] ??= []).add(m['allowed'] == true);
          (defs[k] ??= []).add(m['is_default'] == true);
        }
      }
      if (!mounted) return;
      setState(() {
        _vals
          ..clear()
          ..addAll(vals);
        _defaults
          ..clear()
          ..addAll(defs);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e is PostgrestException ? arabicError(e) : 'تعذّر التحميل';
          _loading = false;
        });
      }
    }
  }

  Future<void> _toggle(String perm, bool value) async {
    setState(() => _busy.add(perm));
    try {
      await supabase.rpc('set_permissions', params: {
        'p_users': [for (final u in widget.users) u['id']],
        'p_perm': perm,
        'p_allowed': value,
      });
      await _load();
      notifyChanged();
    } on PostgrestException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(arabicError(e)),
            backgroundColor: const Color(0xFFB91C1C)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('تعذّر الاتصال. تحقق من الإنترنت وحاول مرة أخرى'),
            backgroundColor: Color(0xFFB91C1C)));
      }
    }
    if (mounted) setState(() => _busy.remove(perm));
  }

  @override
  Widget build(BuildContext context) {
    final names = [for (final u in widget.users) '${u['full_name']}'];
    return Scaffold(
      appBar: AppBar(title: const Text('الصلاحيات')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Text(_error!,
                      style: const TextStyle(color: Color(0xFFB91C1C))))
              : ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    brandCard(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              widget.users.length == 1
                                  ? names.first
                                  : 'تعديل جماعي (${widget.users.length} مستخدمين)',
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w800)),
                          if (widget.users.length > 1)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(names.join('، '),
                                  style: const TextStyle(
                                      color: Color(0xFF6B7280), fontSize: 12)),
                            ),
                          const SizedBox(height: 6),
                          const Text(
                              'أي تغيير يُطبَّق فوراً. (مختلط) تعني أن المحدَّدين لديهم قيم مختلفة.',
                              style: TextStyle(
                                  color: Color(0xFF9A7818), fontSize: 12)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final e in permLabels.entries) _row(e.key, e.value),
                  ],
                ),
    );
  }

  Widget _row(String perm, String label) {
    final v = _vals[perm] ?? const <bool>[];
    final d = _defaults[perm] ?? const <bool>[];
    final all = v.isNotEmpty && v.every((x) => x);
    final none = v.every((x) => !x);
    final mixed = !all && !none;
    final custom = d.any((x) => !x);
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      child: SwitchListTile(
        value: all,
        activeColor: brandGold,
        activeTrackColor: brandDark,
        title: Text(label,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        subtitle: Text(
            mixed ? 'مختلط' : (custom ? 'مخصّص' : 'افتراضي حسب الدور'),
            style: TextStyle(
                fontSize: 11,
                color: mixed
                    ? const Color(0xFF92400E)
                    : (custom
                        ? const Color(0xFF9A7818)
                        : const Color(0xFF9CA3AF)))),
        onChanged: _busy.contains(perm) ? null : (x) => _toggle(perm, x),
      ),
    );
  }
}
