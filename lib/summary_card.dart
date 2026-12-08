import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'app_state.dart';
import 'brand.dart';
import 'logo_data.dart';
import 'main.dart' show supabase;
import 'staff_schedule_page.dart' show runStaffSchedule;
import 'utils.dart';

/// بطاقة الملخص السريع في الصفحة الرئيسية (الأرقام مخفية افتراضياً)
class SummaryCard extends StatefulWidget {
  final String role;
  final String name;
  final String roleLabel;
  const SummaryCard(
      {super.key, required this.role, this.name = '', this.roleLabel = ''});

  @override
  State<SummaryCard> createState() => _SummaryCardState();
}

class _Sum {
  final num? available;
  final num month;
  final num? boxToday;
  final num bonus;
  final num penalty;
  final num installment;
  final num? salary;
  final num? salaryAvail;
  _Sum(this.available, this.month, this.boxToday,
      {this.bonus = 0,
      this.penalty = 0,
      this.installment = 0,
      this.salary,
      this.salaryAvail});
}

class _SummaryCardState extends State<SummaryCard>
    with WidgetsBindingObserver {
  Timer? _timer;
  late Future<_Sum> _future = _fetch();
  bool _show = false;

  bool get _box => isAdminRole(widget.role) || widget.role == 'cashier';

  @override
  void initState() {
    super.initState();
    appRefresh.addListener(_reload);
<<<<<<< HEAD
    WidgetsBinding.instance.addObserver(this);
    // تحديث دوري صامت: لتظهر عمليات الآخرين على حسابك دون إعادة فتح التطبيق
    _timer = Timer.periodic(const Duration(seconds: 40), (_) => _silent());
=======
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
    runStaffSchedule().then((n) {
      if (n > 0) appRefresh.value++;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    appRefresh.removeListener(_reload);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _silent();
  }

  bool _fetching = false;

  /// تحديث بدون وميض: يُبقي الأرقام القديمة حتى تصل الجديدة
  Future<void> _silent() async {
    if (!mounted || _fetching) return;
    _fetching = true;
    try {
      final f = _fetch();
      await f;
      if (mounted) setState(() => _future = f);
    } catch (_) {
    } finally {
      _fetching = false;
    }
  }

  void _reload() => _silent();

  Future<_Sum> _fetch() async {
    final me = supabase.auth.currentUser!.id;
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1).toUtc().toIso8601String();
    final dayStart = DateTime(now.year, now.month, now.day).toUtc().toIso8601String();

    num? available;
    try {
      final r = await supabase.rpc('my_allowance');
      if (r is List && r.isNotEmpty) {
        final a = (r.first as Map)['available'];
        if (a != null) available = toNum(a);
      }
    } catch (_) {}

    num month = 0;
    final led = await supabase
        .from('ledger_entries')
        .select('amount')
        .eq('employee_id', me)
        .gte('created_at', monthStart);
    for (final r in led) {
      month += toNum(r['amount']);
    }

    num? boxToday;
    if (_box) {
      num t = 0;
      final reqs = await supabase
          .from('expense_requests')
          .select('amount')
          .eq('kind', 'cash') // الإيداعات لا تدخل في حساب الصندوق النقدي
          .inFilter('status', ['disbursed', 'confirmed'])
          .gte('disbursed_at', dayStart);
      for (final r in reqs) {
        t += toNum(r['amount']);
      }
      final gen = await supabase
          .from('general_ledger')
          .select('amount')
          .gte('created_at', dayStart);
      for (final r in gen) {
        t += toNum(r['amount']);
      }
      try {
        final per = await supabase
            .rpc('periodic_user_cash', params: {'p_from': dayStart});
        for (final r in (per as List)) {
          t += toNum((r as Map)['c_amount']);
        }
      } catch (_) {}
      boxToday = t;
    }
    num bonus = 0, penalty = 0, installment = 0;
    try {
      final e = await supabase.rpc('staff_entries_month_me');
      if (e is List && e.isNotEmpty) {
        final m = e.first as Map;
        bonus = toNum(m['s_bonus']);
        penalty = toNum(m['s_penalty']);
        installment = toNum(m['s_installment']);
      }
    } catch (_) {}
    num? salary, salaryAvail;
    try {
      final r = await supabase.rpc('salary_overview');
      if (r is List && r.isNotEmpty) {
        final m = r.first as Map;
        if (m['o_salary'] != null) {
          salary = toNum(m['o_salary']);
          salaryAvail = toNum(m['o_avail']);
        }
      }
    } catch (_) {}
    return _Sum(available, month, boxToday,
        bonus: bonus,
        penalty: penalty,
        installment: installment,
        salary: salary,
        salaryAvail: salaryAvail);
  }

  String _v(String text) => _show ? text : '••••••';

  Widget _cell(String label, String value, Color color) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: const TextStyle(fontSize: 11, color: Color(0xFF9CA3AF))),
            const SizedBox(height: 2),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: Text(value,
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: color)),
                ),
                if (_show)
                  const Padding(
                    padding: EdgeInsets.only(right: 4),
                    child: Text('ر.ي',
                        style:
                            TextStyle(fontSize: 11, color: Color(0xFF9CA3AF))),
                  ),
              ],
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Sum>(
      future: _future,
      builder: (context, s) {
        final d = s.data;
        return Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          decoration: BoxDecoration(
            color: brandDark,
            borderRadius: BorderRadius.circular(18),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x33000000), blurRadius: 14, offset: Offset(0, 6)),
            ],
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.black,
                      border: Border.all(color: brandGold, width: 1.5),
                    ),
                    child: ClipOval(
                      child: Image.memory(base64Decode(logoBase64),
                          fit: BoxFit.contain, gaplessPlayback: true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('أهلاً بعودتك،',
                            style: TextStyle(
                                fontSize: 11.5, color: Color(0xFF9CA3AF))),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Flexible(
                              child: Text(widget.name.isEmpty ? 'مرحباً' : widget.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white)),
                            ),
                            if (widget.roleLabel.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0x2ED4AF37),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0x99D4AF37)),
                                ),
                                child: Text(widget.roleLabel,
                                    style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: brandGold)),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: _show ? 'إخفاء الأرقام' : 'إظهار الأرقام',
                    color: brandGold,
                    icon: Icon(_show
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined),
                    onPressed: () => setState(() => _show = !_show),
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Divider(height: 1, color: Color(0xFF2A3136)),
              ),
              const SizedBox(height: 10),
              if (d == null)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: brandGold)),
                )
              else ...[
                Row(
                  children: [
                    _cell(
                        'سحبياتي هذا الشهر',
                        _v(formatAmount(d.month)),
                        brandGold),
                    Container(width: 1, height: 36, color: const Color(0xFF2A3136)),
                    const SizedBox(width: 14),
                    _cell(
                        'رصيدي المتاح من السلفة',
                        d.available == null
                            ? 'بدون سقف'
                            : _v(formatAmount(d.available!)),
                        Colors.white),
                  ],
                ),
                if (d.salary != null) ...[
                  const SizedBox(height: 8),
                  const Divider(height: 1, color: Color(0xFF2A3136)),
                  const SizedBox(height: 8),
                  Row(children: [
                    _cell('الراتب الأساسي', _v(formatAmount(d.salary!)),
                        Colors.white),
                    Container(
                        width: 1, height: 36, color: const Color(0xFF2A3136)),
                    const SizedBox(width: 14),
                    _cell(
                        'المتاح من الراتب',
                        _v(formatAmount(d.salaryAvail ?? 0)),
                        (d.salaryAvail ?? 0) <= 0
                            ? const Color(0xFFFCA5A5)
                            : const Color(0xFF86EFAC)),
                  ]),
                ],
                if (d.bonus > 0 || d.penalty > 0 || d.installment > 0) ...[
                  const SizedBox(height: 8),
                  const Divider(height: 1, color: Color(0xFF2A3136)),
                  const SizedBox(height: 8),
                  Row(children: [
                    if (d.bonus > 0)
                      _cell('إضافي هذا الشهر', _v(formatAmount(d.bonus)),
                          const Color(0xFF86EFAC)),
                    if (d.penalty > 0)
                      _cell('خصم هذا الشهر', _v(formatAmount(d.penalty)),
                          const Color(0xFFFCA5A5)),
                    if (d.installment > 0)
                      _cell('قسط سلفة', _v(formatAmount(d.installment)),
                          const Color(0xFF93C5FD)),
                  ]),
                ],
                if (d.boxToday != null) ...[
                  const SizedBox(height: 8),
                  const Divider(height: 1, color: Color(0xFF2A3136)),
                  const SizedBox(height: 8),
                  Row(children: [
                    _cell('مصروفات الصندوق اليوم', _v(formatAmount(d.boxToday!)),
                        const Color(0xFFFCA5A5)),
                  ]),
                ],
              ],
            ],
          ),
        );
      },
    );
  }
}
