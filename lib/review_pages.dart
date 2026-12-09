import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'account_details.dart';
import 'app_state.dart';
import 'main.dart' show supabase;
import 'notify_service.dart';
import 'ops_actions.dart';
import 'utils.dart';

const _historyLabels = <String, String>{
  'approved': 'معتمد',
  'rejected': 'مرفوض',
  'disbursed': 'تم الصرف',
  'confirmed': 'مؤكَّد الاستلام',
  'cancelled': 'ملغي',
};

class ReviewPage extends StatefulWidget {
  const ReviewPage({super.key});

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _Data {
  final List<Map<String, dynamic>> actionable;
  final List<Map<String, dynamic>> awaiting;
  final List<Map<String, dynamic>> disputed;
  final List<Map<String, dynamic>> history;
  final Map<String, String> names;
  // مفاتيح "المستخدم|المجموعة" التي لديها طلب غير مؤكَّد الاستلام
  final Set<String> blocked;
  _Data(this.actionable, this.awaiting, this.disputed, this.history, this.names,
      this.blocked);
}

String _group(Map<String, dynamic> r) => r['kind'] == 'general' ? 'g' : 'p';

class _ReviewPageState extends State<ReviewPage>
    with AutomaticKeepAliveClientMixin {
  late Future<_Data> _future = _fetch();
  final Set<String> _busy = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    appRefresh.addListener(_reload);
  }

  @override
  void dispose() {
    appRefresh.removeListener(_reload);
    super.dispose();
  }

  Future<_Data> _fetch() async {
    final me = supabase.auth.currentUser!.id;
    final actionable = List<Map<String, dynamic>>.from(await supabase
        .from('expense_requests')
        .select()
        .eq('status', 'pending')
        .neq('requester_id', me)
        .order('created_at', ascending: true));
    final awaiting = List<Map<String, dynamic>>.from(await supabase
        .from('expense_requests')
        .select()
        .eq('status', 'awaiting_user')
        .neq('requester_id', me)
        .order('amount_changed_at', ascending: true));
    final disputed = List<Map<String, dynamic>>.from(await supabase
        .from('expense_requests')
        .select()
        .eq('status', 'disputed')
        .neq('requester_id', me)
        .order('dispute_at', ascending: true));
    final history = List<Map<String, dynamic>>.from(await supabase
        .from('expense_requests')
        .select()
        .inFilter('status',
            ['approved', 'rejected', 'disbursed', 'confirmed', 'cancelled'])
        .order('updated_at', ascending: false)
        .limit(30));
    final unconfirmed = List<Map<String, dynamic>>.from(await supabase
        .from('expense_requests')
        .select('requester_id, kind')
        .inFilter('status', ['approved', 'disbursed', 'disputed']));
    final blocked = <String>{
      for (final r in unconfirmed) '${r['requester_id']}|${_group(r)}',
    };
    final all = [...actionable, ...awaiting, ...disputed, ...history];
    final names = await fetchNames([
      for (final r in all) r['requester_id'] as String,
      for (final r in all)
        if (r['submitted_by'] != null) r['submitted_by'] as String,
      for (final r in all)
        if (r['disbursed_by'] != null) r['disbursed_by'] as String,
      for (final r in all)
        if (r['approver_id'] != null) r['approver_id'] as String,
    ]);
    return _Data(actionable, awaiting, disputed, history, names, blocked);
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

  Future<void> _run(
      String id, String fn, Map<String, dynamic> params, String ok) async {
    if (_busy.contains(id)) return;
    setState(() => _busy.add(id));
    final nKey = fn == 'resolve_dispute' ? 'req:$id:disputed' : 'req:$id:review';
    try {
      await supabase.rpc(fn, params: params);
      unawaited(NotifyService.instance.dismissEverywhere(
          nKey, tab: 'review', requestId: id));
      _toast(ok);
    } on PostgrestException catch (e) {
      final m = e.message.toLowerCase();
      if (m.contains('request not pending') ||
          m.contains('invalid request status') ||
          m.contains('already')) {
        unawaited(NotifyService.instance.dismissEverywhere(
            nKey, tab: 'review', requestId: id));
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

  Future<void> _approve(Map<String, dynamic> r, String who) async {
    final amount = formatAmount(toNum(r['amount']));
    final ok = await confirmDialog(
      context,
      title: 'الموافقة على الطلب',
      message: 'الموافقة على ${r['kind'] == 'deposit' ? 'إيداع' : 'صرف'} $amount ر.ي لـ $who؟',
      confirmText: 'موافقة',
    );
    if (ok) {
      await _run(r['id'] as String, 'approve_request', {'p_id': r['id']},
          'تمت الموافقة');
    }
  }

  Future<void> _reject(Map<String, dynamic> r) async {
    final reason = await askText(
      context,
      title: 'رفض الطلب',
      label: 'سبب الرفض',
      required: true,
      confirmText: 'رفض',
      confirmColor: const Color(0xFFB91C1C),
    );
    if (reason != null) {
      await _run(r['id'] as String, 'reject_request',
          {'p_id': r['id'], 'p_reason': reason}, 'تم رفض الطلب');
    }
  }

  Future<void> _modify(Map<String, dynamic> r, String who) async {
    setState(() => _busy.add(r['id'] as String));
    await modifyAmountFlow(context, r, who);
    if (mounted) setState(() => _busy.remove(r['id'] as String));
  }

  Future<void> _resolve(Map<String, dynamic> r, String who, String action) async {
    final amount = formatAmount(toNum(r['amount']));
    final ok = await confirmDialog(
      context,
      title: action == 'confirm' ? 'اعتماد الاستلام' : 'إلغاء العملية',
      message: action == 'confirm'
          ? 'اعتماد أن $who استلم $amount ر.ي؟ سيُسجَّل في كشف حسابه.'
          : 'إلغاء عملية $who بمبلغ $amount ر.ي دون تسجيلها في الكشوف؟',
      confirmText: action == 'confirm' ? 'اعتماد' : 'إلغاء العملية',
      confirmColor: action == 'confirm' ? null : const Color(0xFFB91C1C),
    );
    if (ok) {
      await _run(r['id'] as String, 'resolve_dispute',
          {'p_id': r['id'], 'p_action': action}, 'تمت المعالجة');
    }
  }

  Future<void> _delete(Map<String, dynamic> r, String who) async {
    await deleteOperation(context, r, who);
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
            children: [
              Text('طلبات بانتظار مراجعتك (${d.actionable.length})',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              if (d.actionable.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(
                    child: Text('لا توجد طلبات الآن',
                        style: TextStyle(color: Color(0xFF5B6572))),
                  ),
                )
              else
                for (final r in d.actionable) _actionCard(r, d),
              if (d.awaiting.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text('بانتظار رد المستخدم على المبلغ المعدّل (${d.awaiting.length})',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                for (final r in d.awaiting) _awaitingCard(r, d),
              ],
              if (d.disputed.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text('عمليات معترَض عليها: «لم أستلم» (${d.disputed.length})',
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF991B1B))),
                const SizedBox(height: 8),
                for (final r in d.disputed) _disputedCard(r, d),
              ],
              const SizedBox(height: 20),
              const Text('آخر العمليات',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (d.history.isEmpty)
                const Text('لا شيء بعد',
                    style: TextStyle(color: Color(0xFF5B6572)))
              else
                for (final r in d.history) _historyTile(r, d.names),
            ],
          );
        },
      ),
    );
  }

  Widget _actionCard(Map<String, dynamic> r, _Data d) {
    final id = r['id'] as String;
    final who = d.names[r['requester_id']] ?? 'موظف';
    final busy = _busy.contains(id);
    final blocked = d.blocked.contains('${r['requester_id']}|${_group(r)}');
    final number = '${r['deposit_number'] ?? ''}';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
            color: blocked ? const Color(0xFFFCA5A5) : const Color(0xFFE4E2DA)),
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
                Text(
                  '${formatAmount(toNum(r['amount']))} ر.ي',
                  style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF9A7818)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: KindChip(r),
            ),
            if (r['kind'] == 'deposit' && number.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('رقم الإيداع: $number',
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(color: Color(0xFF5B6572))),
              ),
            const SizedBox(height: 8),
            Text('${r['reason']}', style: const TextStyle(fontSize: 15)),
            if (r['submitted_by'] != null) _submittedNote(r, d.names),
            if (r['approver_id'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  r['approver_id'] == supabase.auth.currentUser!.id
                      ? 'موجَّه إليك للاعتماد'
                      : 'موجَّه للاعتماد إلى: ${d.names['${r['approver_id']}'] ?? ''}',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: r['approver_id'] == supabase.auth.currentUser!.id
                          ? const Color(0xFF166534)
                          : const Color(0xFF6B7280)),
                ),
              ),
            const SizedBox(height: 6),
            Text(formatDateTime(r['created_at'] as String?),
                style: const TextStyle(color: Color(0xFF5B6572), fontSize: 12)),
            AccountDetails(
                userId: '${r['requester_id']}', excludeRequestId: id),
            if (blocked) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  'لدى صاحب الطلب طلب سابق لم يؤكّد استلامه بعد، لذلك لا يمكن اعتماد هذا الطلب الآن.',
                  style: TextStyle(color: Color(0xFF991B1B), height: 1.5),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (busy)
              const Center(child: CircularProgressIndicator())
            else
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: FilledButton(
                        onPressed: blocked ? null : () => _approve(r, who),
                        child: const Text('موافقة'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (can('edit_amount')) ...[
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: OutlinedButton(
                          onPressed: () => _modify(r, who),
                          child: const Text('تعديل المبلغ',
                              style: TextStyle(fontSize: 12.5)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFB91C1C)),
                        onPressed: () => _reject(r),
                        child: const Text('رفض'),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _submittedNote(Map<String, dynamic> r, Map<String, String> names) =>
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          children: [
            const Icon(Icons.people_outline, size: 15, color: Color(0xFF9A7818)),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                  'قُدِّم من حساب ${names[r['submitted_by']] ?? 'زميل'}',
                  style: const TextStyle(
                      color: Color(0xFF9A7818),
                      fontSize: 12,
                      fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );

  Widget _awaitingCard(Map<String, dynamic> r, _Data d) {
    final id = r['id'] as String;
    final who = d.names[r['requester_id']] ?? 'موظف';
    final busy = _busy.contains(id);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: const Color(0xFFFFF7ED),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFFED7AA)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(who,
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(
                'المطلوب ${formatAmount(toNum(r['original_amount'] ?? r['amount']))} ر.ي  ←  '
                'المعدّل ${formatAmount(toNum(r['amount']))} ر.ي',
                style: const TextStyle(
                    color: Color(0xFF9A3412), fontWeight: FontWeight.w800)),
            if (r['amount_note'] == 'exceeds_allowance')
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('المبلغ يتجاوز سقف حسابه (تجاوز مسجَّل)',
                    style: TextStyle(color: Color(0xFF92400E), fontSize: 12)),
              ),
            if (r['submitted_by'] != null) _submittedNote(r, d.names),
            const SizedBox(height: 4),
            const Text('بانتظار قبوله أو رفضه',
                style: TextStyle(color: Color(0xFF6B7280), fontSize: 12)),
            const SizedBox(height: 8),
            if (busy)
              const Center(child: CircularProgressIndicator())
            else
              Row(
                children: [
                  if (can('edit_amount'))
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _modify(r, who),
                        child: const Text('تعديل المبلغ مجدداً'),
                      ),
                    ),
                  if (can('edit_amount')) const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFB91C1C)),
                      onPressed: () => _reject(r),
                      child: const Text('رفض الطلب'),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _disputedCard(Map<String, dynamic> r, _Data d) {
    final id = r['id'] as String;
    final who = d.names[r['requester_id']] ?? 'موظف';
    final busy = _busy.contains(id);
    final by = d.names[r['disbursed_by']];
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: const Color(0xFFFEF2F2),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFFCA5A5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(who,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold)),
                ),
                Text('${formatAmount(toNum(r['amount']))} ر.ي',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, color: Color(0xFF991B1B))),
              ],
            ),
            const SizedBox(height: 4),
            Text('${kindLabel(r)} • ${r['reason']}',
                style: const TextStyle(fontSize: 13, color: Color(0xFF5B6572))),
            if (by != null && by.isNotEmpty)
              Text('صرفها: $by',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF5B6572))),
            if (r['submitted_by'] != null) _submittedNote(r, d.names),
            const SizedBox(height: 4),
            const Text('يقول صاحب الطلب إنه لم يستلم المبلغ',
                style: TextStyle(
                    color: Color(0xFF991B1B),
                    fontWeight: FontWeight.w700,
                    fontSize: 12)),
            const SizedBox(height: 8),
            if (busy)
              const Center(child: CircularProgressIndicator())
            else
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _resolve(r, who, 'confirm'),
                      child: const Text('اعتماد الاستلام'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFB91C1C)),
                      onPressed: () => _resolve(r, who, 'cancel'),
                      child: const Text('إلغاء العملية'),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _historyTile(Map<String, dynamic> r, Map<String, String> names) {
    final who = names[r['requester_id']] ?? 'موظف';
    final by = names[r['disbursed_by']];
    final extra = <String>[
      kindLabel(r),
      '${r['reason']}',
      if (by != null && by.isNotEmpty) 'صرفها: $by',
      if (r['submitted_by'] != null)
        'قُدِّم من حساب ${names[r['submitted_by']] ?? 'زميل'}',
    ];
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        dense: true,
        title: Text('$who • ${formatAmount(toNum(r['amount']))} ر.ي'),
        subtitle: Text(extra.join(' • '),
            maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_historyLabels[r['status']] ?? '',
                style:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            if (can('delete_operations'))
              IconButton(
                tooltip: 'حذف العملية',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.delete_outline,
                    size: 20, color: Color(0xFFB91C1C)),
                onPressed: () => _delete(r, who),
              ),
          ],
        ),
      ),
    );
  }
}
