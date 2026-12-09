import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_contact_picker/flutter_native_contact_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_state.dart';
import 'brand.dart';
import 'brand_tabs.dart';
import 'main.dart' show supabase;
import 'notify_service.dart';
import 'ops_actions.dart';
import 'utils.dart';

class _Status {
  final String label;
  final Color bg;
  final Color fg;
  const _Status(this.label, this.bg, this.fg);
}

const _statuses = <String, _Status>{
  'pending': _Status('معلّق', Color(0xFFFEF3C7), Color(0xFF92400E)),
  'approved': _Status('معتمد', Color(0xFFDBEAFE), Color(0xFF1E40AF)),
  'rejected': _Status('مرفوض', Color(0xFFFEE2E2), Color(0xFF991B1B)),
  'disbursed': _Status('تم الصرف', Color(0xFFEDE9FE), Color(0xFF5B21B6)),
  'confirmed': _Status('مؤكَّد', Color(0xFFDCFCE7), Color(0xFF166534)),
  'cancelled': _Status('ملغي', Color(0xFFE5E7EB), Color(0xFF374151)),
  'awaiting_user': _Status('بانتظار ردك', Color(0xFFFFEDD5), Color(0xFF9A3412)),
  'disputed': _Status('معترَض عليه', Color(0xFFFEE2E2), Color(0xFF991B1B)),
};

const openStatuses = [
  'pending',
  'awaiting_user',
  'approved',
  'disbursed',
  'disputed',
];

String latinDigitsOf(String input) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  var s = input;
  for (var i = 0; i < arabic.length; i++) {
    s = s.replaceAll(arabic[i], '$i');
  }
  return s;
}

/// تبويب «تقديم طلب» وفيه تبويبات فرعية: نقد / إيداع / عام (حسب الصلاحيات)
class RequestsHome extends StatefulWidget {
  final String name;
  final String role;
  const RequestsHome({super.key, required this.name, required this.role});

  @override
  State<RequestsHome> createState() => _RequestsHomeState();
}

class _RequestsHomeState extends State<RequestsHome> {
  RequestCounts _c = const RequestCounts();

  String get name => widget.name;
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
    if (can('submit_cash')) {
      badges.add(_c.mineCash);
      labels.add('نقد');
      icons.add(Icons.account_balance_wallet_outlined);
      views.add(KindRequestsTab(kind: 'cash', role: role, name: name));
    }
    if (can('submit_deposit')) {
      badges.add(_c.mineDeposit);
      labels.add('إيداع');
      icons.add(Icons.credit_card);
      views.add(KindRequestsTab(kind: 'deposit', role: role, name: name));
    }
    if (can('submit_general')) {
      badges.add(_c.mineGeneral);
      labels.add('عام');
      icons.add(Icons.apartment);
      views.add(KindRequestsTab(kind: 'general', role: role, name: name));
    }
    if (views.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('لا تملك صلاحية تقديم طلبات',
              style: TextStyle(color: Color(0xFF5B6572))),
        ),
      );
    }
    return BrandSegmentedTabs(
      key: ValueKey(labels.join('|')),
      labels: labels,
      icons: icons,
      views: views,
      badges: badges,
    );
  }
}

class _MineData {
  final List<Map<String, dynamic>> all;
  final Map<String, dynamic>? allowance;
  final Map<String, String> names;
  _MineData(this.all, this.allowance, this.names);
}

class KindRequestsTab extends StatefulWidget {
  final String kind; // cash | deposit | general
  final String role;
  final String name;
  const KindRequestsTab({
    super.key,
    required this.kind,
    required this.role,
    required this.name,
  });

  @override
  State<KindRequestsTab> createState() => _KindRequestsTabState();
}

class _KindRequestsTabState extends State<KindRequestsTab>
    with AutomaticKeepAliveClientMixin {
  late Future<_MineData> _future = _fetch();

  @override
  bool get wantKeepAlive => true;

  bool get _personal => widget.kind != 'general';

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

  Future<_MineData> _fetch() async {
    final rows = await supabase
        .from('expense_requests')
        .select()
        .eq('requester_id', supabase.auth.currentUser!.id)
        .order('created_at', ascending: false);
    Map<String, dynamic>? allowance;
    if (_personal) {
      try {
        final r = await supabase.rpc('my_allowance');
        if (r is List && r.isNotEmpty) {
          allowance = Map<String, dynamic>.from(r.first as Map);
        }
      } catch (_) {}
    }
    final list = List<Map<String, dynamic>>.from(rows);
    final names = await fetchNames([
      for (final r in list)
        if (r['submitted_by'] != null) r['submitted_by'] as String,
    ]);
    return _MineData(list, allowance, names);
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

  Map<String, dynamic>? _openPersonal(List<Map<String, dynamic>> all) {
    for (final r in all) {
      if ((r['kind'] == 'cash' || r['kind'] == 'deposit') &&
          openStatuses.contains(r['status'])) {
        return r;
      }
    }
    return null;
  }

  Future<void> _newRequest() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: NewRequestSheet(
            kind: widget.kind, showApprover: !isAdminRole(widget.role)),
      ),
    );
    if (created == true) {
      _toast(isAdminRole(widget.role)
          ? 'تم إرسال الطلب، وهو معتمد وبانتظار التنفيذ'
          : 'تم إرسال الطلب إلى الإدارة');
      notifyChanged();
    }
  }

  Future<void> _rpc(String fn, String id, String okMessage) async {
    final key = fn == 'cancel_request' ? 'req:$id' : 'req:$id:receipt';
    try {
      await supabase.rpc(fn, params: {'p_id': id});
      unawaited(NotifyService.instance.dismissEverywhere(
          key, tab: 'request', requestId: id));
      _toast(okMessage);
    } on PostgrestException catch (e) {
      final m = e.message.toLowerCase();
      if (m.contains('not disbursed') ||
          m.contains('invalid request status') ||
          m.contains('cannot cancel') ||
          m.contains('already')) {
        unawaited(NotifyService.instance.dismissEverywhere(
            key, tab: 'request', requestId: id));
        _toast('تم التعامل مع هذا الطلب مسبقاً');
      } else {
        _toast(arabicError(e), error: true);
      }
    } catch (_) {
      _toast('تعذّر الاتصال. تحقق من الإنترنت وحاول مرة أخرى', error: true);
    }
    notifyChanged();
  }

  Future<void> _confirmReceipt(Map<String, dynamic> r) async {
    final amount = formatAmount(toNum(r['amount']));
    final deposit = r['kind'] == 'deposit';
    final ok = await confirmDialog(
      context,
      title: 'تأكيد الاستلام',
      message: deposit
          ? 'هل وصلك مبلغ $amount ر.ي على ${r['wallet']}؟\nسيُسجَّل في كشف حسابك ولا يمكن التراجع.'
          : 'هل استلمتَ مبلغ $amount ر.ي فعلاً؟\nسيُسجَّل في كشف حسابك ولا يمكن التراجع.',
      confirmText: deposit ? 'نعم، وصلني' : 'نعم، استلمتُ',
    );
    if (ok) await _rpc('confirm_receipt', r['id'] as String, 'تم تأكيد الاستلام');
  }

  Future<void> _dispute(Map<String, dynamic> r) async {
    final amount = formatAmount(toNum(r['amount']));
    final ok = await confirmDialog(
      context,
      title: 'لم أستلم',
      message: 'هل تؤكد أنك لم تستلم مبلغ $amount ر.ي؟\n'
          'لن يُسجَّل في كشف حسابك، وسيصل تنبيه إلى الإدارة وأمين الصندوق.',
      confirmText: 'نعم، لم أستلم',
      confirmColor: const Color(0xFFB91C1C),
    );
    if (ok) await _rpc('dispute_receipt', r['id'] as String, 'تم تسجيل اعتراضك وإبلاغ الإدارة');
  }

  Future<void> _cancel(Map<String, dynamic> r) async {
    final ok = await confirmDialog(
      context,
      title: 'إلغاء الطلب',
      message: 'هل تريد إلغاء هذا الطلب؟',
      confirmText: 'إلغاء الطلب',
    );
    if (ok) await _rpc('cancel_request', r['id'] as String, 'تم إلغاء الطلب');
  }

  String _hint(Map<String, dynamic> r) {
    final deposit = r['kind'] == 'deposit';
    switch (r['status']) {
      case 'pending':
        return 'بانتظار موافقة الإدارة';
      case 'approved':
        if (deposit) return 'بانتظار تنفيذ الإيداع';
        return widget.role == 'cashier'
            ? 'نفّذ صرفه من تبويب «للصرف»'
            : 'بانتظار الصرف من أمين الصندوق';
      case 'rejected':
        final why = (r['reject_reason'] as String?)?.trim() ?? '';
        if (r['user_rejected'] == true) return 'رفضتَ المبلغ المعدّل. السبب: $why';
        return why.isEmpty ? 'تم رفض الطلب' : 'سبب الرفض: $why';
      case 'disbursed':
        return deposit ? 'تم الإيداع، بانتظار تأكيدك' : 'بانتظار تأكيدك للاستلام';
      case 'confirmed':
        return r['kind'] == 'general' ? 'سُجّل في المصروفات العامة' : 'سُجّل في كشف حسابك';
      case 'cancelled':
        return 'ألغيتَ هذا الطلب';
      case 'awaiting_user':
        return 'عدّلت الإدارة المبلغ، وبانتظار قبولك أو رفضك';
      case 'disputed':
        return 'سجّلتَ أنك لم تستلم المبلغ. الإدارة تتابع الأمر';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RefreshIndicator(
      onRefresh: () async {
        _reload();
        await _future;
      },
      child: FutureBuilder<_MineData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return ListView(children: const [
              Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(child: CircularProgressIndicator())),
            ]);
          }
          if (snapshot.hasError) {
            return ListView(padding: const EdgeInsets.all(20), children: [
              LoadError(
                  error: snapshot.error,
                  what: 'تعذّر تحميل الطلبات',
                  onRetry: _reload),
            ]);
          }
          final d = snapshot.data!;
          final rows = d.all.where((r) => r['kind'] == widget.kind).toList();
          final open = _personal ? _openPersonal(d.all) : null;
          final blocked = open != null;
          final al = d.allowance;
          final noBalance = _personal &&
              al != null &&
              al['available'] != null &&
              toNum(al['available']) <= 0;

          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            children: [
              if (blocked)
                Container(
                  padding: const EdgeInsets.all(14),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline, color: Color(0xFF92400E)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'لديك طلب ${open!['kind'] == 'deposit' ? 'إيداع' : 'نقد'} '
                          'بمبلغ ${formatAmount(toNum(open!['amount']))} ر.ي '
                          'لم يكتمل بعد. لا يمكنك تقديم طلب جديد حتى يُؤكَّد استلامه '
                          'أو يُرفض/يُلغى.',
                          style: const TextStyle(
                              color: Color(0xFF92400E), height: 1.6),
                        ),
                      ),
                    ],
                  ),
                )
              else if (noBalance)
                Container(
                  padding: const EdgeInsets.all(14),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    can('override_cap')
                        ? 'رصيدك الدائن المتاح الآن صفر. يمكنك الطلب مع تجاوز سقف الحساب بعد تنبيه.'
                        : 'رصيدك الدائن المتاح الآن صفر. لا يمكنك الطلب حتى يُضاف إلى حسابك رصيد دائن.',
                    style: const TextStyle(color: Color(0xFF991B1B), height: 1.6),
                  ),
                ),
              FilledButton.icon(
                style: brandButton().copyWith(
                  side: const WidgetStatePropertyAll(
                      BorderSide(color: Color(0x4DD4AF37))),
                ),
                onPressed: blocked ? null : _newRequest,
                icon: const Icon(Icons.add),
                label: Text(
                  widget.kind == 'cash'
                      ? 'طلب نقد جديد'
                      : widget.kind == 'deposit'
                          ? 'طلب إيداع جديد'
                          : 'طلب مصروف عام',
                ),
              ),
              if (widget.kind == 'general')
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'المصروف العام لأنشطة المؤسسة، ويُسجَّل في مصروفات الصندوق ولا يُحتسب من سقفك.',
                    style: TextStyle(color: Color(0xFF5B6572), fontSize: 12),
                  ),
                ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.kind == 'cash'
                          ? 'سجل طلبات النقد الأخيرة'
                          : widget.kind == 'deposit'
                              ? 'سجل طلبات الإيداع'
                              : 'سجل المصروفات العامة',
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: brandDark),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFF1F2F4)),
                    ),
                    child: Text('${rows.length} ${rows.length == 1 ? 'طلب' : 'طلبات'}',
                        style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF6B7280))),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(
                    child: Text('لا توجد طلبات بعد',
                        style: TextStyle(color: Color(0xFF5B6572))),
                  ),
                )
              else
                for (final r in rows) _requestCard(r, d.names),
            ],
          );
        },
      ),
    );
  }

  Widget _requestCard(Map<String, dynamic> r, Map<String, String> names) {
    final st = _statuses[r['status']] ??
        const _Status('—', Color(0xFFE5E7EB), Color(0xFF374151));
    final status = r['status'] as String?;
    final number = '${r['deposit_number'] ?? ''}';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: status == 'disbursed'
              ? const Color(0xFFC4B5FD)
              : const Color(0xFFF1F2F4),
        ),
        boxShadow: const [
          BoxShadow(
              color: Color(0x0D121619), blurRadius: 14, offset: Offset(0, 3)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r['kind'] == 'deposit' && number.isNotEmpty
                          ? '${r['reason']} • ${r['wallet']} ($number)'
                          : '${r['reason']}',
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: brandDark),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 2),
                          decoration: BoxDecoration(
                            color: st.bg,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(st.label,
                              style: TextStyle(
                                  color: st.fg,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800)),
                        ),
                        Text(formatDateTime(r['created_at'] as String?),
                            style: const TextStyle(
                                color: Color(0xFF9CA3AF), fontSize: 11)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8F9FA),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFF1F2F4)),
                ),
                child: Column(
                  children: [
                    Text(formatAmount(toNum(r['amount'])),
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: brandDark)),
                    const Text('ر.ي',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF9A7818))),
                  ],
                ),
              ),
            ],
          ),
          if (r['submitted_by'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  const Icon(Icons.people_outline,
                      size: 15, color: Color(0xFF9A7818)),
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
            ),
          if (_hint(r).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_hint(r),
                  style: const TextStyle(
                      color: Color(0xFF6B7280), fontSize: 12, height: 1.5)),
            ),
          if (status == 'awaiting_user') ...[
            if (r['original_amount'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                    'المبلغ الذي طلبته: ${formatAmount(toNum(r['original_amount']))} ر.ي  ←  '
                    'المبلغ الموافَق عليه: ${formatAmount(toNum(r['amount']))} ر.ي',
                    style: const TextStyle(
                        color: Color(0xFF9A3412),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        height: 1.5)),
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF166534),
                          foregroundColor: Colors.white),
                      onPressed: () async {
                        await answerModifiedAmount(context, r, true);
                      },
                      child: const Text('قبول المبلغ'),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFB91C1C)),
                      onPressed: () async {
                        await answerModifiedAmount(context, r, false);
                      },
                      child: const Text('رفض'),
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (status == 'disbursed') ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: SizedBox(
                    height: 46,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF5B21B6),
                          foregroundColor: Colors.white),
                      onPressed: () => _confirmReceipt(r),
                      child: Text(
                        r['kind'] == 'deposit'
                            ? 'أؤكد وصول المبلغ'
                            : 'أؤكد استلام المبلغ',
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFB91C1C),
                          side: const BorderSide(color: Color(0xFFFCA5A5))),
                      onPressed: () => _dispute(r),
                      child: const Text('لم أستلم',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (status == 'disputed') ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 42,
              child: OutlinedButton(
                onPressed: () => _confirmReceipt(r),
                child: const Text('وصلني المبلغ، أؤكد الاستلام'),
              ),
            ),
          ],
          if (status == 'pending' || status == 'awaiting_user')
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => _cancel(r),
                child: const Text('إلغاء الطلب'),
              ),
            ),
        ],
      ),
    );
  }
}

/// نافذة طلب جديد. في وضع «مساعدة زميل» يُمرَّر colleagueId/colleagueName
/// وتُرجِع رقم الطلب (نص) عند النجاح، وإلا تُرجِع true.
class NewRequestSheet extends StatefulWidget {
  final String kind;
  final String? colleagueId;
  final String? colleagueName;
  final bool showApprover;
  const NewRequestSheet({
    super.key,
    required this.kind,
    this.colleagueId,
    this.colleagueName,
    this.showApprover = true,
  });

  @override
  State<NewRequestSheet> createState() => _NewRequestSheetState();
}

class _NewRequestSheetState extends State<NewRequestSheet> {
  final _amount = TextEditingController();
  final _statement = TextEditingController();
  final _number = TextEditingController();
  List<String> _wallets = const [];
  List<String> _chips = const [];
  String? _wallet;
  bool _prefilled = false;
  bool _saving = false;
  String? _error;
  List<Map<String, dynamic>> _approvers = const [];
  String? _approver;
  bool _approverOpen = false;

  bool get _deposit => widget.kind == 'deposit';
  bool get _general => widget.kind == 'general';
  bool get _helper => widget.colleagueId != null;

  @override
  void initState() {
    super.initState();
    if (_deposit) _loadWallets();
    if (!_helper) _loadChips();
    if (!_general && !_helper) _loadAvail();
    if (widget.showApprover) _loadApprovers();
  }

  // الرصيد المتاح من السلفة (يظهر تحت المبلغ في النقد والإيداع)
  bool _availLoaded = false;
  bool _capped = false;
  num _avail = 0;

  Future<void> _loadAvail() async {
    try {
      final r = await supabase.rpc('my_allowance');
      if (r is List && r.isNotEmpty) {
        final m = Map<String, dynamic>.from(r.first as Map);
        if (mounted) {
          setState(() {
            _capped = m['monthly_cap'] != null;
            _avail = toNum(m['available'] ?? 0);
            _availLoaded = true;
          });
        }
      }
    } catch (_) {}
  }

  Widget _availLine() {
    if (!_availLoaded || _general || _helper) return const SizedBox.shrink();
    final amt = num.tryParse(latinDigitsOf(_amount.text).replaceAll(',', '').trim());
    final over = _capped && amt != null && amt > _avail;
    return Padding(
      padding: const EdgeInsets.only(top: 6, right: 4, left: 4),
      child: Row(children: [
        Icon(Icons.account_balance_wallet_outlined,
            size: 16,
            color: over ? const Color(0xFFDC2626) : const Color(0xFF9A7818)),
        const SizedBox(width: 6),
        const Text('الرصيد المتاح من السلفة: ',
            style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280))),
        Text(_capped ? '${formatAmount(_avail < 0 ? 0 : _avail)} ر.ي' : 'بدون سقف',
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: over ? const Color(0xFFDC2626) : brandDark)),
        if (over) ...[
          const SizedBox(width: 8),
          const Expanded(
            child: Text('المبلغ أكبر من المتاح',
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFDC2626))),
          ),
        ],
      ]),
    );
  }

  /// من يملك صلاحية الاعتماد (بأسمائهم المسجلة)
  Future<void> _loadApprovers() async {
    try {
      final rows = await supabase.rpc('list_approvers',
          params: {'p_exclude': widget.colleagueId});
      final list = List<Map<String, dynamic>>.from(rows as List);
      if (mounted) {
        setState(() {
          _approvers = list;
        });
      }
    } catch (_) {}
  }

  Widget _approverSection() {
    if (!widget.showApprover || _approvers.isEmpty) return const SizedBox.shrink();
    final sel = _approvers.where((a) => a['id'] == _approver).toList();
    final selName = sel.isEmpty ? null : '${sel.first['full_name']}';
    Widget tile(String? id, String name) {
      final on = _approver == id;
      return InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _approver = id),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Row(
            children: [
              Icon(on ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  size: 20, color: on ? brandGoldDark : const Color(0xFF9CA3AF)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(name,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                        color: brandDark)),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _approverOpen = !_approverOpen),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    selName == null
                        ? 'تحديد جهة الاعتماد'
                        : 'جهة الاعتماد: $selName',
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: brandGoldDark),
                  ),
                ),
                Icon(_approverOpen ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                    color: brandGoldDark),
              ],
            ),
          ),
        ),
        if (_approverOpen)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: brandBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                tile(null, 'بدون تحديد (يصل التنبيه لكل من له صلاحية الاعتماد)'),
                for (final a in _approvers) tile('${a['id']}', '${a['full_name']}'),
              ],
            ),
          ),
      ],
    );
  }

  @override
  void dispose() {
    _amount.dispose();
    _statement.dispose();
    _number.dispose();
    super.dispose();
  }

  /// اختصارات البيان: أكثر بيانات المستخدم تكراراً (حتى 3)، وفارغة إن لم يوجد سجل
  Future<void> _loadChips() async {
    try {
      final rows = await supabase
          .from('expense_requests')
          .select('reason')
          .eq('requester_id', supabase.auth.currentUser!.id)
          .eq('kind', widget.kind)
          .limit(300);
      final counts = <String, int>{};
      for (final r in rows) {
        final t = '${r['reason'] ?? ''}'.trim();
        if (t.isEmpty || t == 'نقداً' || t == 'إيداع') continue;
        counts[t] = (counts[t] ?? 0) + 1;
      }
      final entries = counts.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      if (!mounted) return;
      setState(() {
        _chips = [for (final e in entries.take(3)) e.key];
      });
    } catch (_) {}
  }

  Future<void> _loadWallets() async {
    try {
      final rows = await supabase
          .from('wallets')
          .select('name')
          .eq('active', true)
          .order('sort_order');
      if (!mounted) return;
      setState(() {
        _wallets = [for (final r in rows) '${r['name']}'];
      });
    } catch (_) {}
  }

  /// يفتح جهات الاتصال لاختيار رقم (بدون صلاحية قراءة كاملة للجهات)
  Future<void> _pickContact() async {
    try {
      final c = await FlutterNativeContactPicker().selectContact();
      if (c == null || !mounted) return;
      final nums = [
        for (final p in (c.phoneNumbers ?? <String>[]))
          if (p.trim().isNotEmpty) p.trim()
      ];
      if (nums.isEmpty) {
        setState(() => _error = 'جهة الاتصال بلا رقم هاتف');
        return;
      }
      var pick = nums.first;
      if (nums.length > 1) {
        final r = await showModalBottomSheet<String>(
          context: context,
          builder: (ctx) => SafeArea(
            child: ListView(shrinkWrap: true, children: [
              for (final n in nums)
                ListTile(
                    leading: const Icon(Icons.phone_outlined),
                    title: Text(n, textDirection: TextDirection.ltr),
                    onTap: () => Navigator.pop(ctx, n)),
            ]),
          ),
        );
        if (r == null) return;
        pick = r;
      }
      var d = latinDigitsOf(pick).replaceAll(RegExp(r'[^0-9]'), '');
      if (d.startsWith('00967')) d = d.substring(5);
      if (d.startsWith('967') && d.length == 12) d = d.substring(3);
      if (mounted) {
        setState(() {
          _number.text = d;
          _prefilled = false;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر فتح جهات الاتصال');
    }
  }

  Future<void> _fillMyPhone() async {
    try {
      final p = await supabase
          .from('profiles')
          .select('phone')
          .eq('id', supabase.auth.currentUser!.id)
          .single();
      final ph = '${p['phone'] ?? ''}'.trim();
      if (!mounted || ph.isEmpty) return;
      setState(() {
        _number.text = ph;
        _prefilled = false;
      });
    } catch (_) {}
  }

  Future<void> _pickWallet(String w) async {
    setState(() {
      _wallet = w;
      _prefilled = false;
    });
    _number.clear();
    if (_helper) return;
    try {
      final rows = await supabase
          .from('user_wallet_numbers')
          .select('number')
          .eq('user_id', supabase.auth.currentUser!.id)
          .eq('wallet', w)
          .order('last_used', ascending: false)
          .limit(1);
      if (!mounted || _wallet != w) return;
      if ((rows as List).isNotEmpty && _number.text.isEmpty) {
        setState(() {
          _number.text = '${rows.first['number']}';
          _prefilled = true;
        });
      }
    } catch (_) {}
  }

  Future<void> _submit() async {
    final amount =
        num.tryParse(latinDigitsOf(_amount.text).replaceAll(',', '').trim());
    var statement = _statement.text.trim();
    if (amount == null || amount <= 0) {
      setState(() => _error = 'اكتب مبلغاً صحيحاً');
      return;
    }
    if (_general && statement.isEmpty) {
      setState(() => _error = 'اكتب البيان');
      return;
    }
    final number = latinDigitsOf(_number.text).trim();
    if (_deposit) {
      if (_wallet == null) {
        setState(() => _error = 'اختر المحفظة');
        return;
      }
      if (number.isEmpty) {
        setState(() => _error = 'اكتب رقم الإيداع');
        return;
      }
    }
    if (statement.isEmpty) statement = _deposit ? 'إيداع' : 'نقداً';

    String? password;
    if (_helper) {
      password = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _ColleaguePasswordDialog(name: widget.colleagueName ?? ''),
      );
      if (password == null) return;
    }

    if (!_helper && !_general) {
      // تنبيه تجاوز سقف الحساب للجميع؛ المتابعة لمن يملك الصلاحية فقط
      try {
        final r = await supabase.rpc('my_allowance');
        if (r is List && r.isNotEmpty) {
          final al = Map<String, dynamic>.from(r.first as Map);
          if (al['monthly_cap'] != null && amount > toNum(al['available'])) {
            final avail = toNum(al['available']);
            if (!mounted) return;
            if (!can('override_cap')) {
              await showDialog<void>(
                context: context,
                builder: (ctx) => Directionality(
                  textDirection: TextDirection.rtl,
                  child: AlertDialog(
                    title: const Text('تنبيه: تجاوز سقف الحساب'),
                    content: Text(
                        'المبلغ ${formatAmount(amount)} ر.ي يتجاوز سقف حسابك '
                        '(الرصيد الدائن المتاح ${formatAmount(avail > 0 ? avail : 0)} ر.ي).\n'
                        'لا تملك صلاحية تجاوز سقف الحساب.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('حسناً')),
                    ],
                  ),
                ),
              );
              return;
            }
            final go = await confirmDialog(
              context,
              title: 'تنبيه: تجاوز سقف الحساب',
              message:
                  'المبلغ ${formatAmount(amount)} ر.ي يتجاوز سقف حسابك '
                  '(المتاح ${formatAmount(avail > 0 ? avail : 0)} ر.ي).\nهل تريد المتابعة مع التجاوز؟',
              confirmText: 'متابعة مع التجاوز',
              confirmColor: const Color(0xFF92400E),
            );
            if (!go) return;
          }
        }
      } catch (_) {}
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_helper) {
        final res = await supabase.rpc('submit_for_colleague', params: {
          'p_colleague': widget.colleagueId,
          'p_password': password,
          'p_kind': widget.kind,
          'p_amount': amount,
          'p_reason': statement,
          'p_wallet': _deposit ? _wallet : null,
          'p_number': _deposit ? number : null,
          'p_approver': _approver,
        });
        final m = Map<String, dynamic>.from(res as Map);
        if (m['ok'] == true) {
          if (mounted) Navigator.pop(context, '${m['id']}');
          return;
        }
        if (m['reason'] == 'locked') {
          final mins = ((toNum(m['seconds']) / 60).ceil()).clamp(1, 15);
          if (mounted) {
            setState(() => _error =
                'تم قفل التحقق لهذا الزميل بعد محاولات خاطئة. حاول بعد $mins دقيقة');
          }
        } else {
          if (mounted) {
            setState(() => _error =
                'كلمة مرور الزميل غير صحيحة. المحاولات المتبقية: ${m['remaining']}');
          }
        }
      } else {
        await supabase.from('expense_requests').insert({
          'requester_id': supabase.auth.currentUser!.id,
          'amount': amount,
          'reason': statement,
          'kind': widget.kind,
          if (_deposit) 'wallet': _wallet,
          if (_deposit) 'deposit_number': number,
          if (_approver != null) 'approver_id': _approver,
        });
        if (mounted) Navigator.pop(context, true);
      }
    } on PostgrestException catch (e) {
      var msg = arabicError(e);
      if (_helper && e.message.toLowerCase().contains('open request exists')) {
        msg = 'لدى الزميل طلب قيد الإجراء. يجب أن يكتمل أولاً';
      }
      if (mounted) setState(() => _error = msg);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر الاتصال. تحقق من الإنترنت وحاول مرة أخرى');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _label(String t, {Color color = brandDark}) => Padding(
        padding: const EdgeInsets.only(bottom: 5, right: 4),
        child: Text(t,
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w800, color: color)),
      );

  Widget _chip(String value) {
    final on = _statement.text.trim() == value;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() {
        _statement.text = value;
        _statement.selection = TextSelection.collapsed(offset: value.length);
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: on ? brandGoldLight : brandBg,
          borderRadius: BorderRadius.circular(12),
          border: on ? Border.all(color: const Color(0x66D4AF37)) : null,
        ),
        child: Text(value,
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: on ? const Color(0xFF8F6D13) : const Color(0xFF374151))),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final bottom = math.max(mq.viewInsets.bottom, mq.viewPadding.bottom) + 20;
    final title = _helper
        ? (_deposit ? 'إيداع لـ ${widget.colleagueName}' : 'نقد لـ ${widget.colleagueName}')
        : _general
            ? 'طلب مصروف عام'
            : _deposit
                ? 'طلب إيداع'
                : 'طلب نقد جديد';
    final sub = _helper
        ? 'سيُطلب من الزميل إدخال كلمة مروره للتحقق'
        : _general
            ? 'يُسجَّل في حساب المؤسسة'
            : _deposit
                ? 'اختر المحفظة'
                : 'صرف نقدي مباشر';
    const amountStyle = TextStyle(fontSize: 16, fontWeight: FontWeight.w800);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: brandDark)),
                      Text(sub,
                          style: const TextStyle(
                              fontSize: 11, color: Color(0xFF9CA3AF))),
                    ],
                  ),
                ),
                IconButton(
                  style: IconButton.styleFrom(backgroundColor: brandBg),
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_general)
              Container(
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: brandGoldLight,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0x73D4AF37)),
                ),
                child: const Text(
                  'مصروف خاص بالنشاط (نثريات وغيرها). يُسجَّل في حساب المؤسسة ولا يُقيَّد في حسابك الشخصي.',
                  style: TextStyle(
                      color: Color(0xFF7A5B0E),
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                      height: 1.6),
                ),
              ),
            if (_deposit) ...[
              if (_wallets.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 2.6,
                  children: [
                    for (final w in _wallets)
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _pickWallet(w),
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _wallet == w
                                ? brandGoldLight
                                : const Color(0xFFF8F9FA),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _wallet == w
                                  ? brandGold
                                  : const Color(0xFFE5E7EB),
                              width: _wallet == w ? 2 : 1,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (_wallet == w) ...[
                                const CircleAvatar(
                                  radius: 7,
                                  backgroundColor: brandDark,
                                  child: Icon(Icons.check,
                                      size: 10, color: brandGold),
                                ),
                                const SizedBox(width: 5),
                              ],
                              Text(w,
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: _wallet == w
                                          ? FontWeight.w800
                                          : FontWeight.w700,
                                      color: _wallet == w
                                          ? brandDark
                                          : const Color(0xFF374151))),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 12),
            ],
            _label('المبلغ'),
            TextField(
              controller: _amount,
              onChanged: (_) => setState(() {}),
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              style: amountStyle,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩.,]')),
              ],
              decoration: brandDecPlain(
                hint: '0',
                suffix: const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('ر.ي',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF9CA3AF))),
                ),
              ),
            ),
            _availLine(),
            if (_deposit) ...[
              const SizedBox(height: 12),
              _label(
                  _wallet == null
                      ? 'رقم الإيداع'
                      : 'رقم الإيداع ($_wallet)',
                  color: const Color(0xFF9A7818)),
              TextField(
                controller: _number,
                keyboardType: TextInputType.phone,
                textDirection: TextDirection.ltr,
                onChanged: (_) {
                  if (_prefilled) setState(() => _prefilled = false);
                },
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                decoration: brandDecPlain(
                  gold: true,
                  suffix: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: 'اختيار من جهات الاتصال',
                      icon: const Icon(Icons.contacts_outlined,
                          color: Color(0xFF9A7818)),
                      onPressed: _pickContact,
                    ),
                    if (!_helper)
                      IconButton(
                        tooltip: 'رقم حسابي',
                        icon: const Icon(Icons.phone_android,
                            color: Color(0xFF9A7818)),
                        onPressed: _fillMyPhone,
                      ),
                  ]),
                ),
              ),
              if (_prefilled)
                const Padding(
                  padding: EdgeInsets.only(top: 4, right: 4),
                  child: Text('✓ محفوظ من آخر مرة، يمكنك تعديله',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF059669))),
                ),
            ],
            const SizedBox(height: 12),
            _label(_general ? 'البيان' : 'البيان (اختياري)'),
            TextField(
              controller: _statement,
              maxLines: 2,
              minLines: 1,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              decoration: brandDecPlain(
                hint: _general
                    ? 'اكتب وصف المصروف العام...'
                    : (_deposit ? 'الافتراضي: إيداع' : 'الافتراضي: نقداً'),
                gold: _general,
              ),
            ),
            if (_chips.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [for (final c in _chips) _chip(c)],
              ),
            ],
            _approverSection(),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!,
                  style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 13)),
            ],
            const SizedBox(height: 14),
            FilledButton(
              style: brandButton(),
              onPressed: _saving ? null : _submit,
              child: _saving
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: brandGold))
                  : Text(_helper ? 'متابعة والتحقق من الزميل' : 'إرسال الطلب'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ColleaguePasswordDialog extends StatefulWidget {
  final String name;
  const _ColleaguePasswordDialog({required this.name});

  @override
  State<_ColleaguePasswordDialog> createState() =>
      _ColleaguePasswordDialogState();
}

class _ColleaguePasswordDialogState extends State<_ColleaguePasswordDialog> {
  final _c = TextEditingController();
  bool _show = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('التحقق من هوية الزميل'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'سلّم الجهاز إلى ${widget.name} ليُدخل كلمة مروره بنفسه. '
            'لا تَطّلع عليها.',
            style: const TextStyle(height: 1.6, fontSize: 13),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
            ],
            autofocus: true,
            obscureText: !_show,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: 'كلمة مرور ${widget.name}',
              isDense: true,
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(_show ? Icons.visibility_off : Icons.visibility,
                    size: 20),
                onPressed: () => setState(() => _show = !_show),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('تراجع')),
        FilledButton(
          onPressed: () {
            final t = _c.text.trim();
            if (t.isEmpty) return;
            Navigator.pop(context, t);
          },
          child: const Text('تحقق'),
        ),
      ],
    );
  }
}
