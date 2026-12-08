import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_state.dart';
import 'brand.dart';
import 'pdf_export.dart';
import 'ops_actions.dart';
import 'utils.dart';

/// «النقل والتحويل»: ترتيب التحويل المخزني للأصناف المرتجعة
/// من مخزن المحل (1) إلى مخزن الأصناف غير الصالحة للبيع (4)، والتحويل العكسي عند الحاجة.
class ReturnsXferPage extends StatefulWidget {
  const ReturnsXferPage({super.key});
  @override
  State<ReturnsXferPage> createState() => _ReturnsXferPageState();
}

class _ReturnsXferPageState extends State<ReturnsXferPage> {
  final _sb = Supabase.instance.client;
  String _mode = 'pending'; // pending | done | dirty
  List<Map<String, dynamic>> _rows = [];
  final Set<String> _sel = {};
  int _cPending = 0, _cDirty = 0;
  bool _loading = true, _busy = false;
  Object? _err;

  bool get _canDo => can('returns_transfer');

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<Map<String, dynamic>> _list(dynamic r) =>
      [for (final x in (r as List)) Map<String, dynamic>.from(x as Map)];

  Future<void> _load() async {
    try {
      _rows = _list(await _sb.rpc('returns_xfer_list', params: {'p_mode': _mode}));
      final c = _list(await _sb.rpc('returns_xfer_count'));
      if (c.isNotEmpty) {
        _cPending = toNum(c.first['c_pending']).toInt();
        _cDirty = toNum(c.first['c_dirty']).toInt();
      }
      _sel.removeWhere((id) => !_rows.any((r) => '${r['r_id']}' == id));
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  String _q(dynamic v) {
    final n = toNum(v);
    return n == n.truncate() ? '${n.toInt()}' : '$n';
  }

  List<Map<String, dynamic>> get _selRows =>
      [for (final r in _rows) if (_sel.contains('${r['r_id']}')) r];

  Future<String?> _askNo(String title) async {
    final c = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(
              labelText: 'رقم التحويل المحاسبي', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text.trim()),
              child: const Text('تأكيد')),
        ],
      ),
    );
    c.dispose();
    return (r == null || r.isEmpty) ? null : r;
  }

  Future<void> _run(Future<void> Function() job, String ok) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
      if (mounted) toastOf(context, ok);
      _sel.clear();
      await _load();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _markOut() async {
    final rows = _selRows;
    if (rows.isEmpty) return;
    final no = await _askNo('تحويل ${rows.length} صنف من (1) إلى (4)');
    if (no == null) return;
    await _run(() async {
      await _sb.rpc('returns_xfer_mark', params: {
        'p_ids': [for (final r in rows) r['r_id']],
        'p_dir': 'out',
        'p_no': no,
      });
    }, 'تم تسجيل التحويل رقم $no');
  }

  Future<void> _markBack() async {
    final rows = [for (final r in _selRows) if (r['r_back_no'] == null) r];
    if (rows.isEmpty) {
      toastOf(context, 'الأصناف المحددة محوَّلة عكسياً مسبقاً', error: true);
      return;
    }
    final no = await _askNo('تحويل عكسي ${rows.length} صنف من (4) إلى (1)');
    if (no == null) return;
    await _run(() async {
      await _sb.rpc('returns_xfer_mark', params: {
        'p_ids': [for (final r in rows) r['r_id']],
        'p_dir': 'back',
        'p_no': no,
      });
    }, 'تم تسجيل التحويل العكسي رقم $no');
  }

  Future<void> _undo(String dir, String label) async {
    final rows = _selRows;
    if (rows.isEmpty) return;
    final ok = await confirmDialog(context,
        title: label,
        message: 'سيُطبَّق على ${rows.length} صنف محدد.',
        confirmText: 'تنفيذ',
        confirmColor: const Color(0xFFDC2626));
    if (!ok) return;
    await _run(() async {
      await _sb.rpc('returns_xfer_undo',
          params: {'p_ids': [for (final r in rows) r['r_id']], 'p_dir': dir});
    }, 'تم');
  }

  Future<void> _print({required bool back}) async {
    final rows = _selRows.isEmpty ? _rows : _selRows;
    if (rows.isEmpty) return;
    num tot = 0;
    for (final r in rows) {
      tot += toNum(r['r_qty']);
    }
    final no = rows
        .map((r) => '${back ? r['r_back_no'] ?? '' : r['r_out_no'] ?? ''}')
        .where((e) => e.isNotEmpty)
        .toSet()
        .join('، ');
    await runExport(
        context,
        () => shareStatementPdf(
              title: back
                  ? 'تحويل مخزني من مخزن (4) إلى مخزن (1)'
                  : 'تحويل مخزني من مخزن (1) إلى مخزن (4)',
              party: no.isEmpty ? null : 'رقم التحويل: $no',
              subtitle: 'عدد الأصناف: ${rows.length}',
              summary: const [],
              headers: const ['رقم الصنف', 'اسم الصنف', 'الكمية', 'التقرير'],
              flex: const [2.0, 5.0, 1.2, 1.4],
              rows: [
                for (final r in rows)
                  [
                    '${r['r_item_no']}',
                    '${r['r_item_name']}',
                    _q(r['r_qty']),
                    '${r['r_no']}',
                  ]
              ],
              totalsRow: ['', 'إجمالي الكمية', _q(tot), ''],
              filename: 'stock_transfer_${fileStamp()}.pdf',
            ));
  }

  Widget _chip(String m, String label, int n, Color c) {
    final sel = _mode == m;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          setState(() {
            _mode = m;
            _sel.clear();
            _loading = true;
          });
          _load();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: sel ? c : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: sel ? c : const Color(0xFFE5E7EB)),
          ),
          child: Column(children: [
            if (n > 0)
              Text('$n',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      color: sel ? Colors.white : c)),
            Text(label,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: sel ? Colors.white : brandDark)),
          ]),
        ),
      ),
    );
  }

  Widget _tile(Map<String, dynamic> r) {
    final id = '${r['r_id']}';
    final sel = _sel.contains(id);
    final back = r['r_back_no'] != null;
    final deleted = r['r_deleted'] == true;
    return Card(
      elevation: 0,
      color: sel ? const Color(0xFFFFF8E1) : Colors.white,
      margin: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _canDo
            ? () => setState(() => sel ? _sel.remove(id) : _sel.add(id))
            : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 10, 8),
          child: Row(children: [
            if (_canDo)
              Checkbox(
                  value: sel,
                  activeColor: brandGold,
                  onChanged: (_) =>
                      setState(() => sel ? _sel.remove(id) : _sel.add(id))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r['r_item_name']}',
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        decoration: deleted ? TextDecoration.lineThrough : null)),
                const SizedBox(height: 2),
                Text(
                    '${r['r_item_no']} • ${r['r_supplier']} • تقرير ${r['r_no']}',
                    style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280))),
                if (r['r_out_no'] != null)
                  Text(
                      'نُقل (1→4) رقم ${r['r_out_no']} • ${r['r_out_by'] ?? ''}',
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFF15803D))),
                if (back)
                  Text('تحويل عكسي (4→1) رقم ${r['r_back_no']}',
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFF2563EB))),
                if (r['r_dirty'] == true)
                  Text(
                      deleted
                          ? '⚠️ حُذف التقرير بعد النقل: صحّح التحويل المحاسبي'
                          : '⚠️ تغيّرت الكمية/الصنف بعد النقل: صحّح التحويل المحاسبي',
                      style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFDC2626))),
              ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                  color: const Color(0xFFFFF8E1),
                  borderRadius: BorderRadius.circular(10)),
              child: Text(_q(r['r_qty']),
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: brandGoldDark)),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _bar() {
    Widget btn(IconData i, String t, VoidCallback f, {bool primary = false}) =>
        Expanded(
          child: SizedBox(
            height: 44,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: primary ? brandGold : const Color(0xFF2A3136),
                foregroundColor: primary ? brandDark : brandGold,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              onPressed: _busy ? null : f,
              icon: Icon(i, size: 18),
              label: Text(t,
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
            ),
          ),
        );
    final ch = <Widget>[];
    void add(Widget w) {
      if (ch.isNotEmpty) ch.add(const SizedBox(width: 6));
      ch.add(w);
    }

    if (_mode == 'pending') {
      add(btn(Icons.print_outlined, 'ورقة التحويل', () => _print(back: false)));
      if (_canDo && _sel.isNotEmpty) {
        add(btn(Icons.swap_horiz, 'تم التحويل (${_sel.length})', _markOut,
            primary: true));
      }
    } else if (_mode == 'done') {
      add(btn(Icons.print_outlined, 'ورقة التحويل', () => _print(back: false)));
      if (_canDo && _sel.isNotEmpty) {
        add(btn(Icons.undo, 'عكسي 4→1', _markBack, primary: true));
        add(btn(Icons.close, 'تراجع',
            () => _undo('out', 'التراجع عن علامة «تم النقل»')));
      }
    } else if (_canDo && _sel.isNotEmpty) {
      add(btn(Icons.check, 'تم التصحيح (${_sel.length})',
          () => _undo('ack', 'اعتماد التصحيح'),
          primary: true));
    }
    if (ch.isEmpty) return const SizedBox.shrink();
    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(10, 8, 10, 8 + navBarLift),
      child: Row(children: ch),
    );
  }

  @override
  Widget build(BuildContext context) {
    final byDay = <String, List<Map<String, dynamic>>>{};
    for (final r in _rows) {
      final d = DateTime.tryParse(
              '${_mode == 'pending' ? r['r_at'] : (r['r_out_at'] ?? r['r_at'])}')
          ?.toLocal();
      final k = d == null ? '' : formatDateOnly(d);
      byDay.putIfAbsent(k, () => []).add(r);
    }
    return Scaffold(
      backgroundColor: brandBg,
      bottomNavigationBar: _loading ? null : _bar(),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            Row(children: [
              _chip('pending', 'لم يُنقل', _cPending, const Color(0xFFD97706)),
              _chip('done', 'تم النقل', 0, const Color(0xFF16A34A)),
              _chip('dirty', 'يحتاج تصحيح', _cDirty, const Color(0xFFDC2626)),
            ]),
            const SizedBox(height: 8),
            Text(
                _mode == 'pending'
                    ? 'أصناف التقارير الجديدة بانتظار تحويلها من مخزن (1) إلى (4). حدّد الأصناف ثم اضغط «تم التحويل» وأدخل رقم التحويل المحاسبي.'
                    : _mode == 'done'
                        ? 'أصناف تم نقلها. للتحويل العكسي (مثل التبديل من المورد) حدّد الأصناف ثم «عكسي 4→1».'
                        : 'تقارير عُدّلت أو حُذفت بعد نقلها؛ صحّح التحويل المحاسبي ثم اضغط «تم التصحيح».',
                style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280))),
            if (_canDo && _rows.isNotEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => setState(() {
                    if (_sel.length == _rows.length) {
                      _sel.clear();
                    } else {
                      _sel
                        ..clear()
                        ..addAll([for (final r in _rows) '${r['r_id']}']);
                    }
                  }),
                  child: Text(_sel.length == _rows.length ? 'إلغاء التحديد' : 'تحديد الكل'),
                ),
              ),
            if (_loading)
              const Padding(
                  padding: EdgeInsets.all(30),
                  child: Center(child: CircularProgressIndicator()))
            else if (_err != null)
              Text(arabicError(_err!))
            else if (_rows.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(30),
                  child: Center(child: Text('لا توجد أصناف هنا')))
            else
              for (final e in byDay.entries) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
                  child: Text('${e.key} • ${e.value.length}',
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: brandGoldDark)),
                ),
                for (final r in e.value) _tile(r),
              ],
          ],
        ),
      ),
    );
  }
}
