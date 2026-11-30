import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_state.dart';
import 'brand.dart';
import 'brand_tabs.dart';
import 'items_import_page.dart';
import 'items_source.dart';
import 'ops_actions.dart';
import 'pdf_export.dart';
import 'utils.dart';

final _sb = Supabase.instance.client;

List<Map<String, dynamic>> _rows(dynamic res) => (res as List)
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList();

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
        title: const Text('تم إبلاغكم بالعطل عبر الواتس اب'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('تاريخ الإدخال', style: TextStyle(fontSize: 12.5)),
            const SizedBox(height: 6),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final v = await showDatePicker(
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
  'c': Color(0xFFDC2626),
};
const _stageShort = <String, String>{
  'a': 'A تقييم',
  'b': 'B فحص',
  'c': 'C رد واعتماد',
};
const _stageNames = <String, String>{
  'a': 'التقييم',
  'b': 'الفحص والتقييم',
  'c': 'الرد والاعتماد',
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
      'p_limit': 60,
      'p_stage': _stage,
      'p_supplier': _supId,
    });
    _recent = _rows(res);
  }

  Future<void> _load() async {
    try {
      _stats = _rows(await _sb.rpc('returns_supplier_stats'));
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
      _tile(Icons.search, 'بحث وتقارير', 'التقارير', () => const _ReportsPage()),
      if (can('returns_edit'))
        _tile(Icons.local_shipping_outlined, 'الفرز والإرسال', 'الفرز والإرسال', () => const _DispatchPage()),
      _tile(Icons.storage_outlined, 'بيانات النظام', 'بيانات النظام', () => const _SystemDataPage()),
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
            if (can('returns_edit')) ...[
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
                  for (final r in _recent)
                    _compactReport(r, () => _openDetailSheet(context, r, _load)),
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
            child: Text('#${r['r_no']}',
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
                    '${hasCust ? '  •  ${r['r_customer']}' : ''}'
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
                if (hasCust && '${r['r_status'] ?? ''}'.isNotEmpty) ...[
                  _statusChip('${r['r_status']}'),
                  const SizedBox(width: 4),
                ],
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

// ============================================================ التقارير (بحث + فلاتر + أرشيف)
class _ReportsPage extends StatefulWidget {
  final bool focusSearch;
  final bool initialArchive;
  const _ReportsPage({this.focusSearch = false, this.initialArchive = false});
  @override
  State<_ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<_ReportsPage> {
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
      _suppliers = _rows(await _sb.rpc('returns_party_list',
          params: {'p_kind': 'supplier', 'p_all': true}));
      _customers = _rows(await _sb.rpc('returns_party_list',
          params: {'p_kind': 'customer', 'p_all': true}));
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> _fetch(int offset) async {
    final q = _q.text.trim();
    return _rows(await _sb.rpc('returns_reports_list', params: {
      'p_q': q.isEmpty ? null : q,
      'p_limit': _page,
      'p_offset': offset,
      'p_supplier': _sup?['x_id'],
      'p_customer': _cus?['x_id'],
      'p_status': _status,
      'p_stage': _archive ? null : _stage,
      'p_deleted': _archive,
    }));
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) setState(() => _loading = true);
    try {
      final rows = await _fetch(0);
      _items = rows;
      _more = rows.length >= _page;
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
      final rows = await _fetch(_items.length);
      _items = [..._items, ...rows];
      _more = rows.length >= _page;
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
    final canEdit = can('returns_edit');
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
        content: Text(afterSave
            ? 'هل تريد طباعة تقرير طلب مردود مشتريات الآن؟'
            : 'طباعة تقرير طلب مردود مشتريات لإرفاقه مع الأصناف.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(afterSave ? 'لا، ليس الآن' : 'إغلاق')),
          TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await runExport(context, () => shareDispatchReport(d, rows));
              },
              child: const Text('مشاركة PDF')),
          FilledButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              await runExport(context, () => printDispatchReport(d, rows));
            },
            icon: const Icon(Icons.print),
            label: const Text('طباعة'),
          ),
        ],
      ),
    ),
  );
}

class _DispatchPage extends StatefulWidget {
  const _DispatchPage();
  @override
  State<_DispatchPage> createState() => _DispatchPageState();
}

class _DispatchPageState extends State<_DispatchPage> {
  List<Map<String, dynamic>> _groups = [];
  bool _loading = true;
  Object? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = _rows(await _sb.rpc('returns_reports_list',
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
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const _SubPage(
                      title: 'الدفعات السابقة', child: _DispatchHistoryPage()))),
              icon: const Icon(Icons.history, size: 18),
              label: const Text('الدفعات السابقة'),
            ),
          ]),
          const SizedBox(height: 6),
          if (_groups.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 80),
              child: Center(child: Text('لا توجد تقارير بانتظار الإرسال')),
            ),
          for (final g in _groups)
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
      _rowsList = _rows(await _sb.rpc('returns_reports_list', params: {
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

  Future<void> _editQty(Map<String, dynamic> r) async {
    final c = TextEditingController(text: _qtyText(r['r_qty']));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تعديل الكمية'),
          content: TextField(
            controller: c,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'الكمية'),
          ),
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
    final v = double.tryParse(c.text.replaceAll(',', '.').trim());
    c.dispose();
    if (ok != true) return;
    if (v == null || v <= 0) {
      if (mounted) toastOf(context, 'اكتب كمية صحيحة', error: true);
      return;
    }
    try {
      await _sb.rpc('returns_report_set_qty', params: {'p_id': r['r_id'], 'p_qty': v});
      notifyChanged();
      setState(() => r['r_qty'] = v);
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  Future<void> _editReport(Map<String, dynamic> r) async {
    final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => ReportFormPage(initial: r)));
    if (saved == true) _reload();
  }

  Future<void> _remove(Map<String, dynamic> r) async {
    final ok = await confirmDialog(context,
        title: 'إخراج الصنف من التقارير',
        message:
            'سيُخرج التقرير رقم ${r['r_no']} من القوائم ويظهر في الأرشيف فقط.',
        confirmText: 'إخراج',
        confirmColor: const Color(0xFFB91C1C));
    if (!ok) return;
    try {
      await _sb.rpc('returns_report_delete', params: {'p_id': r['r_id']});
      notifyChanged();
      _excluded.remove('${r['r_id']}');
      await _reload();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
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
    await runExport(context, () => printDispatchReport(dr, inc));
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
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 10),
              children: [
                for (final r in _rowsList)
                  Container(
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(bottom: BorderSide(color: Color(0xFFEEF0F2))),
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(width: 5, color: _stageColors['a']),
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
                                  const SizedBox(height: 2),
                                  Text('#${r['r_no']}  •  ${r['r_defect']}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 11.5, color: Color(0xFF8A93A0))),
                                ],
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: () => _editQty(r),
                            child: Container(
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
                          ),
                          PopupMenuButton<String>(
                            onSelected: (v) {
                              if (v == 'qty') _editQty(r);
                              if (v == 'edit') _editReport(r);
                              if (v == 'del') _remove(r);
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'qty', child: Text('تعديل الكمية')),
                              PopupMenuItem(value: 'edit', child: Text('تعديل التقرير')),
                              PopupMenuItem(
                                  value: 'del', child: Text('إخراج من التقارير')),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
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
                final v = await showDatePicker(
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

class _DispatchHistoryPage extends StatefulWidget {
  const _DispatchHistoryPage();
  @override
  State<_DispatchHistoryPage> createState() => _DispatchHistoryPageState();
}

class _DispatchHistoryPageState extends State<_DispatchHistoryPage> {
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
      _list = _rows(await _sb.rpc('returns_dispatch_list', params: {'p_limit': 60}));
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open(Map<String, dynamic> d) async {
    try {
      final rows = _rows(await _sb.rpc('returns_reports_list',
          params: {'p_dispatch': d['d_id'], 'p_limit': 500}));
      if (!mounted) return;
      await _dispatchActions(context, 'دفعة #${d['d_no']}', d, rows);
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_err != null) return Center(child: Text(arabicError(_err!)));
    if (_list.isEmpty) return const Center(child: Text('لا توجد دفعات سابقة'));
    return ListView(
      children: [
        for (final d in _list)
          InkWell(
            onTap: () => _open(d),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(bottom: BorderSide(color: Color(0xFFEEF0F2))),
              ),
              child: Row(children: [
                _codeCircle('${d['d_supplier_code'] ?? ''}', '${d['d_supplier']}', 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${d['d_supplier']}  •  دفعة #${d['d_no']}',
                          style: const TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text(
                          '${d['d_sent']}  •  ${d['d_count']} تقرير  •  كمية ${_qtyText(d['d_qty'])}'
                          '${'${d['d_receipt']}'.isEmpty ? '' : '  •  سند ${d['d_receipt']}'}',
                          style: const TextStyle(
                              fontSize: 11.5, color: Color(0xFF8A93A0))),
                    ],
                  ),
                ),
                const Icon(Icons.print_outlined, color: Color(0xFF9CA3AF)),
              ]),
            ),
          ),
      ],
    );
  }
}

// ============================================================ بيانات النظام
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
        const SourceTile(),
        _tile(context, Icons.local_shipping_outlined, 'الموردون',
            'الاسم والرمز وعملة التعامل', const _PartiesTab(kind: 'supplier')),
        _tile(context, Icons.people_alt_outlined, 'العملاء', 'قائمة العملاء',
            const _PartiesTab(kind: 'customer')),
        _tile(context, Icons.category_outlined, 'قاعدة الأصناف',
            'المجموعات والمجموعات الفرعية', const _CatalogPage()),
        if (can('returns_lists'))
          _tile(context, Icons.upload_file_outlined, 'استيراد الأصناف',
              'من ملف Excel أو CSV', const ItemsImportPage()),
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
  const _ReportDetail(
      {required this.report, required this.onEdit, required this.onChanged});
  @override
  State<_ReportDetail> createState() => _ReportDetailState();
}

class _ReportDetailState extends State<_ReportDetail> {
  late Map<String, dynamic> r = Map<String, dynamic>.from(widget.report);
  bool _busy = false;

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

  @override
  Widget build(BuildContext context) {
    final canEdit = can('returns_edit') && r['r_deleted'] != true;
    final hasCust = '${r['r_customer'] ?? ''}'.isNotEmpty;
    final cur = _currencyLabels['${r['r_currency']}'] ?? '${r['r_currency']}';
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            18, 16, 18, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Text('تقرير مرتجع #${r['r_no']}',
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w900)),
              const SizedBox(width: 8),
              _stageChip('${r['r_stage']}'),
              const Spacer(),
              Text(_fmtDate(r['r_at']),
                  style: const TextStyle(
                      fontSize: 11.5, color: Color(0xFF8A93A0))),
            ]),
            const Divider(height: 20),
            _row('المورد', '${r['r_supplier']}'),
            _row('رمز المورد', '${r['r_supplier_code']}'),
            _row('عملة التعامل', cur),
            _row('الصنف', '${r['r_item']}'),
            _row('رقم الصنف', '${r['r_item_no']}'),
            _row('الباركود', '${r['r_barcode']}'),
            _row('المجموعة', '${r['r_group']}'),
            _row('الكمية', _qtyText(r['r_qty'])),
            _row('العطل', '${r['r_defect']}'),
            if (hasCust) _row('العميل', '${r['r_customer']}'),
            _row('ملاحظة', '${r['r_note'] ?? ''}'),
            _row('أعدّه', '${r['r_by'] ?? ''}'),
            if (r['r_dispatch_no'] != null)
              _row('دفعة الإرسال', '#${r['r_dispatch_no']}'),
            if (r['r_deleted'] == true)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('هذا التقرير محذوف ويظهر في الأرشيف فقط',
                    style: TextStyle(
                        color: Colors.red.shade700,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700)),
              ),
            const SizedBox(height: 4),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              dense: true,
              value: r['r_wa'] == true,
              onChanged: canEdit && !_busy ? (v) => _toggleWa(v == true) : null,
              title: const Text('تم إبلاغكم بالعطل عبر الواتس اب',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
              subtitle: r['r_wa'] == true && _parseDay(r['r_wa_date']) != null
                  ? Text('بتاريخ ${_fmtDay(_parseDay(r['r_wa_date'])!)}')
                  : null,
            ),
            if (hasCust && '${r['r_status'] ?? ''}'.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('حالة الاستلام من العميل',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final e in _statusLabels.entries)
                    ChoiceChip(
                      label: Text(e.value, style: const TextStyle(fontSize: 12)),
                      selected: '${r['r_status']}' == e.key,
                      onSelected: canEdit && !_busy
                          ? (_) => _setStatus(e.key)
                          : null,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: brandDark, foregroundColor: brandGold),
                  onPressed: _busy
                      ? null
                      : () => runExport(context, () => printReturnReport(r)),
                  icon: const Icon(Icons.print),
                  label: const Text('طباعة'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => runExport(context, () => shareReturnReport(r)),
                  icon: const Icon(Icons.share),
                  label: const Text('مشاركة PDF'),
                ),
              ),
            ]),
            if (canEdit) ...[
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: _busy ? null : widget.onEdit,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('تعديل'),
                  ),
                ),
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
  const ReportFormPage({super.key, this.initial, this.presetItem});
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
  bool _itemLoading = false;
  bool _itemSearched = false;
  bool _saving = false;
  bool _loading = true;
  bool _extrasOpen = false;

  @override
  void initState() {
    super.initState();
    final r = widget.initial;
    if (widget.presetItem != null) _item = widget.presetItem;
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
      _suppliers =
          _rows(await _sb.rpc('returns_party_list', params: {'p_kind': 'supplier'}));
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
        if (mounted && _defect.text.trim() == q) setState(() => _defSugg = list);
      } catch (_) {}
    });
  }

  void _pickDefect(String s) {
    _defect.text = s;
    _defect.selection = TextSelection.collapsed(offset: s.length);
    setState(() => _defSugg = []);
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
          TextField(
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
                        onTap: () => _chooseItem(_itemRes[i]),
                        child: Padding(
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

  // ---- الكمية في منتصف الصف
  Widget _qtySection() {
    return Column(
      children: [
        _label('الكمية', required: true),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton.filledTonal(
                onPressed: () => _step(-1), icon: const Icon(Icons.remove)),
            const SizedBox(width: 8),
            SizedBox(
              width: 90,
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
            const SizedBox(width: 8),
            IconButton.filledTonal(
                onPressed: () => _step(1), icon: const Icon(Icons.add)),
          ],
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
        TextField(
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
        if (showSugg)
          Container(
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
                    child: Padding(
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
          title: const Text('تم إبلاغكم بالعطل عبر الواتس اب',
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
                  final v = await showDatePicker(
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
      });
      final no = _rows(res).first['o_no'];
      notifyChanged();
      if (!mounted) return;
      toastOf(context, 'تم حفظ التقرير #$no');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.initial != null;
    Widget k(String key, Widget w) => KeyedSubtree(key: ValueKey(key), child: w);
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: brandDark,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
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
                const SizedBox(height: 18),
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _items = _rows(await _sb.rpc('returns_party_list',
          params: {'p_kind': widget.kind, 'p_all': true}));
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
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
        ),
      ),
    );
    if (ok != true) return;
    try {
      await _sb.rpc('returns_party_save', params: {
        'p_kind': widget.kind,
        'p_id': it?['x_id'],
        'p_code': codeC.text,
        'p_name': nameC.text,
        'p_currency': _isSup ? cur : '',
        'p_phone': phoneC.text,
        'p_note': noteC.text,
        'p_active': active,
      });
      _load();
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
      _load();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final manage = can('returns_lists');
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: manage
          ? liftFab(FloatingActionButton.extended(
              backgroundColor: brandDark,
              foregroundColor: brandGold,
              onPressed: () => _edit(),
              icon: const Icon(Icons.add),
              label: Text(_isSup ? 'مورد جديد' : 'عميل جديد',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ))
          : null,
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
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 90),
                          itemCount: _items.length,
                          itemBuilder: (c, i) {
                            final it = _items[i];
                            final active = it['x_active'] == true;
                            final code = '${it['x_code'] ?? ''}';
                            final cur =
                                _currencyLabels['${it['x_currency']}'] ?? '';
                            final phone = '${it['x_phone'] ?? ''}';
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: BoxDecoration(
                                color: active ? Colors.white : const Color(0xFFF1F2F4),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: const Color(0xFFE5E7EB)),
                              ),
                              child: ListTile(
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
                                      if (_isSup && code.isNotEmpty) 'الرمز: $code',
                                      if (_isSup && cur.isNotEmpty) 'العملة: $cur',
                                      if (phone.isNotEmpty) phone,
                                      if (!active) 'غير مفعّل',
                                    ].join('  •  '),
                                    style: const TextStyle(fontSize: 12)),
                                trailing: manage
                                    ? PopupMenuButton<String>(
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
                                      )
                                    : null,
                                onTap: manage ? () => _edit(it) : null,
                              ),
                            );
                          },
                        ),
                ),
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
      final all = _rows(await _sb.rpc('returns_reports_list',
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
            if (can('returns_edit')) ...[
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
      builder: (_) => const _SubPage(title: 'التقارير', child: _ReportsPage(focusSearch: true))));
}
