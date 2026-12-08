import 'dart:async';

import 'package:flutter/material.dart';

import 'app_state.dart';
import 'brand.dart';
import 'items_source.dart';
import 'main.dart' show supabase;
import 'ops_actions.dart';
import 'pdf_export.dart';
import 'utils.dart';

List<Map<String, dynamic>> _rows(dynamic res) =>
    [for (final r in (res as List)) Map<String, dynamic>.from(r as Map)];

String _qtyText(Object? v) {
  final n = num.tryParse('$v') ?? 0;
  return n == n.truncate() ? '${n.toInt()}' : '$n';
}

const _noGroup = 'بدون مجموعة';

String _two(String s) {
  final t = s.trim();
  return t.length <= 2 ? t : t.substring(0, 2);
}

Widget _codeDot(String code, {double size = 34, bool selected = false}) {
  final t = code.trim().isEmpty ? '؟' : code.trim();
  return Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: selected ? brandGold : brandDark,
      border: Border.all(color: brandGold, width: selected ? 2 : 1.4),
    ),
    child: Text(t.length > 3 ? t.substring(0, 3) : t,
        style: TextStyle(
            fontSize: size * (t.length > 2 ? 0.36 : 0.44),
            height: 1.0,
            fontWeight: FontWeight.w900,
            color: selected ? brandDark : Colors.white)),
  );
}

/// نافذة اختيار مورد/عميل مع بحث. تُرجع الصف المختار، أو {'x_id': null} عند الاختيار الخاص.
Future<Map<String, dynamic>?> _pickParty(
  BuildContext context, {
  required String title,
  required List<Map<String, dynamic>> rows,
  String? clearLabel,
  String? generalLabel,
  List<Map<String, dynamic>> placed = const [],
}) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => Directionality(
      textDirection: TextDirection.rtl,
      child: _PartySheet(
          title: title,
          rows: rows,
          clearLabel: clearLabel,
          generalLabel: generalLabel,
          placed: placed),
    ),
  );
}

/// إضافة صنف غير موجود في قائمة الأصناف إلى دفتر المورد. يرجع true عند النجاح.
Future<bool> _addCustomItem(BuildContext context,
    {required String? supplierId,
    required List<Map<String, dynamic>> customers,
    String initialName = ''}) async {
  final nameC = TextEditingController(text: initialName);
  final qtyC = TextEditingController(text: '1');
  String? custId;
  String custName = '';
  String? groupName; // null = «أصناف جديدة»
  List<Map<String, dynamic>> groupRows = [];
  try {
    groupRows = [
      for (final g in _rows(await supabase.rpc('purchases_groups')))
        {'x_id': '${g['g_name']}', 'x_name': '${g['g_name']}', 'x_code': '${g['g_no'] ?? ''}'}
    ];
  } catch (_) {}
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('إضافة صنف جديد للدفتر',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: nameC,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'اسم الصنف'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: qtyC,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'الكمية'),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: const Icon(Icons.folder_outlined, size: 18),
                  label: Text(groupName ?? 'المجموعة: أصناف جديدة (اضغط للتغيير)'),
                  onPressed: () async {
                    final r = await _pickParty(ctx,
                        title: 'ربط الصنف بمجموعة',
                        rows: groupRows,
                        clearLabel: groupName == null
                            ? null
                            : 'بدون مجموعة (أصناف جديدة)');
                    if (r == null) return;
                    setS(() => groupName =
                        r['clear'] == true ? null : '${r['x_name']}');
                  },
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: const Icon(Icons.person_outline, size: 18),
                  label: Text(custId == null ? 'ربط بعميل (اختياري)' : custName),
                  onPressed: () async {
                    final r = await _pickParty(ctx,
                        title: 'ربط الصنف بعميل',
                        rows: customers,
                        clearLabel: custId == null ? null : 'إزالة العميل');
                    if (r == null) return;
                    setS(() {
                      if (r['clear'] == true) {
                        custId = null;
                        custName = '';
                      } else {
                        custId = '${r['x_id']}';
                        custName = '${r['x_name']}';
                      }
                    });
                  },
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('إضافة')),
          ],
        ),
      ),
    ),
  );
  if (ok != true) return false;
  final name = nameC.text.trim();
  final q = num.tryParse(qtyC.text.replaceAll(',', '').trim());
  if (name.isEmpty || q == null || q <= 0) {
    if (context.mounted) toastOf(context, 'اكتب اسم الصنف وكمية صحيحة', error: true);
    return false;
  }
  try {
    await supabase.rpc('purchase_line_add_custom', params: {
      'p_supplier': supplierId,
      'p_name': name,
      'p_qty': q,
      'p_customer': custId,
      'p_group': groupName,
    });
    if (context.mounted) toastOf(context, 'أُضيف «$name» إلى الدفتر');
    return true;
  } catch (e) {
    if (context.mounted) toastOf(context, arabicError(e), error: true);
    return false;
  }
}

class _PartySheet extends StatefulWidget {
  final String title;
  final List<Map<String, dynamic>> rows;
  final String? clearLabel;
  final String? generalLabel;
  final List<Map<String, dynamic>> placed;
  const _PartySheet(
      {required this.title,
      required this.rows,
      this.clearLabel,
      this.generalLabel,
      this.placed = const []});
  @override
  State<_PartySheet> createState() => _PartySheetState();
}

class _PartySheetState extends State<_PartySheet> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final list = [
      for (final r in widget.rows)
        if (_q.isEmpty ||
            '${r['x_name']}'.contains(_q) ||
            '${r['x_code']}'.toLowerCase().contains(_q.toLowerCase()))
          r
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(children: [
          const SizedBox(height: 12),
          Text(widget.title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _q = v.trim()),
              decoration: const InputDecoration(
                hintText: 'بحث بالاسم أو الرمز',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          Expanded(
            child: ListView(children: [
              // الموردون المسجّل لديهم الصنف حاليًا: النقر على ✕ يزيل التسجيل
              if (widget.placed.isNotEmpty && _q.isEmpty)
                for (final pl in widget.placed)
                  Container(
                    margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3E8FF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF7C3AED)),
                    ),
                    child: ListTile(
                      dense: true,
                      leading: _codeDot('${pl['x_code']}'),
                      title: Text('مسجّل عند ${pl['x_name']}',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text('الكمية: ${pl['qty']}'),
                      trailing: IconButton(
                        tooltip: 'إزالة',
                        icon: const Icon(Icons.close, color: Color(0xFFDC2626)),
                        onPressed: () => Navigator.pop(context, {
                          'remove': true,
                          'x_id': pl['x_id'],
                          'x_code': pl['x_code'],
                        }),
                      ),
                    ),
                  ),
              if (widget.generalLabel != null && _q.isEmpty)
                ListTile(
                  leading: _codeDot('ع'),
                  title: Text(widget.generalLabel!,
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  onTap: () => Navigator.pop(context, {'x_id': null, 'x_code': 'ع'}),
                ),
              if (widget.clearLabel != null && _q.isEmpty)
                ListTile(
                  leading: const Icon(Icons.person_off_outlined),
                  title: Text(widget.clearLabel!),
                  onTap: () => Navigator.pop(context, {'x_id': null, 'clear': true}),
                ),
              for (final r in list)
                ListTile(
                  leading: _codeDot('${r['x_code']}'.isEmpty
                      ? _two('${r['x_name']}')
                      : '${r['x_code']}'),
                  title: Text('${r['x_name']}'),
                  onTap: () => Navigator.pop(context, r),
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

// ============================================================ الصفحة الرئيسية
class PurchasesHome extends StatefulWidget {
  const PurchasesHome({super.key});
  @override
  State<PurchasesHome> createState() => _PurchasesHomeState();
}

class _PurchasesHomeState extends State<PurchasesHome>
    with SingleTickerProviderStateMixin {
  late final TabController _tc = TabController(length: 2, vsync: this);
  final _ordersKey = GlobalKey<_OrdersTabState>();
  final _ledgerKey = GlobalKey<_LedgerTabState>();

  @override
  void initState() {
    super.initState();
    _tc.addListener(() {
      if (!_tc.indexIsChanging && _tc.index == 1) {
        _ledgerKey.currentState?.reload();
      }
    });
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  /// الانتقال إلى تبويب «طلبيات» لإضافة أصناف لمورد معيّن (null = حساب عام).
  void goOrders(String? supplierId) {
    _tc.animateTo(0);
    _ordersKey.currentState?.selectSupplier(supplierId);
  }

  void goLedger() => _tc.animateTo(1);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: brandDark,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        toolbarHeight: 46,
        titleSpacing: 0,
        title: TabBar(
          controller: _tc,
          indicatorColor: brandGold,
          labelColor: brandGold,
          unselectedLabelColor: Colors.white70,
          labelStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
          tabs: const [Tab(height: 40, text: 'طلبيات'), Tab(height: 40, text: 'الدفتر')],
        ),
        actions: const [SourceChip(dark: true)],
      ),
      body: TabBarView(
        controller: _tc,
        children: [
          _OrdersTab(key: _ordersKey, onLedger: goLedger),
          _LedgerTab(key: _ledgerKey, onAddItems: goOrders),
        ],
      ),
    );
  }
}

// ============================================================ تبويب «طلبيات»
class _OrdersTab extends StatefulWidget {
  final VoidCallback onLedger;
  const _OrdersTab({super.key, required this.onLedger});
  @override
  State<_OrdersTab> createState() => _OrdersTabState();
}

class _OrdersTabState extends State<_OrdersTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _customers = [];
  List<Map<String, dynamic>> _groups = [];
  Map<String, Map<String, num>> _drafts = {}; // supplier id ('' = عام) -> {lines, qty}
  Map<String, Map<String, dynamic>> _draftRows = {}; // supplier id -> صف الطلبية (مسودة)
  String? _sup; // null = حساب عام
  final Map<String, GlobalKey> _rk = {}; // مفاتيح صفوف الأصناف للتمرير إليها
  String? _qOp; // eq | gt | lt
  num? _qVal;
  static String? _savedGroup; // يبقى عند الخروج والعودة
  String? _group = _savedGroup;
  final _q = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;

  final List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  bool _more = true;
  bool _fetching = false;
  Object? _err;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_more &&
          !_fetching &&
          _scroll.position.pixels > _scroll.position.maxScrollExtent - 600) {
        _load();
      }
    });
    _init();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      _suppliers = _rows(await supabase.rpc('purchases_parties', params: {'p_kind': 'supplier'}));
      _customers = _rows(await supabase.rpc('purchases_parties', params: {'p_kind': 'customer'}));
      _groups = _rows(await supabase.rpc('purchases_groups'));
      // المجموعة المحفوظة قد لا توجد في قاعدة أصناف أخرى
      if (_group != null && !_groups.any((g) => '${g['g_name']}' == _group)) {
        _group = null;
        _savedGroup = null;
      }
    } catch (e) {
      _err = e;
    }
    await _loadDrafts();
    await _load(reset: true);
  }

  Future<void> _loadDrafts() async {
    try {
      final r = _rows(await supabase.rpc('purchases_orders'));
      final m = <String, Map<String, num>>{};
      final rows = <String, Map<String, dynamic>>{};
      for (final o in r) {
        if (o['o_status'] != 'draft') continue;
        rows['${o['o_supplier_id'] ?? ''}'] = o;
        m['${o['o_supplier_id'] ?? ''}'] = {
          'lines': toNum(o['o_lines']),
          'qty': toNum(o['o_qty']),
        };
      }
      _drafts = m;
      _draftRows = rows;
      if (mounted) setState(() {});
    } catch (_) {}
  }

  void selectSupplier(String? id) {
    if (id == _sup) return;
    setState(() => _sup = id);
    _refreshInPlace();
  }

  // تحديث بيانات المورد الجديد للأصناف الظاهرة دون إفراغ القائمة أو تغيير موضع التمرير
  Future<void> _refreshInPlace() async {
    final gen = ++_gen;
    final n = _items.length < 60 ? 60 : _items.length;
    try {
      final res = _rows(await supabase.rpc('purchases_items', params: {
        'p_q': _q.text.trim().isEmpty ? null : _q.text.trim(),
        'p_group': _group,
        'p_supplier': _sup,
        'p_limit': n,
        'p_offset': 0,
        'p_qty_op': _qOp,
        'p_qty_val': _qVal,
      }));
      if (gen != _gen) return;
      _items
        ..clear()
        ..addAll(res);
      _more = res.length >= n;
      _err = null;
      _fetching = false;
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _load({bool reset = false}) async {
    if (_fetching && !reset) return;
    final gen = ++_gen;
    _fetching = true;
    if (reset) {
      _items.clear();
      _rk.clear();
      _more = true;
      _loading = true;
      if (mounted) setState(() {});
    }
    try {
      final res = _rows(await supabase.rpc('purchases_items', params: {
        'p_q': _q.text.trim().isEmpty ? null : _q.text.trim(),
        'p_group': _group,
        'p_supplier': _sup,
        'p_limit': 60,
        'p_offset': _items.length,
        'p_qty_op': _qOp,
        'p_qty_val': _qVal,
      }));
      if (gen != _gen) return;
      _items.addAll(res);
      _more = res.length >= 60;
      _err = null;
    } catch (e) {
      if (gen == _gen) _err = e;
    }
    if (gen == _gen) {
      _fetching = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onSearch(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _load(reset: true));
  }

  Future<void> _pickGroup() async {
    final rows = [
      for (final g in _groups)
        {'x_id': g['g_name'], 'x_code': '${g['g_n']}', 'x_name': g['g_name']}
    ];
    final r = await _pickParty(context,
        title: 'اختر المجموعة', rows: rows, clearLabel: 'كل المجموعات');
    if (r == null) return;
    setState(() => _group = r['clear'] == true ? null : '${r['x_name']}');
    _savedGroup = _group;
    _load(reset: true);
  }

  // السهم: النزول إلى آخر صنف مسجَّل للمورد المحدد في القائمة المحمَّلة
  Future<void> _jumpToLast() async {
    if (!_scroll.hasClients) return;
    double off = 0;
    double? target;
    String? targetNo;
    String? lastG;
    for (final it in _items) {
      final g = ('${it['i_group'] ?? ''}').trim().isEmpty ? _noGroup : '${it['i_group']}';
      if (g != lastG) {
        off += 42;
        lastG = g;
      }
      if (toNum(it['i_cur_qty']) > 0) {
        target = off;
        targetNo = '${it['i_no']}';
      }
      off += 98;
    }
    if (target == null) {
      toastOf(context, 'لا توجد أصناف مسجلة لهذا المورد في القائمة');
      return;
    }
    final max = _scroll.position.maxScrollExtent;
    _scroll.jumpTo((target - 120).clamp(0.0, max > 0 ? max : target));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _rk[targetNo]?.currentContext;
      if (ctx != null && ctx.mounted) {
        Scrollable.ensureVisible(ctx,
            alignment: 0.35, duration: const Duration(milliseconds: 250));
      }
    });
  }

  // زر «الدفتر» داخل المربع: يفتح مسودة المورد المحدد مباشرة
  Future<void> _openDraft() async {
    final o = _draftRows[_sup ?? ''];
    if (o == null) {
      toastOf(context, 'لا توجد مسودة لهذا المورد بعد');
      return;
    }
    await Navigator.of(context).push<Map<String, dynamic>>(
        MaterialPageRoute(builder: (_) => _OrderPage(order: o)));
    await _loadDrafts();
    await _refreshInPlace();
  }

  String get _qFilterLabel {
    if (_qOp == null || _qVal == null) return 'الكمية';
    final sym = _qOp == 'eq' ? '=' : (_qOp == 'gt' ? '>' : '<');
    return '$sym ${_qtyText(_qVal)}';
  }

  Future<void> _pickQtyFilter() async {
    String? op = _qOp ?? 'lt';
    final c = TextEditingController(text: _qVal == null ? '' : _qtyText(_qVal));
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: const Text('فلتر الكمية المتوفرة'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              Wrap(spacing: 8, children: [
                for (final e in const [
                  ['lt', 'أصغر من'],
                  ['eq', 'يساوي'],
                  ['gt', 'أكبر من'],
                ])
                  ChoiceChip(
                    label: Text(e[1]),
                    selected: op == e[0],
                    onSelected: (_) => setD(() => op = e[0]),
                  ),
              ]),
              const SizedBox(height: 12),
              TextField(
                controller: c,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'القيمة'),
              ),
            ]),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, 'clear'),
                  child: const Text('إلغاء الفلتر')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, 'ok'),
                  child: const Text('تطبيق')),
            ],
          ),
        ),
      ),
    );
    if (r == null) return;
    if (r == 'clear') {
      setState(() {
        _qOp = null;
        _qVal = null;
      });
    } else {
      final v = num.tryParse(c.text.replaceAll(',', '').trim());
      if (v == null) return;
      setState(() {
        _qOp = op;
        _qVal = v;
      });
    }
    _load(reset: true);
  }

  String get _supName {
    if (_sup == null) return 'حساب عام';
    final s = _suppliers.where((e) => '${e['x_id']}' == _sup);
    return s.isEmpty ? '' : '${s.first['x_name']}';
  }

  String get _supCode {
    if (_sup == null) return 'ع';
    final s = _suppliers.where((e) => '${e['x_id']}' == _sup);
    if (s.isEmpty) return '';
    final c = '${s.first['x_code']}';
    return c.isEmpty ? _two('${s.first['x_name']}') : c;
  }

  Widget _supplierStrip() {
    Widget chip(String? id, String code, String name) {
      final sel = _sup == id;
      final d = _drafts[id ?? ''];
      final n = d == null ? 0 : d['lines']!.toInt();
      return InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => selectSupplier(id),
        child: Container(
          width: 62,
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 3),
          decoration: BoxDecoration(
            color: sel ? const Color(0xFFFFF8E1) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: sel ? brandGold : const Color(0xFFE5E7EB),
                width: sel ? 1.6 : 1),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Stack(clipBehavior: Clip.none, children: [
              _codeDot(code, size: 30, selected: sel),
              if (n > 0)
                Positioned(
                  top: -4,
                  right: -6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                        color: const Color(0xFFDC2626),
                        borderRadius: BorderRadius.circular(10)),
                    child: Text('$n',
                        style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            color: Colors.white)),
                  ),
                ),
            ]),
            const SizedBox(height: 2),
            Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800)),
          ]),
        ),
      );
    }

    // الموردون الذين لهم طلبية أولًا حسب كمية الدفتر (الأكبر فالأصغر)، ثم البقية
    final entries = <Map<String, dynamic>>[
      {'id': null, 'code': 'ع', 'name': 'عام'},
      for (final s in _suppliers)
        {
          'id': '${s['x_id']}',
          'code': '${s['x_code']}'.isEmpty ? _two('${s['x_name']}') : '${s['x_code']}',
          'name': '${s['x_name']}',
        },
    ];
    num qtyOf(Map<String, dynamic> e) {
      final d = _drafts[(e['id'] ?? '') as String];
      return d == null ? 0 : (d['qty'] ?? 0);
    }

    final withOrders = entries.where((e) => qtyOf(e) > 0).toList()
      ..sort((a, b) => qtyOf(b).compareTo(qtyOf(a)));
    final others = entries.where((e) => qtyOf(e) <= 0).toList();
    final all = [...withOrders, ...others];
    return SizedBox(
      height: 66,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (var i = 0; i < all.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            chip(all[i]['id'] as String?, all[i]['code'] as String,
                all[i]['name'] as String),
          ],
        ],
      ),
    );
  }

  Widget _summaryBar() {
    final d = _drafts[_sup ?? ''];
    final n = d == null ? 0 : d['lines']!.toInt();
    final q = d == null ? 0 : d['qty']!;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      padding: const EdgeInsets.fromLTRB(10, 5, 4, 5),
      decoration: BoxDecoration(
        color: brandDark,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [
        _codeDot(_supCode, size: 34, selected: true),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_supName,
                style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                    color: Colors.white)),
            Text(n == 0 ? 'لا أصناف في المسودة' : '$n صنف • ${_qtyText(q)} قطعة في المسودة',
                style: const TextStyle(fontSize: 11.5, color: Color(0xFFB8BEC6))),
          ]),
        ),
        IconButton(
          tooltip: 'آخر صنف مسجل',
          visualDensity: VisualDensity.compact,
          onPressed: _jumpToLast,
          icon: const Icon(Icons.arrow_circle_down, size: 28, color: brandGold),
        ),
        TextButton.icon(
          onPressed: _openDraft,
          icon: const Icon(Icons.menu_book_outlined, size: 18, color: brandGold),
          label: const Text('الدفتر',
              style: TextStyle(color: brandGold, fontWeight: FontWeight.w900)),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // قائمة العرض مع عناوين المجموعات
    final display = <Object>[];
    String? last;
    for (final it in _items) {
      final g = ('${it['i_group'] ?? ''}').trim().isEmpty ? _noGroup : '${it['i_group']}';
      if (g != last) {
        display.add(g);
        last = g;
      }
      display.add(it);
    }
    return Column(children: [
      const SizedBox(height: 6),
      _supplierStrip(),
      _summaryBar(),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 5, 12, 2),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _q,
              onChanged: _onSearch,
              decoration: InputDecoration(
                hintText: 'ابحث باسم الصنف أو رقمه أو الباركود',
                hintStyle: const TextStyle(fontSize: 12, color: Color(0xFFB4BBC6)),
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _q.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () {
                          _q.clear();
                          _load(reset: true);
                        }),
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFFE5E7EB))),
              ),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _pickGroup,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
              decoration: BoxDecoration(
                color: _group == null ? Colors.white : const Color(0xFFFFF8E1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: _group == null ? const Color(0xFFE5E7EB) : brandGold),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.filter_list, size: 18, color: brandGoldDark),
                const SizedBox(width: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 90),
                  child: Text(_group ?? 'المجموعة',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w800)),
                ),
              ]),
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _pickQtyFilter,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
              decoration: BoxDecoration(
                color: _qOp == null ? Colors.white : const Color(0xFFFFF8E1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: _qOp == null ? const Color(0xFFE5E7EB) : brandGold),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.inventory_2_outlined, size: 17, color: brandGoldDark),
                const SizedBox(width: 4),
                Text(_qFilterLabel,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        ]),
      ),
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : (_err != null && _items.isEmpty)
                ? Center(child: Text(arabicError(_err!)))
                : display.isEmpty
                    ? Center(
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                            const Text('لا توجد أصناف مطابقة'),
                            if (can('purchases_edit')) ...[
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.add),
                                label: const Text('إضافة صنف غير موجود للدفتر'),
                                onPressed: () async {
                                  final done = await _addCustomItem(context,
                                      supplierId: _sup,
                                      customers: _customers,
                                      initialName: _q.text.trim());
                                  if (done) await _loadDrafts();
                                },
                              ),
                            ],
                          ]))
                    : Scrollbar(
                        controller: _scroll,
                        interactive: true,
                        thumbVisibility: true,
                        thickness: 12,
                        radius: const Radius.circular(8),
                        child: ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(14, 2, 14, 70),
                        itemCount: display.length + (_more ? 1 : 0),
                        itemBuilder: (_, i) {
                          if (i >= display.length) {
                            return const Padding(
                                padding: EdgeInsets.all(14),
                                child: Center(
                                    child: SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2))));
                          }
                          final d = display[i];
                          if (d is String) {
                            return Padding(
                              padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                              child: Row(children: [
                                Container(
                                    width: 4,
                                    height: 16,
                                    decoration: BoxDecoration(
                                        color: brandGold,
                                        borderRadius: BorderRadius.circular(2))),
                                const SizedBox(width: 8),
                                Text(d,
                                    style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w900,
                                        color: brandGoldDark)),
                              ]),
                            );
                          }
                          final it = d as Map<String, dynamic>;
                          return KeyedSubtree(
                            key: _rk.putIfAbsent('${it['i_no']}', () => GlobalKey()),
                            child: _ItemRow(
                              key: ValueKey('${it['i_no']}|${_sup ?? ''}'),
                              item: it,
                              supplierId: _sup,
                              supplierCode: _supCode,
                              customers: _customers,
                              suppliers: _suppliers,
                              onSaved: _loadDrafts,
                            ),
                          );
                        },
                      )),
      ),
    ]);
  }
}

class _ItemRow extends StatefulWidget {
  final Map<String, dynamic> item;
  final String? supplierId;
  final String supplierCode;
  final List<Map<String, dynamic>> customers;
  final List<Map<String, dynamic>> suppliers;
  final Future<void> Function() onSaved;
  const _ItemRow({
    super.key,
    required this.item,
    required this.supplierId,
    required this.supplierCode,
    required this.customers,
    required this.suppliers,
    required this.onSaved,
  });
  @override
  State<_ItemRow> createState() => _ItemRowState();
}

class _ItemRowState extends State<_ItemRow> {
  late num _qty = toNum(widget.item['i_cur_qty']);
  late bool _inOrder = widget.item['i_line'] != null;
  late String? _lineId = widget.item['i_line'] == null ? null : '${widget.item['i_line']}';
  late String _custName = '${widget.item['i_cur_customer'] ?? ''}';
  String? _newCust; // عميل اختير قبل وجود السطر
  // مورد مؤقت لهذا الصنف فقط (عند تغيير المورد قبل تحديد الكمية)
  bool _tgtOn = false;
  String? _tgtId;
  String _tgtCode = '';
  String? get _sup => _tgtOn ? _tgtId : widget.supplierId;
  String get _code => _tgtOn ? _tgtCode : widget.supplierCode;
  Timer? _t;
  final _ctl = TextEditingController();
  bool _busy = false;

  bool get _canEdit => can('purchases_edit');

  // نُبقي بيانات الصنف في القائمة مطابقة لحالة الصف، كي لا تضيع الكمية والتلوين
  // عند إعادة بناء الصف (التمرير أو التنقل بين التبويبات).
  void _syncItem() {
    final it = widget.item;
    if (!_tgtOn) {
      it['i_cur_qty'] = _qty > 0 ? _qty : null;
      it['i_cur_customer'] = _custName;
    }
    final m = <String, String>{};
    for (final e in '${it['i_open'] ?? ''}'.split(',')) {
      if (e.isEmpty) continue;
      final k = e.lastIndexOf(':');
      m[k < 0 ? e : e.substring(0, k)] = k < 0 ? '' : e.substring(k + 1);
    }
    if (_qty > 0) {
      m[_code] = _qtyText(_qty);
    } else {
      m.remove(_code);
    }
    it['i_open'] = [for (final e in m.entries) e.value.isEmpty ? e.key : '${e.key}:${e.value}'].join(',');
  }

  @override
  void initState() {
    super.initState();
    _ctl.text = _qty > 0 ? _qtyText(_qty) : '';
  }

  @override
  void dispose() {
    // حفظ أي كمية لم تُرسل بعد (مثلًا عند تبديل المورد) قبل إغلاق الصف
    if (_t?.isActive == true) {
      _t?.cancel();
      final sup = _sup;
      final no = widget.item['i_no'];
      final q = _qty;
      final cust = _newCust;
      final cb = widget.onSaved;
      supabase.rpc('purchase_line_set', params: {
        'p_supplier': sup,
        'p_item': no,
        'p_qty': q,
        'p_customer': cust,
      }).then((_) => cb()).catchError((_) {});
    } else {
      _t?.cancel();
    }
    _ctl.dispose();
    super.dispose();
  }

  void _bump(num d) {
    if (!_canEdit) return;
    final v = (_qty + d) < 0 ? 0 : _qty + d;
    setState(() {
      _qty = v;
      _ctl.text = v > 0 ? _qtyText(v) : '';
    });
    _syncItem();
    _schedule();
  }

  // قائمة طولية: 1..30 ثم 35 ، 40 ، 45 ...
  Future<void> _pickQty() async {
    if (!_canEdit) return;
    final opts = <int>[
      for (var i = 1; i <= 30; i++) i,
      for (var i = 35; i <= 500; i += 5) i,
    ];
    final v = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: ConstrainedBox(
            constraints:
                BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.6),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text('${widget.item['i_name']}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14.5, fontWeight: FontWeight.w900)),
                    ),
                    if (_qty > 0)
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, 0),
                          child: const Text('إزالة',
                              style: TextStyle(color: Color(0xFFDC2626)))),
                  ]),
                  const SizedBox(height: 4),
                  Wrap(spacing: 14, runSpacing: 2, children: [
                    Text(
                        'الكمية ${widget.item['i_qty'] == null ? '—' : _qtyText(widget.item['i_qty'])}',
                        style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF15803D))),
                    if (widget.item['i_cost'] != null)
                      Text('التكلفة ${formatAmount(toNum(widget.item['i_cost']))}',
                          style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF6B7280))),
                    if (_qty > 0)
                      Text('المطلوب ${_qtyText(_qty)}',
                          style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: brandGoldDark)),
                  ]),
                ]),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: opts.length,
                  itemBuilder: (_, i) {
                    final n = opts[i];
                    final cur = _qty == n;
                    return ListTile(
                      dense: true,
                      title: Text('$n',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: cur ? FontWeight.w900 : FontWeight.w600,
                              color: cur ? brandGoldDark : null)),
                      tileColor: cur ? const Color(0xFFFFF8E1) : null,
                      onTap: () => Navigator.pop(ctx, n),
                    );
                  },
                ),
              ),
            ]),
          ),
        ),
      ),
    );
    if (v == null) return;
    setState(() => _qty = v);
    _syncItem();
    _t?.cancel();
    _commit();
  }

  void _schedule() {
    _t?.cancel();
    _t = Timer(const Duration(milliseconds: 600), _commit);
  }

  Future<void> _commit() async {
    if (_busy) {
      _schedule();
      return;
    }
    _busy = true;
    try {
      final r = await supabase.rpc('purchase_line_set', params: {
        'p_supplier': _sup,
        'p_item': widget.item['i_no'],
        'p_qty': _qty,
        'p_customer': _newCust,
      });
      _lineId = r == null ? null : '$r';
      _inOrder = _qty > 0;
      if (_qty <= 0) _custName = '';
      _newCust = null;
      if (!_tgtOn) widget.item['i_line'] = _lineId;
      _syncItem();
      if (mounted) setState(() {});
      await widget.onSaved();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
    _busy = false;
  }

  Future<void> _pickCustomer() async {
    if (!_canEdit) return;
    final r = await _pickParty(context,
        title: 'ربط الصنف بعميل',
        rows: widget.customers,
        clearLabel: _custName.isEmpty && _newCust == null ? null : 'إزالة العميل');
    if (r == null) return;
    final clear = r['clear'] == true;
    if (_lineId != null) {
      try {
        await supabase.rpc('purchase_line_customer', params: {
          'p_line': _lineId,
          'p_customer': clear ? null : r['x_id'],
        });
        setState(() => _custName = clear ? '' : '${r['x_name']}');
        _syncItem();
      } catch (e) {
        if (mounted) toastOf(context, arabicError(e), error: true);
      }
    } else {
      setState(() {
        _newCust = clear ? null : '${r['x_id']}';
        _custName = clear ? '' : '${r['x_name']}';
      });
      _syncItem();
      if (_qty <= 0 && !clear) {
        if (mounted) toastOf(context, 'حدّد الكمية ليُسجَّل الصنف مع العميل');
      }
    }
  }

  Future<void> _commitNow() async {
    _t?.cancel();
    var n = 0;
    while (_busy && n++ < 60) {
      await Future.delayed(const Duration(milliseconds: 50));
    }
    if (_qty > 0 && !_busy) await _commit();
  }

  // تغيير مورد هذا الصنف: إن كانت له كمية يُنقل إلى مورد آخر، وإلا يصبح المورد مؤقتًا للصنف
  Future<void> _pickSupplier() async {
    if (!_canEdit) return;
    final cur = _sup;
    final rows = [
      for (final s in widget.suppliers)
        if ('${s['x_id']}' != (cur ?? '')) s
    ];
    // تسجيلات الصنف عند موردين آخرين
    final placed = <Map<String, dynamic>>[];
    for (final e in '${widget.item['i_open'] ?? ''}'.split(',')) {
      if (e.isEmpty) continue;
      final k = e.lastIndexOf(':');
      final c = k < 0 ? e : e.substring(0, k);
      final q = k < 0 ? '' : e.substring(k + 1);
      if (c == _code) continue;
      String? id;
      var name = 'حساب عام';
      if (c != 'ع') {
        Map<String, dynamic>? f;
        for (final s in widget.suppliers) {
          final sc = '${s['x_code'] ?? ''}'.isEmpty
              ? _two('${s['x_name']}')
              : '${s['x_code']}';
          if (sc == c) {
            f = s;
            break;
          }
        }
        if (f == null) continue;
        id = '${f['x_id']}';
        name = '${f['x_name']}';
      }
      placed.add({'x_id': id, 'x_code': c, 'x_name': name, 'qty': q});
    }
    final r = await _pickParty(context,
        title: 'مورد «${widget.item['i_name']}»',
        rows: rows,
        generalLabel: cur == null ? null : 'حساب عام',
        placed: placed);
    if (r == null || !mounted) return;
    if (r['remove'] == true) {
      try {
        await supabase.rpc('purchase_line_set', params: {
          'p_supplier': r['x_id'],
          'p_item': '${widget.item['i_no']}',
          'p_qty': 0,
        });
      } catch (e) {
        if (mounted) toastOf(context, arabicError(e), error: true);
        return;
      }
      final it = widget.item;
      final m = <String, String>{};
      for (final e in '${it['i_open'] ?? ''}'.split(',')) {
        if (e.isEmpty) continue;
        final k = e.lastIndexOf(':');
        m[k < 0 ? e : e.substring(0, k)] = k < 0 ? '' : e.substring(k + 1);
      }
      m.remove('${r['x_code']}');
      it['i_open'] = [for (final e in m.entries) e.value.isEmpty ? e.key : '${e.key}:${e.value}'].join(',');
      if (mounted) setState(() {});
      await widget.onSaved();
      if (mounted) toastOf(context, 'أُزيل التسجيل من ${r['x_code']}');
      return;
    }
    final target = r['x_id'] == null ? null : '${r['x_id']}';
    final xc = '${r['x_code'] ?? ''}';
    final code = target == null
        ? 'ع'
        : (xc.isEmpty ? _two('${r['x_name']}') : xc);
    if (_qty > 0) await _commitNow();
    if (_qty > 0 && _lineId != null) {
      try {
        await supabase.rpc('purchase_line_move', params: {
          'p_line': _lineId,
          'p_supplier': target,
          'p_copy': false,
        });
      } catch (e) {
        if (mounted) toastOf(context, arabicError(e), error: true);
        return;
      }
      final moved = _qty;
      // السطر انتقل: نمسح رمز المورد الحالي ونضيف رمز المورد الجديد بكميته
      final old = _code;
      setState(() {
        _qty = 0;
        _ctl.text = '';
        _lineId = null;
        _inOrder = false;
        _custName = '';
        _tgtOn = false;
      });
      final it = widget.item;
      final m = <String, String>{};
      for (final e in '${it['i_open'] ?? ''}'.split(',')) {
        if (e.isEmpty) continue;
        final k = e.lastIndexOf(':');
        m[k < 0 ? e : e.substring(0, k)] = k < 0 ? '' : e.substring(k + 1);
      }
      m.remove(old);
      m[code] = _qtyText(moved);
      it['i_open'] = [for (final e in m.entries) '${e.key}:${e.value}'].join(',');
      it['i_cur_qty'] = null;
      it['i_line'] = null;
      it['i_cur_customer'] = '';
      if (mounted) setState(() {});
      await widget.onSaved();
      if (mounted) toastOf(context, 'نُقل إلى $code');
    } else {
      setState(() {
        _tgtOn = true;
        _tgtId = target;
        _tgtCode = code;
      });
      if (mounted) toastOf(context, 'المورد المؤقت لهذا الصنف: $code — حدّد الكمية');
    }
  }

  Widget _chip(String t, {required bool open, bool current = false}) {
    final Color c = current
        ? const Color(0xFF16A34A)
        : (open ? brandGoldDark : const Color(0xFF9CA3AF));
    return Container(
      margin: const EdgeInsetsDirectional.only(end: 4, top: 2),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: open ? c.withOpacity(0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.withOpacity(open ? 0.6 : 0.5)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(open ? Icons.shopping_cart_outlined : Icons.history, size: 11, color: c),
        const SizedBox(width: 3),
        Text(t,
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: c)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final stock = it['i_qty'];
    final stockN = toNum(stock);
    final openMap = <String, String>{};
    final open = <String>[];
    for (final e in '${it['i_open'] ?? ''}'.split(',')) {
      if (e.isEmpty) continue;
      final k = e.lastIndexOf(':');
      final c = k < 0 ? e : e.substring(0, k);
      open.add(c);
      openMap[c] = k < 0 ? '' : e.substring(k + 1);
    }
    final hist = '${it['i_hist'] ?? ''}'
        .split(',')
        .where((e) => e.isNotEmpty && !open.contains(e))
        .toList();
    final cost = it['i_cost'];
    final elsewhere = open.any((c) => c != _code);
    final Color bCol = _qty > 0
        ? brandGold
        : (elsewhere
            ? const Color(0xFF7C3AED)
            : (stockN <= 0 ? const Color(0xFFDC2626) : const Color(0xFFE5E7EB)));
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 6),
      decoration: BoxDecoration(
        color: _qty > 0 ? const Color(0xFFFFFBEA) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: bCol, width: bCol == const Color(0xFFE5E7EB) ? 1 : 1.4),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${it['i_name']}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
              Text('${it['i_no']}',
                  style: const TextStyle(fontSize: 11, color: Color(0xFF8A93A0))),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Text('الكمية',
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF4B5563))),
              const SizedBox(width: 6),
              Container(
                constraints: const BoxConstraints(minWidth: 36),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: (stock == null
                          ? const Color(0xFF9CA3AF)
                          : (stockN <= 0 ? const Color(0xFFDC2626) : const Color(0xFF16A34A)))
                      .withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(stock == null ? '—' : _qtyText(stock),
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: stock == null
                            ? const Color(0xFF6B7280)
                            : (stockN <= 0
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF15803D)))),
              ),
            ]),
            if (cost != null)
              Text('تكلفة ${formatAmount(toNum(cost))}',
                  style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF374151))),
          ]),
        ]),
        const SizedBox(height: 4),
        Row(children: [
          if (_canEdit) ...[
            _stepBtn(Icons.add, () => _bump(1), filled: true),
            InkWell(
              onTap: _pickQty,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 54,
                height: 30,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _qty > 0 ? const Color(0xFFFFF8E1) : Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: _qty > 0 ? brandGold : const Color(0xFFD1D5DB)),
                ),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(_qty > 0 ? _qtyText(_qty) : '0',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: _qty > 0 ? brandGoldDark : const Color(0xFF9CA3AF))),
                  const Icon(Icons.arrow_drop_down, size: 18, color: Color(0xFF6B7280)),
                ]),
              ),
            ),
            _stepBtn(Icons.remove, () => _bump(-1)),
            InkWell(
              onTap: _pickCustomer,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                    _custName.isEmpty ? Icons.person_add_alt : Icons.person,
                    size: 21,
                    color: _custName.isEmpty
                        ? const Color(0xFF8A93A0)
                        : const Color(0xFF2563EB)),
              ),
            ),
            InkWell(
              onTap: _pickSupplier,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(Icons.swap_horiz,
                    size: 22,
                    color: _tgtOn ? brandGoldDark : const Color(0xFF8A93A0)),
              ),
            ),
          ],
          const SizedBox(width: 6),
          Expanded(
            child: Wrap(children: [
              for (final c in open)
                _chip(
                    (c == _code && _qty > 0)
                        ? '$c × ${_qtyText(_qty)}'
                        : ((openMap[c] ?? '').isEmpty ? c : '$c × ${openMap[c]}'),
                    open: true,
                    current: c == _code && _qty > 0),
              for (final c in hist) _chip(c, open: false),
              if (_custName.isNotEmpty)
                Container(
                  margin: const EdgeInsetsDirectional.only(end: 4, top: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.person, size: 11, color: Color(0xFF2563EB)),
                    const SizedBox(width: 3),
                    Text(_custName,
                        style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF2563EB))),
                  ]),
                ),
            ]),
          ),
        ]),
      ]),
    );
  }

  Widget _stepBtn(IconData i, VoidCallback f, {bool filled = false}) => InkWell(
        onTap: f,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: filled ? brandGold : const Color(0xFFF1F2F4),
          ),
          child: Icon(i, size: 18, color: brandDark),
        ),
      );
}

// ============================================================ تبويب «الدفتر»
class _LedgerTab extends StatefulWidget {
  final void Function(String? supplierId) onAddItems;
  const _LedgerTab({super.key, required this.onAddItems});
  @override
  State<_LedgerTab> createState() => _LedgerTabState();
}

class _LedgerTabState extends State<_LedgerTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  List<Map<String, dynamic>> _orders = [];
  bool _closed = false;
  bool _loading = true;
  Object? _err;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    try {
      _orders = _rows(await supabase
          .rpc('purchases_orders', params: {'p_closed': _closed}));
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  String _statusText(String s) =>
      s == 'draft' ? 'مسودة' : (s == 'sent' ? 'مُرسلة' : 'مغلقة');
  Color _statusColor(String s) => s == 'draft'
      ? const Color(0xFF6B7280)
      : (s == 'sent' ? brandGoldDark : const Color(0xFF16A34A));

  Future<void> _open(Map<String, dynamic> o) async {
    final r = await Navigator.of(context).push<Map<String, dynamic>>(
        MaterialPageRoute(builder: (_) => _OrderPage(order: o)));
    if (r != null && r['goto'] == true) {
      widget.onAddItems(r['supplier'] as String?);
    }
    reload();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
        children: [
          Row(children: [
            ChoiceChip(
              label: const Text('المفتوحة'),
              selected: !_closed,
              selectedColor: const Color(0xFFFFF1C2),
              onSelected: (_) {
                setState(() => _closed = false);
                reload();
              },
            ),
            const SizedBox(width: 8),
            ChoiceChip(
              label: const Text('المغلقة'),
              selected: _closed,
              selectedColor: const Color(0xFFFFF1C2),
              onSelected: (_) {
                setState(() => _closed = true);
                reload();
              },
            ),
          ]),
          const SizedBox(height: 8),
          if (_err != null)
            Padding(
                padding: const EdgeInsets.all(12),
                child: Text(arabicError(_err!)))
          else if (_orders.isEmpty)
            const Padding(
                padding: EdgeInsets.all(30),
                child: Center(
                    child: Text('لا توجد طلبيات. أضف أصناف من تبويب «طلبيات».')))
          else
            for (final o in _orders)
              Card(
                elevation: 0,
                color: Colors.white,
                margin: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _open(o),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      _codeDot('${o['o_code']}', size: 40),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${o['o_name']}',
                                  style: const TextStyle(
                                      fontSize: 14.5, fontWeight: FontWeight.w900)),
                              const SizedBox(height: 2),
                              Text(
                                  'طلبية #${o['o_no']} • ${o['o_lines']} صنف • ${_qtyText(o['o_qty'])} قطعة'
                                  '${toNum(o['o_found']) > 0 ? ' • وُجد ${o['o_found']}' : ''}',
                                  style: const TextStyle(
                                      fontSize: 12, color: Color(0xFF6B7280))),
                            ]),
                      ),
                      Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(
                          color: _statusColor('${o['o_status']}').withOpacity(0.13),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(_statusText('${o['o_status']}'),
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                                color: _statusColor('${o['o_status']}'))),
                      ),
                    ]),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

// ============================================================ صفحة طلبية
class _OrderPage extends StatefulWidget {
  final Map<String, dynamic> order;
  const _OrderPage({required this.order});
  @override
  State<_OrderPage> createState() => _OrderPageState();
}

class _OrderPageState extends State<_OrderPage> {
  List<Map<String, dynamic>> _lines = [];
  List<Map<String, dynamic>> _suppliers = [];
  List<Map<String, dynamic>> _customers = [];
  late String _status = '${widget.order['o_status']}';
  bool _loading = true;
  bool _busy = false;
  bool _showFound = false;
  String _search = '';
  Object? _err;
  // تحديد عدة أصناف (ضغطة مطوّلة) لتنفيذ «وُجد» أو «حذف» جماعي
  final Set<String> _sel = {};
  bool get _selMode => _sel.isNotEmpty;

  void _toggleSel(Map<String, dynamic> l) {
    final k = '${l['l_id']}';
    setState(() => _sel.contains(k) ? _sel.remove(k) : _sel.add(k));
  }

  List<Map<String, dynamic>> get _selLines =>
      [for (final l in _lines) if (_sel.contains('${l['l_id']}')) l];

  Future<void> _bulkMove() async {
    final ls = _selLines;
    if (ls.isEmpty) return;
    final rows = [
      for (final x in _suppliers)
        if ('${x['x_id']}' != (_supId ?? '')) x
    ];
    final r = await _pickParty(context,
        title: 'نقل ${ls.length} صنف إلى',
        rows: rows,
        generalLabel: _supId == null ? null : 'حساب عام');
    if (r == null) return;
    await _run(() async {
      final infos = <dynamic>[];
      for (final l in ls) {
        final info = await supabase.rpc('purchase_line_move', params: {
          'p_line': l['l_id'],
          'p_supplier': r['x_id'],
          'p_copy': false,
        });
        if (info is Map) infos.add(info);
      }
      if (infos.isNotEmpty) {
        _undoStack.add({
          'label': 'نقل ${infos.length} صنف',
          'fn': () async {
            for (final info in infos) {
              await supabase.rpc('purchase_move_undo', params: {'p_info': info});
            }
          },
        });
      }
      _sel.clear();
    }, ok: 'تم نقل ${ls.length} صنف إلى دفتر المورد');
  }

  Future<void> _bulkDelete() async {
    final ls = _selLines;
    if (ls.isEmpty) return;
    final ok = await confirmDialog(context,
        title: 'حذف الأصناف المحددة',
        message: 'حذف ${ls.length} صنف من هذه الطلبية؟',
        confirmText: 'حذف',
        confirmColor: const Color(0xFFDC2626));
    if (!ok) return;
    await _run(() async {
      final rows = <dynamic>[];
      for (final l in ls) {
        final row = await supabase
            .rpc('purchase_line_qty', params: {'p_line': l['l_id'], 'p_qty': 0});
        if (row is Map) rows.add(row);
      }
      if (rows.isNotEmpty) {
        _undoStack.add({
          'label': 'حذف ${rows.length} صنف',
          'fn': () async {
            for (final row in rows) {
              await supabase.rpc('purchase_line_restore', params: {'p_row': row});
            }
          },
        });
      }
      _sel.clear();
    }, ok: 'تم حذف ${ls.length} صنف');
  }

  String get _id => '${widget.order['o_id']}';
  String? get _supId =>
      widget.order['o_supplier_id'] == null ? null : '${widget.order['o_supplier_id']}';
  bool get _edit => can('purchases_edit');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _lines = _rows(await supabase
          .rpc('purchase_order_lines', params: {'p_order': _id}));
      if (_suppliers.isEmpty) {
        _suppliers = _rows(await supabase
            .rpc('purchases_parties', params: {'p_kind': 'supplier'}));
        _customers = _rows(await supabase
            .rpc('purchases_parties', params: {'p_kind': 'customer'}));
      }
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  // سجل الحركات للتراجع (حذف / وُجد / نقل أو نسخ)
  final List<Map<String, dynamic>> _undoStack = [];

  Future<void> _undoLast() async {
    if (_busy || _undoStack.isEmpty) return;
    final e = _undoStack.removeLast();
    setState(() => _busy = true);
    try {
      await (e['fn'] as Future<void> Function())();
      if (mounted) toastOf(context, 'تم التراجع: ${e['label']}');
      await _load();
    } catch (err) {
      if (mounted) toastOf(context, arabicError(err), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _deleteLine(Map<String, dynamic> l) async {
    final row = await supabase
        .rpc('purchase_line_qty', params: {'p_line': l['l_id'], 'p_qty': 0});
    if (row is Map) {
      _undoStack.add({
        'label': 'حذف «${l['l_name']}»',
        'fn': () async {
          await supabase.rpc('purchase_line_restore', params: {'p_row': row});
        },
      });
    }
  }

  Future<void> _run(Future<void> Function() job, {String? ok}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
      if (ok != null && mounted) toastOf(context, ok);
      await _load();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _editQty(Map<String, dynamic> l) async {
    final c = TextEditingController(text: _qtyText(l['l_qty']));
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('${l['l_name']}', style: const TextStyle(fontSize: 14)),
          content: TextField(
            controller: c,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'الكمية'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, c.text), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (v == null) return;
    final n = num.tryParse(v.replaceAll(',', '').trim());
    if (n == null || n <= 0) return;
    _run(() => supabase.rpc('purchase_line_qty',
        params: {'p_line': l['l_id'], 'p_qty': n}));
  }

  Future<void> _customer(Map<String, dynamic> l) async {
    final r = await _pickParty(context,
        title: 'ربط الصنف بعميل',
        rows: _customers,
        clearLabel: '${l['l_customer'] ?? ''}'.isEmpty ? null : 'إزالة العميل');
    if (r == null) return;
    _run(() => supabase.rpc('purchase_line_customer', params: {
          'p_line': l['l_id'],
          'p_customer': r['clear'] == true ? null : r['x_id'],
        }));
  }

  Future<void> _move(Map<String, dynamic> l, bool copy) async {
    final rows = [
      for (final s in _suppliers)
        if ('${s['x_id']}' != (_supId ?? '')) s
    ];
    final r = await _pickParty(context,
        title: copy ? 'نسخ «${l['l_name']}» إلى' : 'نقل «${l['l_name']}» إلى',
        rows: rows,
        generalLabel: _supId == null ? null : 'حساب عام');
    if (r == null) return;
    await _run(() async {
      final info = await supabase.rpc('purchase_line_move', params: {
        'p_line': l['l_id'],
        'p_supplier': r['x_id'],
        'p_copy': copy,
      });
      if (info is Map) {
        _undoStack.add({
          'label': '${copy ? 'نسخ' : 'نقل'} «${l['l_name']}»',
          'fn': () async {
            await supabase.rpc('purchase_move_undo', params: {'p_info': info});
          },
        });
      }
    }, ok: copy ? 'تم النسخ إلى مسودة المورد' : 'تم النقل إلى مسودة المورد');
  }

  Future<void> _delete(Map<String, dynamic> l) async {
    final ok = await confirmDialog(context,
        title: 'حذف الصنف',
        message: 'حذف «${l['l_name']}» من هذه الطلبية؟',
        confirmText: 'حذف',
        confirmColor: const Color(0xFFDC2626));
    if (!ok) return;
    _run(() => _deleteLine(l));
  }

  Future<void> _share() async {
    await runExport(context, () => sharePurchaseOrder(widget.order, _lines));
  }

  Future<void> _send() async {
    final ok = await confirmDialog(context,
        title: 'إرسال الطلبية',
        message:
            'ستُعتبر الطلبية مُرسلة إلى ${widget.order['o_name']}، وسيُنشأ ملف PDF لمشاركته.',
        confirmText: 'إرسال');
    if (!ok) return;
    await _run(() async {
      await supabase.rpc('purchase_order_send', params: {'p_order': _id});
      _status = 'sent';
    });
    if (_status == 'sent' && mounted) await _share();
  }

  Future<void> _close() async {
    final left = _lines.where((l) => l['l_found'] != true).length;
    final ok = await confirmDialog(context,
        title: 'إغلاق الطلبية',
        message: left == 0
            ? 'كل الأصناف وُجدت. تُغلق الطلبية.'
            : 'الأصناف التي لم تُوجد ($left) ستعود إلى مسودة جديدة لنفس المورد لتُرسل لاحقًا أو تُنقل.',
        confirmText: 'إغلاق');
    if (!ok) return;
    try {
      final n = await supabase.rpc('purchase_order_close', params: {'p_order': _id});
      if (!mounted) return;
      toastOf(context, '$n' == '0' ? 'تم إغلاق الطلبية' : 'أُغلقت الطلبية ونُقل $n صنف إلى المسودة');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  Future<void> _deleteOrder() async {
    final ok = await confirmDialog(context,
        title: _status == 'draft' ? 'حذف المسودة' : 'حذف الطلبية',
        message: _status == 'draft'
            ? 'حذف المسودة بكل أصنافها؟'
            : 'حذف هذه الطلبية ${_status == 'sent' ? 'المُرسلة' : 'المغلقة'} نهائيًا بكل أصنافها؟',
        confirmText: 'حذف',
        confirmColor: const Color(0xFFDC2626));
    if (!ok) return;
    try {
      await supabase.rpc('purchase_order_delete', params: {'p_order': _id});
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  // سحب الصنف يمينًا: حذف (مسودة) أو تعليم "وُجد" وإخفاء (مرسلة)
  Widget _lineTile(Map<String, dynamic> l) {
    final t = _lineTileInner(l);
    if (!_edit || _status == 'closed') return t;
    final sel = _sel.contains('${l['l_id']}');
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: _busy ? null : () => _toggleSel(l),
      onTap: _selMode ? () => _toggleSel(l) : null,
      child: Container(
        decoration: BoxDecoration(
          color: sel ? brandGold.withOpacity(0.22) : null,
          borderRadius: BorderRadius.circular(12),
          border: sel ? Border.all(color: brandGold, width: 1.5) : null,
        ),
        child: IgnorePointer(ignoring: _selMode, child: t),
      ),
    );
  }

  Widget _lineTileInner(Map<String, dynamic> l) {
    final body = _lineBody(l);
    if (!_edit || _status == 'closed' || _selMode) return body;
    final isDraft = _status == 'draft';
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // اتجاه السحب الفعلي: يمين = حذف/وُجد ، يسار = نقل إلى مورد آخر
    final rightDir =
        rtl ? DismissDirection.endToStart : DismissDirection.startToEnd;
    Widget bgOf(Color c, IconData i, String t, Alignment al) => Container(
          margin: const EdgeInsets.only(bottom: 6),
          decoration:
              BoxDecoration(color: c, borderRadius: BorderRadius.circular(12)),
          alignment: al,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(i, color: Colors.white),
            const SizedBox(width: 6),
            Text(t,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w800)),
          ]),
        );
    // الخلفية تظهر على الجهة التي جاء منها السحب
    final rightBg = isDraft
        ? bgOf(const Color(0xFFDC2626), Icons.delete_outline, 'حذف',
            Alignment.centerLeft)
        : bgOf(const Color(0xFF16A34A), Icons.check_circle_outline, 'وُجد',
            Alignment.centerLeft);
    final leftBg = bgOf(const Color(0xFF2563EB), Icons.swap_horiz,
        'نقل إلى مورد آخر', Alignment.centerRight);
    final canFound = !(l['l_found'] == true);
    return Dismissible(
      key: ValueKey('ln_${l['l_id']}_$_status'),
      direction: DismissDirection.horizontal,
      // background = startToEnd ، secondaryBackground = endToStart
      background: rtl ? leftBg : rightBg,
      secondaryBackground: rtl ? rightBg : leftBg,
      confirmDismiss: (d) async {
        if (d == rightDir) {
          if (isDraft) {
            await _run(() => _deleteLine(l));
          } else if (canFound) {
            await _run(() async {
              await supabase.rpc('purchase_line_found',
                  params: {'p_line': l['l_id'], 'p_found': true});
              _undoStack.add({
                'label': 'وُجد «${l['l_name']}»',
                'fn': () async {
                  await supabase.rpc('purchase_line_found',
                      params: {'p_line': l['l_id'], 'p_found': false});
                },
              });
            });
          }
        } else {
          await _move(l, false);
        }
        return false; // القائمة تُحدَّث من الخادم
      },
      child: body,
    );
  }

  Widget _lineBody(Map<String, dynamic> l) {
    final found = l['l_found'] == true;
    final sent = _status == 'sent';
    final cust = '${l['l_customer'] ?? ''}';
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(6, 8, 4, 8),
      decoration: BoxDecoration(
        color: found ? const Color(0xFFF0FDF4) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: found ? const Color(0xFF86EFAC) : const Color(0xFFE5E7EB)),
      ),
      child: Row(children: [
        if (sent && _edit)
          Checkbox(
            value: found,
            activeColor: const Color(0xFF16A34A),
            onChanged: _busy
                ? null
                : (v) => _run(() => supabase.rpc('purchase_line_found',
                    params: {'p_line': l['l_id'], 'p_found': v == true})),
          )
        else
          const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${l['l_name']}',
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    decoration: found ? TextDecoration.lineThrough : null,
                    color: found ? const Color(0xFF6B7280) : null)),
            const SizedBox(height: 2),
            Wrap(spacing: 8, children: [
              Text('المتوفر ${l['l_stock'] == null ? '—' : _qtyText(l['l_stock'])}',
                  style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280))),
              if (l['l_cost'] != null)
                Text('تكلفة ${formatAmount(toNum(l['l_cost']))}',
                    style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280))),
              if (cust.isNotEmpty)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.person, size: 12, color: Color(0xFF2563EB)),
                  const SizedBox(width: 2),
                  Text(cust,
                      style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF2563EB))),
                ]),
            ]),
          ]),
        ),
        InkWell(
          onTap: (_edit && _status != 'closed') ? () => _editQty(l) : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF8E1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(_qtyText(l['l_qty']),
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w900, color: brandGoldDark)),
          ),
        ),
        if (_edit && _status != 'closed') ...[
          InkWell(
            onTap: () => _editQty(l),
            borderRadius: BorderRadius.circular(20),
            child: const Padding(
              padding: EdgeInsets.all(7),
              child: Icon(Icons.edit_outlined, size: 20, color: Color(0xFF2563EB)),
            ),
          ),
          InkWell(
            onTap: () => _delete(l),
            borderRadius: BorderRadius.circular(20),
            child: const Padding(
              padding: EdgeInsets.all(7),
              child: Icon(Icons.delete_outline, size: 20, color: Color(0xFFDC2626)),
            ),
          ),
          PopupMenuButton<String>(
            padding: EdgeInsets.zero,
            onSelected: (v) {
              switch (v) {
                case 'cust':
                  _customer(l);
                  break;
                case 'move':
                  _move(l, false);
                  break;
                case 'copy':
                  _move(l, true);
                  break;
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'cust', child: Text('ربط عميل')),
              PopupMenuItem(value: 'move', child: Text('نقل إلى مورد آخر')),
              PopupMenuItem(value: 'copy', child: Text('نسخ إلى مورد آخر')),
            ],
          ),
        ] else
          const SizedBox(width: 8),
      ]),
    );
  }

  Widget _bar() {
    Widget btn(IconData i, String t, VoidCallback f, {bool primary = false}) =>
        Expanded(
          child: SizedBox(
            height: 46,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: primary ? brandGold : const Color(0xFF2A3136),
                foregroundColor: primary ? brandDark : brandGold,
              ),
              onPressed: _busy ? null : f,
              icon: Icon(i, size: 19),
              label: Text(t,
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
            ),
          ),
        );
    final children = <Widget>[];
    if (_selMode && _edit && _status != 'closed') {
      children.add(btn(Icons.close, 'إلغاء (${_sel.length})',
          () => setState(() => _sel.clear())));
      if (_sel.length > 1) {
        children.add(const SizedBox(width: 8));
        children.add(btn(Icons.swap_horiz, 'نقل لمورد', _bulkMove,
            primary: true));
        children.add(const SizedBox(width: 8));
        children.add(btn(Icons.delete_outline, 'حذف', _bulkDelete));
      }
    } else if (_status == 'draft' && _edit) {
      children.add(btn(Icons.add, 'إضافة أصناف',
          () => Navigator.pop(context, {'goto': true, 'supplier': _supId})));
      children.add(const SizedBox(width: 8));
      children.add(btn(Icons.send, 'إرسال', _send, primary: true));
    } else if (_status == 'sent' && _edit) {
      children.add(btn(Icons.picture_as_pdf_outlined, 'طباعة / مشاركة', _share));
      children.add(const SizedBox(width: 8));
      children.add(btn(Icons.task_alt, 'إغلاق الطلبية', _close, primary: true));
    } else {
      children.add(btn(Icons.picture_as_pdf_outlined, 'طباعة / مشاركة', _share));
    }
    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(12, 8, 12, 8 + navBarLift),
      child: Row(children: children),
    );
  }

  @override
  Widget build(BuildContext context) {
    final display = <Object>[];
    String? last;
    final hideFound = _status == 'sent' && !_showFound;
    final foundCount = _lines.where((l) => l['l_found'] == true).length;
    final words = _search
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    for (final l in _lines) {
      if (hideFound && l['l_found'] == true) continue;
      if (words.isNotEmpty) {
        final hay =
            '${l['l_name']} ${l['l_item_no']} ${l['l_customer'] ?? ''} ${l['l_group'] ?? ''}'
                .toLowerCase();
        if (!words.every(hay.contains)) continue;
      }
      final g = ('${l['l_group'] ?? ''}').trim().isEmpty ? _noGroup : '${l['l_group']}';
      if (g != last) {
        display.add(g);
        last = g;
      }
      display.add(l);
    }
    num total = 0;
    for (final l in _lines) {
      if (l['l_found'] != true) total += toNum(l['l_qty']);
    }
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: brandDark,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text('${widget.order['o_name']} • #${widget.order['o_no']}',
            style: const TextStyle(
                fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white)),
        actions: [
          if (_edit && _status != 'closed')
            IconButton(
                tooltip: _undoStack.isEmpty
                    ? 'لا توجد حركة للتراجع'
                    : 'تراجع عن: ${_undoStack.last['label']}',
                icon: Badge(
                  isLabelVisible: _undoStack.isNotEmpty,
                  label: Text('${_undoStack.length}'),
                  child: const Icon(Icons.undo),
                ),
                onPressed:
                    (_busy || _undoStack.isEmpty) ? null : _undoLast),
          if (_status == 'draft')
            IconButton(
                tooltip: 'طباعة / مشاركة PDF',
                icon: const Icon(Icons.picture_as_pdf_outlined),
                onPressed: _busy ? null : _share),
          if (_status == 'draft' && _edit)
            IconButton(
                tooltip: 'إضافة صنف غير موجود في القائمة',
                icon: const Icon(Icons.playlist_add),
                onPressed: _busy
                    ? null
                    : () async {
                        final done = await _addCustomItem(context,
                            supplierId: _supId, customers: _customers);
                        if (done) await _load();
                      }),
          if (_edit)
            IconButton(
                tooltip: _status == 'draft' ? 'حذف المسودة' : 'حذف الطلبية',
                icon: const Icon(Icons.delete_outline),
                onPressed: _deleteOrder),
        ],
      ),
      bottomNavigationBar: _loading ? null : _bar(),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _err != null
              ? Center(child: Text(arabicError(_err!)))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
                  children: [
                    Text(
                        '${_lines.length} صنف • المطلوب ${_qtyText(total)} قطعة'
                        '${_status == 'sent' ? ' • اسحب يمينًا: وُجد • يسارًا: نقل لمورد آخر' : ''}'
                        '${_edit && _status != 'closed' ? ' • ضغطة مطوّلة: تحديد عدة أصناف' : ''}'
                        '${_status == 'draft' && _edit ? ' • اسحب يمينًا: حذف • يسارًا: نقل لمورد آخر' : ''}',
                        style: const TextStyle(
                            fontSize: 12.5, color: Color(0xFF6B7280))),
                    if (_lines.length > 6 || _search.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: TextField(
                          onChanged: (v) => setState(() => _search = v.trim()),
                          decoration: InputDecoration(
                            hintText: 'بحث في هذه الطلبية (اسم الصنف أو العميل)',
                            prefixIcon: const Icon(Icons.search),
                            isDense: true,
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide:
                                    const BorderSide(color: Color(0xFFE5E7EB))),
                          ),
                        ),
                      ),
                    if (_status == 'sent' && foundCount > 0)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          onPressed: () =>
                              setState(() => _showFound = !_showFound),
                          icon: Icon(
                              _showFound
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 18),
                          label: Text(_showFound
                              ? 'إخفاء الموجود ($foundCount)'
                              : 'إظهار الموجود ($foundCount)'),
                        ),
                      ),
                    for (final d in display)
                      if (d is String)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                          child: Row(children: [
                            Container(
                                width: 4,
                                height: 16,
                                decoration: BoxDecoration(
                                    color: brandGold,
                                    borderRadius: BorderRadius.circular(2))),
                            const SizedBox(width: 8),
                            Text(d,
                                style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w900,
                                    color: brandGoldDark)),
                          ]),
                        )
                      else
                        _lineTile(d as Map<String, dynamic>),
                  ],
                ),
    );
  }
}
