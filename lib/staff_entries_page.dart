import 'package:flutter/material.dart';

import 'account_tabs.dart';
import 'app_state.dart';
import 'brand.dart';
import 'main.dart' show supabase, roleNames;
import 'ops_actions.dart';
import 'pdf_export.dart';
import 'period_filter.dart';
import 'utils.dart';

/// قيود الموظفين: إضافي (دائن) • خصم (مدين) • قسط سلفة (دائن).
/// لا تؤثر على صندوق المؤسسة إطلاقاً.

const _kindNames = <String, String>{
  'bonus': 'إضافي',
  'penalty': 'خصم',
  'installment': 'قسط سلفة',
};
const _kindColors = <String, Color>{
  'bonus': Color(0xFF16A34A),
  'penalty': Color(0xFFDC2626),
  'installment': Color(0xFF2563EB),
};
const _kindIcons = <String, IconData>{
  'bonus': Icons.add_circle_outline,
  'penalty': Icons.remove_circle_outline,
  'installment': Icons.payments_outlined,
};

List<Map<String, dynamic>> _rows(dynamic res) =>
    [for (final r in (res as List)) Map<String, dynamic>.from(r as Map)];

String _opLabel(Map<String, dynamic> r) {
  if (r['o_src'] == 'entry') return _kindNames['${r['o_kind']}'] ?? '${r['o_kind']}';
  return kindLabel({'kind': r['o_kind'], 'wallet': r['o_wallet']});
}

String _balText(num bal) {
  if (bal == 0) return 'الرصيد صفر';
  return bal > 0
      ? 'عليه ${formatAmount(bal)}'
      : 'له ${formatAmount(bal.abs())}';
}

Color _balColor(num bal) => bal > 0
    ? const Color(0xFFDC2626)
    : (bal < 0 ? const Color(0xFF16A34A) : const Color(0xFF5B6572));

DateTime _day(dynamic v) =>
    DateTime.tryParse('$v')?.toLocal() ?? DateTime.now();

Widget _kindPill(String k) {
  final c = _kindColors[k] ?? brandGold;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: c.withOpacity(0.12),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(_kindNames[k] ?? k,
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: c)),
  );
}

// ============================================================ إضافة قيد
class AddStaffEntryPage extends StatefulWidget {
  /// عند التعديل: سجل من staff_entries_list
  final Map<String, dynamic>? edit;
  const AddStaffEntryPage({super.key, this.edit});
  @override
  State<AddStaffEntryPage> createState() => _AddStaffEntryPageState();
}

class _AddStaffEntryPageState extends State<AddStaffEntryPage> {
  String _kind = 'bonus';
  Map<String, dynamic>? _emp;
  final _amount = TextEditingController();
  final _note = TextEditingController();
  DateTime _date = DateTime.now();
  bool _busy = false;
  List<Map<String, dynamic>> _people = [];

  bool get _isEdit => widget.edit != null;

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e != null) {
      _kind = '${e['e_kind']}';
      _emp = {'s_id': e['e_emp_id'], 's_name': e['e_emp_name']};
      final a = toNum(e['e_amount']);
      _amount.text = a == a.roundToDouble() ? a.toStringAsFixed(0) : '$a';
      _note.text = '${e['e_note']}';
      _date = DateTime.tryParse('${e['e_date']}') ?? DateTime.now();
    } else {
      _loadPeople();
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _loadPeople() async {
    try {
      _people = _rows(await supabase.rpc('staff_pickable'));
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _pickEmp() async {
    if (_isEdit) return;
    final r = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => _PeopleSheet(people: _people),
    );
    if (r != null) setState(() => _emp = r);
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2024),
      lastDate: DateTime.now().add(const Duration(days: 60)),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _save() async {
    final amt = num.tryParse(_amount.text.replaceAll(',', '').trim());
    if (_emp == null) return toastOf(context, 'اختر الموظف', error: true);
    if (amt == null || amt <= 0) {
      return toastOf(context, 'أدخل مبلغاً صحيحاً أكبر من صفر', error: true);
    }
    if (_note.text.trim().isEmpty) {
      return toastOf(context, 'اكتب البيان', error: true);
    }
    final ok = await confirmDialog(
      context,
      title: '${_kindNames[_kind]} • ${_emp!['s_name']}',
      message: 'المبلغ: ${formatAmount(amt)} ر.ي\nسيصل الموظف إشعار بهذا القيد.',
      confirmText: _isEdit ? 'حفظ التعديل' : 'إضافة',
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      final ds =
          '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';
      if (_isEdit) {
        await supabase.rpc('staff_entry_update', params: {
          'p_id': widget.edit!['e_id'],
          'p_kind': _kind,
          'p_amount': amt,
          'p_note': _note.text.trim(),
          'p_date': ds,
        });
        if (!mounted) return;
        toastOf(context, 'تم تعديل القيد وإشعار الموظف');
        appRefresh.value++;
        Navigator.of(context).pop(true);
        return;
      }
      await supabase.rpc('staff_entry_add', params: {
        'p_emp': _emp!['s_id'],
        'p_kind': _kind,
        'p_amount': amt,
        'p_note': _note.text.trim(),
        'p_date': ds,
      });
      if (!mounted) return;
      toastOf(context, 'تمت إضافة القيد وإشعار الموظف');
      appRefresh.value++;
      setState(() {
        _amount.clear();
        _note.clear();
        _busy = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toastOf(context, arabicError(e), error: true);
      }
    }
  }

  Widget _kindChip(String k) {
    final sel = _kind == k;
    final c = _kindColors[k]!;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _kind = k),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: sel ? c : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: sel ? c : const Color(0xFFE5E7EB)),
          ),
          child: Column(children: [
            Icon(_kindIcons[k], color: sel ? Colors.white : c, size: 22),
            const SizedBox(height: 4),
            Text(_kindNames[k]!,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color: sel ? Colors.white : brandDark)),
          ]),
        ),
      ),
    );
  }

  String get _hint {
    switch (_kind) {
      case 'bonus':
        return 'يُسجَّل دائناً (له): يزيد رصيد الموظف.';
      case 'penalty':
        return 'تأخير أو غياب أو عقوبة. يُسجَّل مديناً (عليه) ولا يمس الصندوق.';
      default:
        return 'قسط يُنزَّل من راتب الموظف لسداد سلفة. يُسجَّل دائناً (له) ولا يمس الصندوق.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _kindColors[_kind]!;
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: brandDark,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(_isEdit ? 'تعديل قيد' : 'إضافة قيد لموظف',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(children: [
            _kindChip('bonus'),
            const SizedBox(width: 8),
            _kindChip('penalty'),
            const SizedBox(width: 8),
            _kindChip('installment'),
          ]),
          const SizedBox(height: 8),
          Text(_hint,
              style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280))),
          const SizedBox(height: 14),
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _pickEmp,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Row(children: [
                const Icon(Icons.person_outline, color: brandGoldDark),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                      _emp == null ? 'اختر الموظف' : '${_emp!['s_name']}',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: _emp == null
                              ? const Color(0xFF9CA3AF)
                              : brandDark)),
                ),
                const Icon(Icons.keyboard_arrow_down, color: Color(0xFF9CA3AF)),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'المبلغ (ر.ي)',
              border: OutlineInputBorder(),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _note,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'البيان',
              hintText: 'مثال: تأخير 3 أيام • مكافأة شهر • القسط 2 من 6',
              hintStyle: TextStyle(fontSize: 12, color: Color(0xFFB4BBC6)),
              border: OutlineInputBorder(),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _pickDate,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Row(children: [
                const Icon(Icons.event_outlined, color: brandGoldDark),
                const SizedBox(width: 10),
                Text('التاريخ: ${formatDateOnly(_date)}',
                    style: const TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: c, foregroundColor: Colors.white),
              onPressed: _busy ? null : _save,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.check),
              label: Text(
                  _isEdit ? 'حفظ التعديل' : 'إضافة ${_kindNames[_kind]}',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w900)),
            ),
          ),
        ],
      ),
    );
  }
}

class _PeopleSheet extends StatefulWidget {
  final List<Map<String, dynamic>> people;
  const _PeopleSheet({required this.people});
  @override
  State<_PeopleSheet> createState() => _PeopleSheetState();
}

class _PeopleSheetState extends State<_PeopleSheet> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final list = [
      for (final p in widget.people)
        if (_q.isEmpty || '${p['s_name']}'.contains(_q)) p
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(children: [
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _q = v.trim()),
              decoration: const InputDecoration(
                hintText: 'ابحث عن موظف',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(
            child: ListView(children: [
              for (final p in list)
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFFF3E7BE),
                    child: Text('${p['s_name']}'.trim().isEmpty
                        ? '؟'
                        : '${p['s_name']}'.trim()[0]),
                  ),
                  title: Text('${p['s_name']}'),
                  subtitle: Text(roleNames['${p['s_role']}'] ?? ''),
                  onTap: () => Navigator.pop(context, p),
                ),
              if (list.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('لا توجد نتائج'))),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ============================================================ تبويب «العمليات» (الموظف / أمين الصندوق)
/// قيود الإدارة على حسابي فقط (إضافي / خصم / قسط سلفة). كشف الحساب الكامل في تبويب «كشف حسابي».
class StaffOperationsTab extends StatefulWidget {
  final String name;
  const StaffOperationsTab({super.key, required this.name});
  @override
  State<StaffOperationsTab> createState() => _StaffOperationsTabState();
}

class _StaffOperationsTabState extends State<StaffOperationsTab> {
  List<Map<String, dynamic>> _all = [];
  Period _period = Period.month;
  String? _kind;
  bool _loading = true;
  Object? _err;

  @override
  void initState() {
    super.initState();
    appRefresh.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    appRefresh.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = _rows(await supabase.rpc('staff_account'));
      _all = [
        for (final e in r)
          if (e['o_src'] == 'entry' && e['o_voided'] != true) e
      ];
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Widget _filter(String? k, String label) {
    final sel = _kind == k;
    final c = k == null ? brandGold : _kindColors[k]!;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        selected: sel,
        selectedColor: c.withOpacity(0.25),
        onSelected: (_) => setState(() => _kind = k),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return loadingList();
    if (_err != null) return errBox(_err!);

    final shown = [
      for (final r in _all)
        if (_period.contains(_day(r['o_date'])) &&
            (_kind == null || r['o_kind'] == _kind))
          r
    ]..sort((a, b) {
        final c = _day(b['o_date']).compareTo(_day(a['o_date']));
        return c != 0 ? c : _day(b['o_at']).compareTo(_day(a['o_at']));
      });
    num bonus = 0, pen = 0, inst = 0;
    for (final r in shown) {
      final a = toNum(r['o_debit']) > 0 ? toNum(r['o_debit']) : toNum(r['o_credit']);
      if (r['o_kind'] == 'bonus') bonus += a;
      if (r['o_kind'] == 'penalty') pen += a;
      if (r['o_kind'] == 'installment') inst += a;
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 100),
        children: [
          darkCard([
            Text('قيود الإدارة على حسابي • ${_period.label}',
                style: const TextStyle(color: Color(0xFFB8BEC6), fontSize: 12)),
            const SizedBox(height: 8),
            Row(children: [
              statBox('إضافي', formatAmount(bonus), color: const Color(0xFF86EFAC)),
              statBox('خصم', formatAmount(pen), color: const Color(0xFFFCA5A5)),
              statBox('قسط سلفة', formatAmount(inst), color: const Color(0xFF93C5FD)),
            ]),
          ]),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              _filter(null, 'الكل'),
              _filter('bonus', 'إضافي'),
              _filter('penalty', 'خصم'),
              _filter('installment', 'قسط سلفة'),
            ]),
          ),
          PeriodBar(value: _period, onChanged: (p) => setState(() => _period = p)),
          const SizedBox(height: 8),
          if (shown.isEmpty)
            emptyNote('لا توجد قيود في هذه الفترة')
          else
            for (final r in shown) _tile(r),
        ],
      ),
    );
  }

  Widget _tile(Map<String, dynamic> r) {
    final k = '${r['o_kind']}';
    final c = _kindColors[k] ?? brandGold;
    final a = toNum(r['o_debit']) > 0 ? toNum(r['o_debit']) : toNum(r['o_credit']);
    final debit = toNum(r['o_debit']) > 0;
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text('${r['o_note'] ?? ''}',
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w700)),
              ),
              Text('${formatAmount(a)} ر.ي',
                  style: TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w900, color: c)),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              _kindPill(k),
              const SizedBox(width: 8),
              Text(debit ? 'مدين (عليك)' : 'دائن (لك)',
                  style: TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w700, color: c)),
              const SizedBox(width: 8),
              Text(formatDateOnly(_day(r['o_date'])),
                  style: const TextStyle(fontSize: 12, color: Color(0xFF8A93A0))),
              const Spacer(),
              Flexible(
                child: Text('بواسطة ${r['o_by']}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Color(0xFF8A93A0))),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

// ============================================================ تبويب «القيود» (المدير / النائب)
class StaffEntriesTab extends StatefulWidget {
  const StaffEntriesTab({super.key});
  @override
  State<StaffEntriesTab> createState() => _StaffEntriesTabState();
}

class _StaffEntriesTabState extends State<StaffEntriesTab> {
  List<Map<String, dynamic>> _all = [];
  List<Map<String, dynamic>> _people = [];
  Map<String, dynamic>? _emp;
  String? _kind;
  Period _period = Period.month;
  bool _loading = true;
  Object? _err;

  @override
  void initState() {
    super.initState();
    appRefresh.addListener(_load);
    _load();
    _loadPeople();
  }

  @override
  void dispose() {
    appRefresh.removeListener(_load);
    super.dispose();
  }

  Future<void> _loadPeople() async {
    try {
      _people = _rows(await supabase.rpc('staff_pickable'));
    } catch (_) {}
  }

  Future<void> _load() async {
    try {
      _all = _rows(await supabase.rpc('staff_entries_list'));
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pickEmp() async {
    final r = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => _PeopleSheet(people: _people),
    );
    if (r != null) setState(() => _emp = r);
  }

  Future<void> _add() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const AddStaffEntryPage()));
    _load();
  }

  Future<void> _editEntry(Map<String, dynamic> e) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => AddStaffEntryPage(edit: e)));
    if (ok == true) _load();
  }

  Future<void> _delete(Map<String, dynamic> e) async {
    final ok = await confirmDialog(
      context,
      title: 'حذف القيد',
      message:
          'سيُحذف قيد «${_kindNames[e['e_kind']]}» بمبلغ ${formatAmount(toNum(e['e_amount']))} للموظف ${e['e_emp_name']} نهائياً، وسيصله إشعار.',
      confirmText: 'حذف',
      confirmColor: const Color(0xFFDC2626),
    );
    if (!ok) return;
    try {
      await supabase.rpc('staff_entry_delete', params: {'p_id': e['e_id']});
      if (mounted) toastOf(context, 'تم حذف القيد');
      appRefresh.value++;
    } catch (err) {
      if (mounted) toastOf(context, arabicError(err), error: true);
    }
  }

  Widget _kindFilter(String? k, String label) {
    final sel = _kind == k;
    final c = k == null ? brandGold : _kindColors[k]!;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        selected: sel,
        selectedColor: c.withOpacity(0.25),
        onSelected: (_) => setState(() => _kind = k),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return loadingList();
    if (_err != null) return errBox(_err!);

    final shown = [
      for (final e in _all)
        if ((_emp == null || '${e['e_emp_id']}' == '${_emp!['s_id']}') &&
            (_kind == null || e['e_kind'] == _kind) &&
            _period.contains(_day(e['e_date'])))
          e
    ];
    num bonus = 0, pen = 0, inst = 0;
    for (final e in shown) {
      if (e['e_voided'] == true) continue;
      final a = toNum(e['e_amount']);
      if (e['e_kind'] == 'bonus') bonus += a;
      if (e['e_kind'] == 'penalty') pen += a;
      if (e['e_kind'] == 'installment') inst += a;
    }

    return withPdfFab(
      shown.isEmpty
          ? null
          : () => runExport(context, () => shareStatementPdf(
                title: 'كشف قيود الموظفين',
                subtitle:
                    '${_emp == null ? 'كل الموظفين' : _emp!['s_name']} • الفترة: ${_period.label}',
                summary: [
                  MapEntry('إضافي', '${formatAmount(bonus)} ر.ي'),
                  MapEntry('خصم', '${formatAmount(pen)} ر.ي'),
                  MapEntry('قسط سلفة', '${formatAmount(inst)} ر.ي'),
                ],
                headers: const ['التاريخ', 'الموظف', 'البيان', 'النوع', 'المبلغ'],
                flex: const [1.8, 2, 3, 1.6, 1.6],
                rows: [
                  for (final e in shown)
                    [
                      formatDateOnly(_day(e['e_date'])),
                      '${e['e_emp_name']}',
                      '${e['e_note']}${e['e_voided'] == true ? ' (ملغى)' : ''}',
                      _kindNames['${e['e_kind']}'] ?? '',
                      formatAmount(toNum(e['e_amount'])),
                    ]
                ],
                filename: 'staff_entries_${fileStamp()}.pdf',
              )),
      RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 80),
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: _add,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 13),
                decoration: BoxDecoration(
                  color: brandGold,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_circle, color: brandDark),
                    SizedBox(width: 8),
                    Text('إضافة قيد لموظف',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            color: brandDark)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            darkCard([
              Text(_period.label,
                  style: const TextStyle(color: Color(0xFFB8BEC6), fontSize: 12)),
              const SizedBox(height: 8),
              Row(children: [
                statBox('إضافي', formatAmount(bonus),
                    color: const Color(0xFF86EFAC)),
                statBox('خصم', formatAmount(pen),
                    color: const Color(0xFFFCA5A5)),
                statBox('قسط سلفة', formatAmount(inst),
                    color: const Color(0xFF93C5FD)),
              ]),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _pickEmp,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: Row(children: [
                      const Icon(Icons.person_search_outlined,
                          size: 18, color: brandGoldDark),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                            _emp == null ? 'كل الموظفين' : '${_emp!['s_name']}',
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w800)),
                      ),
                      if (_emp != null)
                        InkWell(
                          onTap: () => setState(() => _emp = null),
                          child: const Icon(Icons.close, size: 18),
                        ),
                    ]),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                _kindFilter(null, 'الكل'),
                _kindFilter('bonus', 'إضافي'),
                _kindFilter('penalty', 'خصم'),
                _kindFilter('installment', 'قسط سلفة'),
              ]),
            ),
            PeriodBar(value: _period, onChanged: (p) => setState(() => _period = p)),
            const SizedBox(height: 8),
            if (shown.isEmpty)
              emptyNote('لا توجد قيود مطابقة')
            else
              for (final e in shown) _entryTile(e),
          ],
        ),
      ),
    );
  }

  Widget _entryTile(Map<String, dynamic> e) {
    final k = '${e['e_kind']}';
    final c = _kindColors[k] ?? brandGold;
    final voided = e['e_voided'] == true;
    return Opacity(
      opacity: voided ? 0.5 : 1,
      child: Card(
        elevation: 0,
        color: Colors.white,
        margin: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child: Text('${e['e_emp_name']}',
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w900)),
                ),
                Text('${formatAmount(toNum(e['e_amount']))} ر.ي',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: c,
                        decoration: voided ? TextDecoration.lineThrough : null)),
              ]),
              const SizedBox(height: 4),
              Text('${e['e_note']}', style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 6),
              Row(children: [
                _kindPill(k),
                const SizedBox(width: 8),
                Text(formatDateOnly(_day(e['e_date'])),
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFF8A93A0))),
                const SizedBox(width: 8),
                Flexible(
                  child: Text('بواسطة ${e['e_by']}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF8A93A0))),
                ),
                if (voided)
                  const Text('  •  ملغى',
                      style: TextStyle(fontSize: 12, color: Color(0xFFDC2626))),
                const Spacer(),
                if (can('entries_edit'))
                  InkWell(
                    onTap: () => _editEntry(e),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(Icons.edit_outlined,
                          size: 20, color: Color(0xFF5B6572)),
                    ),
                  ),
                if (can('entries_delete'))
                  InkWell(
                    onTap: () => _delete(e),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(Icons.delete_outline,
                          size: 20, color: Color(0xFFDC2626)),
                    ),
                  ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
