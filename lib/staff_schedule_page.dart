import 'package:flutter/material.dart';

import 'account_tabs.dart' show emptyNote;
import 'app_state.dart';
import 'brand.dart';
import 'main.dart' show supabase, roleNames;
import 'ops_actions.dart' show toastOf;
import 'utils.dart';

DateTime? _lastSchedRun;

/// يُنزِّل الأقساط المستحقة تلقائياً. يُستدعى عند فتح التطبيق (مرة كل 30 دقيقة كحد أقصى).
/// آمن للتكرار: لا يُنزَّل القسط مرتين.
Future<int> runStaffSchedule() async {
  final now = DateTime.now();
  if (_lastSchedRun != null && now.difference(_lastSchedRun!).inMinutes < 30) {
    return 0;
  }
  _lastSchedRun = now;
  try {
    final r = await supabase.rpc('staff_schedule_run');
    return (r as num?)?.toInt() ?? 0;
  } catch (_) {
    _lastSchedRun = null;
    return 0;
  }
}

List<Map<String, dynamic>> _rows(dynamic res) =>
    [for (final r in (res as List)) Map<String, dynamic>.from(r as Map)];

String _dayLabel(int d) => d <= 0 ? 'آخر الشهر' : 'يوم $d';

List<int> _defaultDays(int n) {
  if (n == 1) return [0];
  return [
    for (var i = 0; i < n; i++)
      i == n - 1 ? 0 : ((i + 1) * 30 / n).round().clamp(1, 28)
  ];
}

/// صفحة «جدولة الرواتب والسلف»
class StaffSchedulePage extends StatelessWidget {
  const StaffSchedulePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: brandBg,
        appBar: AppBar(
          backgroundColor: brandDark,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: Colors.white),
          title: const Text('جدولة الرواتب والسلف',
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Colors.white)),
        ),
        body: ListView(
          padding: const EdgeInsets.all(14),
          children: const [StaffScheduleBody()],
        ),
      ),
    );
  }
}

/// محتوى الجدولة (قابل للتضمين داخل تبويب «قيد»)
class StaffScheduleBody extends StatefulWidget {
  const StaffScheduleBody({super.key});
  @override
  State<StaffScheduleBody> createState() => _StaffScheduleBodyState();
}

class _StaffScheduleBodyState extends State<StaffScheduleBody> {
  List<Map<String, dynamic>> _plans = [];
  DateTime? _start;
  bool _loading = true;
  Object? _err;
  final Set<String> _busy = {};

  bool get _canManage => can('salaries_manage');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _plans = _rows(await supabase.rpc('staff_plan_list'));
      final i = _rows(await supabase.rpc('staff_sched_info'));
      _start = i.isEmpty ? null : DateTime.tryParse('${i.first['i_start']}');
      _err = null;
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _setStart(DateTime? d) async {
    try {
      await supabase.rpc('staff_sched_start', params: {
        'p_date': d == null
            ? null
            : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
      });
      if (!mounted) return;
      toastOf(context, d == null ? 'أُوقفت الجدولة التلقائية' : 'فُعِّلت الجدولة');
      if (d != null) _lastSchedRun = null;
      await _load();
      if (d != null) {
        final n = await runStaffSchedule();
        if (n > 0) {
          appRefresh.value++;
          await _load();
        }
      }
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  Future<void> _toggleStart() async {
    if (_start == null) {
      final ok = await confirmDialog(
        context,
        title: 'تفعيل الجدولة التلقائية',
        message:
            'ستُنزَّل أقساط الرواتب تلقائياً في تواريخها ابتداءً من اليوم. '
            'الأقساط التي سبق تاريخها اليوم لن تُنزَّل (يمكن إنزالها يدوياً).',
        confirmText: 'تفعيل',
      );
      if (ok) await _setStart(DateTime.now());
    } else {
      final ok = await confirmDialog(
        context,
        title: 'إيقاف الجدولة',
        message: 'لن تُنزَّل أقساط جديدة تلقائياً حتى تُفعِّلها من جديد.',
        confirmText: 'إيقاف',
        confirmColor: const Color(0xFFDC2626),
      );
      if (ok) await _setStart(null);
    }
  }

  Future<void> _postNow(Map<String, dynamic> p) async {
    final amt = toNum(p['p_next_amt']);
    final ok = await confirmDialog(
      context,
      title: 'إنزال قسط الآن • ${p['p_name']}',
      message:
          'سيُنزَّل القسط القادم (${formatAmount(amt)} ر.ي) في حساب الموظف الآن، '
          'ولن يُنزَّل مرة أخرى في موعده.',
      confirmText: 'إنزال الآن',
    );
    if (!ok) return;
    final id = '${p['p_id']}';
    setState(() => _busy.add(id));
    try {
      await supabase.rpc('staff_advance_post_next', params: {'p_emp': id});
      if (mounted) toastOf(context, 'تم إنزال القسط');
      appRefresh.value++;
      await _load();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
    if (mounted) setState(() => _busy.remove(id));
  }

  Future<void> _editPlan(Map<String, dynamic> p) async {
    final sal = p['p_salary'] == null ? null : toNum(p['p_salary']);
    var n = (p['p_n'] as num?)?.toInt() ?? 1;
    var days = [for (final d in (p['p_days'] as List? ?? [0])) (d as num).toInt()];
    if (days.length != n) days = _defaultDays(n);
    final res = await showDialog<List<int>>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(builder: (ctx, setS) {
          num base = sal == null ? 0 : (sal / n).floorToDouble();
          return AlertDialog(
            title: Text('خطة ${p['p_name']}',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  const Expanded(child: Text('عدد الأقساط في الشهر')),
                  IconButton(
                      onPressed: n > 1
                          ? () => setS(() {
                                n--;
                                days = _defaultDays(n);
                              })
                          : null,
                      icon: const Icon(Icons.remove_circle_outline)),
                  Text('$n',
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w900)),
                  IconButton(
                      onPressed: n < 6
                          ? () => setS(() {
                                n++;
                                days = _defaultDays(n);
                              })
                          : null,
                      icon: const Icon(Icons.add_circle_outline)),
                ]),
                if (sal == null)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: Text('لم يُحدَّد راتب لهذا الموظف بعد (من صفحة الرواتب).',
                        style: TextStyle(fontSize: 12, color: Color(0xFFB91C1C))),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                        'الراتب ${formatAmount(sal)} ر.ي ← كل قسط ${formatAmount(base)} ر.ي'
                        '${n > 1 ? ' (والأخير ${formatAmount(sal - base * (n - 1))})' : ''}',
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF6B7280))),
                  ),
                for (var i = 0; i < n; i++)
                  Row(children: [
                    Expanded(child: Text('القسط ${i + 1}')),
                    DropdownButton<int>(
                      value: days[i],
                      items: [
                        for (var d = 0; d <= 28; d++)
                          DropdownMenuItem(value: d, child: Text(_dayLabel(d))),
                      ],
                      onChanged: (v) => setS(() => days[i] = v ?? days[i]),
                    ),
                  ]),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إلغاء')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, [n, ...days]),
                  child: const Text('حفظ')),
            ],
          );
        }),
      ),
    );
    if (res == null) return;
    try {
      await supabase.rpc('staff_plan_set', params: {
        'p_emp': p['p_id'],
        'p_n': res.first,
        'p_days': res.sublist(1),
      });
      if (mounted) toastOf(context, 'تم حفظ الخطة');
      await _load();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
          padding: EdgeInsets.all(30),
          child: Center(child: CircularProgressIndicator()));
    }
    if (_err != null) {
      return Padding(
          padding: const EdgeInsets.all(20),
          child: Text(arabicError(_err!),
              style: const TextStyle(color: Color(0xFFB91C1C))));
    }
    final on = _start != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: on ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
          Icon(on ? Icons.event_available : Icons.event_busy,
              color: on ? const Color(0xFF166534) : const Color(0xFF92400E)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
                on
                    ? 'الجدولة التلقائية مفعّلة منذ ${formatDateOnly(_start!)}. '
                        'تُنزَّل الأقساط في تواريخها عند فتح التطبيق.'
                    : 'الجدولة التلقائية غير مفعّلة. لن يُنزَّل شيء تلقائياً.',
                style: const TextStyle(fontSize: 12.5, height: 1.5)),
          ),
          if (_canManage)
            TextButton(
                onPressed: _toggleStart, child: Text(on ? 'إيقاف' : 'تفعيل')),
        ]),
      ),
      const Padding(
        padding: EdgeInsets.fromLTRB(2, 8, 2, 8),
        child: Text(
            'الموظف بدون خطة يُنزَّل راتبه كاملاً آخر يوم من الشهر. '
            'ولتقسيمه إلى سلف حدّد عدد الأقساط ومواعيدها. الراتب الشهري من صفحة «الرواتب».',
            style: TextStyle(fontSize: 12, color: Color(0xFF6B7280), height: 1.5)),
      ),
      if (_plans.isEmpty) emptyNote('لا يوجد موظفون'),
      for (final p in _plans) _planCard(p),
    ]);
  }

  Widget _planCard(Map<String, dynamic> p) {
    final sal = p['p_salary'] == null ? null : toNum(p['p_salary']);
    final n = (p['p_n'] as num?)?.toInt() ?? 1;
    final days = [for (final d in (p['p_days'] as List? ?? [0])) (d as num).toInt()];
    final posted = (p['p_posted'] as num?)?.toInt() ?? 0;
    final nextDate = p['p_next_date'] == null
        ? null
        : DateTime.tryParse('${p['p_next_date']}');
    final id = '${p['p_id']}';
    final busy = _busy.contains(id);
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text('${p['p_name']}',
                  style: const TextStyle(
                      fontSize: 14.5, fontWeight: FontWeight.w900)),
            ),
            Text(roleNames[p['p_role']] ?? '${p['p_role']}',
                style: const TextStyle(fontSize: 11.5, color: Color(0xFF8A93A0))),
          ]),
          const SizedBox(height: 6),
          if (sal == null)
            const Text('لا يوجد راتب محدد (لن تُنزَّل أقساط)',
                style: TextStyle(fontSize: 12.5, color: Color(0xFFB91C1C)))
          else ...[
            Text(
                'الراتب ${formatAmount(sal)} ر.ي • $n ${n == 1 ? 'قسط' : 'أقساط'}: '
                '${days.map(_dayLabel).join('، ')}',
                style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 4),
            Text(
                'هذا الشهر: نُزِّل $posted من $n'
                '${nextDate == null ? '' : ' • القادم ${formatDateOnly(nextDate)} (${formatAmount(toNum(p['p_next_amt']))} ر.ي)'}',
                style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280))),
          ],
          const SizedBox(height: 8),
          Row(children: [
            if (_canManage)
              OutlinedButton.icon(
                onPressed: () => _editPlan(p),
                icon: const Icon(Icons.tune, size: 18),
                label: const Text('الخطة'),
              ),
            const SizedBox(width: 8),
            if (sal != null && nextDate != null)
              busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: brandDark, foregroundColor: brandGold),
                      onPressed: () => _postNow(p),
                      icon: const Icon(Icons.bolt, size: 18),
                      label: const Text('إنزال الآن'),
                    ),
          ]),
        ]),
      ),
    );
  }
}
