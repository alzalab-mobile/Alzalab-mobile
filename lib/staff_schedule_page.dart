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
<<<<<<< HEAD
    var n = (r as num?)?.toInt() ?? 0;
    try {
      final p = await supabase.rpc('staff_salary_proof_run');
      n += (p as num?)?.toInt() ?? 0;
    } catch (_) {}
    return n;
=======
    return (r as num?)?.toInt() ?? 0;
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
  } catch (_) {
    _lastSchedRun = null;
    return 0;
  }
}

<<<<<<< HEAD
String _latin(String x) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < ar.length; i++) {
    x = x.replaceAll(ar[i], '$i');
  }
  return x;
}

=======
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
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
<<<<<<< HEAD
          title: const Text('الرواتب والسلف',
=======
          title: const Text('جدولة الرواتب والسلف',
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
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
<<<<<<< HEAD
  String _q = '';
=======
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f

  bool get _canManage => can('salaries_manage');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
<<<<<<< HEAD
      final plans = _rows(await supabase.rpc('staff_plan_list'));
      final now = DateTime.now();
      final sal = _rows(await supabase.rpc('salary_list', params: {
        'p_month': '${now.year}-${now.month.toString().padLeft(2, '0')}-01',
      }));
      final byId = {for (final p in plans) '${p['p_id']}': p};
      final merged = <Map<String, dynamic>>[];
      for (final x in sal) {
        final id = '${x['s_id']}';
        final p = Map<String, dynamic>.from(byId.remove(id) ?? {});
        p['p_id'] = x['s_id'];
        p['p_name'] = x['s_name'];
        p['p_role'] = x['s_role'];
        p['p_salary'] = x['s_salary'];
        p['s_set'] = x['s_set'];
        p['s_debit'] = x['s_debit'];
        p['s_carry'] = x['s_carry'];
        p['s_avail'] = x['s_avail'];
        merged.add(p);
      }
      merged.addAll(byId.values);
      _plans = merged;
=======
      _plans = _rows(await supabase.rpc('staff_plan_list'));
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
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
<<<<<<< HEAD
    final remaining = toNum(p['p_remaining'] ?? 0);
    final c = TextEditingController(text: '$amt');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('إنزال قسط الآن • ${p['p_name']}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
                'القسط المقترح ${formatAmount(amt)} ر.ي. يمكنك تعديل المبلغ، '
                'وسيُعاد توزيع المتبقي من الراتب (${formatAmount(remaining)} ر.ي) '
                'بالتساوي على الأقساط التالية.',
                style: const TextStyle(fontSize: 12.5, height: 1.5)),
            const SizedBox(height: 10),
            TextField(
              controller: c,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'مبلغ القسط (ر.ي)', border: OutlineInputBorder()),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: brandDark, foregroundColor: brandGold),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('إنزال الآن')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final v = num.tryParse(_latin(c.text).replaceAll(',', '').trim());
    if (v == null || v <= 0) {
      if (mounted) toastOf(context, 'اكتب مبلغاً صحيحاً', error: true);
      return;
    }
    if (v > remaining) {
      if (mounted) {
        toastOf(context,
            'المبلغ أكبر من المتبقي من الراتب (${formatAmount(remaining)} ر.ي)',
            error: true);
      }
      return;
    }
    final id = '${p['p_id']}';
    setState(() => _busy.add(id));
    try {
      await supabase.rpc('staff_advance_post_next',
          params: {'p_emp': id, 'p_amount': v == amt ? null : v});
=======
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
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
      if (mounted) toastOf(context, 'تم إنزال القسط');
      appRefresh.value++;
      await _load();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
    if (mounted) setState(() => _busy.remove(id));
  }

<<<<<<< HEAD
  Future<void> _emergency(Map<String, dynamic> p) async {
    final remaining = toNum(p['p_remaining'] ?? 0);
    if (remaining <= 0) {
      toastOf(context,
          'لا يوجد متبقٍ من راتب هذا الشهر: كامل الراتب نُزِّل كأقساط أو سلف. تراجع عن آخر عملية أولاً إن أردت تغييرها.',
          error: true);
      return;
    }
    final amtC = TextEditingController();
    final noteC = TextEditingController();
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('سلفة طارئة • ${p['p_name']}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(
                  'المتاح للسلفة هذا الشهر: ${formatAmount(remaining)} ر.ي\n'
                  'يُخصم المبلغ من المتبقي، ويُقسَّم الباقي بالتساوي على الأقساط غير المنزَّلة.',
                  style: const TextStyle(fontSize: 12.5)),
              const SizedBox(height: 10),
              TextField(
                controller: amtC,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'المبلغ (ر.ي)', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: noteC,
                decoration: const InputDecoration(
                    labelText: 'ملاحظة (اختياري)',
                    border: OutlineInputBorder()),
              ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: brandDark, foregroundColor: brandGold),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('إنزال')),
          ],
        ),
      ),
    );
    if (res != true) return;
    final amt = num.tryParse(amtC.text.replaceAll(',', '').trim());
    if (amt == null || amt <= 0) {
      if (mounted) toastOf(context, 'اكتب مبلغاً صحيحاً', error: true);
      return;
    }
    if (amt > remaining) {
      if (mounted) {
        toastOf(context,
            'المبلغ أكبر من المتاح (${formatAmount(remaining)} ر.ي)',
            error: true);
      }
      return;
    }
    final id = '${p['p_id']}';
    setState(() => _busy.add(id));
    try {
      await supabase.rpc('staff_advance_emergency', params: {
        'p_emp': id,
        'p_amount': amt,
        'p_note': noteC.text.trim(),
      });
      if (mounted) toastOf(context, 'تم إنزال السلفة الطارئة');
      appRefresh.value++;
      await _load();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
    if (mounted) setState(() => _busy.remove(id));
  }

  Future<void> _undo(Map<String, dynamic> p) async {
    final ok = await confirmDialog(
      context,
      title: 'التراجع عن إنزال قسط • ${p['p_name']}',
      message:
          'سيُلغى آخر قسط أو سلفة طارئة نُزِّلت هذا الشهر. '
          'لن يُنزَّل تلقائياً مرة أخرى، ويمكنك إنزاله يدوياً بزر «إنزال الآن».',
      confirmText: 'تراجع',
      confirmColor: const Color(0xFFDC2626),
    );
    if (!ok) return;
    final id = '${p['p_id']}';
    setState(() => _busy.add(id));
    try {
      await supabase.rpc('staff_advance_undo', params: {'p_emp': id});
      if (mounted) toastOf(context, 'تم التراجع عن القسط');
      appRefresh.value++;
      await _load();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
    if (mounted) setState(() => _busy.remove(id));
  }

  Future<void> _editPlan(Map<String, dynamic> p) async {
    final sal0 = p['p_salary'] == null ? null : toNum(p['p_salary']);
    final salC = TextEditingController(text: sal0 == null ? '' : '$sal0');
=======
  Future<void> _editPlan(Map<String, dynamic> p) async {
    final sal = p['p_salary'] == null ? null : toNum(p['p_salary']);
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
    var n = (p['p_n'] as num?)?.toInt() ?? 1;
    var days = [for (final d in (p['p_days'] as List? ?? [0])) (d as num).toInt()];
    if (days.length != n) days = _defaultDays(n);
    final res = await showDialog<List<int>>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(builder: (ctx, setS) {
<<<<<<< HEAD
          final sal = num.tryParse(salC.text.replaceAll(',', '').trim());
          num base = sal == null ? 0 : (sal / n).floorToDouble();
          return AlertDialog(
            title: Text('الراتب والخطة • ${p['p_name']}',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                  controller: salC,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setS(() {}),
                  decoration: const InputDecoration(
                      labelText: 'الراتب الشهري (ر.ي) — يسري من الشهر الحالي',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
=======
          num base = sal == null ? 0 : (sal / n).floorToDouble();
          return AlertDialog(
            title: Text('خطة ${p['p_name']}',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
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
<<<<<<< HEAD
                if (sal != null && sal > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                        'كل قسط ${formatAmount(base)} ر.ي'
=======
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
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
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
<<<<<<< HEAD
    final newSal = num.tryParse(salC.text.replaceAll(',', '').trim());
    if (salC.text.trim().isNotEmpty && (newSal == null || newSal < 0)) {
      if (mounted) toastOf(context, 'مبلغ الراتب غير صالح', error: true);
      return;
    }
    try {
      if (newSal != null && newSal != sal0) {
        final now = DateTime.now();
        await supabase.rpc('salary_set', params: {
          'p_emp': p['p_id'],
          'p_month':
              '${now.year}-${now.month.toString().padLeft(2, '0')}-01',
          'p_amount': newSal,
        });
      }
=======
    try {
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
      await supabase.rpc('staff_plan_set', params: {
        'p_emp': p['p_id'],
        'p_n': res.first,
        'p_days': res.sublist(1),
      });
<<<<<<< HEAD
      if (mounted) toastOf(context, 'تم الحفظ');
      appRefresh.value++;
=======
      if (mounted) toastOf(context, 'تم حفظ الخطة');
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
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
<<<<<<< HEAD
      const SizedBox(height: 8),
      _summaryStrip(),
      const SizedBox(height: 8),
      TextField(
        onChanged: (v) => setState(() => _q = v.trim()),
        decoration: InputDecoration(
          hintText: 'بحث بالاسم',
          prefixIcon: const Icon(Icons.search),
          isDense: true,
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none),
        ),
      ),
      const SizedBox(height: 8),
      if (_plans.isEmpty) emptyNote('لا يوجد موظفون'),
      for (final p in _plans)
        if (_q.isEmpty || '${p['p_name']}'.contains(_q)) _planCard(p),
    ]);
  }

  Widget _summaryStrip() {
    num total = 0, posted = 0;
    for (final p in _plans) {
      final sal = p['p_salary'] == null ? 0 : toNum(p['p_salary']);
      total += sal;
      posted += toNum(p['p_posted_amt'] ?? 0) + toNum(p['p_emerg_amt'] ?? 0);
    }
    Widget cell(String t, String v, Color c) => Expanded(
          child: Column(children: [
            Text(t,
                style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
            const SizedBox(height: 2),
            Text(v,
                style: TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w900, color: c)),
          ]),
        );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        cell('إجمالي الرواتب', formatAmount(total), brandDark),
        cell('المنزَّل هذا الشهر', formatAmount(posted),
            const Color(0xFF166534)),
        cell('المتبقي', formatAmount(total - posted), const Color(0xFFB45309)),
      ]),
    );
  }

=======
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

>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
  Widget _planCard(Map<String, dynamic> p) {
    final sal = p['p_salary'] == null ? null : toNum(p['p_salary']);
    final n = (p['p_n'] as num?)?.toInt() ?? 1;
    final days = [for (final d in (p['p_days'] as List? ?? [0])) (d as num).toInt()];
    final posted = (p['p_posted'] as num?)?.toInt() ?? 0;
<<<<<<< HEAD
    final emergN = (p['p_emerg_n'] as num?)?.toInt() ?? 0;
    final emergAmt = toNum(p['p_emerg_amt'] ?? 0);
    final remaining = toNum(p['p_remaining'] ?? 0);
=======
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
    final nextDate = p['p_next_date'] == null
        ? null
        : DateTime.tryParse('${p['p_next_date']}');
    final id = '${p['p_id']}';
    final busy = _busy.contains(id);
<<<<<<< HEAD
    final avail = toNum(p['s_avail'] ?? 0);
    final debit = toNum(p['s_debit'] ?? 0);
    final carry = toNum(p['s_carry'] ?? 0);
    final inherited = sal != null && p['s_set'] == false;
    final progress = n == 0 ? 0.0 : (posted / n).clamp(0, 1).toDouble();
    Widget stat(String t, String v, {Color? c}) => Expanded(
          child: Column(children: [
            Text(t,
                style: const TextStyle(fontSize: 10.5, color: Color(0xFF8A93A0))),
            const SizedBox(height: 2),
            Text(v,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: c ?? brandDark)),
          ]),
        );
=======
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
<<<<<<< HEAD
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${p['p_name']}',
                    style: const TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w900)),
                Text(roleNames[p['p_role']] ?? '${p['p_role']}',
                    style: const TextStyle(
                        fontSize: 11.5, color: Color(0xFF8A93A0))),
              ]),
            ),
            if (sal != null)
              Text('${formatAmount(sal)} ر.ي',
                  style: const TextStyle(
                      fontSize: 14.5, fontWeight: FontWeight.w900)),
            if (_canManage)
              IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _editPlan(p),
                  icon: const Icon(Icons.edit_outlined, size: 20)),
          ]),
          if (sal == null)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('لا يوجد راتب محدد (لن تُنزَّل أقساط) — اضغط ✎ لتحديده',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFFB91C1C))),
            )
          else ...[
            if (inherited)
              const Text('(راتب الشهر السابق)',
                  style: TextStyle(fontSize: 11, color: Color(0xFF8A93A0))),
            const SizedBox(height: 6),
            Text(
                '$n ${n == 1 ? 'قسط' : 'أقساط'}: ${days.map(_dayLabel).join('، ')}',
                style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 6,
                  backgroundColor: const Color(0xFFE5E7EB),
                  color: const Color(0xFF16A34A)),
            ),
            const SizedBox(height: 8),
            IntrinsicHeight(
              child: Row(children: [
                stat('نُزِّل', '$posted من $n'),
                stat('المتبقي من الراتب', formatAmount(remaining),
                    c: const Color(0xFFB45309)),
                stat(
                    'القادم',
                    nextDate == null
                        ? '—'
                        : '${formatAmount(toNum(p['p_next_amt']))}\n${formatDateOnly(nextDate)}'),
              ]),
            ),
            if (emergN > 0) ...[
              const SizedBox(height: 6),
              Text('سلف طارئة هذا الشهر: ${formatAmount(emergAmt)} ر.ي ($emergN)',
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFB45309))),
            ],
          ],
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
=======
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
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
            if (_canManage)
              OutlinedButton.icon(
                onPressed: () => _editPlan(p),
                icon: const Icon(Icons.tune, size: 18),
<<<<<<< HEAD
                label: const Text('الراتب والخطة'),
              ),
            if (sal != null && !busy)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFB45309)),
                onPressed: () => _emergency(p),
                icon: const Icon(Icons.flash_on, size: 18),
                label: const Text('سلفة طارئة'),
              ),
            if ((posted > 0 || emergN > 0) && !busy)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFDC2626)),
                onPressed: () => _undo(p),
                icon: const Icon(Icons.undo, size: 18),
                label: const Text('تراجع'),
              ),
=======
                label: const Text('الخطة'),
              ),
            const SizedBox(width: 8),
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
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
<<<<<<< HEAD
          if (sal != null)
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 4),
                dense: true,
                title: const Text('تفاصيل الرصيد',
                    style: TextStyle(fontSize: 12, color: Color(0xFF6B7280))),
                children: [
                  Row(children: [
                    stat('متاح من الراتب', formatAmount(avail),
                        c: avail <= 0
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF16A34A)),
                    stat('سحب/خصم', formatAmount(debit)),
                    stat('مرحَّل', formatAmount(carry)),
                  ]),
                ],
              ),
            ),
=======
>>>>>>> ff66b8e993d7499b659e38f39c86748f7124419f
        ]),
      ),
    );
  }
}
