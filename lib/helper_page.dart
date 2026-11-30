import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_state.dart';
import 'brand.dart';
import 'main.dart' show supabase;
import 'requests_page.dart' show NewRequestSheet;
import 'utils.dart';

/// مساعدة زميل: تقديم طلب (نقد أو إيداع) نيابةً عن زميل لا يتوفر لديه الإنترنت.
class HelperPage extends StatefulWidget {
  const HelperPage({super.key});

  @override
  State<HelperPage> createState() => _HelperPageState();
}

class _HelperPageState extends State<HelperPage> {
  late Future<List<Map<String, dynamic>>> _people = _loadPeople();
  String? _colleagueId;
  String _colleagueName = '';

  // الطلب الذي قدّمته الآن وأنتظر نتيجته
  String? _watchId;
  Map<String, dynamic>? _watched;
  bool _exited = false;

  @override
  void initState() {
    super.initState();
    appRefresh.addListener(_refreshWatched);
  }

  @override
  void dispose() {
    appRefresh.removeListener(_refreshWatched);
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _loadPeople() async {
    final r = await supabase.rpc('list_colleagues');
    return List<Map<String, dynamic>>.from(
        (r as List).map((e) => Map<String, dynamic>.from(e as Map)));
  }

  Future<void> _refreshWatched() async {
    final id = _watchId;
    if (id == null || !mounted) return;
    try {
      final row = await supabase
          .from('expense_requests')
          .select()
          .eq('id', id)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _watched = row == null ? null : Map<String, dynamic>.from(row);
      });
      // بعد التأكيد تخرج الشاشة؛ وللعودة تُكرَّر الخطوات
      if (row != null && row['status'] == 'confirmed' && !_exited) {
        _exited = true;
        final messenger = ScaffoldMessenger.of(context);
        Navigator.of(context).pop();
        messenger.showSnackBar(const SnackBar(
            content: Text('تم تأكيد الاستلام وتسجيل العملية في حساب الزميل')));
      }
    } catch (_) {}
  }

  Future<void> _newRequest(String kind) async {
    final id = _colleagueId;
    if (id == null) return;
    final res = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: NewRequestSheet(
            kind: kind, colleagueId: id, colleagueName: _colleagueName),
      ),
    );
    if (res is String && mounted) {
      setState(() {
        _watchId = res;
        _watched = null;
      });
      notifyChanged();
      _refreshWatched();
    }
  }

  void _endWatch() {
    setState(() {
      _watchId = null;
      _watched = null;
    });
  }

  String _statusText(Map<String, dynamic> r) {
    switch (r['status']) {
      case 'pending':
        return 'بانتظار موافقة الإدارة';
      case 'approved':
        return r['kind'] == 'deposit'
            ? 'معتمد، بانتظار تنفيذ الإيداع'
            : 'معتمد، بانتظار الصرف من أمين الصندوق';
      case 'awaiting_user':
        return 'عدّلت الإدارة المبلغ، وسيرد عليه $_colleagueName من حسابه الرسمي';
      case 'disbursed':
        return 'تم الصرف. أجب على نافذة التأكيد خلال 30 ثانية، وإلا يؤكد '
            '$_colleagueName من حسابه الرسمي';
      case 'disputed':
        return 'سُجّل أنه لم يُستلم. الإدارة تتابع الأمر';
      case 'rejected':
        final why = '${r['reject_reason'] ?? ''}'.trim();
        return why.isEmpty ? 'تم رفض الطلب' : 'تم رفض الطلب. السبب: $why';
      case 'cancelled':
        return 'أُلغي الطلب';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final w = _watched;
    final ended = w != null &&
        const ['rejected', 'cancelled', 'disputed', 'awaiting_user']
            .contains(w['status']);
    return Scaffold(
      appBar: AppBar(title: const Text('مساعدة زميل')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: brandGoldLight,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0x73D4AF37)),
            ),
            child: const Text(
              'قدّم طلب نقد أو إيداع نيابةً عن زميل لا يتوفر لديه الإنترنت. '
              'يدخل الزميل كلمة مروره بنفسه للتحقق، ويُسجَّل الطلب باسمه.',
              style: TextStyle(
                  color: Color(0xFF7A5B0E),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  height: 1.6),
            ),
          ),
          const SizedBox(height: 16),
          if (_watchId == null) ...[
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _people,
              builder: (context, s) {
                if (s.connectionState != ConnectionState.done) {
                  return const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()));
                }
                if (s.hasError) {
                  return Text(
                      s.error is PostgrestException || isOfflineError(s.error)
                          ? arabicError(s.error!)
                          : 'تعذّر تحميل الزملاء',
                      style: const TextStyle(color: Color(0xFFB91C1C)));
                }
                final people = s.data!;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      value: _colleagueId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'اختر الزميل',
                        isDense: true,
                        border: OutlineInputBorder(),
                        filled: true,
                        fillColor: Colors.white,
                      ),
                      items: [
                        for (final p in people)
                          DropdownMenuItem(
                              value: p['id'] as String,
                              child: Text('${p['full_name']}')),
                      ],
                      onChanged: (v) {
                        setState(() {
                          _colleagueId = v;
                          _colleagueName = people
                              .firstWhere((p) => p['id'] == v)['full_name']
                              .toString();
                        });
                      },
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      style: brandButton(),
                      onPressed:
                          _colleagueId == null ? null : () => _newRequest('cash'),
                      icon: const Icon(Icons.account_balance_wallet_outlined),
                      label: const Text('طلب نقد للزميل'),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      style: brandButton(),
                      onPressed: _colleagueId == null
                          ? null
                          : () => _newRequest('deposit'),
                      icon: const Icon(Icons.credit_card),
                      label: const Text('طلب إيداع للزميل'),
                    ),
                  ],
                );
              },
            ),
          ] else
            brandCard(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('طلب $_colleagueName',
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: brandDark)),
                  const SizedBox(height: 8),
                  if (w == null)
                    const Center(child: CircularProgressIndicator())
                  else ...[
                    Text(
                        '${kindLabel(w)} • ${formatAmount(toNum(w['amount']))} ر.ي',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF9A7818))),
                    const SizedBox(height: 8),
                    Text(_statusText(w),
                        style: const TextStyle(height: 1.6, fontSize: 14)),
                    const SizedBox(height: 10),
                    if (!ended)
                      const Row(
                        children: [
                          SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2)),
                          SizedBox(width: 8),
                          Text('الشاشة مفتوحة بانتظار النتيجة...',
                              style: TextStyle(
                                  color: Color(0xFF6B7280), fontSize: 12)),
                        ],
                      ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (ended)
                        Expanded(
                          child: FilledButton(
                            style: brandButton(),
                            onPressed: _endWatch,
                            child: const Text('تم'),
                          ),
                        )
                      else
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('إغلاق الشاشة'),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
