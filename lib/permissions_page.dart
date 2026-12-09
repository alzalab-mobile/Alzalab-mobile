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
  String? _roleFilter; // null = الكل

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

  Widget selectAllBtn(List<Map<String, dynamic>> users) {
    final allSel = users.isNotEmpty && _selected.length == users.length;
    return TextButton(
      onPressed: () => setState(() {
        if (allSel) {
          _selected.clear();
        } else {
          _selected
            ..clear()
            ..addAll([for (final u in users) u['id'] as String]);
        }
      }),
      child: Text(allSel ? 'إلغاء التحديد' : 'تحديد الكل (${users.length})'),
    );
  }

  /// فلترة سريعة حسب نوع الموظف. تغيير الفلتر يمسح التحديد كي لا يبقى محدَّد مخفي.
  Widget _roleChips(List<Map<String, dynamic>> all) {
    int n(String? r) =>
        r == null ? all.length : all.where((u) => u['role'] == r).length;
    final opts = <MapEntry<String?, String>>[
      const MapEntry(null, 'الكل'),
      const MapEntry('employee', 'موظف'),
      const MapEntry('cashier', 'أمين صندوق'),
      const MapEntry('deputy', 'نائب'),
      if (all.any((u) => u['role'] == 'storekeeper'))
        const MapEntry('storekeeper', 'أمين مخازن'),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(children: [
        for (var i = 0; i < opts.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: ChoiceChip(
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: EdgeInsets.zero,
              labelPadding: const EdgeInsets.symmetric(horizontal: 2),
              showCheckmark: false,
              label: SizedBox(
                width: double.infinity,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('${opts[i].value} (${n(opts[i].key)})',
                      style: const TextStyle(
                          fontSize: 11.5, fontWeight: FontWeight.w800)),
                ),
              ),
              selected: _roleFilter == opts[i].key,
              selectedColor: const Color(0xFFFFF1C2),
              onSelected: (_) => setState(() {
                _roleFilter = opts[i].key;
                _selected.clear();
              }),
            ),
          ),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, s) {
        final allUsers = s.data ?? const <Map<String, dynamic>>[];
        final users = _roleFilter == null
            ? allUsers
            : [for (final u in allUsers) if (u['role'] == _roleFilter) u];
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
                        if (allUsers.isNotEmpty) _roleChips(allUsers),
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

class _PermSection {
  final String title;
  final IconData icon;
  final List<String> keys;
  const _PermSection(this.title, this.icon, this.keys);
}

/// أقسام الصلاحيات. أي مفتاح غير مذكور هنا يظهر تلقائيًا في قسم «أخرى».
const _permSections = <_PermSection>[
  _PermSection('المصروفات والطلبات', Icons.receipt_long_outlined, [
    'mod_expenses', 'tab_request', 'tab_statement', 'submit_cash',
    'submit_deposit', 'submit_general', 'help_colleague', 'approve_requests',
    'edit_amount', 'override_cap', 'disburse_cash', 'execute_deposit',
    'book_accounting', 'view_cash_statement', 'view_others_statements',
    'delete_operations',
  ]),
  _PermSection('الاقتراحات', Icons.lightbulb_outline, [
    'submit_suggestion', 'view_suggestions', 'sug_edit_own', 'sug_delete_own',
    'sug_edit_all', 'sug_delete_all',
  ]),
  _PermSection('الرسائل', Icons.chat_bubble_outline, [
    'messages_read', 'messages_private', 'messages_general',
  ]),
  _PermSection('نقدية الجوالات', Icons.phone_android_outlined, [
    'phones_cash', 'phones_edit', 'phones_accounts',
  ]),
  _PermSection('مرتجعات الموردين', Icons.assignment_return_outlined, [
    'returns_view', 'returns_create', 'returns_edit', 'returns_delete', 'returns_transfer',
    'returns_lists', 'returns_process',
  ]),
  _PermSection('المصاريف الدورية', Icons.event_repeat_outlined, [
    'periodic_view', 'periodic_manage', 'periodic_disburse',
    'cash_periodic_delete', 'periodic_pay_edit',
  ]),
  _PermSection('الرواتب وقيود الموظفين', Icons.payments_outlined, [
    'salaries_manage', 'entries_add', 'entries_journal', 'entries_voucher', 'entries_view_all',
    'entries_edit', 'entries_delete',
  ]),
  _PermSection('المشتريات', Icons.shopping_cart_outlined, [
    'purchases_view', 'purchases_edit', 'purchases_cost',
  ]),
  _PermSection('جدولة المهام', Icons.task_alt_outlined, [
    'tasks_view', 'tasks_assign',
  ]),
  _PermSection('بيانات النظام', Icons.storage_outlined, [
    'sysdata_view', 'sysdata_source', 'sysdata_suppliers', 'sysdata_customers',
    'sysdata_catalog', 'sysdata_import', 'sysdata_rename',
    'suppliers_link', 'suppliers_all',
  ]),
  _PermSection('إدارة النظام', Icons.settings_outlined, [
    'manage_users',
  ]),
];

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
  bool _tasksSqlMissing = false;
  String? _error;
  final Set<String> _busy = {};
  String _q = '';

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
      var tasksMissing = false;
      final taskResults = await Future.wait([
        for (final u in widget.users)
          supabase
              .rpc('tasks_user_access_of', params: {'p_user': u['id']})
              .then<List<dynamic>>((v) => List<dynamic>.from(v as List))
              .catchError((_) {
            tasksMissing = true;
            final role = '${u['role'] ?? ''}';
            return <dynamic>[
              {'perm': 'tasks_view', 'allowed': true, 'is_default': true},
              {
                'perm': 'tasks_assign',
                'allowed': role == 'manager' || role == 'deputy',
                'is_default': true,
              },
            ];
          }),
      ]);
      final vals = <String, List<bool>>{};
      final defs = <String, List<bool>>{};
      for (var i = 0; i < results.length; i++) {
        for (final row in (results[i] as List)) {
          final m = Map<String, dynamic>.from(row as Map);
          final k = '${m['perm']}';
          (vals[k] ??= []).add(m['allowed'] == true);
          (defs[k] ??= []).add(m['is_default'] == true);
        }
        for (final row in taskResults[i]) {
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
        _tasksSqlMissing = tasksMissing;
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

  Future<void> _savePerm(String perm, bool value) async {
    final ids = [for (final u in widget.users) u['id']];
    if (perm == 'tasks_view' || perm == 'tasks_assign') {
      await supabase.rpc('tasks_set_access', params: {
        'p_users': ids,
        'p_perm': perm,
        'p_allowed': value,
      });
    } else {
      await supabase.rpc('set_permissions', params: {
        'p_users': ids,
        'p_perm': perm,
        'p_allowed': value,
      });
    }
  }

  Future<void> _toggle(String perm, bool value) async {
    setState(() => _busy.add(perm));
    try {
      await _savePerm(perm, value);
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

  /// تشغيل/إيقاف عدة صلاحيات دفعة واحدة (قسم كامل) ثم تحديث الصفحة مرة واحدة.
  Future<void> _toggleMany(List<String> perms, bool value) async {
    final todo = [
      for (final k in perms)
        if (_vals.containsKey(k) &&
            !((_vals[k] ?? const <bool>[]).every((x) => x == value)))
          k
    ];
    if (todo.isEmpty) return;
    setState(() => _busy.addAll(todo));
    try {
      for (final k in todo) {
        await _savePerm(k, value);
      }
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
    if (mounted) setState(() => _busy.removeAll(todo));
  }

  // اسم الصلاحية داخل القسم بدون بادئة القسم (ما قبل «: »)
  String _short(String label) {
    final i = label.indexOf(': ');
    return i < 0 ? label : label.substring(i + 2);
  }

  List<Widget> _sections() {
    final words = _q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    bool match(String k) {
      if (words.isEmpty) return true;
      final hay = '${permLabels[k] ?? ''}'.toLowerCase();
      return words.every(hay.contains);
    }

    final used = <String>{for (final sec in _permSections) ...sec.keys};
    final all = <_PermSection>[
      ..._permSections,
      _PermSection('أخرى', Icons.more_horiz, [
        for (final k in permLabels.keys)
          if (!used.contains(k)) k
      ]),
    ];
    final out = <Widget>[];
    for (final sec in all) {
      final keys = [
        for (final k in sec.keys)
          if (permLabels.containsKey(k) && _vals.containsKey(k)) k
      ];
      if (keys.isEmpty) continue;
      final shown = [for (final k in keys) if (match(k)) k];
      if (shown.isEmpty) continue;
      final on = keys.where((k) => (_vals[k] ?? const <bool>[]).every((x) => x)).length;
      final allOn = on == keys.length;
      out.add(Card(
        elevation: 0,
        color: Colors.white,
        margin: const EdgeInsets.only(bottom: 8),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: PageStorageKey('perm-${sec.title}-${words.isEmpty ? 0 : 1}'),
            initiallyExpanded: words.isNotEmpty,
            leading: Icon(sec.icon, color: brandGoldDark),
            title: Row(children: [
              Expanded(
                child: Text(sec.title,
                    style: const TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w900)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: BoxDecoration(
                  color: on == 0
                      ? const Color(0xFFF3F4F6)
                      : (allOn ? const Color(0xFFDCFCE7) : const Color(0xFFFFF1C2)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('$on/${keys.length}',
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w900)),
              ),
            ]),
            childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            children: [
              if (_tasksSqlMissing && sec.title == 'جدولة المهام')
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'لتفعيل حفظ صلاحيات جدولة المهام، نفّذ ملف part52_tasks_schedule.sql في Supabase SQL Editor.',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF92400E)),
                  ),
                ),
              Row(children: [
                TextButton(
                  onPressed: () => _toggleMany(keys, true),
                  child: const Text('تشغيل الكل'),
                ),
                TextButton(
                  onPressed: () => _toggleMany(keys, false),
                  child: const Text('إيقاف الكل',
                      style: TextStyle(color: Color(0xFFB91C1C))),
                ),
              ]),
              for (final k in shown) _row(k, _short(permLabels[k]!)),
            ],
          ),
        ),
      ));
    }
    if (out.isEmpty) {
      out.add(const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: Text('لا توجد صلاحيات مطابقة'))));
    }
    return out;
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
                    TextField(
                      onChanged: (v) => setState(() => _q = v.trim()),
                      decoration: InputDecoration(
                        hintText: 'بحث في الصلاحيات',
                        prefixIcon: const Icon(Icons.search),
                        isDense: true,
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide:
                                const BorderSide(color: Color(0xFFE5E7EB))),
                      ),
                    ),
                    const SizedBox(height: 10),
                    ..._sections(),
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
      color: const Color(0xFFFAFAFA),
      margin: const EdgeInsets.only(bottom: 6),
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
