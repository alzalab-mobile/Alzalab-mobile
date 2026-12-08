import 'package:flutter/material.dart';

import 'account_tabs.dart';
import 'app_state.dart';
import 'brand.dart';
import 'main.dart' show supabase;
import 'pdf_export.dart';
import 'period_filter.dart';
import 'utils.dart';

class StatementPage extends StatefulWidget {
  final String role;
  final String name;
  const StatementPage({super.key, required this.role, required this.name});

  @override
  State<StatementPage> createState() => _StatementPageState();
}

class _StatementPageState extends State<StatementPage> {
  late final String _me = supabase.auth.currentUser!.id;
  late String _selected = _me;
  late Future<List<Map<String, dynamic>>> _future = _fetch();
  Future<List<Map<String, dynamic>>>? _people;
  List<Map<String, dynamic>> _peopleList = const [];
  Period _period = Period.all;
  List<Map<String, dynamic>> _fabRows = const [];
  List<Map<String, dynamic>> _cur = const [];

  static const _company = 'company';
  static const _box = 'box';

  bool get _canPick => can('view_others_statements');
  bool get _canCompany => can('view_cash_statement');
  bool get _isCompany => _selected == _company;
  bool get _isBox => _selected == _box;

  String get _selectedName {
    if (_isBox) return 'الصندوق';
    if (_isCompany) return 'مصروفات الشركة';
    if (_selected == _me) return widget.name;
    for (final p in _peopleList) {
      if (p['id'] == _selected) return '${p['full_name']}';
    }
    return '';
  }

  @override
  void initState() {
    super.initState();
    if (_canPick) _people = _fetchPeople();
    appRefresh.addListener(_reload);
  }

  @override
  void dispose() {
    appRefresh.removeListener(_reload);
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _fetchPeople() async {
    final rows = await supabase
        .from('profiles')
        .select('id, full_name')
        .eq('active', true)
        .isFilter('deleted_at', null)
        .order('full_name');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<List<Map<String, dynamic>>> _fetch() async {
    if (_isCompany) {
      final gen = await supabase
          .from('general_ledger')
          .select()
          .order('created_at', ascending: false);
      return [
        for (final g in gen) {...Map<String, dynamic>.from(g as Map), 'kind': 'general'},
      ];
    }
    final rows = await supabase
        .from('ledger_entries')
        .select()
        .eq('employee_id', _selected)
        .order('created_at', ascending: false);
    final out = List<Map<String, dynamic>>.from(rows);
    // قيود الإدارة (إضافي / خصم / قيد / إثبات راتب) تدخل في كشف الحساب أيضاً
    try {
      final r = await supabase.rpc('staff_account', params: {'p_emp': _selected});
      for (final e in (r as List)) {
        final m = Map<String, dynamic>.from(e as Map);
        if (m['o_src'] != 'entry' || m['o_voided'] == true) continue;
        final isDebit = toNum(m['o_debit']) > 0;
        out.add({
          'note': m['o_note'],
          'created_at': m['o_at'],
          'amount': isDebit ? toNum(m['o_debit']) : toNum(m['o_credit']),
          '_entry': m['o_kind'],
          '_debit': isDebit,
        });
      }
    } catch (_) {}
    // عمليات صُرفت ولم يؤكد المستخدم استلامها بعد (لا تدخل في الرصيد)
    try {
      final pend = await supabase
          .from('expense_requests')
          .select()
          .eq('requester_id', _selected)
          .eq('status', 'disbursed')
          .inFilter('kind', ['cash', 'deposit'])
          .order('disbursed_at', ascending: false);
      for (final r in pend) {
        out.add({
          'note': r['reason'],
          'created_at': r['disbursed_at'],
          'amount': toNum(r['amount']),
          'kind': r['kind'],
          'wallet': r['wallet'],
          '_pending': true,
        });
      }
    } catch (_) {}
    out.sort((a, b) => '${b['created_at']}'.compareTo('${a['created_at']}'));
    return out;
  }

  Future<void> _pickParty() async {
    final people = _peopleList;
    final r = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) {
        String q = '';
        return StatefulBuilder(builder: (ctx, setS) {
          final opts = <List<String>>[
            if (_canCompany) [_box, 'الصندوق'],
            if (_canCompany) [_company, 'مصروفات الشركة'],
            for (final p in people)
              ['${p['id']}', p['id'] == _me ? 'كشف حسابي' : '${p['full_name']}'],
          ];
          final shown = [
            for (final o in opts)
              if (q.isEmpty || o[1].contains(q)) o
          ];
          return Padding(
            padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.7,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                    autofocus: true,
                    onChanged: (v) => setS(() => q = v.trim()),
                    decoration: const InputDecoration(
                      hintText: 'بحث باسم الحساب',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(children: [
                    for (final o in shown)
                      ListTile(
                        leading: Icon(
                            o[0] == _box
                                ? Icons.account_balance_wallet_outlined
                                : o[0] == _company
                                    ? Icons.business_outlined
                                    : Icons.person_outline,
                            color: _selected == o[0] ? brandGold : null),
                        title: Text(o[1]),
                        selected: _selected == o[0],
                        onTap: () => Navigator.pop(ctx, o[0]),
                      ),
                    if (shown.isEmpty)
                      const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: Text('لا توجد نتائج'))),
                  ]),
                ),
              ]),
            ),
          );
        });
      },
    );
    if (r != null && r != _selected) {
      setState(() => _selected = r);
      if (r != _box) _reload();
    }
  }

  Widget _partyField() => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: InkWell(
          onTap: _pickParty,
          child: InputDecorator(
            decoration: const InputDecoration(
              labelText: 'الحساب',
              border: OutlineInputBorder(),
              filled: true,
              fillColor: Colors.white,
              suffixIcon: Icon(Icons.search),
            ),
            child: Text(_selectedName),
          ),
        ),
      );

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _fetch();
    });
  }

  List<Map<String, dynamic>> _filtered(List<Map<String, dynamic>> all) {
    return [
      for (final r in all)
        if (DateTime.tryParse('${r['created_at']}') != null &&
            _period.contains(DateTime.parse('${r['created_at']}').toLocal()))
          r,
    ];
  }

  Future<void> _exportPdf(List<Map<String, dynamic>> rows) {
    num total = 0;
    for (final r in rows) {
      total += toNum(r['amount']);
    }
    return shareStatementPdf(
      title: _isCompany ? 'كشف مصروفات الشركة' : 'كشف حساب موظف',
      party: _selectedName,
      subtitle: 'الفترة: ${_period.label}',
      summary: const [],
      headers: ledgerPdfHeaders,
      flex: ledgerPdfFlex,
      rows: ledgerPdfRows(rows),
      totalsRow: ledgerPdfTotals(rows),
      balance: ledgerBalanceFor(rows),
      footerNote: statementFooterNote,
      filename: 'account_statement_${fileStamp()}.pdf',
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isBox && _canCompany) {
      return Scaffold(
        appBar: AppBar(title: const Text('كشف الحساب')),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: _people == null
                ? const SizedBox.shrink()
                : FutureBuilder<List<Map<String, dynamic>>>(
                    future: _people,
                    builder: (context, ps) {
                      if (ps.data != null) _peopleList = ps.data!;
                      return _partyField();
                    }),
          ),
          const Expanded(child: CashStatementTab()),
        ]),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('كشف الحساب')),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      floatingActionButton: _fabRows.isEmpty
          ? null
          : liftFab(PdfFab(
              onPressed: () => runExport(context, () => _exportPdf(_cur)))),
      body: RefreshIndicator(
        onRefresh: () async {
          _reload();
          await _future;
        },
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _future,
          builder: (context, s) {
            final allRows = _filtered(s.data ?? const <Map<String, dynamic>>[]);
            final rows = [for (final r in allRows) if (r['_pending'] != true) r];
            final pending = [for (final r in allRows) if (r['_pending'] == true) r];
            if (s.connectionState == ConnectionState.done && !s.hasError) {
              _cur = rows;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _fabRows.length != rows.length) {
                  setState(() {
                    _fabRows = rows;
                  });
                }
              });
            }
            num total = 0;
            for (final r in rows) {
              if (r['_entry'] == null) total += toNum(r['amount']);
            }
            final balance = ledgerBalanceFor(rows);
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
              children: [
                if (_people != null)
                  FutureBuilder<List<Map<String, dynamic>>>(
                    future: _people,
                    builder: (context, ps) {
                      final people = ps.data;
                      if (people == null) return const SizedBox.shrink();
                      _peopleList = people;
                      return _partyField();
                    },
                  ),
                PeriodBar(
                    value: _period,
                    onChanged: (p) => setState(() => _period = p)),
                const SizedBox(height: 10),
                darkCard([
                  Text(_isCompany ? 'إجمالي مصروفات الشركة' : 'إجمالي المستلم',
                      style: const TextStyle(color: Color(0xFFB8BEC6))),
                  Text('${formatAmount(total)} ر.ي',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.bold)),
                  Text('${rows.length} عملية',
                      style: const TextStyle(color: Color(0xFFB8BEC6))),
                  if (!_isCompany && rows.isNotEmpty)
                    Text('الرصيد: ${balanceSentence(balance)}',
                        style: const TextStyle(
                            color: Color(0xFFE6C766),
                            fontWeight: FontWeight.bold)),
                ]),
                const SizedBox(height: 16),
                if (s.connectionState != ConnectionState.done)
                  const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()))
                else if (s.hasError)
                  errBox(s.error!)
                else if (rows.isEmpty && pending.isEmpty)
                  emptyNote('لا توجد عمليات مسجّلة')
                else ...[
                  if (pending.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFCD34D)),
                      ),
                      child: Text(
                          'بانتظار تأكيد الاستلام (${pending.length}) — لم يؤكد المستخدم استلامها بعد، ولا تدخل في الرصيد حتى يؤكد.',
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w800)),
                    ),
                    for (final r in pending)
                      Opacity(
                        opacity: 0.75,
                        child: Column(children: [
                          ledgerTile(r),
                          const Padding(
                            padding: EdgeInsets.only(bottom: 8),
                            child: Text('⏳ لم يؤكد المستخدم الاستلام',
                                style: TextStyle(
                                    fontSize: 11.5, color: Color(0xFFB45309))),
                          ),
                        ]),
                      ),
                    const Divider(),
                  ],
                  for (final r in rows) ledgerTile(r),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
