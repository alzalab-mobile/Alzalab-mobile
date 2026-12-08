import 'dart:async';
import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'alert_sound.dart';
import 'app_state.dart';
import 'main.dart' show supabase, roleNames;
import 'expenses_home.dart';
import 'ops_actions.dart';
import 'phones_cash_page.dart';
import 'suggestions_page.dart';
import 'unbooked_entries.dart';
import 'utils.dart';

/// يستمع لتغيّرات الطلبات لحظياً، فيحدّث الشاشات ويُظهر تنبيهاً بصوت ونافذة مع دعم تفضيلات الإشعارات وإغلاق النوافذ المتزامن.
class NotifyService {
  NotifyService._();
  static final NotifyService instance = NotifyService._();

  GlobalKey<NavigatorState>? navKey;
  RealtimeChannel? _channel;
  RealtimeChannel? _msgChannel;
  String? _uid;
  String _role = '';
  String _myName = '';
  final Set<String> _seen = {};
  final AudioPlayer _player = AudioPlayer();

  final Map<String, bool> _prefs = {};
  final Map<String, VoidCallback> _openDialogs = {};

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

  void dismissDialogFor(Map<String, dynamic> data) {
    final key = '${data['notif_key'] ?? ''}'.trim();
    if (key.isEmpty) return;
    final matches = _openDialogs.keys
        .where((k) => k == key || k.startsWith('$key:'))
        .toList();
    for (final k in matches) {
      _openDialogs.remove(k)?.call();
    }
  }

  void _registerDialog(String? key, BuildContext dctx) {
    if (key == null || key.isEmpty) return;
    _openDialogs[key] = () {
      if (dctx.mounted) {
        Navigator.of(dctx, rootNavigator: true).maybePop();
      }
    };
  }

  void start(String uid, String role, {String name = ''}) {
    _role = role;
    _myName = name;
    if (_uid == uid && _channel != null) return;
    stop();
    _uid = uid;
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
  }

  /// رسالة جديدة: صوت + تحديث العدّاد + إشعار صغير
  Future<void> _onMessage(PostgresChangePayload p) async {
    notifyChanged();
    refreshMsgCounts();
    if (p.eventType != PostgresChangeEvent.insert) return;
    final n = p.newRecord;
    if (n.isEmpty || n['deleted_at'] != null) return;
    if (n['sender_id'] == _uid) return;
    final who = '${n['sender_name'] ?? ''}'.trim();
    final general = n['is_general'] == true;
    final prefKey = general ? 'msg_general' : 'msg_private';
    if (!isPrefEnabled(prefKey)) return;
    playAlert();
    _snack(general
        ? 'رسالة عامة جديدة${who.isEmpty ? '' : ' من $who'}'
        : 'رسالة خاصة جديدة${who.isEmpty ? '' : ' من $who'}');
  }

  void stop() {
    final m = _msgChannel;
    _msgChannel = null;
    if (m != null) {
      supabase.removeChannel(m);
    }
    final c = _channel;
    _channel = null;
    _uid = null;
    _seen.clear();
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
    final status = '${n['status']}';
    final oldStatus = p.oldRecord['status'];

    // إغلاق النوافذ المفتوحة على هذا الجهاز عند تغيّر الحالة أو الحذف من جهاز آخر
    if (oldStatus != null && '$oldStatus' != status) {
      if (oldStatus == 'pending' || oldStatus == 'disputed') {
        dismissDialogFor({'notif_key': 'req:$reqId:review'});
      } else if (oldStatus == 'awaiting_user') {
        dismissDialogFor({'notif_key': 'req:$reqId:awaiting'});
      } else if (oldStatus == 'approved') {
        dismissDialogFor({'notif_key': 'req:$reqId:disburse'});
      } else if (oldStatus == 'disbursed') {
        dismissDialogFor({'notif_key': 'req:$reqId:receipt'});
      }
    }
    if (n['deleted_at'] != null) {
      dismissDialogFor({'notif_key': 'req:$reqId'});
      return;
    }

    final isInsert = p.eventType == PostgresChangeEvent.insert;
    if (!isInsert && oldStatus != null && '$oldStatus' == status) return;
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
      final who = await _name(n['requester_id'] as String?);
      _show('طلب جديد للمراجعة',
          n['approver_id'] == me
              ? 'وجّه إليك $who طلباً بمبلغ $amount للاعتماد.'
              : 'قدّم $who طلباً بمبلغ $amount. راجعه واعتمده.',
          target: 'review',
          notifKey: 'req:$reqId:review');
      return;
    }

    if (status == 'awaiting_user' && mine) {
      if (!isPrefEnabled('req_status')) return;
      _askAmount(Map<String, dynamic>.from(n));
      return;
    }

    if (status == 'approved') {
      if (helped) {
        if (!isPrefEnabled('req_status')) return;
        final who = await _name(n['requester_id'] as String?);
        _show('تم قبول الطلب', 'اعتُمد الطلب الذي قدّمته لـ $who بمبلغ $amount.',
            notifKey: 'req:$reqId:info');
        return;
      }
      if (mine && !isInsert) {
        if (!isPrefEnabled('req_status')) return;
        if (kind == 'deposit') {
          _show('تم قبول طلبك',
              'تم قبول طلب الإيداع بمبلغ $amount على $wallet. سيتم الإيداع قريباً.',
              notifKey: 'req:$reqId:info');
        } else if (cashier) {
          _show('تم قبول طلبك',
              'تم قبول طلبك في سحب مبلغ $amount. نفّذ صرفه من تبويب «الصرف».',
              notifKey: 'req:$reqId:info');
        } else {
          _show('تم قبول طلبك',
              'تم قبول طلبك في سحب مبلغ $amount.\nاذهب لاستلامه من أمين الصندوق.',
              notifKey: 'req:$reqId:info');
        }
        return;
      }
      if (!mine) {
        if (!isPrefEnabled('req_disburse')) return;
        if (kind == 'deposit' && can('execute_deposit')) {
          final who = await _name(n['requester_id'] as String?);
          _show('طلب إيداع جاهز',
              'اعتُمد إيداع $amount لـ $who على $wallet. نفّذه من تبويب «الصرف».',
              target: 'disburse',
              notifKey: 'req:$reqId:disburse');
        } else if (kind != 'deposit' && can('disburse_cash')) {
          final who = await _name(n['requester_id'] as String?);
          _show('طلب جاهز للصرف', 'اعتُمد طلب $who بمبلغ $amount. جاهز للصرف.',
              target: 'disburse',
              notifKey: 'req:$reqId:disburse');
        }
      }
      return;
    }

    if (status == 'rejected') {
      if (!isPrefEnabled('req_status')) return;
      if (mine && n['user_rejected'] != true) {
        final why = '${n['reject_reason'] ?? ''}'.trim();
        _show('تم رفض طلبك',
            why.isEmpty ? 'رُفض طلبك بمبلغ $amount.' : 'رُفض طلبك بمبلغ $amount.\nالسبب: $why',
            notifKey: 'req:$reqId:info');
      } else if (helped) {
        final who = await _name(n['requester_id'] as String?);
        _show('تم رفض الطلب', 'رُفض الطلب الذي قدّمته لـ $who بمبلغ $amount.',
            notifKey: 'req:$reqId:info');
      }
      return;
    }

    if (status == 'disbursed' && (mine || helped)) {
      if (!isPrefEnabled('req_receipt')) return;
      playAlert();
      _askReceipt(Map<String, dynamic>.from(n), helper: helped);
      return;
    }

    if (status == 'disputed' && !mine) {
      if (can('approve_requests') || cashier) {
        if (!isPrefEnabled('req_review')) return;
        final who = await _name(n['requester_id'] as String?);
        _show('اعتراض على الاستلام',
            'أفاد $who بأنه لم يستلم مبلغ $amount. راجع الأمر من تبويب «المراجعة».',
            target: 'review',
            notifKey: 'req:$reqId:review');
      }
    }
  }

  BuildContext? get _ctx => navKey?.currentContext;

  void openTab(String tab) {
    if (tab == 'phones') {
      openPhones();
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
  void showPushAlert(String title, String message,
      {bool phones = false, String? notifKey}) {
    if (phones && !isPrefEnabled('phones_cash')) return;
    playAlert();
    notifyChanged();
    final ctx = _ctx;
    if (ctx == null) return;
    showDialog<void>(
      context: ctx,
      builder: (dctx) {
        _registerDialog(notifKey, dctx);
        return AlertDialog(
          icon: const Icon(Icons.notifications_active,
              size: 40, color: Color(0xFF9A7818)),
          title: Text(title, textAlign: TextAlign.center),
          content: Text(message,
              textAlign: TextAlign.center,
              style: const TextStyle(height: 1.7, fontSize: 16)),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            if (phones)
              TextButton(
                onPressed: () {
                  Navigator.of(dctx).pop();
                  openPhones();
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

  void _show(String title, String message, {String? target, String? notifKey}) {
    playAlert();
    final ctx = _ctx;
    if (ctx == null) return;
    showDialog<void>(
      context: ctx,
      builder: (dctx) {
        _registerDialog(notifKey, dctx);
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
                  _goto(target);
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
    });
  }

  void _snack(String text, {bool error = false}) {
    final ctx = _ctx;
    if (ctx == null) return;
    ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: error ? const Color(0xFFB91C1C) : null,
    ));
  }

  /// نافذة تأكيد الاستلام: تأكيد / لم أستلم. للمساعِد مهلة 30 ثانية.
  void _askReceipt(Map<String, dynamic> r, {required bool helper}) {
    final ctx = _ctx;
    if (ctx == null) return;
    final key = 'req:${r['id']}:receipt';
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
            await _answerReceipt(r, res, helper: helper);
          },
        );
      },
    ).whenComplete(() => _openDialogs.remove(key));
  }

  Future<void> _answerReceipt(Map<String, dynamic> r, String res,
      {required bool helper}) async {
    try {
      if (res == 'timeout') {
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
      _snack(received
          ? 'تم تأكيد الاستلام'
          : 'تم تسجيل اعتراضك وإبلاغ الإدارة');
    } on PostgrestException catch (e) {
      _snack(arabicError(e), error: true);
    } catch (_) {
      _snack('تعذّر الاتصال. تحقق من الإنترنت وحاول مرة أخرى', error: true);
    }
    notifyChanged();
  }

  /// المبلغ المعدّل من الإدارة: قبول أو رفض
  void _askAmount(Map<String, dynamic> r) {
    playAlert();
    final ctx = _ctx;
    if (ctx == null) return;
    final key = 'req:${r['id']}:awaiting';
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
                final c = _ctx;
                if (c != null) await answerModifiedAmount(c, r, false);
              },
              child: const Text('رفض',
                  style: TextStyle(color: Color(0xFFB91C1C))),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.of(dctx).pop();
                final c = _ctx;
                if (c != null) await answerModifiedAmount(c, r, true);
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
