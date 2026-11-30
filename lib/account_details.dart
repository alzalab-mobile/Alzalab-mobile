import 'package:flutter/material.dart';

import 'brand.dart';
import 'main.dart' show supabase;
import 'utils.dart';

/// «عرض تفاصيل الحساب»: يتوسع ليعرض رصيد المستخدم وسحوباته (للمراجِع)
class AccountDetails extends StatefulWidget {
  final String userId;
  final String? excludeRequestId; // الطلب قيد المراجعة لا يُحتسب في الرصيد
  const AccountDetails({super.key, required this.userId, this.excludeRequestId});

  @override
  State<AccountDetails> createState() => _AccountDetailsState();
}

class _AccountDetailsState extends State<AccountDetails> {
  bool _open = false;
  bool _loading = false;
  String? _error;
  Map<String, dynamic>? _data;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await supabase.rpc('user_account_overview', params: {
        'p_uid': widget.userId,
        'p_exclude': widget.excludeRequestId,
      });
      final list = rows as List;
      _data = list.isEmpty ? null : Map<String, dynamic>.from(list.first as Map);
    } catch (e) {
      _error = isOfflineError(e) ? offlineMessage : 'تعذّر تحميل التفاصيل';
    }
    if (mounted) {
      setState(() {
        _loading = false;
      });
    }
  }

  void _toggle() {
    setState(() {
      _open = !_open;
    });
    if (_open && _data == null && !_loading) _load();
  }

  Widget _row(String label, String value, {bool strong = false, Color? color}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
                      color: const Color(0xFF4B5563))),
            ),
            Text(value,
                style: TextStyle(
                    fontSize: strong ? 14 : 13,
                    fontWeight: FontWeight.w800,
                    color: color ?? brandDark)),
          ],
        ),
      );

  String _money(dynamic v) => '${formatAmount(toNum(v))} ر.ي';

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final hasCap = d != null && d['monthly_cap'] != null;
    final avail = hasCap ? toNum(d['available']) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: _toggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text('عرض تفاصيل الحساب',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: brandGoldDark)),
                ),
                Icon(_open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                    color: brandGoldDark),
              ],
            ),
          ),
        ),
        if (_open)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: brandGoldLight,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0x4DD4AF37)),
            ),
            child: _loading
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(8),
                      child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2)),
                    ),
                  )
                : _error != null
                    ? Text(_error!,
                        style: const TextStyle(color: Color(0xFFB91C1C)))
                    : d == null
                        ? const Text('لا توجد بيانات')
                        : Column(
                            children: [
                              if (hasCap) ...[
                                _row('السقف (الرصيد الدائن)', _money(d['monthly_cap'])),
                              ] else
                                _row('السقف', 'بدون سقف'),
                              const Divider(height: 14),
                              _row('المسحوب منذ بداية الشهر',
                                  _money(d['drawn_month'])),
                              _row('المسحوب منذ بداية الأسبوع',
                                  _money(d['drawn_week'])),
                              _row('المسحوب اليوم', _money(d['drawn_today'])),
                              _row('طلبات قيد الإجراء', _money(d['in_progress'])),
                              if (avail != null) ...[
                                const Divider(height: 14),
                                _row(
                                  'الرصيد المتاح قبل هذا الطلب',
                                  _money(avail),
                                  strong: true,
                                  color: avail < 0
                                      ? const Color(0xFFB91C1C)
                                      : const Color(0xFF166534),
                                ),
                              ],
                            ],
                          ),
          ),
      ],
    );
  }
}
