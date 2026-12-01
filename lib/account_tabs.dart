import 'package:flutter/material.dart';

import 'app_state.dart';
import 'brand.dart';
import 'main.dart' show supabase;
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

List<String> ledgerPdfRow(Map<String, dynamic> r) => [
      formatDateTime(r['created_at'] as String?),
      '${r['note'] ?? ''}',
      r['_entry'] != null
          ? (_entryNames['${r['_entry']}'] ?? 'قيد')
          : kindLabel({'kind': r['kind'] ?? 'cash', 'wallet': r['wallet']}),
      r['_entry'] != null
          ? '${r['_debit'] == true ? 'مدين' : 'دائن'} ${formatAmount(toNum(r['amount']))}'
          : formatAmount(toNum(r['amount'])),
    ];

const ledgerPdfHeaders = ['التاريخ', 'البيان', 'النوع', 'المبلغ (ر.ي)'];
const ledgerPdfFlex = <double>[2.2, 3, 2, 1.8];

// ───────────────────────── كشف حسابي (السحبيات والرصيد) ─────────────────────────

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
                          subtitle: '${widget.name} • الفترة: ${_period.label}',
                          summary: [
                            MapEntry('الموظف', widget.name),
                            MapEntry('إجمالي الفترة',
                                '${formatAmount(periodTotal)} ر.ي'),
                            MapEntry('رصيد الحساب', acctBalText(acctBal)),
                            MapEntry('عدد العمليات', '${rows.length}'),
                          ],
                          headers: ledgerPdfHeaders,
                          flex: ledgerPdfFlex,
                          rows: [for (final r in rows) ledgerPdfRow(r)],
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
                      child: Text('الرصيد المتاح الآن',
                          style: TextStyle(color: Color(0xFFB8BEC6))),
                    ),
                    IconButton(
                      tooltip: _showBalance ? 'إخفاء' : 'إظهار',
                      visualDensity: VisualDensity.compact,
                      color: const Color(0xFFB8BEC6),
                      icon: Icon(_showBalance
                          ? Icons.visibility_off
                          : Icons.visibility),
                      onPressed: () =>
                          setState(() => _showBalance = !_showBalance),
                    ),
                  ],
                ),
                Text(
                  !_showBalance
                      ? '••••••'
                      : (hasCap
                          ? '${formatAmount(toNum(avail))} ر.ي'
                          : 'بدون سقف'),
                  style: TextStyle(
                      color: _showBalance && low
                          ? const Color(0xFFFCA5A5)
                          : Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  !_showBalance
                      ? 'اضغط على العين لإظهار الرصيد'
                      : (al == null || al['monthly_cap'] == null
                          ? 'حسابك بدون سقف'
                          : 'السقف = رصيدك الدائن ${formatAmount(toNum(al['monthly_cap']))} ر.ي'
                              ' • المسحوب ${formatAmount(toNum(al['used']))} ر.ي'),
                  style:
                      const TextStyle(color: Color(0xFFB8BEC6), fontSize: 12),
                ),
                const SizedBox(height: 16),
                Row(children: [
                  statBox('سحبياتي هذا الشهر', '${formatAmount(month)} ر.ي'),
                  statBox('إجمالي سحبياتي', '${formatAmount(total)} ر.ي'),
                ]),
                if (d.entries.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(children: [
                    statBox('رصيد الحساب', acctBalText(acctBal),
                        color: acctBal > 0
                            ? const Color(0xFFFCA5A5)
                            : (acctBal < 0
                                ? const Color(0xFF86EFAC)
                                : Colors.white)),
                  ]),
                ],
                if (d.salary != null) ...[
                  const SizedBox(height: 12),
                  Row(children: [
                    statBox(
                        'الراتب الإجمالي',
                        _showBalance
                            ? '${formatAmount(toNum(d.salary!['o_salary']))} ر.ي'
                            : '••••••'),
                    statBox(
                        'المتاح من الراتب',
                        _showBalance
                            ? '${formatAmount(toNum(d.salary!['o_avail']))} ر.ي'
                            : '••••••',
                        color: _showBalance && toNum(d.salary!['o_avail']) <= 0
                            ? const Color(0xFFFCA5A5)
                            : const Color(0xFF86EFAC)),
                  ]),
                  if (_showBalance && toNum(d.salary!['o_carry']) > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                          'مرحَّل من الشهور السابقة: ${formatAmount(toNum(d.salary!['o_carry']))} ر.ي',
                          style: const TextStyle(
                              color: Color(0xFFFCD34D), fontSize: 12)),
                    ),
                ],
                const SizedBox(height: 12),
                Row(children: [
                  statBox('طلبات قيد التنفيذ',
                      '${formatAmount(d.inProgress)} ر.ي',
                      color: const Color(0xFFFCD34D)),
                ]),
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
  _CashItem(this.at, this.title, this.sub, this.amount, this.general);
}

class CashStatementTab extends StatefulWidget {
  const CashStatementTab({super.key});

  @override
  State<CashStatementTab> createState() => _CashStatementTabState();
}

class _CashStatementTabState extends State<CashStatementTab> {
  late Future<List<_CashItem>> _future = _fetch();
  Period _period = Period.month;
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
          title: const Text('رمز عمليات الصندوق لليوم',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
          content: TextField(
            controller: c,
            autofocus: true,
            decoration: const InputDecoration(
                labelText: 'الرمز', hintText: 'رقم السند أو أي رمز للتوثيق'),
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
        .inFilter('kind', ['cash', 'deposit'])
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
        r['kind'] == 'deposit'
            ? 'إيداع ${r['wallet'] ?? ''} إلى $who'
            : 'صرف إلى $who',
        toNum(r['amount']),
        false,
      ));
    }
    for (final g in gen) {
      final at = DateTime.tryParse('${g['created_at']}')?.toLocal();
      if (at == null) continue;
      final who = g['requester_id'] == null ? '' : ' • ${names[g['requester_id']] ?? ''}';
      items.add(_CashItem(
          at, '${g['note'] ?? 'مصروف عام'}', 'مصروف عام$who', toNum(g['amount']), true));
    }
    items.sort((a, b) => b.at.compareTo(a.at));
    return items;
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
          final items = s.data!.where((i) => _period.contains(i.at)).toList();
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
                              '${_period.kind == PeriodKind.today && '${_dayCode?['c_code'] ?? ''}'.isNotEmpty ? ' • رمز اليوم: ${_dayCode!['c_code']}' : ''}',
                          summary: [
                            MapEntry('إجمالي المصروف',
                                '${formatAmount(emp + gen)} ر.ي'),
                            MapEntry('صرف للموظفين', '${formatAmount(emp)} ر.ي'),
                            MapEntry('مصروفات عامة', '${formatAmount(gen)} ر.ي'),
                            MapEntry('عدد الحركات', '${items.length}'),
                          ],
                          headers: const [
                            'التاريخ',
                            'البيان',
                            'النوع',
                            'المبلغ (ر.ي)'
                          ],
                          flex: const [2.2, 3.4, 2.4, 1.8],
                          rows: [
                            for (final i in items)
                              [
                                formatDateTime(i.at.toIso8601String()),
                                i.title,
                                i.sub,
                                formatAmount(i.amount),
                              ],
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
                const Text('إجمالي المصروف من الصندوق',
                    style: TextStyle(color: Color(0xFFB8BEC6))),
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
                      trailing: Text(
                        '-${formatAmount(i.amount)}',
                        style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFB91C1C)),
                      ),
                    ),
                  ),
            ],
          ));
        },
      ),
    );
  }
}
