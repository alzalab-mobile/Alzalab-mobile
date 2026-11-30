import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'notify_service.dart';

/// معالج الرسائل والتطبيق مغلق (يجب أن يكون دالة عليا)
@pragma('vm:entry-point')
Future<void> pushBackgroundHandler(RemoteMessage m) async {
  await Firebase.initializeApp();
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
      // الضغط على الإشعار والتطبيق في الخلفية
      _s1 = FirebaseMessaging.onMessageOpenedApp.listen(_open);
      // الضغط على الإشعار والتطبيق كان مغلقاً
      final first = await fm.getInitialMessage();
      if (first != null) {
        Future.delayed(const Duration(seconds: 2), () => _open(first));
      }
      _s3 = FirebaseMessaging.onMessage.listen((m) {
        // التطبيق مفتوح: نعرض تنبيهاً داخلياً لإشعارات نقدية الجوالات فقط
        // (بقية الإشعارات تعرضها خدمة الوقت الحقيقي الحالية)
        if ('${m.data['tab']}' == 'phones') {
          NotifyService.instance.showPushAlert(
              m.notification?.title ?? 'نقدية الجوالات',
              m.notification?.body ?? '',
              phones: true);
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
