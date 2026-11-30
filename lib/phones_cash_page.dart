import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_state.dart';
import 'brand.dart';
import 'ops_actions.dart';
import 'pdf_export.dart';
import 'utils.dart';

final _sb = Supabase.instance.client;

const _green = Color(0xFF15803D);
const _red = Color(0xFFB91C1C);
const _curCodes = ['YER', 'USD', 'SAR'];
const _curNames = {'YER': 'ريال يمني', 'USD': 'دولار', 'SAR': 'ريال سعودي'};
const _curShort = {'YER': 'يمني', 'USD': 'دولار', 'SAR': 'سعودي'};

List<Map<String, dynamic>> _rows(dynamic res) => (res as List)
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList();

String _sideWord(String side) => side == 'credit' ? 'له' : 'عليه';

/// نص الرصيد: «له 1,000» أو «عليه 500»
String _balText(num v) {
  if (v == 0) return '0';
  return '${v > 0 ? 'له' : 'عليه'} ${formatAmount(v.abs())}';
}

Color _balColor(num v) => v > 0 ? _green : (v < 0 ? _red : Colors.grey);

Future<String?> _pickFrom(
    BuildContext context, String title, List<MapEntry<String, String>> items) {
  return showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(title,
                style: const TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 15, color: brandDark)),
          ),
          for (final it in items)
            ListTile(
              title: Text(it.value),
              onTap: () => Navigator.pop(ctx, it.key),
            ),
        ],
      ),
    ),
  );
}



/// يضع فاصل الآلاف أثناء كتابة المبلغ (1,234,567.50) ويحوّل الأرقام العربية للاتينية
class ThousandsFormatter extends TextInputFormatter {
  static String format(String raw) {
    var t = latinDigits(raw).replaceAll(',', '').replaceAll('٫', '.');
    t = t.replaceAll(RegExp(r'[^0-9.]'), '');
    final dot = t.indexOf('.');
    var intPart = dot < 0 ? t : t.substring(0, dot);
    var frac = dot < 0 ? null : t.substring(dot + 1).replaceAll('.', '');
    if (frac != null && frac.length > 2) frac = frac.substring(0, 2);
    final b = StringBuffer();
    for (var i = 0; i < intPart.length; i++) {
      if (i > 0 && (intPart.length - i) % 3 == 0) b.write(',');
      b.write(intPart[i]);
    }
    return frac == null ? b.toString() : '${b.toString()}.$frac';
  }

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final f = format(newValue.text);
    return TextEditingValue(
      text: f,
      selection: TextSelection.collapsed(offset: f.length),
    );
  }
}

// ═════════════════════════ بطاقة القيد المشتركة ═════════════════════════

/// قيد مختصر يتوسّع عند النقر: بيانات مفصّلة + أزرار (سجل/تعديل/حذف/مشاركة/حفظ صورة)
class PcEntryTile extends StatefulWidget {
  final Map<String, dynamic> r;
  final bool showAccount; // في قائمة العمليات نعرض اسم الحساب
  final bool showBalance; // في الكشف نعرض الرصيد بعد القيد
  final bool canEdit;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onHistory;
  const PcEntryTile({
    super.key,
    required this.r,
    required this.onEdit,
    required this.onDelete,
    required this.onHistory,
    this.showAccount = false,
    this.showBalance = false,
    this.canEdit = false,
  });

  @override
  State<PcEntryTile> createState() => _PcEntryTileState();
}

class _PcEntryTileState extends State<PcEntryTile> {
  bool _open = false;
  final _shot = GlobalKey();

  Map<String, dynamic> get r => widget.r;
  bool get _credit => r['e_side'] == 'credit';
  Color get _color => _credit ? _green : _red;
  String get _curWord => _curShort['${r['e_cur']}'] ?? '';

  String _shareText() {
    final b = StringBuffer();
    b.writeln('قيد رقم ${r['e_no']}');
    b.writeln('التاريخ: ${formatDateTime('${r['e_at']}')}');
    if (widget.showAccount && '${r['e_acc_name'] ?? ''}'.isNotEmpty) {
      b.writeln('الحساب: ${r['e_acc_name']}');
    }
    b.write(_credit ? 'قيدنا لكم مبلغ ' : 'قيدنا عليكم مبلغ ');
    b.write('${formatAmount(toNum(r['e_amount']))} $_curWord');
    if ('${r['e_desc']}'.trim().isNotEmpty) {
      b.write(' مقابل ${r['e_desc']}');
    }
    b.writeln('.');
    if (widget.showBalance) {
      b.writeln('الرصيد: ${_balText(toNum(r['e_bal']))} $_curWord');
    }
    return b.toString().trim();
  }

  Future<void> _share() async {
    try {
      await SharePlus.instance.share(ShareParams(text: _shareText()));
    } catch (e) {
      if (mounted) toastOf(context, 'تعذّرت المشاركة', error: true);
    }
  }

  Future<void> _saveImage() async {
    try {
      final b = _shot.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (b == null) return;
      final img = await b.toImage(pixelRatio: 3);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final Uint8List bytes = data.buffer.asUint8List();
      await Gal.putImageBytes(bytes);
      if (mounted) toastOf(context, 'تم حفظ العملية كصورة في المعرض');
    } catch (e) {
      debugPrint('save image failed: $e');
      if (mounted) toastOf(context, 'تعذّر حفظ الصورة', error: true);
    }
  }

  Widget _kv(String k, String v, {Color? color, bool bold = false}) {
    if (v.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
              width: 86,
              child: Text(k,
                  style: const TextStyle(
                      fontSize: 12, color: Color(0xFF5B6572)))),
          Expanded(
              child: Text(v,
                  style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: color ?? brandDark,
                      fontWeight: bold ? FontWeight.w800 : FontWeight.w500))),
        ],
      ),
    );
  }

  Widget _act(IconData icon, String label, Color color, VoidCallback onTap) =>
      Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 22, color: color),
                const SizedBox(height: 2),
                Text(label, style: TextStyle(fontSize: 10, color: color)),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final amount = toNum(r['e_amount']);
    final desc = '${r['e_desc']}'.trim();
    final other = '${r['e_other']}';
    final title = widget.showAccount && '${r['e_acc_name'] ?? ''}'.isNotEmpty
        ? '${r['e_acc_name']}'
        : (other.isNotEmpty ? 'إلى حساب: $other' : 'قيد #${r['e_no']}');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _open ? brandGold : const Color(0xFFE5E7EB)),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: _color.withOpacity(0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                        _credit ? Icons.south_west : Icons.north_east,
                        size: 18,
                        color: _color),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                                color: brandDark)),
                        if (widget.showAccount && other.isNotEmpty)
                          Text('إلى حساب: $other',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 12, color: Color(0xFF5B6572))),
                        if (desc.isNotEmpty)
                          Text(desc,
                              maxLines: _open ? 4 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 12, color: Color(0xFF374151))),
                        Text(formatDateTime('${r['e_at']}'),
                            style: const TextStyle(
                                fontSize: 11, color: Color(0xFF9CA3AF))),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('${_sideWord('${r['e_side']}')} ${formatAmount(amount)}',
                          style: TextStyle(
                              color: _color,
                              fontWeight: FontWeight.w900,
                              fontSize: 15)),
                      Text(_curWord,
                          style: const TextStyle(
                              fontSize: 11, color: Color(0xFF5B6572))),
                      if (widget.showBalance)
                        Text('الرصيد ${_balText(toNum(r['e_bal']))}',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: _balColor(toNum(r['e_bal'])))),
                    ],
                  ),
                  Icon(_open ? Icons.expand_less : Icons.expand_more,
                      color: const Color(0xFF9CA3AF)),
                ],
              ),
            ),
          ),
          if (_open) ...[
            RepaintBoundary(
              key: _shot,
              child: Container(
                width: double.infinity,
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Divider(height: 14),
                    _kv('رقم القيد', '#${r['e_no']}'),
                    _kv('التاريخ', formatDateTime('${r['e_at']}')),
                    _kv('الحساب', '${r['e_acc_name'] ?? ''}'),
                    _kv('إلى حساب', other),
                    _kv('النوع', _sideWord('${r['e_side']}'),
                        color: _color, bold: true),
                    _kv('المبلغ', '${formatAmount(amount)} ${_curNames['${r['e_cur']}'] ?? ''}',
                        color: _color, bold: true),
                    _kv('البيان', desc),
                    if (widget.showBalance)
                      _kv('الرصيد', _balText(toNum(r['e_bal'])),
                          color: _balColor(toNum(r['e_bal'])), bold: true),
                    _kv('الموظف', '${r['e_by']}'),
                    if (r['e_edited'] == true) _kv('ملاحظة', 'تم تعديل هذا القيد'),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE5E7EB)),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 6, 4),
              child: Row(
                children: [
                  _act(Icons.history, 'السجل', const Color(0xFF5B6572),
                      widget.onHistory),
                  if (widget.canEdit) ...[
                    _act(Icons.edit_outlined, 'تعديل', const Color(0xFF1D4ED8),
                        widget.onEdit),
                    _act(Icons.delete_outline, 'حذف', _red, widget.onDelete),
                  ],
                  _act(Icons.share_outlined, 'مشاركة', _green, _share),
                  _act(Icons.download_outlined, 'حفظ صورة', brandGoldDark,
                      _saveImage),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ═════════════════════════ قائمة الحسابات ═════════════════════════

class PhonesCashPage extends StatefulWidget {
  const PhonesCashPage({super.key});

  @override
  State<PhonesCashPage> createState() => _PhonesCashPageState();
}

class _PhonesCashPageState extends State<PhonesCashPage> {
  List<Map<String, dynamic>> _accs = [];
  bool _loading = true;
  Object? _err;
  bool _reorder = false;

  // قائمة العمليات الأخيرة (10 في كل مرة)
  static const _opsPage = 10;
  final List<Map<String, dynamic>> _ops = [];
  bool _opsLoading = false;
  bool _opsMore = true;
  final _opsCtl = ScrollController();
  final _accCtl = ScrollController();

  @override
  void initState() {
    super.initState();
    _opsCtl.addListener(() {
      if (_opsCtl.hasClients &&
          _opsCtl.position.pixels >= _opsCtl.position.maxScrollExtent - 80) {
        _loadOps();
      }
    });
    _load();
  }

  @override
  void dispose() {
    _opsCtl.dispose();
    _accCtl.dispose();
    super.dispose();
  }

  Future<void> _loadOps({bool reset = false}) async {
    if (_opsLoading) return;
    if (reset) _opsMore = true;
    if (!_opsMore) return;
    setState(() => _opsLoading = true);
    try {
      final off = reset ? 0 : _ops.length;
      final rows = _rows(await _sb.rpc('pc_recent',
          params: {'p_limit': _opsPage, 'p_offset': off}));
      if (reset) _ops.clear();
      _ops.addAll(rows);
      if (rows.length < _opsPage) _opsMore = false;
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
    if (mounted) setState(() => _opsLoading = false);
  }

  Future<void> _addEntry(Map<String, dynamic> a) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _EntrySheet(
        accountId: '${a['a_id']}',
        accountName: '${a['a_name']}',
        accounts: _accs,
        currency: 'YER',
      ),
    );
    if (ok == true) _load();
  }

  Future<void> _opEdit(Map<String, dynamic> r) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _EntrySheet(
        accountId: '${r['e_acc']}',
        accountName: '${r['e_acc_name']}',
        accounts: _accs,
        currency: '${r['e_cur']}',
        entry: r,
      ),
    );
    if (ok == true) _load();
  }

  Future<void> _opDelete(Map<String, dynamic> r) async {
    if (await _pcDelete(context, r)) _load();
  }

  Future<void> _accountPdf(Map<String, dynamic> a) async {
    final bal = Map<String, dynamic>.from((a['a_bal'] ?? {}) as Map);
    final curs = _curCodes.where((c) => toNum(bal[c]) != 0).toList();
    var cur = 'YER';
    if (curs.length == 1) {
      cur = curs.first;
    } else if (curs.length > 1) {
      final v = await _pickFrom(context, 'اختر العملة',
          [for (final c in curs) MapEntry(c, _curNames[c]!)]);
      if (v == null) return;
      cur = v;
    }
    if (!mounted) return;
    await runExport(context, () async {
      final rows = _rows(await _sb.rpc('pc_statement',
          params: {'p_account': a['a_id'], 'p_currency': cur}));
      num debit = 0, credit = 0;
      for (final r in rows) {
        if (r['e_side'] == 'credit') {
          credit += toNum(r['e_amount']);
        } else {
          debit += toNum(r['e_amount']);
        }
      }
      await shareStatementPdf(
        title: 'كشف حساب: ${a['a_name']} (${_curNames[cur]})',
        subtitle: 'كل الفترات',
        summary: [
          MapEntry('مدين', formatAmount(debit)),
          MapEntry('دائن', formatAmount(credit)),
          MapEntry('الرصيد', _balText(credit - debit)),
        ],
        headers: const ['التاريخ', 'البيان', 'إلى حساب', 'مدين', 'دائن', 'الرصيد'],
        rows: [
          for (final r in rows)
            [
              formatDateTime('${r['e_at']}'),
              '${r['e_desc']}',
              '${r['e_other']}',
              r['e_side'] == 'debit' ? formatAmount(toNum(r['e_amount'])) : '',
              r['e_side'] == 'credit' ? formatAmount(toNum(r['e_amount'])) : '',
              _balText(toNum(r['e_bal'])),
            ]
        ],
        flex: const [2.2, 3.2, 2, 1.6, 1.6, 2],
        filename: 'statement_${fileStamp()}.pdf',
      );
    });
  }

  Widget _quick(IconData icon, String label, Color color, VoidCallback onTap) =>
      Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 21, color: color),
                const SizedBox(height: 1),
                Text(label, style: TextStyle(fontSize: 10, color: color)),
              ],
            ),
          ),
        ),
      );

  Widget _accountCard(int i, Map<String, dynamic> a, bool manage) {
    final unread = toNum(a['a_unread']).toInt();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: a['a_default'] == true
                  ? brandGold
                  : const Color(0xFFE5E7EB)),
        ),
        child: Column(
          children: [
            InkWell(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(16)),
              onTap: _reorder
                  ? null
                  : () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              PcStatementPage(account: a, accounts: _accs),
                        ),
                      );
                      _load();
                    },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text('${a['a_name']}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                        color: brandDark)),
                              ),
                              if (unread > 0) ...[
                                const SizedBox(width: 6),
                                Container(
                                  constraints: const BoxConstraints(
                                      minWidth: 22, minHeight: 22),
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 6),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFDC2626),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: Text('$unread',
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w900)),
                                ),
                              ],
                              if (a['a_default'] == true) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: brandGoldLight,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text('افتراضي',
                                      style: TextStyle(
                                          fontSize: 10, color: brandGoldDark)),
                                ),
                              ],
                            ],
                          ),
                          if ('${a['a_user_name'] ?? ''}'.isNotEmpty)
                            Text('مرتبط بـ ${a['a_user_name']}',
                                style: const TextStyle(
                                    fontSize: 12, color: brandGoldDark)),
                          if ('${a['a_note']}'.isNotEmpty)
                            Text('${a['a_note']}',
                                style: const TextStyle(
                                    fontSize: 12, color: Color(0xFF5B6572))),
                          const SizedBox(height: 2),
                          _balLines(a),
                        ],
                      ),
                    ),
                    if (_reorder)
                      Column(children: [
                        IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _move(i, -1),
                            icon: const Icon(Icons.keyboard_arrow_up)),
                        IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _move(i, 1),
                            icon: const Icon(Icons.keyboard_arrow_down)),
                      ])
                    else
                      const Icon(Icons.chevron_left, color: Color(0xFF9CA3AF)),
                  ],
                ),
              ),
            ),
            if (!_reorder) ...[
              const Divider(height: 1, color: Color(0xFFF0F1F3)),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 2),
                child: Row(
                  children: [
                    _quick(Icons.picture_as_pdf_outlined, 'كشف PDF',
                        const Color(0xFF5B6572), () => _accountPdf(a)),
                    if (can('phones_cash'))
                      _quick(Icons.add_circle_outline, 'إضافة قيد', _green,
                          () => _addEntry(a)),
                    if (manage) ...[
                      _quick(Icons.edit_outlined, 'تعديل',
                          const Color(0xFF1D4ED8), () => _editAccount(a)),
                      _quick(Icons.delete_outline, 'حذف', _red,
                          () => _deleteAccount(a)),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _accountsPane(bool manage) {
    if (_accs.isEmpty) {
      return const Padding(
          padding: EdgeInsets.all(24), child: Center(child: Text('لا توجد حسابات')));
    }
    return Scrollbar(
      controller: _accCtl,
      thumbVisibility: true,
      interactive: true,
      child: ListView.builder(
        controller: _accCtl,
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        itemCount: _accs.length,
        itemBuilder: (_, i) => _accountCard(i, _accs[i], manage),
      ),
    );
  }

  Widget _opsPane() {
    final canEdit = can('phones_edit');
    return Column(
      children: [
        Container(
          width: double.infinity,
          color: const Color(0xFFEEF0F3),
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Row(
            children: const [
              Icon(Icons.swap_vert, size: 18, color: brandDark),
              SizedBox(width: 6),
              Text('العمليات الأخيرة',
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      color: brandDark)),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: _ops.isEmpty && !_opsLoading
                ? ListView(children: const [
                    SizedBox(height: 60),
                    Center(child: Text('لا توجد عمليات')),
                  ])
                : Scrollbar(
                    controller: _opsCtl,
                    thumbVisibility: true,
                    interactive: true,
                    child: ListView.builder(
                      controller: _opsCtl,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
                      itemCount: _ops.length + 1,
                      itemBuilder: (_, i) {
                        if (i == _ops.length) {
                          if (_opsLoading) {
                            return const Padding(
                                padding: EdgeInsets.all(14),
                                child: Center(
                                    child: SizedBox(
                                        width: 22,
                                        height: 22,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2))));
                          }
                          if (_opsMore) {
                            return TextButton(
                                onPressed: _loadOps,
                                child: const Text('تحميل المزيد'));
                          }
                          return const SizedBox(height: 4);
                        }
                        final r = _ops[i];
                        return PcEntryTile(
                          key: ValueKey('op-${r['e_id']}'),
                          r: r,
                          showAccount: true,
                          canEdit: canEdit,
                          onEdit: () => _opEdit(r),
                          onDelete: () => _opDelete(r),
                          onHistory: () => _pcHistory(context, r),
                        );
                      },
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      _accs = _rows(await _sb.rpc('pc_accounts_list'));
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
    _loadOps(reset: true);
  }

  Future<void> _move(int i, int delta) async {
    final j = i + delta;
    if (j < 0 || j >= _accs.length) return;
    final list = List<Map<String, dynamic>>.from(_accs);
    final it = list.removeAt(i);
    list.insert(j, it);
    setState(() => _accs = list);
    try {
      await _sb.rpc('pc_account_reorder',
          params: {'p_ids': list.map((a) => a['a_id']).toList()});
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
      _load();
    }
  }

  Future<void> _editAccount([Map<String, dynamic>? a]) async {
    final nameC = TextEditingController(text: a == null ? '' : '${a['a_name']}');
    final noteC = TextEditingController(text: a == null ? '' : '${a['a_note']}');
    var isDefault = a != null && a['a_default'] == true;
    final picked = <String>{
      if (a != null && a['a_users'] is List)
        for (final u in (a['a_users'] as List)) '${(u as Map)['id']}',
    };
    List<Map<String, dynamic>> users = [];
    try {
      users = _rows(await _sb.rpc('pc_users_list'));
    } catch (_) {}
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(a == null ? 'حساب جديد' : 'تعديل الحساب'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: nameC,
                    decoration: const InputDecoration(labelText: 'اسم الحساب')),
                const SizedBox(height: 8),
                TextField(
                    controller: noteC,
                    decoration:
                        const InputDecoration(labelText: 'ملاحظة (اختياري)')),
                const SizedBox(height: 6),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person_outline, color: brandGoldDark),
                  title: const Text('المستخدمون المرتبطون',
                      style: TextStyle(fontSize: 14)),
                  subtitle: Text(
                      picked.isEmpty
                          ? 'بدون ربط (لا يصل إشعار لأحد)'
                          : users
                              .where((u) => picked.contains('${u['u_id']}'))
                              .map((u) => '${u['u_name']}')
                              .join('، '),
                      style: const TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.arrow_drop_down),
                  onTap: () async {
                    final res = await showDialog<Set<String>>(
                      context: ctx,
                      builder: (c2) {
                        final tmp = Set<String>.from(picked);
                        return StatefulBuilder(
                          builder: (c2, setT) => AlertDialog(
                            title: const Text('ربط الحساب بمستخدمين'),
                            content: SizedBox(
                              width: double.maxFinite,
                              child: ListView(
                                shrinkWrap: true,
                                children: [
                                  for (final u in users)
                                    CheckboxListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: Text('${u['u_name']}'),
                                      value: tmp.contains('${u['u_id']}'),
                                      onChanged: (v) => setT(() {
                                        if (v == true) {
                                          tmp.add('${u['u_id']}');
                                        } else {
                                          tmp.remove('${u['u_id']}');
                                        }
                                      }),
                                    ),
                                ],
                              ),
                            ),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(c2),
                                  child: const Text('تراجع')),
                              FilledButton(
                                  onPressed: () => Navigator.pop(c2, tmp),
                                  child: const Text('تم')),
                            ],
                          ),
                        );
                      },
                    );
                    if (res == null) return;
                    setS(() {
                      picked
                        ..clear()
                        ..addAll(res);
                    });
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('الحساب المقابل الافتراضي',
                      style: TextStyle(fontSize: 14)),
                  subtitle: const Text('يُختار تلقائياً في القيود الجديدة',
                      style: TextStyle(fontSize: 12)),
                  value: isDefault,
                  onChanged: (v) => setS(() => isDefault = v),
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
      await _sb.rpc('pc_account_save', params: {
        'p_id': a?['a_id'],
        'p_name': nameC.text,
        'p_note': noteC.text,
        'p_default': isDefault,
        'p_users': picked.toList(),
      });
      _load();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  Future<void> _deleteAccount(Map<String, dynamic> a) async {
    final ok = await confirmDialog(context,
        title: 'حذف الحساب',
        message: 'سيُحذف حساب «${a['a_name']}». يُسمح بذلك فقط إذا لم تكن عليه قيود.',
        confirmText: 'حذف',
        confirmColor: _red);
    if (!ok) return;
    try {
      await _sb.rpc('pc_account_delete', params: {'p_id': a['a_id']});
      _load();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  Widget _balLines(Map<String, dynamic> a) {
    final bal = Map<String, dynamic>.from((a['a_bal'] ?? {}) as Map);
    final lines = <Widget>[];
    for (final c in _curCodes) {
      final v = toNum(bal[c]);
      if (v == 0) continue;
      lines.add(Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          children: [
            Text(_curShort[c]!,
                style: const TextStyle(fontSize: 12, color: Color(0xFF5B6572))),
            const Spacer(),
            Text(_balText(v),
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: _balColor(v))),
          ],
        ),
      ));
    }
    if (lines.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 3),
        child: Text('الرصيد صفر',
            style: TextStyle(fontSize: 12, color: Colors.grey)),
      );
    }
    return Column(children: lines);
  }

  @override
  Widget build(BuildContext context) {
    final manage = can('phones_accounts');
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: brandDark,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text('نقدية الجوالات',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
        actions: [
          if (manage)
            IconButton(
              tooltip: 'ترتيب الحسابات',
              icon: Icon(_reorder ? Icons.check : Icons.swap_vert,
                  color: brandGold),
              onPressed: () => setState(() => _reorder = !_reorder),
            ),
        ],
      ),
      floatingActionButton: manage
          ? Material(
              color: brandDark.withOpacity(0.55),
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _editAccount(),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add, size: 18, color: Colors.white),
                      SizedBox(width: 4),
                      Text('حساب جديد',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Colors.white)),
                    ],
                  ),
                ),
              ),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _err != null
              ? LoadError(
                  error: _err, what: 'تعذّر تحميل الحسابات', onRetry: _load)
              : LayoutBuilder(
                  builder: (ctx, c) => Column(
                    children: [
                      ConstrainedBox(
                        constraints:
                            BoxConstraints(maxHeight: c.maxHeight * 0.5),
                        child: _accountsPane(manage),
                      ),
                      Expanded(child: _opsPane()),
                    ],
                  ),
                ),
    );
  }
}

/// حذف قيد (يرجع true عند النجاح)
Future<bool> _pcDelete(BuildContext context, Map<String, dynamic> r) async {
  final reason = await askText(context,
      title: 'حذف القيد',
      label: 'سبب الحذف',
      message:
          'قيد ${_sideWord('${r['e_side']}')} بمبلغ ${formatAmount(toNum(r['e_amount']))}. يُحفظ القيد في السجل ولا يُمحى نهائياً.',
      required: true,
      confirmText: 'حذف',
      confirmColor: _red);
  if (reason == null) return false;
  try {
    await _sb.rpc('pc_delete_entry',
        params: {'p_id': r['e_id'], 'p_reason': reason});
    if (context.mounted) toastOf(context, 'تم حذف القيد');
    return true;
  } catch (e) {
    if (context.mounted) toastOf(context, arabicError(e), error: true);
    return false;
  }
}

/// سجل تعديلات القيد
Future<void> _pcHistory(BuildContext context, Map<String, dynamic> r) async {
  try {
    final h = _rows(
        await _sb.rpc('pc_entry_history', params: {'p_id': r['e_id']}));
    if (!context.mounted) return;
    const names = {
      'create': 'إنشاء',
      'update_before': 'تعديل (النسخة قبل التعديل)',
      'delete': 'حذف',
      'import': 'استيراد',
    };
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('سجل القيد #${r['e_no']}'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final x in h)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          '${names['${x['h_action']}'] ?? x['h_action']} — ${x['h_actor']}',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(formatDateTime('${x['h_at']}'),
                          style: const TextStyle(
                              fontSize: 12, color: Color(0xFF5B6572))),
                      if ('${x['h_reason'] ?? ''}'.isNotEmpty)
                        Text('السبب: ${x['h_reason']}'),
                      if (x['h_snapshot'] is Map)
                        Text(
                            '${_sideWord('${(x['h_snapshot'] as Map)['side']}')} ${formatAmount(toNum((x['h_snapshot'] as Map)['amount']))} — ${(x['h_snapshot'] as Map)['description'] ?? ''}',
                            style: const TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق'))
        ],
      ),
    );
  } catch (e) {
    if (context.mounted) toastOf(context, arabicError(e), error: true);
  }
}

// ═════════════════════════ كشف الحساب ═════════════════════════

class PcStatementPage extends StatefulWidget {
  final Map<String, dynamic> account;
  final List<Map<String, dynamic>> accounts;
  const PcStatementPage(
      {super.key, required this.account, required this.accounts});

  @override
  State<PcStatementPage> createState() => _PcStatementPageState();
}

class _PcStatementPageState extends State<PcStatementPage> {
  String _cur = 'YER';
  List<Map<String, dynamic>> _rowsAll = []; // تصاعدي
  bool _loading = true;
  Object? _err;
  DateTimeRange? _range;
  String _q = '';
  bool _search = false;

  final _ctl = ScrollController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  String get _accId => '${widget.account['a_id']}';
  String get _accName => '${widget.account['a_name']}';

  @override
  void initState() {
    super.initState();
    _load();
    _markRead();
  }

  Future<void> _markRead() async {
    try {
      await _sb.rpc('pc_mark_read', params: {'p_account': _accId});
      notifyChanged();
    } catch (_) {}
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final params = <String, dynamic>{'p_account': _accId, 'p_currency': _cur};
      if (_range != null) {
        params['p_from'] = DateTime(_range!.start.year, _range!.start.month,
                _range!.start.day)
            .toUtc()
            .toIso8601String();
        params['p_to'] = DateTime(
                _range!.end.year, _range!.end.month, _range!.end.day + 1)
            .toUtc()
            .toIso8601String();
      }
      _rowsAll = _rows(await _sb.rpc('pc_statement', params: params));
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  num get _debit => _rowsAll
      .where((r) => r['e_side'] == 'debit')
      .fold<num>(0, (s, r) => s + toNum(r['e_amount']));
  num get _credit => _rowsAll
      .where((r) => r['e_side'] == 'credit')
      .fold<num>(0, (s, r) => s + toNum(r['e_amount']));

  List<Map<String, dynamic>> get _shown {
    final q = _q.trim();
    final list = _rowsAll.reversed.where((r) {
      if (q.isEmpty) return true;
      return '${r['e_desc']}'.contains(q) ||
          '${r['e_other']}'.contains(q) ||
          '${r['e_by']}'.contains(q) ||
          '${r['e_amount']}'.contains(q);
    }).toList();
    return list;
  }

  Future<void> _openEntry([Map<String, dynamic>? entry]) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _EntrySheet(
        accountId: _accId,
        accountName: _accName,
        accounts: widget.accounts,
        currency: _cur,
        entry: entry,
      ),
    );
    if (ok == true) _load();
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    if (await _pcDelete(context, r)) _load();
  }

  Future<void> _history(Map<String, dynamic> r) => _pcHistory(context, r);

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2015),
      lastDate: DateTime(now.year, now.month, now.day + 1),
      initialDateRange: _range,
    );
    if (r != null) {
      _range = r;
      _load();
    }
  }

  Future<void> _pdf() async {
    final all = _rowsAll;
    await runExport(context, () async {
      await shareStatementPdf(
        title: 'كشف حساب: $_accName (${_curNames[_cur]})',
        subtitle: _range == null
            ? 'كل الفترات'
            : 'من ${formatDateOnly(_range!.start)} إلى ${formatDateOnly(_range!.end)}',
        summary: [
          MapEntry('مدين', formatAmount(_debit)),
          MapEntry('دائن', formatAmount(_credit)),
          MapEntry('الرصيد', _balText(_credit - _debit)),
        ],
        headers: const [
          'التاريخ',
          'البيان',
          'إلى حساب',
          'مدين',
          'دائن',
          'الرصيد'
        ],
        rows: [
          for (final r in all)
            [
              formatDateTime('${r['e_at']}'),
              '${r['e_desc']}',
              '${r['e_other']}',
              r['e_side'] == 'debit' ? formatAmount(toNum(r['e_amount'])) : '',
              r['e_side'] == 'credit' ? formatAmount(toNum(r['e_amount'])) : '',
              _balText(toNum(r['e_bal'])),
            ]
        ],
        flex: const [2.2, 3.2, 2, 1.6, 1.6, 2],
        filename: 'statement_${fileStamp()}.pdf',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final balance = _credit - _debit;
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: brandDark,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        title: _search
            ? TextField(
                autofocus: true,
                style: const TextStyle(color: Colors.white),
                cursorColor: brandGold,
                decoration: const InputDecoration(
                    hintText: 'بحث في البيان أو الاسم أو المبلغ',
                    hintStyle: TextStyle(color: Colors.white54),
                    border: InputBorder.none),
                onChanged: (v) => setState(() => _q = v),
              )
            : Text(_accName,
                style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Colors.white)),
        actions: [
          IconButton(
            icon: Icon(_search ? Icons.close : Icons.search, color: brandGold),
            onPressed: () => setState(() {
              _search = !_search;
              if (!_search) _q = '';
            }),
          ),
          IconButton(
              tooltip: 'الفترة',
              icon: Icon(Icons.date_range,
                  color: _range == null ? Colors.white : brandGold),
              onPressed: _pickRange),
          IconButton(
              tooltip: 'PDF',
              icon: const Icon(Icons.picture_as_pdf, color: Colors.white),
              onPressed: _rowsAll.isEmpty ? null : _pdf),
        ],
      ),
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 78),
        child: FloatingActionButton(
          backgroundColor: brandDark,
          foregroundColor: brandGold,
          onPressed: () => _openEntry(),
          child: const Icon(Icons.add),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Row(
              children: [
                for (final c in _curCodes)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(_curNames[c]!),
                      selected: _cur == c,
                      selectedColor: brandGoldLight,
                      onSelected: (_) {
                        if (_cur == c) return;
                        _cur = c;
                        _load();
                      },
                    ),
                  ),
                if (_range != null)
                  ActionChip(
                    label: const Text('إلغاء الفترة'),
                    onPressed: () {
                      _range = null;
                      _load();
                    },
                  ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _err != null
                    ? LoadError(
                        error: _err,
                        what: 'تعذّر تحميل الكشف',
                        onRetry: _load)
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: shown.isEmpty
                            ? ListView(children: const [
                                SizedBox(height: 120),
                                Center(child: Text('لا توجد قيود')),
                              ])
                            : Scrollbar(
                                controller: _ctl,
                                thumbVisibility: true,
                                interactive: true,
                                thickness: 7,
                                child: ListView.builder(
                                  controller: _ctl,
                                  padding:
                                      const EdgeInsets.fromLTRB(12, 6, 12, 90),
                                  itemCount: shown.length,
                                  itemBuilder: (_, i) {
                                    final r = {
                                      ...shown[i],
                                      'e_acc_name': _accName
                                    };
                                    return PcEntryTile(
                                      key: ValueKey('st-${r['e_id']}'),
                                      r: r,
                                      showBalance: true,
                                      canEdit: can('phones_edit'),
                                      onEdit: () => _openEntry(shown[i]),
                                      onDelete: () => _delete(shown[i]),
                                      onHistory: () => _history(shown[i]),
                                    );
                                  },
                                ),
                              ),
                      ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            color: brandDark,
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  _total('مدين', formatAmount(_debit), const Color(0xFFFCA5A5)),
                  _total('دائن', formatAmount(_credit), const Color(0xFF86EFAC)),
                  _total('الرصيد', _balText(balance),
                      balance == 0 ? Colors.white : brandGold),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _total(String label, String value, Color color) => Expanded(
        child: Column(
          children: [
            Text(label,
                style: TextStyle(
                    color: Colors.white70,
                    fontSize: label == 'الرصيد' ? 14 : 12)),
            const SizedBox(height: 2),
            FittedBox(
              child: Text(value,
                  style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w900,
                      fontSize: label == 'الرصيد' ? 19 : 15)),
            ),
          ],
        ),
      );
}

// ═════════════════════════ إضافة / تعديل قيد ═════════════════════════

class _EntrySheet extends StatefulWidget {
  final String accountId;
  final String accountName;
  final List<Map<String, dynamic>> accounts;
  final String currency;
  final Map<String, dynamic>? entry; // صف من pc_statement عند التعديل
  const _EntrySheet({
    required this.accountId,
    required this.accountName,
    required this.accounts,
    required this.currency,
    this.entry,
  });

  @override
  State<_EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<_EntrySheet> {
  late String _side;
  late String _cur;
  String? _counterId;
  late DateTime _at;
  final _amountC = TextEditingController();
  final _descC = TextEditingController();
  bool _busy = false;

  bool get _editing => widget.entry != null;

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    _cur = widget.currency;
    _at = DateTime.now();
    if (e == null) {
      _side = 'credit';
      for (final a in widget.accounts) {
        if (a['a_default'] == true && '${a['a_id']}' != widget.accountId) {
          _counterId = '${a['a_id']}';
        }
      }
    } else {
      // القيد المخزَّن قد يكون من جهة الحساب المقابل؛ نعيده إلى منظور هذا الحساب
      final mine = '${e['e_acc']}' == widget.accountId;
      _side = mine ? '${e['e_raw_side']}' : '${e['e_side']}';
      _counterId = mine
          ? (e['e_ctr'] == null ? null : '${e['e_ctr']}')
          : '${e['e_acc']}';
      _cur = '${e['e_cur']}';
      _at = DateTime.tryParse('${e['e_at']}')?.toLocal() ?? DateTime.now();
      _amountC.text = ThousandsFormatter.format(
          formatAmount(toNum(e['e_amount'])).replaceAll(',', ''));
      _descC.text = '${e['e_desc']}';
    }
  }

  @override
  void dispose() {
    _amountC.dispose();
    _descC.dispose();
    super.dispose();
  }

  String _nameOf(String? id) {
    if (id == null) return 'بدون حساب مقابل';
    for (final a in widget.accounts) {
      if ('${a['a_id']}' == id) return '${a['a_name']}';
    }
    return '';
  }

  Future<void> _pickCounter() async {
    final items = <MapEntry<String, String>>[
      const MapEntry('', 'بدون حساب مقابل'),
      for (final a in widget.accounts)
        if ('${a['a_id']}' != widget.accountId)
          MapEntry('${a['a_id']}', '${a['a_name']}'),
    ];
    final v = await _pickFrom(context, 'إلى حساب', items);
    if (v != null) setState(() => _counterId = v.isEmpty ? null : v);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: DateTime(2015),
      lastDate: DateTime(now.year, now.month, now.day + 1),
    );
    if (d != null) {
      setState(() => _at = DateTime(d.year, d.month, d.day, _at.hour, _at.minute));
    }
  }

  Future<void> _save() async {
    final amount = num.tryParse(latinDigits(_amountC.text).replaceAll(',', '').trim());
    if (amount == null || amount <= 0) {
      toastOf(context, 'أدخل مبلغاً صحيحاً', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      if (_editing) {
        await _sb.rpc('pc_update_entry', params: {
          'p_id': widget.entry!['e_id'],
          'p_account': widget.accountId,
          'p_counter': _counterId,
          'p_side': _side,
          'p_amount': amount,
          'p_currency': _cur,
          'p_desc': _descC.text,
          'p_at': _at.toUtc().toIso8601String(),
        });
      } else {
        await _sb.rpc('pc_add_entry', params: {
          'p_account': widget.accountId,
          'p_counter': _counterId,
          'p_side': _side,
          'p_amount': amount,
          'p_currency': _cur,
          'p_desc': _descC.text,
          'p_at': _at.toUtc().toIso8601String(),
        });
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toastOf(context, arabicError(e), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final opposite = _side == 'credit' ? 'عليه' : 'له';
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
          left: 16,
          right: 16,
          top: 16),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_editing ? 'تعديل قيد' : 'قيد جديد — ${widget.accountName}',
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: brandDark)),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'credit', label: Text('له (دائن)')),
                  ButtonSegment(value: 'debit', label: Text('عليه (مدين)')),
                ],
                selected: {_side},
                onSelectionChanged: (s) => setState(() => _side = s.first),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _amountC,
                      inputFormatters: [ThousandsFormatter()],
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: 'المبلغ', border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(56)),
                      onPressed: () async {
                        final v = await _pickFrom(context, 'العملة', [
                          for (final c in _curCodes)
                            MapEntry(c, _curNames[c]!),
                        ]);
                        if (v != null) setState(() => _cur = v);
                      },
                      child: Text(_curShort[_cur]!),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50)),
                onPressed: _pickCounter,
                icon: const Icon(Icons.swap_horiz),
                label: Text('إلى حساب: ${_nameOf(_counterId)}'),
              ),
              if (_counterId != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4, right: 4),
                  child: Text(
                      'سيُقيَّد أيضاً في «${_nameOf(_counterId)}» $opposite',
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF5B6572))),
                ),
              const SizedBox(height: 10),
              TextField(
                controller: _descC,
                maxLines: 2,
                decoration: const InputDecoration(
                    labelText: 'البيان', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50)),
                onPressed: _pickDate,
                icon: const Icon(Icons.event),
                label: Text('التاريخ: ${formatDateOnly(_at)}'),
              ),
              const SizedBox(height: 14),
              FilledButton(
                style: brandButton(),
                onPressed: _busy ? null : _save,
                child: Text(_busy ? 'جارٍ الحفظ...' : 'حفظ القيد'),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}
