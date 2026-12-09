import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_state.dart';
import 'brand.dart';
import 'notify_service.dart';
import 'ops_actions.dart';
import 'utils.dart';

final _sb = Supabase.instance.client;

const _green = Color(0xFF15803D);
const _red = Color(0xFFB91C1C);

List<Map<String, dynamic>> _rows(dynamic res) => (res as List)
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList();

/// تبويب «م. الدورية»: المصاريف التي تُصرف يومياً دون طلب.
/// أمين الصندوق يصرف، والمستخدم يؤكد استلام مصروفه، والإدارة تضبط القائمة.
class PeriodicTab extends StatefulWidget {
  const PeriodicTab({super.key});

  @override
  State<PeriodicTab> createState() => _PeriodicTabState();
}

class _PeriodicTabState extends State<PeriodicTab>
    with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  Object? _err;
  final Set<String> _busy = {};
  DateTime _day = DateTime.now();

  bool get _isToday {
    final n = DateTime.now();
    return _day.year == n.year && _day.month == n.month && _day.day == n.day;
  }

  String get _dayIso =>
      '${_day.year}-${_day.month.toString().padLeft(2, '0')}-${_day.day.toString().padLeft(2, '0')}';

  /// الأيام السابقة: متاحة لمن يملك صلاحية تعديل عمليات الصرف
  bool get _canPast => can('periodic_pay_edit') || can('periodic_manage');

  Future<void> _pickDay() async {
    final d = await pickDayQuick(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
    );
    if (d != null) {
      setState(() {
        _day = d;
        _loading = true;
      });
      _load();
    }
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
    appRefresh.addListener(_load);
  }

  @override
  void dispose() {
    appRefresh.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _items = _rows(await _sb.rpc('periodic_list',
          params: _isToday ? null : {'p_date': _dayIso}));
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _run(String key, Future<void> Function() job, String done) async {
    if (_busy.contains(key)) return;
    setState(() => _busy.add(key));
    try {
      await job();
      if (mounted) toastOf(context, done);
      notifyChanged();
      await _load();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
      await _load();
    }
    if (mounted) setState(() => _busy.remove(key));
  }

  final Map<String, double> _tempAmt = {};

  Future<void> _disburse(Map<String, dynamic> it) async {
    final who = it['p_kind'] == 'user' ? ' إلى ${it['p_user_name']}' : '';
    final tmp = _tempAmt['${it['p_id']}'];
    final shown = tmp ?? toNum(it['p_amount']).toDouble();
    final ok = await confirmDialog(context,
        title: 'صرف مصروف دوري',
        message:
            'صرف ${formatAmount(shown)} ر.ي لمصروف «${it['p_title']}»$who؟',
        confirmText: 'صرف');
    if (!ok) return;
    await _run('d${it['p_id']}', () async {
      await _sb.rpc('periodic_disburse', params: {
        'p_item': it['p_id'],
        if (tmp != null) 'p_amount': tmp,
        if (!_isToday) 'p_date': _dayIso,
      });
      _tempAmt.remove('${it['p_id']}');
    }, 'تم الصرف');
  }

  Future<void> _editPay(Map<String, dynamic> it) async {
    final cur = toNum(it['p_today_amount'] ?? it['p_amount']);
    final c = TextEditingController(
        text: formatAmount(cur).replaceAll(',', ''));
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل مبلغ الصرف'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('«${it['p_title']}» — يُعدَّل المبلغ في كشف الصندوق وحساب المستخدم.',
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF5B6572))),
          const SizedBox(height: 8),
          TextField(
            controller: c,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'المبلغ (ر.ي)'),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text), child: const Text('حفظ')),
        ],
      ),
    );
    if (res == null) return;
    final v = num.tryParse(res.replaceAll(',', '').trim());
    if (v == null || v <= 0) {
      if (mounted) toastOf(context, 'أدخل مبلغاً صحيحاً', error: true);
      return;
    }
    await _run(
        'e${it['p_id']}',
        () => _sb.rpc('periodic_pay_edit',
            params: {'p_pay': it['p_today_id'], 'p_amount': v}),
        'تم تعديل المبلغ');
  }

  Future<void> _deletePay(Map<String, dynamic> it) async {
    final ok = await confirmDialog(context,
        title: 'حذف عملية الصرف',
        message:
            'ستُحذف عملية صرف «${it['p_title']}» من كشف الصندوق وحساب المستخدم، ويمكن صرف البند من جديد.',
        confirmText: 'حذف',
        confirmColor: _red);
    if (!ok) return;
    await _run(
        'r${it['p_id']}',
        () => _sb.rpc('periodic_pay_delete', params: {'p_pay': it['p_today_id']}),
        'تم حذف عملية الصرف');
  }

  Future<void> _confirm(Map<String, dynamic> it) => _run('c${it['p_id']}', () async {
        await _sb.rpc('periodic_confirm',
            params: {'p_payment': it['p_pending_id']});
        unawaited(NotifyService.instance.dismissEverywhere(
            'periodic', tab: 'periodic', requestId: '${it['p_pending_id']}'));
      }, 'تم تأكيد الاستلام');

  Future<void> _dispute(Map<String, dynamic> it) async {
    final ok = await confirmDialog(context,
        title: 'لم أستلم',
        message: 'سيصل أمين الصندوق تنبيه بأنك لم تستلم هذا المبلغ. متأكد؟',
        confirmText: 'لم أستلم',
        confirmColor: _red);
    if (!ok) return;
    await _run('x${it['p_id']}', () async {
      await _sb.rpc('periodic_dispute',
          params: {'p_payment': it['p_pending_id']});
      unawaited(NotifyService.instance.dismissEverywhere(
          'periodic', tab: 'periodic', requestId: '${it['p_pending_id']}'));
    }, 'تم تسجيل اعتراضك');
  }

  Future<void> _editGeneral(Map<String, dynamic> it) async {
    final key = '${it['p_id']}';
    final cur = _tempAmt[key] ?? toNum(it['p_amount']).toDouble();
    final c = TextEditingController(
        text: formatAmount(cur).replaceAll(',', ''));
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مبلغ صرف اليوم'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
                'المبلغ الأصلي: ${formatAmount(toNum(it['p_amount']))} ر.ي\nالتعديل هنا للصرف الحالي فقط ولا يغيّر المبلغ الدائم.',
                style: const TextStyle(fontSize: 12.5, color: Color(0xFF5B6572))),
            const SizedBox(height: 8),
            TextField(
                controller: c,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration:
                    const InputDecoration(labelText: 'مبلغ اليوم (ر.ي)')),
          ],
        ),
        actions: [
          if (_tempAmt.containsKey(key))
            TextButton(
                onPressed: () => Navigator.pop(ctx, 'reset'),
                child: const Text('إعادة الأصلي')),
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('تراجع')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, 'ok'),
              child: const Text('تطبيق')),
        ],
      ),
    );
    if (res == null) return;
    if (res == 'reset') {
      setState(() => _tempAmt.remove(key));
      return;
    }
    final v = double.tryParse(c.text.replaceAll(',', '').trim());
    if (v == null || v <= 0) {
      if (mounted) toastOf(context, 'أدخل مبلغاً صحيحاً', error: true);
      return;
    }
    setState(() {
      if (v == toNum(it['p_amount']).toDouble()) {
        _tempAmt.remove(key);
      } else {
        _tempAmt[key] = v;
      }
    });
  }

  Widget _chip(String t, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
        child: Text(t,
            style:
                TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
      );

  Widget _card(Map<String, dynamic> it) {
    final isUser = it['p_kind'] == 'user';
    final status = it['p_today_status'] as String?;
    final paid = status != null;
    final blocked = it['p_blocked'] == true;
    final mine = it['p_mine'] == true;
    final canPay = _isToday ? can('periodic_disburse') : _canPast;
    final pendingId = it['p_pending_id'];
    final tint = status == 'confirmed'
        ? const Color(0xFFF0FDF4)
        : status == 'disputed'
            ? const Color(0xFFFEF2F2)
            : status == 'disbursed'
                ? const Color(0xFFFFFBEB)
                : Colors.white;
    final border = status == 'confirmed'
        ? const Color(0xFF86EFAC)
        : status == 'disputed'
            ? const Color(0xFFFCA5A5)
            : status == 'disbursed'
                ? brandGold
                : const Color(0xFFE5E7EB);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: const BoxDecoration(
                    color: brandGoldLight, shape: BoxShape.circle),
                child: Icon(isUser ? Icons.person_outline : Icons.business_outlined,
                    color: brandGoldDark, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${it['p_title']}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: brandDark)),
                    const SizedBox(height: 3),
                    Wrap(spacing: 6, children: [
                      _chip(
                          isUser ? '${it['p_user_name']}' : 'مصروف عام',
                          isUser
                              ? const Color(0xFFDBEAFE)
                              : const Color(0xFFFEF3C7),
                          isUser
                              ? const Color(0xFF1E40AF)
                              : const Color(0xFF92400E)),
                    ]),
                  ],
                ),
              ),
              Text(
                  '${formatAmount(_tempAmt['${it['p_id']}'] != null && !paid ? _tempAmt['${it['p_id']}']! : toNum(it['p_amount']))} ر.ي',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      color: _tempAmt['${it['p_id']}'] != null && !paid
                          ? brandGoldDark
                          : brandDark)),
              if (!isUser && canPay && !paid)
                IconButton(
                  tooltip: 'تعديل',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.edit_outlined,
                      size: 20, color: brandGoldDark),
                  onPressed: () => _editGeneral(it),
                ),
            ],
          ),
          if (!isUser && !paid && _tempAmt['${it['p_id']}'] != null) ...[
            const SizedBox(height: 4),
            Text(
                'مبلغ مؤقت لصرف اليوم فقط (الأصلي ${formatAmount(toNum(it['p_amount']))})',
                style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: brandGoldDark)),
          ],
          if ('${it['p_note'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('${it['p_note']}',
                style: const TextStyle(fontSize: 12, color: Color(0xFF5B6572))),
          ],
          const SizedBox(height: 10),
          if (paid)
            Row(
              children: [
                Icon(
                    status == 'disputed'
                        ? Icons.error_outline
                        : (status == 'confirmed'
                            ? Icons.check_circle
                            : Icons.hourglass_top),
                    size: 20,
                    color: status == 'disputed'
                        ? _red
                        : (status == 'confirmed' ? _green : brandGoldDark)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                      status == 'confirmed'
                          ? (_isToday ? 'تم الصرف اليوم' : 'تم الصرف في هذا التاريخ')
                          : status == 'disputed'
                              ? 'تم الصرف · المستخدم يقول لم أستلم'
                              : 'تم الصرف · بانتظار تأكيد الاستلام',
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: status == 'disputed'
                              ? _red
                              : (status == 'confirmed'
                                  ? _green
                                  : brandGoldDark))),
                ),
                if (can('periodic_pay_edit') && it['p_today_id'] != null)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'تعديل المبلغ',
                    icon: const Icon(Icons.edit_outlined,
                        size: 20, color: Color(0xFF2563EB)),
                    onPressed: _busy.contains('e${it['p_id']}')
                        ? null
                        : () => _editPay(it),
                  ),
                if (can('cash_periodic_delete') && it['p_today_id'] != null)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'حذف عملية الصرف',
                    icon: const Icon(Icons.delete_outline, size: 20, color: _red),
                    onPressed: _busy.contains('r${it['p_id']}')
                        ? null
                        : () => _deletePay(it),
                  ),
              ],
            )
          else if (canPay && blocked)
            Row(
              children: [
                const Icon(Icons.block, size: 20, color: _red),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                      'لا يمكن الصرف: لم يؤكد ${it['p_user_name']} استلام صرف يوم ${it['p_pending_date']}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                          color: _red)),
                ),
              ],
            )
          else if (canPay)
            Align(
              alignment: Alignment.center,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  backgroundColor: const Color(0xFFF3E3A6),
                  foregroundColor: const Color(0xFF6B4F0A),
                  minimumSize: const Size(190, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(23),
                    side: const BorderSide(color: Color(0xFFD9B84A)),
                  ),
                  textStyle: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800),
                ),
                onPressed:
                    _busy.contains('d${it['p_id']}') ? null : () => _disburse(it),
                icon: const Icon(Icons.payments_outlined, size: 22),
                label: const Text('تم الصرف'),
              ),
            )
          else
            const Text('لم يُصرف اليوم',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280))),
          if (mine && pendingId != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: brandGold),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('صُرف لك هذا المصروف بتاريخ ${it['p_pending_date']}. هل استلمته؟',
                      style: const TextStyle(fontSize: 13, height: 1.5)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                              backgroundColor: _green,
                              foregroundColor: Colors.white),
                          onPressed: _busy.contains('c${it['p_id']}')
                              ? null
                              : () => _confirm(it),
                          child: const Text('تأكيد الاستلام'),
                        ),
                      ),
                      if (it['p_today_status'] != 'disputed') ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                                foregroundColor: _red,
                                side: const BorderSide(color: _red)),
                            onPressed: _busy.contains('x${it['p_id']}')
                                ? null
                                : () => _dispute(it),
                            child: const Text('لم أستلم'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, int n, Color c) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
                color: c.withOpacity(0.12), borderRadius: BorderRadius.circular(9)),
            child: Text('$title  ($n)',
                style: TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w900, color: c)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Divider(color: c.withOpacity(0.3), height: 1)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final unpaid = _items.where((e) => e['p_today_status'] == null).toList();
    final paidList = _items.where((e) => e['p_today_status'] != null).toList();
    final paidN = paidList.length;
    num paidSum = 0;
    for (final e in _items) {
      if (e['p_today_status'] != null) {
        paidSum += toNum(e['p_today_amount'] ?? e['p_amount']);
      }
    }
    return Column(
      children: [
        Container(
          width: double.infinity,
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(
            children: [
              const Icon(Icons.event_repeat, color: brandGoldDark),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        _isToday
                            ? 'مصاريف اليوم ${formatDateOnly(_day)}'
                            : 'مصاريف يوم ${formatDateOnly(_day)}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: brandDark)),
                    Text(
                        'صُرف $paidN من ${_items.length} • ${formatAmount(paidSum)} ر.ي',
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF5B6572))),
                  ],
                ),
              ),
              if (_canPast) ...[
                if (!_isToday)
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _day = DateTime.now();
                        _loading = true;
                      });
                      _load();
                    },
                    child: const Text('اليوم'),
                  ),
                IconButton(
                  tooltip: 'اختيار تاريخ سابق',
                  icon: const Icon(Icons.calendar_month_outlined,
                      color: brandDark),
                  onPressed: _pickDay,
                ),
              ],
              if (can('periodic_manage'))
                IconButton(
                  tooltip: 'إدارة المصاريف الدورية',
                  icon: const Icon(Icons.settings_outlined, color: brandDark),
                  onPressed: () async {
                    await Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const PeriodicAdminPage()));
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
                      error: _err, what: 'تعذّر تحميل المصاريف', onRetry: _load)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: _items.isEmpty
                          ? ListView(children: const [
                              SizedBox(height: 100),
                              Center(
                                  child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text('لا توجد مصاريف دورية',
                                    style: TextStyle(color: Color(0xFF5B6572))),
                              )),
                            ])
                          : ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                              children: [
                                _sectionHeader('لم تُصرف بعد', unpaid.length,
                                    const Color(0xFFB45309)),
                                if (unpaid.isEmpty)
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 10),
                                    child: Center(
                                        child: Text('تم صرف كل المصاريف اليوم',
                                            style: TextStyle(
                                                color: Color(0xFF16A34A),
                                                fontWeight: FontWeight.w700))),
                                  ),
                                for (final it in unpaid) _card(it),
                                if (paidList.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  _sectionHeader('تم صرفها', paidList.length,
                                      const Color(0xFF15803D)),
                                  for (final it in paidList) _card(it),
                                ],
                              ],
                            ),
                    ),
        ),
      ],
    );
  }
}

// ═════════════════════════ إدارة المصاريف الدورية ═════════════════════════

class PeriodicAdminPage extends StatefulWidget {
  const PeriodicAdminPage({super.key});

  @override
  State<PeriodicAdminPage> createState() => _PeriodicAdminPageState();
}

class _PeriodicAdminPageState extends State<PeriodicAdminPage> {
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _users = [];
  bool _loading = true;
  Object? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _items = _rows(await _sb.rpc('periodic_items_admin'));
      _users = _rows(await _sb.rpc('periodic_users'));
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _edit([Map<String, dynamic>? it]) async {
    final titleC = TextEditingController(text: it == null ? '' : '${it['m_title']}');
    final amountC = TextEditingController(
        text: it == null ? '' : formatAmount(toNum(it['m_amount'])).replaceAll(',', ''));
    final noteC = TextEditingController(text: it == null ? '' : '${it['m_note']}');
    var kind = it == null ? 'general' : '${it['m_kind']}';
    String userId = it == null ? '' : '${it['m_user'] ?? ''}';
    var active = it == null ? true : it['m_active'] == true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(it == null ? 'مصروف دوري جديد' : 'تعديل المصروف'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                    controller: titleC,
                    decoration: const InputDecoration(labelText: 'اسم المصروف')),
                const SizedBox(height: 10),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'general', label: Text('مصروف عام')),
                    ButtonSegment(value: 'user', label: Text('لمستخدم')),
                  ],
                  selected: {kind},
                  onSelectionChanged: (v) => setS(() => kind = v.first),
                ),
                if (kind == 'user')
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.person_outline),
                    title: const Text('المستخدم', style: TextStyle(fontSize: 14)),
                    subtitle: Text(
                        userId.isEmpty
                            ? 'اختر المستخدم'
                            : '${_users.firstWhere((u) => '${u['u_id']}' == userId, orElse: () => {'u_name': ''})['u_name']}',
                        style: const TextStyle(fontSize: 12)),
                    trailing: const Icon(Icons.arrow_drop_down),
                    onTap: () async {
                      final v = await showModalBottomSheet<String>(
                        context: ctx,
                        builder: (c2) => SafeArea(
                          child: ListView(
                            shrinkWrap: true,
                            children: [
                              for (final u in _users)
                                ListTile(
                                  title: Text('${u['u_name']}'),
                                  onTap: () => Navigator.pop(c2, '${u['u_id']}'),
                                ),
                            ],
                          ),
                        ),
                      );
                      if (v != null) setS(() => userId = v);
                    },
                  ),
                const SizedBox(height: 6),
                TextField(
                    controller: amountC,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                        labelText: 'المبلغ اليومي (ر.ي)')),
                const SizedBox(height: 6),
                TextField(
                    controller: noteC,
                    decoration:
                        const InputDecoration(labelText: 'ملاحظة (اختياري)')),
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
    final amount = double.tryParse(amountC.text.replaceAll(',', '').trim());
    try {
      await _sb.rpc('periodic_item_save', params: {
        'p_id': it?['m_id'],
        'p_title': titleC.text,
        'p_kind': kind,
        'p_user': kind == 'user' && userId.isNotEmpty ? userId : null,
        'p_amount': amount,
        'p_note': noteC.text,
        'p_active': active,
      });
      notifyChanged();
      _load();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  Future<void> _delete(Map<String, dynamic> it) async {
    final ok = await confirmDialog(context,
        title: 'حذف المصروف',
        message:
            'سيُحذف المصروف «${it['m_title']}» من القائمة. تبقى عمليات الصرف السابقة في السجل.',
        confirmText: 'حذف',
        confirmColor: _red);
    if (!ok) return;
    try {
      await _sb.rpc('periodic_item_delete', params: {'p_id': it['m_id']});
      notifyChanged();
      _load();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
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
        title: const Text('إدارة المصاريف الدورية',
            style: TextStyle(
                fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
      ),
      floatingActionButton: liftFab(FloatingActionButton.extended(
        backgroundColor: brandDark,
        foregroundColor: brandGold,
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('مصروف جديد'),
      )),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _err != null
              ? LoadError(error: _err, what: 'تعذّر التحميل', onRetry: _load)
              : _items.isEmpty
                  ? const Center(child: Text('لا توجد مصاريف دورية. أضف أول مصروف.'))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
                      itemCount: _items.length,
                      itemBuilder: (_, i) {
                        final it = _items[i];
                        final isUser = it['m_kind'] == 'user';
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFE5E7EB)),
                          ),
                          child: ListTile(
                            leading: Icon(
                                isUser ? Icons.person_outline : Icons.business_outlined,
                                color: brandGoldDark),
                            title: Text('${it['m_title']}',
                                style: const TextStyle(fontWeight: FontWeight.w800)),
                            subtitle: Text(
                                '${isUser ? it['m_user_name'] : 'مصروف عام'} • ${formatAmount(toNum(it['m_amount']))} ر.ي${it['m_active'] == true ? '' : ' • موقوف'}',
                                style: const TextStyle(fontSize: 12)),
                            onTap: () => _edit(it),
                            trailing: PopupMenuButton<String>(
                              onSelected: (v) {
                                if (v == 'edit') _edit(it);
                                if (v == 'del') _delete(it);
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'edit', child: Text('تعديل')),
                                PopupMenuItem(value: 'del', child: Text('حذف')),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
    );
  }
}
