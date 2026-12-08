import 'package:flutter/material.dart';

import 'account_tabs.dart';
import 'app_state.dart';
import 'brand.dart';
import 'main.dart' show supabase, roleNames;
import 'ops_actions.dart';
import 'pdf_export.dart';
import 'period_filter.dart';
import 'staff_schedule_page.dart';
import 'utils.dart';

/// قيود الموظفين: إضافي (دائن) • خصم (مدين) • قسط سلفة (دائن).
/// لا تؤثر على صندوق المؤسسة إطلاقاً.

const _kindNames = <String, String>{
  'bonus': 'إضافي',
  'penalty': 'خصم',
  'installment': 'قسط سلفة',
  'journal': 'قيد',
<<<<<<< HEAD
  'voucher': 'سند صرف',
  'journal_debit': 'قيد مدين',
  'journal_credit': 'قيد دائن',
  'salary_part': 'دفعة راتب',
  'salary_proof': 'إثبات راتب',
=======
  'journal_debit': 'قيد مدين',
  'journal_credit': 'قيد دائن',
  'salary_part': 'دفعة راتب',
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
};
const _kindColors = <String, Color>{
  'bonus': Color(0xFF16A34A),
  'penalty': Color(0xFFDC2626),
  'installment': Color(0xFF2563EB),
  'journal': Color(0xFF7C3AED),
<<<<<<< HEAD
  'voucher': Color(0xFFB45309),
  'journal_debit': Color(0xFFDC2626),
  'journal_credit': Color(0xFF16A34A),
  'salary_part': Color(0xFF0E7490),
  'salary_proof': Color(0xFFDC2626),
=======
  'journal_debit': Color(0xFFDC2626),
  'journal_credit': Color(0xFF16A34A),
  'salary_part': Color(0xFF0E7490),
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
};
const _kindIcons = <String, IconData>{
  'bonus': Icons.add_circle_outline,
  'penalty': Icons.remove_circle_outline,
  'installment': Icons.payments_outlined,
  'journal': Icons.account_balance_outlined,
<<<<<<< HEAD
  'voucher': Icons.request_quote_outlined,
  'journal_debit': Icons.remove_circle_outline,
  'journal_credit': Icons.add_circle_outline,
  'salary_part': Icons.savings_outlined,
  'salary_proof': Icons.receipt_long_outlined,
};

/// الأنواع التي يؤكَّد قيدها في النظام المحاسبي (✓ من أمين الصندوق)
const _bookable = {'bonus', 'penalty', 'journal_debit', 'journal_credit'};

/// «حسابية»: تؤثر محاسبياً على رصيد المستخدم وتظهر في كشف حسابه
const _acctKinds = {
  'bonus', 'penalty', 'journal_debit', 'journal_credit', 'salary_proof', 'voucher'
};

/// «نظامية»: تنظّم أقساط وسقوف السحب (أقساط السلف والسلف الطارئة)
const _sysKinds = {'installment', 'salary_part'};

bool _isJournal(String k) => k.startsWith('journal');

/// تبديل القسم: حسابية / نظامية
Widget _secSwitch(String sec, ValueChanged<String> on) {
  Widget one(String v, String label, IconData ic) {
    final sel = sec == v;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => on(v),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: sel ? brandDark : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: sel ? brandDark : const Color(0xFFE5E7EB)),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(ic, size: 18, color: sel ? brandGold : const Color(0xFF6B7280)),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                    color: sel ? Colors.white : brandDark)),
          ]),
        ),
      ),
    );
  }

  return Row(children: [
    one('acct', 'حسابية', Icons.account_balance_wallet_outlined),
    const SizedBox(width: 8),
    one('sys', 'نظامية', Icons.tune),
  ]);
}

/// صندوق معلومات قابل للنقر لتصفية العمليات التي يحتويها
Widget _tapBox(String label, String value, Color color, bool sel, VoidCallback on) {
  return Expanded(
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: on,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: sel ? Colors.white.withOpacity(0.10) : Colors.transparent,
          border: Border.all(color: sel ? brandGold : Colors.transparent),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFB8BEC6), fontSize: 11)),
          const SizedBox(height: 2),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: color, fontSize: 14.5, fontWeight: FontWeight.bold)),
        ]),
      ),
    ),
  );
}
/// الأنواع القابلة للتعديل من نموذج القيد القديم
const _editable = {
  'bonus',
  'penalty',
  'installment',
  'journal_debit',
  'journal_credit'
=======
  'journal_debit': Icons.remove_circle_outline,
  'journal_credit': Icons.add_circle_outline,
  'salary_part': Icons.savings_outlined,
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
};

/// الأنواع التي يؤكَّد قيدها في النظام المحاسبي (✓ من أمين الصندوق)
const _bookable = {'bonus', 'penalty', 'journal_debit', 'journal_credit'};
/// الأنواع القابلة للتعديل من نموذج القيد القديم
const _editable = {'bonus', 'penalty', 'installment'};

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

<<<<<<< HEAD
/// صفحة «قيود الموظفين» (تُفتح من إدارة الموظفين أو من القيود غير المقيدة)
class StaffEntriesPage extends StatelessWidget {
  final Map<String, dynamic>? initialEmp;
  final String? initialBook;
  final Period? initialPeriod;
  final String? highlightEntryId;
  const StaffEntriesPage({
    super.key,
    this.initialEmp,
    this.initialBook,
    this.initialPeriod,
    this.highlightEntryId,
  });
=======
/// صفحة «قيود الموظفين» (تُفتح من إدارة الموظفين)
class StaffEntriesPage extends StatelessWidget {
  const StaffEntriesPage({super.key});
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: brandBg,
        appBar: AppBar(
          backgroundColor: brandDark,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: Colors.white),
          title: const Text('قيود الموظفين',
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Colors.white)),
        ),
<<<<<<< HEAD
        body: StaffEntriesTab(
          initialEmp: initialEmp,
          initialBook: initialBook,
          initialPeriod: initialPeriod,
          highlightEntryId: highlightEntryId,
        ),
=======
        body: const StaffEntriesTab(),
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
      ),
    );
  }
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

  // تبويب «قيد»
  String _jMode = 'optional'; // optional | periodic
  String _jSide = 'debit'; // debit | credit | transfer
  List<Map<String, dynamic>> _multi = []; // الموظفون المحدَّدون
<<<<<<< HEAD
  bool _noCap = false; // القيد لا يؤثر على الرصيد المتاح
  bool _vGeneral = false; // سند الصرف إلى المصاريف العامة
  bool _vNotify = false; // توجيه لأمين الصندوق بالصرف (يصله إشعار)
  bool _vDeposit = false; // سند صرف: false = صندوق ، true = إيداع (غير مفعّل بعد)
  String? _vWallet;
  List<String> _wallets = const [];
  final TextEditingController _vWalletNo = TextEditingController();

  Future<void> _loadWallets() async {
    if (_wallets.isNotEmpty) return;
    try {
      final rows = await supabase
          .from('wallets')
          .select('name')
          .eq('active', true)
          .order('sort_order');
      if (mounted) setState(() => _wallets = [for (final r in rows) '${r['name']}']);
    } catch (_) {}
  }

  Future<void> _pickWallet() async {
    await _loadWallets();
    if (!mounted) return;
    if (_wallets.isEmpty) {
      toastOf(context, 'لا توجد محافظ مسجَّلة في النظام حالياً', error: true);
      return;
    }
    final w = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final x in _wallets)
            ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: Text(x),
              selected: _vWallet == x,
              onTap: () => Navigator.pop(ctx, x),
            ),
        ]),
      ),
    );
    if (w != null) setState(() => _vWallet = w);
  }

  // الإدخال المتعدد: مبلغ وبيان لكل موظف (فارغ = يُعتمد المبلغ/البيان الموحَّد)
  final Map<String, TextEditingController> _rowAmt = {};
  final Map<String, TextEditingController> _rowNote = {};
  final Set<String> _amtEdited = {};
  List<String> _hist = []; // بيانات سابقة للإدخال السريع

  // القيد الدوري للرواتب (دائن لعدة موظفين بمبالغ رواتبهم)
  List<Map<String, dynamic>> _perEmps = [];
  final Set<String> _perSel = {};
  final Map<String, TextEditingController> _perAmt = {};
  final Map<String, TextEditingController> _perNote = {};
  bool _perLoading = false;
  bool _perLoaded = false;
=======
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f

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
      _loadHist();
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _vWalletNo.dispose();
    for (final c in _rowAmt.values) {
      c.dispose();
    }
    for (final c in _rowNote.values) {
      c.dispose();
    }
    for (final c in _perAmt.values) {
      c.dispose();
    }
    for (final c in _perNote.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadPeriodic() async {
    if (_perLoaded || _perLoading) return;
    setState(() => _perLoading = true);
    try {
      final now = DateTime.now();
      final r = _rows(await supabase.rpc('salary_list', params: {
        'p_month': '${now.year}-${now.month.toString().padLeft(2, '0')}-01',
      }));
      for (final c in _perAmt.values) {
        c.dispose();
      }
      for (final c in _perNote.values) {
        c.dispose();
      }
      _perAmt.clear();
      _perNote.clear();
      _perSel.clear();
      _perEmps = r;
      for (final e in r) {
        final id = '${e['s_id']}';
        final sal = e['s_salary'] == null ? null : toNum(e['s_salary']);
        _perAmt[id] = TextEditingController(
            text: sal == null || sal <= 0 ? '' : formatAmount(sal).replaceAll(',', ''));
        _perNote[id] = TextEditingController();
        if (sal != null && sal > 0) _perSel.add(id);
      }
      _perLoaded = true;
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
    if (mounted) setState(() => _perLoading = false);
  }

  Future<void> _savePeriodic() async {
    final main = _note.text.trim();
    if (main.isEmpty) {
      return toastOf(context, 'اكتب البيان الرئيسي (إجباري)', error: true);
    }
    final items = <Map<String, dynamic>>[];
    for (final e in _perEmps) {
      final id = '${e['s_id']}';
      if (!_perSel.contains(id)) continue;
      final a = _numOf(_perAmt[id]?.text ?? '');
      if (a == null || a <= 0) {
        return toastOf(context, 'مبلغ ${e['s_name']} غير صحيح', error: true);
      }
      final n = (_perNote[id]?.text ?? '').trim();
      items.add({'id': e['s_id'], 'name': '${e['s_name']}', 'amt': a, 'note': n.isEmpty ? main : n});
    }
    if (items.isEmpty) {
      return toastOf(context, 'حدّد موظفاً واحداً على الأقل', error: true);
    }
    num total = 0;
    for (final i in items) {
      total += i['amt'] as num;
    }
    final ok = await confirmDialog(
      context,
      title: 'قيد دوري دائن',
      message: '${items.length} موظف • الإجمالي ${formatAmount(total)} ر.ي\n'
          'البيان: $main\nسيصل كل موظف إشعار بقيده.',
      confirmText: 'تنفيذ',
    );
    if (!ok) return;
    setState(() => _busy = true);
    final ds =
        '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';
    var done = 0;
    try {
      final groups = <String, List<Map<String, dynamic>>>{};
      for (final i in items) {
        groups.putIfAbsent('${i['amt']}|${i['note']}', () => []).add(i);
      }
      for (final g in groups.values) {
        await supabase.rpc('staff_journal_add', params: {
          'p_emps': [for (final i in g) i['id']],
          'p_side': 'credit',
          'p_amount': g.first['amt'],
          'p_note': g.first['note'],
          'p_date': ds,
          'p_no_cap': false,
        });
        done += g.length;
      }
      if (!mounted) return;
      toastOf(context, 'تم تسجيل القيد الدوري لـ $done موظفاً');
      appRefresh.value++;
      _note.clear();
      for (final c in _perNote.values) {
        c.clear();
      }
      _loadHist();
      setState(() => _busy = false);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toastOf(
            context,
            done > 0
                ? 'تم تسجيل $done من ${items.length} ثم تعذّر الباقي: ${arabicError(e)}'
                : arabicError(e),
            error: true);
        if (done > 0) appRefresh.value++;
      }
    }
  }

  Widget _periodicBody() {
    const c = Color(0xFF16A34A);
    if (_perLoading) {
      return const Padding(
          padding: EdgeInsets.all(30),
          child: Center(child: CircularProgressIndicator()));
    }
    final allOn = _perEmps.isNotEmpty && _perSel.length == _perEmps.length;
    num total = 0;
    for (final e in _perEmps) {
      final id = '${e['s_id']}';
      if (_perSel.contains(id)) total += _numOf(_perAmt[id]?.text ?? '') ?? 0;
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text(
          'قيد دائن (له) لعدة موظفين بمبالغ رواتبهم المحدّدة، ويمكن تعديل أي مبلغ. '
          'يصل كل موظف إشعار بقيده.',
          style: TextStyle(fontSize: 12, color: Color(0xFF6B7280), height: 1.5)),
      const SizedBox(height: 10),
      TextField(
        controller: _note,
        maxLines: 2,
        decoration: _fieldDec('البيان الرئيسي (إجباري)',
            hint: 'مثال: راتب شهر ${DateTime.now().month}'),
      ),
      if (_hist.isNotEmpty) ...[
        const SizedBox(height: 6),
        SizedBox(
          height: 34,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final h in _hist.take(15))
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(h.length > 28 ? '${h.substring(0, 28)}…' : h,
                        style: const TextStyle(fontSize: 11.5)),
                    onPressed: () => setState(() {
                      _note.text = h;
                      _note.selection =
                          TextSelection.collapsed(offset: h.length);
                    }),
                  ),
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: Text('الموظفون (${_perSel.length} من ${_perEmps.length})',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
        ),
        TextButton(
          onPressed: () => setState(() {
            if (allOn) {
              _perSel.clear();
            } else {
              _perSel.addAll([for (final e in _perEmps) '${e['s_id']}']);
            }
          }),
          child: Text(allOn ? 'إلغاء تحديد الكل' : 'تحديد الكل'),
        ),
      ]),
      if (_perEmps.isEmpty) emptyNote('لا يوجد موظفون'),
      for (final e in _perEmps) _periodicRow(e),
      const SizedBox(height: 8),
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
      const SizedBox(height: 12),
      SizedBox(
        height: 50,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: c, foregroundColor: Colors.white),
          onPressed: _busy ? null : _savePeriodic,
          icon: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.check),
          label: Text('تسجيل القيد الدوري • ${formatAmount(total)} ر.ي',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
        ),
      ),
    ]);
  }

  Widget _periodicRow(Map<String, dynamic> e) {
    final id = '${e['s_id']}';
    final on = _perSel.contains(id);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(4, 8, 10, 8),
      decoration: BoxDecoration(
        color: on ? Colors.white : const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(children: [
        Row(children: [
          Checkbox(
            value: on,
            activeColor: const Color(0xFF16A34A),
            onChanged: (v) => setState(() {
              if (v == true) {
                _perSel.add(id);
              } else {
                _perSel.remove(id);
              }
            }),
          ),
          Expanded(
            child: Text('${e['s_name']}',
                style: const TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w900)),
          ),
          SizedBox(
            width: 110,
            child: TextField(
              controller: _perAmt[id],
              enabled: on,
              onChanged: (_) => setState(() {}),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              decoration: _fieldDec('المبلغ'),
            ),
          ),
        ]),
        if (on)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 40, top: 6),
            child: TextField(
              controller: _perNote[id],
              decoration: _fieldDec('بيان خاص (اختياري)'),
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
      ]),
    );
  }

  Future<void> _loadHist() async {
    try {
      final r = _rows(await supabase.rpc('staff_note_history'));
      _hist = [for (final x in r) '${x['n_note']}'];
      if (mounted) setState(() {});
    } catch (_) {}
  }

  /// يُنشئ/يحذف حقول المبلغ والبيان لكل موظف محدَّد
  void _syncRows() {
    final ids = {for (final m in _multi) '${m['s_id']}'};
    for (final id in _rowAmt.keys.toList()) {
      if (!ids.contains(id)) {
        _rowAmt.remove(id)?.dispose();
        _rowNote.remove(id)?.dispose();
        _amtEdited.remove(id);
      }
    }
    for (final id in ids) {
      _rowAmt.putIfAbsent(id, () => TextEditingController(text: _amount.text));
      _rowNote.putIfAbsent(id, () => TextEditingController());
    }
    // موظف واحد: التفاصيل مخفية، فنُعيد حقوله إلى المبلغ والبيان الرئيسيين
    if (ids.length <= 1) {
      _amtEdited.clear();
      for (final id in ids) {
        _rowAmt[id]!.text = _amount.text;
        _rowNote[id]!.clear();
      }
    }
  }

  void _unifiedAmountChanged() {
    for (final e in _rowAmt.entries) {
      if (!_amtEdited.contains(e.key)) e.value.text = _amount.text;
    }
    setState(() {});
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

  Future<void> _pickMulti() async {
    final r = await showModalBottomSheet<List<Map<String, dynamic>>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => _MultiPeopleSheet(
        people: [
          for (final p in _people)
            if (!(_jSide == 'transfer' && '${p['s_id']}' == '${_emp?['s_id']}')) p
        ],
        initial: {for (final m in _multi) '${m['s_id']}'},
      ),
    );
<<<<<<< HEAD
    if (r != null) {
      setState(() => _multi = r);
      _syncRows();
    }
  }

  num? _numOf(String t) {
    const ar = '٠١٢٣٤٥٦٧٨٩';
    var x = t.replaceAll(',', '').trim();
    for (var i = 0; i < ar.length; i++) {
      x = x.replaceAll(ar[i], '$i');
    }
    return num.tryParse(x);
  }

  /// حفظ قيد لعدة موظفين: لكل موظف مبلغ وبيان (أو المبلغ والبيان الموحَّدان)
  /// سند صرف: صرف مباشر من الصندوق؛ لموظفين (يؤكدون الاستلام) أو للمصاريف العامة
  /// تحذير: لنفس المستخدم قيد/سند سابق بنفس المبلغ ونفس التاريخ
  Future<String> _dupWarn(List<Map<String, dynamic>> items) async {
    try {
      final withId = [for (final i in items) if (i['id'] != null) i];
      if (withId.isEmpty) return '';
      final ds =
          '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';
      final r = _rows(await supabase.rpc('staff_dup_check', params: {
        'p_emps': [for (final i in withId) i['id']],
        'p_amounts': [for (final i in withId) i['amt']],
        'p_date': ds,
      }));
      if (r.isEmpty) return '';
      final names = {
        for (final d in r)
          '• ${d['d_name']}: ${formatAmount(toNum(d['d_amount']))}'
      }.join('\n');
      return '\n⚠️ تنبيه: يوجد قيد أو سند سابق بنفس المبلغ ونفس التاريخ لـ:\n$names\nتأكد أنه ليس تكراراً.\n';
    } catch (_) {
      return '';
    }
  }

  Future<void> _saveVoucher() async {
    if (_vDeposit) {
      if (_vWallet == null) {
        return toastOf(context, 'اختر المحفظة', error: true);
      }
      if (_vWalletNo.text.trim().isEmpty) {
        return toastOf(context, 'أدخل رقم الإيداع', error: true);
      }
      return toastOf(context,
          'سند الإيداع غير مفعّل حالياً ولم يُحفظ شيء. اختر «صندوق» لتسجيل السند.',
          error: true);
    }
    final today = DateTime.now();
    if (DateTime(_date.year, _date.month, _date.day)
        .isAfter(DateTime(today.year, today.month, today.day))) {
      return toastOf(context, 'لا يمكن أن يكون تاريخ السند في المستقبل', error: true);
    }
    final main = _note.text.trim();
    final items = <Map<String, dynamic>>[];
    if (_vGeneral) {
      final a = _numOf(_amount.text);
      if (a == null || a <= 0) return toastOf(context, 'أدخل مبلغاً صحيحاً', error: true);
      if (main.isEmpty) return toastOf(context, 'اكتب البيان', error: true);
      items.add({'name': 'المصاريف العامة', 'amt': a, 'note': main});
    } else {
      if (_multi.isEmpty) {
        return toastOf(context, 'اختر موظفاً واحداً على الأقل', error: true);
      }
      for (final m in _multi) {
        final id = '${m['s_id']}';
        final a = _numOf(_rowAmt[id]?.text ?? _amount.text);
        if (a == null || a <= 0) {
          return toastOf(context, 'مبلغ ${m['s_name']} غير صحيح', error: true);
        }
        final n = (_rowNote[id]?.text ?? '').trim();
        items.add({
          'id': m['s_id'],
          'name': '${m['s_name']}',
          'amt': a,
          'note': n.isEmpty ? main : n
        });
      }
    }
    num total = 0;
    for (final i in items) {
      total += i['amt'] as num;
    }
    final lines = items
        .map((i) => '• ${i['name']}: ${formatAmount(i['amt'] as num)}')
        .join('\n');
    final dup = await _dupWarn(items);
    if (!mounted) return;
    final ok = await confirmDialog(
      context,
      title: 'سند صرف',
      message: '$lines$dup\nالإجمالي: ${formatAmount(total)} ر.ي\n'
          '${_vGeneral ? 'يُخصم من الصندوق ويُسجَّل في المصاريف العامة.' : 'يُخصم من الصندوق فوراً، ويُسجَّل في حساب الموظف بعد تأكيده الاستلام، ويُحتسب من سقفه.'}',
=======
    if (r != null) setState(() => _multi = r);
  }

  Future<void> _saveJournal() async {
    final amt = num.tryParse(_amount.text.replaceAll(',', '').trim());
    final transfer = _jSide == 'transfer';
    if (transfer && _emp == null) {
      return toastOf(context, 'اختر الموظف المحوَّل منه', error: true);
    }
    if (_multi.isEmpty) {
      return toastOf(context,
          transfer ? 'اختر الموظف أو الموظفين المحوَّل إليهم' : 'اختر موظفاً واحداً على الأقل',
          error: true);
    }
    if (amt == null || amt <= 0) {
      return toastOf(context, 'أدخل مبلغاً صحيحاً أكبر من صفر', error: true);
    }
    if (_note.text.trim().isEmpty) {
      return toastOf(context, 'اكتب البيان', error: true);
    }
    final names = _multi.map((m) => '${m['s_name']}').join('، ');
    final side = _jSide == 'debit' ? 'مدين (عليه)' : 'دائن (له)';
    final ok = await confirmDialog(
      context,
      title: transfer ? 'نقل بين الحسابات' : 'قيد $side',
      message: transfer
          ? 'من: ${_emp!['s_name']}\nإلى: $names\nلكل موظف: ${formatAmount(amt)} ر.ي'
              '${_multi.length > 1 ? '\nإجمالي المخصوم من المحوَّل منه: ${formatAmount(amt * _multi.length)} ر.ي' : ''}'
          : '$names\nالمبلغ لكل موظف: ${formatAmount(amt)} ر.ي',
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
      confirmText: 'تنفيذ',
    );
    if (!ok) return;
    setState(() => _busy = true);
<<<<<<< HEAD
    final ds =
        '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';
    try {
      await supabase.rpc('voucher_add', params: {
        'p_target': _vGeneral ? 'general' : 'users',
        'p_date': ds,
        'p_notify': !_vGeneral && _vNotify,
        'p_items': [
          for (final i in items)
            {
              if (!_vGeneral) 'user_id': i['id'],
              'amount': i['amt'],
              'note': i['note'],
            }
        ],
      });
      if (!mounted) return;
      toastOf(context, 'تم تسجيل سند الصرف');
      appRefresh.value++;
      for (final c in _rowAmt.values) {
        c.dispose();
      }
      for (final c in _rowNote.values) {
        c.dispose();
      }
      setState(() {
        _rowAmt.clear();
        _rowNote.clear();
        _amtEdited.clear();
=======
    try {
      final ds =
          '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';
      if (transfer) {
        await supabase.rpc('staff_transfer', params: {
          'p_from': _emp!['s_id'],
          'p_to': [for (final m in _multi) m['s_id']],
          'p_amount': amt,
          'p_note': _note.text.trim(),
          'p_date': ds,
        });
      } else {
        await supabase.rpc('staff_journal_add', params: {
          'p_emps': [for (final m in _multi) m['s_id']],
          'p_side': _jSide,
          'p_amount': amt,
          'p_note': _note.text.trim(),
          'p_date': ds,
        });
      }
      if (!mounted) return;
      toastOf(context, 'تم تسجيل القيد');
      appRefresh.value++;
      setState(() {
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
        _amount.clear();
        _note.clear();
        _multi = [];
        _busy = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toastOf(context, arabicError(e), error: true);
      }
    }
  }

<<<<<<< HEAD
  Future<void> _saveMulti() async {
    if (_kind == 'voucher') return _saveVoucher();
    final journal = _kind == 'journal';
    final transfer = journal && _jSide == 'transfer';
    if (transfer && _emp == null) {
      return toastOf(context, 'اختر الموظف المحوَّل منه', error: true);
    }
    if (_multi.isEmpty) {
      return toastOf(context,
          transfer ? 'اختر الموظف أو الموظفين المحوَّل إليهم' : 'اختر موظفاً واحداً على الأقل',
          error: true);
    }
    final main = _note.text.trim();
    final items = <Map<String, dynamic>>[]; // id, name, amt, note
    for (final m in _multi) {
      final id = '${m['s_id']}';
      final a = _numOf(_rowAmt[id]?.text ?? _amount.text);
      if (a == null || a <= 0) {
        return toastOf(context, 'مبلغ ${m['s_name']} غير صحيح', error: true);
      }
      final n = (_rowNote[id]?.text ?? '').trim();
      final note = n.isEmpty ? main : n;
      if (note.isEmpty) {
        return toastOf(context, 'اكتب البيان (الموحَّد أو الخاص بـ ${m['s_name']})',
            error: true);
      }
      items.add({'id': m['s_id'], 'name': '${m['s_name']}', 'amt': a, 'note': note});
    }
    num total = 0;
    for (final i in items) {
      total += i['amt'] as num;
    }
    final title = transfer
        ? 'نقل بين الحسابات'
        : journal
            ? (_jSide == 'debit' ? 'قيد مدين (عليه)' : 'قيد دائن (له)')
            : _kindNames[_kind]!;
    final lines = items
        .map((i) => '• ${i['name']}: ${formatAmount(i['amt'] as num)}')
        .join('\n');
    final dup = transfer ? '' : await _dupWarn(items);
    if (!mounted) return;
    final ok = await confirmDialog(
      context,
      title: title,
      message: '${transfer ? 'من: ${_emp!['s_name']}\n' : ''}$lines$dup\n'
          'الإجمالي: ${formatAmount(total)} ر.ي'
          '${items.length == 1 && !journal ? '\nسيصل الموظف إشعار بهذا القيد.' : ''}',
      confirmText: 'تنفيذ',
    );
    if (!ok) return;
    setState(() => _busy = true);
    final ds =
        '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';
    var done = 0;
    try {
      // تجميع الموظفين ذوي المبلغ والبيان المتطابقين في استدعاء واحد (للقيود المحاسبية)
      if (journal) {
        final groups = <String, List<Map<String, dynamic>>>{};
        for (final i in items) {
          groups.putIfAbsent('${i['amt']}|${i['note']}', () => []).add(i);
        }
        for (final g in groups.values) {
          if (transfer) {
            await supabase.rpc('staff_transfer', params: {
              'p_from': _emp!['s_id'],
              'p_to': [for (final i in g) i['id']],
              'p_amount': g.first['amt'],
              'p_note': g.first['note'],
              'p_date': ds,
              'p_no_cap': _noCap,
            });
          } else {
            await supabase.rpc('staff_journal_add', params: {
              'p_emps': [for (final i in g) i['id']],
              'p_side': _jSide,
              'p_amount': g.first['amt'],
              'p_note': g.first['note'],
              'p_date': ds,
              'p_no_cap': _noCap,
            });
          }
          done += g.length;
        }
      } else {
        for (final i in items) {
          await supabase.rpc('staff_entry_add', params: {
            'p_emp': i['id'],
            'p_kind': _kind,
            'p_amount': i['amt'],
            'p_note': i['note'],
            'p_date': ds,
          });
          done++;
        }
      }
      if (!mounted) return;
      toastOf(context, items.length == 1 ? 'تم تسجيل القيد' : 'تم تسجيل القيد لـ $done موظفين');
      appRefresh.value++;
      for (final c in _rowAmt.values) {
        c.dispose();
      }
      for (final c in _rowNote.values) {
        c.dispose();
      }
      setState(() {
        _rowAmt.clear();
        _rowNote.clear();
        _amtEdited.clear();
        _amount.clear();
        _note.clear();
        _multi = [];
        _noCap = false;
        _busy = false;
      });
      _loadHist();
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toastOf(
            context,
            done > 0
                ? 'تم تسجيل $done من ${items.length} ثم تعذّر الباقي: ${arabicError(e)}'
                : arabicError(e),
            error: true);
        if (done > 0) appRefresh.value++;
      }
    }
  }

=======
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
  Future<void> _pickDate() async {
    final d = await pickDayQuick(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2024),
      lastDate: DateTime.now().add(const Duration(days: 60)),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _save() async {
<<<<<<< HEAD
    if (!_isEdit) return _saveMulti();
=======
    if (_kind == 'journal') return _saveJournal();
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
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
<<<<<<< HEAD
      case 'voucher':
        return 'صرف مباشر من الصندوق ضمن سقف الموظف؛ يكفي أن يؤكد الموظف الاستلام. يمكنك تحديد التاريخ وعدة موظفين، أو الصرف إلى المصاريف العامة.';
      case 'journal_debit':
        return 'قيد مدين (عليه): يخصم من رصيد الموظف ولا يمس الصندوق.';
      case 'journal_credit':
        return 'قيد دائن (له): يزيد رصيد الموظف ولا يمس الصندوق.';
=======
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
      case 'journal':
        return 'قيد محاسبي في حساب الموظف: مدين أو دائن (مثل رصيد سابق) أو نقل بين الحسابات. لا يمس الصندوق.';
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
            if (_isEdit && _isJournal(_kind)) ...[
              _kindChip('journal_debit'),
              const SizedBox(width: 8),
              _kindChip('journal_credit'),
            ] else ...[
            _kindChip('bonus'),
            const SizedBox(width: 8),
            _kindChip('penalty'),
<<<<<<< HEAD
            ],
            // «قسط سلفة» اليدوي أُخفي عند الإضافة (الأقساط من جدول الرواتب)؛ يبقى للتعديل فقط
            if (_isEdit && _kind == 'installment') ...[
              const SizedBox(width: 8),
              _kindChip('installment'),
            ],
=======
            const SizedBox(width: 8),
            _kindChip('installment'),
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
            if (!_isEdit && can('entries_journal')) ...[
              const SizedBox(width: 8),
              _kindChip('journal'),
            ],
<<<<<<< HEAD
            if (!_isEdit && can('entries_voucher')) ...[
              const SizedBox(width: 8),
              _kindChip('voucher'),
            ],
=======
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
          ]),
          const SizedBox(height: 8),
          Text(_hint,
              style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280))),
          const SizedBox(height: 14),
<<<<<<< HEAD
          if (_kind == 'journal')
            ..._journalForm()
          else if (!_isEdit)
            ..._multiBody(false)
          else ...[
=======
          if (_kind == 'journal') ..._journalForm() else ...[
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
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
        ],
      ),
    );
  }

  // ---------------------------------------------------------- تبويب «قيد»
  Widget _segBtn(String label, bool sel, VoidCallback onTap, {Color? color}) {
    final c = color ?? brandDark;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: sel ? c : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: sel ? c : const Color(0xFFE5E7EB)),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  color: sel ? Colors.white : brandDark)),
        ),
      ),
    );
  }

  Widget _pickerBox(IconData icon, String text, bool empty, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Row(children: [
          Icon(icon, color: brandGoldDark),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: empty ? const Color(0xFF9CA3AF) : brandDark)),
          ),
          const Icon(Icons.keyboard_arrow_down, color: Color(0xFF9CA3AF)),
        ]),
      ),
    );
  }

<<<<<<< HEAD
  InputDecoration _fieldDec(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        hintStyle: const TextStyle(fontSize: 12, color: Color(0xFFB4BBC6)),
        border: const OutlineInputBorder(),
        filled: true,
        fillColor: Colors.white,
        isDense: true,
      );

  /// الجزء المشترك للإدخال المتعدد (مبلغ وبيان موحَّدان + صف لكل موظف)
  List<Widget> _multiBody(bool journal) {
    final transfer = journal && _jSide == 'transfer';
    final c = journal ? const Color(0xFF7C3AED) : _kindColors[_kind]!;
    final vGen = _kind == 'voucher' && _vGeneral;
    return [
      if (_kind == 'voucher') ...[
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
                value: false,
                label: Text('صندوق'),
                icon: Icon(Icons.point_of_sale_outlined)),
            ButtonSegment(
                value: true,
                label: Text('إيداع'),
                icon: Icon(Icons.account_balance_wallet_outlined)),
          ],
          selected: {_vDeposit},
          onSelectionChanged: (v) {
            setState(() => _vDeposit = v.first);
            if (v.first) _loadWallets();
          },
        ),
        const SizedBox(height: 10),
        if (_vDeposit) ...[
          _pickerBox(Icons.account_balance_wallet_outlined,
              _vWallet ?? 'اختر المحفظة', _vWallet == null, _pickWallet),
          const SizedBox(height: 10),
          TextField(
            controller: _vWalletNo,
            keyboardType: TextInputType.phone,
            decoration: _fieldDec('رقم الإيداع'),
          ),
          const SizedBox(height: 6),
          const Text('سند الإيداع غير مفعّل حالياً (لا يؤثر على الصندوق ولا يُحفظ).',
              style: TextStyle(fontSize: 11.5, color: Color(0xFFB45309))),
          const SizedBox(height: 10),
        ],
      ],
      if (_kind == 'voucher') ...[
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('إلى موظفين'), icon: Icon(Icons.groups_outlined)),
            ButtonSegment(value: true, label: Text('المصاريف العامة'), icon: Icon(Icons.storefront_outlined)),
          ],
          selected: {_vGeneral},
          onSelectionChanged: (v) => setState(() => _vGeneral = v.first),
        ),
        const SizedBox(height: 10),
      ],
      if (_kind == 'voucher' && !vGen) ...[
        SwitchListTile(
          value: _vNotify,
          onChanged: (v) => setState(() => _vNotify = v),
          activeColor: c,
          contentPadding: EdgeInsets.zero,
          title: const Text('توجيه لأمين الصندوق بالصرف (إشعاره)',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
          subtitle: Text(
              _vNotify
                  ? 'سند صادر من الإدارة: يصل أمين الصندوق إشعار بالصرف.'
                  : 'أمين الصندوق صرف المبلغ فعلاً ورفع به للإدارة: لا يصله إشعار.',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280))),
        ),
      ],
      if (!journal && !vGen) ...[
        _pickerBox(
            Icons.groups_outlined,
            _multi.isEmpty
                ? 'اختر موظفاً أو عدة موظفين'
                : (_multi.length == 1
                    ? '${_multi.first['s_name']}'
                    : '${_multi.length} موظفين: ${_multi.map((m) => m['s_name']).join('، ')}'),
            _multi.isEmpty,
            _pickMulti),
        const SizedBox(height: 10),
      ],
      TextField(
        controller: _amount,
        onChanged: (_) => _unifiedAmountChanged(),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: _fieldDec(
            _multi.length > 1 && !vGen ? 'المبلغ الموحَّد لكل الموظفين (ر.ي)' : 'المبلغ (ر.ي)'),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _note,
        maxLines: 2,
        decoration: _fieldDec(
            _multi.length > 1 ? 'البيان الرئيسي (لكل من لا بيان خاص به)' : 'البيان',
            hint: journal
                ? 'مثال: رصيد سابق • تسوية • نقل رصيد'
                : 'مثال: تأخير 3 أيام • مكافأة شهر'),
      ),
      if (_hist.isNotEmpty) ...[
        const SizedBox(height: 6),
        const Text('بيانات سابقة (اضغط للاستخدام)',
            style: TextStyle(fontSize: 11, color: Color(0xFF9CA3AF))),
        const SizedBox(height: 4),
        SizedBox(
          height: 34,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final h in _hist.take(15))
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(h.length > 28 ? '${h.substring(0, 28)}…' : h,
                        style: const TextStyle(fontSize: 11.5)),
                    onPressed: () => setState(() {
                      _note.text = h;
                      _note.selection =
                          TextSelection.collapsed(offset: h.length);
                    }),
                  ),
                ),
            ],
          ),
        ),
      ],
      // تفاصيل كل موظف تظهر فقط عند تحديد أكثر من موظف
      if (_multi.length > 1 && !vGen) ...[
        const SizedBox(height: 12),
        const Text(
            'تفاصيل كل موظف (عدّل المبلغ أو اكتب بياناً خاصاً عند الحاجة)',
            style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF6B7280))),
        const SizedBox(height: 6),
        for (final m in _multi) _personRow(m),
      ],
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
      if (journal && _jSide != 'credit') ...[
        const SizedBox(height: 6),
        CheckboxListTile(
          value: _noCap,
          onChanged: (v) => setState(() => _noCap = v == true),
          activeColor: c,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          title: const Text('عدم تأثير القيد على الرصيد المتاح للموظف',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
          subtitle: const Text(
              'يدخل في كشف حساب الموظف ورصيده العام، ولا يُخصم من الرصيد المتاح من السلفة (مثل إثبات الأرصدة السابقة).',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7280))),
        ),
      ],
      const SizedBox(height: 12),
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
              transfer
                  ? 'تنفيذ النقل'
                  : (journal ? 'تسجيل القيد' : 'إضافة ${_kindNames[_kind]}'),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
        ),
      ),
    ];
  }

  Widget _personRow(Map<String, dynamic> m) {
    final id = '${m['s_id']}';
    _rowAmt.putIfAbsent(id, () => TextEditingController(text: _amount.text));
    _rowNote.putIfAbsent(id, () => TextEditingController());
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(children: [
        Row(children: [
          Expanded(
            child: Text('${m['s_name']}',
                style: const TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w900)),
          ),
          SizedBox(
            width: 110,
            child: TextField(
              controller: _rowAmt[id],
              onChanged: (_) => _amtEdited.add(id),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              decoration: _fieldDec('المبلغ'),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() {
              _multi = [
                for (final x in _multi)
                  if ('${x['s_id']}' != id) x
              ];
              _syncRows();
            }),
            icon: const Icon(Icons.close, size: 18, color: Color(0xFF9CA3AF)),
          ),
        ]),
        const SizedBox(height: 6),
        TextField(
          controller: _rowNote[id],
          decoration: _fieldDec('بيان خاص (اختياري)'),
          style: const TextStyle(fontSize: 12.5),
        ),
      ]),
    );
  }

=======
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
  List<Widget> _journalForm() {
    const c = Color(0xFF7C3AED);
    final transfer = _jSide == 'transfer';
    return [
      Row(children: [
        _segBtn('قيد اختياري', _jMode == 'optional',
            () => setState(() => _jMode = 'optional'),
            color: c),
        const SizedBox(width: 8),
<<<<<<< HEAD
        _segBtn('قيد دوري (الرواتب)', _jMode == 'periodic', () {
          setState(() => _jMode = 'periodic');
          _loadPeriodic();
        }, color: c),
      ]),
      const SizedBox(height: 12),
      if (_jMode == 'periodic')
        _periodicBody()
=======
        _segBtn('قيد دوري (الرواتب)', _jMode == 'periodic',
            () => setState(() => _jMode = 'periodic'),
            color: c),
      ]),
      const SizedBox(height: 12),
      if (_jMode == 'periodic')
        const StaffScheduleBody()
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
      else ...[
        Row(children: [
          _segBtn('مدين (عليه)', _jSide == 'debit',
              () => setState(() => _jSide = 'debit'),
              color: const Color(0xFFDC2626)),
          const SizedBox(width: 6),
          _segBtn('دائن (له)', _jSide == 'credit',
              () => setState(() => _jSide = 'credit'),
              color: const Color(0xFF16A34A)),
          const SizedBox(width: 6),
          _segBtn('نقل بين حسابات', transfer,
              () => setState(() {
                    _jSide = 'transfer';
                    _multi = [];
<<<<<<< HEAD
                    _syncRows();
=======
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
                  }),
              color: c),
        ]),
        const SizedBox(height: 12),
        if (transfer) ...[
          _pickerBox(Icons.logout, _emp == null ? 'من حساب الموظف' : '${_emp!['s_name']}',
              _emp == null, () async {
            await _pickEmp();
            // استبعاد المحوَّل منه من قائمة المحوَّل إليهم
            if (_emp != null) {
              setState(() => _multi = [
                    for (final m in _multi)
                      if ('${m['s_id']}' != '${_emp!['s_id']}') m
                  ]);
            }
          }),
          const SizedBox(height: 10),
        ],
        _pickerBox(
            Icons.groups_outlined,
            _multi.isEmpty
                ? (transfer ? 'إلى حساب الموظف / الموظفين' : 'اختر الموظف أو الموظفين')
                : '${_multi.length == 1 ? _multi.first['s_name'] : '${_multi.length} موظفين'}'
                    '${_multi.length > 1 ? ': ${_multi.map((m) => m['s_name']).join('، ')}' : ''}',
            _multi.isEmpty,
            () {
          if (transfer && _emp == null) {
            toastOf(context, 'اختر الموظف المحوَّل منه أولاً', error: true);
            return;
          }
          _pickMulti();
        }),
        const SizedBox(height: 10),
<<<<<<< HEAD
        ..._multiBody(true),
=======
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: transfer ? 'المبلغ لكل موظف (ر.ي)' : 'المبلغ لكل موظف (ر.ي)',
            border: const OutlineInputBorder(),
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
            hintText: 'مثال: رصيد سابق • تسوية • نقل رصيد',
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
            label: Text(transfer ? 'تنفيذ النقل' : 'تسجيل القيد',
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
          ),
        ),
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
      ],
    ];
  }
}

/// اختيار عدة موظفين
class _MultiPeopleSheet extends StatefulWidget {
  final List<Map<String, dynamic>> people;
  final Set<String> initial;
  const _MultiPeopleSheet({required this.people, required this.initial});
  @override
  State<_MultiPeopleSheet> createState() => _MultiPeopleSheetState();
}

class _MultiPeopleSheetState extends State<_MultiPeopleSheet> {
  late final Set<String> _sel = {...widget.initial};
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final list = [
      for (final p in widget.people)
        if (_q.isEmpty || '${p['s_name']}'.contains(_q)) p
    ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.78,
          child: Column(children: [
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: TextField(
                onChanged: (v) => setState(() => _q = v.trim()),
                decoration: const InputDecoration(
                  hintText: 'ابحث عن موظف',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            Row(children: [
              TextButton(
                onPressed: () => setState(() {
                  for (final p in list) {
                    _sel.add('${p['s_id']}');
                  }
                }),
                child: Text('تحديد الكل (${list.length})'),
              ),
              TextButton(
                onPressed: () => setState(_sel.clear),
                child: const Text('مسح'),
              ),
            ]),
            Expanded(
              child: ListView(children: [
                for (final p in list)
                  CheckboxListTile(
                    value: _sel.contains('${p['s_id']}'),
                    activeColor: brandDark,
                    checkColor: brandGold,
                    onChanged: (v) => setState(() {
                      if (v == true) {
                        _sel.add('${p['s_id']}');
                      } else {
                        _sel.remove('${p['s_id']}');
                      }
                    }),
                    title: Text('${p['s_name']}'),
                    subtitle: Text(roleNames['${p['s_role']}'] ?? ''),
                  ),
                if (list.isEmpty)
                  const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('لا توجد نتائج'))),
              ]),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton(
                    style: brandButton(),
                    onPressed: () => Navigator.pop(context, [
                      for (final p in widget.people)
                        if (_sel.contains('${p['s_id']}')) p
                    ]),
                    child: Text('تم (${_sel.length})'),
                  ),
                ),
              ),
            ),
          ]),
        ),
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
  List<Map<String, dynamic>> _sysAll = [];
  Period _period = Period.month;
  String? _kind;
  String _sec = 'acct';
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
      try {
        _sysAll = _rows(await supabase.rpc('staff_system_mine'));
      } catch (_) {
        _sysAll = [];
      }
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return loadingList();
    if (_err != null) return errBox(_err!);

    final acct = _sec == 'acct';
    final base = [
      for (final r in (acct ? _all : _sysAll))
        if (_period.contains(_day(r['o_date']))) r
    ];
    num bonus = 0, pen = 0, jr = 0, proof = 0, inst = 0, adv = 0;
    for (final r in base) {
      final a = toNum(r['o_debit']) > 0 ? toNum(r['o_debit']) : toNum(r['o_credit']);
      switch ('${r['o_kind']}') {
        case 'bonus':
          bonus += a;
        case 'penalty':
          pen += a;
        case 'journal_debit':
          jr -= a;
        case 'journal_credit':
          jr += a;
        case 'salary_proof':
          proof += a;
        case 'installment':
          inst += a;
        case 'salary_part':
          adv += a;
      }
    }
    final shown = [
      for (final r in base)
        if (_kind == null ||
            r['o_kind'] == _kind ||
            (_kind == 'journal' && _isJournal('${r['o_kind']}')))
          r
    ]..sort((a, b) {
        final c = _day(b['o_date']).compareTo(_day(a['o_date']));
        return c != 0 ? c : _day(b['o_at']).compareTo(_day(a['o_at']));
      });
    void pick(String k) => setState(() => _kind = _kind == k ? null : k);
    String sg(num v) => v < 0 ? '-${formatAmount(-v)}' : formatAmount(v);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 100),
        children: [
          _secSwitch(_sec, (v) => setState(() {
                _sec = v;
                _kind = null;
              })),
          const SizedBox(height: 10),
          darkCard([
            Text('قيود الإدارة على حسابي • ${_period.label}',
                style: const TextStyle(color: Color(0xFFB8BEC6), fontSize: 12)),
            const SizedBox(height: 8),
            if (acct)
              Row(children: [
                _tapBox('إضافي', formatAmount(bonus), const Color(0xFF86EFAC),
                    _kind == 'bonus', () => pick('bonus')),
                _tapBox('خصم', formatAmount(pen), const Color(0xFFFCA5A5),
                    _kind == 'penalty', () => pick('penalty')),
                _tapBox('قيود (صافي)', sg(jr), const Color(0xFFC4B5FD),
                    _kind == 'journal', () => pick('journal')),
                _tapBox('إثبات راتب', formatAmount(proof),
                    const Color(0xFFFCA5A5), _kind == 'salary_proof',
                    () => pick('salary_proof')),
              ])
            else
              Row(children: [
                _tapBox('أقساط السلف', formatAmount(inst),
                    const Color(0xFF93C5FD), _kind == 'installment',
                    () => pick('installment')),
                _tapBox('سلف ودفعات', formatAmount(adv),
                    const Color(0xFF67E8F9), _kind == 'salary_part',
                    () => pick('salary_part')),
              ]),
          ]),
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
  final Map<String, dynamic>? initialEmp;
  final String? initialBook;
  final Period? initialPeriod;
  final String? highlightEntryId;
  const StaffEntriesTab({
    super.key,
    this.initialEmp,
    this.initialBook,
    this.initialPeriod,
    this.highlightEntryId,
  });
  @override
  State<StaffEntriesTab> createState() => _StaffEntriesTabState();
}

class _StaffEntriesTabState extends State<StaffEntriesTab> {
  List<Map<String, dynamic>> _all = [];
  List<Map<String, dynamic>> _people = [];
  Map<String, dynamic>? _emp;
  String? _kind;
<<<<<<< HEAD
  String _sec = 'acct'; // acct | sys
=======
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
  String _book = 'all'; // all | open | done
  Period _period = Period.month;
  bool _loading = true;
  Object? _err;

  @override
  void initState() {
    super.initState();
    _emp = widget.initialEmp;
    if (widget.initialBook != null) _book = widget.initialBook!;
    if (widget.initialPeriod != null) _period = widget.initialPeriod!;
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
      if (can('entries_view_all')) {
        _all = _rows(await supabase.rpc('staff_entries_list'));
        try {
          final v = _rows(await supabase.rpc('staff_vouchers_list'));
          for (final x in v) {
            _all.add({
              'e_id': x['e_id'],
              'e_emp_id': x['e_emp_id'],
              'e_emp_name': x['e_emp_name'],
              'e_kind': 'voucher',
              'e_amount': x['e_amount'],
              'e_note': x['e_note'],
              'e_date': x['e_date'],
              'e_at': x['e_at'],
              'e_by': x['e_by'],
              'e_voided': false,
              'e_booked': false,
            });
          }
        } catch (_) {}
      }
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

  Future<void> _book1(Map<String, dynamic> e, bool v) async {
    try {
      await supabase.rpc('staff_entry_book',
          params: {'p_id': e['e_id'], 'p_booked': v});
      if (mounted) toastOf(context, v ? 'تم تأكيد القيد' : 'أُلغي تأكيد القيد');
      appRefresh.value++;
    } catch (err) {
      if (mounted) toastOf(context, arabicError(err), error: true);
    }
  }

<<<<<<< HEAD
  Widget _addButton() {
    return InkWell(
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
            Text('إضافة قيد لموظف أو عدة موظفين',
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: brandDark)),
          ],
        ),
=======
  Widget _bookFilter(String v, String label) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        selected: _book == v,
        selectedColor: const Color(0xFF16A34A).withOpacity(0.25),
        onSelected: (_) => setState(() => _book = v),
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
      ),
    );
  }

<<<<<<< HEAD
  Widget _bookFilter(String v, String label) {
=======
  Widget _kindFilter(String? k, String label) {
    final sel = _kind == k;
    final c = k == null ? brandGold : _kindColors[k]!;
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        selected: _book == v,
        selectedColor: const Color(0xFF16A34A).withOpacity(0.25),
        onSelected: (_) => setState(() => _book = v),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return loadingList();
    if (_err != null) return errBox(_err!);
    if (!can('entries_view_all')) {
      return ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _addButton(),
          const SizedBox(height: 12),
          emptyNote('لا تملك صلاحية عرض قيود الموظفين، يمكنك إضافة القيود فقط'),
        ],
      );
    }

    final acct = _sec == 'acct';
    final base = [
      for (final e in _all)
        if ((_emp == null || '${e['e_emp_id']}' == '${_emp!['s_id']}') &&
<<<<<<< HEAD
            (acct ? _acctKinds : _sysKinds).contains('${e['e_kind']}') &&
            (!acct ||
                _book == 'all' ||
=======
            (_kind == null ||
                e['e_kind'] == _kind ||
                (_kind == 'journal' &&
                    '${e['e_kind']}'.startsWith('journal'))) &&
            (_book == 'all' ||
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
                (_bookable.contains('${e['e_kind']}') &&
                    (_book == 'done') == (e['e_booked'] == true))) &&
            _period.contains(_day(e['e_date'])))
          e
    ];
    num bonus = 0, pen = 0, jr = 0, proof = 0, inst = 0, adv = 0, vch = 0;
    for (final e in base) {
      if (e['e_voided'] == true) continue;
      final a = toNum(e['e_amount']);
      switch ('${e['e_kind']}') {
        case 'voucher':
          vch += a;
        case 'bonus':
          bonus += a;
        case 'penalty':
          pen += a;
        case 'journal_debit':
          jr -= a;
        case 'journal_credit':
          jr += a;
        case 'salary_proof':
          proof += a;
        case 'installment':
          inst += a;
        case 'salary_part':
          adv += a;
      }
    }
    final shown = [
      for (final e in base)
        if (_kind == null ||
            e['e_kind'] == _kind ||
            (_kind == 'journal' && _isJournal('${e['e_kind']}')))
          e
    ];
    if (widget.highlightEntryId != null) {
      shown.sort((a, b) {
        final ah = '${a['e_id']}' == widget.highlightEntryId ? 0 : 1;
        final bh = '${b['e_id']}' == widget.highlightEntryId ? 0 : 1;
        return ah.compareTo(bh);
      });
    }
    void pick(String k) => setState(() => _kind = _kind == k ? null : k);
    String sg(num v) => v < 0 ? '-${formatAmount(-v)}' : formatAmount(v);

    return withPdfFab(
      shown.isEmpty
          ? null
          : () => runExport(context, () => _exportPdf(shown, bonus, pen, inst)),
      RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 80),
          children: [
            _addButton(),
            const SizedBox(height: 12),
            _secSwitch(_sec, (v) => setState(() {
                  _sec = v;
                  _kind = null;
                })),
            const SizedBox(height: 10),
            darkCard([
              Text('${_period.label} • اضغط على أي صندوق لعرض عملياته',
                  style: const TextStyle(color: Color(0xFFB8BEC6), fontSize: 12)),
              const SizedBox(height: 8),
              if (acct)
                Row(children: [
                  _tapBox('إضافي', formatAmount(bonus), const Color(0xFF86EFAC),
                      _kind == 'bonus', () => pick('bonus')),
                  _tapBox('خصم', formatAmount(pen), const Color(0xFFFCA5A5),
                      _kind == 'penalty', () => pick('penalty')),
                  _tapBox('قيود (صافي)', sg(jr), const Color(0xFFC4B5FD),
                      _kind == 'journal', () => pick('journal')),
                  _tapBox('إثبات راتب', formatAmount(proof),
                      const Color(0xFFFCA5A5), _kind == 'salary_proof',
                      () => pick('salary_proof')),
                  _tapBox('سند صرف', formatAmount(vch),
                      const Color(0xFFFCD34D), _kind == 'voucher',
                      () => pick('voucher')),
                ])
              else
                Row(children: [
                  _tapBox('أقساط السلف', formatAmount(inst),
                      const Color(0xFF93C5FD), _kind == 'installment',
                      () => pick('installment')),
                  _tapBox('سلف ودفعات', formatAmount(adv),
                      const Color(0xFF67E8F9), _kind == 'salary_part',
                      () => pick('salary_part')),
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
<<<<<<< HEAD
            if (acct) ...[
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  _bookFilter('all', 'كل الحالات'),
                  _bookFilter('open', 'غير مقيَّد'),
                  _bookFilter('done', 'مقيَّد ✓'),
                ]),
              ),
            ],
=======
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                _kindFilter(null, 'الكل'),
                _kindFilter('bonus', 'إضافي'),
                _kindFilter('penalty', 'خصم'),
                _kindFilter('installment', 'قسط سلفة'),
                _kindFilter('journal', 'قيد'),
                _kindFilter('salary_part', 'دفعة راتب'),
              ]),
            ),
            const SizedBox(height: 4),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                _bookFilter('all', 'كل الحالات'),
                _bookFilter('open', 'غير مقيَّد'),
                _bookFilter('done', 'مقيَّد ✓'),
              ]),
            ),
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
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

  Future<void> _exportPdf(
      List<Map<String, dynamic>> shown, num bonus, num pen, num inst) {
    // كشف الحساب: القيود المؤثرة فقط (بدون أقساط السلف) مرتبة من الأقدم
    final src = [
      for (final e in shown)
        if (e['e_voided'] != true &&
            e['e_kind'] != 'voucher' &&
            e['e_kind'] != 'installment' &&
            e['e_kind'] != 'salary_part')
          e
    ]..sort((a, b) {
        final c = '${a['e_date']}'.compareTo('${b['e_date']}');
        return c != 0 ? c : '${a['e_at']}'.compareTo('${b['e_at']}');
      });
    final multi = _emp == null;
    final bal = <String, num>{};
    num totDebit = 0, totCredit = 0;
    String signed(num v) => v < 0 ? '-${formatAmount(-v)}' : formatAmount(v);
    final rows = <List<String>>[];
    final byEmp = [...src]
      ..sort((a, b) {
        final n = '${a['e_emp_name']}'.compareTo('${b['e_emp_name']}');
        if (n != 0) return n;
        final c = '${a['e_date']}'.compareTo('${b['e_date']}');
        return c != 0 ? c : '${a['e_at']}'.compareTo('${b['e_at']}');
      });
    for (final e in multi ? byEmp : src) {
      final k = '${e['e_kind']}';
      final a = toNum(e['e_amount']);
      final debit = k == 'penalty' || k == 'journal_debit';
      final id = '${e['e_emp_id']}';
      bal[id] = (bal[id] ?? 0) + (debit ? a : -a);
      if (debit) {
        totDebit += a;
      } else {
        totCredit += a;
      }
      rows.add([
        formatDateOnly(_day(e['e_date'])),
        _kindNames[k] ?? '',
        multi ? '${e['e_emp_name']} - ${e['e_note']}' : '${e['e_note']}',
        debit ? formatAmount(a) : '',
        debit ? '' : formatAmount(a),
        signed(bal[id]!),
      ]);
    }
    return shareStatementPdf(
      title: 'كشف حساب الموظفين',
      party: _emp == null ? 'كل الموظفين' : '${_emp!['s_name']}',
      subtitle: 'الفترة: ${_period.label}',
      headers: const ['التاريخ', 'النوع', 'البيان', 'مدين', 'دائن', 'الرصيد'],
      flex: const [1.8, 1.7, 3.2, 1.4, 1.4, 1.6],
      rows: rows,
      summary: const [],
      totalsRow: [
        '',
        '',
        'الإجمالي',
        formatAmount(totDebit),
        formatAmount(totCredit),
        signed(totDebit - totCredit),
      ],
      balance: totCredit - totDebit,
      footerNote:
          'يعتبر هذا الكشف صحيحاً وموافقاً من قبلكم ما لم يصلنا أي اعتراض خطي خلال مدة أسبوع.',
      filename: 'staff_entries_${fileStamp()}.pdf',
    );
  }

  Widget _entryTile(Map<String, dynamic> e) {
    final k = '${e['e_kind']}';
    final c = _kindColors[k] ?? brandGold;
    final voided = e['e_voided'] == true;
    final highlighted =
        widget.highlightEntryId != null && '${e['e_id']}' == widget.highlightEntryId;
    return Opacity(
      opacity: voided ? 0.5 : 1,
      child: Card(
        elevation: 0,
        color: highlighted ? brandGoldLight.withOpacity(0.45) : Colors.white,
        shape: highlighted
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: brandGold, width: 1.8),
              )
            : null,
        margin: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                if (highlighted) ...[
                  Container(
                    margin: const EdgeInsetsDirectional.only(end: 6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                        color: brandDark,
                        borderRadius: BorderRadius.circular(8)),
                    child: const Text('القيد المحدد',
                        style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: brandGold)),
                  ),
                ],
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
              if (e['e_no_cap'] == true)
                const Padding(
                  padding: EdgeInsets.only(top: 3),
                  child: Text('لا يؤثر على الرصيد المتاح',
                      style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF7C3AED))),
                ),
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
                if (can('entries_edit') && _editable.contains(k) && !voided)
                  InkWell(
                    onTap: () => _editEntry(e),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(Icons.edit_outlined,
                          size: 20, color: Color(0xFF5B6572)),
                    ),
                  ),
                if (can('entries_delete') && k != 'voucher')
                  InkWell(
                    onTap: () => _delete(e),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(Icons.delete_outline,
                          size: 20, color: Color(0xFFDC2626)),
                    ),
                  ),
              ]),
              if (_bookable.contains(k) && !voided) ...[
                const SizedBox(height: 6),
                if (e['e_booked'] == true)
                  Row(children: [
                    const Icon(Icons.verified,
                        size: 18, color: Color(0xFF16A34A)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                          'مقيَّد محاسبياً • ${e['e_booked_by'] ?? ''} • ${_fmtAt(e['e_booked_at'])}',
                          style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF16A34A))),
                    ),
                    if (can('book_accounting'))
                      TextButton(
                        onPressed: () => _book1(e, false),
                        child: const Text('تراجع',
                            style: TextStyle(fontSize: 12)),
                      ),
                  ])
                else
                  Row(children: [
                    const Icon(Icons.radio_button_unchecked,
                        size: 18, color: Color(0xFF9CA3AF)),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text('غير مقيَّد',
                          style: TextStyle(
                              fontSize: 11.5, color: Color(0xFF9CA3AF))),
                    ),
                    if (can('book_accounting'))
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                            visualDensity: VisualDensity.compact),
                        onPressed: () => _book1(e, true),
                        icon: const Icon(Icons.check, size: 16),
                        label: const Text('تم القيد',
                            style: TextStyle(fontSize: 12)),
                      ),
                  ]),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _fmtAt(dynamic v) {
    final d = DateTime.tryParse('${v ?? ''}')?.toLocal();
    if (d == null) return '';
    return '${formatDateOnly(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
}
