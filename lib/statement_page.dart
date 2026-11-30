import 'package:flutter/material.dart';

import 'account_tabs.dart';
import 'app_state.dart';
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

  bool get _canPick => can('view_others_statements');
  bool get _canCompany => can('view_cash_statement');
  bool get _isCompany => _selected == _company;

  String get _selectedName {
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
    return List<Map<String, dynamic>>.from(rows);
  }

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
      subtitle: '$_selectedName • الفترة: ${_period.label}',
      summary: [
        MapEntry(_isCompany ? 'البند' : 'الموظف', _selectedName),
        MapEntry(_isCompany ? 'إجمالي المصروفات' : 'إجمالي المستلم',
            '${formatAmount(total)} ر.ي'),
        MapEntry('عدد العمليات', '${rows.length}'),
      ],
      headers: ledgerPdfHeaders,
      flex: ledgerPdfFlex,
      rows: [for (final r in rows) ledgerPdfRow(r)],
      filename: 'account_statement_${fileStamp()}.pdf',
    );
  }

  @override
  Widget build(BuildContext context) {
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
            final rows = _filtered(s.data ?? const <Map<String, dynamic>>[]);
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
              total += toNum(r['amount']);
            }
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
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: DropdownButtonFormField<String>(
                          value: _selected,
                          decoration: const InputDecoration(
                            labelText: 'الموظف',
                            border: OutlineInputBorder(),
                            filled: true,
                            fillColor: Colors.white,
                          ),
                          items: [
                            if (_canCompany)
                              const DropdownMenuItem(
                                value: _company,
                                child: Text('مصروفات الشركة'),
                              ),
                            for (final p in people)
                              DropdownMenuItem(
                                value: p['id'] as String,
                                child: Text(p['id'] == _me
                                    ? 'كشف حسابي'
                                    : '${p['full_name']}'),
                              ),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() => _selected = v);
                            _reload();
                          },
                        ),
                      );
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
                ]),
                const SizedBox(height: 16),
                if (s.connectionState != ConnectionState.done)
                  const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()))
                else if (s.hasError)
                  errBox(s.error!)
                else if (rows.isEmpty)
                  emptyNote('لا توجد عمليات مسجّلة')
                else
                  for (final r in rows) ledgerTile(r),
              ],
            );
          },
        ),
      ),
    );
  }
}
