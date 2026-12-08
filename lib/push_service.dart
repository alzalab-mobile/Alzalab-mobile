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
  String? _token;
  bool _ready = false;
  StreamSubscription? _s1, _s2, _s3;

  static const _channel = AndroidNotificationChannel(
    'alzalab_alerts',
    'تنبيهات الزلب',
    description: 'تنبيهات الطلبات والعمليات',
    importance: Importance.high,
  );

  static Future<void> cancelByData(Map<String, dynamic> data,
      {FlutterLocalNotificationsPlugin? plugin}) async {
    final key = '${data['notif_key'] ?? ''}'.trim();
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
          await cancelByData(m.data, plugin: _local);
          NotifyService.instance.dismissDialogFor(m.data);
          notifyChanged();
          refreshMsgCounts();
          return;
        }
        final prefKey = '${m.data['pref_key'] ?? ''}';
        if (prefKey.isNotEmpty &&
            !NotifyService.instance.isPrefEnabled(prefKey)) {
          return;
        }
        if ('${m.data['tab']}' == 'phones') {
          NotifyService.instance.showPushAlert(
            m.notification?.title ?? 'نقدية الجوالات',
            m.notification?.body ?? '',
            phones: true,
            notifKey: '${m.data['notif_key'] ?? ''}',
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
    if (tab.isNotEmpty) NotifyService.instance.openTab(tab);
  }

  void dispose() {
    _s1?.cancel();
    _s2?.cancel();
    _s3?.cancel();
  }
}
