import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app_state.dart';
import 'notify_service.dart';

/// معالج الرسائل والتطبيق مغلق أو في الخلفية (يجب أن يكون دالة عليا)
@pragma('vm:entry-point')
Future<void> pushBackgroundHandler(RemoteMessage m) async {
  await Firebase.initializeApp();
  if ('${m.data['action']}' == 'dismiss') {
    await PushService.cancelByData(m.data);
  }
}

class PushService {
  PushService._();
  static final instance = PushService._();

  final _local = FlutterLocalNotificationsPlugin();
  final Set<String> _seenMsgIds = {};
  String? _token;
  bool _ready = false;
  StreamSubscription? _s1, _s2, _s3;

  static const _channel = AndroidNotificationChannel(
    'alzalab_alerts',
    'تنبيهات الزلب',
    description: 'تنبيهات الطلبات والعمليات',
    importance: Importance.high,
  );

  static String deriveNotifKey(Map<String, dynamic> data) {
    final direct = '${data['notif_key'] ?? ''}'.trim();
    if (direct.isNotEmpty) return direct;
    final tab = '${data['tab'] ?? ''}'.trim();
    final reqId = '${data['request_id'] ?? ''}'.trim();
    final code = '${data['code'] ?? ''}'.trim();
    if (tab == 'phones' || code == 'pc_note') return 'pc';
    if (code == 'msg_general') return 'msg:general';
    if (code == 'msg_private') return 'msg:private';
    if (code == 'task_reminder' && reqId.isNotEmpty) return 'task_rem:$reqId';
    if ((code == 'task_directive_new' ||
            code == 'task_directive_status' ||
            code == 'task_directive_reply') &&
        reqId.isNotEmpty) {
      return 'task_dir:$reqId';
    }
    if (reqId.isNotEmpty) {
      switch (code) {
        case 'review_new':
          return 'req:$reqId:review';
        case 'disputed':
          return 'req:$reqId:disputed';
        case 'awaiting_amount':
          return 'req:$reqId:awaiting';
        case 'ready_deposit':
        case 'ready_cash':
          return 'req:$reqId:disburse';
        case 'disbursed':
        case 'disbursed_helper':
          return 'req:$reqId:receipt';
        default:
          return 'req:$reqId:info';
      }
    }
    return '';
  }

  static Future<void> cancelByData(Map<String, dynamic> data,
      {FlutterLocalNotificationsPlugin? plugin}) async {
    final key = deriveNotifKey(data);
    if (key.isEmpty) return;
    try {
      final local = plugin ?? FlutterLocalNotificationsPlugin();
      if (plugin == null) {
        await local.initialize(
          settings: const InitializationSettings(
              android: AndroidInitializationSettings('@mipmap/ic_launcher')),
        );
      }
      await local.cancel(id: 0, tag: key);
      final android = local.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        final active = await android.getActiveNotifications();
        for (final n in active) {
          final t = n.tag ?? '';
          if (t.isNotEmpty && (t == key || t.startsWith('$key:'))) {
            if (n.id != null) {
              await local.cancel(id: n.id!, tag: t);
            }
          }
        }
      }
    } catch (e) {
      debugPrint('cancelByData failed: $e');
    }
  }

  /// بث إشارة إخفاء إلى بقية أجهزة نفس الحساب (مثل قراءة الرسائل العامة).
  Future<void> dismissEverywhere(String notifKey,
      {String? tab, String? requestId}) async {
    await cancelByData({'notif_key': notifKey}, plugin: _local);
    try {
      await Supabase.instance.client.rpc('dismiss_notification_sync', params: {
        'p_notif_key': notifKey,
        'p_tab': tab,
        'p_request_id': requestId,
      });
    } catch (_) {}
  }

  Future<void> init() async {
    if (_ready) return;
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(pushBackgroundHandler);
      final fm = FirebaseMessaging.instance;
      await fm.requestPermission();
      final android = _local.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(_channel);
      await android?.requestNotificationsPermission();
      await _local.initialize(
        settings: const InitializationSettings(
            android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      );
      _s1 = FirebaseMessaging.onMessageOpenedApp.listen(_open);
      final first = await fm.getInitialMessage();
      if (first != null) {
        Future.delayed(const Duration(seconds: 2), () => _open(first));
      }
      _s3 = FirebaseMessaging.onMessage.listen((m) async {
        if ('${m.data['action']}' == 'dismiss') {
          final key = deriveNotifKey(m.data);
          await cancelByData(m.data, plugin: _local);
          if (key.isNotEmpty) {
            NotifyService.instance.dismissLocally(key);
          } else {
            NotifyService.instance.dismissDialogFor(m.data);
          }
          notifyChanged();
          refreshMsgCounts();
          return;
        }
        final prefKey = '${m.data['pref_key'] ?? ''}';
        if (prefKey.isNotEmpty &&
            !NotifyService.instance.isPrefEnabled(prefKey)) {
          return;
        }
        final msgId = m.messageId;
        if (msgId != null && msgId.isNotEmpty && !_seenMsgIds.add(msgId)) {
          return;
        }
        final nKey = deriveNotifKey(m.data);
        if (nKey.isNotEmpty && NotifyService.instance.isDismissed(nKey)) {
          return;
        }
        if ('${m.data['tab']}' == 'phones') {
          NotifyService.instance.showPushAlert(
            m.notification?.title ?? 'نقدية الجوالات',
            m.notification?.body ?? '',
            phones: true,
            notifKey: nKey,
          );
        } else if ('${m.data['tab']}' == 'tasks') {
          refreshTaskCounts();
          notifyChanged();
          NotifyService.instance.showPushAlert(
            m.notification?.title ?? 'جدولة المهام',
            m.notification?.body ?? '',
            tasks: true,
            notifKey: nKey,
          );
        }
      });
      _s2 = fm.onTokenRefresh.listen(_register);
      _ready = true;
    } catch (e) {
      debugPrint('push init failed: $e');
    }
  }

  /// يُستدعى بعد تسجيل الدخول
  Future<void> register() async {
    await init();
    if (!_ready) return;
    try {
      final t = await FirebaseMessaging.instance.getToken();
      if (t != null) await _register(t);
    } catch (e) {
      debugPrint('push register failed: $e');
    }
  }

  Future<void> _register(String t) async {
    _token = t;
    try {
      await Supabase.instance.client
          .rpc('register_device_token', params: {'p_token': t});
    } catch (e) {
      debugPrint('register_device_token failed: $e');
    }
  }

  /// يُستدعى قبل تسجيل الخروج
  Future<void> unregister() async {
    final t = _token;
    if (t == null) return;
    try {
      await Supabase.instance.client
          .rpc('unregister_device_token', params: {'p_token': t});
    } catch (_) {}
  }

  void _open(RemoteMessage m) {
    final tab = '${m.data['tab'] ?? ''}';
    final reqId = '${m.data['request_id'] ?? ''}'.trim();
    final nKey = deriveNotifKey(m.data);
    if (nKey.isNotEmpty) {
      NotifyService.instance.dismissEverywhere(
        nKey,
        tab: tab.isEmpty ? null : tab,
        requestId: reqId.isEmpty ? null : reqId,
      );
    }
    if (tab.isNotEmpty) NotifyService.instance.openTab(tab);
  }

  void dispose() {
    _s1?.cancel();
    _s2?.cancel();
    _s3?.cancel();
  }
}
