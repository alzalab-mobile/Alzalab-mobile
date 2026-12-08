import 'package:flutter/material.dart';

import 'app_state.dart';
import 'brand.dart';
import 'main.dart' show supabase;
import 'ops_actions.dart' show toastOf;
import 'pdf_export.dart';
import 'period_filter.dart';
import 'utils.dart';

Widget statBox(String label, String value, {Color? color}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(color: Color(0xFFB8BEC6), fontSize: 11)),
          const SizedBox(height: 2),
          Text(value,
              style: TextStyle(
                  color: color ?? Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.bold)),
        ],
      ),
    );

Widget darkCard(List<Widget> children) => Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF121619),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );

Widget emptyNote(String t) => Padding(
      padding: const EdgeInsets.all(32),
      child: Center(
          child: Text(t, style: const TextStyle(color: Color(0xFF5B6572)))),
    );

Widget errBox(Object e) => LoadError(error: e, what: 'تعذّر التحميل');

Widget loadingList() => ListView(children: const [
      Padding(
          padding: EdgeInsets.all(48),
          child: Center(child: CircularProgressIndicator())),
    ]);

/// زر «تصدير PDF» عائم أسفل الشاشة (جهة اليسار): صغير بلون هادئ (أسود بأيقونة ذهبية)
class PdfFab extends StatelessWidget {
  final VoidCallback onPressed;
  const PdfFab({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xFF121619),
        elevation: 3,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onPressed,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.picture_as_pdf, size: 18, color: Color(0xFFD4AF37)),
                SizedBox(width: 6),
                Text('تصدير PDF',
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        color: Color(0xFFD4AF37))),
              ],
            ),
          ),
        ),
      );
}

/// يضع زر التصدير العائم فوق المحتوى في أسفل اليسار (يختفي إن لم تكن هناك بيانات)
Widget withPdfFab(VoidCallback? onPressed, Widget child) => Builder(
      builder: (context) {
        // شريط تنقل الجهاز يظهر فوق التطبيق: نرفع الزر فوقه
        final inset = MediaQuery.of(context).viewPadding.bottom;
        final safe = inset > navBarLift ? inset : navBarLift;
        return Stack(
          children: [
            child,
            if (onPressed != null)
              Positioned(
                  left: 16,
                  bottom: 16 + safe,
                  child: PdfFab(onPressed: onPressed)),
          ],
        );
      },
    );

/// بطاقة عملية في كشف الحساب (المبلغ كبير)
String acctBalText(num bal) {
  if (bal == 0) return 'صفر';
  return bal > 0
      ? 'عليه ${formatAmount(bal)} ر.ي'
      : 'له ${formatAmount(bal.abs())} ر.ي';
}

const _entryNames = {
  'bonus': 'إضافي',
  'penalty': 'خصم',
  'installment': 'قسط سلفة',
  'journal_debit': 'قيد مدين',
  'journal_credit': 'قيد دائن',
  'salary_part': 'دفعة راتب',
<<<<<<< HEAD
  'salary_proof': 'إثبات راتب',
=======
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
};

Widget ledgerTile(Map<String, dynamic> r) {
  if (r['_entry'] != null) {
    final isDebit = r['_debit'] == true;
    final c = isDebit ? const Color(0xFFDC2626) : const Color(0xFF16A34A);
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${r['note'] ?? ''}',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 5),
                Row(children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: c.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(_entryNames['${r['_entry']}'] ?? 'قيد',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: c)),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(formatDateTime(r['created_at'] as String?),
                        style: const TextStyle(
                            color: Color(0xFF5B6572), fontSize: 12)),
                  ),
                ]),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text('${isDebit ? 'مدين' : 'دائن'} ${formatAmount(toNum(r['amount']))}',
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.bold, color: c)),
        ]),
      ),
    );
  }
  final k = <String, dynamic>{
    'kind': r['kind'] ?? 'cash',
    'wallet': r['wallet'],
  };
  return Card(
    elevation: 0,
    color: Colors.white,
    margin: const EdgeInsets.only(bottom: 8),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${r['note'] ?? ''}',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 5),
                Row(children: [
                  KindChip(k),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(formatDateTime(r['created_at'] as String?),
                        style: const TextStyle(
                            color: Color(0xFF5B6572), fontSize: 12)),
                  ),
                ]),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text('${formatAmount(toNum(r['amount']))} ر.ي',
              style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF121619))),
        ],
      ),
    ),
  );
}

String _signed(num v) => v < 0 ? '-${formatAmount(-v)}' : formatAmount(v);

/// صفوف كشف الحساب لملف PDF: التاريخ، النوع، البيان، مدين، دائن، الرصيد.
/// الرصيد تراكمي (مدين − دائن) مرتّباً من الأقدم إلى الأحدث.
List<List<String>> ledgerPdfRows(List<Map<String, dynamic>> rows,
    {num opening = 0}) {
  final sorted = [...rows]
    ..sort((a, b) => '${a['created_at']}'.compareTo('${b['created_at']}'));
  num bal = opening;
  final out = <List<String>>[];
  if (opening != 0) {
    out.add(['', 'رصيد سابق', 'رصيد مرحَّل', '', '', _signed(bal)]);
  }
  for (final r in sorted) {
    final a = toNum(r['amount']);
    final isEntry = r['_entry'] != null;
    final debit = isEntry ? r['_debit'] == true : true;
    bal += debit ? a : -a;
    out.add([
      formatDateOnly(
          DateTime.tryParse('${r['created_at']}')?.toLocal() ?? DateTime.now()),
      isEntry
          ? (_entryNames['${r['_entry']}'] ?? 'قيد')
          : kindLabel({'kind': r['kind'] ?? 'cash', 'wallet': r['wallet']}),
      '${r['note'] ?? ''}',
      debit ? formatAmount(a) : '',
      debit ? '' : formatAmount(a),
      _signed(bal),
    ]);
  }
  return out;
}

/// صف الإجماليات في نهاية جدول الكشف
List<String> ledgerPdfTotals(List<Map<String, dynamic>> rows,
    {num opening = 0}) {
  num d = 0, c = 0;
  for (final r in rows) {
    final a = toNum(r['amount']);
    final isEntry = r['_entry'] != null;
    final debit = isEntry ? r['_debit'] == true : true;
    if (debit) {
      d += a;
    } else {
      c += a;
    }
  }
  return ['', '', 'الإجمالي', formatAmount(d), formatAmount(c), _signed(opening + d - c)];
}

/// الرصيد النهائي للكشف (دائن − مدين): موجب = «لكم»
num ledgerBalanceFor(List<Map<String, dynamic>> rows, {num opening = 0}) {
  num d = 0, c = 0;
  for (final r in rows) {
    final a = toNum(r['amount']);
    final isEntry = r['_entry'] != null;
    final debit = isEntry ? r['_debit'] == true : true;
    if (debit) {
      d += a;
    } else {
      c += a;
    }
  }
  return -(opening + d - c);
}

const ledgerPdfHeaders = ['التاريخ', 'النوع', 'البيان', 'مدين', 'دائن', 'الرصيد'];
const ledgerPdfFlex = <double>[2.3, 1.7, 3, 1.4, 1.4, 1.6];
const statementFooterNote =
    'يعتبر هذا الكشف صحيحاً وموافقاً من قبلكم ما لم يصلنا أي اعتراض خطي خلال مدة أسبوع.';

// ───────────────────────── كشف حسابي (السحبيات والرصيد) ─────────────────────────

Widget _qCell(String label, String value, Color color) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 10.5, color: Color(0xFF9CA3AF))),
          const SizedBox(height: 1),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(value,
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w800, color: color)),
          ),
        ],
      ),
    );

Widget _qDivider() => Container(
    width: 1,
    height: 32,
    margin: const EdgeInsets.symmetric(horizontal: 10),
    color: const Color(0xFF2A3136));

Widget _qSep() => const Padding(
      padding: EdgeInsets.symmetric(vertical: 7),
      child: Divider(height: 1, color: Color(0xFF2A3136)),
    );

class _MineData {
  final List<Map<String, dynamic>> ledger;
  final num inProgress;
  final Map<String, dynamic>? allowance;
  final Map<String, dynamic>? salary;
  final List<Map<String, dynamic>> entries; // قيود الإدارة (إضافي / خصم / قسط)
  _MineData(this.ledger, this.inProgress, this.allowance,
      [this.entries = const [], this.salary]);
}

class MyStatementTab extends StatefulWidget {
  final String name;
  const MyStatementTab({super.key, required this.name});

  @override
  State<MyStatementTab> createState() => _MyStatementTabState();
}

class _MyStatementTabState extends State<MyStatementTab> {
  late Future<_MineData> _future = _fetch();
  Period _period = Period.month;
  // يعود مخفياً تلقائياً عند مغادرة التبويب لأن حالته تُتلف مع الصفحة
  bool _showBalance = false;

  @override
  void initState() {
    super.initState();
    appRefresh.addListener(_reload);
  }

  @override
  void dispose() {
    appRefresh.removeListener(_reload);
    super.dispose();
  }

  Future<_MineData> _fetch() async {
    final me = supabase.auth.currentUser!.id;
    final ledger = List<Map<String, dynamic>>.from(await supabase
        .from('ledger_entries')
        .select()
        .eq('employee_id', me)
        .order('created_at', ascending: false));
    final open = List<Map<String, dynamic>>.from(await supabase
        .from('expense_requests')
        .select('amount, kind')
        .eq('requester_id', me)
        .inFilter('kind', ['cash', 'deposit'])
        .inFilter('status',
            ['pending', 'awaiting_user', 'approved', 'disbursed', 'disputed']));
    num inProgress = 0;
    for (final r in open) {
      inProgress += toNum(r['amount']);
    }
    Map<String, dynamic>? allowance;
    try {
      final r = await supabase.rpc('my_allowance');
      if (r is List && r.isNotEmpty) {
        allowance = Map<String, dynamic>.from(r.first as Map);
      }
    } catch (_) {}
    final entries = <Map<String, dynamic>>[];
    try {
      final r = await supabase.rpc('staff_account');
      for (final e in (r as List)) {
        final m = Map<String, dynamic>.from(e as Map);
        if (m['o_src'] == 'entry' && m['o_voided'] != true) entries.add(m);
      }
    } catch (_) {}
    Map<String, dynamic>? salary;
    try {
      final r = await supabase.rpc('salary_overview');
      if (r is List && r.isNotEmpty) {
        final m = Map<String, dynamic>.from(r.first as Map);
        if (m['o_salary'] != null) salary = m;
      }
    } catch (_) {}
    return _MineData(ledger, inProgress, allowance, entries, salary);
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _fetch();
    });
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async {
        _reload();
        await _future;
      },
      child: FutureBuilder<_MineData>(
        future: _future,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done) return loadingList();
          if (s.hasError) return ListView(children: [errBox(s.error!)]);
          final d = s.data!;
          final now = DateTime.now();
          num total = 0, month = 0;
          final rows = <Map<String, dynamic>>[];
          for (final r in d.ledger) {
            final a = toNum(r['amount']);
            total += a;
            final at = DateTime.tryParse('${r['created_at']}')?.toLocal();
            if (at != null && at.year == now.year && at.month == now.month) {
              month += a;
            }
            if (at != null && _period.contains(at)) rows.add(r);
          }
          num periodTotal = 0;
          for (final r in rows) {
            periodTotal += toNum(r['amount']);
          }
          // قيود الإدارة: دائن (إضافي / قسط) ومدين (خصم) وتدخل في ترصيد الحساب
          num entDebit = 0, entCredit = 0, perDebit = 0, perCredit = 0;
          for (final e in d.entries) {
            final a = (toNum(e['o_debit']) > 0)
                ? toNum(e['o_debit'])
                : toNum(e['o_credit']);
            final isDebit = toNum(e['o_debit']) > 0;
            if (isDebit) {
              entDebit += a;
            } else {
              entCredit += a;
            }
            final dt = DateTime.tryParse('${e['o_date']}');
            if (dt != null && _period.contains(dt)) {
              rows.add({
                'note': e['o_note'],
                'created_at': e['o_at'],
                'amount': a,
                '_entry': e['o_kind'],
                '_debit': isDebit,
              });
              if (isDebit) {
                perDebit += a;
              } else {
                perCredit += a;
              }
            }
          }
          rows.sort((a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
          final acctBal = total + entDebit - entCredit; // مدين − دائن
          final totalDebit = total + entDebit;
          final al = d.allowance;
          final avail = al?['available'];
          final hasCap = avail != null;
          final low = hasCap && toNum(avail) <= 0;
          final VoidCallback? pdf = rows.isEmpty
              ? null
              : () => runExport(context, () {
                        return shareStatementPdf(
                          title: 'كشف حساب موظف',
                          party: widget.name,
                          subtitle: 'الفترة: ${_period.label}',
                          summary: const [],
                          headers: ledgerPdfHeaders,
                          flex: ledgerPdfFlex,
                          rows: ledgerPdfRows(rows,
                              opening: acctBal - (perDebit + periodTotal - perCredit)),
                          totalsRow: ledgerPdfTotals(rows,
                              opening: acctBal - (perDebit + periodTotal - perCredit)),
                          balance: ledgerBalanceFor(rows,
                              opening: acctBal - (perDebit + periodTotal - perCredit)),
                          footerNote: statementFooterNote,
                          filename: 'account_statement_${fileStamp()}.pdf',
                        );
                  });
          return withPdfFab(pdf, ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
            children: [
              darkCard([
                Row(
                  children: [
                    const Expanded(
                      child: Text('البيانات السريعة',
                          style: TextStyle(color: Color(0xFFB8BEC6), fontSize: 12)),
                    ),
                    IconButton(
                      tooltip: _showBalance ? 'إخفاء' : 'إظهار',
                      visualDensity: VisualDensity.compact,
                      color: const Color(0xFFB8BEC6),
                      icon: Icon(
                          _showBalance ? Icons.visibility_off : Icons.visibility,
                          size: 20),
                      onPressed: () =>
                          setState(() => _showBalance = !_showBalance),
                    ),
                  ],
                ),
                Row(children: [
                  _qCell(
                      'الرصيد المتاح من السلفة',
                      !_showBalance
                          ? '••••••'
                          : (hasCap
                              ? formatAmount(toNum(avail))
                              : 'بدون سقف'),
                      _showBalance && low
                          ? const Color(0xFFFCA5A5)
                          : Colors.white),
                  _qDivider(),
                  _qCell(
                      'المسحوب من السقف',
                      !_showBalance
                          ? '••••••'
                          : (al == null || al['monthly_cap'] == null
                              ? '—'
                              : formatAmount(toNum(al['used']))),
                      Colors.white),
                ]),
                _qSep(),
                Row(children: [
                  _qCell('سحبياتي هذا الشهر', formatAmount(month), brandGold),
                  _qDivider(),
                  _qCell('إجمالي سحبياتي', formatAmount(total), Colors.white),
                ]),
                if (d.entries.isNotEmpty) ...[
                  _qSep(),
                  Row(children: [
                    _qCell(
                        'رصيد الحساب',
                        acctBalText(acctBal),
                        acctBal > 0
                            ? const Color(0xFFFCA5A5)
                            : (acctBal < 0
                                ? const Color(0xFF86EFAC)
                                : Colors.white)),
                    _qDivider(),
                    _qCell('طلبات قيد التنفيذ', formatAmount(d.inProgress),
                        const Color(0xFFFCD34D)),
                  ]),
                ] else ...[
                  _qSep(),
                  Row(children: [
                    _qCell('طلبات قيد التنفيذ', formatAmount(d.inProgress),
                        const Color(0xFFFCD34D)),
                  ]),
                ],
                if (d.salary != null) ...[
                  _qSep(),
                  Row(children: [
                    _qCell(
                        'الراتب الإجمالي',
                        _showBalance
                            ? formatAmount(toNum(d.salary!['o_salary']))
                            : '••••••',
                        Colors.white),
                    _qDivider(),
                    _qCell(
                        'المتاح من الراتب',
                        _showBalance
                            ? formatAmount(toNum(d.salary!['o_avail']))
                            : '••••••',
                        _showBalance && toNum(d.salary!['o_avail']) <= 0
                            ? const Color(0xFFFCA5A5)
                            : const Color(0xFF86EFAC)),
                  ]),
                  if (_showBalance && toNum(d.salary!['o_carry']) > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                          'مرحَّل من الشهور السابقة: ${formatAmount(toNum(d.salary!['o_carry']))}',
                          style: const TextStyle(
                              color: Color(0xFFFCD34D), fontSize: 11)),
                    ),
                ],
              ]),
              const SizedBox(height: 18),
              Row(
                children: [
                  const Expanded(
                    child: Text('عمليات الحساب',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              PeriodBar(
                  value: _period,
                  onChanged: (p) => setState(() => _period = p)),
              const SizedBox(height: 10),
              if (rows.isEmpty)
                emptyNote('لا توجد عمليات في هذه الفترة')
              else ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                      d.entries.isEmpty
                          ? 'إجمالي الفترة: ${formatAmount(periodTotal)} ر.ي'
                          : 'مدين الفترة: ${formatAmount(periodTotal + perDebit)} • دائن الفترة: ${formatAmount(perCredit)} ر.ي',
                      style: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w600)),
                ),
                for (final r in rows) ledgerTile(r),
              ],
            ],
          ));
        },
      ),
    );
  }
}

// ───────────────────────── كشف حساب الصندوق ─────────────────────────

class _CashItem {
  final DateTime at;
  final String title;
  final String sub;
  final num amount;
  final bool general;
  final String? id; // معرّف السجل العام (للحذف)
  final bool periodic;
  _CashItem(this.at, this.title, this.sub, this.amount, this.general,
      {this.id, this.periodic = false});
}

class CashStatementTab extends StatefulWidget {
  const CashStatementTab({super.key});

  @override
  State<CashStatementTab> createState() => _CashStatementTabState();
}

class _CashStatementTabState extends State<CashStatementTab> {
  late Future<List<_CashItem>> _future = _fetch();
<<<<<<< HEAD
  Period _period = const Period(PeriodKind.today);
  String _src = 'all'; // all | cash | periodic | other
=======
  Period _period = Period.month;
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
  Map<String, dynamic>? _dayCode; // رمز عمليات الصندوق لليوم

  @override
  void initState() {
    super.initState();
    appRefresh.addListener(_reload);
    _loadCode();
  }

  Future<void> _loadCode() async {
    try {
      final r = await supabase.rpc('cash_day_code_get');
      _dayCode = (r is List && r.isNotEmpty)
          ? Map<String, dynamic>.from(r.first as Map)
          : null;
    } catch (_) {
      _dayCode = null;
    }
    if (mounted) setState(() {});
  }

  Future<void> _editCode() async {
    final c = TextEditingController(text: '${_dayCode?['c_code'] ?? ''}');
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
<<<<<<< HEAD
          title: const Text('رقم قيد عمليات الصندوق لليوم',
=======
          title: const Text('رمز عمليات الصندوق لليوم',
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
          content: TextField(
            controller: c,
            autofocus: true,
            decoration: const InputDecoration(
<<<<<<< HEAD
                labelText: 'رقم القيد', hintText: 'رقم السند أو أي رمز للتوثيق'),
=======
                labelText: 'الرمز', hintText: 'رقم السند أو أي رمز للتوثيق'),
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, c.text.trim()),
                child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (v == null) return;
    try {
      await supabase.rpc('cash_day_code_set', params: {'p_code': v});
      await _loadCode();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(arabicError(e))));
      }
    }
  }

<<<<<<< HEAD
  /// رمز صغير (يسار مربع المعلومات): يفتح نافذة إدخال رقم القيد ويعود بعد الحفظ
  Widget _dayCodeButton() {
    final code = '${_dayCode?['c_code'] ?? ''}';
    final has = code.isNotEmpty;
    final canEdit = can('book_accounting');
    if (!has && !canEdit) return const SizedBox.shrink();
    return Tooltip(
      message: has ? 'رقم القيد: $code' : 'إدخال رقم القيد',
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: canEdit ? _editCode : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: brandGold.withOpacity(has ? 0.18 : 0.08),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: brandGold, width: 1),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.tag, size: 18, color: brandGold),
            if (has) ...[
              const SizedBox(width: 4),
              Text(code,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 13)),
            ],
          ]),
        ),
      ),
=======
  Widget _dayCodeCard() {
    final code = '${_dayCode?['c_code'] ?? ''}';
    final has = code.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: brandGold),
      ),
      child: Row(children: [
        const Icon(Icons.tag, color: brandGoldDark),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('رمز عمليات الصندوق لليوم',
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7280))),
              Text(has ? code : 'لم يُحدَّد بعد',
                  style: TextStyle(
                      fontSize: has ? 20 : 14,
                      fontWeight: FontWeight.w900,
                      color: has ? brandDark : const Color(0xFF9CA3AF))),
              if (has && '${_dayCode?['c_by'] ?? ''}'.isNotEmpty)
                Text('بواسطة ${_dayCode!['c_by']}',
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFF8A93A0))),
            ],
          ),
        ),
        if (can('book_accounting'))
          IconButton(
            tooltip: has ? 'تعديل الرمز' : 'تحديد الرمز',
            icon: Icon(has ? Icons.edit_outlined : Icons.add_circle_outline),
            onPressed: _editCode,
          ),
      ]),
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
    );
  }

  @override
  void dispose() {
    appRefresh.removeListener(_reload);
    super.dispose();
  }

  Future<List<_CashItem>> _fetch() async {
    // المصروفات العامة تُقرأ من السجل العام فقط حتى لا تُحتسب مرتين
    final reqs = List<Map<String, dynamic>>.from(await supabase
        .from('expense_requests')
        .select()
        // الإيداعات (محافظ إلكترونية) لا تخرج من الصندوق النقدي فلا تدخل في كشفه
        .eq('kind', 'cash')
        .inFilter('status', ['disbursed', 'confirmed'])
        .order('disbursed_at', ascending: false)
        .limit(500));
    final gen = List<Map<String, dynamic>>.from(await supabase
        .from('general_ledger')
        .select()
        .order('created_at', ascending: false)
        .limit(500));

    final names = await fetchNames([
      for (final r in reqs) r['requester_id'] as String,
      for (final g in gen)
        if (g['requester_id'] != null) g['requester_id'] as String,
    ]);

    final items = <_CashItem>[];
    for (final r in reqs) {
      final at = DateTime.tryParse('${r['disbursed_at']}')?.toLocal();
      if (at == null) continue;
      final who = names[r['requester_id']] ?? 'موظف';
      items.add(_CashItem(
        at,
        '${r['reason']}',
        'صرف إلى $who',
        toNum(r['amount']),
        false,
      ));
    }
    for (final g in gen) {
      final at = DateTime.tryParse('${g['created_at']}')?.toLocal();
      if (at == null) continue;
      final who = g['requester_id'] == null ? '' : ' • ${names[g['requester_id']] ?? ''}';
      final note = '${g['note'] ?? 'مصروف عام'}';
      final per = note.startsWith('مصروف دوري');
      final whoName =
          g['requester_id'] == null ? '' : '${names[g['requester_id']] ?? ''}';
      // الدوري: اسم صاحب الحساب مباشرة (عبارة «مصروف دوري» موجودة في العنوان)
      items.add(_CashItem(
          at,
          note,
          per ? (whoName.isEmpty ? 'مصروف دوري' : whoName) : 'مصروف عام$who',
          toNum(g['amount']),
          true,
          id: '${g['id']}', periodic: per));
    }
    // المصاريف الدورية للمستخدمين (صرف نقدي من الصندوق إلى حساب موظف)
    try {
      final per = await supabase.rpc('periodic_user_cash');
      for (final x in (per as List)) {
        final m = Map<String, dynamic>.from(x as Map);
        final at = DateTime.tryParse('${m['c_at']}')?.toLocal();
        if (at == null) continue;
        final who = '${m['c_user_name'] ?? ''}';
        final unconf = m['c_status'] != 'confirmed';
        items.add(_CashItem(
            at,
            'مصروف دوري: ${m['c_title']}',
            '${who.isEmpty ? 'مصروف دوري' : who}${unconf ? ' • بانتظار تأكيد الاستلام' : ''}',
            toNum(m['c_amount']),
            false,
            periodic: true));
      }
    } catch (_) {}
    items.sort((a, b) => b.at.compareTo(a.at));
    return items;
  }

  Future<void> _deletePeriodic(_CashItem i) async {
    final ok = await confirmDialog(
      context,
      title: 'حذف عملية مصروف دوري',
      message:
          'ستُحذف العملية «${i.title}» بمبلغ ${formatAmount(i.amount)} من كشف الصندوق نهائياً، ويمكن صرف البند الدوري من جديد.',
      confirmText: 'حذف',
      confirmColor: const Color(0xFFDC2626),
    );
    if (!ok) return;
    try {
      await supabase.rpc('cash_periodic_delete', params: {'p_id': i.id});
      if (mounted) toastOf(context, 'تم حذف العملية');
      appRefresh.value++;
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _fetch();
    });
    _loadCode();
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async {
        _reload();
        await _future;
      },
      child: FutureBuilder<List<_CashItem>>(
        future: _future,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done) return loadingList();
          if (s.hasError) return ListView(children: [errBox(s.error!)]);
          final items = s.data!
              .where((i) =>
                  _period.contains(i.at) &&
                  (_src == 'all' ||
                      (_src == 'cash' && !i.general) ||
                      (_src == 'periodic' && i.periodic) ||
                      (_src == 'other' && i.general && !i.periodic)))
              .toList();
          num emp = 0, gen = 0;
          for (final i in items) {
            if (i.general) {
              gen += i.amount;
            } else {
              emp += i.amount;
            }
          }
          final VoidCallback? pdf = items.isEmpty
              ? null
              : () => runExport(context, () {
                        return shareStatementPdf(
                          title: 'كشف حساب الصندوق',
                          subtitle: 'الفترة: ${_period.label}'
<<<<<<< HEAD
                              '${_period.kind == PeriodKind.today && '${_dayCode?['c_code'] ?? ''}'.isNotEmpty ? ' • رقم القيد: ${_dayCode!['c_code']}' : ''}',
=======
                              '${_period.kind == PeriodKind.today && '${_dayCode?['c_code'] ?? ''}'.isNotEmpty ? ' • رمز اليوم: ${_dayCode!['c_code']}' : ''}',
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
                          summary: [
                            MapEntry('إجمالي المصروف',
                                '${formatAmount(emp + gen)} ر.ي'),
                            MapEntry('صرف للموظفين', '${formatAmount(emp)} ر.ي'),
                            MapEntry('مصروفات عامة', '${formatAmount(gen)} ر.ي'),
                            MapEntry('عدد الحركات', '${items.length}'),
                          ],
                          fontScale: 0.75,
                          headers: const [
                            'التاريخ',
                            'النوع',
                            'البيان',
                            'مدين',
                            'الرصيد'
                          ],
                          flex: const [1.6, 2.2, 4.0, 1.5, 1.7],
                          rows: () {
                            final asc = [...items]
                              ..sort((x, y) => x.at.compareTo(y.at));
                            num run = 0;
                            return [
                              for (final i in asc)
                                [
                                  formatDateOnly(i.at),
                                  i.sub,
                                  i.title,
                                  formatAmount(i.amount),
                                  formatAmount(run += i.amount),
                                ],
                            ];
                          }(),
                          totalsRow: [
                            '',
                            '',
                            'الإجمالي',
                            formatAmount(emp + gen),
                            ''
                          ],
                          filename: 'cash_statement_${fileStamp()}.pdf',
                        );
                  });
          return withPdfFab(pdf, ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
            children: [
              PeriodBar(
                  value: _period,
                  onChanged: (p) => setState(() => _period = p)),
              if (_period.kind == PeriodKind.today) _dayCodeCard(),
              const SizedBox(height: 10),
              darkCard([
                Row(children: [
                  const Expanded(
                    child: Text('إجمالي المصروف من الصندوق',
                        style: TextStyle(color: Color(0xFFB8BEC6))),
                  ),
                  if (_period.kind == PeriodKind.today) _dayCodeButton(),
                ]),
                Text('${formatAmount(emp + gen)} ر.ي',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 30,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 14),
                Row(children: [
                  statBox('صرف للموظفين', '${formatAmount(emp)} ر.ي'),
                  statBox('مصروفات عامة', '${formatAmount(gen)} ر.ي'),
                ]),
              ]),
              const SizedBox(height: 6),
              const Text(
                'رصيد الصندوق وتغذيته سيُضافان لاحقاً.',
                style: TextStyle(color: Color(0xFF5B6572), fontSize: 12),
              ),
              const SizedBox(height: 14),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final f in const [
                    ['all', 'الكل'],
                    ['cash', 'الصرف النقدي'],
                    ['periodic', 'المصاريف الدورية'],
                    ['other', 'مصروفات أخرى من الصندوق'],
                  ])
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: ChoiceChip(
                        label: Text(f[1], style: const TextStyle(fontSize: 12)),
                        selected: _src == f[0],
                        selectedColor: brandGold.withOpacity(0.3),
                        onSelected: (_) => setState(() => _src = f[0]),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 6),
              const Text('حركة الصندوق',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (items.isEmpty)
                emptyNote('لا توجد حركات في هذه الفترة')
              else
                for (final i in items)
                  Card(
                    elevation: 0,
                    color: Colors.white,
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: Icon(
                        i.general
                            ? Icons.receipt_long_outlined
                            : Icons.south_west,
                        color: const Color(0xFFB91C1C),
                      ),
                      title: Text(i.title,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                          '${i.sub} • ${formatDateTime(i.at.toIso8601String())}'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(
                          '-${formatAmount(i.amount)}',
                          style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFB91C1C)),
                        ),
                      ]),
                    ),
                  ),
            ],
          ));
        },
      ),
    );
  }
}
