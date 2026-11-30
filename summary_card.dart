import 'package:flutter/material.dart';

import 'app_state.dart';
import 'brand.dart';
import 'main.dart' show supabase;
import 'utils.dart';

/// بطاقة الملخص السريع في الصفحة الرئيسية (الأرقام مخفية افتراضياً)
class SummaryCard extends StatefulWidget {
  final String role;
  const SummaryCard({super.key, required this.role});

  @override
  State<SummaryCard> createState() => _SummaryCardState();
}

class _Sum {
  final num? available;
  final num month;
  final num? boxToday;
  _Sum(this.available, this.month, this.boxToday);
}

class _SummaryCardState extends State<SummaryCard> {
  late Future<_Sum> _future = _fetch();
  bool _show = false;

  bool get _box => isAdminRole(widget.role) || widget.role == 'cashier';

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

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _fetch();
    });
  }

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
          .inFilter('kind', ['cash', 'deposit'])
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
      boxToday = t;
    }
    return _Sum(available, month, boxToday);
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
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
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
                    width: 6,
                    height: 16,
                    decoration: BoxDecoration(
                        color: brandGold,
                        borderRadius: BorderRadius.circular(3)),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('ملخص سريع',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFD1D5DB))),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: _show ? 'إخفاء الأرقام' : 'إظهار الأرقام',
                    color: const Color(0xFF9CA3AF),
                    icon: Icon(_show
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined),
                    onPressed: () => setState(() => _show = !_show),
                  ),
                ],
              ),
              const SizedBox(height: 2),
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
                        'رصيدي المتاح',
                        d.available == null
                            ? 'بدون سقف'
                            : _v(formatAmount(d.available!)),
                        Colors.white),
                  ],
                ),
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
