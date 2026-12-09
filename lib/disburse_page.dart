import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_state.dart';
import 'brand_tabs.dart';
import 'main.dart' show supabase;
import 'notify_service.dart';
import 'ops_actions.dart';
import 'periodic_page.dart';
import 'utils.dart';

enum DisburseMode { cash, deposit }

/// تبويب «الصرف»: صرف نقدي وإيداع، حسب صلاحيات المستخدم.
class DisbursePage extends StatefulWidget {
  final String role;
  const DisbursePage({super.key, required this.role});

  @override
  State<DisbursePage> createState() => _DisbursePageState();
}

class _DisbursePageState extends State<DisbursePage> {
  RequestCounts _c = const RequestCounts();
  String get role => widget.role;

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
      final c = await fetchCounts(role);
      if (mounted) setState(() => _c = c);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final labels = <String>[];
    final icons = <IconData>[];
    final views = <Widget>[];
    final badges = <int>[];
    if (can('disburse_cash')) {
      badges.add(_c.cash);
      labels.add('صرف نقدي');
      icons.add(Icons.payments_outlined);
      views.add(DisburseList(mode: DisburseMode.cash, role: role));
    }
    if (can('execute_deposit')) {
      badges.add(_c.deposit);
      labels.add('إيداع');
      icons.add(Icons.credit_card);
      views.add(DisburseList(mode: DisburseMode.deposit, role: role));
    }
    if (can('periodic_disburse')) {
      badges.add(0);
      labels.add('م. الدورية');
      icons.add(Icons.event_repeat);
      views.add(const PeriodicTab());
    }
    if (views.length == 1) return views.first;
    if (views.length > 1) {
      return BrandSegmentedTabs(
          labels: labels, icons: icons, views: views, badges: badges);
    }
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Text('لا تملك صلاحية الصرف',
            style: TextStyle(color: Color(0xFF5B6572))),
      ),
    );
  }
}

class _Data {
  final List<Map<String, dynamic>> waiting;
  final List<Map<String, dynamic>> done;
  final Map<String, String> names;
  _Data(this.waiting, this.done, this.names);
}

class DisburseList extends StatefulWidget {
  final DisburseMode mode;
  final String role; // الدور الفعلي
  const DisburseList({super.key, required this.mode, required this.role});

  @override
  State<DisburseList> createState() => _DisburseListState();
}

class _DisburseListState extends State<DisburseList>
    with AutomaticKeepAliveClientMixin {
  late Future<_Data> _future = _fetch();
  final Set<String> _busy = {};
  final Map<String, TextEditingController> _refs = {};
  bool _showDone = false; // للإيداع: بانتظار الإيداع | تم الإيداع
  String _bookFilter = 'all'; // all | open | booked

  @override
  bool get wantKeepAlive => true;

  bool get _isCash => widget.mode == DisburseMode.cash;
  /// أمين الصندوق وحده يصرف لنفسه (صرف واستلام معاً)
  bool get _cashier => widget.role == 'cashier';
  bool get _canBook => can('book_accounting');

  @override
  void initState() {
    super.initState();
    appRefresh.addListener(_reload);
  }

  @override
  void dispose() {
    appRefresh.removeListener(_reload);
    for (final c in _refs.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _refFor(String id) =>
      _refs.putIfAbsent(id, () => TextEditingController());

  Future<_Data> _fetch() async {
    final me = supabase.auth.currentUser!.id;
    var q = supabase.from('expense_requests').select().eq('status', 'approved');
    q = _isCash
        ? q.inFilter('kind', ['cash', 'general'])
        : q.eq('kind', 'deposit');
    // غير أمين الصندوق لا ينفّذ طلبه بنفسه
    final waiting = List<Map<String, dynamic>>.from(await (_cashier
            ? q
            : q.neq('requester_id', me))
        .order('created_at', ascending: true));

    var done = <Map<String, dynamic>>[];
    if (_isCash) {
      done = List<Map<String, dynamic>>.from(await supabase
          .from('expense_requests')
          .select()
          .inFilter('kind', ['cash', 'general'])
          .inFilter('status', ['disbursed', 'confirmed', 'disputed'])
          .order('disbursed_at', ascending: false)
          .limit(30));
    } else {
      done = List<Map<String, dynamic>>.from(await supabase
          .from('expense_requests')
          .select()
          .eq('kind', 'deposit')
          .inFilter('status', ['disbursed', 'confirmed', 'disputed'])
          .order('disbursed_at', ascending: false)
          .limit(40));
    }
    final all = [...waiting, ...done];
    final names = await fetchNames([
      for (final r in all) r['requester_id'] as String,
      for (final r in all)
        if (r['submitted_by'] != null) r['submitted_by'] as String,
      for (final r in all)
        if (r['disbursed_by'] != null) r['disbursed_by'] as String,
    ]);
    return _Data(waiting, done, names);
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _fetch();
    });
  }

  void _toast(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: error ? const Color(0xFFB91C1C) : null,
    ));
  }

  Future<void> _rpc(String id, String fn, Map<String, dynamic> params,
      String ok) async {
    if (_busy.contains(id)) return;
    setState(() => _busy.add(id));
    try {
      await supabase.rpc(fn, params: params);
      if (fn == 'disburse_request') {
        unawaited(NotifyService.instance.dismissEverywhere(
            'req:$id:disburse', tab: 'disburse', requestId: id));
      }
      _toast(ok);
    } on PostgrestException catch (e) {
      final m = e.message.toLowerCase();
      if (fn == 'disburse_request' &&
          (m.contains('request not approved') ||
              m.contains('invalid request status') ||
              m.contains('already'))) {
        unawaited(NotifyService.instance.dismissEverywhere(
            'req:$id:disburse', tab: 'disburse', requestId: id));
        _toast('تم التعامل مع هذا الطلب مسبقاً');
      } else {
        _toast(arabicError(e), error: true);
      }
    } catch (_) {
      _toast('تعذّر الاتصال. تحقق من الإنترنت وحاول مرة أخرى', error: true);
    }
    if (mounted) setState(() => _busy.remove(id));
    notifyChanged();
  }

  Future<void> _disburse(Map<String, dynamic> r, String who) async {
    final amount = formatAmount(toNum(r['amount']));
    final mine = r['requester_id'] == supabase.auth.currentUser!.id;
    final deposit = r['kind'] == 'deposit';
    final ok = await confirmDialog(
      context,
      title: deposit ? 'تنفيذ الإيداع' : 'صرف المبلغ',
      message: deposit
          ? 'هل أودعتَ $amount ر.ي على ${r['wallet']} (${r['deposit_number']})؟'
          : mine
              ? 'ستصرف $amount ر.ي لنفسك، وسيُعتبر الصرف والاستلام معاً.'
              : 'هل سلّمتَ $amount ر.ي إلى $who؟',
      confirmText: deposit ? 'نعم، أودعتُ' : 'نعم، صرفتُ',
      cancelText: 'لا',
    );
    if (!ok) return;
    final id = r['id'] as String;
    final ref = _refs[id]?.text.trim() ?? '';
    await _rpc(
      id,
      'disburse_request',
      {'p_id': id, if (deposit && ref.isNotEmpty) 'p_ref': ref},
      mine && _cashier
          ? 'تم الصرف وتسجيله في كشف حسابك'
          : (deposit ? 'تم الإيداع، بانتظار تأكيد المستلم' : 'تم الصرف، بانتظار تأكيد المستلم'),
    );
  }

  Future<void> _book(Map<String, dynamic> r) async {
    await _rpc(r['id'] as String, 'book_deposit', {'p_id': r['id']},
        'تم القيد المحاسبي');
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RefreshIndicator(
      onRefresh: () async {
        _reload();
        await _future;
      },
      child: FutureBuilder<_Data>(
        future: _future,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done) {
            return ListView(children: const [
              Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(child: CircularProgressIndicator())),
            ]);
          }
          if (s.hasError) {
            return ListView(padding: const EdgeInsets.all(24), children: [
              LoadError(
                  error: s.error,
                  what: 'تعذّر تحميل الطلبات',
                  onRetry: _reload),
            ]);
          }
          final d = s.data!;
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            children: _isCash ? _cashBody(d) : _depositBody(d),
          );
        },
      ),
    );
  }

  List<Widget> _cashBody(_Data d) => [
        Text('طلبات جاهزة للصرف (${d.waiting.length})',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        if (d.waiting.isEmpty)
          _empty('لا توجد طلبات الآن')
        else
          for (final r in d.waiting) _waitingCard(r, d.names),
        const SizedBox(height: 20),
        const Text('آخر عمليات الصرف',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        if (d.done.isEmpty)
          const Text('لا شيء بعد', style: TextStyle(color: Color(0xFF5B6572)))
        else
          for (final r in d.done) _doneTile(r, d.names),
      ];

  List<Widget> _depositBody(_Data d) {
    var done = d.done;
    if (_canBook && _showDone) {
      if (_bookFilter == 'open') {
        done = done.where((r) => r['booked_at'] == null).toList();
      } else if (_bookFilter == 'booked') {
        done = done.where((r) => r['booked_at'] != null).toList();
      }
    }
    return [
      SegmentedButton<bool>(
        segments: [
          ButtonSegment(
              value: false, label: Text('بانتظار الإيداع (${d.waiting.length})')),
          const ButtonSegment(value: true, label: Text('تم الإيداع')),
        ],
        selected: {_showDone},
        onSelectionChanged: (v) => setState(() => _showDone = v.first),
      ),
      const SizedBox(height: 14),
      if (!_showDone) ...[
        if (d.waiting.isEmpty)
          _empty('لا توجد إيداعات بانتظار التنفيذ')
        else
          for (final r in d.waiting) _waitingCard(r, d.names),
      ] else ...[
        if (_canBook)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 8,
              children: [
                for (final e in const {
                  'all': 'الكل',
                  'open': 'غير مقيَّد',
                  'booked': 'مقيَّد',
                }.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _bookFilter == e.key,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _bookFilter = e.key),
                  ),
              ],
            ),
          ),
        if (done.isEmpty)
          _empty('لا توجد إيداعات')
        else
          for (final r in done) _doneTile(r, d.names, deposit: true),
      ],
    ];
  }

  Widget _empty(String t) => Padding(
        padding: const EdgeInsets.all(28),
        child: Center(
            child: Text(t, style: const TextStyle(color: Color(0xFF5B6572)))),
      );

  Widget _waitingCard(Map<String, dynamic> r, Map<String, String> names) {
    final id = r['id'] as String;
    final mine = r['requester_id'] == supabase.auth.currentUser!.id;
    final who = mine ? 'طلبي' : (names[r['requester_id']] ?? 'موظف');
    final busy = _busy.contains(id);
    final deposit = r['kind'] == 'deposit';
    final number = '${r['deposit_number'] ?? ''}';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE4E2DA)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(who,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                Text('${formatAmount(toNum(r['amount']))} ر.ي',
                    style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF9A7818))),
              ],
            ),
            const SizedBox(height: 6),
            Align(
                alignment: AlignmentDirectional.centerStart,
                child: KindChip(r)),
            if (deposit) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F3FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${r['wallet']}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF5B21B6))),
                          const SizedBox(height: 2),
                          Text(number,
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'نسخ الرقم',
                      icon: const Icon(Icons.copy),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: number));
                        _toast('تم نسخ الرقم');
                      },
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text('${r['reason']}', style: const TextStyle(fontSize: 15)),
            if (r['submitted_by'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                    'قُدِّم من حساب ${names[r['submitted_by']] ?? 'زميل'}',
                    style: const TextStyle(
                        color: Color(0xFF9A7818),
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
              ),
            const SizedBox(height: 4),
            Text(formatDateTime(r['created_at'] as String?),
                style: const TextStyle(color: Color(0xFF5B6572), fontSize: 12)),
            if (deposit) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _refFor(id),
                decoration: const InputDecoration(
                  labelText: 'رقم الحوالة/المرجع (اختياري)',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (busy)
              const Center(child: CircularProgressIndicator())
            else
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: () => _disburse(r, who),
                  child: Text(
                    deposit ? 'تم الإيداع' : 'صرف المبلغ',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _doneTile(Map<String, dynamic> r, Map<String, String> names,
      {bool deposit = false}) {
    final who = names[r['requester_id']] ?? 'موظف';
    final booked = r['booked_at'] != null;
    final ref = '${r['transfer_ref'] ?? ''}';
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('$who • ${formatAmount(toNum(r['amount']))} ر.ي',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                Text(
                    r['status'] == 'confirmed'
                        ? 'مؤكَّد الاستلام'
                        : r['status'] == 'disputed'
                            ? 'معترَض عليه'
                            : 'تم الصرف',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: r['status'] == 'disputed'
                            ? const Color(0xFF991B1B)
                            : null)),
                if (can('delete_operations'))
                  IconButton(
                    tooltip: 'حذف العملية',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.delete_outline,
                        size: 20, color: Color(0xFFB91C1C)),
                    onPressed: () => deleteOperation(context, r, who),
                  ),
              ],
            ),
            if ((isAdminRole(widget.role) || _cashier) &&
                (names[r['disbursed_by']] ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text('نفّذها: ${names[r['disbursed_by']]}',
                    style: const TextStyle(
                        color: Color(0xFF5B6572), fontSize: 12)),
              ),
            if (r['submitted_by'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                    'قُدِّم من حساب ${names[r['submitted_by']] ?? 'زميل'}',
                    style: const TextStyle(
                        color: Color(0xFF9A7818),
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
              ),
            const SizedBox(height: 4),
            Text(
              deposit
                  ? '${r['wallet']} • ${r['deposit_number']}'
                      '${ref.isEmpty ? '' : ' • مرجع: $ref'}'
                  : '${kindLabel(r)} • ${r['reason']}',
              textDirection: deposit ? TextDirection.ltr : null,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF5B6572), fontSize: 13),
            ),
            if (deposit && _canBook)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: booked
                    ? const Row(children: [
                        Icon(Icons.verified,
                            size: 18, color: Color(0xFF166534)),
                        SizedBox(width: 6),
                        Text('مقيَّد محاسبياً',
                            style: TextStyle(
                                color: Color(0xFF166534), fontSize: 13)),
                      ])
                    : (_busy.contains(r['id'])
                        ? const SizedBox(
                            height: 24,
                            width: 24,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : OutlinedButton.icon(
                            onPressed: () => _book(r),
                            icon: const Icon(Icons.fact_check_outlined,
                                size: 18),
                            label: const Text('تم القيد المحاسبي'),
                          )),
              ),
          ],
        ),
      ),
    );
  }
}
