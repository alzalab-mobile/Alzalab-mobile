import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'account_tabs.dart' show darkCard, emptyNote, loadingList;
import 'app_state.dart';
import 'brand.dart';
import 'brand_tabs.dart';
import 'main.dart' show supabase, roleNames;
import 'notify_service.dart';
import 'ops_actions.dart' show toastOf;
import 'utils.dart';

String _sqlDate(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

DateTime _todayLocal() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

bool _isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _friendlyDay(DateTime d) {
  final today = _todayLocal();
  if (_isSameDay(d, today)) return 'اليوم (${formatDateOnly(d)})';
  final yest = today.subtract(const Duration(days: 1));
  if (_isSameDay(d, yest)) return 'أمس (${formatDateOnly(d)})';
  return formatDateOnly(d);
}

Future<DateTime?> _pickDateTime(BuildContext context, DateTime initial) async {
  final now = DateTime.now();
  final d = await pickDayQuick(
    context: context,
    initialDate: initial,
    firstDate: DateTime(now.year - 1),
    lastDate: DateTime(now.year + 5),
  );
  if (d == null || !context.mounted) return null;
  final t = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial),
  );
  if (t == null) return DateTime(d.year, d.month, d.day, initial.hour, initial.minute);
  return DateTime(d.year, d.month, d.day, t.hour, t.minute);
}

/// أيقونة تنبيهات المهام في الشريط العلوي (تعرض عداد المهام المحدّد لها تنبيه وحان وقتها فقط)
class TasksAlertButton extends StatelessWidget {
  final String role;
  const TasksAlertButton({super.key, required this.role});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TaskCounts>(
      valueListenable: taskCounts,
      builder: (context, c, _) {
        return IconButton(
          tooltip: 'تنبيهات المهام',
          style: IconButton.styleFrom(
            backgroundColor: brandBg,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: Badge(
            isLabelVisible: c.dueReminders > 0,
            backgroundColor: const Color(0xFFDC2626),
            textColor: Colors.white,
            label: Text(c.dueReminders > 99 ? '99+' : '${c.dueReminders}'),
            child: const Icon(Icons.alarm_outlined, color: brandDark),
          ),
          onPressed: () {
            showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (_) => Directionality(
                textDirection: TextDirection.rtl,
                child: _TasksQuickAlertsSheet(role: role),
              ),
            ).then((_) => refreshTaskCounts());
          },
        );
      },
    );
  }
}

class _TasksQuickAlertsSheet extends StatefulWidget {
  final String role;
  const _TasksQuickAlertsSheet({required this.role});

  @override
  State<_TasksQuickAlertsSheet> createState() => _TasksQuickAlertsSheetState();
}

class _TasksQuickAlertsSheetState extends State<_TasksQuickAlertsSheet> {
  final Set<String> _busy = {};

  Future<void> _markScheduledDone(Map<String, dynamic> it) async {
    final id = '${it['id']}';
    setState(() => _busy.add(id));
    try {
      await supabase.rpc('tasks_scheduled_set_status', params: {
        'p_id': id,
        'p_status': 'done',
      });
      await NotifyService.instance.dismissEverywhere('task_rem:$id', tab: 'tasks');
      await refreshTaskCounts();
      notifyChanged();
      if (mounted) toastOf(context, 'تم إنجاز المهمة');
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _snoozeScheduled(Map<String, dynamic> it) async {
    final id = '${it['id']}';
    final picked = await _pickSnoozeDateTime(context);
    if (picked == null || !mounted) return;
    setState(() => _busy.add(id));
    try {
      await supabase.rpc('tasks_scheduled_snooze', params: {
        'p_id': id,
        'p_new_due_at': picked.toUtc().toIso8601String(),
        'p_new_remind_at': picked.toUtc().toIso8601String(),
      });
      await NotifyService.instance.dismissEverywhere('task_rem:$id', tab: 'tasks');
      await refreshTaskCounts();
      notifyChanged();
      if (mounted) toastOf(context, 'تم تأجيل المهمة وتحديث التنبيه');
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: ValueListenableBuilder<TaskCounts>(
          valueListenable: taskCounts,
          builder: (context, c, _) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.alarm_on_outlined, color: brandGoldDark),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'تنبيهات المهام المستحقة',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: brandDark),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        Navigator.pop(context);
                        Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => TasksSchedulePage(
                                  role: widget.role,
                                  initialTab: 1,
                                )));
                      },
                      child: const Text('فتح جدولة المهام'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (c.dueItems.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        'لا توجد مهام مستحقة التنبيه حالياً',
                        style: TextStyle(color: Color(0xFF6B7280)),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 380),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: c.dueItems.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, idx) {
                        final it = c.dueItems[idx];
                        final id = '${it['id']}';
                        final isDir = it['kind'] == 'directive';
                        final urgent = it['priority'] == 'urgent';
                        final busy = _busy.contains(id);
                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                                color: urgent
                                    ? const Color(0xFFFCA5A5)
                                    : const Color(0xFFE5E7EB)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    isDir
                                        ? Icons.campaign_outlined
                                        : Icons.notifications_active_outlined,
                                    size: 18,
                                    color: urgent
                                        ? const Color(0xFFB91C1C)
                                        : brandGoldDark,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '${it['title'] ?? ''}',
                                      style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  if (urgent)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFEE2E2),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Text('عاجل',
                                          style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFFB91C1C))),
                                    ),
                                ],
                              ),
                              if ('${it['note'] ?? ''}'.trim().isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '${it['note']}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 12, color: Color(0xFF6B7280)),
                                ),
                              ],
                              const SizedBox(height: 4),
                              Text(
                                'التنبيه: ${formatDateTime('${it['remind_at'] ?? ''}')}',
                                style: const TextStyle(
                                    fontSize: 11.5, color: Color(0xFF9A7818)),
                              ),
                              const SizedBox(height: 8),
                              if (isDir)
                                Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: FilledButton.tonal(
                                    onPressed: () {
                                      Navigator.pop(context);
                                      Navigator.of(context)
                                          .push(MaterialPageRoute(
                                        builder: (_) => TasksSchedulePage(
                                          role: widget.role,
                                          initialTab: 2,
                                        ),
                                      ));
                                    },
                                    child: const Text('عرض التوجيه والرد'),
                                  ),
                                )
                              else
                                Row(
                                  children: [
                                    Expanded(
                                      child: FilledButton.icon(
                                        style: FilledButton.styleFrom(
                                          backgroundColor:
                                              const Color(0xFF15803D),
                                          foregroundColor: Colors.white,
                                        ),
                                        onPressed: busy
                                            ? null
                                            : () => _markScheduledDone(it),
                                        icon: const Icon(Icons.check, size: 17),
                                        label: const Text('تم'),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: busy
                                            ? null
                                            : () => _snoozeScheduled(it),
                                        icon: const Icon(Icons.schedule,
                                            size: 17),
                                        label: const Text('تأجيل'),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

Future<DateTime?> _pickSnoozeDateTime(BuildContext context) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('تأجيل المهمة إلى:',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            ),
            ListTile(
              leading: const Icon(Icons.timelapse, color: brandGoldDark),
              title: const Text('بعد ساعة واحدة'),
              onTap: () => Navigator.pop(ctx, '1h'),
            ),
            ListTile(
              leading: const Icon(Icons.access_time, color: brandGoldDark),
              title: const Text('بعد 3 ساعات'),
              onTap: () => Navigator.pop(ctx, '3h'),
            ),
            ListTile(
              leading: const Icon(Icons.wb_sunny_outlined, color: brandGoldDark),
              title: const Text('غداً الساعة 9:00 صباحاً'),
              onTap: () => Navigator.pop(ctx, 'tomorrow'),
            ),
            ListTile(
              leading: const Icon(Icons.date_range_outlined, color: brandGoldDark),
              title: const Text('الأسبوع القادم (نفس الوقت)'),
              onTap: () => Navigator.pop(ctx, 'week'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_calendar_outlined, color: brandDark),
              title: const Text('تحديد تاريخ ووقت مخصص'),
              onTap: () => Navigator.pop(ctx, 'custom'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
  if (choice == null || !context.mounted) return null;
  final now = DateTime.now();
  switch (choice) {
    case '1h':
      return now.add(const Duration(hours: 1));
    case '3h':
      return now.add(const Duration(hours: 3));
    case 'tomorrow':
      final t = now.add(const Duration(days: 1));
      return DateTime(t.year, t.month, t.day, 9, 0);
    case 'week':
      return now.add(const Duration(days: 7));
    case 'custom':
      return _pickDateTime(context, now.add(const Duration(hours: 2)));
    default:
      return null;
  }
}

/// شاشة «جدولة المهام» الرئيسية بالثلاثة تبويبات
class TasksSchedulePage extends StatefulWidget {
  final String role;
  final int initialTab;
  const TasksSchedulePage({
    super.key,
    required this.role,
    this.initialTab = 0,
  });

  @override
  State<TasksSchedulePage> createState() => _TasksSchedulePageState();
}

class _TasksSchedulePageState extends State<TasksSchedulePage> {
  @override
  void initState() {
    super.initState();
    refreshTaskCounts();
  }

  @override
  Widget build(BuildContext context) {
    final allowed = can('tasks_view');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: brandBg,
        appBar: AppBar(
          backgroundColor: brandDark,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: Colors.white),
          centerTitle: true,
          title: const Text('جدولة المهام',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        ),
        body: !allowed
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'ليست لديك صلاحية الدخول إلى جدولة المهام',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF5B6572)),
                  ),
                ),
              )
            : ValueListenableBuilder<TaskCounts>(
                valueListenable: taskCounts,
                builder: (context, c, _) => BrandSegmentedTabs(
            initialIndex: widget.initialTab,
            labels: const [
              'المهام الدورية',
              'المهام المتغيرة',
              'توجيهات الإدارة',
            ],
            icons: const [
              Icons.repeat_rounded,
              Icons.event_note_outlined,
              Icons.campaign_outlined,
            ],
            badges: [0, c.dueReminders, c.unreadDirectives],
            badgeColors: const [
              brandGoldDark,
              Color(0xFFDC2626),
              Color(0xFF2563EB),
            ],
            views: [
              const _DailyRoutineTab(),
              const _ScheduledTasksTab(),
              _DirectivesTab(role: widget.role),
            ],
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// التبويب 1: المهام الدورية (يومية لكل مستخدم + سجل بالتاريخ)
// ═══════════════════════════════════════════════════════════════════════════

class _DailyRoutineTab extends StatefulWidget {
  const _DailyRoutineTab();

  @override
  State<_DailyRoutineTab> createState() => _DailyRoutineTabState();
}

class _DailyRoutineTabState extends State<_DailyRoutineTab> {
  DateTime _selectedDate = _todayLocal();
  late Future<List<Map<String, dynamic>>> _future = _fetch();
  final Set<String> _busy = {};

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

  Future<List<Map<String, dynamic>>> _fetch() async {
    final res = await supabase.rpc('tasks_daily_for_date', params: {
      'p_date': _sqlDate(_selectedDate),
    });
    return [for (final r in (res as List)) Map<String, dynamic>.from(r as Map)];
  }

  void _setDate(DateTime d) {
    setState(() {
      _selectedDate = DateTime(d.year, d.month, d.day);
      _future = _fetch();
    });
  }

  Future<void> _setStatus(Map<String, dynamic> row, String status,
      {String? note}) async {
    final logId = '${row['log_id']}';
    setState(() => _busy.add(logId));
    try {
      await supabase.rpc('tasks_daily_log_set', params: {
        'p_log_id': logId,
        'p_status': status,
        if (note != null) 'p_note': note,
      });
      _reload();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(logId));
    }
  }

  Future<void> _editNote(Map<String, dynamic> row) async {
    final ctrl = TextEditingController(text: '${row['note'] ?? ''}');
    String status = '${row['status'] ?? 'pending'}';
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text('${row['title'] ?? ''}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'done', label: Text('تم')),
                    ButtonSegment(value: 'pending', label: Text('متروكة')),
                    ButtonSegment(value: 'skipped', label: Text('لم تُنفذ')),
                  ],
                  selected: {status},
                  onSelectionChanged: (s) => setS(() => status = s.first),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  maxLines: 3,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'ملاحظة اليوم',
                    hintText: 'اكتب ملاحظة أو سبب عدم التنفيذ...',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('إلغاء')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('حفظ')),
            ],
          ),
        ),
      ),
    );
    final note = ctrl.text.trim();
    ctrl.dispose();
    if (saved == true) {
      await _setStatus(row, status, note: note);
    }
  }

  Future<void> _openItemForm({
    String? routineId,
    String initialTitle = '',
    String initialDetails = '',
    bool initialActive = true,
  }) async {
    final titleC = TextEditingController(text: initialTitle);
    final detailsC = TextEditingController(text: initialDetails);
    var active = initialActive;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                16, 0, 16, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  routineId == null
                      ? 'إضافة عمل دوري يومي'
                      : 'تعديل العمل الدوري',
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: brandDark),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleC,
                  autofocus: routineId == null,
                  decoration: brandDec(Icons.repeat_rounded,
                      hint: 'اسم العمل الدوري (مثال: جرد الصندوق)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: detailsC,
                  maxLines: 2,
                  decoration: brandDec(Icons.notes_outlined,
                      hint: 'تفاصيل أو وصف مختصر (اختياري)'),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: active,
                  activeColor: brandGold,
                  title: const Text('مفعّل يومياً'),
                  subtitle: const Text(
                      'عند الإيقاف لا يظهر في الأيام الجديدة مع بقاء سجله السابق'),
                  onChanged: (v) => setS(() => active = v),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  style: brandButton(),
                  onPressed: () {
                    if (titleC.text.trim().isEmpty) {
                      toastOf(ctx, 'اكتب اسم العمل الدوري', error: true);
                      return;
                    }
                    Navigator.pop(ctx, true);
                  },
                  child: const Text('حفظ العمل الدوري'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final t = titleC.text.trim();
    final det = detailsC.text.trim();
    titleC.dispose();
    detailsC.dispose();
    if (ok != true) return;
    try {
      await supabase.rpc('tasks_daily_item_save', params: {
        if (routineId != null) 'p_id': routineId,
        'p_title': t,
        'p_details': det,
        'p_active': active,
      });
      _reload();
      if (mounted) toastOf(context, 'تم حفظ العمل الدوري');
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  Future<void> _deleteRoutine(String routineId, String title) async {
    final yes = await confirmDialog(
      context,
      title: 'حذف العمل الدوري',
      message:
          'هل تريد حذف «$title» من الأعمال الدورية؟ ستبقى سجلات الأيام السابقة محفوظة.',
      confirmText: 'حذف',
      confirmColor: const Color(0xFFB91C1C),
    );
    if (!yes) return;
    try {
      await supabase.rpc('tasks_daily_item_delete', params: {'p_id': routineId});
      _reload();
      if (mounted) toastOf(context, 'تم حذف العمل الدوري');
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  Future<void> _openTemplatesManager() async {
    final uid = supabase.auth.currentUser!.id;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: _RoutineTemplatesSheet(
          userId: uid,
          onChanged: _reload,
          onEdit: (item) => _openItemForm(
            routineId: '${item['id']}',
            initialTitle: '${item['title'] ?? ''}',
            initialDetails: '${item['details'] ?? ''}',
            initialActive: item['active'] == true,
          ),
          onDelete: (id, title) => _deleteRoutine(id, title),
        ),
      ),
    );
    _reload();
  }

  Future<void> _openHistorySheet() async {
    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => const Directionality(
        textDirection: TextDirection.rtl,
        child: _DailyHistorySheet(),
      ),
    );
    if (picked != null) _setDate(picked);
  }

  @override
  Widget build(BuildContext context) {
    final today = _todayLocal();
    final isToday = _isSameDay(_selectedDate, today);

    return Scaffold(
      backgroundColor: brandBg,
      floatingActionButton: liftFab(FloatingActionButton.extended(
        backgroundColor: brandDark,
        foregroundColor: brandGold,
        icon: const Icon(Icons.add_task),
        label: const Text('عمل دوري',
            style: TextStyle(fontWeight: FontWeight.w800)),
        onPressed: () => _openItemForm(),
      )),
      body: RefreshIndicator(
        onRefresh: () async => _reload(),
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _future,
          builder: (context, s) {
            if (s.connectionState != ConnectionState.done) {
              return loadingList();
            }
            if (s.hasError) {
              return ListView(children: [
                LoadError(error: s.error, onRetry: _reload),
              ]);
            }
            final rows = s.data ?? const [];
            final total = rows.length;
            final done = rows.where((r) => r['status'] == 'done').length;
            final skipped = rows.where((r) => r['status'] == 'skipped').length;
            final pct = total == 0 ? 0.0 : done / total;

            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
              children: [
                // شريط التاريخ
                Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            ChoiceChip(
                              label: const Text('اليوم'),
                              selected: isToday,
                              selectedColor: brandGold.withOpacity(0.3),
                              onSelected: (_) => _setDate(today),
                            ),
                            const SizedBox(width: 6),
                            ChoiceChip(
                              label: const Text('أمس'),
                              selected: _isSameDay(_selectedDate,
                                  today.subtract(const Duration(days: 1))),
                              selectedColor: brandGold.withOpacity(0.3),
                              onSelected: (_) => _setDate(
                                  today.subtract(const Duration(days: 1))),
                            ),
                            const SizedBox(width: 6),
                            ActionChip(
                              avatar: const Icon(Icons.calendar_today, size: 16),
                              label: Text(_isSameDay(_selectedDate, today) ||
                                      _isSameDay(
                                          _selectedDate,
                                          today
                                              .subtract(const Duration(days: 1)))
                                  ? 'تاريخ آخر'
                                  : formatDateOnly(_selectedDate)),
                              onPressed: () async {
                                final d = await pickDayQuick(
                                  context: context,
                                  initialDate: _selectedDate,
                                  firstDate: DateTime(today.year - 2),
                                  lastDate: today,
                                );
                                if (d != null) _setDate(d);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'سجل الأيام السابقة',
                      icon: const Icon(Icons.history, color: brandDark),
                      onPressed: _openHistorySheet,
                    ),
                    IconButton(
                      tooltip: 'إدارة قائمة الأعمال الدورية',
                      icon: const Icon(Icons.tune, color: brandDark),
                      onPressed: _openTemplatesManager,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // بطاقة الإنجاز اليومي
                darkCard([
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _friendlyDay(_selectedDate),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w800),
                        ),
                      ),
                      Text(
                        total == 0
                            ? '0%'
                            : '${(pct * 100).round()}%',
                        style: const TextStyle(
                            color: brandGold,
                            fontSize: 18,
                            fontWeight: FontWeight.w900),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: pct,
                      minHeight: 7,
                      color: brandGold,
                      backgroundColor: Colors.white24,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text('تم: $done من $total',
                          style: const TextStyle(
                              color: Color(0xFFB8BEC6), fontSize: 12)),
                      if (skipped > 0) ...[
                        const SizedBox(width: 14),
                        Text('لم تُنفذ: $skipped',
                            style: const TextStyle(
                                color: Color(0xFFFCA5A5), fontSize: 12)),
                      ],
                    ],
                  ),
                ]),
                const SizedBox(height: 12),
                if (rows.isEmpty)
                  emptyNote(isToday
                      ? 'لا توجد أعمال دورية بعد.\nاضغط «+ عمل دوري» لإضافة مهامك اليومية.'
                      : 'لا توجد أعمال مسجلة في هذا التاريخ.')
                else
                  for (final r in rows) _dailyCard(r),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _dailyCard(Map<String, dynamic> r) {
    final logId = '${r['log_id']}';
    final routineId = r['routine_id'] as String?;
    final deleted = r['item_deleted'] == true;
    final status = '${r['status'] ?? 'pending'}';
    final isDone = status == 'done';
    final isSkipped = status == 'skipped';
    final note = '${r['note'] ?? ''}'.trim();
    final details = '${r['details'] ?? ''}'.trim();
    final busy = _busy.contains(logId);

    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDone
              ? const Color(0xFF86EFAC)
              : (isSkipped
                  ? const Color(0xFFFCA5A5)
                  : const Color(0xFFE5E7EB)),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconButton(
              onPressed: busy
                  ? null
                  : () => _setStatus(r, isDone ? 'pending' : 'done'),
              icon: Icon(
                isDone
                    ? Icons.check_circle
                    : (isSkipped
                        ? Icons.cancel_outlined
                        : Icons.radio_button_unchecked),
                color: isDone
                    ? const Color(0xFF16A34A)
                    : (isSkipped
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF9CA3AF)),
                size: 26,
              ),
            ),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: busy ? null : () => _editNote(r),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${r['title'] ?? ''}',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: isDone
                              ? const Color(0xFF6B7280)
                              : brandDark,
                          decoration: isDone
                              ? TextDecoration.lineThrough
                              : TextDecoration.none,
                        ),
                      ),
                      if (details.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(details,
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFF6B7280))),
                      ],
                      if (isSkipped)
                        const Padding(
                          padding: EdgeInsets.only(top: 4),
                          child: Text('الحالة: لم تُنفذ',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFB91C1C))),
                        ),
                      if (note.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            color: brandGoldLight,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text('ملاحظة: $note',
                              style: const TextStyle(
                                  fontSize: 12, color: Color(0xFF7A5C0B))),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, color: Color(0xFF6B7280)),
              onSelected: (v) async {
                if (v == 'note') {
                  await _editNote(r);
                } else if (v == 'done') {
                  await _setStatus(r, 'done');
                } else if (v == 'pending') {
                  await _setStatus(r, 'pending');
                } else if (v == 'skipped') {
                  await _setStatus(r, 'skipped');
                } else if (v == 'edit' && routineId != null && !deleted) {
                  await _openItemForm(
                    routineId: routineId,
                    initialTitle: '${r['title'] ?? ''}',
                    initialDetails: details,
                    initialActive: r['item_active'] == true,
                  );
                } else if (v == 'delete' && routineId != null && !deleted) {
                  await _deleteRoutine(routineId, '${r['title'] ?? ''}');
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'note',
                  child: Text('إضافة / تعديل ملاحظة'),
                ),
                PopupMenuItem(
                  value: isDone ? 'pending' : 'done',
                  child: Text(isDone ? 'إرجاع إلى متروكة' : 'تحديد كـ «تم»'),
                ),
                if (!isSkipped)
                  const PopupMenuItem(
                    value: 'skipped',
                    child: Text('تحديد كـ «لم تُنفذ»'),
                  ),
                if (routineId != null && !deleted) ...[
                  const PopupMenuDivider(),
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('تعديل العمل الدوري'),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('حذف العمل الدوري',
                        style: TextStyle(color: Color(0xFFB91C1C))),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RoutineTemplatesSheet extends StatefulWidget {
  final String userId;
  final VoidCallback onChanged;
  final Future<void> Function(Map<String, dynamic> item) onEdit;
  final Future<void> Function(String id, String title) onDelete;
  const _RoutineTemplatesSheet({
    required this.userId,
    required this.onChanged,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  State<_RoutineTemplatesSheet> createState() => _RoutineTemplatesSheetState();
}

class _RoutineTemplatesSheetState extends State<_RoutineTemplatesSheet> {
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final res = await supabase
        .from('daily_routine_items')
        .select()
        .eq('user_id', widget.userId)
        .isFilter('deleted_at', null)
        .order('created_at', ascending: true);
    return [for (final r in (res as List)) Map<String, dynamic>.from(r as Map)];
  }

  void _refresh() {
    setState(() => _future = _load());
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('قائمة الأعمال الدورية المحفوظة',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: brandDark)),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 400),
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: _future,
                builder: (ctx, s) {
                  if (s.connectionState != ConnectionState.done) {
                    return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()));
                  }
                  final items = s.data ?? const [];
                  if (items.isEmpty) {
                    return emptyNote('لا توجد أعمال دورية محفوظة');
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final it = items[i];
                      final active = it['active'] == true;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('${it['title'] ?? ''}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: active
                                  ? brandDark
                                  : const Color(0xFF9CA3AF),
                            )),
                        subtitle: Text(
                            active ? 'مفعّل يومياً' : 'متوقف مؤقتاً',
                            style: TextStyle(
                                fontSize: 11.5,
                                color: active
                                    ? const Color(0xFF16A34A)
                                    : const Color(0xFF9CA3AF))),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'تعديل',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () async {
                                Navigator.pop(context);
                                await widget.onEdit(it);
                              },
                            ),
                            IconButton(
                              tooltip: 'حذف',
                              icon: const Icon(Icons.delete_outline,
                                  color: Color(0xFFB91C1C)),
                              onPressed: () async {
                                await widget.onDelete(
                                    '${it['id']}', '${it['title'] ?? ''}');
                                _refresh();
                              },
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DailyHistorySheet extends StatelessWidget {
  const _DailyHistorySheet();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('سجل إنجاز الأيام السابقة (آخر 30 يوماً)',
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: brandDark)),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 400),
              child: FutureBuilder<dynamic>(
                future: supabase.rpc('tasks_daily_history', params: {'p_days': 30}),
                builder: (ctx, s) {
                  if (s.connectionState != ConnectionState.done) {
                    return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()));
                  }
                  if (s.hasError) return LoadError(error: s.error);
                  final rows = [
                    for (final r in (s.data as List? ?? const []))
                      Map<String, dynamic>.from(r as Map)
                  ];
                  if (rows.isEmpty) {
                    return emptyNote('لا يوجد سجل للأيام السابقة بعد');
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    itemCount: rows.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final r = rows[i];
                      final d = DateTime.tryParse('${r['task_date']}') ??
                          _todayLocal();
                      final tot = (r['total_count'] as num?)?.toInt() ?? 0;
                      final done = (r['done_count'] as num?)?.toInt() ?? 0;
                      final skip = (r['skipped_count'] as num?)?.toInt() ?? 0;
                      final allDone = tot > 0 && done == tot;
                      return ListTile(
                        leading: Icon(
                          allDone
                              ? Icons.check_circle
                              : Icons.calendar_month_outlined,
                          color: allDone
                              ? const Color(0xFF16A34A)
                              : brandGoldDark,
                        ),
                        title: Text(_friendlyDay(d),
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                            'تم $done من $tot${skip > 0 ? ' • لم تُنفذ: $skip' : ''}'),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => Navigator.pop(context, d),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// التبويب 2: المهام المتغيرة المجدولة (غير المنجزة / المكتملة + التنبيه + التأجيل)
// ═══════════════════════════════════════════════════════════════════════════

class _ScheduledTasksTab extends StatefulWidget {
  const _ScheduledTasksTab();

  @override
  State<_ScheduledTasksTab> createState() => _ScheduledTasksTabState();
}

class _ScheduledTasksTabState extends State<_ScheduledTasksTab> {
  late Future<List<Map<String, dynamic>>> _future = _fetch();
  int _subTab = 0; // 0 = غير المنجزة, 1 = المكتملة
  String _q = '';
  final Set<String> _busy = {};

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

  Future<List<Map<String, dynamic>>> _fetch() async {
    final uid = supabase.auth.currentUser!.id;
    final res = await supabase
        .from('scheduled_tasks')
        .select()
        .eq('user_id', uid)
        .isFilter('deleted_at', null)
        .order('due_at', ascending: true);
    return [for (final r in (res as List)) Map<String, dynamic>.from(r as Map)];
  }

  Future<void> _toggleStatus(Map<String, dynamic> t, String newStatus) async {
    final id = '${t['id']}';
    setState(() => _busy.add(id));
    try {
      await supabase.rpc('tasks_scheduled_set_status', params: {
        'p_id': id,
        'p_status': newStatus,
      });
      await NotifyService.instance.dismissEverywhere('task_rem:$id', tab: 'tasks');
      await refreshTaskCounts();
      _reload();
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _snooze(Map<String, dynamic> t) async {
    final id = '${t['id']}';
    final picked = await _pickSnoozeDateTime(context);
    if (picked == null || !mounted) return;
    setState(() => _busy.add(id));
    try {
      await supabase.rpc('tasks_scheduled_snooze', params: {
        'p_id': id,
        'p_new_due_at': picked.toUtc().toIso8601String(),
        if (t['remind_enabled'] == true)
          'p_new_remind_at': picked.toUtc().toIso8601String(),
      });
      await NotifyService.instance.dismissEverywhere('task_rem:$id', tab: 'tasks');
      await refreshTaskCounts();
      _reload();
      if (mounted) toastOf(context, 'تم تأجيل المهمة');
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _editNote(Map<String, dynamic> t) async {
    final ctrl = TextEditingController(text: '${t['note'] ?? ''}');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('ملاحظة: ${t['title'] ?? ''}'),
          content: TextField(
            controller: ctrl,
            maxLines: 3,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'الملاحظة',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حفظ')),
          ],
        ),
      ),
    );
    final note = ctrl.text.trim();
    ctrl.dispose();
    if (saved == true) {
      try {
        await supabase.rpc('tasks_scheduled_set_status', params: {
          'p_id': '${t['id']}',
          'p_status': '${t['status']}',
          'p_note': note,
        });
        _reload();
      } catch (e) {
        if (mounted) toastOf(context, arabicError(e), error: true);
      }
    }
  }

  Future<void> _deleteTask(Map<String, dynamic> t) async {
    final yes = await confirmDialog(
      context,
      title: 'حذف المهمة',
      message: 'هل تريد حذف المهمة «${t['title'] ?? ''}»؟',
      confirmText: 'حذف',
      confirmColor: const Color(0xFFB91C1C),
    );
    if (!yes) return;
    final id = '${t['id']}';
    try {
      await supabase.rpc('tasks_scheduled_delete', params: {'p_id': id});
      await NotifyService.instance.dismissEverywhere('task_rem:$id', tab: 'tasks');
      await refreshTaskCounts();
      _reload();
      if (mounted) toastOf(context, 'تم حذف المهمة');
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  Future<void> _openForm([Map<String, dynamic>? existing]) async {
    final titleC =
        TextEditingController(text: '${existing?['title'] ?? ''}');
    final noteC = TextEditingController(text: '${existing?['note'] ?? ''}');
    var priority = '${existing?['priority'] ?? 'normal'}';
    var dueAt = DateTime.tryParse('${existing?['due_at'] ?? ''}')?.toLocal() ??
        DateTime.now().add(const Duration(hours: 2));
    var remindEnabled = existing?['remind_enabled'] == true;
    var remindAt =
        DateTime.tryParse('${existing?['remind_at'] ?? ''}')?.toLocal() ??
            dueAt;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
                16, 0, 16, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  existing == null ? 'مهمة مجدولة جديدة' : 'تعديل المهمة المجدولة',
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: brandDark),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleC,
                  autofocus: existing == null,
                  decoration: brandDec(Icons.task_outlined,
                      hint: 'عنوان المهمة (مثال: التواصل مع المورد)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteC,
                  maxLines: 2,
                  decoration: brandDec(Icons.notes_outlined,
                      hint: 'ملاحظات أو تفاصيل (اختياري)'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Text('الأهمية:',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(width: 10),
                    ChoiceChip(
                      label: const Text('عادية'),
                      selected: priority != 'urgent',
                      selectedColor: brandGold.withOpacity(0.3),
                      onSelected: (_) => setS(() => priority = 'normal'),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('عاجلة'),
                      selected: priority == 'urgent',
                      selectedColor: const Color(0xFFFEE2E2),
                      onSelected: (_) => setS(() => priority = 'urgent'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_outlined, color: brandGoldDark),
                  title: const Text('موعد المهمة'),
                  subtitle: Text(formatDateTime(dueAt.toIso8601String())),
                  trailing: const Text('تغيير',
                      style: TextStyle(
                          color: brandGoldDark, fontWeight: FontWeight.w700)),
                  onTap: () async {
                    final d = await _pickDateTime(ctx, dueAt);
                    if (d != null) {
                      setS(() {
                        dueAt = d;
                        if (existing == null) remindAt = d;
                      });
                    }
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: remindEnabled,
                  activeColor: brandGold,
                  title: const Text('تفعيل التنبيه للمهمة'),
                  subtitle: const Text(
                      'المهام المفعّل فيها التنبيه فقط تظهر في عداد الصفحة الرئيسية'),
                  onChanged: (v) => setS(() {
                    remindEnabled = v;
                    if (v) remindAt = dueAt;
                  }),
                ),
                if (remindEnabled)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.alarm_on_outlined,
                        color: brandGoldDark),
                    title: const Text('وقت التنبيه'),
                    subtitle: Text(formatDateTime(remindAt.toIso8601String())),
                    trailing: const Text('تعديل',
                        style: TextStyle(
                            color: brandGoldDark,
                            fontWeight: FontWeight.w700)),
                    onTap: () async {
                      final d = await _pickDateTime(ctx, remindAt);
                      if (d != null) setS(() => remindAt = d);
                    },
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  style: brandButton(),
                  onPressed: () {
                    if (titleC.text.trim().isEmpty) {
                      toastOf(ctx, 'اكتب عنوان المهمة', error: true);
                      return;
                    }
                    Navigator.pop(ctx, true);
                  },
                  child: const Text('حفظ المهمة'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final title = titleC.text.trim();
    final note = noteC.text.trim();
    titleC.dispose();
    noteC.dispose();
    if (saved != true) return;

    try {
      await supabase.rpc('tasks_scheduled_save', params: {
        if (existing != null) 'p_id': '${existing['id']}',
        'p_title': title,
        'p_note': note,
        'p_priority': priority,
        'p_due_at': dueAt.toUtc().toIso8601String(),
        'p_remind_enabled': remindEnabled,
        'p_remind_at': remindEnabled ? remindAt.toUtc().toIso8601String() : null,
      });
      if (existing != null) {
        await NotifyService.instance
            .dismissEverywhere('task_rem:${existing['id']}', tab: 'tasks');
      }
      await refreshTaskCounts();
      _reload();
      if (mounted) toastOf(context, 'تم حفظ المهمة');
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: brandBg,
      floatingActionButton: liftFab(FloatingActionButton.extended(
        backgroundColor: brandDark,
        foregroundColor: brandGold,
        icon: const Icon(Icons.add_alert_outlined),
        label: const Text('مهمة مجدولة',
            style: TextStyle(fontWeight: FontWeight.w800)),
        onPressed: () => _openForm(),
      )),
      body: RefreshIndicator(
        onRefresh: () async {
          _reload();
          await refreshTaskCounts();
        },
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _future,
          builder: (context, s) {
            if (s.connectionState != ConnectionState.done) {
              return loadingList();
            }
            if (s.hasError) {
              return ListView(children: [
                LoadError(error: s.error, onRetry: _reload),
              ]);
            }
            final all = s.data ?? const [];
            final pendingAll =
                all.where((t) => t['status'] != 'done').toList();
            final doneAll = all.where((t) => t['status'] == 'done').toList()
              ..sort((a, b) => '${b['completed_at'] ?? b['due_at']}'
                  .compareTo('${a['completed_at'] ?? a['due_at']}'));

            final source = _subTab == 0 ? pendingAll : doneAll;
            final q = _q.trim().toLowerCase();
            final list = q.isEmpty
                ? source
                : source
                    .where((t) =>
                        '${t['title'] ?? ''}'.toLowerCase().contains(q) ||
                        '${t['note'] ?? ''}'.toLowerCase().contains(q))
                    .toList();

            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
              children: [
                // تبويبين داخليين للتفريق: غير المنجزة / المكتملة
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: SizedBox(
                          width: double.infinity,
                          child: Text(
                            'غير المنجزة (${pendingAll.length})',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        selected: _subTab == 0,
                        selectedColor: brandGold.withOpacity(0.3),
                        onSelected: (_) => setState(() => _subTab = 0),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ChoiceChip(
                        label: SizedBox(
                          width: double.infinity,
                          child: Text(
                            'المكتملة (${doneAll.length})',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        selected: _subTab == 1,
                        selectedColor: const Color(0xFFDCFCE7),
                        onSelected: (_) => setState(() => _subTab = 1),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  onChanged: (v) => setState(() => _q = v),
                  decoration: InputDecoration(
                    hintText: 'بحث في المهام...',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            const BorderSide(color: Color(0xFFE5E7EB))),
                  ),
                ),
                const SizedBox(height: 10),
                if (list.isEmpty)
                  emptyNote(_subTab == 0
                      ? 'لا توجد مهام مجدولة غير منجزة حالياً'
                      : 'لا توجد مهام مكتملة بعد')
                else
                  for (final t in list) _taskCard(t),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _taskCard(Map<String, dynamic> t) {
    final id = '${t['id']}';
    final isDone = t['status'] == 'done';
    final urgent = t['priority'] == 'urgent';
    final remindOn = t['remind_enabled'] == true;
    final dueAt = DateTime.tryParse('${t['due_at'] ?? ''}')?.toLocal();
    final remindAt = DateTime.tryParse('${t['remind_at'] ?? ''}')?.toLocal();
    final now = DateTime.now();
    final overdue = !isDone && dueAt != null && dueAt.isBefore(now);
    final remindDue =
        !isDone && remindOn && remindAt != null && !remindAt.isAfter(now);
    final note = '${t['note'] ?? ''}'.trim();
    final snoozeCount = (t['snooze_count'] as num?)?.toInt() ?? 0;
    final busy = _busy.contains(id);

    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: remindDue
              ? const Color(0xFFEF4444)
              : (urgent && !isDone
                  ? const Color(0xFFFCA5A5)
                  : const Color(0xFFE5E7EB)),
          width: remindDue ? 1.5 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: busy
                      ? null
                      : () => _toggleStatus(t, isDone ? 'pending' : 'done'),
                  icon: Icon(
                    isDone
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    color: isDone
                        ? const Color(0xFF16A34A)
                        : const Color(0xFF9CA3AF),
                    size: 26,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${t['title'] ?? ''}',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: isDone
                                    ? const Color(0xFF6B7280)
                                    : brandDark,
                                decoration: isDone
                                    ? TextDecoration.lineThrough
                                    : TextDecoration.none,
                              ),
                            ),
                          ),
                          if (urgent)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEE2E2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text('عاجل',
                                  style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFB91C1C))),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'الموعد: ${formatDateTime('${t['due_at'] ?? ''}')}${overdue ? ' • متأخرة' : ''}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              overdue ? FontWeight.w700 : FontWeight.w500,
                          color: overdue
                              ? const Color(0xFFB91C1C)
                              : const Color(0xFF6B7280),
                        ),
                      ),
                      if (remindOn) ...[
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Icon(
                              remindDue
                                  ? Icons.notifications_active
                                  : Icons.alarm_outlined,
                              size: 14,
                              color: remindDue
                                  ? const Color(0xFFDC2626)
                                  : brandGoldDark,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              remindDue
                                  ? 'حان وقت التنبيه (${formatDateTime('${t['remind_at'] ?? ''}')})'
                                  : 'تنبيه: ${formatDateTime('${t['remind_at'] ?? ''}')}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: remindDue
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: remindDue
                                    ? const Color(0xFFDC2626)
                                    : brandGoldDark,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (snoozeCount > 0) ...[
                        const SizedBox(height: 2),
                        Text('مؤجلة ($snoozeCount)',
                            style: const TextStyle(
                                fontSize: 11, color: Color(0xFF6B7280))),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (note.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: brandGoldLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('ملاحظة: $note',
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFF7A5C0B))),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (!isDone)
                  OutlinedButton.icon(
                    onPressed: busy ? null : () => _snooze(t),
                    icon: const Icon(Icons.schedule, size: 16),
                    label: const Text('تأجيل', style: TextStyle(fontSize: 12)),
                  ),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => _editNote(t),
                  icon: const Icon(Icons.note_add_outlined, size: 16),
                  label: const Text('ملاحظة', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => _openForm(t),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('تعديل', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFB91C1C)),
                  onPressed: busy ? null : () => _deleteTask(t),
                  icon: const Icon(Icons.delete_outline, size: 16),
                  label: const Text('حذف', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// التبويب 3: توجيهات الإدارة (المدير ونائبه -> الموظفين + ردود وحالة تنفيذ)
// ═══════════════════════════════════════════════════════════════════════════

class _DirectivesTab extends StatefulWidget {
  final String role;
  const _DirectivesTab({required this.role});

  @override
  State<_DirectivesTab> createState() => _DirectivesTabState();
}

class _DirectivesTabState extends State<_DirectivesTab> {
  late Future<Map<String, dynamic>> _future = _fetch();
  int _viewMode = 0; // 0 = وصلتني, 1 = أرسلتها (للمدير/النائب ومن لديه tasks_assign)
  String _filter = 'active'; // active | done | all
  final Set<String> _busy = {};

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

  Future<Map<String, dynamic>> _fetch() async {
    final res = await supabase.rpc('tasks_directives_feed');
    return Map<String, dynamic>.from(res as Map);
  }

  static const _statusLabels = <String, String>{
    'new': 'جديدة',
    'in_progress': 'قيد التنفيذ',
    'done': 'تم التنفيذ ✓',
    'not_done': 'تعذّر التنفيذ ✕',
    'closed': 'معتمدة ومغلقة',
  };

  static Color _statusColor(String st) {
    switch (st) {
      case 'new':
        return const Color(0xFF2563EB);
      case 'in_progress':
        return const Color(0xFFD97706);
      case 'done':
        return const Color(0xFF16A34A);
      case 'not_done':
        return const Color(0xFFDC2626);
      case 'closed':
        return const Color(0xFF4B5563);
      default:
        return brandDark;
    }
  }

  Future<void> _markSeen(String assigneeId) async {
    try {
      await supabase.rpc('tasks_directive_mark_seen',
          params: {'p_assignee_id': assigneeId});
      await NotifyService.instance
          .dismissEverywhere('task_dir:$assigneeId', tab: 'tasks');
      await refreshTaskCounts();
      _reload();
    } catch (_) {}
  }

  Future<void> _respond(
    String assigneeId,
    String newStatus, {
    bool askNote = false,
    bool requiredNote = false,
    String title = 'ملاحظة',
  }) async {
    var note = '';
    if (askNote) {
      final res = await askText(
        context,
        title: title,
        label: requiredNote ? 'اكتب السبب (إلزامي)' : 'ملاحظة (اختياري)',
        required: requiredNote,
        confirmText: 'إرسال',
        confirmColor: newStatus == 'not_done'
            ? const Color(0xFFB91C1C)
            : brandDark,
      );
      if (res == null) return;
      note = res;
    }
    setState(() => _busy.add(assigneeId));
    try {
      await supabase.rpc('tasks_directive_respond', params: {
        'p_assignee_id': assigneeId,
        'p_status': newStatus,
        'p_note': note,
      });
      await NotifyService.instance
          .dismissEverywhere('task_dir:$assigneeId', tab: 'tasks');
      await refreshTaskCounts();
      _reload();
      if (mounted) toastOf(context, 'تم تحديث الحالة وإشعار الطرف الآخر');
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(assigneeId));
    }
  }

  Future<void> _reply(String assigneeId, String title) async {
    final text = await askText(
      context,
      title: 'رد على: $title',
      label: 'نص الرد أو الملاحظة',
      required: true,
      confirmText: 'إرسال',
    );
    if (text == null || text.trim().isEmpty) return;
    setState(() => _busy.add(assigneeId));
    try {
      await supabase.rpc('tasks_directive_reply', params: {
        'p_assignee_id': assigneeId,
        'p_body': text.trim(),
      });
      await NotifyService.instance
          .dismissEverywhere('task_dir:$assigneeId', tab: 'tasks');
      await refreshTaskCounts();
      _reload();
      if (mounted) toastOf(context, 'تم إرسال الرد');
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(assigneeId));
    }
  }

  Future<void> _deleteDirective(String dirId, String title) async {
    final yes = await confirmDialog(
      context,
      title: 'حذف التوجيه',
      message: 'هل تريد حذف التوجيه «$title»؟',
      confirmText: 'حذف',
      confirmColor: const Color(0xFFB91C1C),
    );
    if (!yes) return;
    try {
      await supabase
          .rpc('tasks_directive_delete', params: {'p_directive_id': dirId});
      _reload();
      if (mounted) toastOf(context, 'تم حذف التوجيه');
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  Future<void> _openCreateDirective() async {
    List<Map<String, dynamic>> users = [];
    try {
      final me = supabase.auth.currentUser!.id;
      final res = await supabase.rpc('list_users');
      users = [
        for (final u in (res as List))
          if (u['id'] != me && u['active'] != false)
            Map<String, dynamic>.from(u as Map),
      ];
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
      return;
    }
    if (!mounted) return;
    if (users.isEmpty) {
      toastOf(context, 'لا يوجد مستخدمون آخرون لإرسال التوجيه إليهم',
          error: true);
      return;
    }

    final titleC = TextEditingController();
    final detailsC = TextEditingController();
    final selectedIds = <String>{};
    var priority = 'normal';
    DateTime? dueAt;
    var remindEnabled = false;
    DateTime? remindAt;

    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
                16, 0, 16, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('توجيه مهمة جديدة للموظفين',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: brandDark)),
                const SizedBox(height: 12),
                TextField(
                  controller: titleC,
                  autofocus: true,
                  decoration: brandDec(Icons.campaign_outlined,
                      hint: 'عنوان التوجيه أو المهمة'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: detailsC,
                  maxLines: 3,
                  decoration: brandDec(Icons.notes_outlined,
                      hint: 'التفاصيل والتعليمات المطلوبة'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Text('الأولوية:',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('عادية'),
                      selected: priority != 'urgent',
                      selectedColor: brandGold.withOpacity(0.3),
                      onSelected: (_) => setS(() => priority = 'normal'),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('عاجلة'),
                      selected: priority == 'urgent',
                      selectedColor: const Color(0xFFFEE2E2),
                      onSelected: (_) => setS(() => priority = 'urgent'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_outlined, color: brandGoldDark),
                  title: const Text('الموعد النهائي (اختياري)'),
                  subtitle: Text(dueAt == null
                      ? 'بدون موعد محدد'
                      : formatDateTime(dueAt!.toIso8601String())),
                  trailing: dueAt == null
                      ? const Text('تحديد',
                          style: TextStyle(
                              color: brandGoldDark,
                              fontWeight: FontWeight.w700))
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () => setS(() => dueAt = null),
                        ),
                  onTap: () async {
                    final d = await _pickDateTime(
                        ctx, dueAt ?? DateTime.now().add(const Duration(hours: 4)));
                    if (d != null) setS(() => dueAt = d);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: remindEnabled,
                  activeColor: brandGold,
                  title: const Text('إضافة تنبيه في عداد الموظف'),
                  onChanged: (v) => setS(() {
                    remindEnabled = v;
                    if (v) {
                      remindAt =
                          dueAt ?? DateTime.now().add(const Duration(minutes: 5));
                    }
                  }),
                ),
                if (remindEnabled)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.alarm_on_outlined,
                        color: brandGoldDark),
                    title: const Text('وقت التنبيه'),
                    subtitle: Text(remindAt == null
                        ? ''
                        : formatDateTime(remindAt!.toIso8601String())),
                    trailing: const Text('تغيير',
                        style: TextStyle(
                            color: brandGoldDark,
                            fontWeight: FontWeight.w700)),
                    onTap: () async {
                      final d = await _pickDateTime(
                          ctx, remindAt ?? DateTime.now());
                      if (d != null) setS(() => remindAt = d);
                    },
                  ),
                const Divider(),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'توجيه إلى (${selectedIds.length} محدد):',
                        style: const TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setS(() {
                        if (selectedIds.length == users.length) {
                          selectedIds.clear();
                        } else {
                          selectedIds
                            ..clear()
                            ..addAll([for (final u in users) '${u['id']}']);
                        }
                      }),
                      child: Text(selectedIds.length == users.length
                          ? 'إلغاء الكل'
                          : 'تحديد الكل'),
                    ),
                  ],
                ),
                Container(
                  constraints: const BoxConstraints(maxHeight: 200),
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                    borderRadius: BorderRadius.circular(12),
                    color: Colors.white,
                  ),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: users.length,
                    itemBuilder: (_, i) {
                      final u = users[i];
                      final id = '${u['id']}';
                      final checked = selectedIds.contains(id);
                      return CheckboxListTile(
                        dense: true,
                        value: checked,
                        activeColor: brandDark,
                        checkColor: brandGold,
                        title: Text('${u['full_name'] ?? ''}',
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                            roleNames[u['role']] ?? '${u['role'] ?? ''}',
                            style: const TextStyle(fontSize: 11.5)),
                        onChanged: (v) => setS(() {
                          if (v == true) {
                            selectedIds.add(id);
                          } else {
                            selectedIds.remove(id);
                          }
                        }),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  style: brandButton(),
                  onPressed: () {
                    if (titleC.text.trim().isEmpty) {
                      toastOf(ctx, 'اكتب عنوان التوجيه', error: true);
                      return;
                    }
                    if (selectedIds.isEmpty) {
                      toastOf(ctx, 'اختر مستخدماً واحداً على الأقل', error: true);
                      return;
                    }
                    Navigator.pop(ctx, true);
                  },
                  child: const Text('إرسال التوجيه الآن'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final title = titleC.text.trim();
    final details = detailsC.text.trim();
    titleC.dispose();
    detailsC.dispose();
    if (created != true) return;

    try {
      await supabase.rpc('tasks_directive_create', params: {
        'p_title': title,
        'p_details': details,
        'p_priority': priority,
        'p_due_at': dueAt?.toUtc().toIso8601String(),
        'p_remind_enabled': remindEnabled,
        'p_remind_at': remindEnabled ? remindAt?.toUtc().toIso8601String() : null,
        'p_user_ids': selectedIds.toList(),
      });
      setState(() => _viewMode = 1);
      _reload();
      if (mounted) toastOf(context, 'تم إرسال التوجيه وإشعار الموظفين');
    } catch (e) {
      if (mounted) toastOf(context, arabicError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canAssign = can('tasks_assign');

    return Scaffold(
      backgroundColor: brandBg,
      floatingActionButton: canAssign
          ? liftFab(FloatingActionButton.extended(
              backgroundColor: brandDark,
              foregroundColor: brandGold,
              icon: const Icon(Icons.send_outlined),
              label: const Text('توجيه جديد',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              onPressed: _openCreateDirective,
            ))
          : null,
      body: RefreshIndicator(
        onRefresh: () async {
          _reload();
          await refreshTaskCounts();
        },
        child: FutureBuilder<Map<String, dynamic>>(
          future: _future,
          builder: (context, s) {
            if (s.connectionState != ConnectionState.done) {
              return loadingList();
            }
            if (s.hasError) {
              return ListView(children: [
                LoadError(error: s.error, onRetry: _reload),
              ]);
            }
            final data = s.data ?? const {};
            final received = [
              for (final r in (data['received'] as List? ?? const []))
                Map<String, dynamic>.from(r as Map)
            ];
            final sent = [
              for (final r in (data['sent'] as List? ?? const []))
                Map<String, dynamic>.from(r as Map)
            ];

            final showingSent = canAssign && _viewMode == 1;
            final filteredReceived = received.where((r) {
              final st = '${r['status']}';
              if (_filter == 'active') {
                return st == 'new' || st == 'in_progress';
              }
              if (_filter == 'done') {
                return st == 'done' || st == 'not_done' || st == 'closed';
              }
              return true;
            }).toList();

            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
              children: [
                if (canAssign) ...[
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: SizedBox(
                            width: double.infinity,
                            child: Text(
                              'وصلتني (${received.length})',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                          selected: _viewMode == 0,
                          selectedColor: brandGold.withOpacity(0.3),
                          onSelected: (_) => setState(() => _viewMode = 0),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: SizedBox(
                            width: double.infinity,
                            child: Text(
                              'أرسلتها (${sent.length})',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                          selected: _viewMode == 1,
                          selectedColor: brandGold.withOpacity(0.3),
                          onSelected: (_) => setState(() => _viewMode = 1),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                if (!showingSent) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final f in const [
                          ['active', 'بانتظار التنفيذ'],
                          ['done', 'مرفوعة / منتهية'],
                          ['all', 'الكل'],
                        ])
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: ChoiceChip(
                              label: Text(f[1],
                                  style: const TextStyle(fontSize: 12)),
                              selected: _filter == f[0],
                              selectedColor: brandGold.withOpacity(0.3),
                              onSelected: (_) =>
                                  setState(() => _filter = f[0]),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (filteredReceived.isEmpty)
                    emptyNote('لا توجد توجيهات إدارية في هذا القسم')
                  else
                    for (final r in filteredReceived) _receivedCard(r),
                ] else ...[
                  const SizedBox(height: 4),
                  if (sent.isEmpty)
                    emptyNote(
                        'لم ترسل أي توجيهات للموظفين بعد.\nاضغط «+ توجيه جديد» لإرسال مهمة.')
                  else
                    for (final d in sent) _sentCard(d),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _repliesThread(List<Map<String, dynamic>> replies) {
    if (replies.isEmpty) return const SizedBox.shrink();
    final me = supabase.auth.currentUser?.id;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F9FA),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('سجل الردود والمتابعة:',
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF4B5563))),
          const SizedBox(height: 6),
          for (final rep in replies)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    rep['sender_id'] == me
                        ? Icons.subdirectory_arrow_left
                        : Icons.chat_bubble_outline,
                    size: 14,
                    color: brandGoldDark,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: const TextStyle(
                            fontSize: 12, color: brandDark, height: 1.4),
                        children: [
                          TextSpan(
                            text: '${rep['sender_name'] ?? ''}: ',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          TextSpan(text: '${rep['body'] ?? ''}'),
                          TextSpan(
                            text:
                                '  (${formatDateTime('${rep['created_at'] ?? ''}')})',
                            style: const TextStyle(
                                fontSize: 10.5, color: Color(0xFF9CA3AF)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _receivedCard(Map<String, dynamic> r) {
    final assigneeId = '${r['assignee_id']}';
    final status = '${r['status'] ?? 'new'}';
    final stColor = _statusColor(status);
    final urgent = r['priority'] == 'urgent';
    final isNew = status == 'new';
    final closed = status == 'closed';
    final details = '${r['details'] ?? ''}'.trim();
    final replies = [
      for (final x in (r['replies'] as List? ?? const []))
        Map<String, dynamic>.from(x as Map)
    ];
    final busy = _busy.contains(assigneeId);

    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isNew ? const Color(0xFF3B82F6) : const Color(0xFFE5E7EB),
          width: isNew ? 1.5 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'من: ${r['sender_name'] ?? 'الإدارة'} (${roleNames[r['sender_role']] ?? ''})',
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: brandGoldDark),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: stColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _statusLabels[status] ?? status,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: stColor),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text('${r['title'] ?? ''}',
                      style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w900,
                          color: brandDark)),
                ),
                if (urgent)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEE2E2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text('عاجل',
                        style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFB91C1C))),
                  ),
              ],
            ),
            if (details.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(details,
                  style: const TextStyle(
                      fontSize: 13, color: Color(0xFF374151), height: 1.5)),
            ],
            const SizedBox(height: 6),
            Text(
              'أُرسلت: ${formatDateTime('${r['created_at'] ?? ''}')}'
              '${r['due_at'] != null ? ' • الموعد: ${formatDateTime('${r['due_at']}')}' : ''}',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
            ),
            if (isNew)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: TextButton.icon(
                  onPressed: () => _markSeen(assigneeId),
                  icon: const Icon(Icons.visibility_outlined, size: 17),
                  label: const Text('تأكيد الاطلاع على التوجيه'),
                ),
              ),
            _repliesThread(replies),
            if (!closed) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (status == 'new')
                    FilledButton.tonalIcon(
                      onPressed: busy
                          ? null
                          : () => _respond(assigneeId, 'in_progress'),
                      icon: const Icon(Icons.play_arrow_outlined, size: 17),
                      label: const Text('قيد التنفيذ'),
                    ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: busy
                        ? null
                        : () => _respond(assigneeId, 'done',
                            askNote: true, title: 'تأكيد تنفيذ التوجيه'),
                    icon: const Icon(Icons.check, size: 17),
                    label: const Text('تم التنفيذ'),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFB91C1C)),
                    onPressed: busy
                        ? null
                        : () => _respond(assigneeId, 'not_done',
                            askNote: true,
                            requiredNote: true,
                            title: 'رفع بعدم التنفيذ / تعذّر'),
                    icon: const Icon(Icons.close, size: 17),
                    label: const Text('لم يُنفذ'),
                  ),
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => _reply(assigneeId, '${r['title'] ?? ''}'),
                    icon: const Icon(Icons.reply, size: 17),
                    label: const Text('رد'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sentCard(Map<String, dynamic> d) {
    final dirId = '${d['directive_id']}';
    final assignees = [
      for (final a in (d['assignees'] as List? ?? const []))
        Map<String, dynamic>.from(a as Map)
    ];
    final doneCount = assignees
        .where((a) => a['status'] == 'done' || a['status'] == 'closed')
        .length;
    final details = '${d['details'] ?? ''}'.trim();
    final urgent = d['priority'] == 'urgent';

    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE5E7EB)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          title: Row(
            children: [
              Expanded(
                child: Text('${d['title'] ?? ''}',
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w900)),
              ),
              if (urgent)
                Container(
                  margin: const EdgeInsetsDirectional.only(end: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text('عاجل',
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFB91C1C))),
                ),
            ],
          ),
          subtitle: Text(
            'أُنجزت لدى $doneCount من ${assignees.length} • ${formatDateTime('${d['created_at'] ?? ''}')}',
            style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
          ),
          children: [
            if (details.isNotEmpty) ...[
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(details,
                    style: const TextStyle(
                        fontSize: 13, color: Color(0xFF374151))),
              ),
              const SizedBox(height: 8),
            ],
            for (final a in assignees) _assigneeProgressBox(a, '${d['title'] ?? ''}'),
            const SizedBox(height: 4),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFB91C1C)),
                onPressed: () =>
                    _deleteDirective(dirId, '${d['title'] ?? ''}'),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('حذف التوجيه بالكامل'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _assigneeProgressBox(Map<String, dynamic> a, String dirTitle) {
    final assigneeId = '${a['assignee_id']}';
    final st = '${a['status'] ?? 'new'}';
    final stColor = _statusColor(st);
    final replies = [
      for (final x in (a['replies'] as List? ?? const []))
        Map<String, dynamic>.from(x as Map)
    ];
    final busy = _busy.contains(assigneeId);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: brandBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.person_outline, size: 17, color: brandDark),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${a['user_name'] ?? ''}',
                  style: const TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w800),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: stColor.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(_statusLabels[st] ?? st,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: stColor)),
              ),
            ],
          ),
          _repliesThread(replies),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              OutlinedButton.icon(
                onPressed: busy ? null : () => _reply(assigneeId, dirTitle),
                icon: const Icon(Icons.reply, size: 16),
                label: const Text('رد', style: TextStyle(fontSize: 12)),
              ),
              if (st != 'closed')
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: brandDark,
                    foregroundColor: brandGold,
                  ),
                  onPressed: busy
                      ? null
                      : () => _respond(assigneeId, 'closed',
                          askNote: true, title: 'اعتماد إغلاق التوجيه'),
                  icon: const Icon(Icons.verified_outlined, size: 16),
                  label: const Text('اعتماد وإغلاق',
                      style: TextStyle(fontSize: 12)),
                )
              else
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => _respond(assigneeId, 'in_progress',
                          askNote: true,
                          requiredNote: true,
                          title: 'إعادة فتح التوجيه للموظف'),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('إعادة فتح',
                      style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
