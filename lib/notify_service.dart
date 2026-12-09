import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'alert_sound.dart';
import 'app_state.dart';
import 'expenses_home.dart';
import 'main.dart' show supabase, roleNames;
import 'ops_actions.dart';
import 'phones_cash_page.dart';
import 'push_service.dart';
import 'suggestions_page.dart';
import 'tasks_schedule_page.dart';
import 'unbooked_entries.dart';
import 'utils.dart';

/// يستمع لتغيّرات الطلبات لحظياً، فيحدّث الشاشات ويُظهر تنبيهاً بصوت ونافذة
/// مع منع التكرار وإغلاق النوافذ المتزامن بين جميع أجهزة المستخدم.
class NotifyService with WidgetsBindingObserver {
  NotifyService._();
  static final NotifyService instance = NotifyService._();

  GlobalKey<NavigatorState>? navKey;
  RealtimeChannel? _channel;
  RealtimeChannel? _msgChannel;
  RealtimeChannel? _syncChannel;
  RealtimeChannel? _tasksChannel;
  Timer? _taskTimer;
  String? _uid;
  String _role = '';
  String _myName = '';
  bool _observing = false;

  final String _deviceId =
      '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}';

  final Set<String> _seen = {};
  final Map<String, DateTime> _dismissedKeys = {};
  final Set<String> _actingKeys = {};
  final AudioPlayer _player = AudioPlayer();

  final Map<String, bool> _prefs = {};
  final Map<String, void Function({bool remote})> _openDialogs = {};
  String? _activeSnackKey;

  bool isPrefEnabled(String key) => _prefs[key] ?? true;

  void setPrefsMap(Map<String, bool> map) {
    _prefs
      ..clear()
      ..addAll(map);
  }

  void setLocalPref(String key, bool val) => _prefs[key] = val;

  Future<void> refreshPrefs() async {
    try {
      final rows = await supabase.rpc('get_my_notif_prefs');
      if (rows is List) {
        _prefs.clear();
        for (final r in rows) {
          if (r is Map) {
            _prefs['${r['pref_key']}'] = r['enabled'] == true;
          }
        }
      }
    } catch (_) {}
  }

  bool _isRecurringKey(String k) =>
      k == 'pc' ||
      k.startsWith('pc:') ||
      k.startsWith('msg:') ||
      k == 'periodic' ||
      k.startsWith('periodic:') ||
      k == 'unbooked' ||
      k.startsWith('task_dir:');

  void _pruneDismissed() {
    final now = DateTime.now();
    _dismissedKeys.removeWhere((k, t) {
      final ttl = _isRecurringKey(k)
          ? const Duration(seconds: 10)
          : const Duration(hours: 24);
      return now.difference(t) > ttl;
    });
  }

  void _markDismissed(String key) {
    final k = key.trim();
    if (k.isEmpty) return;
    _pruneDismissed();
    _dismissedKeys[k] = DateTime.now();
  }

  bool isDismissed(String key) {
    final k = key.trim();
    if (k.isEmpty) return false;
    _pruneDismissed();
    return _dismissedKeys.keys.any((d) => d == k || k.startsWith('$d:'));
  }

  bool _isDialogOpenOrDismissed(String? key) {
    final k = (key ?? '').trim();
    if (k.isEmpty) return false;
    if (isDismissed(k)) return true;
    return _openDialogs.keys
        .any((o) => o == k || o.startsWith('$k:') || k.startsWith('$o:'));
  }

  void _hideSnackIfMatches(String key) {
    final active = _activeSnackKey;
    if (active == null || active.isEmpty) return;
    if (active == key ||
        active.startsWith('$key:') ||
        key.startsWith('$active:')) {
      _activeSnackKey = null;
      final ctx = _ctx;
      if (ctx != null) {
        ScaffoldMessenger.maybeOf(ctx)?.hideCurrentSnackBar();
      }
    }
  }

  void dismissDialogFor(Map<String, dynamic> data) {
    final key = '${data['notif_key'] ?? ''}'.trim();
    if (key.isEmpty) return;
    _markDismissed(key);
    _hideSnackIfMatches(key);
    final matches = _openDialogs.keys
        .where((k) => k == key || k.startsWith('$key:'))
        .toList();
    for (final k in matches) {
      _openDialogs.remove(k)?.call(remote: true);
    }
  }

  /// إخفاء محلي فقط (تُستدعى عند وصول إشارة إخفاء أو تغيّر حالة الطلب من الخادم)
  void dismissLocally(String notifKey, {String? seenKey}) {
    final k = notifKey.trim();
    if (k.isEmpty) return;
    if (seenKey != null && seenKey.isNotEmpty) {
      _seen.add(seenKey);
    }
    dismissDialogFor({'notif_key': k});
    PushService.cancelByData({'notif_key': k});
  }

  /// إخفاء متزامن عبر جميع الأجهزة المفتوحة (الهاتف والكمبيوتر) + إشعارات الخلفية
  Future<void> dismissEverywhere(
    String notifKey, {
    String? tab,
    String? requestId,
    String? seenKey,
  }) async {
    final k = notifKey.trim();
    if (k.isEmpty) return;
    dismissLocally(k, seenKey: seenKey);
    try {
      await _syncChannel?.sendBroadcastMessage(
        event: 'dismiss',
        payload: {
          'notif_key': k,
          if (seenKey != null && seenKey.isNotEmpty) 'seen_key': seenKey,
          'sender': _deviceId,
        },
      );
    } catch (_) {}
    await PushService.instance
        .dismissEverywhere(k, tab: tab, requestId: requestId);
  }

  void _registerDialog(
    String? key,
    BuildContext dctx, {
    VoidCallback? onRemoteClose,
  }) {
    if (key == null || key.isEmpty) return;
    _openDialogs[key] = ({bool remote = false}) {
      if (remote) onRemoteClose?.call();
      if (dctx.mounted) {
        Navigator.of(dctx, rootNavigator: true).maybePop();
      }
    };
  }

  void _onSyncDismiss(Map<String, dynamic> payload) {
    if ('${payload['sender'] ?? ''}' == _deviceId) return;
    final key = '${payload['notif_key'] ?? ''}'.trim();
    final seenKey = '${payload['seen_key'] ?? ''}'.trim();
    if (key.isEmpty) return;
    dismissLocally(key, seenKey: seenKey.isEmpty ? null : seenKey);
    notifyChanged();
    refreshMsgCounts();
    refreshTaskCounts();
  }

  void start(String uid, String role, {String name = ''}) {
    _role = role;
    _myName = name;
    if (_uid == uid && _channel != null) return;
    stop();
    _uid = uid;
    if (!_observing) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
    refreshPrefs();
    _channel = supabase
        .channel('requests-$uid')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'expense_requests',
          callback: _onChange,
        )
        .subscribe();
    _msgChannel = supabase
        .channel('messages-$uid')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'messages',
          callback: _onMessage,
        )
        .subscribe();
    _tasksChannel = supabase
        .channel('tasks-$uid')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'task_directive_assignees',
          callback: _onTaskAssigneeChange,
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'task_directive_replies',
          callback: _onTaskReplyInsert,
        )
        .subscribe();
    _syncChannel = supabase
        .channel('notif-sync-$uid')
        .onBroadcast(
          event: 'dismiss',
          callback: _onSyncDismiss,
        )
        .subscribe();
    _taskTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _checkTaskAlerts(),
    );
    Future.delayed(const Duration(seconds: 2), _checkTaskAlerts);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _uid != null) {
      _syncOpenDialogsWithServer();
      notifyChanged();
      refreshMsgCounts();
      _checkTaskAlerts();
    }
  }

  /// يتحقق عند عودة التطبيق من الخلفية أن النوافذ المفتوحة ما زالت صالحة ولم تُعالج من جهاز آخر.
  Future<void> _syncOpenDialogsWithServer() async {
    if (_openDialogs.isEmpty || _uid == null) return;
    final reqIds = <String>{};
    for (final k in _openDialogs.keys) {
      final parts = k.split(':');
      if (parts.length >= 2 && parts[0] == 'req' && parts[1].isNotEmpty) {
        reqIds.add(parts[1]);
      }
    }
    if (reqIds.isEmpty) return;
    try {
      final rows = await supabase
          .from('expense_requests')
          .select('id, status, deleted_at')
          .inFilter('id', reqIds.toList());
      for (final r in rows) {
        final reqId = '${r['id'] ?? ''}';
        final status = '${r['status'] ?? ''}';
        if (r['deleted_at'] != null) {
          dismissLocally('req:$reqId');
          continue;
        }
        if (status != 'pending') {
          dismissLocally('req:$reqId:review');
        }
        if (status != 'disputed') {
          dismissLocally('req:$reqId:disputed');
        }
        if (status != 'awaiting_user') {
          dismissLocally('req:$reqId:awaiting');
        }
        if (status != 'approved') {
          dismissLocally('req:$reqId:disburse');
        }
        if (status != 'disbursed') {
          dismissLocally('req:$reqId:receipt');
        }
        if (status == 'confirmed' || status == 'cancelled') {
          dismissLocally('req:$reqId');
        }
      }
    } catch (_) {}
  }

  /// رسالة جديدة: صوت + تحديث العدّاد + إشعار صغير
  Future<void> _onMessage(PostgresChangePayload p) async {
    notifyChanged();
    refreshMsgCounts();
    if (p.eventType == PostgresChangeEvent.update) {
      final n = p.newRecord;
      if (n['deleted_at'] != null || n['read_at'] != null) {
        final general = n['is_general'] == true;
        final senderId = '${n['sender_id'] ?? ''}';
        _hideSnackIfMatches(
            general ? 'msg:general' : 'msg:private:$senderId');
      }
      return;
    }
    if (p.eventType != PostgresChangeEvent.insert) return;
    final n = p.newRecord;
    if (n.isEmpty || n['deleted_at'] != null) return;
    if (n['sender_id'] == _uid) return;
    final msgId = '${n['id'] ?? ''}';
    if (msgId.isNotEmpty && !_seen.add('msg:$msgId')) return;
    final who = '${n['sender_name'] ?? ''}'.trim();
    final general = n['is_general'] == true;
    final prefKey = general ? 'msg_general' : 'msg_private';
    if (!isPrefEnabled(prefKey)) return;
    final snackKey =
        general ? 'msg:general' : 'msg:private:${n['sender_id'] ?? ''}';
    if (isDismissed(snackKey)) return;
    playAlert();
    _snack(
      general
          ? 'رسالة عامة جديدة${who.isEmpty ? '' : ' من $who'}'
          : 'رسالة خاصة جديدة${who.isEmpty ? '' : ' من $who'}',
      snackKey: snackKey,
    );
  }

  Future<void> _onTaskAssigneeChange(PostgresChangePayload p) async {
    refreshTaskCounts();
    notifyChanged();
    final me = _uid;
    if (me == null || !can('tasks_view')) return;
    final n = p.newRecord;
    if (n.isEmpty) return;
    final aid = '${n['id'] ?? ''}';
    if (aid.isEmpty) return;
    final status = '${n['status'] ?? ''}';

    if (p.eventType == PostgresChangeEvent.insert && n['user_id'] == me) {
      if (!isPrefEnabled('tasks')) return;
      final nKey = 'task_dir:$aid';
      final sKey = 'tda_ins:$aid';
      if (!_seen.add(sKey) || _isDialogOpenOrDismissed(nKey)) return;
      _show(
        'توجيه مهمة جديد',
        'وصلك توجيه إداري جديد. افتح تبويب «توجيهات الإدارة» للاطلاع والرد.',
        target: 'tasks',
        notifKey: nKey,
        seenKey: sKey,
      );
      return;
    }

    if (p.eventType == PostgresChangeEvent.update) {
      if (n['user_id'] == me && (status == 'closed' || n['seen_at'] != null)) {
        dismissLocally('task_dir:$aid');
      }
      if (n['user_id'] != me && (status == 'done' || status == 'not_done')) {
        if (!isPrefEnabled('tasks')) return;
        try {
          final dir = await supabase
              .from('task_directives')
              .select('created_by, title')
              .eq('id', '${n['directive_id'] ?? ''}')
              .maybeSingle();
          if (dir == null || dir['created_by'] != me || _uid != me) return;
          final who = await _name('${n['user_id'] ?? ''}');
          final nKey = 'task_dir:$aid';
          final sKey = 'tda_upd:$aid:$status:${n['updated_at'] ?? ''}';
          if (!_seen.add(sKey) || _isDialogOpenOrDismissed(nKey)) return;
          _show(
            status == 'done' ? 'تم تنفيذ توجيه' : 'تعذر تنفيذ توجيه',
            'أفاد $who بـ ${status == 'done' ? 'تنفيذ' : 'عدم تنفيذ'} «${dir['title'] ?? ''}».',
            target: 'tasks',
            notifKey: nKey,
            seenKey: sKey,
          );
        } catch (_) {}
      }
    }
  }

  Future<void> _onTaskReplyInsert(PostgresChangePayload p) async {
    refreshTaskCounts();
    notifyChanged();
    final me = _uid;
    if (me == null || !can('tasks_view')) return;
    final n = p.newRecord;
    if (n.isEmpty || n['sender_id'] == me) return;
    if ('${n['action_kind'] ?? 'reply'}' != 'reply') return;
    final rid = '${n['id'] ?? ''}';
    final aid = '${n['assignee_id'] ?? ''}';
    if (rid.isEmpty || aid.isEmpty || !_seen.add('tdr:$rid')) return;
    if (!isPrefEnabled('tasks')) return;
    try {
      final a = await supabase
          .from('task_directive_assignees')
          .select('user_id, task_directives(created_by, title)')
          .eq('id', aid)
          .maybeSingle();
      if (a == null || _uid != me) return;
      final dir = a['task_directives'] as Map?;
      final isParticipant =
          a['user_id'] == me || (dir != null && dir['created_by'] == me);
      if (!isParticipant) return;
      final who = await _name('${n['sender_id'] ?? ''}');
      playAlert();
      _snack(
        'رد جديد من $who على «${dir?['title'] ?? 'توجيه'}»',
        snackKey: 'task_dir:$aid',
      );
    } catch (_) {}
  }

  Future<void> _checkTaskAlerts() async {
    final me = _uid;
    if (me == null || !can('tasks_view')) return;
    await refreshTaskCounts();
    if (_uid != me || !isPrefEnabled('tasks')) return;
    final items = taskCounts.value.dueItems;
    for (final it in items) {
      if (it['kind'] != 'scheduled') continue;
      final id = '${it['id'] ?? ''}';
      final remAt = '${it['remind_at'] ?? ''}';
      if (id.isEmpty) continue;
      final nKey = 'task_rem:$id:$remAt';
      final sKey = 'rem:$id:$remAt';
      if (_isDialogOpenOrDismissed(nKey) || !_seen.add(sKey)) continue;
      _show(
        'تذكير بمهمة مجدولة',
        'حان موعد المهمة: ${it['title'] ?? ''}',
        target: 'tasks_sched',
        notifKey: nKey,
        seenKey: sKey,
      );
      break;
    }
  }

  void stop() {
    _taskTimer?.cancel();
    _taskTimer = null;
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
      _observing = false;
    }
    final t = _tasksChannel;
    _tasksChannel = null;
    if (t != null) {
      supabase.removeChannel(t);
    }
    final s = _syncChannel;
    _syncChannel = null;
    if (s != null) {
      supabase.removeChannel(s);
    }
    final m = _msgChannel;
    _msgChannel = null;
    if (m != null) {
      supabase.removeChannel(m);
    }
    final c = _channel;
    _channel = null;
    _uid = null;
    _activeSnackKey = null;
    _seen.clear();
    _dismissedKeys.clear();
    _actingKeys.clear();
    _openDialogs.clear();
    if (c != null) {
      supabase.removeChannel(c);
    }
  }

  Future<void> playAlert() async {
    try {
      await _player.stop();
      await _player.play(BytesSource(base64Decode(alertSoundBase64)));
    } catch (_) {}
    try {
      await HapticFeedback.heavyImpact();
    } catch (_) {}
  }

  Future<String> _name(String? id) async {
    if (id == null) return 'موظف';
    try {
      final r = await supabase
          .from('profiles')
          .select('full_name')
          .eq('id', id)
          .maybeSingle();
      final n = '${r?['full_name'] ?? ''}'.trim();
      return n.isEmpty ? 'موظف' : n;
    } catch (_) {
      return 'موظف';
    }
  }

  Future<void> _onChange(PostgresChangePayload p) async {
    notifyChanged();
    final n = p.newRecord;
    if (n.isEmpty) return;

    final reqId = '${n['id'] ?? ''}';
    if (reqId.isEmpty) return;
    final status = '${n['status'] ?? ''}';
    final oldStatus = p.oldRecord['status'];

    // إغلاق النوافذ المفتوحة على هذا الجهاز عند تغيّر الحالة أو الحذف من أي جهاز
    // (نعتمد على الحالة الجديدة مباشرة لأن oldRecord في Supabase لا يضم status افتراضياً)
    if (n['deleted_at'] != null) {
      dismissLocally('req:$reqId');
      return;
    }
    if (status != 'pending') {
      dismissLocally('req:$reqId:review');
    }
    if (status != 'disputed') {
      dismissLocally('req:$reqId:disputed');
    }
    if (status != 'awaiting_user') {
      dismissLocally('req:$reqId:awaiting');
    }
    if (status != 'approved') {
      dismissLocally('req:$reqId:disburse');
    }
    if (status != 'disbursed') {
      dismissLocally('req:$reqId:receipt');
    }
    if (status == 'confirmed' || status == 'cancelled') {
      dismissLocally('req:$reqId');
      return;
    }

    final isInsert = p.eventType == PostgresChangeEvent.insert;
    if (!isInsert && oldStatus != null && '$oldStatus' == status) return;
    if (!isInsert &&
        oldStatus == null &&
        status == 'approved' &&
        n['booked'] == true) {
      return;
    }

    final key = '$reqId:$status';
    if (!_seen.add(key)) return;

    final me = _uid;
    final mine = n['requester_id'] == me;
    final helped = n['submitted_by'] == me && !mine;
    final kind = '${n['kind']}';
    final amount = '${formatAmount(toNum(n['amount']))} ر.ي';
    final wallet = '${n['wallet'] ?? ''}';
    final cashier = _role == 'cashier';

    if (status == 'pending' &&
        !mine &&
        can('approve_requests') &&
        (n['approver_id'] == null || n['approver_id'] == me)) {
      if (!isPrefEnabled('req_review')) return;
      final notifKey = 'req:$reqId:review';
      if (_isDialogOpenOrDismissed(notifKey)) return;
      final who = await _name(n['requester_id'] as String?);
      if (_uid != me || _isDialogOpenOrDismissed(notifKey)) return;
      _show(
        'طلب جديد للمراجعة',
        n['approver_id'] == me
            ? 'وجّه إليك $who طلباً بمبلغ $amount للاعتماد.'
            : 'قدّم $who طلباً بمبلغ $amount. راجعه واعتمده.',
        target: 'review',
        notifKey: notifKey,
        seenKey: key,
      );
      return;
    }

    if (status == 'awaiting_user' && mine) {
      if (!isPrefEnabled('req_status')) return;
      final notifKey = 'req:$reqId:awaiting';
      if (_isDialogOpenOrDismissed(notifKey)) return;
      _askAmount(Map<String, dynamic>.from(n), seenKey: key);
      return;
    }

    if (status == 'approved') {
      if (helped) {
        if (!isPrefEnabled('req_status')) return;
        final notifKey = 'req:$reqId:info:$status';
        if (_isDialogOpenOrDismissed(notifKey)) return;
        final who = await _name(n['requester_id'] as String?);
        if (_uid != me || _isDialogOpenOrDismissed(notifKey)) return;
        _show(
          'تم قبول الطلب',
          'اعتُمد الطلب الذي قدّمته لـ $who بمبلغ $amount.',
          notifKey: notifKey,
          seenKey: key,
        );
        return;
      }
      if (mine && !isInsert) {
        if (!isPrefEnabled('req_status')) return;
        final notifKey = 'req:$reqId:info:$status';
        if (_isDialogOpenOrDismissed(notifKey)) return;
        if (kind == 'deposit') {
          _show(
            'تم قبول طلبك',
            'تم قبول طلب الإيداع بمبلغ $amount على $wallet. سيتم الإيداع قريباً.',
            notifKey: notifKey,
            seenKey: key,
          );
        } else if (cashier) {
          _show(
            'تم قبول طلبك',
            'تم قبول طلبك في سحب مبلغ $amount. نفّذ صرفه من تبويب «الصرف».',
            notifKey: notifKey,
            seenKey: key,
          );
        } else {
          _show(
            'تم قبول طلبك',
            'تم قبول طلبك في سحب مبلغ $amount.\nاذهب لاستلامه من أمين الصندوق.',
            notifKey: notifKey,
            seenKey: key,
          );
        }
        return;
      }
      if (!mine) {
        if (!isPrefEnabled('req_disburse')) return;
        final notifKey = 'req:$reqId:disburse';
        if (_isDialogOpenOrDismissed(notifKey)) return;
        if (kind == 'deposit' && can('execute_deposit')) {
          final who = await _name(n['requester_id'] as String?);
          if (_uid != me || _isDialogOpenOrDismissed(notifKey)) return;
          _show(
            'طلب إيداع جاهز',
            'اعتُمد إيداع $amount لـ $who على $wallet. نفّذه من تبويب «الصرف».',
            target: 'disburse',
            notifKey: notifKey,
            seenKey: key,
          );
        } else if (kind != 'deposit' && can('disburse_cash')) {
          final who = await _name(n['requester_id'] as String?);
          if (_uid != me || _isDialogOpenOrDismissed(notifKey)) return;
          _show(
            'طلب جاهز للصرف',
            'اعتُمد طلب $who بمبلغ $amount. جاهز للصرف.',
            target: 'disburse',
            notifKey: notifKey,
            seenKey: key,
          );
        }
      }
      return;
    }

    if (status == 'rejected') {
      if (!isPrefEnabled('req_status')) return;
      final notifKey = 'req:$reqId:info:$status';
      if (_isDialogOpenOrDismissed(notifKey)) return;
      if (mine && n['user_rejected'] != true) {
        final why = '${n['reject_reason'] ?? ''}'.trim();
        _show(
          'تم رفض طلبك',
          why.isEmpty
              ? 'رُفض طلبك بمبلغ $amount.'
              : 'رُفض طلبك بمبلغ $amount.\nالسبب: $why',
          notifKey: notifKey,
          seenKey: key,
        );
      } else if (helped) {
        final who = await _name(n['requester_id'] as String?);
        if (_uid != me || _isDialogOpenOrDismissed(notifKey)) return;
        _show(
          'تم رفض الطلب',
          'رُفض الطلب الذي قدّمته لـ $who بمبلغ $amount.',
          notifKey: notifKey,
          seenKey: key,
        );
      }
      return;
    }

    if (status == 'disbursed' && (mine || helped)) {
      if (!isPrefEnabled('req_receipt')) return;
      final notifKey = 'req:$reqId:receipt';
      if (_isDialogOpenOrDismissed(notifKey)) return;
      playAlert();
      _askReceipt(Map<String, dynamic>.from(n), helper: helped, seenKey: key);
      return;
    }

    if (status == 'disputed' && !mine) {
      if (can('approve_requests') || cashier) {
        if (!isPrefEnabled('req_review')) return;
        final notifKey = 'req:$reqId:disputed';
        if (_isDialogOpenOrDismissed(notifKey)) return;
        final who = await _name(n['requester_id'] as String?);
        if (_uid != me || _isDialogOpenOrDismissed(notifKey)) return;
        _show(
          'اعتراض على الاستلام',
          'أفاد $who بأنه لم يستلم مبلغ $amount. راجع الأمر من تبويب «المراجعة».',
          target: 'review',
          notifKey: notifKey,
          seenKey: key,
        );
      }
    }
  }

  BuildContext? get _ctx => navKey?.currentContext;

  void openTab(String tab) {
    if (tab == 'phones') {
      openPhones();
    } else if (tab == 'tasks' || tab == 'tasks_sched') {
      final nav = navKey?.currentState;
      if (nav == null) return;
      nav.popUntil((r) => r.isFirst);
      nav.push(MaterialPageRoute(
          builder: (_) => TasksSchedulePage(
                role: _role,
                initialTab: tab == 'tasks_sched' ? 1 : 2,
              )));
      notifyChanged();
      refreshTaskCounts();
    } else if (tab == 'unbooked') {
      final nav = navKey?.currentState;
      if (nav == null) return;
      nav.popUntil((r) => r.isFirst);
      nav.push(MaterialPageRoute(builder: (_) => const UnbookedPage()));
    } else if (tab == 'suggestions') {
      final nav = navKey?.currentState;
      if (nav == null) return;
      nav.popUntil((r) => r.isFirst);
      nav.push(MaterialPageRoute(builder: (_) => const SuggestionPage()));
    } else {
      _goto(tab);
    }
  }

  /// يفتح نقدية الجوالات (من إشعار قيد)
  void openPhones() {
    final nav = navKey?.currentState;
    if (nav == null) return;
    nav.popUntil((r) => r.isFirst);
    nav.push(MaterialPageRoute(builder: (_) => const PhonesCashPage()));
    notifyChanged();
  }

  /// إشعار واصل والتطبيق مفتوح (من Push)
  void showPushAlert(
    String title,
    String message, {
    bool phones = false,
    bool tasks = false,
    String? notifKey,
  }) {
    if (phones && !isPrefEnabled('phones_cash')) return;
    if (tasks && !isPrefEnabled('tasks')) return;
    final key = (notifKey != null && notifKey.trim().isNotEmpty)
        ? notifKey.trim()
        : (phones ? 'pc' : 'push:${title.hashCode}:${message.hashCode}');
    if (_isDialogOpenOrDismissed(key)) return;
    playAlert();
    notifyChanged();
    final ctx = _ctx;
    if (ctx == null) return;
    var closedRemotely = false;
    showDialog<void>(
      context: ctx,
      builder: (dctx) {
        _registerDialog(
          key,
          dctx,
          onRemoteClose: () => closedRemotely = true,
        );
        return AlertDialog(
          icon: const Icon(Icons.notifications_active,
              size: 40, color: Color(0xFF9A7818)),
          title: Text(title, textAlign: TextAlign.center),
          content: Text(message,
              textAlign: TextAlign.center,
              style: const TextStyle(height: 1.7, fontSize: 16)),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            if (phones || tasks)
              TextButton(
                onPressed: () {
                  Navigator.of(dctx).pop();
                  if (tasks) {
                    openTab('tasks');
                  } else {
                    openPhones();
                  }
                },
                child: const Text('فتح'),
              ),
            FilledButton(
              onPressed: () => Navigator.of(dctx).pop(),
              child: const Text('حسناً'),
            ),
          ],
        );
      },
    ).whenComplete(() {
      _openDialogs.remove(key);
      if (!closedRemotely) {
        unawaited(dismissEverywhere(
          key,
          tab: phones ? 'phones' : (tasks ? 'tasks' : null),
        ));
      }
    });
  }

  /// ينتقل إلى تبويب في إدارة المصروفات (بعد الضغط على «حسناً»)
  void _goto(String tab) {
    final nav = navKey?.currentState;
    if (nav == null) return;
    nav.popUntil((r) => r.isFirst);
    nav.push(MaterialPageRoute(
      builder: (_) => ExpensesHome(
        name: _myName,
        roleLabel: roleNames[_role] ?? _role,
        role: _role,
        initialTab: tab,
      ),
    ));
  }

  void _show(
    String title,
    String message, {
    String? target,
    String? notifKey,
    String? seenKey,
  }) {
    if (_isDialogOpenOrDismissed(notifKey)) return;
    playAlert();
    final ctx = _ctx;
    if (ctx == null) return;
    var closedRemotely = false;
    final reqId = _reqIdFromKey(notifKey);
    showDialog<void>(
      context: ctx,
      builder: (dctx) {
        _registerDialog(
          notifKey,
          dctx,
          onRemoteClose: () => closedRemotely = true,
        );
        return AlertDialog(
          icon: const Icon(Icons.notifications_active,
              size: 40, color: Color(0xFF9A7818)),
          title: Text(title, textAlign: TextAlign.center),
          content: Text(message,
              textAlign: TextAlign.center,
              style: const TextStyle(height: 1.7, fontSize: 16)),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            if (target != null)
              TextButton(
                onPressed: () {
                  Navigator.of(dctx).pop();
                  openTab(target);
                },
                child: const Text('فتح'),
              ),
            FilledButton(
              onPressed: () => Navigator.of(dctx).pop(),
              child: const Text('حسناً'),
            ),
          ],
        );
      },
    ).whenComplete(() {
      if (notifKey != null) _openDialogs.remove(notifKey);
      if (!closedRemotely && notifKey != null && notifKey.isNotEmpty) {
        unawaited(dismissEverywhere(
          notifKey,
          tab: target,
          requestId: reqId,
          seenKey: seenKey,
        ));
      }
    });
  }

  String? _reqIdFromKey(String? key) {
    if (key == null) return null;
    final parts = key.split(':');
    if (parts.length >= 2 && parts[0] == 'req' && parts[1].isNotEmpty) {
      return parts[1];
    }
    return null;
  }

  void _snack(String text, {bool error = false, String? snackKey}) {
    final ctx = _ctx;
    if (ctx == null) return;
    final messenger = ScaffoldMessenger.maybeOf(ctx);
    if (messenger == null) return;
    _activeSnackKey = snackKey;
    final ctl = messenger.showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: error ? const Color(0xFFB91C1C) : null,
    ));
    ctl.closed.whenComplete(() {
      if (_activeSnackKey == snackKey) _activeSnackKey = null;
    });
  }

  /// نافذة تأكيد الاستلام: تأكيد / لم أستلم. للمساعِد مهلة 30 ثانية.
  void _askReceipt(
    Map<String, dynamic> r, {
    required bool helper,
    String? seenKey,
  }) {
    final ctx = _ctx;
    if (ctx == null) return;
    final key = 'req:${r['id']}:receipt';
    if (_isDialogOpenOrDismissed(key)) return;
    showDialog<void>(
      context: ctx,
      barrierDismissible: !helper,
      builder: (dctx) {
        _registerDialog(key, dctx);
        return _ReceiptDialog(
          request: r,
          helper: helper,
          onResult: (res) async {
            if (res == null) return;
            await _answerReceipt(r, res, helper: helper, seenKey: seenKey);
          },
        );
      },
    ).whenComplete(() => _openDialogs.remove(key));
  }

  bool _isAlreadyHandled(PostgrestException e) {
    final m = e.message.toLowerCase();
    return m.contains('not disbursed') ||
        m.contains('not pending') ||
        m.contains('not approved') ||
        m.contains('not awaiting') ||
        m.contains('invalid request status') ||
        m.contains('already');
  }

  Future<void> _answerReceipt(
    Map<String, dynamic> r,
    String res, {
    required bool helper,
    String? seenKey,
  }) async {
    final reqId = '${r['id'] ?? ''}';
    final actKey = 'req:$reqId:receipt';
    if (_actingKeys.contains(actKey)) return;
    _actingKeys.add(actKey);
    try {
      if (res == 'timeout') {
        dismissLocally(actKey, seenKey: seenKey);
        _snack('انتهت المهلة. يؤكد صاحب الطلب الاستلام من حسابه الرسمي لاحقاً');
        return;
      }
      final received = res == 'yes';
      if (helper) {
        await supabase.rpc('helper_respond',
            params: {'p_id': r['id'], 'p_received': received});
      } else {
        await supabase.rpc(received ? 'confirm_receipt' : 'dispute_receipt',
            params: {'p_id': r['id']});
      }
      unawaited(dismissEverywhere(
        actKey,
        tab: 'request',
        requestId: reqId,
        seenKey: seenKey,
      ));
      _snack(received
          ? 'تم تأكيد الاستلام'
          : 'تم تسجيل اعتراضك وإبلاغ الإدارة');
    } on PostgrestException catch (e) {
      if (_isAlreadyHandled(e)) {
        unawaited(dismissEverywhere(
          actKey,
          tab: 'request',
          requestId: reqId,
          seenKey: seenKey,
        ));
        _snack('تم التعامل مع هذا الإشعار مسبقاً');
      } else {
        _snack(arabicError(e), error: true);
      }
    } catch (_) {
      _snack('تعذّر الاتصال. تحقق من الإنترنت وحاول مرة أخرى', error: true);
    } finally {
      _actingKeys.remove(actKey);
      notifyChanged();
    }
  }

  /// المبلغ المعدّل من الإدارة: قبول أو رفض
  void _askAmount(Map<String, dynamic> r, {String? seenKey}) {
    final key = 'req:${r['id']}:awaiting';
    if (_isDialogOpenOrDismissed(key)) return;
    playAlert();
    final ctx = _ctx;
    if (ctx == null) return;
    final reqId = '${r['id'] ?? ''}';
    final now = '${formatAmount(toNum(r['amount']))} ر.ي';
    final was = r['original_amount'] == null
        ? ''
        : '\n(المبلغ الذي طلبته: ${formatAmount(toNum(r['original_amount']))} ر.ي)';
    showDialog<void>(
      context: ctx,
      barrierDismissible: true,
      builder: (dctx) {
        _registerDialog(key, dctx);
        return AlertDialog(
          icon: const Icon(Icons.edit_note, size: 40, color: Color(0xFF9A3412)),
          title: const Text('تعديل على مبلغ طلبك', textAlign: TextAlign.center),
          content: Text('وافق المدير على مبلغ $now فقط.$was',
              textAlign: TextAlign.center,
              style: const TextStyle(height: 1.7, fontSize: 16)),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.of(dctx).pop();
                if (_actingKeys.contains(key)) return;
                _actingKeys.add(key);
                try {
                  final c = _ctx;
                  if (c != null) {
                    final ok = await answerModifiedAmount(c, r, false);
                    if (ok) {
                      unawaited(dismissEverywhere(
                        key,
                        tab: 'request',
                        requestId: reqId,
                        seenKey: seenKey,
                      ));
                    }
                  }
                } finally {
                  _actingKeys.remove(key);
                }
              },
              child: const Text('رفض',
                  style: TextStyle(color: Color(0xFFB91C1C))),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.of(dctx).pop();
                if (_actingKeys.contains(key)) return;
                _actingKeys.add(key);
                try {
                  final c = _ctx;
                  if (c != null) {
                    final ok = await answerModifiedAmount(c, r, true);
                    if (ok) {
                      unawaited(dismissEverywhere(
                        key,
                        tab: 'request',
                        requestId: reqId,
                        seenKey: seenKey,
                      ));
                    }
                  }
                } finally {
                  _actingKeys.remove(key);
                }
              },
              child: const Text('قبول'),
            ),
          ],
        );
      },
    ).whenComplete(() => _openDialogs.remove(key));
  }
}

class _ReceiptDialog extends StatefulWidget {
  final Map<String, dynamic> request;
  final bool helper;
  final Future<void> Function(String? result) onResult;
  const _ReceiptDialog({
    required this.request,
    required this.helper,
    required this.onResult,
  });

  @override
  State<_ReceiptDialog> createState() => _ReceiptDialogState();
}

class _ReceiptDialogState extends State<_ReceiptDialog> {
  static const _limit = 30;
  int _left = _limit;
  Timer? _timer;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    if (widget.helper) {
      _timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        if (_left <= 1) {
          _finish('timeout');
        } else {
          setState(() => _left--);
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _finish(String res) {
    if (_done) return;
    _done = true;
    _timer?.cancel();
    Navigator.of(context).pop();
    widget.onResult(res);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final deposit = r['kind'] == 'deposit';
    final amount = '${formatAmount(toNum(r['amount']))} ر.ي';
    final msg = deposit
        ? 'تم إيداع $amount على ${r['wallet']}.\nهل وصل المبلغ؟'
        : 'تم صرف $amount.\nهل استلمتَ المبلغ؟';
    return AlertDialog(
      icon: const Icon(Icons.payments_outlined,
          size: 40, color: Color(0xFF5B21B6)),
      title: Text(deposit ? 'تم الإيداع' : 'تم صرف المبلغ',
          textAlign: TextAlign.center),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(msg,
              textAlign: TextAlign.center,
              style: const TextStyle(height: 1.7, fontSize: 16)),
          if (widget.helper) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: _left / _limit,
                minHeight: 6,
                color: const Color(0xFF9A7818),
                backgroundColor: const Color(0xFFE5E7EB),
              ),
            ),
            const SizedBox(height: 6),
            Text('المتبقي $_left ثانية',
                style: const TextStyle(color: Color(0xFF6B7280), fontSize: 12)),
          ],
        ],
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        OutlinedButton(
          style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFB91C1C)),
          onPressed: () => _finish('no'),
          child: const Text('لم أستلم'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF5B21B6),
              foregroundColor: Colors.white),
          onPressed: () => _finish('yes'),
          child: Text(deposit ? 'أؤكد الوصول' : 'أؤكد الاستلام'),
        ),
      ],
    );
  }
}
