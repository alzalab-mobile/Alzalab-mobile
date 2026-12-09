import 'dart:async';

import 'package:flutter/material.dart';

import 'app_state.dart';
import 'brand.dart';
import 'brand_tabs.dart';
import 'main.dart' show supabase;
import 'notify_service.dart';
import 'ops_actions.dart' show toastOf;
import 'period_filter.dart' show Period, PeriodKind;
import 'returns_page.dart' show showReturnInvoiceSheet;
import 'staff_entries_page.dart' show AddStaffEntryPage, StaffEntriesPage;
import 'utils.dart';

const _kNames = <String, String>{
  'bonus': 'إضافي',
  'penalty': 'خصم',
  'journal_debit': 'قيد مدين',
  'journal_credit': 'قيد دائن',
};
const _kColors = <String, Color>{
  'bonus': Color(0xFF16A34A),
  'penalty': Color(0xFFDC2626),
  'journal_debit': Color(0xFFDC2626),
  'journal_credit': Color(0xFF16A34A),
};

List<Map<String, dynamic>> _rows(dynamic res) =>
    [for (final r in (res as List)) Map<String, dynamic>.from(r as Map)];

class _BookedUndo {
  final bool isInvoice;
  final Map<String, dynamic> item;
  const _BookedUndo({required this.isInvoice, required this.item});
}

/// أيقونة «القيود غير المقيَّدة» بعدّاد، بجوار أيقونة الرسائل.
/// تظهر لمن يملك صلاحية «تأكيد القيد المحاسبي».
class UnbookedButton extends StatefulWidget {
  const UnbookedButton({super.key});
  @override
  State<UnbookedButton> createState() => _UnbookedButtonState();
}

class _UnbookedButtonState extends State<UnbookedButton> {
  int _count = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    appRefresh.addListener(_load);
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => _load());
    _load();
  }

  @override
  void dispose() {
    appRefresh.removeListener(_load);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final n = await supabase.rpc('staff_unbooked_count');
      var total = (n as num?)?.toInt() ?? 0;
      try {
        final r = await supabase.rpc('returns_unbooked_count');
        total += (r as num?)?.toInt() ?? 0;
      } catch (_) {}
      if (mounted) setState(() => _count = total);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'القيود غير المقيَّدة',
      style: IconButton.styleFrom(
        backgroundColor: brandBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: Badge(
        isLabelVisible: _count > 0,
        backgroundColor: const Color(0xFFDC2626),
        textColor: Colors.white,
        label: Text(_count > 99 ? '99+' : '$_count'),
        child: const Icon(Icons.fact_check_outlined, color: brandDark),
      ),
      onPressed: () async {
        await Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const UnbookedPage()));
        _load();
      },
    );
  }
}

/// شاشة «القيود غير المقيَّدة»:
/// - التاريخ الافتراضي سنة كاملة مع إمكانية التبديل للشهر
/// - تبويبان: غير مقيدة (افتراضي) + قيود مقيدة
/// - رمز تراجع يظهر في الأعلى بعد نقل القيد إلى مقيدة، بالإضافة لزر فتح العملية نفسها
class UnbookedPage extends StatefulWidget {
  const UnbookedPage({super.key});
  @override
  State<UnbookedPage> createState() => _UnbookedPageState();
}

class _UnbookedPageState extends State<UnbookedPage> {
  bool _yearMode = true;
  DateTime _cursor = DateTime(DateTime.now().year, DateTime.now().month, 1);

  List<Map<String, dynamic>> _unbookedStaff = [];
  List<Map<String, dynamic>> _bookedStaff = [];
  List<Map<String, dynamic>> _unbookedInv = [];

  /// فواتير تم تقييدها في هذه الجلسة (للعرض في تبويب «قيود مقيدة»)
  final List<Map<String, dynamic>> _sessionBookedInv = [];

  /// احتياطي لقيود الموظفين المقيدة في الجلسة إذا لم تتوفر صلاحية staff_entries_list
  final List<Map<String, dynamic>> _sessionBookedStaff = [];

  /// سجل آخر عمليات التقييد لإظهار رمز التراجع في الأعلى
  final List<_BookedUndo> _undoStack = [];

  bool _loading = true;
  bool _undoBusy = false;
  Object? _err;
  final Set<String> _busy = {};

  DateTime? _entryDate(Map<String, dynamic> e) =>
      DateTime.tryParse('${e['e_date'] ?? e['e_at'] ?? ''}')?.toLocal();

  bool _inPeriod(DateTime? d) {
    if (d == null) return true;
    if (_yearMode) return d.year == _cursor.year;
    return d.year == _cursor.year && d.month == _cursor.month;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      List<Map<String, dynamic>> unbookedStaff = [];
      List<Map<String, dynamic>> bookedStaff = [];
      var usedFullList = false;

      if (can('entries_view_all')) {
        try {
          final all = _rows(await supabase.rpc('staff_entries_list'));
          usedFullList = true;
          for (final e in all) {
            if (e['e_voided'] == true) continue;
            final k = '${e['e_kind']}';
            if (!_kNames.containsKey(k)) continue;
            if (!_inPeriod(_entryDate(e))) continue;
            if (e['e_booked'] == true) {
              bookedStaff.add(e);
            } else {
              unbookedStaff.add(e);
            }
          }
          bookedStaff.sort((a, b) =>
              '${b['e_booked_at'] ?? b['e_date'] ?? ''}'
                  .compareTo('${a['e_booked_at'] ?? a['e_date'] ?? ''}'));
        } catch (_) {
          usedFullList = false;
        }
      }

      if (!usedFullList) {
        if (_yearMode) {
          final batches = await Future.wait([
            for (var m = 1; m <= 12; m++)
              supabase.rpc('staff_unbooked_list', params: {
                'p_month': '${_cursor.year}-${m.toString().padLeft(2, '0')}-01',
              }),
          ]);
          final seen = <String>{};
          for (final b in batches) {
            for (final e in _rows(b)) {
              final id = '${e['e_id']}';
              if (seen.add(id)) unbookedStaff.add(e);
            }
          }
          unbookedStaff.sort((a, b) =>
              '${b['e_date'] ?? b['e_at'] ?? ''}'
                  .compareTo('${a['e_date'] ?? a['e_at'] ?? ''}'));
        } else {
          unbookedStaff = _rows(await supabase.rpc('staff_unbooked_list', params: {
            'p_month':
                '${_cursor.year}-${_cursor.month.toString().padLeft(2, '0')}-01',
          }));
        }
        bookedStaff = [
          for (final e in _sessionBookedStaff)
            if (_inPeriod(_entryDate(e))) e
        ];
      }

      List<Map<String, dynamic>> unbookedInv = [];
      try {
        unbookedInv = _rows(await supabase.rpc('returns_unbooked_list'));
      } catch (_) {}

      final unbookedInvIds = {for (final p in unbookedInv) '${p['p_id']}'};
      _sessionBookedInv
          .removeWhere((p) => unbookedInvIds.contains('${p['p_id']}'));

      _unbookedStaff = unbookedStaff;
      _bookedStaff = bookedStaff;
      _unbookedInv = unbookedInv;
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  void _shift(int d) {
    setState(() {
      if (_yearMode) {
        _cursor = DateTime(_cursor.year + d, _cursor.month, 1);
      } else {
        _cursor = DateTime(_cursor.year, _cursor.month + d, 1);
      }
    });
    _load();
  }

  void _togglePeriodMode() {
    setState(() => _yearMode = !_yearMode);
    _load();
  }

  Future<void> _bookInvoice(Map<String, dynamic> p) async {
    final id = '${p['p_id']}';
    setState(() => _busy.add(id));
    try {
      await supabase.rpc('returns_process_book', params: {'p_id': p['p_id']});
      _onInvoiceBooked(p);
      if (mounted) toastOf(context, 'تم تقييد الفاتورة');
      appRefresh.value++;
      await _load();
    } catch (err) {
      if (mounted) toastOf(context, arabicError(err), error: true);
    }
    if (mounted) setState(() => _busy.remove(id));
  }

  void _onInvoiceBooked(Map<String, dynamic> p) {
    final id = '${p['p_id']}';
    final copy = {...p, 'p_booked': true};
    _sessionBookedInv.removeWhere((x) => '${x['p_id']}' == id);
    _sessionBookedInv.insert(0, copy);
    _undoStack.add(_BookedUndo(isInvoice: true, item: copy));
    unawaited(NotifyService.instance.dismissEverywhere('unbooked', tab: 'unbooked'));
  }

  Future<void> _setStaffBooked(Map<String, dynamic> e, bool booked,
      {bool fromTopUndo = false}) async {
    final id = '${e['e_id']}';
    setState(() => _busy.add(id));
    try {
      await supabase.rpc('staff_entry_book',
          params: {'p_id': e['e_id'], 'p_booked': booked});
      if (booked) {
        final copy = {
          ...e,
          'e_booked': true,
          'e_booked_at': DateTime.now().toIso8601String(),
        };
        _sessionBookedStaff.removeWhere((x) => '${x['e_id']}' == id);
        _sessionBookedStaff.insert(0, copy);
        _undoStack.add(_BookedUndo(isInvoice: false, item: copy));
        unawaited(NotifyService.instance.dismissEverywhere('unbooked', tab: 'unbooked'));
        if (mounted) toastOf(context, 'تم تقييد القيد ونقله إلى المقيدة');
      } else {
        _sessionBookedStaff.removeWhere((x) => '${x['e_id']}' == id);
        if (!fromTopUndo) {
          _undoStack.removeWhere(
              (u) => !u.isInvoice && '${u.item['e_id']}' == id);
        }
        if (mounted) {
          toastOf(context, 'تم التراجع وإرجاع القيد إلى غير المقيدة');
        }
      }
      appRefresh.value++;
      await _load();
    } catch (err) {
      if (mounted) toastOf(context, arabicError(err), error: true);
    }
    if (mounted) setState(() => _busy.remove(id));
  }

  Future<void> _undoLast() async {
    if (_undoStack.isEmpty || _undoBusy) return;
    final last = _undoStack.last;
    setState(() => _undoBusy = true);
    try {
      if (!last.isInvoice) {
        _undoStack.removeLast();
        await _setStaffBooked(last.item, false, fromTopUndo: true);
      } else {
        final id = last.item['p_id'];
        var reverted = false;
        try {
          await supabase.rpc('returns_process_book',
              params: {'p_id': id, 'p_booked': false});
          reverted = true;
        } catch (_) {
          try {
            await supabase.rpc('returns_process_unbook', params: {'p_id': id});
            reverted = true;
          } catch (_) {}
        }
        _undoStack.removeLast();
        if (reverted) {
          _sessionBookedInv.removeWhere((x) => '${x['p_id']}' == '$id');
          appRefresh.value++;
          await _load();
          if (mounted) {
            toastOf(context, 'تم التراجع وإرجاع الفاتورة إلى غير المقيدة');
          }
        } else {
          if (mounted) {
            toastOf(
              context,
              'تقييد فواتير المردود نهائي في قاعدة البيانات الحالية (التراجع متاح لقيود الموظفين)',
              error: true,
            );
          }
        }
      }
    } finally {
      if (mounted) setState(() => _undoBusy = false);
    }
  }

  Future<void> _openInvoiceInSystem(Map<String, dynamic> p,
      {required bool booked}) async {
    final bookedNow =
        await showReturnInvoiceSheet(context, p, allowBook: !booked);
    if (bookedNow == true) {
      _onInvoiceBooked(p);
      if (mounted) toastOf(context, 'تم تقييد الفاتورة');
      appRefresh.value++;
      await _load();
    }
  }

  Future<void> _openEntryInSystem(Map<String, dynamic> e,
      {required bool booked}) async {
    if (can('entries_view_all')) {
      final yearStart = DateTime(_cursor.year, 1, 1);
      final yearEnd = DateTime(_cursor.year, 12, 31);
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => StaffEntriesPage(
          initialEmp: {
            's_id': e['e_emp_id'],
            's_name': e['e_emp_name'],
          },
          initialBook: booked ? 'done' : 'open',
          initialPeriod: Period(
            PeriodKind.range,
            DateTimeRange(start: yearStart, end: yearEnd),
          ),
          highlightEntryId: '${e['e_id']}',
        ),
      ));
      if (mounted) await _load();
      return;
    }
    if (can('entries_edit')) {
      final ok = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => AddStaffEntryPage(edit: e)),
      );
      if (ok == true && mounted) await _load();
      return;
    }
    if (mounted) await _details(e, booked: booked);
  }

  Future<void> _details(Map<String, dynamic> e, {required bool booked}) async {
    final k = '${e['e_kind']}';
    final act = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('${_kNames[k] ?? k} • ${e['e_emp_name']}'),
          content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _line('المبلغ', '${formatAmount(toNum(e['e_amount']))} ر.ي'),
                _line(
                    'التاريخ',
                    formatDateOnly(
                        DateTime.tryParse('${e['e_date']}') ?? DateTime.now())),
                _line('البيان', '${e['e_note'] ?? ''}'),
                _line('أدخله', '${e['e_by'] ?? ''}'),
                if (booked && '${e['e_booked_by'] ?? ''}'.isNotEmpty)
                  _line('قيّده', '${e['e_booked_by']}'),
              ]),
          actions: [
            TextButton.icon(
              onPressed: () => Navigator.pop(ctx, 'open'),
              icon: const Icon(Icons.open_in_new, size: 17),
              label: const Text('فتح العملية'),
            ),
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
            if (!booked)
              FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A)),
                  onPressed: () => Navigator.pop(ctx, 'book'),
                  icon: const Icon(Icons.check),
                  label: const Text('تقييد'))
            else
              FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626)),
                  onPressed: () => Navigator.pop(ctx, 'unbook'),
                  icon: const Icon(Icons.undo_rounded),
                  label: const Text('تراجع')),
          ],
        ),
      ),
    );
    if (act == 'book') {
      await _setStaffBooked(e, true);
    } else if (act == 'unbook') {
      await _setStaffBooked(e, false);
    } else if (act == 'open') {
      await _openEntryInSystem(e, booked: booked);
    }
  }

  Widget _line(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Text.rich(TextSpan(children: [
          TextSpan(
              text: '$k: ',
              style: const TextStyle(
                  fontWeight: FontWeight.w800, color: Color(0xFF6B7280))),
          TextSpan(text: v),
        ])),
      );

  Widget _invTile(Map<String, dynamic> p, {required bool booked}) {
    final id = '${p['p_id']}';
    const c = Color(0xFF7C3AED);
    final busy = _busy.contains(id);
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openInvoiceInSystem(p, booked: booked),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                            color: c.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(8)),
                        child: const Text('فاتورة مردود مشتريات',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: c)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('${p['p_supplier']}',
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w900)),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    Text(
                        'فاتورة #${p['p_no']}${'${p['p_ref']}'.isEmpty ? '' : ' • ${p['p_ref']}'} • ${p['p_by'] ?? ''}',
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF6B7280))),
                  ]),
            ),
            Text(formatAmount(toNum(p['p_total'])),
                style: const TextStyle(
                    fontSize: 14.5, fontWeight: FontWeight.w900, color: c)),
            const SizedBox(width: 2),
            IconButton(
              tooltip: 'فتح واستعراض الفاتورة',
              visualDensity: VisualDensity.compact,
              onPressed: () => _openInvoiceInSystem(p, booked: booked),
              icon: const Icon(Icons.open_in_new,
                  size: 20, color: brandGoldDark),
            ),
            if (!booked)
              busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : IconButton(
                      tooltip: 'تقييد',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _bookInvoice(p),
                      icon: const Icon(Icons.check_circle_outline,
                          color: Color(0xFF16A34A))),
          ]),
        ),
      ),
    );
  }

  Widget _staffTile(Map<String, dynamic> e, {required bool booked}) {
    final k = '${e['e_kind']}';
    final c = _kColors[k] ?? brandGold;
    final id = '${e['e_id']}';
    final d = _entryDate(e);
    final busy = _busy.contains(id);
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _details(e, booked: booked),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                            color: c.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(8)),
                        child: Text(_kNames[k] ?? k,
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: c)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('${e['e_emp_name']}',
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w900)),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    Text('${e['e_note'] ?? ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF6B7280))),
                    Text(
                        '${d == null ? '' : formatDateOnly(d)} • ${e['e_by'] ?? ''}'
                        '${booked && '${e['e_booked_by'] ?? ''}'.isNotEmpty ? ' • قيّده ${e['e_booked_by']}' : ''}',
                        style: const TextStyle(
                            fontSize: 11, color: Color(0xFF9CA3AF))),
                  ]),
            ),
            Text(formatAmount(toNum(e['e_amount'])),
                style: TextStyle(
                    fontSize: 14.5, fontWeight: FontWeight.w900, color: c)),
            const SizedBox(width: 2),
            IconButton(
              tooltip: 'فتح العملية في النظام',
              visualDensity: VisualDensity.compact,
              onPressed: () => _openEntryInSystem(e, booked: booked),
              icon: const Icon(Icons.open_in_new,
                  size: 20, color: brandGoldDark),
            ),
            busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : booked
                    ? IconButton(
                        tooltip: 'تراجع عن التقييد',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _setStaffBooked(e, false),
                        icon: const Icon(Icons.undo_rounded,
                            color: Color(0xFFDC2626)),
                      )
                    : IconButton(
                        tooltip: 'تقييد',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _setStaffBooked(e, true),
                        icon: const Icon(Icons.check_circle_outline,
                            color: Color(0xFF16A34A)),
                      ),
          ]),
        ),
      ),
    );
  }

  Widget _buildTabContent({required bool booked}) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_err != null) {
      return Center(child: Text(arabicError(_err!)));
    }
    final invList = booked ? _sessionBookedInv : _unbookedInv;
    final staffList = booked ? _bookedStaff : _unbookedStaff;
    if (invList.isEmpty && staffList.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 110),
            Center(
              child: Text(
                booked
                    ? (_yearMode
                        ? 'لا توجد قيود مقيَّدة في سنة ${_cursor.year}'
                        : 'لا توجد قيود مقيَّدة في هذا الشهر')
                    : (_yearMode
                        ? 'لا توجد قيود غير مقيَّدة في سنة ${_cursor.year} ✓'
                        : 'لا توجد قيود غير مقيَّدة في هذا الشهر ✓'),
                style: const TextStyle(color: Color(0xFF6B7280)),
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 40),
        children: [
          if (invList.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 4, 2, 6),
              child: Text(
                booked
                    ? 'فواتير مردود المشتريات المقيَّدة'
                    : 'فواتير مردود المشتريات (كل الأشهر)',
                style: const TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w900),
              ),
            ),
            for (final p in invList) _invTile(p, booked: booked),
            const SizedBox(height: 8),
          ],
          if (staffList.isNotEmpty) ...[
            if (invList.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 4, 2, 6),
                child: Text(
                  booked ? 'قيود الموظفين المقيَّدة' : 'قيود الموظفين',
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w900),
                ),
              ),
            for (final e in staffList) _staffTile(e, booked: booked),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final unbookedCount = _unbookedStaff.length + _unbookedInv.length;
    final bookedCount = _bookedStaff.length + _sessionBookedInv.length;
    final periodLabel = _yearMode
        ? 'سنة ${_cursor.year}'
        : '${_cursor.year}-${_cursor.month.toString().padLeft(2, '0')}';

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: brandBg,
        appBar: AppBar(
          backgroundColor: brandDark,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: Colors.white),
          title: const Text('القيود غير المقيَّدة',
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Colors.white)),
          actions: [
            if (_undoStack.isNotEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                    end: 8, top: 8, bottom: 8),
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    backgroundColor: brandGold,
                    foregroundColor: brandDark,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _undoBusy ? null : _undoLast,
                  icon: _undoBusy
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: brandDark))
                      : const Icon(Icons.undo_rounded, size: 18),
                  label: Text(
                    _undoStack.length > 1
                        ? 'تراجع (${_undoStack.length})'
                        : 'تراجع',
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
          ],
        ),
        body: Column(
          children: [
            Container(
              color: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  IconButton(
                      icon: const Icon(Icons.chevron_right),
                      onPressed: () => _shift(-1)),
                  Text(periodLabel,
                      style: const TextStyle(
                          fontSize: 16.5, fontWeight: FontWeight.w900)),
                  IconButton(
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => _shift(1)),
                  const Spacer(),
                  ActionChip(
                    avatar: Icon(
                      _yearMode
                          ? Icons.calendar_today_outlined
                          : Icons.date_range_outlined,
                      size: 16,
                      color: brandDark,
                    ),
                    label: Text(
                      _yearMode ? 'عرض بالشهر' : 'عرض بالسنة',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                    backgroundColor: brandGoldLight,
                    side: BorderSide(color: brandGold.withOpacity(0.5)),
                    onPressed: _togglePeriodMode,
                  ),
                ],
              ),
            ),
            Expanded(
              child: BrandSegmentedTabs(
                initialIndex: 0,
                labels: const ['غير مقيدة', 'قيود مقيدة'],
                icons: const [
                  Icons.pending_actions_outlined,
                  Icons.verified_outlined,
                ],
                badges: [unbookedCount, bookedCount],
                badgeColors: const [
                  Color(0xFFDC2626),
                  Color(0xFF16A34A),
                ],
                views: [
                  _buildTabContent(booked: false),
                  _buildTabContent(booked: true),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
