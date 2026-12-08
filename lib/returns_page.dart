import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_state.dart';
import 'brand.dart';
import 'brand_tabs.dart';
import 'items_import_page.dart';
import 'items_source.dart';
import 'ops_actions.dart';
import 'pdf_export.dart';
import 'returns_xfer_page.dart';
import 'system_notifications_page.dart';
import 'utils.dart';

final _sb = Supabase.instance.client;

/// يضيف اسم من يطبع (للتذييل: «طبع بواسطة»)
Future<Map<String, dynamic>> _withPrinter(Map<String, dynamic> r) async {
  var name = '';
  try {
    final p = await _sb
        .from('profiles')
        .select('full_name')
        .eq('id', _sb.auth.currentUser!.id)
        .single();
    name = '${p['full_name'] ?? ''}';
  } catch (_) {}
  return {...r, '_printed_by': name};
}

List<Map<String, dynamic>> _rows(dynamic res) => (res as List)
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList();

/// يضيف لكل تقرير: عدد مرات الطباعة (r_prints) والمخزن (r_wh: 1 = مخزن المحل، 4 = غير صالح للبيع).
/// عند تعذّر الجلب (مثلاً لم يُشغَّل ملف SQL بعد) تُعاد التقارير كما هي.
Future<List<Map<String, dynamic>>> _attachMeta(
    List<Map<String, dynamic>> rows) async {
  final ids = [for (final r in rows) if (r['r_id'] != null) '${r['r_id']}'];
  if (ids.isEmpty) return rows;
  try {
    final m = _rows(await _sb.rpc('returns_reports_meta', params: {'p_ids': ids}));
    final by = {for (final e in m) '${e['m_id']}': e};
    return [
      for (final r in rows)
        {
          ...r,
          'r_prints': by['${r['r_id']}']?['m_prints'],
          'r_wh': by['${r['r_id']}']?['m_wh'],
        }
    ];
  } catch (_) {
    return rows;
  }
}

/// الموردون المرتبطون بالمستخدم الحالي (null = بلا قيد ويرى الكل). يُخزَّن دقيقة واحدة.
Set<String>? _supScope;
DateTime? _supScopeAt;
Future<Set<String>?> _loadSupScope() async {
  final at = _supScopeAt;
  if (at != null && DateTime.now().difference(at).inSeconds < 60) {
    return _supScope;
  }
  try {
    final v = await _sb.rpc('sup_link_scope');
    _supScope = v == null ? null : {for (final e in (v as List)) '$e'};
  } catch (_) {
    _supScope = null; // الدالة غير مثبّتة بعد
  }
  _supScopeAt = DateTime.now();
  return _supScope;
}

/// يُبقي من القائمة ما يخص موردي المستخدم المرتبط بهم فقط (السطر بلا مورد يبقى).
Future<List<Map<String, dynamic>>> _scoped(
    List<Map<String, dynamic>> rows, String key) async {
  final sc = await _loadSupScope();
  if (sc == null) return rows;
  return [
    for (final r in rows)
      if (r[key] == null || sc.contains('${r[key]}')) r
  ];
}

/// جلب قائمة تقارير (أي استدعاء لـ returns_reports_list) مع إلحاق عدد الطباعة والمخزن.
Future<List<Map<String, dynamic>>> _metaRows(Future<dynamic> res) async =>
    _scoped(await _attachMeta(_rows(await res)), 'r_supplier_id');

int? _printsOf(Map<String, dynamic> r) =>
    r['r_prints'] == null ? null : toNum(r['r_prints']).toInt();

/// يسجّل عملية طباعة للتقرير ويرجع إجمالي مرات طباعته.
Future<int?> _markPrinted(dynamic id) async {
  if (id == null) return null;
  try {
    final v = await _sb.rpc('returns_mark_printed', params: {'p_id': '$id'});
    return v == null ? null : toNum(v).toInt();
  } catch (_) {
    return null;
  }
}

/// يطبع تقرير مرتجع (حراري أو A4) ويحسب مرة طباعة فقط إذا تمت الطباعة فعلاً. يرجع العدد الجديد.
Future<int?> _printReportTracked(BuildContext context, Map<String, dynamic> r,
    {required bool thermal}) async {
  var printed = false;
  await runExport(context, () async {
    printed = thermal
        ? await printReturnThermal(await _withPrinter(r))
        : await printReturnReport(r);
  });
  return printed ? await _markPrinted(r['r_id']) : null;
}

/// رمز طابعة صغير عليه عدد مرات الطباعة، وطابعة مشطوبة بخط إذا لم يُطبع التقرير بعد (يظهر داخل التقرير فقط).
Widget _printBadge(dynamic prints) {
  if (prints == null) return const SizedBox.shrink();
  final n = toNum(prints).toInt();
  final c = n > 0 ? const Color(0xFF15803D) : const Color(0xFF9CA3AF);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
    decoration: BoxDecoration(
        color: c.withOpacity(0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.withOpacity(0.6), width: 0.8)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(n > 0 ? Icons.print : Icons.print_disabled, size: 14, color: c),
      if (n > 0) ...[
        const SizedBox(width: 3),
        Text('$n',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: c)),
      ],
    ]),
  );
}

/// المخزن لبنود فاتورة محفوظة: بمطابقة اسم الصنف مع أصناف الأمر (يُترك فارغاً عند الالتباس).
List<Map<String, dynamic>> _withLineWarehouse(
    List<Map<String, dynamic>> lines, List<Map<String, dynamic>> items) {
  final out = <Map<String, dynamic>>[];
  for (final l in lines) {
    if (l['l_wh'] != null) {
      out.add(l);
      continue;
    }
    final ws = <String>{
      for (final i in items)
        if ('${i['r_item']}' == '${l['l_item']}' && i['r_wh'] != null)
          '${i['r_wh']}'
    };
    out.add({...l, 'l_wh': ws.length == 1 ? ws.first : null});
  }
  return out;
}

const _statusLabels = <String, String>{
  'accepted': 'مقبول',
  'rejected': 'مرفوض',
  'held': 'بضاعة أمانة',
  'review': 'قيد الفحص',
};
const _statusColors = <String, Color>{
  'accepted': Color(0xFF15803D),
  'rejected': Color(0xFFB91C1C),
  'held': Color(0xFF9A7818),
  'review': Color(0xFF475569),
};
const _currencyLabels = <String, String>{
  'YER': 'ر.ي',
  'USD': 'دولار',
  'SAR': 'ر.س',
};

const _hintStyle = TextStyle(
    fontSize: 12, color: Color(0xFFB4BBC6), fontWeight: FontWeight.w400);

String _two(int n) => n.toString().padLeft(2, '0');
String _fmtDate(dynamic iso) {
  final d = DateTime.tryParse('$iso')?.toLocal();
  if (d == null) return '';
  return '${d.year}/${_two(d.month)}/${_two(d.day)}  ${_two(d.hour)}:${_two(d.minute)}';
}

String _qtyText(dynamic v) {
  final n = toNum(v);
  return n == n.truncate() ? '${n.toInt()}' : '$n';
}

String _fmtDay(DateTime d) => '${d.year}/${_two(d.month)}/${_two(d.day)}';
String _isoDay(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';
DateTime? _parseDay(dynamic v) {
  final t = DateTime.tryParse('$v');
  return t == null ? null : DateTime(t.year, t.month, t.day);
}

/// نافذة تاريخ الإبلاغ عبر الواتس اب: تعرض التاريخ ويمكن تعديله.
Future<DateTime?> _askWaDate(BuildContext context, DateTime initial) {
  var date = initial;
  return showDialog<DateTime>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: const Text('تم إبلاغ المورد بالعطل عبر الواتس اب'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('تاريخ الإدخال', style: TextStyle(fontSize: 12.5)),
            const SizedBox(height: 6),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final v = await pickDayQuick(
                  context: ctx,
                  initialDate: date,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100),
                );
                if (v != null) setS(() => date = v);
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                decoration: BoxDecoration(
                  border: Border.all(color: brandGold),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(children: [
                  const Icon(Icons.event, color: brandGoldDark),
                  const SizedBox(width: 10),
                  Text(_fmtDay(date),
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w800)),
                  const Spacer(),
                  const Text('تعديل',
                      style: TextStyle(fontSize: 12, color: brandGoldDark)),
                ]),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('تراجع')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, date),
              child: const Text('تأكيد')),
        ],
      ),
    ),
  );
}

Widget _statusChip(String? s) {
  if (s == null || s.isEmpty) return const SizedBox.shrink();
  final c = _statusColors[s] ?? const Color(0xFF475569);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
        color: c.withOpacity(0.12), borderRadius: BorderRadius.circular(10)),
    child: Text(_statusLabels[s] ?? s,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: c)),
  );
}

const _stageColors = <String, Color>{
  'a': Color(0xFF16A34A),
  'b': Color(0xFFEAB308),
  'c': Color(0xFFF87171),
};
const _stageShort = <String, String>{
  'a': 'A تقييم',
  'b': 'B فحص',
  'c': 'C اعتماد نهائي',
};
const _stageNames = <String, String>{
  'a': 'التقييم',
  'b': 'الفحص والتقييم',
  'c': 'الاعتماد النهائي',
};
Color _stageColor(String? s) => _stageColors[s] ?? brandGold;

Widget _stageChip(String? s) {
  final k = (s == null || s.isEmpty) ? 'a' : s;
  final c = _stageColor(k);
  final text = k == 'b' ? const Color(0xFF854D0E) : c;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
        color: c.withOpacity(0.16),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withOpacity(0.7), width: 0.8)),
    child: Text(k.toUpperCase(),
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: text)),
  );
}

/// دائرة يكتب بداخلها رمز المورد.
Widget _codeCircle(String code, String name, double size) {
  final t = code.trim().isNotEmpty
      ? code.trim()
      : (name.trim().isNotEmpty ? name.trim().substring(0, 1) : '?');
  return Container(
    width: size,
    height: size,
    padding: const EdgeInsets.all(4),
    decoration: const BoxDecoration(color: brandDark, shape: BoxShape.circle),
    alignment: Alignment.center,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(t,
          style: const TextStyle(
              color: brandGold, fontWeight: FontWeight.w900, fontSize: 14)),
    ),
  );
}

/// الصفحة الرئيسية لقسم مرتجعات الموردين: بيانات سريعة، مربعات، ثم آخر العمليات.
class ReturnsHome extends StatefulWidget {
  const ReturnsHome({super.key});
  @override
  State<ReturnsHome> createState() => _ReturnsHomeState();
}

class _ReturnsHomeState extends State<ReturnsHome> {
  List<Map<String, dynamic>> _stats = [];
  List<Map<String, dynamic>> _recent = [];
  Map<String, dynamic> _ov = {};
  String? _stage;
  String? _supId;
  bool _loading = true;
  Object? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _loadRecent() async {
    final res = await _sb.rpc('returns_reports_list', params: {
      'p_limit': 200,
      'p_stage': _stage,
      'p_supplier': _supId,
    });
    _recent = await _attachMeta(_rows(res));
  }

  Future<void> _load() async {
    try {
      _stats = await _scoped(
          _rows(await _sb.rpc('returns_supplier_stats')), 's_id');
      await _loadRecent();
      try {
        final o = _rows(await _sb.rpc('returns_overview'));
        _ov = o.isEmpty ? {} : o.first;
      } catch (_) {}
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _refilter() async {
    try {
      await _loadRecent();
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() {});
  }

  Future<void> _open(String title, Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => _SubPage(title: title, child: page)));
    if (mounted) _load();
  }

  Widget _tile(IconData icon, String title, String pageTitle, Widget Function() page) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _open(pageTitle, page()),
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                  color: brandDark, borderRadius: BorderRadius.circular(9)),
              child: Icon(icon, color: brandGold, size: 17),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w900, color: brandDark)),
            ),
          ],
        ),
      ),
    );
  }

  /// بطاقة داكنة بعدّادات المراحل؛ الضغط على أي عدّاد يفلتر القائمة.
  Widget _hero() {
    Widget cell(String? k, String label, Object? v) {
      final sel = _stage == k;
      final c = k == null ? brandGold : _stageColor(k);
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            setState(() => _stage = k);
            _refilter();
          },
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 3),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: sel ? const Color(0x22FFFFFF) : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: sel ? c : const Color(0x33FFFFFF)),
            ),
            child: Column(children: [
              Text('${v ?? 0}',
                  style: TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w900, color: c)),
              const SizedBox(height: 2),
              Text(label,
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: sel ? FontWeight.w900 : FontWeight.w600,
                      color: Colors.white70)),
            ]),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      decoration: BoxDecoration(
        color: brandDark,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(children: [
        Row(children: [
          cell(null, 'الكل', _ov['o_total']),
          cell('a', 'A تقييم', _ov['o_a']),
          cell('b', 'B فحص', _ov['o_b']),
          cell('c', 'C اعتماد', _ov['o_c']),
        ]),
      ]),
    );
  }

  /// شريط الموردين الأفقي (قابل للضغط للفلترة).
  Widget _suppliersStrip() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Text('الموردون',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900)),
          const Spacer(),
          if (_supId != null)
            InkWell(
              onTap: () {
                setState(() => _supId = null);
                _refilter();
              },
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text('عرض الكل',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: brandGoldDark)),
              ),
            ),
        ]),
        const SizedBox(height: 6),
        if (_stats.isEmpty)
          const Text('لا يوجد موردون بعد',
              style: TextStyle(color: Color(0xFF8A93A0)))
        else
          SizedBox(
            height: 92,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _stats.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final s = _stats[i];
                final id = '${s['s_id']}';
                final sel = _supId == id;
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    setState(() => _supId = sel ? null : id);
                    _refilter();
                  },
                  child: Container(
                    width: 84,
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    decoration: BoxDecoration(
                      color: sel ? const Color(0xFFFFF8E1) : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: sel ? brandGold : const Color(0xFFE5E7EB),
                          width: sel ? 1.6 : 1),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _codeCircle('${s['s_code'] ?? ''}', '${s['s_name']}', 34),
                        const SizedBox(height: 4),
                        Text('${s['s_name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w800)),
                        Text('${s['s_reports']} • ${_qtyText(s['s_qty'])}',
                            style: const TextStyle(
                                fontSize: 10.5, color: Color(0xFF8A93A0))),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _newReportButton() {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () async {
        await openNewReturnReport(context);
        if (mounted) _load();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13),
        decoration: BoxDecoration(
          color: brandGold,
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [
            BoxShadow(color: Color(0x40D4AF37), blurRadius: 14, offset: Offset(0, 5)),
          ],
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.add_circle, color: brandDark),
            SizedBox(width: 8),
            Text('إنشاء تقرير مرتجع جديد',
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w900, color: brandDark)),
          ],
        ),
      ),
    );
  }

  Widget _archiveAction() {
    final n = _ov['o_archive'] ?? 0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => const _SubPage(
                  title: 'الأرشيف',
                  child: _ReportsPage(initialArchive: true))));
          if (mounted) _load();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: const Color(0x22FFFFFF),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.inventory_2_outlined, size: 16, color: brandGold),
            const SizedBox(width: 4),
            Text('الأرشيف ($n)',
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white)),
          ]),
        ),
      ),
    );
  }

  String get _filterLabel {
    final parts = <String>[];
    if (_stage != null) parts.add(_stageNames[_stage] ?? _stage!.toUpperCase());
    if (_supId != null) {
      final s = _stats.where((e) => '${e['s_id']}' == _supId);
      if (s.isNotEmpty) parts.add('${s.first['s_name']}');
    }
    return parts.isEmpty ? 'آخر العمليات' : parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[
      _tile(Icons.search, 'التقارير والأرشيف', 'التقارير والأرشيف',
          () => const _ReportsPage()),
      if (can('returns_create'))
        _tile(Icons.local_shipping_outlined, 'الفرز والإرسال', 'الفرز والإرسال', () => const _DispatchPage()),
      if (can('returns_view') || can('returns_edit'))
        _tile(Icons.fact_check_outlined, 'المعالجة والاعتماد', 'المعالجة والاعتماد',
            () => const _ProcessPage()),
      if (can('returns_view') || can('returns_edit') || can('returns_transfer'))
        _tile(Icons.swap_horiz, 'النقل والتحويل', 'النقل والتحويل',
            () => const ReturnsXferPage()),
    ];
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: brandDark,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text('مرتجعات الموردين',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
        actions: [if (!_loading && _err == null) _archiveAction()],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (_loading)
              const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: CircularProgressIndicator()))
            else if (_err != null)
              Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(arabicError(_err!)))
            else ...[
              _hero(),
              const SizedBox(height: 12),
              _suppliersStrip(),
            ],
            if (can('returns_create')) ...[
              const SizedBox(height: 12),
              _newReportButton(),
            ],
            const SizedBox(height: 10),
            for (var i = 0; i < tiles.length; i += 2)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Expanded(child: tiles[i]),
                  if (i + 1 < tiles.length) ...[
                    const SizedBox(width: 8),
                    Expanded(child: tiles[i + 1]),
                  ],
                ]),
              ),
            const SizedBox(height: 6),
            Text(_filterLabel,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            if (!_loading && _recent.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(12), child: Text('لا توجد تقارير'))
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Column(children: [
                  for (final k in const ['a', 'b', 'c'])
                    if (_recent.any((r) => '${r['r_stage']}' == k)) ...[
                      Container(
                        width: double.infinity,
                        color: _stageColor(k).withOpacity(0.14),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 4),
                        child: Text(
                            '${k.toUpperCase()}  •  ${_stageNames[k]}  (${_recent.where((r) => '${r['r_stage']}' == k).length})',
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                                color: k == 'b'
                                    ? const Color(0xFF854D0E)
                                    : _stageColor(k))),
                      ),
                      for (final r in _recent.where((r) => '${r['r_stage']}' == k))
                        _compactReport(
                            r, () => _openDetailSheet(context, r, _load)),
                    ],
                ]),
              ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }
}

/// غلاف صفحة فرعية بشريط علوي موحّد.
class _SubPage extends StatelessWidget {
  final String title;
  final Widget child;
  const _SubPage({required this.title, required this.child});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: brandDark,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(title,
            style: const TextStyle(
                fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
      ),
      body: child,
    );
  }
}

/// فتح تفاصيل تقرير في ورقة سفلية (مشتركة بين التقارير والأرشيف والبحث).
void _openDetailSheet(
    BuildContext context, Map<String, dynamic> r, Future<void> Function() reload) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => _ReportDetail(
      report: r,
      onEdit: () async {
        Navigator.pop(ctx);
        final saved = await Navigator.of(context).push<bool>(
            MaterialPageRoute(builder: (_) => ReportFormPage(initial: r)));
        if (saved == true) await reload();
      },
      onChanged: () {
        Navigator.pop(ctx);
        reload();
      },
      onPrinted: () => reload(),
    ),
  );
}

/// سطر مختصر لتقرير (للأرشيف ونتائج البحث).
Widget _compactReport(Map<String, dynamic> r, VoidCallback onTap) {
  final hasCust = '${r['r_customer'] ?? ''}'.isNotEmpty;
  return InkWell(
    onTap: onTap,
    child: Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFEEF0F2))),
      ),
      child: IntrinsicHeight(
       child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
         Container(
           width: 5,
           color: _stageColor('${r['r_stage']}')),
         Expanded(
          child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
                color: brandGoldLight, borderRadius: BorderRadius.circular(8)),
            child: Text('${r['r_no']}',
                style: const TextStyle(
                    fontSize: 11, fontWeight: FontWeight.w800, color: brandGoldDark)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${r['r_item']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                    '${r['r_supplier']}  •  الكمية ${_qtyText(r['r_qty'])}'
                    '${hasCust ? '  •  ${r['r_customer']}${'${r['r_status'] ?? ''}'.isNotEmpty ? ' (${_statusLabels['${r['r_status']}'] ?? ''})' : ''}' : ''}'
                    '${r['r_deleted'] == true ? '  •  محذوف' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11.5, color: Color(0xFF8A93A0))),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                _stageChip('${r['r_stage']}'),
              ]),
              const SizedBox(height: 2),
              Text(_fmtDate(r['r_at']).split('  ').first,
                  style: const TextStyle(fontSize: 10.5, color: Color(0xFF9CA3AF))),
            ],
          ),
        ],
      ),
    ))])),
    ),
  );
}

// ============================================================ التقارير والأرشيف + فواتير المرتجعات
class _ReportsPage extends StatelessWidget {
  final bool focusSearch;
  final bool initialArchive;
  const _ReportsPage({this.focusSearch = false, this.initialArchive = false});

  @override
  Widget build(BuildContext context) {
    if (initialArchive) {
      return _ReportsSearchTab(focusSearch: focusSearch, initialArchive: true);
    }
    return BrandSegmentedTabs(
      initialIndex: 0,
      labels: const ['التقارير', 'فواتير المرتجعات'],
      icons: const [Icons.manage_search_outlined, Icons.receipt_long_outlined],
      views: [
        _ReportsSearchTab(focusSearch: focusSearch),
        const _ReturnInvoicesTab(),
      ],
    );
  }
}

class _ReportsSearchTab extends StatefulWidget {
  final bool focusSearch;
  final bool initialArchive;
  const _ReportsSearchTab({this.focusSearch = false, this.initialArchive = false});
  @override
  State<_ReportsSearchTab> createState() => _ReportsSearchTabState();
}

class _ReportsSearchTabState extends State<_ReportsSearchTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  final _q = TextEditingController();
  final _scroll = ScrollController();
  Timer? _t;
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _catalog = [];
  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _customers = [];
  Map<String, dynamic>? _sup;
  Map<String, dynamic>? _cus;
  String? _stage;
  String? _status;
  bool _unprinted = false;
  int _rawOff = 0;
  bool _rawEnd = false;
  bool _archive = false;
  bool _loading = true;
  bool _more = true;
  bool _busyMore = false;
  Object? _err;
  static const _page = 40;

  @override
  void initState() {
    super.initState();
    _archive = widget.initialArchive;
    _loadLists();
    _load(reset: true);
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) {
        _loadMore();
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _q.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadLists() async {
    try {
      _suppliers = await _scoped(
          _rows(await _sb.rpc('returns_party_list',
              params: {'p_kind': 'supplier', 'p_all': true})),
          'x_id');
      _customers = _rows(await _sb.rpc('returns_party_list',
          params: {'p_kind': 'customer', 'p_all': true}));
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> _fetchRaw(int offset, int limit) async {
    final q = _q.text.trim();
    return await _metaRows(_sb.rpc('returns_reports_list', params: {
      'p_q': q.isEmpty ? null : q,
      'p_limit': limit,
      'p_offset': offset,
      'p_supplier': _sup?['x_id'],
      'p_customer': _cus?['x_id'],
      'p_status': _status,
      'p_stage': _archive ? null : _stage,
      'p_deleted': _archive,
    }));
  }

  /// يجلب الصفحة التالية. في وضع «غير مطبوعة» تتم الفلترة على الجهاز، لذا نتابع الجلب حتى تمتلئ الصفحة.
  Future<List<Map<String, dynamic>>> _fetch({required bool reset}) async {
    if (reset) {
      _rawOff = 0;
      _rawEnd = false;
    }
    if (!_unprinted) {
      final rows = await _fetchRaw(_rawOff, _page);
      _rawOff += rows.length;
      _rawEnd = rows.length < _page;
      return rows;
    }
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < 15 && out.length < _page && !_rawEnd; i++) {
      final rows = await _fetchRaw(_rawOff, 100);
      _rawOff += rows.length;
      _rawEnd = rows.length < 100;
      out.addAll(rows.where((r) => _printsOf(r) == 0));
    }
    return out;
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) setState(() => _loading = true);
    try {
      final rows = await _fetch(reset: true);
      _items = rows;
      _more = !_rawEnd;
      final q = _q.text.trim();
      if (q.isNotEmpty) {
        try {
          _catalog = _rows(
              await _sb.rpc('items_search_ex', params: {'p_q': q, 'p_limit': 8}));
        } catch (_) {
          _catalog = [];
        }
      } else {
        _catalog = [];
      }
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadMore() async {
    if (_busyMore || !_more || _loading) return;
    _busyMore = true;
    try {
      final rows = await _fetch(reset: false);
      _items = [..._items, ...rows];
      _more = !_rawEnd;
    } catch (_) {}
    _busyMore = false;
    if (mounted) setState(() {});
  }

  Future<void> _pick(String title, List<Map<String, dynamic>> rows,
      void Function(Map<String, dynamic>) set) async {
    final v = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => _PickerSheet(title: title, rows: rows),
    );
    if (v != null) {
      set(v);
      _load(reset: true);
    }
  }

  Future<void> _openForm() async {
    final saved = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => const ReportFormPage()));
    if (saved == true) _load();
  }

  Widget _stageFilter(String key) {
    final c = _stageColors[key]!;
    final sel = !_archive && _stage == key;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
      child: ChoiceChip(
        label: Text(_stageShort[key]!, style: const TextStyle(fontSize: 12)),
        selected: sel,
        selectedColor: c.withOpacity(0.28),
        avatar: CircleAvatar(radius: 5, backgroundColor: c),
        onSelected: (v) {
          setState(() {
            _archive = false;
            _stage = v ? key : null;
          });
          _load(reset: true);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final canEdit = can('returns_create');
    final q = _q.text.trim();
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: canEdit
          ? liftFab(FloatingActionButton.extended(
              backgroundColor: brandDark,
              foregroundColor: brandGold,
              onPressed: _openForm,
              icon: const Icon(Icons.add),
              label: const Text('تقرير جديد',
                  style: TextStyle(fontWeight: FontWeight.w800)),
            ))
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: TextField(
              controller: _q,
              autofocus: widget.focusSearch,
              onChanged: (_) {
                _t?.cancel();
                _t = Timer(const Duration(milliseconds: 350), () => _load(reset: true));
                setState(() {});
              },
              decoration: InputDecoration(
                hintText: 'بحث: صنف، باركود، مورد، عميل، عطل، رقم التقرير...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _q.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _q.clear();
                          _load(reset: true);
                        }),
                filled: true,
                fillColor: Colors.white,
                isDense: true,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none),
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                _stageFilter('a'),
                _stageFilter('b'),
                _stageFilter('c'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                  child: ChoiceChip(
                    label: const Text('غير مطبوعة', style: TextStyle(fontSize: 12)),
                    avatar: const Icon(Icons.print_disabled_outlined, size: 16),
                    selected: _unprinted,
                    onSelected: (v) {
                      setState(() => _unprinted = v);
                      _load(reset: true);
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                  child: ChoiceChip(
                    label: const Text('الأرشيف', style: TextStyle(fontSize: 12)),
                    avatar: const Icon(Icons.archive_outlined, size: 16),
                    selected: _archive,
                    onSelected: (v) {
                      setState(() {
                        _archive = v;
                        if (v) _stage = null;
                      });
                      _load(reset: true);
                    },
                  ),
                ),
                for (final e in _statusLabels.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                    child: ChoiceChip(
                      label: Text(e.value, style: const TextStyle(fontSize: 12)),
                      selected: _status == e.key,
                      selectedColor:
                          (_statusColors[e.key] ?? brandDark).withOpacity(0.22),
                      onSelected: (v) {
                        setState(() => _status = v ? e.key : null);
                        _load(reset: true);
                      },
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                  child: InputChip(
                    avatar: const Icon(Icons.local_shipping_outlined, size: 16),
                    label: Text(_sup == null ? 'المورد' : '${_sup!['x_name']}',
                        style: const TextStyle(fontSize: 12)),
                    selected: _sup != null,
                    onPressed: () => _pick(
                        'اختر المورد', _suppliers, (v) => setState(() => _sup = v)),
                    onDeleted: _sup == null
                        ? null
                        : () {
                            setState(() => _sup = null);
                            _load(reset: true);
                          },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                  child: InputChip(
                    avatar: const Icon(Icons.person_outline, size: 16),
                    label: Text(_cus == null ? 'العميل' : '${_cus!['x_name']}',
                        style: const TextStyle(fontSize: 12)),
                    selected: _cus != null,
                    onPressed: () => _pick(
                        'اختر العميل', _customers, (v) => setState(() => _cus = v)),
                    onDeleted: _cus == null
                        ? null
                        : () {
                            setState(() => _cus = null);
                            _load(reset: true);
                          },
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _err != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(arabicError(_err!), textAlign: TextAlign.center),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () => _load(),
                        child: ListView(
                          controller: _scroll,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.only(bottom: 90),
                          children: [
                            if (_items.isEmpty && _catalog.isEmpty)
                              const Padding(
                                  padding: EdgeInsets.only(top: 90),
                                  child: Center(child: Text('لا توجد تقارير مطابقة'))),
                            for (final r in _items)
                              _compactReport(
                                  r, () => _openDetailSheet(context, r, () => _load())),
                            if (_more)
                              const Padding(
                                padding: EdgeInsets.all(12),
                                child: Center(
                                    child: SizedBox(
                                        width: 22,
                                        height: 22,
                                        child: CircularProgressIndicator(strokeWidth: 2))),
                              ),
                            if (q.isNotEmpty && _catalog.isNotEmpty) ...[
                              Container(
                                width: double.infinity,
                                color: const Color(0xFFF1F2F4),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 6),
                                child: Text('أصناف مطابقة (${_catalog.length})',
                                    style: const TextStyle(
                                        fontSize: 12.5, fontWeight: FontWeight.w800)),
                              ),
                              for (final it in _catalog) _itemRow(context, it),
                            ],
                          ],
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

const _arMonthNames = <String>[
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

/// تبويب «فواتير المرتجعات»: يعرض فواتير مردود المشتريات مقسَّمة حسب الأشهر مع فلاتر التاريخ والمورد والحالة والعملة والترتيب.
class _ReturnInvoicesTab extends StatefulWidget {
  const _ReturnInvoicesTab();
  @override
  State<_ReturnInvoicesTab> createState() => _ReturnInvoicesTabState();
}

class _ReturnInvoicesTabState extends State<_ReturnInvoicesTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final _q = TextEditingController();
  List<Map<String, dynamic>> _all = [];
  List<Map<String, dynamic>> _suppliers = [];
  Map<String, dynamic>? _sup;
  DateTime? _fromDate;
  DateTime? _toDate;
  bool? _bookedFilter; // null = الكل، true = مقيَّدة، false = غير مقيَّدة
  String? _currency; // null = الكل
  bool _newestFirst = true;
  bool _loading = true;
  Object? _err;

  @override
  void initState() {
    super.initState();
    appRefresh.addListener(_onAppRefresh);
    _load();
  }

  @override
  void dispose() {
    appRefresh.removeListener(_onAppRefresh);
    _q.dispose();
    super.dispose();
  }

  void _onAppRefresh() {
    if (mounted) _load(silent: true);
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final scope = await _loadSupScope();
      final sups = await _scoped(
          _rows(await _sb.rpc('returns_party_list',
              params: {'p_kind': 'supplier', 'p_all': true})),
          'x_id');
      final allowedNames = {
        for (final s in sups) '${s['x_name'] ?? ''}'.trim()
      };

      final orders = _rows(await _sb
          .rpc('returns_orders_list', params: {'p_limit': 1000}));

      bool orderAllowed(Map<String, dynamic> d) {
        if (scope == null) return true;
        if (d['d_supplier_id'] != null) {
          return scope.contains('${d['d_supplier_id']}');
        }
        return allowedNames.contains('${d['d_supplier'] ?? ''}'.trim());
      }

      final processed = [
        for (final d in orders)
          if (orderAllowed(d) &&
              ('${d['d_state']}' != 'pending' || _numOf(d['d_done']) > 0))
            d
      ];

      final byId = <String, Map<String, dynamic>>{};
      for (var i = 0; i < processed.length; i += 10) {
        final chunk = processed.sublist(
            i, i + 10 > processed.length ? processed.length : i + 10);
        final results = await Future.wait([
          for (final d in chunk)
            _sb
                .rpc('returns_process_list', params: {'p_dispatch': d['d_id']})
                .then<List<Map<String, dynamic>>>((r) => _rows(r))
                .catchError((_) => <Map<String, dynamic>>[]),
        ]);
        for (var j = 0; j < chunk.length; j++) {
          final d = chunk[j];
          for (final p in results[j]) {
            final id = '${p['p_id'] ?? ''}';
            if (id.isEmpty) continue;
            byId[id] = {
              ...p,
              'p_supplier': p['p_supplier'] ?? d['d_supplier'],
              'p_supplier_code': p['p_supplier_code'] ?? d['d_supplier_code'],
              'p_supplier_id': p['p_supplier_id'] ?? d['d_supplier_id'],
              'p_dispatch_no': p['p_dispatch_no'] ?? d['d_no'],
              'p_currency': p['p_currency'] ?? d['d_currency'] ?? 'YER',
            };
          }
        }
      }

      // دمج أي فواتير غير مقيَّدة لضمان عدم سقوط أي فاتورة
      try {
        final unbooked = _rows(await _sb.rpc('returns_unbooked_list'));
        for (final p in unbooked) {
          final id = '${p['p_id'] ?? ''}';
          if (id.isEmpty || byId.containsKey(id)) continue;
          if (scope != null) {
            final sid = p['p_supplier_id'];
            final ok = sid != null
                ? scope.contains('$sid')
                : allowedNames.contains('${p['p_supplier'] ?? ''}'.trim());
            if (!ok) continue;
          }
          byId[id] = {
            ...p,
            'p_currency': p['p_currency'] ?? 'YER',
          };
        }
      } catch (_) {}

      _suppliers = sups;
      _all = byId.values.toList();
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  DateTime? _invDate(Map<String, dynamic> p) =>
      DateTime.tryParse('${p['p_at'] ?? ''}')?.toLocal();

  Future<void> _pickSupplier() async {
    final v = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => _PickerSheet(title: 'اختر المورد', rows: _suppliers),
    );
    if (v != null && mounted) {
      setState(() => _sup = v);
    }
  }

  Future<void> _pickDateFilter() async {
    var from = _fromDate;
    var to = _toDate;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          Widget preset(String label, DateTime? a, DateTime? b) {
            final active = (from == a) && (to == b);
            return ChoiceChip(
              label: Text(label, style: const TextStyle(fontSize: 12)),
              selected: active,
              onSelected: (_) => setS(() {
                from = a;
                to = b;
              }),
            );
          }

          final lastMonthStart =
              DateTime(now.year, now.month - 1, 1);
          final lastMonthEnd = DateTime(now.year, now.month, 0);
          final threeMonthsAgo = DateTime(now.year, now.month - 2, 1);

          return Directionality(
            textDirection: TextDirection.rtl,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      const Expanded(
                        child: Text('فلترة فواتير المرتجعات حسب التاريخ',
                            style: TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w900)),
                      ),
                      if (from != null || to != null)
                        TextButton(
                          onPressed: () => setS(() {
                            from = null;
                            to = null;
                          }),
                          child: const Text('مسح التاريخ'),
                        ),
                    ]),
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      preset('كل التواريخ', null, null),
                      preset('هذا الشهر',
                          DateTime(now.year, now.month, 1), today),
                      preset('الشهر الماضي', lastMonthStart, lastMonthEnd),
                      preset('آخر 3 أشهر', threeMonthsAgo, today),
                      preset('هذه السنة', DateTime(now.year, 1, 1), today),
                    ]),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final d = await showDatePicker(
                              context: ctx,
                              initialDate: from ?? today,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(now.year + 1, 12, 31),
                              helpText: 'من تاريخ',
                            );
                            if (d != null) {
                              setS(() {
                                from = d;
                                if (to != null && to!.isBefore(d)) to = d;
                              });
                            }
                          },
                          icon: const Icon(Icons.event, size: 17),
                          label: Text(
                            from == null ? 'من تاريخ' : 'من ${_fmtDay(from!)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final d = await showDatePicker(
                              context: ctx,
                              initialDate: to ?? from ?? today,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(now.year + 1, 12, 31),
                              helpText: 'إلى تاريخ',
                            );
                            if (d != null) {
                              setS(() {
                                to = d;
                                if (from != null && from!.isAfter(d)) from = d;
                              });
                            }
                          },
                          icon: const Icon(Icons.event_available, size: 17),
                          label: Text(
                            to == null ? 'إلى تاريخ' : 'إلى ${_fmtDay(to!)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showDateRangePicker(
                          context: ctx,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(now.year + 1, 12, 31),
                          initialDateRange: (from != null && to != null)
                              ? DateTimeRange(start: from!, end: to!)
                              : null,
                          helpText: 'اختر الفترة من التقويم',
                          saveText: 'تطبيق',
                        );
                        if (picked != null) {
                          setS(() {
                            from = picked.start;
                            to = picked.end;
                          });
                        }
                      },
                      icon: const Icon(Icons.date_range, size: 18),
                      label: const Text('تحديد فترة من التقويم'),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: brandDark,
                        foregroundColor: brandGold,
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        if (mounted) {
                          setState(() {
                            _fromDate = from;
                            _toDate = to;
                          });
                        }
                      },
                      child: const Text('تطبيق الفلتر',
                          style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  String _dateChipLabel() {
    if (_fromDate == null && _toDate == null) return 'من تاريخ';
    if (_fromDate != null && _toDate != null) {
      return '${_fmtDay(_fromDate!)} - ${_fmtDay(_toDate!)}';
    }
    if (_fromDate != null) return 'من ${_fmtDay(_fromDate!)}';
    return 'حتى ${_fmtDay(_toDate!)}';
  }

  String _totalsText(List<Map<String, dynamic>> list) {
    final byCur = <String, double>{};
    for (final p in list) {
      final cur = '${p['p_currency'] ?? 'YER'}';
      byCur[cur] = (byCur[cur] ?? 0) + toNum(p['p_total']).toDouble();
    }
    final parts = <String>[];
    for (final e in byCur.entries) {
      if (e.value == 0 && byCur.length > 1) continue;
      final label = _currencyLabels[e.key] ?? e.key;
      parts.add('${formatAmount(e.value)} $label');
    }
    return parts.join(' • ');
  }

  String _monthHeaderTitle(String key) {
    if (key == 'none') return 'بدون تاريخ';
    final parts = key.split('-');
    if (parts.length != 2) return key;
    final y = parts[0];
    final m = int.tryParse(parts[1]) ?? 1;
    final name = (m >= 1 && m <= 12) ? _arMonthNames[m - 1] : parts[1];
    return '$name $y';
  }

  bool get _hasActiveFilters =>
      _q.text.trim().isNotEmpty ||
      _sup != null ||
      _fromDate != null ||
      _toDate != null ||
      _bookedFilter != null ||
      _currency != null;

  void _clearFilters() {
    _q.clear();
    setState(() {
      _sup = null;
      _fromDate = null;
      _toDate = null;
      _bookedFilter = null;
      _currency = null;
    });
  }

  List<Map<String, dynamic>> _filteredSorted() {
    final words = _q.text
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();

    final list = <Map<String, dynamic>>[];
    for (final p in _all) {
      if (_sup != null) {
        final sid = _sup!['x_id'];
        final psid = p['p_supplier_id'];
        final match = (sid != null && psid != null && '$psid' == '$sid') ||
            '${p['p_supplier'] ?? ''}'.trim() ==
                '${_sup!['x_name'] ?? ''}'.trim();
        if (!match) continue;
      }

      if (_fromDate != null || _toDate != null) {
        final d = _invDate(p);
        if (d == null) continue;
        final day = DateTime(d.year, d.month, d.day);
        if (_fromDate != null && day.isBefore(_fromDate!)) continue;
        if (_toDate != null && day.isAfter(_toDate!)) continue;
      }

      if (_bookedFilter != null) {
        final isBooked = p['p_booked'] == true;
        if (isBooked != _bookedFilter) continue;
      }

      if (_currency != null && '${p['p_currency'] ?? 'YER'}' != _currency) {
        continue;
      }

      if (words.isNotEmpty) {
        final hay =
            '${p['p_no'] ?? ''} ${p['p_dispatch_no'] ?? ''} ${p['p_supplier'] ?? ''} ${p['p_supplier_code'] ?? ''} ${p['p_ref'] ?? ''} ${p['p_note'] ?? ''} ${p['p_by'] ?? ''}'
                .toLowerCase();
        if (!words.every((w) => hay.contains(w))) continue;
      }

      list.add(p);
    }

    list.sort((a, b) {
      final da = _invDate(a);
      final db = _invDate(b);
      int cmp;
      if (da == null && db == null) {
        cmp = 0;
      } else if (da == null) {
        cmp = 1;
      } else if (db == null) {
        cmp = -1;
      } else {
        cmp = _newestFirst ? db.compareTo(da) : da.compareTo(db);
      }
      if (cmp != 0) return cmp;
      final na = toNum(a['p_no']);
      final nb = toNum(b['p_no']);
      return _newestFirst ? nb.compareTo(na) : na.compareTo(nb);
    });

    return list;
  }

  Widget _invoiceRow(Map<String, dynamic> p) {
    final booked = p['p_booked'] == true;
    final cur = '${p['p_currency'] ?? 'YER'}';
    final curLabel = _currencyLabels[cur] ?? cur;
    final stColor = booked ? const Color(0xFF15803D) : const Color(0xFFD97706);
    final linesCount = p['p_lines'];
    final meta = <String>[
      if (_fmtDate(p['p_at']).isNotEmpty) _fmtDate(p['p_at']),
      if ('${p['p_dispatch_no'] ?? ''}'.isNotEmpty) 'أمر ${p['p_dispatch_no']}',
      if (linesCount != null) '$linesCount بند',
    ];
    final extra = <String>[
      if ('${p['p_ref'] ?? ''}'.trim().isNotEmpty) 'مرجع: ${p['p_ref']}',
      if ('${p['p_by'] ?? ''}'.trim().isNotEmpty) 'أعدّه: ${p['p_by']}',
    ];

    return InkWell(
      onTap: () async {
        final changed = await showReturnInvoiceSheet(context, p,
            allowBook: !booked);
        if (changed == true && mounted) {
          await _load(silent: true);
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(bottom: BorderSide(color: Color(0xFFEEF0F2))),
        ),
        child: Row(
          children: [
            _codeCircle('${p['p_supplier_code'] ?? ''}',
                '${p['p_supplier'] ?? ''}', 40),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: brandDark,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text('#${p['p_no']}',
                          style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: brandGold)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text('${p['p_supplier'] ?? ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: brandDark)),
                    ),
                  ]),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(meta.join('  •  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11.5, color: Color(0xFF6B7280))),
                  ],
                  if (extra.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(extra.join('  •  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11, color: Color(0xFF9CA3AF))),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${formatAmount(toNum(p['p_total']))} $curLabel',
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        color: brandDark)),
                const SizedBox(height: 4),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: stColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: stColor.withOpacity(0.35), width: 0.8),
                  ),
                  child: Text(booked ? 'مقيَّدة' : 'غير مقيَّدة',
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: stColor)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final currencies = {
      for (final p in _all) '${p['p_currency'] ?? 'YER'}'
    }.toList()
      ..sort();
    final shown = _filteredSorted();

    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final p in shown) {
      final d = _invDate(p);
      final key = d == null ? 'none' : '${d.year}-${_two(d.month)}';
      (grouped[key] ??= []).add(p);
    }

    final summaryTotals = _totalsText(shown);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: TextField(
            controller: _q,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'بحث: رقم الفاتورة، أمر الصرف، المورد، المرجع...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _q.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _q.clear();
                        setState(() {});
                      }),
              filled: true,
              fillColor: Colors.white,
              isDense: true,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none),
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                child: InputChip(
                  avatar: const Icon(Icons.date_range_outlined, size: 16),
                  label: Text(_dateChipLabel(),
                      style: const TextStyle(fontSize: 12)),
                  selected: _fromDate != null || _toDate != null,
                  onPressed: _pickDateFilter,
                  onDeleted: (_fromDate == null && _toDate == null)
                      ? null
                      : () => setState(() {
                            _fromDate = null;
                            _toDate = null;
                          }),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                child: InputChip(
                  avatar: const Icon(Icons.local_shipping_outlined, size: 16),
                  label: Text(_sup == null ? 'المورد' : '${_sup!['x_name']}',
                      style: const TextStyle(fontSize: 12)),
                  selected: _sup != null,
                  onPressed: _pickSupplier,
                  onDeleted: _sup == null
                      ? null
                      : () => setState(() => _sup = null),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                child: ChoiceChip(
                  label: const Text('مقيَّدة', style: TextStyle(fontSize: 12)),
                  selected: _bookedFilter == true,
                  selectedColor: const Color(0xFF15803D).withOpacity(0.18),
                  onSelected: (v) =>
                      setState(() => _bookedFilter = v ? true : null),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                child: ChoiceChip(
                  label:
                      const Text('غير مقيَّدة', style: TextStyle(fontSize: 12)),
                  selected: _bookedFilter == false,
                  selectedColor: const Color(0xFFD97706).withOpacity(0.18),
                  onSelected: (v) =>
                      setState(() => _bookedFilter = v ? false : null),
                ),
              ),
              if (currencies.length > 1)
                for (final c in currencies)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                    child: ChoiceChip(
                      label: Text(_currencyLabels[c] ?? c,
                          style: const TextStyle(fontSize: 12)),
                      selected: _currency == c,
                      onSelected: (v) =>
                          setState(() => _currency = v ? c : null),
                    ),
                  ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                child: ActionChip(
                  avatar: Icon(
                      _newestFirst
                          ? Icons.arrow_downward
                          : Icons.arrow_upward,
                      size: 15),
                  label: Text(_newestFirst ? 'الأحدث أولاً' : 'الأقدم أولاً',
                      style: const TextStyle(fontSize: 12)),
                  onPressed: () =>
                      setState(() => _newestFirst = !_newestFirst),
                ),
              ),
            ],
          ),
        ),
        if (!_loading && _err == null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAFC),
              border: Border(
                top: BorderSide(color: Color(0xFFE5E7EB)),
                bottom: BorderSide(color: Color(0xFFE5E7EB)),
              ),
            ),
            child: Row(
              children: [
                Text('${shown.length} فاتورة',
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: brandDark)),
                if (summaryTotals.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('الإجمالي: $summaryTotals',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF4B5563))),
                  ),
                ] else
                  const Spacer(),
                if (_hasActiveFilters)
                  InkWell(
                    onTap: _clearFilters,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: Text('مسح الفلاتر',
                          style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFB91C1C))),
                    ),
                  ),
              ],
            ),
          )
        else
          const Divider(height: 1),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _err != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(arabicError(_err!),
                            textAlign: TextAlign.center),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: () => _load(),
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.only(bottom: 30),
                        children: [
                          if (shown.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(top: 80),
                              child: Center(
                                child: Text('لا توجد فواتير مرتجعات مطابقة',
                                    style: TextStyle(color: Color(0xFF6B7280))),
                              ),
                            ),
                          for (final entry in grouped.entries) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 8),
                              decoration: const BoxDecoration(
                                color: Color(0xFFF1F2F5),
                                border: Border(
                                    bottom:
                                        BorderSide(color: Color(0xFFE5E7EB))),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.calendar_month_outlined,
                                      size: 16, color: brandGoldDark),
                                  const SizedBox(width: 6),
                                  Text(_monthHeaderTitle(entry.key),
                                      style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w900,
                                          color: brandDark)),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: brandDark.withOpacity(0.08),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text('${entry.value.length}',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w900,
                                            color: brandDark)),
                                  ),
                                  const Spacer(),
                                  Text(_totalsText(entry.value),
                                      style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF374151))),
                                ],
                              ),
                            ),
                            for (final p in entry.value) _invoiceRow(p),
                          ],
                        ],
                      ),
                    ),
        ),
      ],
    );
  }
}

// ============================================================ الفرز والإرسال
double _numOf(Object? v) => double.tryParse('$v') ?? 0;

Future<void> _dispatchActions(BuildContext context, String title,
    Map<String, dynamic> d, List<Map<String, dynamic>> rows,
    {bool afterSave = false}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(afterSave
              ? 'هل تريد طباعة تقرير طلب مردود مشتريات الآن؟'
              : 'اختر نوع الطباعة لتقرير طلب مردود مشتريات.'),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: brandDark, foregroundColor: brandGold),
              onPressed: () async {
                Navigator.pop(ctx);
                await runExport(context, () async =>
                    printDispatchThermal(await _withPrinter(d), rows));
              },
              icon: const Icon(Icons.receipt_long),
              label: const Text('حراري'),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                await runExport(context, () => printDispatchReport(d, rows));
              },
              icon: const Icon(Icons.print),
              label: const Text('النموذج الكبير A4'),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                await runExport(context, () => shareDispatchReport(d, rows));
              },
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('PDF'),
            ),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(afterSave ? 'لا، ليس الآن' : 'إغلاق')),
        ],
      ),
    ),
  );
}

/// تحميل أصناف أمر صرف ثم فتح خيارات الطباعة (من رمز الطابعة في قائمة الأوامر)
Future<void> _printOrder(BuildContext context, Map<String, dynamic> d) async {
  try {
    final rows = await _metaRows(_sb.rpc('returns_reports_list',
        params: {'p_dispatch': d['d_id'], 'p_limit': 500}));
    if (!context.mounted) return;
    if (rows.isEmpty) {
      toastOf(context, 'لا توجد أصناف في هذا الأمر', error: true);
      return;
    }
    await _dispatchActions(context, 'أمر صرف ${d['d_no']}', d, rows);
  } catch (e) {
    if (context.mounted) toastOf(context, arabicError(e), error: true);
  }
}

class _DispatchPage extends StatefulWidget {
  const _DispatchPage();
  @override
  State<_DispatchPage> createState() => _DispatchPageState();
}

class _DispatchPageState extends State<_DispatchPage> {
  List<Map<String, dynamic>> _groups = [];
  int _pendingOrders = 0;
  bool _loading = true;
  Object? _err;
  String _q = '';

  List<Map<String, dynamic>> get _shownGroups {
    final words = _q
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return _groups;
    return [
      for (final g in _groups)
        if (words.every((w) =>
            '${g['name']} ${g['code']}'.toLowerCase().contains(w) ||
            (g['rows'] as List<Map<String, dynamic>>).any((r) =>
                '${r['r_item']} ${r['r_item_no']} ${r['r_defect']} ${r['r_customer'] ?? ''} ${r['r_no']}'
                    .toLowerCase()
                    .contains(w))))
          g
    ];
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      try {
        _pendingOrders = _rows(await _sb
                .rpc('returns_orders_list', params: {'p_state': 'pending', 'p_limit': 300}))
            .where((d) => '${d['d_state']}' == 'pending')
            .length;
      } catch (_) {}
      final rows = await _metaRows(_sb.rpc('returns_reports_list',
          params: {'p_stage': 'a', 'p_pending': true, 'p_limit': 500}));
      final m = <String, Map<String, dynamic>>{};
      for (final r in rows) {
        final k = '${r['r_supplier_id']}';
        final g = m.putIfAbsent(
            k,
            () => {
                  'id': r['r_supplier_id'],
                  'name': r['r_supplier'],
                  'code': r['r_supplier_code'],
                  'rows': <Map<String, dynamic>>[],
                  'qty': 0.0,
                });
        (g['rows'] as List<Map<String, dynamic>>).add(r);
        g['qty'] = (g['qty'] as double) + _numOf(r['r_qty']);
      }
      _groups = m.values.toList()
        ..sort((a, b) => (b['rows'] as List).length
            .compareTo((a['rows'] as List).length));
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  /// كل تقارير المرحلة A بانتظار الإرسال (لكل الموردين) للطباعة أو PDF
  List<Map<String, dynamic>> get _allRows => [
        for (final g in _groups) ...(g['rows'] as List<Map<String, dynamic>>)
      ];
  Map<String, dynamic> get _allHeader => {
        'draft': true,
        'multi': true,
        'd_supplier': 'جميع الموردين',
        'd_supplier_code': '',
      };

  Future<void> _openSupplier(Map<String, dynamic> g) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => _DispatchSupplierPage(group: g)));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_err != null) return Center(child: Text(arabicError(_err!)));
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(children: [
            const Expanded(
              child: Text('تقارير المرحلة A بانتظار الإرسال',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
            ),
            IconButton(
              tooltip: 'PDF',
              visualDensity: VisualDensity.compact,
              onPressed: _groups.isEmpty
                  ? null
                  : () => runExport(
                      context, () => shareDispatchReport(_allHeader, _allRows)),
              icon: const Icon(Icons.picture_as_pdf_outlined),
            ),
            IconButton(
              tooltip: 'طباعة',
              visualDensity: VisualDensity.compact,
              onPressed: _groups.isEmpty
                  ? null
                  : () => _dispatchActions(
                      context, 'طباعة تقارير المرحلة A', _allHeader, _allRows),
              icon: const Icon(Icons.print_outlined),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDBEAFE),
                foregroundColor: const Color(0xFF1D4ED8),
                visualDensity: VisualDensity.compact,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const _SubPage(
                      title: 'أوامر الصرف تحت الانتظار',
                      child: _DispatchHistoryPage()))),
              icon: const Icon(Icons.local_shipping_outlined, size: 18),
              label: Text(
                  'أوامر الصرف تحت الانتظار${_pendingOrders > 0 ? ' ($_pendingOrders)' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
            ),
          ]),
          const SizedBox(height: 6),
          TextField(
            onChanged: (v) => setState(() => _q = v.trim()),
            decoration: InputDecoration(
              hintText: 'بحث: مورد أو صنف أو رقم أو عطل أو عميل',
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE5E7EB))),
            ),
          ),
          const SizedBox(height: 8),
          if (_shownGroups.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 80),
              child: Center(child: Text('لا توجد تقارير بانتظار الإرسال')),
            ),
          for (final g in _shownGroups)
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _openSupplier(g),
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Row(children: [
                  Container(
                      width: 5,
                      height: 40,
                      decoration: BoxDecoration(
                          color: _stageColors['a'],
                          borderRadius: BorderRadius.circular(3))),
                  const SizedBox(width: 10),
                  _codeCircle('${g['code'] ?? ''}', '${g['name']}', 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${g['name']}',
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 2),
                        Text(
                            '${(g['rows'] as List).length} تقرير  •  كمية ${_qtyText(g['qty'])}',
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFF8A93A0))),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_left, color: Color(0xFF9CA3AF)),
                ]),
              ),
            ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }
}

class _DispatchSupplierPage extends StatefulWidget {
  final Map<String, dynamic> group;
  const _DispatchSupplierPage({required this.group});
  @override
  State<_DispatchSupplierPage> createState() => _DispatchSupplierPageState();
}

class _DispatchSupplierPageState extends State<_DispatchSupplierPage> {
  late List<Map<String, dynamic>> _rowsList =
      List<Map<String, dynamic>>.from(widget.group['rows'] as List);
  final Set<String> _excluded = {};
  bool _busy = false;

  List<Map<String, dynamic>> get _included =>
      _rowsList.where((r) => !_excluded.contains('${r['r_id']}')).toList();

  double get _total => _included.fold(0.0, (a, r) => a + _numOf(r['r_qty']));

  Future<void> _reload() async {
    try {
      _rowsList = await _metaRows(_sb.rpc('returns_reports_list', params: {
        'p_stage': 'a',
        'p_pending': true,
        'p_supplier': widget.group['id'],
        'p_limit': 500,
      }));
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
    if (!mounted) return;
    if (_rowsList.isEmpty) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {});
  }

  Future<void> _editReport(Map<String, dynamic> r) async {
    final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => ReportFormPage(initial: r)));
    if (saved == true) _reload();
  }

  /// إضافة تقرير جديد لنفس المورد مباشرة بعد مراجعة الأصناف
  Future<void> _addReport() async {
    final first = _rowsList.isEmpty ? null : _rowsList.first;
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => ReportFormPage(presetSupplier: {
              'x_id': widget.group['id'],
              'x_name': widget.group['name'],
              'x_code': widget.group['code'],
              'x_currency': first?['r_currency'],
            })));
    if (saved == true) _reload();
  }

  /// طباعة حرارية للصنف (تقرير تقييم صنف 80mm)
  Future<void> _printOne(Map<String, dynamic> r) async {
    final n = await _printReportTracked(context, r, thermal: true);
    if (n != null && mounted) await _reload();
  }

  void _toggleAll() => setState(() {
        if (_excluded.isEmpty) {
          _excluded.addAll(_rowsList.map((r) => '${r['r_id']}'));
        } else {
          _excluded.clear();
        }
      });

  /// مشاركة PDF لمراجعة قبل الحفظ
  Future<void> _pdfDraft() async {
    final inc = _included;
    if (inc.isEmpty) {
      toastOf(context, 'لا توجد تقارير محددة', error: true);
      return;
    }
    final dr = {
      'draft': true,
      'd_supplier': widget.group['name'],
      'd_supplier_code': widget.group['code'],
    };
    await runExport(context, () => shareDispatchReport(dr, inc));
  }

  /// طباعة مراجعة قبل الحفظ (للتشييك على الأصناف) دون تسجيل أي دفعة.
  Future<void> _printDraft() async {
    final inc = _included;
    if (inc.isEmpty) {
      toastOf(context, 'لا توجد تقارير محددة للطباعة', error: true);
      return;
    }
    final dr = {
      'draft': true,
      'd_supplier': widget.group['name'],
      'd_supplier_code': widget.group['code'],
    };
    if (!mounted) return;
    await _dispatchActions(context, 'طباعة مراجعة قبل الحفظ', dr, inc);
  }

  Future<void> _save() async {
    final inc = _included;
    if (inc.isEmpty) {
      toastOf(context, 'لا توجد تقارير محددة للإرسال', error: true);
      return;
    }
    final vals = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => _DispatchSaveSheet(
          supplier: '${widget.group['name']}', count: inc.length, total: _total),
    );
    if (vals == null) return;
    setState(() => _busy = true);
    try {
      final res = await _sb.rpc('returns_dispatch_create', params: {
        'p_supplier': widget.group['id'],
        'p_ids': inc.map((r) => r['r_id']).toList(),
        'p_sent': _isoDay(vals['sent'] as DateTime),
        'p_sender': vals['sender'],
        'p_receipt': vals['receipt'],
      });
      final no = _rows(res).first['o_no'];
      notifyChanged();
      final d = {
        'd_no': no,
        'd_supplier': widget.group['name'],
        'd_supplier_code': widget.group['code'],
        'd_sent': _isoDay(vals['sent'] as DateTime),
        'd_sender': vals['sender'],
        'd_receipt': vals['receipt'],
      };
      if (!mounted) return;
      await _dispatchActions(context, 'تم حفظ الدفعة #$no', d, inc,
          afterSave: true);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: brandDark,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text('${widget.group['name']}',
            style: const TextStyle(
                fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
        actions: [
          IconButton(
            tooltip: 'PDF',
            onPressed: _busy ? null : _pdfDraft,
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
          IconButton(
            tooltip: 'طباعة',
            onPressed: _busy ? null : _printDraft,
            icon: const Icon(Icons.print_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: brandGold,
        foregroundColor: brandDark,
        tooltip: 'إضافة تقرير جديد',
        onPressed: _busy ? null : _addReport,
        child: const Icon(Icons.add),
      ),
      bottomNavigationBar: SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
              ),
              child: Row(children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${_included.length} تقرير محدد',
                          style: const TextStyle(
                              fontSize: 12, color: Color(0xFF8A93A0))),
                      Text('إجمالي الكمية ${_qtyText(_total)}',
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w900)),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: brandDark,
                    minimumSize: const Size(84, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _busy ? null : _printDraft,
                  icon: const Icon(Icons.print_outlined, size: 19),
                  label: const Text('طباعة',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2A3136),
                    foregroundColor: brandGold,
                    elevation: 0,
                    minimumSize: const Size(84, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _busy ? null : _save,
                  icon: const Icon(Icons.check_circle_outline, size: 19),
                  label: const Text('حفظ',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ]),
            ),
          ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 20),
              children: [
                InkWell(
                  onTap: _toggleAll,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Row(children: [
                      Checkbox(
                        tristate: true,
                        value: _excluded.isEmpty
                            ? true
                            : (_excluded.length >= _rowsList.length ? false : null),
                        activeColor: brandDark,
                        onChanged: (_) => _toggleAll(),
                      ),
                      const Expanded(
                        child: Text('حدّد الأصناف التي تُنقل في أمر الصرف، وغير المحددة تبقى هنا',
                            style: TextStyle(
                                fontSize: 12, color: Color(0xFF6B7280))),
                      ),
                    ]),
                  ),
                ),
                for (final r in _rowsList)
                  InkWell(
                    onTap: () => _openDetailSheet(context, r, _reload),
                    child: Container(
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        border: Border(bottom: BorderSide(color: Color(0xFFEEF0F2))),
                      ),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                                width: 5, color: _stageColor('${r['r_stage']}')),
                            Checkbox(
                              value: !_excluded.contains('${r['r_id']}'),
                              activeColor: brandDark,
                              onChanged: (v) => setState(() {
                                if (v == true) {
                                  _excluded.remove('${r['r_id']}');
                                } else {
                                  _excluded.add('${r['r_id']}');
                                }
                              }),
                            ),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text('${r['r_item']}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: _excluded.contains('${r['r_id']}')
                                                ? const Color(0xFF9CA3AF)
                                                : brandDark)),
                                    const SizedBox(height: 3),
                                    Row(children: [
                                      _stageChip('${r['r_stage']}'),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text('${r['r_no']}  •  ${r['r_defect']}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 11.5,
                                                color: Color(0xFF8A93A0))),
                                      ),
                                    ]),
                                  ],
                                ),
                              ),
                            ),
                            Container(
                              margin: const EdgeInsets.symmetric(vertical: 14),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: brandGoldLight,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(_qtyText(r['r_qty']),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: brandGoldDark)),
                            ),
                            IconButton(
                              tooltip: 'تعديل التقرير',
                              visualDensity: VisualDensity.compact,
                              onPressed: _busy ? null : () => _editReport(r),
                              icon: const Icon(Icons.edit_outlined, size: 20),
                            ),
                            IconButton(
                              tooltip: 'طباعة الصنف',
                              visualDensity: VisualDensity.compact,
                              onPressed: _busy ? null : () => _printOne(r),
                              icon: const Icon(Icons.print_outlined, size: 20),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DispatchSaveSheet extends StatefulWidget {
  final String supplier;
  final int count;
  final double total;
  const _DispatchSaveSheet(
      {required this.supplier, required this.count, required this.total});
  @override
  State<_DispatchSaveSheet> createState() => _DispatchSaveSheetState();
}

class _DispatchSaveSheetState extends State<_DispatchSaveSheet> {
  DateTime _sent = DateTime.now();
  final _sender = TextEditingController();
  final _receipt = TextEditingController();
  List<String> _names = [];

  @override
  void initState() {
    super.initState();
    _loadNames();
  }

  @override
  void dispose() {
    _sender.dispose();
    _receipt.dispose();
    super.dispose();
  }

  Future<void> _loadNames() async {
    try {
      final rows = _rows(await _sb.rpc('returns_sender_names'));
      _names = rows.map((e) => '${e['s_name']}').toList();
      if (mounted) setState(() {});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final typed = _sender.text.trim();
    final sugg = _names
        .where((n) => n != typed && (typed.isEmpty || n.contains(typed)))
        .take(6)
        .toList();
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            18, 16, 18, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('حفظ دفعة الإرسال',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
            const SizedBox(height: 2),
            Text('${widget.supplier}  •  ${widget.count} تقرير  •  كمية ${_qtyText(widget.total)}',
                style: const TextStyle(fontSize: 12, color: Color(0xFF8A93A0))),
            const SizedBox(height: 14),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final v = await pickDayQuick(
                  context: context,
                  initialDate: _sent,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100),
                );
                if (v != null) setState(() => _sent = v);
              },
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: 'تاريخ الإرسال',
                  isDense: true,
                  suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(_fmtDay(_sent)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _sender,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'اسم المرسل',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            if (sugg.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(
                  spacing: 6,
                  children: [
                    for (final n in sugg)
                      ActionChip(
                        label: Text(n, style: const TextStyle(fontSize: 12)),
                        onPressed: () => setState(() => _sender.text = n),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _receipt,
              decoration: InputDecoration(
                labelText: 'رقم سند الاستلام من المورد',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF2A3136),
                  foregroundColor: brandGold,
                  elevation: 0,
                  minimumSize: const Size(170, 44),
                  shape:
                      RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => Navigator.pop(context, {
                  'sent': _sent,
                  'sender': _sender.text.trim(),
                  'receipt': _receipt.text.trim(),
                }),
                icon: const Icon(Icons.check_circle_outline, size: 20),
                label: const Text('حفظ',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// أمر صرف: يعرض الأصناف (التقارير) التي بداخله مع الطباعة والمشاركة
class _DispatchDetailPage extends StatefulWidget {
  final Map<String, dynamic> dispatch;
  const _DispatchDetailPage({required this.dispatch});
  @override
  State<_DispatchDetailPage> createState() => _DispatchDetailPageState();
}

class _DispatchDetailPageState extends State<_DispatchDetailPage> {
  List<Map<String, dynamic>> _list = [];
  bool _loading = true;
  Object? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _list = await _metaRows(_sb.rpc('returns_reports_list',
          params: {'p_dispatch': widget.dispatch['d_id'], 'p_limit': 500}));
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.dispatch;
    final qty = _list.fold<double>(0, (a, r) => a + _numOf(r['r_qty']));
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: brandDark,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text('أمر صرف ${d['d_no']}',
            style: const TextStyle(
                fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
        actions: [
          IconButton(
            tooltip: 'طباعة أمر الصرف',
            onPressed: _list.isEmpty
                ? null
                : () => _dispatchActions(context, 'أمر صرف ${d['d_no']}', d, _list),
            icon: const Icon(Icons.print_outlined),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _err != null
              ? Center(child: Text(arabicError(_err!)))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 30),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        color: Colors.white,
                        child: Row(children: [
                          _codeCircle('${d['d_supplier_code'] ?? ''}',
                              '${d['d_supplier']}', 42),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${d['d_supplier']}',
                                    style: const TextStyle(
                                        fontSize: 15, fontWeight: FontWeight.w900)),
                                const SizedBox(height: 2),
                                Text(
                                    '${d['d_sent']}  •  ${_list.length} تقرير  •  كمية ${_qtyText(qty)}'
                                    '${'${d['d_sender'] ?? ''}'.isEmpty ? '' : '  •  المرسل ${d['d_sender']}'}'
                                    '${'${d['d_receipt'] ?? ''}'.isEmpty ? '' : '  •  سند ${d['d_receipt']}'}',
                                    style: const TextStyle(
                                        fontSize: 11.5, color: Color(0xFF8A93A0))),
                              ],
                            ),
                          ),
                        ]),
                      ),
                      const SizedBox(height: 6),
                      if (_list.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 60),
                          child: Center(child: Text('لا توجد أصناف في هذا الأمر')),
                        ),
                      for (final r in _list)
                        _compactReport(
                            r, () => _openDetailSheet(context, r, _load)),
                    ],
                  ),
                ),
    );
  }
}

class _DispatchHistoryPage extends StatelessWidget {
  const _DispatchHistoryPage();
  @override
  Widget build(BuildContext context) {
    return _OrdersView(
      onOpen: (d) => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => _DispatchDetailPage(dispatch: d))),
    );
  }
}

const _stateNames = <String, String>{
  'pending': 'تحت الانتظار',
  'partial': 'اعتماد جزئي',
  'closed': 'مقفل / نهائي',
};
const _stateColors = <String, Color>{
  'pending': Color(0xFF2563EB),
  'partial': Color(0xFFEA580C),
  'closed': Color(0xFF16A34A),
};
const _outcomeNames = <String, String>{
  'accepted': 'مقبول',
  'accepted_discount': 'مقبول مع خصم',
  'replaced': 'تبديل',
  'rejected': 'غير مقبول',
  'damaged': 'تالف غير مقبول',
};
const _outcomeColors = <String, Color>{
  'accepted': Color(0xFF16A34A),
  'accepted_discount': Color(0xFF0D9488),
  'replaced': Color(0xFF2563EB),
  'rejected': Color(0xFFDC2626),
  'damaged': Color(0xFF7F1D1D),
};

const _respNames = <String, String>{
  'approved': 'تم الاعتماد',
  'approved_coop': 'تم الاعتماد تعاون',
  'replaced': 'تم التبديل',
  'rejected': 'تم الرفض',
};
const _respColors = <String, Color>{
  'approved': Color(0xFF16A34A),
  'approved_coop': Color(0xFF0D9488),
  'replaced': Color(0xFF2563EB),
  'rejected': Color(0xFFDC2626),
};

/// نتيجة اعتماد المورد للصنف (قائمة مفصولة بفاصلة) → نص
String _supOutcomeText(dynamic csv) {
  final v = '${csv ?? ''}'.split(',').where((x) => x.trim().isNotEmpty);
  return v.map((k) => _outcomeNames[k.trim()] ?? k).join(' + ');
}

/// اعتماد المورد «مقبول» واستلام العميل «مقبول» → لا يلزم رد على العميل
bool _noRespNeeded(Map<String, dynamic> r) =>
    '${r['r_sup_outcome'] ?? ''}'.trim() == 'accepted' &&
    '${r['r_status'] ?? ''}' == 'accepted';

Widget _miniChip(String text, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
          color: c.withOpacity(0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.withOpacity(0.5), width: 0.8)),
      child: Text(text,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: c)),
    );

Widget _stateChip(String st) {
  final c = _stateColors[st] ?? brandGold;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
        color: c.withOpacity(0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withOpacity(0.6), width: 0.8)),
    child: Text(_stateNames[st] ?? st,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: c)),
  );
}

/// قائمة أوامر الصرف مرتبة: تحت الانتظار ثم الاعتماد الجزئي ثم المقفلة، مع فلترة بالحالة
class _OrdersView extends StatefulWidget {
  final void Function(Map<String, dynamic> d) onOpen;
  final String? actionLabel; // زر في كل صف (مطابقة وإنزال)
  final Widget? header; // عنصر ثابت أعلى القائمة (زر إنشاء)
  final bool custTab; // إظهار فلتر «تقارير العملاء»
  const _OrdersView(
      {required this.onOpen, this.actionLabel, this.header, this.custTab = false});
  @override
  State<_OrdersView> createState() => _OrdersViewState();
}

class _OrdersViewState extends State<_OrdersView> {
  List<Map<String, dynamic>> _list = [];
  String? _filter; // null = الكل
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
      _list = _rows(await _sb.rpc('returns_orders_list', params: {'p_limit': 300}));
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Widget _chip(String? k, String label, int n) {
    final sel = _filter == k;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: ChoiceChip(
        label: Text('$label ($n)', style: const TextStyle(fontSize: 12)),
        selected: sel,
        onSelected: (_) => setState(() => _filter = k),
      ),
    );
  }

  Widget _orderTile(Map<String, dynamic> d) {
    final st = '${d['d_state']}';
    final done = _numOf(d['d_done']);
    final qty = _numOf(d['d_qty']);
    return InkWell(
      onTap: () async {
        widget.onOpen(d);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(bottom: BorderSide(color: Color(0xFFEEF0F2))),
        ),
        child: Row(children: [
          Container(
              width: 5,
              height: 42,
              decoration: BoxDecoration(
                  color: (_stateColors[st] ?? brandGold).withOpacity(0.45),
                  borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 10),
          _codeCircle('${d['d_supplier_code'] ?? ''}', '${d['d_supplier']}', 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${d['d_supplier']}  •  أمر ${d['d_no']}',
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Row(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                        color: (_stateColors[st] ?? brandGold).withOpacity(0.13),
                        borderRadius: BorderRadius.circular(10)),
                    child: Text('${d['d_count']} تقرير',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            color: _stateColors[st] ?? brandDark)),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                        '${d['d_sent']}  •  كمية ${_qtyText(qty)}'
                        '${st == 'pending' ? '' : '  •  معالج ${_qtyText(done)}'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11.5, color: Color(0xFF6B7280))),
                  ),
                ]),
              ],
            ),
          ),
          IconButton(
            tooltip: 'طباعة',
            visualDensity: VisualDensity.compact,
            onPressed: () => _printOrder(context, d),
            icon: const Icon(Icons.print_outlined, size: 22),
          ),
          if (widget.actionLabel != null && st != 'closed')
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF2A3136),
                foregroundColor: brandGold,
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => widget.onOpen(d),
              child: Text(widget.actionLabel!,
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
            )
          else
            _stateChip(st),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_err != null) return Center(child: Text(arabicError(_err!)));
    int cnt(String st) => _list.where((d) => '${d['d_state']}' == st).length;
    final shown = _filter == null
        ? _list
        : _filter == 'cust'
            ? <Map<String, dynamic>>[]
            : _list.where((d) => '${d['d_state']}' == _filter).toList();
    final children = <Widget>[];
    String? last;
    for (final d in shown) {
      final st = '${d['d_state']}';
      if (_filter == null && st != last) {
        last = st;
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
          child: Text('${_stateNames[st]} (${cnt(st)})',
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w900,
                  color: _stateColors[st] ?? brandDark)),
        ));
      }
      children.add(_orderTile(d));
    }
    return Column(children: [
      if (widget.header != null) widget.header!,
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            _chip(null, 'الكل', _list.length),
            _chip('pending', 'تحت الانتظار', cnt('pending')),
            _chip('partial', 'جزئي', cnt('partial')),
            _chip('closed', 'مقفل', cnt('closed')),
            if (widget.custTab)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: ChoiceChip(
                  label: const Text('تقارير العملاء',
                      style: TextStyle(fontSize: 12)),
                  selected: _filter == 'cust',
                  onSelected: (_) => setState(() => _filter = 'cust'),
                ),
              ),
          ]),
        ),
      ),
      Expanded(
        child: _filter == 'cust'
            ? const _CustReportsView()
            : RefreshIndicator(
          onRefresh: _load,
          child: shown.isEmpty
              ? ListView(children: const [
                  Padding(
                      padding: EdgeInsets.only(top: 80),
                      child: Center(child: Text('لا توجد أوامر صرف'))),
                ])
              : ListView(children: children),
        ),
      ),
    ]);
  }
}

/// اختيار أمر صرف مفتوح من قائمة منسدلة (تحت الانتظار / جزئي)
Future<Map<String, dynamic>?> _pickOpenOrder(BuildContext context,
    {String? exceptId}) async {
  List<Map<String, dynamic>> list = [];
  try {
    list = _rows(await _sb.rpc('returns_orders_list', params: {'p_limit': 300}))
        .where((d) => '${d['d_state']}' != 'closed' && '${d['d_id']}' != exceptId)
        .toList();
  } catch (e) {
    toastOf(context, arabicError(e), error: true);
    return null;
  }
  if (!context.mounted) return null;
  String q = '';
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final shown = list.where((d) {
        if (q.isEmpty) return true;
        return '${d['d_no']}'.contains(q) ||
            '${d['d_supplier']}'.toLowerCase().contains(q.toLowerCase()) ||
            '${d['d_supplier_code'] ?? ''}'.toLowerCase().contains(q.toLowerCase());
      }).toList();
      return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 16, 18, 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text('اختر أمر الصرف المراد مطابقته',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: TextField(
              onChanged: (v) => setS(() => q = v.trim()),
              decoration: InputDecoration(
                hintText: 'بحث برقم الأمر أو اسم المورد',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          if (shown.isEmpty)
            const Padding(
              padding: EdgeInsets.all(30),
              child: Text('لا توجد أوامر مطابقة'),
            )
          else
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final d in shown)
                  ListTile(
                    onTap: () => Navigator.pop(ctx, d),
                    leading: _codeCircle(
                        '${d['d_supplier_code'] ?? ''}', '${d['d_supplier']}', 38),
                    title: Text('${d['d_supplier']}  •  أمر ${d['d_no']}',
                        style: const TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w800)),
                    subtitle: Text(
                        '${d['d_sent']}  •  ${d['d_count']} تقرير  •  كمية ${_qtyText(d['d_qty'])}  •  معالج ${_qtyText(d['d_done'])}',
                        style: const TextStyle(fontSize: 11.5)),
                    trailing: _stateChip('${d['d_state']}'),
                  ),
              ]),
            ),
        ]),
      ),
      ),
    );
    }),
  );
}

/// تبويب المعالجة والاعتماد: زر إنشاء تقرير جديد + قائمة الأوامر مع «مطابقة وإنزال»
class _ProcessPage extends StatelessWidget {
  const _ProcessPage();

  void _openOrder(BuildContext context, Map<String, dynamic> d) {
    Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => _ProcessOrderPage(order: d)));
  }

  @override
  Widget build(BuildContext context) {
    return _OrdersView(
      custTab: true,
      actionLabel: can('returns_process') ? 'مطابقة وإنزال' : null,
      onOpen: (d) => _openOrder(context, d),
      header: can('returns_process')
          ? Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: brandGold,
                    foregroundColor: brandDark,
                    minimumSize: const Size(0, 48),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () async {
                    final d = await _pickOpenOrder(context);
                    if (d != null && context.mounted) _openOrder(context, d);
                  },
                  icon: const Icon(Icons.add_circle_outline),
                  label: const Text('إنشاء تقرير اعتماد جديد',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900)),
                ),
              ),
            )
          : null,
    );
  }
}

Widget _invoiceActions(BuildContext context, Map<String, dynamic> p,
    List<Map<String, dynamic>> lines) {
  return Row(children: [
    Expanded(
      child: OutlinedButton.icon(
        onPressed: () => runExport(context, () => shareProcessInvoice(p, lines)),
        icon: const Icon(Icons.share_outlined, size: 18),
        label: const Text('PDF'),
      ),
    ),
    const SizedBox(width: 8),
    Expanded(
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
            backgroundColor: brandDark, foregroundColor: brandGold),
        onPressed: () => runExport(context, () => printProcessInvoice(p, lines)),
        icon: const Icon(Icons.print_outlined, size: 18),
        label: const Text('طباعة الفاتورة'),
      ),
    ),
  ]);
}

/// نافذة فاتورة معالجة محفوظة (طباعة/مشاركة + تقييد مباشر عند الحاجة)
Future<bool?> showReturnInvoiceSheet(
    BuildContext context, Map<String, dynamic> p,
    {List<Map<String, dynamic>> items = const [],
    bool allowBook = false}) async {
  List<Map<String, dynamic>> lines = [];
  try {
    lines = _withLineWarehouse(
        _rows(await _sb
            .rpc('returns_process_lines', params: {'p_process': p['p_id']})),
        items);
  } catch (e) {
    toastOf(context, arabicError(e), error: true);
    return null;
  }
  if (!context.mounted) return null;
  var busy = false;
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('فاتورة مردود مشتريات ${p['p_no']}',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w900)),
              const SizedBox(height: 2),
              Text(
                  '${p['p_supplier']}  •  الإجمالي ${formatAmount(toNum(p['p_total']))}  •  ${p['p_booked'] == true ? 'مقيَّدة' : 'غير مقيَّدة'}',
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFF8A93A0))),
              const Divider(height: 18),
              for (final l in lines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    Expanded(
                      child: Text('${l['l_item']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w700)),
                    ),
                    Text(
                        '${_outcomeNames['${l['l_outcome']}'] ?? ''} × ${_qtyText(l['l_qty'])}',
                        style: TextStyle(
                            fontSize: 12,
                            color: _outcomeColors['${l['l_outcome']}'] ??
                                brandDark)),
                    const SizedBox(width: 8),
                    Text(formatAmount(toNum(l['l_total'])),
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w900)),
                  ]),
                ),
              const SizedBox(height: 12),
              _invoiceActions(ctx, p, lines),
              if (allowBook &&
                  p['p_booked'] != true &&
                  can('book_accounting')) ...[
                const SizedBox(height: 10),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: busy
                      ? null
                      : () async {
                          setS(() => busy = true);
                          try {
                            await _sb.rpc('returns_process_book',
                                params: {'p_id': p['p_id']});
                            notifyChanged();
                            if (ctx.mounted) Navigator.pop(ctx, true);
                          } catch (e) {
                            setS(() => busy = false);
                            if (ctx.mounted) {
                              toastOf(ctx, arabicError(e), error: true);
                            }
                          }
                        },
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.check_circle_outline),
                  label: const Text('تقييد الفاتورة',
                      style:
                          TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> _showInvoiceSheet(BuildContext context, Map<String, dynamic> p,
        {List<Map<String, dynamic>> items = const []}) =>
    showReturnInvoiceSheet(context, p, items: items);

/// شاشة المطابقة والإنزال: أصناف الأمر (أعلى) + الحالة والكمية والسعر (وسط) + تقرير الاعتماد (أسفل)
class _ProcessOrderPage extends StatefulWidget {
  final Map<String, dynamic> order;
  const _ProcessOrderPage({required this.order});
  @override
  State<_ProcessOrderPage> createState() => _ProcessOrderPageState();
}

class _ProcessOrderPageState extends State<_ProcessOrderPage> {
  late Map<String, dynamic> _order = widget.order;
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _invoices = [];
  final List<Map<String, dynamic>> _draft = [];
  Map<String, dynamic>? _sel;
  String _outcome = 'accepted';
  final _qty = TextEditingController();
  final _price = TextEditingController();
  final _disc = TextEditingController();
  final _lnote = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  Object? _err;
  String _srcQ = '';
  bool _onlyRemaining = false;

  /// سعر الصرف: الريال السعودي = 140 ريال يمني
  static const double _yerPerSar = 140.0;

  /// تكلفة الصنف (مخزَّنة بالريال اليمني) بعملة المورد
  String _costText(Map<String, dynamic>? it) {
    if (it == null || it['r_cost'] == null) return '';
    final yer = _numOf(it['r_cost']);
    if (yer <= 0) return '';
    if (_cur == 'SAR') {
      final v = yer / _yerPerSar;
      return '${v.toStringAsFixed(2)} ر.س';
    }
    return '${formatAmount(yer)} ر.ي';
  }

  bool get _canProcess => can('returns_process');
  String get _cur => '${_order['d_currency'] ?? 'YER'}';
  String get _curName =>
      const {'YER': 'ريال يمني', 'USD': 'دولار', 'SAR': 'ريال سعودي'}[_cur] ?? _cur;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _qty.dispose();
    _price.dispose();
    _disc.dispose();
    _lnote.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _items = await _metaRows(_sb.rpc('returns_order_items',
          params: {'p_dispatch': _order['d_id']}));
      _invoices = _rows(await _sb.rpc('returns_process_list',
          params: {'p_dispatch': _order['d_id']}));
      _err = null;
      if (_sel != null) {
        final m = _items.where((i) => i['r_id'] == _sel!['r_id']);
        _sel = m.isEmpty ? null : m.first;
        if (_sel != null && _remaining(_sel!) <= 0) _sel = null;
      }
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  double _n(TextEditingController c) =>
      double.tryParse(c.text.replaceAll(',', '.').trim()) ?? 0;

  double _draftQty(Map<String, dynamic> it) => _draft
      .where((l) => l['report_id'] == it['r_id'])
      .fold(0.0, (a, l) => a + (l['qty'] as double));

  double _remaining(Map<String, dynamic> it) =>
      _numOf(it['r_remaining']) - _draftQty(it);

  double get _draftTotal => _draft.fold(0.0, (a, l) => a + (l['total'] as double));
  double get _draftPieces => _draft.fold(0.0, (a, l) => a + (l['qty'] as double));

  bool get _money => _outcome == 'accepted' || _outcome == 'accepted_discount';

  double get _lineTotal {
    if (!_money) return 0;
    final t = _n(_qty) * _n(_price) -
        (_outcome == 'accepted_discount' ? _n(_disc) : 0);
    return t < 0 ? 0 : t;
  }

  void _select(Map<String, dynamic> it) {
    if (!_canProcess || _remaining(it) <= 0) return;
    // آخر سعر مستخدم لنفس الصنف في المسودة (توفيرًا للكتابة)
    final last = _draft.lastWhere((l) => l['report_id'] == it['r_id'],
        orElse: () => <String, dynamic>{});
    setState(() {
      _sel = it;
      _outcome = 'accepted';
      _qty.text = _qtyText(_remaining(it));
      _price.text = last.isEmpty || (last['price'] as double) <= 0
          ? ''
          : _qtyText(last['price']);
      _disc.clear();
      _lnote.clear();
    });
  }

  void _step(int d) {
    if (_sel == null) return;
    final rem = _remaining(_sel!);
    var q = _n(_qty) + d;
    if (q < 1) q = rem < 1 ? rem : 1;
    if (q > rem) q = rem;
    setState(() => _qty.text = _qtyText(q));
  }

  void _addToReport() {
    final it = _sel;
    if (it == null) return;
    final rem = _remaining(it);
    final q = _n(_qty);
    if (q <= 0 || q > rem + 0.0001) {
      toastOf(context, 'الكمية يجب أن تكون بين 1 و ${_qtyText(rem)}', error: true);
      return;
    }
    if (_money && _n(_price) <= 0) {
      toastOf(context, 'أدخل السعر', error: true);
      return;
    }
    if (_money &&
        q * _n(_price) - (_outcome == 'accepted_discount' ? _n(_disc) : 0) < 0) {
      toastOf(context, 'الخصم أكبر من قيمة الصنف', error: true);
      return;
    }
    // سبب الخصم مطلوب فقط إذا أُدخل مبلغ خصم فعلًا
    if ((_outcome == 'rejected' ||
            (_outcome == 'accepted_discount' && _n(_disc) > 0)) &&
        _lnote.text.trim().isEmpty) {
      toastOf(context,
          _outcome == 'rejected' ? 'اكتب سبب الرفض' : 'اكتب سبب الخصم',
          error: true);
      return;
    }
    setState(() {
      _draft.add({
        'note': _lnote.text.trim(),
        'report_id': it['r_id'],
        'item': it['r_item'],
        'wh': it['r_wh'],
        'outcome': _outcome,
        'qty': q,
        'price': _money ? _n(_price) : 0.0,
        'discount': _outcome == 'accepted_discount' ? _n(_disc) : 0.0,
        'total': _lineTotal,
      });
      if (_remaining(it) <= 0) {
        _sel = null;
      } else {
        _qty.text = _qtyText(_remaining(it));
        _lnote.clear();
      }
    });
  }

  Future<void> _switchOrder() async {
    final d = await _pickOpenOrder(context, exceptId: '${_order['d_id']}');
    if (d == null || !mounted) return;
    if (_draft.isNotEmpty) {
      final ok = await confirmDialog(context,
          title: 'تغيير الأمر',
          message: 'يوجد ${_draft.length} بند غير محفوظ في التقرير وسيُتجاهل. متابعة؟',
          confirmText: 'تغيير');
      if (!ok || !mounted) return;
    }
    setState(() {
      _order = d;
      _draft.clear();
      _sel = null;
      _loading = true;
    });
    _load();
  }

  Future<void> _save() async {
    if (_draft.isEmpty) return;
    final vals = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => _ProcessSaveSheet(count: _draft.length, total: _draftTotal),
    );
    if (vals == null) return;
    setState(() => _busy = true);
    try {
      final res = await _sb.rpc('returns_process_save', params: {
        'p_dispatch': _order['d_id'],
        'p_lines': [
          for (final l in _draft)
            {
              'report_id': l['report_id'],
              'outcome': l['outcome'],
              'qty': l['qty'],
              'price': l['price'],
              'discount': l['discount'],
              'note': l['note'],
            }
        ],
        'p_ref': vals['ref'],
        'p_note': vals['note'],
        'p_date': vals['date'],
      });
      final out = _rows(res).first;
      notifyChanged();
      final inv = {
        'p_no': out['o_no'],
        'p_at': vals['date'] ?? DateTime.now().toIso8601String(),
        'p_dispatch_no': _order['d_no'],
        'p_supplier': _order['d_supplier'],
        'p_supplier_code': _order['d_supplier_code'],
        'p_currency': _cur,
        'p_ref': vals['ref'],
        'p_note': vals['note'],
        'p_total': out['o_total'],
        'p_by': '',
      };
      final lines = [
        for (final l in _draft)
          {
            'l_item': l['item'],
            'l_wh': l['wh'],
            'l_outcome': l['outcome'],
            'l_qty': l['qty'],
            'l_price': l['price'],
            'l_discount': l['discount'],
            'l_note': l['note'],
            'l_total': l['total'],
          }
      ];
      _draft.clear();
      _sel = null;
      await _load();
      if (!mounted) return;
      setState(() => _busy = false);
      await showDialog<void>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text('تم حفظ الفاتورة ${out['o_no']}'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('أُرسل إشعار لأمين الصندوق لتقييدها. هل تريد طباعة الفاتورة الآن؟'),
              const SizedBox(height: 12),
              _invoiceActions(ctx, inv, lines),
            ]),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        toastOf(context, arabicError(e), error: true);
        setState(() => _busy = false);
      }
    }
  }

  void _showInvoices() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 16, 18, 6),
            child: Text('فواتير هذا الأمر المحفوظة',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
          ),
          if (_invoices.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Text('لا توجد فواتير بعد')),
          for (final p in _invoices)
            ListTile(
              onTap: () {
                Navigator.pop(ctx);
                _showInvoiceSheet(context, p, items: _items);
              },
              title: Text('فاتورة ${p['p_no']}  •  ${formatAmount(toNum(p['p_total']))}',
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
              subtitle: Text(
                  '${p['p_lines']} بند  •  ${p['p_booked'] == true ? 'مقيَّدة' : 'غير مقيَّدة'}',
                  style: const TextStyle(fontSize: 11.5)),
              trailing: const Icon(Icons.print_outlined),
            ),
        ]),
      ),
    );
  }

  // ------------------------------------------------------------- UI
  Widget _headerBar() {
    final o = _order;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Row(children: [
        _codeCircle('${o['d_supplier_code'] ?? ''}', '${o['d_supplier']}', 28),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
              '${o['d_supplier']}  •  أمر ${o['d_no']}  •  ${o['d_sent']}  •  $_curName',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
        ),
        TextButton.icon(
          style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 6)),
          onPressed: _switchOrder,
          icon: const Icon(Icons.swap_horiz, size: 18),
          label: const Text('تغيير الأمر', style: TextStyle(fontSize: 11.5)),
        ),
      ]),
    );
  }

  Widget _srcFilterBtn(String label, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? brandDark : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: active ? brandGold : const Color(0xFF4B5563),
          ),
        ),
      ),
    );
  }

  Widget _sourceList() {
    final words = _srcQ
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final shownItems = [
      for (final it in _items)
        if ((!_onlyRemaining || _remaining(it) > 0) &&
            (words.isEmpty ||
                words.every((w) =>
                    '${it['r_item']} ${it['r_item_no']} ${it['r_defect']} ${it['r_customer'] ?? ''} ${it['r_no']}'
                        .toLowerCase()
                        .contains(w))))
          it
    ];
    return Container(
      color: Colors.white,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 5, 10, 4),
            child: Row(children: [
              Expanded(
                child: TextField(
                  style: const TextStyle(fontSize: 12.8),
                  onChanged: (v) => setState(() => _srcQ = v.trim()),
                  decoration: InputDecoration(
                    hintText: 'بحث عن صنف أو عميل...',
                    hintStyle: const TextStyle(fontSize: 11.5),
                    prefixIcon: const Icon(Icons.search, size: 18),
                    prefixIconConstraints:
                        const BoxConstraints(minWidth: 32, minHeight: 32),
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    filled: true,
                    fillColor: const Color(0xFFF6F7F9),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  _srcFilterBtn(
                      'الكل',
                      !_onlyRemaining,
                      () => setState(() => _onlyRemaining = false)),
                  _srcFilterBtn(
                      'المتبقي',
                      _onlyRemaining,
                      () => setState(() => _onlyRemaining = true)),
                ]),
              ),
            ]),
          ),
          if (shownItems.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              child: Center(
                child: Text(
                  _onlyRemaining && _srcQ.isEmpty
                      ? 'لا توجد أصناف متبقية'
                      : 'لا توجد أصناف مطابقة',
                  style: const TextStyle(
                      fontSize: 12.5, color: Color(0xFF6B7280)),
                ),
              ),
            ),
          for (final it in shownItems)
            Builder(builder: (_) {
              final rem = _remaining(it);
              final selected = _sel != null && _sel!['r_id'] == it['r_id'];
              final finished = rem <= 0;
              return InkWell(
                onTap: finished ? null : () => _select(it),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: selected ? brandGoldLight : Colors.white,
                    border: const Border(
                        bottom: BorderSide(color: Color(0xFFEEF0F2))),
                  ),
                  child: Row(children: [
                    _stageChip(_numOf(it['r_remaining']) <= 0 ? 'c' : 'b'),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${it['r_item']}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: finished
                                      ? const Color(0xFF9CA3AF)
                                      : brandDark)),
                          if (_costText(it).isNotEmpty)
                            Text('التكلفة: ${_costText(it)}',
                                style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0E7490))),
                          Text(
                              'العطل: ${it['r_defect']}'
                              '${'${it['r_customer'] ?? ''}'.isNotEmpty ? '  •  العميل: ${it['r_customer']}' : ''}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 11, color: Color(0xFF6B7280))),
                          if (it['r_cust_status'] != null ||
                              it['r_wa_notified'] == true)
                            Wrap(spacing: 8, children: [
                              if (it['r_cust_status'] != null)
                                Text(
                                    'حالة العميل: ${_statusLabels['${it['r_cust_status']}'] ?? ''}',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: _statusColors['${it['r_cust_status']}'] ??
                                            brandDark)),
                              if (it['r_wa_notified'] == true)
                                Text(
                                    'تم إبلاغ المورد${it['r_wa_date'] != null ? ' ${it['r_wa_date']}' : ''}',
                                    style: const TextStyle(
                                        fontSize: 11, color: Color(0xFF15803D))),
                            ]),
                          if ('${it['r_note'] ?? ''}'.isNotEmpty)
                            Text('ملاحظة: ${it['r_note']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 11, color: Color(0xFF6B7280))),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                        finished
                            ? 'مكتمل'
                            : 'متبقي ${_qtyText(rem)} / ${_qtyText(it['r_qty'])}',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: finished
                                ? const Color(0xFF16A34A)
                                : brandGoldDark)),
                  ]),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _selectionStrip() {
    InputDecoration dec(String l) => InputDecoration(
        labelText: l,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)));
    final it = _sel;
    return Container(
      color: const Color(0xFFF6F3EA),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      child: it == null
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                  _canProcess
                      ? 'اضغط على صنف من الأعلى لتنزيل نتيجته'
                      : 'عرض فقط (لا تملك صلاحية المعالجة)',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B7280))),
            )
          : Column(mainAxisSize: MainAxisSize.min, children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final e in _outcomeNames.entries)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(e.value, style: const TextStyle(fontSize: 12)),
                        selected: _outcome == e.key,
                        selectedColor:
                            (_outcomeColors[e.key] ?? brandGold).withOpacity(0.28),
                        onSelected: (_) => setState(() {
                          _outcome = e.key;
                          if (e.key != 'accepted_discount') _disc.clear();
                        }),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 6),
              if (_costText(_sel).isNotEmpty)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                        'تكلفة الصنف: ${_costText(_sel)}'
                        '${_cur == 'SAR' ? '  (الريال السعودي = 140 ريال يمني)' : ''}',
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0E7490))),
                  ),
                ),
              Row(children: [
                IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _step(-1),
                    icon: const Icon(Icons.remove_circle_outline)),
                SizedBox(
                  width: 62,
                  child: TextField(
                    controller: _qty,
                    textAlign: TextAlign.center,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: dec('الكمية'),
                  ),
                ),
                IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _step(1),
                    icon: const Icon(Icons.add_circle_outline)),
                const SizedBox(width: 6),
                if (_money)
                  Expanded(
                    child: TextField(
                      controller: _price,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      decoration: dec('سعر الوحدة'),
                    ),
                  )
                else
                  const Expanded(
                    child: Text('بدون مبلغ لهذه الحالة',
                        style: TextStyle(fontSize: 12, color: Color(0xFF6B7280))),
                  ),
                if (_outcome == 'accepted_discount') ...[
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 88,
                    child: TextField(
                      controller: _disc,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      decoration: dec('الخصم'),
                    ),
                  ),
                ],
              ]),
              if (_outcome != 'accepted') ...[
                const SizedBox(height: 6),
                if (_outcome == 'rejected' || _outcome == 'accepted_discount')
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Wrap(spacing: 6, runSpacing: 0, children: [
                      for (final r in [
                        if (_outcome == 'rejected') 'ليست من بضاعتهم',
                        'مكسور',
                        'مشلك',
                        'تالف',
                      ])
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(r, style: const TextStyle(fontSize: 12)),
                          onPressed: () => setState(() => _lnote.text = r),
                        ),
                    ]),
                  ),
                TextField(
                  controller: _lnote,
                  decoration: dec(_outcome == 'rejected'
                      ? 'سبب الرفض (مطلوب)'
                      : _outcome == 'accepted_discount' && _n(_disc) > 0
                          ? 'سبب الخصم (مطلوب)'
                          : 'ملاحظة (اختياري)'),
                ),
              ],
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2A3136),
                    foregroundColor: brandGold,
                    minimumSize: const Size(0, 40),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _addToReport,
                  icon: const Icon(Icons.south, size: 18),
                  label: Text(
                      'إنزال إلى التقرير${_money ? '  (${formatAmount(_lineTotal)})' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ]),
    );
  }

  Widget _reportBox() {
    return Container(
      color: Colors.white,
      child: Column(children: [
        Expanded(
          child: _draft.isEmpty
              ? const Center(
                  child: Text('لم يُنزَّل أي صنف بعد',
                      style: TextStyle(fontSize: 12.5, color: Color(0xFF9CA3AF))))
              : ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final l in _draft)
                      Container(
                        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                        decoration: const BoxDecoration(
                          border: Border(bottom: BorderSide(color: Color(0xFFEEF0F2))),
                        ),
                        child: Row(children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${l['item']}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 13, fontWeight: FontWeight.w800)),
                                Text(
                                    '${_outcomeNames['${l['outcome']}']}  •  ${_qtyText(l['qty'])}'
                                    '${(l['price'] as double) > 0 ? ' × ${_qtyText(l['price'])}' : ''}'
                                    '${(l['discount'] as double) > 0 ? '  −  خصم ${_qtyText(l['discount'])}' : ''}',
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        color: _outcomeColors['${l['outcome']}'] ??
                                            brandDark)),
                                if ('${l['note']}'.isNotEmpty)
                                  Text('ملاحظة: ${l['note']}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 11, color: Color(0xFF6B7280))),
                              ],
                            ),
                          ),
                          Text(formatAmount(l['total'] as double),
                              style: const TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w900)),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => setState(() => _draft.remove(l)),
                            icon: const Icon(Icons.close, size: 18),
                          ),
                        ]),
                      ),
                  ],
                ),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          color: const Color(0xFF2A3136),
          child: Row(children: [
            Expanded(
              child: Text('إجمالي التقرير: ${formatAmount(_draftTotal)} $_curName',
                  style: const TextStyle(
                      color: brandGold, fontSize: 13, fontWeight: FontWeight.w900)),
            ),
            Text('القطع: ${_qtyText(_draftPieces)}',
                style: const TextStyle(
                    color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w800)),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: brandDark,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text('تقرير اعتماد',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
        actions: [
          IconButton(
            tooltip: 'فواتير هذا الأمر',
            onPressed: _loading ? null : _showInvoices,
            icon: const Icon(Icons.receipt_long_outlined),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _err != null
              ? Center(child: Text(arabicError(_err!)))
              : Column(children: [
                  _headerBar(),
                  const Divider(height: 1),
                  Expanded(flex: 5, child: _sourceList()),
                  const Divider(height: 1),
                  _selectionStrip(),
                  const Divider(height: 1),
                  Expanded(flex: 4, child: _reportBox()),
                  if (_canProcess)
                    SafeArea(
                      top: false,
                      child: Container(
                        color: Colors.white,
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: brandGold,
                              foregroundColor: brandDark,
                              minimumSize: const Size(0, 46),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: _busy || _draft.isEmpty ? null : _save,
                            icon: const Icon(Icons.check_circle_outline),
                            label: const Text('حفظ تقرير الاعتماد',
                                style: TextStyle(
                                    fontSize: 14.5, fontWeight: FontWeight.w900)),
                          ),
                        ),
                      ),
                    ),
                ]),
    );
  }
}

class _ProcessSaveSheet extends StatefulWidget {
  final int count;
  final double total;
  const _ProcessSaveSheet({required this.count, required this.total});
  @override
  State<_ProcessSaveSheet> createState() => _ProcessSaveSheetState();
}

class _ProcessSaveSheetState extends State<_ProcessSaveSheet> {
  final _ref = TextEditingController();
  final _note = TextEditingController();
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _ref.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration dec(String l) => InputDecoration(
        labelText: l,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)));
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            18, 16, 18, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('حفظ واعتماد فاتورة المردود',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
            const SizedBox(height: 2),
            Text('${widget.count} بند  •  الإجمالي ${formatAmount(widget.total)}',
                style: const TextStyle(fontSize: 12, color: Color(0xFF8A93A0))),
            const SizedBox(height: 14),
            InkWell(
              onTap: () async {
                final v = await pickDayQuick(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100),
                );
                if (v != null) setState(() => _date = v);
              },
              child: InputDecorator(
                decoration: dec('تاريخ التقرير'),
                child: Row(children: [
                  const Icon(Icons.event, size: 18),
                  const SizedBox(width: 8),
                  Text(
                      '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
              ),
            ),
            const SizedBox(height: 10),
            TextField(controller: _ref, decoration: dec('رقم فاتورة/مسودة المورد (اختياري)')),
            const SizedBox(height: 10),
            TextField(controller: _note, decoration: dec('ملاحظة (اختياري)')),
            const SizedBox(height: 14),
            const Text(
                'الأصناف التي اكتملت كميتها تنتقل إلى المرحلة C (اعتماد نهائي)، والباقية تبقى في B. سيصل أمين الصندوق إشعار لتقييد الفاتورة.',
                style: TextStyle(fontSize: 12, color: Color(0xFF6B7280), height: 1.5)),
            const SizedBox(height: 14),
            Center(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF2A3136),
                  foregroundColor: brandGold,
                  minimumSize: const Size(170, 44),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => Navigator.pop(context,
                    {
                      'ref': _ref.text.trim(),
                      'note': _note.text.trim(),
                      'date':
                          '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}',
                    }),
                icon: const Icon(Icons.check_circle_outline, size: 20),
                label: const Text('حفظ',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================ بيانات النظام
/// صفحة بيانات النظام (تُفتح من القائمة الجانبية، وصلاحياتها حسب كل بند)
class SystemDataPage extends StatelessWidget {
  const SystemDataPage({super.key});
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
          title: const Text('بيانات النظام',
              style: TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
        ),
        body: const _SystemDataPage(),
      ),
    );
  }
}

class _SystemDataPage extends StatelessWidget {
  const _SystemDataPage();

  Widget _tile(BuildContext context, IconData icon, String title, String sub,
      Widget page) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => _SubPage(title: title, child: page))),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Row(children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
                color: brandDark, borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: brandGold, size: 23),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w900, color: brandDark)),
                const SizedBox(height: 2),
                Text(sub,
                    style: const TextStyle(fontSize: 12, color: Color(0xFF8A93A0))),
              ],
            ),
          ),
          const Icon(Icons.chevron_left, color: Color(0xFF9CA3AF)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (can('sysdata_source')) const SourceTile(),
        if (can('sysdata_suppliers'))
          _tile(context, Icons.local_shipping_outlined, 'الموردون',
              'الاسم والرمز وعملة التعامل', const _PartiesTab(kind: 'supplier')),
        if (can('sysdata_customers'))
          _tile(context, Icons.people_alt_outlined, 'العملاء', 'قائمة العملاء',
              const _PartiesTab(kind: 'customer')),
        if (can('sysdata_catalog'))
          _tile(context, Icons.category_outlined, 'قاعدة الأصناف',
              'المجموعات والمجموعات الفرعية', const _CatalogPage()),
        if (can('sysdata_import'))
          _tile(context, Icons.upload_file_outlined, 'استيراد الأصناف',
              'من ملف Excel أو CSV', const ItemsImportPage()),
        _tile(
            context,
            Icons.notifications_active_outlined,
            'إشعارات النظام',
            'التحكم باستلام أو إيقاف إشعارات التطبيق',
            const SystemNotificationsBody()),
        _tile(
            context,
            Icons.tune_outlined,
            'مدخلات النظام',
            'قيد التجهيز',
            const Center(
                child: Text('قيد التجهيز',
                    style: TextStyle(color: Color(0xFF8A93A0))))),
      ],
    );
  }
}

// ----------------------------------------------------------- تفاصيل التقرير
class _ReportDetail extends StatefulWidget {
  final Map<String, dynamic> report;
  final VoidCallback onEdit;
  final VoidCallback onChanged;
  final VoidCallback? onPrinted;
  const _ReportDetail(
      {required this.report,
      required this.onEdit,
      required this.onChanged,
      this.onPrinted});
  @override
  State<_ReportDetail> createState() => _ReportDetailState();
}

class _ReportDetailState extends State<_ReportDetail> {
  late Map<String, dynamic> r = Map<String, dynamic>.from(widget.report);
  bool _busy = false;

  /// طباعة التقرير وتسجيل مرة طباعة (إن تمت فعلاً) ثم تحديث الرمز في الشاشة والقائمة.
  Future<void> _printTracked({required bool thermal}) async {
    final n = await _printReportTracked(context, r, thermal: thermal);
    if (n != null && mounted) {
      setState(() => r['r_prints'] = n);
      widget.onPrinted?.call();
    }
  }

  Future<void> _run(Future<void> Function() job) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _setStatus(String s) => _run(() async {
        await _sb.rpc('returns_report_set_status',
            params: {'p_id': r['r_id'], 'p_status': s});
        setState(() => r['r_status'] = s);
        if (mounted) toastOf(context, 'تم تحديث حالة الاستلام');
      });

  Future<void> _toggleWa(bool on) async {
    if (!on) {
      await _run(() async {
        await _sb.rpc('returns_report_set_wa',
            params: {'p_id': r['r_id'], 'p_wa': false, 'p_date': null});
        setState(() {
          r['r_wa'] = false;
          r['r_wa_date'] = null;
        });
      });
      return;
    }
    final day = await _askWaDate(context, _parseDay(r['r_wa_date']) ?? DateTime.now());
    if (day == null) return;
    await _run(() async {
      await _sb.rpc('returns_report_set_wa',
          params: {'p_id': r['r_id'], 'p_wa': true, 'p_date': _isoDay(day)});
      setState(() {
        r['r_wa'] = true;
        r['r_wa_date'] = _isoDay(day);
      });
    });
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(context,
        title: 'حذف التقرير',
        message: 'سيُخرج التقرير رقم ${r['r_no']} من القوائم ويظهر في الأرشيف فقط.',
        confirmText: 'حذف',
        confirmColor: const Color(0xFFB91C1C));
    if (!ok) return;
    await _run(() async {
      await _sb.rpc('returns_report_delete', params: {'p_id': r['r_id']});
      widget.onChanged();
    });
  }

  Widget _row(String k, String v) {
    if (v.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
              width: 92,
              child: Text(k,
                  style: const TextStyle(
                      fontSize: 12.5, color: Color(0xFF8A93A0)))),
          Expanded(
              child: Text(v,
                  style: const TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.4))),
        ],
      ),
    );
  }

  Widget _row2(String k1, String v1, String k2, String v2) {
    if (v1.trim().isEmpty && v2.trim().isEmpty) return const SizedBox.shrink();
    Widget cell(String k, String v) => Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$k: ',
                style: const TextStyle(fontSize: 12.5, color: Color(0xFF8A93A0))),
            Expanded(
                child: Text(v.trim().isEmpty ? '-' : v,
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.4))),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [cell(k1, v1), const SizedBox(width: 8), cell(k2, v2)]),
    );
  }

  bool get _canResp =>
      (can('returns_process') || can('returns_edit')) && r['r_deleted'] != true;

  /// حالة الاستلام من العميل + الرد على العميل (بنفس الصف) + تفاصيل الرد
  Widget _custBlock() {
    final st = '${r['r_status'] ?? ''}';
    final rk = '${r['r_resp'] ?? ''}';
    final detail = <String>[];
    if (rk == 'approved' || rk == 'approved_coop') {
      if (r['r_resp_amount'] != null) {
        detail.add('مبلغ الاعتماد: ${formatAmount(toNum(r['r_resp_amount']))}');
      }
      if ('${r['r_resp_inv'] ?? ''}'.isNotEmpty) {
        detail.add('فاتورة المرتجع: ${r['r_resp_inv']}');
      }
      final d = _parseDay(r['r_resp_date']);
      if (d != null) detail.add('بتاريخ: ${_fmtDay(d)}');
    } else if (rk == 'rejected' && '${r['r_resp_reason'] ?? ''}'.isNotEmpty) {
      detail.add('سبب الرفض: ${r['r_resp_reason']}');
    }
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE5E7EB))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('الاستلام: ',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF8A93A0))),
          if (st.isNotEmpty)
            _miniChip(_statusLabels[st] ?? st, _statusColors[st] ?? brandGold)
          else
            const Text('-'),
        ]),
        for (final t in detail)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(t,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          ),
        if (_canResp && (rk.isNotEmpty || !_noRespNeeded(r)))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _busy ? null : _editResp,
              icon: const Icon(Icons.reply, size: 18),
              label: Text(rk.isEmpty ? 'الرد على العميل' : 'تعديل الرد'),
            ),
          ),
      ]),
    );
  }

  Future<void> _editResp() async {
    final res = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _CustRespDialog(report: r),
    );
    if (res == null) return;
    await _run(() async {
      await _sb.rpc('returns_report_cust_resp', params: {
        'p_id': r['r_id'],
        'p_kind': res['kind'],
        'p_amount': res['amount'],
        'p_inv': res['inv'],
        'p_date': res['date'],
        'p_reason': res['reason'],
      });
      setState(() {
        r['r_resp'] = res['kind'];
        r['r_resp_amount'] = res['amount'];
        r['r_resp_inv'] = res['inv'];
        r['r_resp_date'] = res['date'];
        r['r_resp_reason'] = res['reason'];
      });
      widget.onChanged();
      if (mounted) toastOf(context, 'تم حفظ الرد على العميل');
    });
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = can('returns_edit') && r['r_deleted'] != true;
    final canDelete = can('returns_delete') && r['r_deleted'] != true;
    final hasCust = '${r['r_customer'] ?? ''}'.isNotEmpty;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            18, 16, 18, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('تقرير مرتجع ${r['r_no']}',
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w900)),
                      _stageChip('${r['r_stage']}'),
                      if (r['r_prints'] != null) _printBadge(r['r_prints']),
                      if (hasCust && '${r['r_resp'] ?? ''}'.isNotEmpty)
                        Text('الرد: ${_respNames['${r['r_resp']}'] ?? ''}',
                            style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: _respColors['${r['r_resp']}'] ??
                                    brandGold))
                      else if (hasCust && !_noRespNeeded(r))
                        const Text('الرد: لم يتم',
                            style: TextStyle(
                                fontSize: 10.5, color: Color(0xFF8A93A0))),
                    ]),
              ),
              if (r['r_dispatch_no'] != null)
                Container(
                  margin: const EdgeInsetsDirectional.only(end: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8)),
                  child: Text('${r['r_dispatch_no']}',
                      style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF64748B))),
                ),
              Text(_fmtDate(r['r_at']),
                  style: const TextStyle(
                      fontSize: 11.5, color: Color(0xFF8A93A0))),
              IconButton(
                tooltip: 'إغلاق',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ]),
            const Divider(height: 20),
            _row(
                'المورد',
                '${r['r_supplier']}'
                '${'${r['r_supplier_code'] ?? ''}'.trim().isEmpty ? '' : '  •  ${r['r_supplier_code']}'}'),
            _row('رقم الصنف', '${r['r_item_no'] ?? ''}'),
            _row('المجموعة', '${r['r_group'] ?? ''}'),
            _row('الصنف', '${r['r_item']}'),
            _row('الباركود', '${r['r_barcode']}'),
            _row('الكمية', _qtyText(r['r_qty'])),
            _row('المخزن', warehouseLabel(r['r_wh'])),
            _row('العطل', '${r['r_defect']}'),
            if (hasCust) _row('العميل', '${r['r_customer']}'),
            _row('ملاحظة', '${r['r_note'] ?? ''}'),
            if ('${r['r_stage']}' == 'c' &&
                _supOutcomeText(r['r_sup_outcome']).isNotEmpty)
              _row('اعتماد المورد', _supOutcomeText(r['r_sup_outcome'])),
            if (r['r_deleted'] == true)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('هذا التقرير محذوف ويظهر في الأرشيف فقط',
                    style: TextStyle(
                        color: Colors.red.shade700,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700)),
              ),
            if (r['r_wa'] == true)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  const Icon(Icons.check_circle, size: 18, color: Color(0xFF16A34A)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                        'تم إبلاغ المورد بالعطل عبر الواتس اب'
                        '${_parseDay(r['r_wa_date']) != null ? '  •  ${_fmtDay(_parseDay(r['r_wa_date'])!)}' : ''}',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700)),
                  ),
                ]),
              ),
            if (hasCust) _custBlock(),
            if ('${r['r_by'] ?? ''}'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text('أعدّه: ${r['r_by']}',
                      style: const TextStyle(
                          fontSize: 12.5, color: Color(0xFF8A93A0))),
                ),
              ),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: brandDark, foregroundColor: brandGold),
                  onPressed: _busy
                      ? null
                      : () => _printTracked(thermal: false),
                  icon: const Icon(Icons.print),
                  label: const Text('طباعة'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _printTracked(thermal: true),
                  icon: const Icon(Icons.receipt_long),
                  label: const Text('حراري'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => runExport(context, () => shareReturnReport(r)),
                  icon: const Icon(Icons.share),
                  label: const Text('PDF'),
                ),
              ),
            ]),
            if (canEdit || canDelete) ...[
              const SizedBox(height: 8),
              Row(children: [
                if (canEdit)
                Expanded(
                  child: TextButton.icon(
                    onPressed: _busy ? null : widget.onEdit,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('تعديل'),
                  ),
                ),
                if (canDelete)
                Expanded(
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFB91C1C)),
                    onPressed: _busy ? null : _delete,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('حذف'),
                  ),
                ),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}

// ================================================================= النموذج
class ReportFormPage extends StatefulWidget {
  final Map<String, dynamic>? initial;
  final Map<String, dynamic>? presetItem;
  final Map<String, dynamic>? presetSupplier;
  const ReportFormPage(
      {super.key, this.initial, this.presetItem, this.presetSupplier});
  @override
  State<ReportFormPage> createState() => _ReportFormPageState();
}

class _ReportFormPageState extends State<ReportFormPage> {
  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _customers = [];
  Map<String, dynamic>? _supplier;
  Map<String, dynamic>? _item;
  Map<String, dynamic>? _customer;
  String? _status; // محفوظة للتقارير القديمة فقط
  bool _wa = false;
  DateTime _waDate = DateTime.now();
  DateTime _repDate = _parseDay(DateTime.now().toIso8601String())!; // تاريخ التقرير
  bool _repDateTouched = false; // لا يُرسل للسيرفر إلا إذا عدّله المستخدم
  final _qty = TextEditingController(text: '1');
  final _defect = TextEditingController();
  final _note = TextEditingController();
  final _itemQ = TextEditingController();
  final _itemFocus = FocusNode();
  final _defFocus = FocusNode();
  final _itemKey = GlobalKey();
  Timer? _t;
  Timer? _dt;
  List<Map<String, dynamic>> _itemRes = [];
  List<String> _defSugg = [];
  int _defHi = -1; // الاقتراح المحدد بالكيبورد (العطل)
  int _itemHi = -1; // الصنف المحدد بالكيبورد
  List<GlobalKey> _itemKeys = [];
  bool _itemLoading = false;
  bool _itemSearched = false;
  bool _saving = false;
  Map<String, dynamic>? _savedRow; // بعد حفظ تقرير جديد: تتحول الشاشة إلى وضع باهت
  bool _loading = true;
  bool _extrasOpen = false;

  @override
  void initState() {
    super.initState();
    final r = widget.initial;
    if (widget.presetItem != null) _item = widget.presetItem;
    if (widget.presetSupplier != null) _supplier = widget.presetSupplier;
    if (r != null) {
      _supplier = {
        'x_id': r['r_supplier_id'],
        'x_name': r['r_supplier'],
        'x_code': r['r_supplier_code'],
        'x_currency': r['r_currency'],
      };
      _item = {
        'i_no': r['r_item_no'],
        'i_name': r['r_item'],
        'i_barcode': r['r_barcode'],
        'i_group': r['r_group'],
      };
      _qty.text = _qtyText(r['r_qty']);
      _defect.text = '${r['r_defect']}';
      _note.text = '${r['r_note'] ?? ''}';
      _wa = r['r_wa'] == true;
      final at = DateTime.tryParse('${r['r_at']}')?.toLocal();
      if (at != null) _repDate = DateTime(at.year, at.month, at.day);
      _waDate = _parseDay(r['r_wa_date']) ?? DateTime.now();
      if (r['r_customer_id'] != null) {
        _customer = {'x_id': r['r_customer_id'], 'x_name': r['r_customer']};
        final s = '${r['r_status'] ?? ''}';
        _status = s.isEmpty ? null : s;
      }
      _extrasOpen = _customer != null || _note.text.isNotEmpty || _wa;
    }
    _defFocus.addListener(() {
      if (mounted) setState(() {});
    });
    _loadLists();
  }

  @override
  void dispose() {
    _t?.cancel();
    _dt?.cancel();
    _qty.dispose();
    _defect.dispose();
    _note.dispose();
    _itemQ.dispose();
    _itemFocus.dispose();
    _defFocus.dispose();
    super.dispose();
  }

  Future<void> _loadLists() async {
    try {
      _suppliers = await _scoped(
          _rows(await _sb.rpc('returns_party_list', params: {'p_kind': 'supplier'})),
          'x_id');
      _customers =
          _rows(await _sb.rpc('returns_party_list', params: {'p_kind': 'customer'}));
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<Map<String, dynamic>?> _pickParty(
      String title, List<Map<String, dynamic>> rows,
      {bool addCustomer = false}) {
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) =>
          _PickerSheet(title: title, rows: rows, allowAddCustomer: addCustomer),
    );
  }

  // ---- البحث عن صنف داخل نفس الصفحة (الحقل ثابت والنتائج تحته)
  void _onItemChanged(String v) {
    _t?.cancel();
    if (v.trim().isEmpty) {
      setState(() {
        _itemRes = [];
        _itemSearched = false;
      });
      return;
    }
    if (_itemRes.isEmpty && !_itemSearched) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _itemKey.currentContext;
        if (c != null) {
          Scrollable.ensureVisible(c,
              duration: const Duration(milliseconds: 250), alignment: 0.0);
        }
      });
    }
    setState(() {});
    _t = Timer(const Duration(milliseconds: 300), () => _searchItem(v.trim()));
  }

  Future<void> _searchItem(String q) async {
    if (mounted) setState(() => _itemLoading = true);
    try {
      final rows =
          _rows(await _sb.rpc('items_search', params: {'p_q': q, 'p_limit': 40}));
      if (_itemQ.text.trim() == q) {
        _itemRes =
            rows.where((r) => !'${r['i_type'] ?? ''}'.contains('خدم')).toList();
        _itemHi = -1;
        _itemKeys = List.generate(_itemRes.length, (_) => GlobalKey());
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _itemLoading = false;
        _itemSearched = true;
      });
    }
  }

  void _chooseItem(Map<String, dynamic> it) {
    FocusScope.of(context).unfocus();
    setState(() {
      _item = it;
      _itemQ.clear();
      _itemRes = [];
      _itemSearched = false;
    });
  }

  void _clearItem() {
    setState(() => _item = null);
    WidgetsBinding.instance.addPostFrameCallback((_) => _itemFocus.requestFocus());
  }

  // ---- العطل: قائمة منسدلة من الأعطال المحفوظة سابقًا حسب ما يُكتب
  void _onDefectChanged(String v) {
    _dt?.cancel();
    final q = v.trim();
    if (q.isEmpty) {
      setState(() => _defSugg = []);
      return;
    }
    _dt = Timer(const Duration(milliseconds: 200), () async {
      try {
        final rows = _rows(await _sb
            .rpc('returns_defect_suggest', params: {'p_q': q, 'p_limit': 8}));
        final list =
            rows.map((e) => '${e['d_text']}').where((e) => e != q).toList();
        if (mounted && _defect.text.trim() == q) {
          setState(() {
            _defSugg = list;
            _defHi = -1;
          });
        }
      } catch (_) {}
    });
  }

  bool _isDown(KeyEvent e) => e is KeyDownEvent || e is KeyRepeatEvent;
  bool _isEnter(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter;

  /// الصنف: أسهم أعلى/أسفل للتنقل بين النتائج، Enter لاختيار الصنف المحدد
  KeyEventResult _onItemKey(FocusNode node, KeyEvent e) {
    if (!_isDown(e) || _itemRes.isEmpty) return KeyEventResult.ignored;
    final k = e.logicalKey;
    void go(int hi) {
      setState(() => _itemHi = hi);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (hi < 0 || hi >= _itemKeys.length) return;
        final c = _itemKeys[hi].currentContext;
        if (c != null) {
          Scrollable.ensureVisible(c,
              duration: const Duration(milliseconds: 120), alignment: 0.5);
        }
      });
    }

    if (k == LogicalKeyboardKey.arrowDown) {
      go((_itemHi + 1) % _itemRes.length);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp) {
      go(_itemHi <= 0 ? _itemRes.length - 1 : _itemHi - 1);
      return KeyEventResult.handled;
    }
    if (_isEnter(k) && _itemHi >= 0 && _itemHi < _itemRes.length) {
      _chooseItem(_itemRes[_itemHi]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// العطل: أسهم للتنقل، Enter للاختيار، Esc للإخفاء
  KeyEventResult _onDefectKey(FocusNode node, KeyEvent e) {
    if (!_isDown(e) || _defSugg.isEmpty || !_defFocus.hasFocus) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowDown) {
      setState(() => _defHi = (_defHi + 1) % _defSugg.length);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp) {
      setState(() => _defHi = _defHi <= 0 ? _defSugg.length - 1 : _defHi - 1);
      return KeyEventResult.handled;
    }
    if (_isEnter(k) && _defHi >= 0 && _defHi < _defSugg.length) {
      _pickDefect(_defSugg[_defHi]);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      setState(() {
        _defSugg = [];
        _defHi = -1;
      });
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _pickDefect(String s) {
    _defect.text = s;
    _defect.selection = TextSelection.collapsed(offset: s.length);
    setState(() {
      _defSugg = [];
      _defHi = -1;
    });
  }

  void _step(double by) {
    final v = double.tryParse(_qty.text.replaceAll(',', '.').trim()) ?? 0;
    final n = v + by;
    if (n < 1) return;
    setState(() => _qty.text = _qtyText(n));
  }

  Widget _label(String t, {bool required = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 6, top: 2),
        child: Row(children: [
          Text(t,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
          if (required)
            const Text(' *',
                style: TextStyle(
                    color: Color(0xFFB3261E), fontWeight: FontWeight.w900)),
        ]),
      );

  Widget _box({required Widget child, bool selected = false, EdgeInsets? pad}) =>
      Container(
        padding: pad ?? const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: selected ? brandGold : const Color(0xFFE5E7EB),
              width: selected ? 1.6 : 1),
        ),
        child: child,
      );

  // ---- المورد: بطاقات صغيرة أنيقة برمز المورد في دائرة
  Widget _supplierPicker() {
    if (_supplier != null) {
      final cur = _currencyLabels['${_supplier!['x_currency']}'] ??
          '${_supplier!['x_currency'] ?? ''}';
      return InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _supplier = null),
        child: _box(
          selected: true,
          pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(children: [
            _codeCircle('${_supplier!['x_code'] ?? ''}', '${_supplier!['x_name']}', 38),
            const SizedBox(width: 10),
            Expanded(
              child: Text('${_supplier!['x_name']}',
                  style: const TextStyle(
                      fontSize: 14.5, fontWeight: FontWeight.w900)),
            ),
            if (cur.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                    color: brandGoldLight, borderRadius: BorderRadius.circular(10)),
                child: Text(cur,
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: brandGoldDark)),
              ),
            const SizedBox(width: 6),
            const Icon(Icons.swap_horiz, size: 20, color: Color(0xFF9CA3AF)),
          ]),
        ),
      );
    }
    if (_suppliers.isEmpty) {
      return _box(
          child: const Text('لا يوجد موردون. أضفهم من بيانات النظام أولًا.'));
    }
    Widget card(Widget top, String name, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(left: 7),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Container(
              width: 64,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE5E7EB)),
                boxShadow: const [
                  BoxShadow(
                      color: Color(0x0F000000), blurRadius: 4, offset: Offset(0, 2)),
                ],
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  top,
                  const SizedBox(height: 4),
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 10.5, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ),
        );
    return SizedBox(
      height: 72,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          if (_suppliers.length > 8)
            card(
              Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(
                    color: brandGoldLight, shape: BoxShape.circle),
                child: const Icon(Icons.search, size: 18, color: brandGoldDark),
              ),
              'بحث',
              () async {
                final v = await _pickParty('اختر المورد', _suppliers);
                if (v != null) setState(() => _supplier = v);
              },
            ),
          for (final s in _suppliers)
            card(_codeCircle('${s['x_code'] ?? ''}', '${s['x_name']}', 34),
                '${s['x_name']}', () => setState(() => _supplier = s)),
        ],
      ),
    );
  }

  // ---- الصنف
  Widget _itemSection() {
    return Column(
      key: _itemKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label('الصنف', required: true),
        if (_item != null)
          _box(
            selected: true,
            child: Row(children: [
              const Icon(Icons.inventory_2_outlined, color: brandGoldDark),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${_item!['i_name']}',
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text('رقم ${_item!['i_no']}  •  باركود ${_item!['i_barcode'] ?? '-'}',
                        style: const TextStyle(
                            fontSize: 11.5, color: Color(0xFF5B6572))),
                  ],
                ),
              ),
              IconButton(
                  tooltip: 'تغيير الصنف',
                  icon: const Icon(Icons.close),
                  onPressed: _clearItem),
            ]),
          )
        else ...[
          Focus(
            onKeyEvent: _onItemKey,
            child: TextField(
            controller: _itemQ,
            focusNode: _itemFocus,
            onChanged: _onItemChanged,
            decoration: InputDecoration(
              hintText: 'باركود، رقم الصنف، أو جزء من الاسم',
              hintStyle: _hintStyle,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _itemQ.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _itemQ.clear();
                        _onItemChanged('');
                      }),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          ),
          if (_itemQ.text.trim().isNotEmpty) ...[
            if (_itemLoading) const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 6),
            if (_itemSearched && _itemRes.isEmpty && !_itemLoading)
              const Padding(
                  padding: EdgeInsets.all(14),
                  child: Center(child: Text('لا توجد أصناف مطابقة')))
            else if (_itemRes.isNotEmpty)
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < _itemRes.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      InkWell(
                        key: i < _itemKeys.length ? _itemKeys[i] : null,
                        onTap: () => _chooseItem(_itemRes[i]),
                        child: Container(
                          color: i == _itemHi ? const Color(0xFFFFF1C9) : null,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          child: Row(children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${_itemRes[i]['i_name']}',
                                      style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 2),
                                  Text(
                                      'رقم ${_itemRes[i]['i_no']}  •  باركود ${_itemRes[i]['i_barcode'] ?? '-'}',
                                      style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Color(0xFF8A93A0))),
                                ],
                              ),
                            ),
                            const Icon(Icons.add_circle_outline,
                                color: brandGoldDark),
                          ]),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ],
      ],
    );
  }

  // ---- الكمية + تاريخ التقرير في صف واحد (لتقليل طول الصفحة)
  Widget _qtySection() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 11,
          child: Column(
            children: [
              _label('الكمية', required: true),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton.filledTonal(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _step(-1),
                      icon: const Icon(Icons.remove)),
                  const SizedBox(width: 4),
                  SizedBox(
                    width: 58,
                    child: TextField(
                      controller: _qty,
                      textAlign: TextAlign.center,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12))),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _step(1),
                      icon: const Icon(Icons.add)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 9,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _label('تاريخ التقرير'),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () async {
                  final v = await pickDayQuick(
                    context: context,
                    initialDate: _repDate,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (v != null) {
                    setState(() {
                      _repDate = DateTime(v.year, v.month, v.day);
                      _repDateTouched = true;
                    });
                  }
                },
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: Row(children: [
                    const Icon(Icons.event_outlined,
                        size: 18, color: brandGoldDark),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(_fmtDay(_repDate),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: brandDark)),
                    ),
                  ]),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---- العطل
  Widget _defectSection() {
    final showSugg = _defFocus.hasFocus && _defSugg.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label('العطل', required: true),
        Focus(
          onKeyEvent: _onDefectKey,
          child: TextField(
            controller: _defect,
            focusNode: _defFocus,
            textInputAction: TextInputAction.done,
            onChanged: _onDefectChanged,
            decoration: InputDecoration(
              hintText: 'اكتب وصف العطل',
              hintStyle: _hintStyle,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
        ),
        // TextFieldTapRegion: النقر على القائمة (ماوس/كمبيوتر) لا يُفقد الحقل التركيز فتختفي القائمة قبل الاختيار
        if (showSugg)
          TextFieldTapRegion(
            child: Container(
            margin: const EdgeInsets.only(top: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE5E7EB)),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 3)),
              ],
            ),
            child: Column(
              children: [
                for (var i = 0; i < _defSugg.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  InkWell(
                    onTap: () => _pickDefect(_defSugg[i]),
                    child: Container(
                      color: i == _defHi ? const Color(0xFFFFF1C9) : null,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      child: Row(children: [
                        const Icon(Icons.history, size: 16, color: Color(0xFF9CA3AF)),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(_defSugg[i],
                                style: const TextStyle(fontSize: 13.5))),
                      ]),
                    ),
                  ),
                ],
              ],
            ),
            ),
          ),
      ],
    );
  }

  Widget _customerSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label('اسم العميل'),
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            final v = await _pickParty('اختر العميل', _customers, addCustomer: true);
            if (v != null) {
              setState(() => _customer = v);
              if (_customers.every((c) => c['x_id'] != v['x_id'])) {
                _customers.add(v);
              }
            }
          },
          child: _box(
            selected: _customer != null,
            pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(children: [
              const Icon(Icons.person_outline, color: brandGoldDark),
              const SizedBox(width: 10),
              Expanded(
                child: _customer == null
                    ? const Text('اختياري: إن كان الصنف مردودًا من عميل',
                        style: _hintStyle)
                    : Text('${_customer!['x_name']}',
                        style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: brandDark)),
              ),
              if (_customer != null)
                InkWell(
                  onTap: () => setState(() {
                    _customer = null;
                    _status = null;
                  }),
                  child: const Padding(
                      padding: EdgeInsets.all(4), child: Icon(Icons.close, size: 18)),
                )
              else
                const Icon(Icons.chevron_left, color: Color(0xFF9CA3AF)),
            ]),
          ),
        ),
        if (_customer != null) ...[
          const SizedBox(height: 10),
          _label('حالة الاستلام من العميل', required: true),
          Row(
            children: [
              for (final e in _statusLabels.entries)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() => _status = e.key),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _status == e.key
                              ? (_statusColors[e.key] ?? brandDark).withOpacity(0.14)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: _status == e.key
                                  ? (_statusColors[e.key] ?? brandDark)
                                  : const Color(0xFFE5E7EB),
                              width: _status == e.key ? 1.5 : 1),
                        ),
                        child: Text(e.value,
                            maxLines: 1,
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: _status == e.key
                                    ? FontWeight.w900
                                    : FontWeight.w600,
                                color: _status == e.key
                                    ? (_statusColors[e.key] ?? brandDark)
                                    : const Color(0xFF5B6572))),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _waSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          dense: true,
          value: _wa,
          activeColor: brandDark,
          title: const Text('تم إبلاغ المورد بالعطل عبر الواتس اب',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
          onChanged: (v) => setState(() {
            _wa = v == true;
            if (_wa) _waDate = DateTime.now();
          }),
        ),
        if (_wa)
          Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Row(children: [
              const Icon(Icons.event_outlined, size: 18, color: brandGoldDark),
              const SizedBox(width: 8),
              const Text('تاريخ الإبلاغ:',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF8A93A0))),
              const SizedBox(width: 6),
              Text(_fmtDay(_waDate),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w800, color: brandDark)),
              const Spacer(),
              IconButton(
                tooltip: 'تعديل التاريخ',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.edit_calendar_outlined,
                    size: 20, color: brandGoldDark),
                onPressed: () async {
                  final v = await pickDayQuick(
                    context: context,
                    initialDate: _waDate,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (v != null) setState(() => _waDate = v);
                },
              ),
            ]),
          ),
      ],
    );
  }

  Widget _noteField() => TextField(
        controller: _note,
        decoration: InputDecoration(
            hintText: 'ملاحظة (اختياري)',
            hintStyle: _hintStyle,
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
      );

  Future<void> _save() async {
    if (_saving) return;
    if (_supplier == null) {
      toastOf(context, 'اختر المورد', error: true);
      return;
    }
    if (_item == null) {
      toastOf(context, 'اختر الصنف', error: true);
      return;
    }
    final qty = double.tryParse(_qty.text.replaceAll(',', '.').trim());
    if (qty == null || qty <= 0) {
      toastOf(context, 'اكتب كمية صحيحة', error: true);
      return;
    }
    final defect = _defect.text.trim();
    if (defect.isEmpty) {
      toastOf(context, 'اكتب العطل', error: true);
      return;
    }
    if (_customer != null && _status == null) {
      toastOf(context, 'اختر حالة الاستلام من العميل', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final res = await _sb.rpc('returns_report_save', params: {
        'p_id': widget.initial?['r_id'],
        'p_supplier': _supplier!['x_id'],
        'p_item_no': _item!['i_no'],
        'p_qty': qty,
        'p_defect': defect,
        'p_customer': _customer?['x_id'],
        'p_cust_status': _customer == null ? null : _status,
        'p_note': _note.text.trim(),
        'p_wa': _wa,
        'p_wa_date': _wa ? _isoDay(_waDate) : null,
        if (_repDateTouched) 'p_date': _isoDay(_repDate),
      });
      final saved = _rows(res).first;
      final no = saved['o_no'];
      notifyChanged();
      if (!mounted) return;
      if (widget.initial != null) {
        toastOf(context, 'تم حفظ التقرير #$no');
        Navigator.of(context).pop(true);
        return;
      }
      setState(() {
        _savedRow = saved;
        _saving = false;
      });
      // الرسالة الخضراء أعلى الصفحة تكفي (أُزيلت رسالة الأسفل المكررة)
      return;
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _printSaved() async {
    final id = _savedRow?['o_id'];
    if (id == null) return;
    var list = <Map<String, dynamic>>[];
    await runExport(context, () async {
      list = await _metaRows(_sb.rpc('returns_reports_list', params: {'p_id': id}));
      if (list.isEmpty) throw 'تعذّر تحميل التقرير للطباعة';
    });
    if (list.isEmpty || !mounted) return;
    await _printReportTracked(context, list.first, thermal: true);
  }

  /// تقرير جديد مع الاحتفاظ باسم المورد
  void _newKeepingSupplier() {
    Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => ReportFormPage(presetSupplier: _supplier)));
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.initial != null;
    final done = _savedRow != null;
    Widget k(String key, Widget w) => KeyedSubtree(key: ValueKey(key), child: w);
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: brandDark,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        leading: BackButton(onPressed: () => Navigator.of(context).pop(done)),
        title: Text(editing ? 'تعديل التقرير' : 'تقرير مرتجع جديد',
            style: const TextStyle(
                fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(14),
              children: [
                if (done)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDCFCE7),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(children: [
                      const Icon(Icons.check_circle, color: Color(0xFF15803D)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('تم حفظ التقرير رقم ${_savedRow!['o_no']}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF166534))),
                      ),
                    ]),
                  ),
                Opacity(
                  opacity: done ? 0.45 : 1,
                  child: IgnorePointer(
                    ignoring: done,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                k('sup', Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [_label('المورد', required: true), _supplierPicker()],
                )),
                const SizedBox(height: 12),
                k('item', _itemSection()),
                const SizedBox(height: 12),
                k('qty', _qtySection()),
                const SizedBox(height: 12),
                k('def', _defectSection()),
                const SizedBox(height: 12),
                k('cust', _customerSection()),
                const SizedBox(height: 8),
                k('wa', _waSection()),
                const SizedBox(height: 4),
                k('note', _noteField()),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                if (done)
                  Row(children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF2A3136),
                          foregroundColor: brandGold,
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: _printSaved,
                        icon: const Icon(Icons.print_outlined, size: 20),
                        label: const Text('طباعة حراري',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: brandGold,
                          foregroundColor: brandDark,
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: _newKeepingSupplier,
                        icon: const Icon(Icons.add_circle_outline, size: 20),
                        label: const Text('جديد',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ])
                else
                k('save', Center(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF2A3136),
                      foregroundColor: brandGold,
                      elevation: 0,
                      minimumSize: const Size(170, 44),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: brandGold))
                        : const Icon(Icons.check_circle_outline, size: 20),
                    label: Text(editing ? 'حفظ التعديل' : 'حفظ التقرير',
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w800)),
                  ),
                )),
                const SizedBox(height: 40),
              ],
            ),
    );
  }
}

/// نافذة إضافة عميل جديد سريعًا (الاسم + رقم الجوال).
Future<Map<String, dynamic>?> _addCustomerDialog(BuildContext context, String name) async {
  final n = TextEditingController(text: name);
  final ph = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('عميل جديد'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: n,
              decoration: const InputDecoration(labelText: 'اسم العميل')),
          TextField(
              controller: ph,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                  labelText: 'رقم الجوال (للواتس اب)، اختياري')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    ),
  );
  final nm = n.text.trim();
  final phone = ph.text.trim();
  n.dispose();
  ph.dispose();
  if (ok != true || nm.isEmpty) return null;
  try {
    final id = await _sb.rpc('returns_party_save', params: {
      'p_kind': 'customer',
      'p_id': null,
      'p_code': null,
      'p_name': nm,
      'p_currency': null,
      'p_phone': phone,
      'p_note': null,
      'p_active': true,
    });
    notifyChanged();
    return {'x_id': id, 'x_name': nm, 'x_phone': phone, 'x_code': null};
  } catch (e) {
    if (context.mounted) toastOf(context, arabicError(e), error: true);
    return null;
  }
}

/// تحويل رقم جوال محلي إلى صيغة دولية لواتس اب (اليمن 967 افتراضيًا).
String _waNumber(String raw) {
  var p = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (p.startsWith('00')) p = p.substring(2);
  if (p.startsWith('0')) p = p.substring(1);
  if (p.length == 9 && p.startsWith('7')) p = '967$p';
  return p;
}

// ------------------------------------------------- اختيار مورد/عميل من قائمة
class _PickerSheet extends StatefulWidget {
  final String title;
  final List<Map<String, dynamic>> rows;
  final bool allowAddCustomer;
  const _PickerSheet(
      {required this.title, required this.rows, this.allowAddCustomer = false});
  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim();
    final list = widget.rows.where((r) {
      if (q.isEmpty) return true;
      return '${r['x_name']} ${r['x_code']}'.contains(q);
    }).toList();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.7,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Text(widget.title,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w900)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: TextField(
                  autofocus: true,
                  onChanged: (v) => setState(() => _q = v),
                  decoration: InputDecoration(
                    hintText: 'بحث بالاسم أو الرمز',
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    filled: true,
                    fillColor: brandBg,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none),
                  ),
                ),
              ),
              if (widget.allowAddCustomer && can('returns_lists') && q.isNotEmpty)
                ListTile(
                  leading: const CircleAvatar(
                      backgroundColor: brandDark,
                      child: Icon(Icons.person_add_alt_1, color: brandGold)),
                  title: Text('إضافة «$q» كعميل جديد',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  onTap: () async {
                    final row = await _addCustomerDialog(context, q);
                    if (row != null && context.mounted) Navigator.pop(context, row);
                  },
                ),
              Expanded(
                child: list.isEmpty
                    ? const Center(
                        child: Text('لا توجد نتائج مطابقة'))
                    : ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (c, i) {
                          final r = list[i];
                          final code = '${r['x_code'] ?? ''}';
                          return ListTile(
                            leading: code.isEmpty
                                ? const CircleAvatar(
                                    backgroundColor: brandGoldLight,
                                    child: Icon(Icons.person_outline,
                                        color: brandGoldDark))
                                : _codeCircle(code, '${r['x_name']}', 42),
                            title: Text('${r['x_name']}'),
                            onTap: () => Navigator.pop(context, r),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ======================================================== الموردون / العملاء
class _PartiesTab extends StatefulWidget {
  final String kind; // supplier | customer
  const _PartiesTab({required this.kind});
  @override
  State<_PartiesTab> createState() => _PartiesTabState();
}

class _PartiesTabState extends State<_PartiesTab> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  Object? _err;
  bool get _isSup => widget.kind == 'supplier';
  bool _srvCanLink = false; // يؤكده الخادم (مدير/نائب أو صاحب صلاحية الربط)
  final ValueNotifier<int> _linksRefresh = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _load();
    _checkLink();
  }

  @override
  void dispose() {
    _linksRefresh.dispose();
    super.dispose();
  }

  Future<void> _checkLink() async {
    if (widget.kind != 'supplier') return;
    try {
      final v = await _sb.rpc('sup_link_can_edit');
      if (mounted && v == true) setState(() => _srvCanLink = true);
    } catch (_) {}
  }

  Future<void> _load() async {
    try {
      final all = _rows(await _sb.rpc('returns_party_list',
          params: {'p_kind': widget.kind, 'p_all': true}));
      _items = widget.kind == 'supplier' ? await _scoped(all, 'x_id') : all;
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<Set<String>?> _pickUsersDialog({
    required String title,
    required List<Map<String, dynamic>> people,
    required Set<String> initialSelected,
    String confirmLabel = 'حفظ',
  }) async {
    final sel = Set<String>.from(initialSelected);
    final sorted = List<Map<String, dynamic>>.from(people)
      ..sort((a, b) {
        final aLinked = initialSelected.contains('${a['s_id']}') ? 0 : 1;
        final bLinked = initialSelected.contains('${b['s_id']}') ? 0 : 1;
        if (aLinked != bLinked) return aLinked.compareTo(bLinked);
        return '${a['s_name'] ?? ''}'.compareTo('${b['s_name'] ?? ''}');
      });
    var filter = '';
    return showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final visible = [
            for (final p in sorted)
              if (filter.isEmpty || '${p['s_name'] ?? ''}'.contains(filter)) p
          ];
          return AlertDialog(
            title: Text(title,
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w900)),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                      'المستخدم المرتبط بمورد يرى بيانات مورّديه فقط. المستخدمون المرتبطون يظهرون في أول القائمة.',
                      style:
                          TextStyle(fontSize: 11.5, color: Color(0xFF6B7280))),
                  const SizedBox(height: 6),
                  TextField(
                    onChanged: (v) => setS(() => filter = v.trim()),
                    decoration: const InputDecoration(
                        isDense: true,
                        prefixIcon: Icon(Icons.search, size: 20),
                        hintText: 'بحث بالاسم'),
                  ),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => setS(() {
                          for (final p in visible) {
                            sel.add('${p['s_id']}');
                          }
                        }),
                        child: const Text('تحديد الكل',
                            style: TextStyle(fontSize: 12.5)),
                      ),
                      TextButton(
                        onPressed: () => setS(() {
                          for (final p in visible) {
                            sel.remove('${p['s_id']}');
                          }
                        }),
                        child: const Text('إلغاء التحديد',
                            style: TextStyle(fontSize: 12.5)),
                      ),
                    ],
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final p in visible)
                          CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: sel.contains('${p['s_id']}'),
                            title: Row(
                              children: [
                                Expanded(child: Text('${p['s_name']}')),
                                if (sel.contains('${p['s_id']}'))
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: brandGoldLight,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Text('مرتبط',
                                        style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: brandGoldDark)),
                                  ),
                              ],
                            ),
                            onChanged: (v) => setS(() {
                              if (v == true) {
                                sel.add('${p['s_id']}');
                              } else {
                                sel.remove('${p['s_id']}');
                              }
                            }),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('تراجع')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, sel),
                  child: Text('$confirmLabel (${sel.length})')),
            ],
          );
        },
      ),
    );
  }

  Future<void> _edit([Map<String, dynamic>? it]) async {
    final nameC = TextEditingController(text: it == null ? '' : '${it['x_name']}');
    final codeC = TextEditingController(text: it == null ? '' : '${it['x_code']}');
    final phoneC = TextEditingController(text: it == null ? '' : '${it['x_phone']}');
    final noteC = TextEditingController(text: it == null ? '' : '${it['x_note']}');
    var cur = it == null || '${it['x_currency']}'.isEmpty
        ? 'YER'
        : '${it['x_currency']}';
    var active = it == null ? true : it['x_active'] == true;
    final canLinkUsers = _isSup && (can('suppliers_link') || _srvCanLink);
    List<Map<String, dynamic>>? peopleCache;
    var selectedUsers = <String>{};
    var loadedExisting = it == null;
    var linkedEdited = false;
    var loadingUsers = false;
    var dialogClosed = false;
    StateSetter? outerSetS;
    if (canLinkUsers) {
      Future<void>(() async {
        try {
          final ppl = _rows(await _sb.rpc('staff_pickable'));
          Set<String>? existing;
          if (it != null) {
            final curLinks = await _sb.rpc('sup_link_users_of',
                params: {'p_supplier': '${it['x_id']}'});
            existing = {for (final e in (curLinks as List)) '$e'};
          }
          if (!dialogClosed) {
            peopleCache = ppl;
            if (existing != null && !linkedEdited) {
              selectedUsers = existing;
              loadedExisting = true;
            }
            outerSetS?.call(() {});
          }
        } catch (_) {}
      });
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          outerSetS = setS;
          return AlertDialog(
            title: Text(it == null
                ? (_isSup ? 'مورد جديد' : 'عميل جديد')
                : (_isSup ? 'تعديل المورد' : 'تعديل العميل')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                      controller: nameC,
                      decoration: const InputDecoration(labelText: 'الاسم')),
                  if (_isSup)
                    TextField(
                        controller: codeC,
                        decoration: const InputDecoration(labelText: 'الرمز')),
                  TextField(
                      controller: phoneC,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'الهاتف (اختياري)')),
                  if (_isSup) ...[
                    const SizedBox(height: 10),
                    const Text('عملة التعامل', style: TextStyle(fontSize: 12.5)),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final e in _currencyLabels.entries)
                          ChoiceChip(
                            label: Text(e.value),
                            selected: cur == e.key,
                            onSelected: (_) => setS(() => cur = e.key),
                          ),
                      ],
                    ),
                  ],
                  TextField(
                      controller: noteC,
                      decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)')),
                  if (canLinkUsers) ...[
                    const SizedBox(height: 12),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: loadingUsers
                          ? null
                          : () async {
                              setS(() => loadingUsers = true);
                              try {
                                peopleCache ??=
                                    _rows(await _sb.rpc('staff_pickable'));
                                if (!loadedExisting && it != null) {
                                  final curLinks = await _sb.rpc(
                                      'sup_link_users_of',
                                      params: {'p_supplier': '${it['x_id']}'});
                                  selectedUsers = {
                                    for (final e in (curLinks as List)) '$e'
                                  };
                                  loadedExisting = true;
                                }
                              } catch (e) {
                                if (!dialogClosed && mounted) {
                                  toastOf(context, arabicError(e), error: true);
                                }
                                if (!dialogClosed) {
                                  setS(() => loadingUsers = false);
                                }
                                return;
                              }
                              if (!dialogClosed) {
                                setS(() => loadingUsers = false);
                              }
                              if (dialogClosed || !mounted) return;
                              final picked = await _pickUsersDialog(
                                title: nameC.text.trim().isEmpty
                                    ? 'المستخدمون المرتبطون بالمورد'
                                    : 'المستخدمون المرتبطون بـ ${nameC.text.trim()}',
                                people: peopleCache!,
                                initialSelected: selectedUsers,
                                confirmLabel: 'تحديد',
                              );
                              if (picked != null && !dialogClosed) {
                                setS(() {
                                  selectedUsers = picked;
                                  linkedEdited = true;
                                });
                              }
                            },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: brandBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selectedUsers.isNotEmpty
                                ? brandGold.withOpacity(0.7)
                                : const Color(0xFFE5E7EB),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.group_outlined,
                                color: brandGoldDark, size: 22),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('المستخدمون المرتبطون',
                                      style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                          color: brandDark)),
                                  const SizedBox(height: 2),
                                  Text(
                                    loadingUsers
                                        ? 'جاري تحميل القائمة...'
                                        : !loadedExisting
                                            ? 'اضغط لاختيار المستخدمين المرتبطين'
                                            : selectedUsers.isEmpty
                                                ? 'اضغط لتحديد المستخدمين المرتبطين'
                                                : 'تم تحديد ${selectedUsers.length} مستخدم',
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        color: selectedUsers.isNotEmpty
                                            ? brandGoldDark
                                            : const Color(0xFF6B7280),
                                        fontWeight: selectedUsers.isNotEmpty
                                            ? FontWeight.w700
                                            : FontWeight.w400),
                                  ),
                                ],
                              ),
                            ),
                            if (loadingUsers)
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            else
                              const Icon(Icons.chevron_left,
                                  color: Color(0xFF6B7280)),
                          ],
                        ),
                      ),
                    ),
                  ],
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('مفعّل', style: TextStyle(fontSize: 14)),
                    value: active,
                    onChanged: (v) => setS(() => active = v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('تراجع')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('حفظ')),
            ],
          );
        },
      ),
    ).whenComplete(() => dialogClosed = true);
    if (ok != true) return;
    try {
      final savedId = await _sb.rpc('returns_party_save', params: {
        'p_kind': widget.kind,
        'p_id': it?['x_id'],
        'p_code': codeC.text,
        'p_name': nameC.text,
        'p_currency': _isSup ? cur : '',
        'p_phone': phoneC.text,
        'p_note': noteC.text,
        'p_active': active,
      });
      final targetId = it?['x_id'] ?? savedId;
      if (canLinkUsers &&
          targetId != null &&
          (linkedEdited || (it == null && selectedUsers.isNotEmpty))) {
        await _sb.rpc('sup_link_set_users', params: {
          'p_supplier': '$targetId',
          'p_users': selectedUsers.toList(),
        });
        _supScopeAt = null;
      }
      await _load();
      if (_isSup) _linksRefresh.value++;
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  /// ربط المورد بمستخدم أو أكثر: المستخدمون المرتبطون يظهرون في أول القائمة
  Future<void> _links(Map<String, dynamic> it) async {
    final id = '${it['x_id']}';
    List<Map<String, dynamic>> people;
    Set<String> sel;
    try {
      people = _rows(await _sb.rpc('staff_pickable'));
      final cur = await _sb.rpc('sup_link_users_of', params: {'p_supplier': id});
      sel = {for (final e in (cur as List)) '$e'};
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
      return;
    }
    if (!mounted) return;
    final res = await _pickUsersDialog(
      title: 'المستخدمون المرتبطون بـ ${it['x_name']}',
      people: people,
      initialSelected: sel,
    );
    if (res == null) return;
    try {
      await _sb.rpc('sup_link_set_users',
          params: {'p_supplier': id, 'p_users': res.toList()});
      _supScopeAt = null;
      _linksRefresh.value++;
      if (mounted) toastOf(context, 'تم حفظ ارتباط المورد');
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  Future<void> _delete(Map<String, dynamic> it) async {
    final ok = await confirmDialog(context,
        title: 'حذف',
        message: 'حذف «${it['x_name']}» من القائمة؟ التقارير السابقة تبقى كما هي.',
        confirmText: 'حذف',
        confirmColor: const Color(0xFFB91C1C));
    if (!ok) return;
    try {
      await _sb.rpc('returns_party_delete',
          params: {'p_kind': widget.kind, 'p_id': it['x_id']});
      await _load();
      if (_isSup) _linksRefresh.value++;
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  Widget _buildListBody(bool manage, bool canLink) {
    final sysBottom = MediaQuery.of(context).viewPadding.bottom;
    final fabBottom = sysBottom > 20 ? 4.0 : 38.0;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: manage
          ? Padding(
              padding: EdgeInsets.only(bottom: fabBottom),
              child: FloatingActionButton.extended(
                heroTag: _isSup ? 'sup_add' : 'cust_add',
                backgroundColor: const Color(0xFF333C4A),
                foregroundColor: brandGold,
                elevation: 3,
                onPressed: () => _edit(),
                icon: const Icon(Icons.add),
                label: Text(_isSup ? 'مورد جديد' : 'عميل جديد',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            )
          : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _err != null
              ? Center(child: Text(arabicError(_err!)))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _items.isEmpty
                      ? ListView(children: const [
                          SizedBox(height: 120),
                          Center(child: Text('القائمة فارغة')),
                        ])
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 140),
                          itemCount: _items.length,
                          itemBuilder: (c, i) {
                            final it = _items[i];
                            final active = it['x_active'] == true;
                            final code = '${it['x_code'] ?? ''}';
                            final cur =
                                _currencyLabels['${it['x_currency']}'] ?? '';
                            final phone = '${it['x_phone'] ?? ''}';
                            Widget? trailing;
                            if (canLink && manage) {
                              trailing = Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 34,
                                    height: 36,
                                    child: PopupMenuButton<String>(
                                      padding: EdgeInsets.zero,
                                      onSelected: (v) {
                                        if (v == 'edit') _edit(it);
                                        if (v == 'del') _delete(it);
                                      },
                                      itemBuilder: (_) => const [
                                        PopupMenuItem(
                                            value: 'edit', child: Text('تعديل')),
                                        PopupMenuItem(
                                            value: 'del', child: Text('حذف')),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'المستخدمون المرتبطون',
                                    constraints: const BoxConstraints(
                                        minWidth: 36, minHeight: 36),
                                    padding: EdgeInsets.zero,
                                    icon: const Icon(Icons.group_outlined,
                                        color: brandGoldDark, size: 22),
                                    onPressed: () => _links(it),
                                  ),
                                ],
                              );
                            } else if (canLink) {
                              trailing = IconButton(
                                tooltip: 'المستخدمون المرتبطون',
                                icon: const Icon(Icons.group_outlined,
                                    color: brandGoldDark, size: 22),
                                onPressed: () => _links(it),
                              );
                            } else if (manage) {
                              trailing = PopupMenuButton<String>(
                                onSelected: (v) {
                                  if (v == 'edit') _edit(it);
                                  if (v == 'del') _delete(it);
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                      value: 'edit', child: Text('تعديل')),
                                  PopupMenuItem(
                                      value: 'del', child: Text('حذف')),
                                ],
                              );
                            }
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: BoxDecoration(
                                color: active
                                    ? Colors.white
                                    : const Color(0xFFF1F2F4),
                                borderRadius: BorderRadius.circular(14),
                                border:
                                    Border.all(color: const Color(0xFFE5E7EB)),
                              ),
                              child: ListTile(
                                contentPadding: canLink
                                    ? const EdgeInsetsDirectional.only(
                                        start: 14, end: 8)
                                    : null,
                                leading: _isSup
                                    ? _codeCircle(code, '${it['x_name']}', 44)
                                    : const CircleAvatar(
                                        backgroundColor: brandGoldLight,
                                        child: Icon(Icons.person_outline,
                                            color: brandGoldDark),
                                      ),
                                title: Text('${it['x_name']}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800)),
                                subtitle: Text(
                                    [
                                      if (_isSup && code.isNotEmpty)
                                        'الرمز: $code',
                                      if (_isSup && cur.isNotEmpty)
                                        'العملة: $cur',
                                      if (phone.isNotEmpty) phone,
                                      if (!active) 'غير مفعّل',
                                    ].join('  •  '),
                                    style: const TextStyle(fontSize: 12)),
                                trailing: trailing,
                                onTap: manage
                                    ? () => _edit(it)
                                    : (canLink ? () => _links(it) : null),
                              ),
                            );
                          },
                        ),
                ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final manage = can('returns_lists');
    final canLink = _isSup && (can('suppliers_link') || _srvCanLink);
    if (_isSup && canLink) {
      return BrandSegmentedTabs(
        labels: const ['الموردين', 'الربط بالموردين'],
        icons: const [Icons.local_shipping_outlined, Icons.link],
        views: [
          _buildListBody(manage, canLink),
          _SupplierUserLinksTab(refreshSignal: _linksRefresh),
        ],
      );
    }
    return _buildListBody(manage, canLink);
  }
}

/// تبويب «الربط بالموردين»: يعرض أسماء المستخدمين مع قائمة مخفية قابلة للتوسيع
/// تظهر فيها أسماء جميع الموردين وتتيح الاختيار والإلغاء للربط.
class _SupplierUserLinksTab extends StatefulWidget {
  final ValueNotifier<int> refreshSignal;
  const _SupplierUserLinksTab({required this.refreshSignal});

  @override
  State<_SupplierUserLinksTab> createState() => _SupplierUserLinksTabState();
}

class _SupplierUserLinksTabState extends State<_SupplierUserLinksTab>
    with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>> _people = [];
  List<Map<String, dynamic>> _suppliers = [];
  bool _loading = true;
  Object? _err;
  String _userFilter = '';
  final Map<String, String> _supFilters = {};
  final Set<String> _expanded = {};
  final Map<String, Set<String>> _linkedByUser = {};
  final Set<String> _loadingUsers = {};
  final Set<String> _savingUsers = {};
  final Set<String> _dirtyUsers = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    widget.refreshSignal.addListener(_onExternalChange);
    _load();
  }

  @override
  void dispose() {
    widget.refreshSignal.removeListener(_onExternalChange);
    super.dispose();
  }

  void _onExternalChange() {
    _linkedByUser.clear();
    _load();
  }

  Future<void> _load() async {
    if (mounted && _people.isEmpty) setState(() => _loading = true);
    try {
      final people = _rows(await _sb.rpc('staff_pickable'));
      final sups = _rows(await _sb.rpc('returns_party_list',
          params: {'p_kind': 'supplier', 'p_all': true}));
      _people = people;
      _suppliers = sups;
      _err = null;
      for (final uid in _expanded) {
        if (!_linkedByUser.containsKey(uid)) {
          _loadUserSuppliers(uid);
        }
      }
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadUserSuppliers(String uid) async {
    if (_loadingUsers.contains(uid)) return;
    _loadingUsers.add(uid);
    if (mounted) setState(() {});
    try {
      final cur =
          await _sb.rpc('sup_link_suppliers_of', params: {'p_user': uid});
      _linkedByUser[uid] = {for (final e in (cur as List)) '$e'};
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    } finally {
      _loadingUsers.remove(uid);
      if (mounted) setState(() {});
    }
  }

  void _toggleExpand(String uid) {
    setState(() {
      if (_expanded.contains(uid)) {
        _expanded.remove(uid);
      } else {
        _expanded.add(uid);
      }
    });
    if (_expanded.contains(uid) && !_linkedByUser.containsKey(uid)) {
      _loadUserSuppliers(uid);
    }
  }

  Future<void> _commitUser(String uid) async {
    if (_savingUsers.contains(uid)) {
      _dirtyUsers.add(uid);
      return;
    }
    _savingUsers.add(uid);
    if (mounted) setState(() {});
    try {
      do {
        _dirtyUsers.remove(uid);
        final payload = List<String>.from(_linkedByUser[uid] ?? const {});
        await _sb.rpc('sup_link_set_suppliers',
            params: {'p_user': uid, 'p_suppliers': payload});
        _supScopeAt = null;
      } while (_dirtyUsers.contains(uid) && mounted);
    } catch (e) {
      _dirtyUsers.remove(uid);
      if (mounted) toastOf(context, arabicError(e), error: true);
      await _loadUserSuppliers(uid);
    } finally {
      _savingUsers.remove(uid);
      if (mounted) setState(() {});
    }
  }

  void _toggleSupplier(String uid, String supId, bool checked) {
    final cur = Set<String>.from(_linkedByUser[uid] ?? const {});
    if (checked) {
      cur.add(supId);
    } else {
      cur.remove(supId);
    }
    setState(() => _linkedByUser[uid] = cur);
    _commitUser(uid);
  }

  void _setAllForUser(String uid, bool selectAll) {
    final next = selectAll
        ? {for (final s in _suppliers) '${s['x_id']}'}
        : <String>{};
    setState(() => _linkedByUser[uid] = next);
    _commitUser(uid);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_err != null) {
      return Center(child: Text(arabicError(_err!)));
    }
    final filteredPeople = [
      for (final p in _people)
        if (_userFilter.isEmpty ||
            '${p['s_name'] ?? ''}'.contains(_userFilter))
          p
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: TextField(
            onChanged: (v) => setState(() => _userFilter = v.trim()),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              prefixIcon: const Icon(Icons.search, size: 20),
              hintText: 'بحث عن مستخدم...',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
              ),
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              _linkedByUser.clear();
              await _load();
            },
            child: filteredPeople.isEmpty
                ? ListView(children: const [
                    SizedBox(height: 120),
                    Center(child: Text('لا يوجد مستخدمون')),
                  ])
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 90),
                    itemCount: filteredPeople.length,
                    itemBuilder: (ctx, i) {
                      final p = filteredPeople[i];
                      final uid = '${p['s_id']}';
                      final name = '${p['s_name'] ?? ''}';
                      final isOpen = _expanded.contains(uid);
                      final isUserLoading = _loadingUsers.contains(uid);
                      final isSaving = _savingUsers.contains(uid);
                      final linkedSet = _linkedByUser[uid];
                      final supFilter = _supFilters[uid] ?? '';
                      final visibleSuppliers = [
                        for (final s in _suppliers)
                          if (supFilter.isEmpty ||
                              '${s['x_name'] ?? ''}'.contains(supFilter) ||
                              '${s['x_code'] ?? ''}'.contains(supFilter))
                            s
                      ];
                      final subText = isUserLoading
                          ? 'جاري تحميل الموردين...'
                          : linkedSet == null
                              ? 'اضغط لعرض الموردين وتحديد الارتباط'
                              : linkedSet.isEmpty
                                  ? 'غير مرتبط بأي مورد'
                                  : 'مرتبط بـ ${linkedSet.length} من ${_suppliers.length} مورد';
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isOpen
                                ? brandGold.withOpacity(0.7)
                                : const Color(0xFFE5E7EB),
                          ),
                        ),
                        child: Column(
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => _toggleExpand(uid),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 11),
                                child: Row(
                                  children: [
                                    const CircleAvatar(
                                      radius: 20,
                                      backgroundColor: brandGoldLight,
                                      child: Icon(Icons.person_outline,
                                          color: brandGoldDark),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(name,
                                              style: const TextStyle(
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: brandDark)),
                                          const SizedBox(height: 2),
                                          Text(subText,
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  color: linkedSet != null &&
                                                          linkedSet.isNotEmpty
                                                      ? brandGoldDark
                                                      : const Color(0xFF6B7280),
                                                  fontWeight:
                                                      linkedSet != null &&
                                                              linkedSet
                                                                  .isNotEmpty
                                                          ? FontWeight.w700
                                                          : FontWeight.w400)),
                                        ],
                                      ),
                                    ),
                                    if (isSaving)
                                      const Padding(
                                        padding: EdgeInsets.only(left: 8),
                                        child: SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2),
                                        ),
                                      ),
                                    Icon(
                                      isOpen
                                          ? Icons.keyboard_arrow_up
                                          : Icons.keyboard_arrow_down,
                                      color: brandDark,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (isOpen) ...[
                              const Divider(height: 1, color: Color(0xFFEEF0F2)),
                              if (isUserLoading && linkedSet == null)
                                const Padding(
                                  padding: EdgeInsets.all(18),
                                  child: Center(
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2.5)),
                                )
                              else if (_suppliers.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.all(16),
                                  child: Text('لا يوجد موردون مسجّلون',
                                      style: TextStyle(
                                          fontSize: 12.5,
                                          color: Color(0xFF8A93A0))),
                                )
                              else
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                      10, 8, 10, 10),
                                  child: Column(
                                    children: [
                                      if (_suppliers.length > 6)
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(bottom: 6),
                                          child: TextField(
                                            onChanged: (v) => setState(() =>
                                                _supFilters[uid] = v.trim()),
                                            decoration: const InputDecoration(
                                              isDense: true,
                                              prefixIcon:
                                                  Icon(Icons.search, size: 18),
                                              hintText: 'بحث عن مورد...',
                                            ),
                                          ),
                                        ),
                                      Row(
                                        children: [
                                          TextButton(
                                            onPressed: () =>
                                                _setAllForUser(uid, true),
                                            child: const Text('تحديد الكل',
                                                style:
                                                    TextStyle(fontSize: 12.5)),
                                          ),
                                          TextButton(
                                            onPressed: () =>
                                                _setAllForUser(uid, false),
                                            child: const Text('إلغاء الكل',
                                                style:
                                                    TextStyle(fontSize: 12.5)),
                                          ),
                                          const Spacer(),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: brandGoldLight,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: Text(
                                              '${linkedSet?.length ?? 0} / ${_suppliers.length}',
                                              style: const TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: brandGoldDark),
                                            ),
                                          ),
                                        ],
                                      ),
                                      for (final s in visibleSuppliers)
                                        CheckboxListTile(
                                          dense: true,
                                          contentPadding: EdgeInsets.zero,
                                          controlAffinity:
                                              ListTileControlAffinity.leading,
                                          value: linkedSet
                                                  ?.contains('${s['x_id']}') ==
                                              true,
                                          title: Text('${s['x_name'] ?? ''}',
                                              style: const TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700)),
                                          subtitle: ('${s['x_code'] ?? ''}'
                                                      .isNotEmpty ||
                                                  s['x_active'] != true)
                                              ? Text(
                                                  [
                                                    if ('${s['x_code'] ?? ''}'
                                                        .isNotEmpty)
                                                      'الرمز: ${s['x_code']}',
                                                    if (s['x_active'] != true)
                                                      'غير مفعّل',
                                                  ].join('  •  '),
                                                  style: const TextStyle(
                                                      fontSize: 11),
                                                )
                                              : null,
                                          onChanged: (v) => _toggleSupplier(
                                              uid, '${s['x_id']}', v == true),
                                        ),
                                    ],
                                  ),
                                ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

/// سطر صنف مع عدد تقاريره السابقة.
Widget _itemRow(BuildContext context, Map<String, dynamic> it) {
  final n = (it['i_reports'] as num?)?.toInt() ?? 0;
  return InkWell(
    onTap: () => _showItemSheet(context, it),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFEEF0F2))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${it['i_name']}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text('رقم ${it['i_no']}  •  باركود ${it['i_barcode'] ?? '-'}',
                    style: const TextStyle(
                        fontSize: 11.5, color: Color(0xFF8A93A0))),
              ],
            ),
          ),
          if (n > 0)
            Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                  color: brandGoldLight, borderRadius: BorderRadius.circular(10)),
              child: Text('$n تقرير',
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w800, color: brandGoldDark)),
            ),
        ],
      ),
    ),
  );
}

void _showItemSheet(BuildContext context, Map<String, dynamic> it) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => _ItemSheet(item: it, parentContext: context),
  );
}

class _ItemSheet extends StatefulWidget {
  final Map<String, dynamic> item;
  final BuildContext parentContext;
  const _ItemSheet({required this.item, required this.parentContext});
  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  List<Map<String, dynamic>> _reports = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final all = await _metaRows(_sb.rpc('returns_reports_list',
          params: {'p_q': '${widget.item['i_no']}', 'p_limit': 50}));
      _reports = all.where((r) => '${r['r_item_no']}' == '${widget.item['i_no']}').toList();
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Widget _row(String k, String v) => v.trim().isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: 90,
                child: Text(k,
                    style: const TextStyle(fontSize: 12.5, color: Color(0xFF8A93A0)))),
            Expanded(
                child: Text(v,
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w700))),
          ]),
        );

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${it['i_name']}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
            const Divider(height: 18),
            _row('رقم الصنف', '${it['i_no']}'),
            _row('الباركود', '${it['i_barcode'] ?? ''}'),
            _row('الرقم الأجنبي', '${it['i_foreign'] ?? ''}'),
            _row('المجموعة', '${it['i_group'] ?? ''}'),
            _row('الفرعية', '${it['i_sub_code'] ?? ''} ${it['i_sub'] ?? ''}'),
            _row('النوع', '${it['i_type'] ?? ''}'),
            if (can('returns_create')) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: brandDark, foregroundColor: brandGold),
                onPressed: () {
                  final nav = Navigator.of(widget.parentContext);
                  Navigator.pop(context);
                  nav.push(MaterialPageRoute(
                      builder: (_) => ReportFormPage(presetItem: {
                            'i_no': it['i_no'],
                            'i_name': it['i_name'],
                            'i_barcode': it['i_barcode'],
                            'i_group': it['i_group'],
                          })));
                },
                icon: const Icon(Icons.add),
                label: const Text('تقرير مرتجع لهذا الصنف'),
              ),
            ],
            const SizedBox(height: 12),
            Text('تقاريره السابقة (${_reports.length})',
                style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            if (_loading)
              const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
            else if (_reports.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(8), child: Text('لا توجد تقارير لهذا الصنف'))
            else
              for (final r in _reports)
                _compactReport(r, () => _openDetailSheet(context, r, _load)),
          ],
        ),
      ),
    );
  }
}

// ======================================================== قاعدة الأصناف
class _CatalogPage extends StatefulWidget {
  const _CatalogPage();
  @override
  State<_CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<_CatalogPage> {
  final _q = TextEditingController();
  final _scroll = ScrollController();
  Timer? _t;
  List<Map<String, dynamic>> _groups = []; // g_no, g_name, g_sub, g_sub_name, g_count
  List<Map<String, dynamic>> _items = [];
  String? _group; // رقم المجموعة المختارة
  String? _sub; // رمز المجموعة الفرعية المختارة
  bool _loading = true;
  bool _more = false;
  bool _busyMore = false;
  Object? _err;
  static const _page = 50;

  bool get _inItems => _sub != null || _q.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _loadGroups();
    _scroll.addListener(() {
      if (_inItems &&
          _scroll.position.pixels > _scroll.position.maxScrollExtent - 200) {
        _loadMore();
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _q.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadGroups() async {
    try {
      _groups = _rows(await _sb.rpc('items_groups'));
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<List<Map<String, dynamic>>> _fetch(int offset) async {
    return _rows(await _sb.rpc('items_search_ex', params: {
      'p_q': _q.text.trim().isEmpty ? null : _q.text.trim(),
      'p_group': _group,
      'p_sub': _sub,
      'p_limit': _page,
      'p_offset': offset,
    }));
  }

  Future<void> _loadItems() async {
    setState(() => _loading = true);
    try {
      _items = await _fetch(0);
      _more = _items.length >= _page;
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadMore() async {
    if (_busyMore || !_more || _loading) return;
    _busyMore = true;
    try {
      final rows = await _fetch(_items.length);
      _items = [..._items, ...rows];
      _more = rows.length >= _page;
    } catch (_) {}
    _busyMore = false;
    if (mounted) setState(() {});
  }

  void _back() {
    if (_q.text.isNotEmpty) {
      _q.clear();
    }
    if (_sub != null) {
      setState(() => _sub = null);
    } else if (_group != null) {
      setState(() => _group = null);
    }
    if (_inItems) _loadItems();
  }

  Widget _tileRow(String title, String sub, int n, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(bottom: BorderSide(color: Color(0xFFEEF0F2))),
        ),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w800)),
                if (sub.isNotEmpty)
                  Text(sub,
                      style: const TextStyle(
                          fontSize: 11.5, color: Color(0xFF8A93A0))),
              ],
            ),
          ),
          Text('$n',
              style: const TextStyle(
                  fontWeight: FontWeight.w800, color: brandGoldDark)),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_left, color: Color(0xFF9CA3AF)),
        ]),
      ),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_err != null) return Center(child: Text(arabicError(_err!)));
    if (_inItems) {
      if (_items.isEmpty) return const Center(child: Text('لا توجد أصناف'));
      return ListView.builder(
        controller: _scroll,
        itemCount: _items.length + (_more ? 1 : 0),
        itemBuilder: (c, i) => i >= _items.length
            ? const Padding(
                padding: EdgeInsets.all(12),
                child: Center(
                    child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2))),
              )
            : _itemRow(context, _items[i]),
      );
    }
    if (_group == null) {
      final byGroup = <String, Map<String, dynamic>>{};
      for (final g in _groups) {
        final k = '${g['g_no']}';
        final cur = byGroup[k];
        if (cur == null) {
          byGroup[k] = {
            'no': k,
            'name': '${g['g_name'] ?? ''}',
            'n': (g['g_count'] as num).toInt(),
          };
        } else {
          cur['n'] = (cur['n'] as int) + (g['g_count'] as num).toInt();
        }
      }
      return ListView(
        children: [
          for (final g in byGroup.values)
            _tileRow('${g['no']}  ${g['name']}', '', g['n'] as int, () {
              setState(() => _group = '${g['no']}');
            }),
        ],
      );
    }
    final subs = _groups.where((g) => '${g['g_no']}' == _group).toList();
    return ListView(
      children: [
        for (final s in subs)
          _tileRow('${s['g_sub']}', '${s['g_sub_name'] ?? ''}',
              (s['g_count'] as num).toInt(), () {
            setState(() => _sub = '${s['g_sub']}');
            _loadItems();
          }),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final canBack = _group != null || _sub != null || _q.text.isNotEmpty;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(children: [
            if (canBack)
              IconButton(
                  tooltip: 'رجوع',
                  onPressed: _back,
                  icon: const Icon(Icons.arrow_forward)),
            Expanded(
              child: TextField(
                controller: _q,
                onChanged: (_) {
                  _t?.cancel();
                  _t = Timer(const Duration(milliseconds: 350), () {
                    if (_q.text.trim().isEmpty && _sub == null) {
                      setState(() => _items = []);
                    } else {
                      _loadItems();
                    }
                  });
                  setState(() {});
                },
                decoration: InputDecoration(
                  hintText: _group == null
                      ? 'ابحث في كل الأصناف...'
                      : 'ابحث داخل المجموعة...',
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: Colors.white,
                  isDense: true,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none),
                ),
              ),
            ),
          ]),
        ),
        Expanded(child: _body()),
      ],
    );
  }
}

/// اختصارات للصفحة الرئيسية.
Future<void> openNewReturnReport(BuildContext context) async {
  await Navigator.of(context)
      .push<bool>(MaterialPageRoute(builder: (_) => const ReportFormPage()));
}

Future<void> openItemsSearch(BuildContext context) async {
  await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => const _SubPage(
          title: 'التقارير والأرشيف',
          child: _ReportsPage(focusSearch: true))));
}


// ================================================================ الرد على العميل
class _CustRespDialog extends StatefulWidget {
  final Map<String, dynamic> report;
  const _CustRespDialog({required this.report});
  @override
  State<_CustRespDialog> createState() => _CustRespDialogState();
}

class _CustRespDialogState extends State<_CustRespDialog> {
  String? _kind;
  final _amount = TextEditingController();
  final _inv = TextEditingController();
  final _reason = TextEditingController();
  DateTime _date = DateTime.now();
  String? _err;

  @override
  void initState() {
    super.initState();
    final r = widget.report;
    final k = '${r['r_resp'] ?? ''}';
    _kind = k.isEmpty ? null : k;
    if (r['r_resp_amount'] != null) {
      _amount.text = formatAmount(toNum(r['r_resp_amount'])).replaceAll(',', '');
    }
    _inv.text = '${r['r_resp_inv'] ?? ''}';
    _reason.text = '${r['r_resp_reason'] ?? ''}';
    _date = _parseDay(r['r_resp_date']) ?? DateTime.now();
  }

  @override
  void dispose() {
    _amount.dispose();
    _inv.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _save() {
    final k = _kind;
    if (k == null) {
      setState(() => _err = 'اختر حالة الرد');
      return;
    }
    if (k == 'rejected') {
      if (_reason.text.trim().isEmpty) {
        setState(() => _err = 'أدخل سبب الرفض');
        return;
      }
      Navigator.pop(context, {
        'kind': k, 'amount': null, 'inv': null, 'date': null,
        'reason': _reason.text.trim(),
      });
      return;
    }
    if (k == 'replaced') {
      // التبديل: لا مبلغ ولا فاتورة مرتجع
      Navigator.pop(context, {
        'kind': k, 'amount': null, 'inv': null, 'date': null, 'reason': null,
      });
      return;
    }
    final a = double.tryParse(_amount.text.replaceAll(',', '').trim());
    if (a == null || a <= 0) {
      setState(() => _err = 'أدخل مبلغ الاعتماد');
      return;
    }
    Navigator.pop(context, {
      'kind': k, 'amount': a, 'inv': _inv.text.trim(),
      'date': _isoDay(_date), 'reason': null,
    });
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration dec(String l) => InputDecoration(
        labelText: l, isDense: true, border: const OutlineInputBorder());
    return AlertDialog(
      title: const Text('الرد على العميل'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Wrap(spacing: 6, children: [
            for (final e in _respNames.entries)
              ChoiceChip(
                label: Text(e.value, style: const TextStyle(fontSize: 12)),
                selected: _kind == e.key,
                selectedColor: (_respColors[e.key] ?? brandGold).withOpacity(0.28),
                onSelected: (_) => setState(() {
                  _kind = e.key;
                  _err = null;
                }),
              ),
          ]),
          const SizedBox(height: 10),
          if (_kind == 'rejected')
            TextField(
                controller: _reason, maxLines: 2, decoration: dec('سبب الرفض'))
          else if (_kind != null && _kind != 'replaced') ...[
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: dec('مبلغ الاعتماد'),
            ),
            const SizedBox(height: 8),
            TextField(controller: _inv, decoration: dec('رقم فاتورة المرتجع')),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () async {
                final d = await pickDayQuick(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now().add(const Duration(days: 1)));
                if (d != null) setState(() => _date = d);
              },
              icon: const Icon(Icons.event, size: 18),
              label: Text('تاريخ الفاتورة: ${_fmtDay(_date)}'),
            ),
          ],
          if (_err != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_err!,
                  style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12.5)),
            ),
        ]),
      ),
      actions: [
        if (widget.report['r_resp'] != null)
          TextButton(
            onPressed: () => Navigator.pop(context, {
              'kind': null, 'amount': null, 'inv': null, 'date': null,
              'reason': null,
            }),
            child: const Text('مسح الرد',
                style: TextStyle(color: Color(0xFFB91C1C))),
          ),
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: _save, child: const Text('حفظ')),
      ],
    );
  }
}

// ================================================================ تقارير العملاء
class _CustReportsView extends StatefulWidget {
  const _CustReportsView();
  @override
  State<_CustReportsView> createState() => _CustReportsViewState();
}

class _CustReportsViewState extends State<_CustReportsView> {
  List<Map<String, dynamic>> _list = [];
  bool _loading = true;
  Object? _err;
  final _q = TextEditingController();
  String _sup = ''; // '' الكل، 'none' بدون اعتماد، أو مفتاح النتيجة
  String _rec = ''; // حالة الاستلام
  String _rep = ''; // 'none' لم يتم الرد أو مفتاح الرد

  @override
  void initState() {
    super.initState();
    appRefresh.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    appRefresh.removeListener(_load);
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _list = await _metaRows(_sb.rpc('returns_reports_list',
          params: {'p_limit': 1000, 'p_has_cust': true}));
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Widget _dd(String label, String value, Map<String, String> opts,
      void Function(String) on) {
    return Expanded(
      child: DropdownButtonFormField<String>(
        value: value,
        isExpanded: true,
        isDense: true,
        decoration: InputDecoration(
            labelText: label,
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            border: const OutlineInputBorder()),
        items: [
          for (final e in opts.entries)
            DropdownMenuItem(
                value: e.key,
                child: Text(e.value,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12))),
        ],
        onChanged: (v) => setState(() => on(v ?? '')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_err != null) return Center(child: Text(arabicError(_err!)));
    final q = _q.text.trim();
    final shown = _list.where((r) {
      if (q.isNotEmpty &&
          !'${r['r_customer']} ${r['r_item']} ${r['r_no']}'.contains(q)) {
        return false;
      }
      final so = '${r['r_sup_outcome'] ?? ''}';
      if (_sup == 'none' && so.isNotEmpty) return false;
      if (_sup.isNotEmpty && _sup != 'none' && !so.split(',').contains(_sup)) {
        return false;
      }
      if (_rec.isNotEmpty && '${r['r_status'] ?? ''}' != _rec) return false;
      final rp = '${r['r_resp'] ?? ''}';
      if (_rep == 'none' && (rp.isNotEmpty || _noRespNeeded(r))) return false;
      if (_rep.isNotEmpty && _rep != 'none' && rp != _rep) return false;
      return true;
    }).toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
        child: TextField(
          controller: _q,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'اسم العميل / الصنف / رقم التقرير',
            isDense: true,
            prefixIcon: const Icon(Icons.search, size: 20),
            border: const OutlineInputBorder(),
            suffixIcon: q.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () => setState(() => _q.clear())),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        child: Row(children: [
          _dd('اعتماد المورد', _sup, {
            '': 'الكل',
            'none': 'بدون اعتماد',
            for (final e in _outcomeNames.entries) e.key: e.value,
          }, (v) => _sup = v),
          const SizedBox(width: 6),
          _dd('استلام العميل', _rec, {
            '': 'الكل',
            for (final e in _statusLabels.entries) e.key: e.value,
          }, (v) => _rec = v),
          const SizedBox(width: 6),
          _dd('الرد على العميل', _rep, {
            '': 'الكل',
            'none': 'لم يتم الرد',
            for (final e in _respNames.entries) e.key: e.value,
          }, (v) => _rep = v),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text('${shown.length} تقرير',
              style: const TextStyle(fontSize: 12, color: Color(0xFF8A93A0))),
        ),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _load,
          child: shown.isEmpty
              ? ListView(children: const [
                  Padding(
                      padding: EdgeInsets.only(top: 80),
                      child: Center(child: Text('لا توجد تقارير مطابقة'))),
                ])
              : ListView.builder(
                  itemCount: shown.length,
                  itemBuilder: (_, i) {
                    final r = shown[i];
                    final so = _supOutcomeText(r['r_sup_outcome']);
                    final st = '${r['r_status'] ?? ''}';
                    final rp = '${r['r_resp'] ?? ''}';
                    return InkWell(
                      onTap: () => _openDetailSheet(context, r, _load),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 9),
                        decoration: const BoxDecoration(
                            color: Colors.white,
                            border: Border(
                                bottom: BorderSide(color: Color(0xFFEEF0F2)))),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Text('#${r['r_no']}  ',
                                    style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: brandGoldDark)),
                                Expanded(
                                  child: Text(
                                      '${r['r_item']} × ${_qtyText(r['r_qty'])}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700)),
                                ),
                              ]),
                              const SizedBox(height: 2),
                              Text('${r['r_customer']}  •  ${r['r_supplier']}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 11.5, color: Color(0xFF8A93A0))),
                              const SizedBox(height: 4),
                              Wrap(spacing: 6, runSpacing: 4, children: [
                                if (so.isNotEmpty)
                                  _miniChip('المورد: $so', const Color(0xFF0E7490)),
                                if (st.isNotEmpty)
                                  _miniChip('الاستلام: ${_statusLabels[st] ?? st}',
                                      _statusColors[st] ?? brandGold),
                                if (rp.isNotEmpty || !_noRespNeeded(r))
                                _miniChip(
                                    rp.isEmpty
                                        ? 'لم يتم الرد'
                                        : (_respNames[rp] ?? rp),
                                    rp.isEmpty
                                        ? const Color(0xFF6B7280)
                                        : (_respColors[rp] ?? brandGold)),
                              ]),
                            ]),
                      ),
                    );
                  },
                ),
        ),
      ),
    ]);
  }
}
