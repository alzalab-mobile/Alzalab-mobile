import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'notify_service.dart';

/// نظام تحديث التطبيق: يقارن رقم البناء الحالي بآخر إصدار منشور في Supabase.
class UpdateService {
  static bool _checkedThisRun = false;

  /// عند البناء بخيار split-per-abi يضيف أندرويد 1000/2000/4000 إلى رقم البناء
  /// حسب نوع المعالج، فنأخذ الباقي على 1000 للحصول على الرقم الأصلي في pubspec.
  static int cleanBuild(String raw) => (int.tryParse(raw) ?? 0) % 1000;

  /// يرجع (الإصدار الحالي، رقم البناء) للتطبيق المثبت.
  static Future<PackageInfo> info() => PackageInfo.fromPlatform();

  /// [manual]: عند الضغط اليدوي يعرض رسالة «أنت على آخر إصدار».
  static Future<void> check(BuildContext origin, {bool manual = false}) async {
    // السياق الأصلي قد يُغلق (مثل القائمة الجانبية)، لذلك نستخدم سياق المتنقّل الرئيسي.
    BuildContext get() =>
        NotifyService.instance.navKey?.currentState?.overlay?.context ?? origin;
    final context = get();
    if (!manual && _checkedThisRun) return;
    _checkedThisRun = true;
    try {
      final pi = await PackageInfo.fromPlatform();
      final cur = cleanBuild(pi.buildNumber);
      final res = await Supabase.instance.client.rpc('app_latest');
      final list = (res as List);
      if (list.isEmpty) {
        if (manual && context.mounted) _toast(context, 'لا توجد إصدارات منشورة');
        return;
      }
      final r = Map<String, dynamic>.from(list.first as Map);
      final latest = (r['r_build'] as num).toInt();
      if (latest <= cur) {
        if (manual && context.mounted) {
          _toast(context, 'أنت على آخر إصدار (${pi.version})');
        }
        return;
      }
      if (!context.mounted) return;
      await _dialog(context, r, pi.version);
    } catch (e) {
      debugPrint('update check failed: $e');
      if (manual && context.mounted) {
        _toast(context, 'تعذّر التحقق من التحديث. تأكد من الاتصال بالإنترنت');
      }
    }
  }

  static void _toast(BuildContext c, String m) =>
      ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

  static Future<void> _dialog(
      BuildContext context, Map<String, dynamic> r, String curVersion) {
    final force = r['r_force'] == true;
    final notes = '${r['r_notes'] ?? ''}'.trim();
    return showDialog<void>(
      context: context,
      barrierDismissible: !force,
      builder: (ctx) => PopScope(
        canPop: !force,
        child: AlertDialog(
          title: Row(children: const [
            Icon(Icons.system_update, color: Color(0xFFB8860B)),
            SizedBox(width: 8),
            Text('يتوفر تحديث جديد'),
          ]),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('الإصدار الجديد: ${r['r_version']}\nإصدارك الحالي: $curVersion',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                if (notes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text('ما الجديد:',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(notes),
                ],
                const SizedBox(height: 10),
                const Text(
                    'بعد التنزيل افتح الملف واضغط «تثبيت». إن طلب الهاتف السماح بالتثبيت من هذا المتصفح فوافق.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF5B6572))),
                if (force) ...[
                  const SizedBox(height: 8),
                  const Text('هذا التحديث إلزامي للاستمرار في استخدام التطبيق.',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFB91C1C))),
                ],
              ],
            ),
          ),
          actions: [
            if (!force)
              TextButton(
                  onPressed: () => Navigator.pop(ctx), child: const Text('لاحقاً')),
            FilledButton.icon(
              icon: const Icon(Icons.download),
              label: const Text('تحديث الآن'),
              onPressed: () async {
                final url = '${r['r_url']}';
                var ok = false;
                try {
                  ok = await launchUrl(Uri.parse(url),
                      mode: LaunchMode.externalApplication);
                } catch (e) {
                  debugPrint('launchUrl failed: $e');
                }
                if (!ok) {
                  // تعذّر فتح المتصفح: ننسخ الرابط ليلصقه المستخدم في المتصفح
                  await Clipboard.setData(ClipboardData(text: url));
                  if (ctx.mounted) {
                    await showDialog<void>(
                      context: ctx,
                      builder: (c2) => AlertDialog(
                        title: const Text('انسخ الرابط في المتصفح'),
                        content: SelectableText(
                            'تعذّر فتح الرابط تلقائيًا. تم نسخه، افتح المتصفح والصقه:\n\n$url'),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(c2),
                              child: const Text('حسنًا'))
                        ],
                      ),
                    );
                  }
                  return;
                }
                if (!force && ctx.mounted) Navigator.pop(ctx);
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// يلفّ الصفحة الرئيسية ويفحص التحديث مرة واحدة عند فتح التطبيق.
class UpdateGate extends StatefulWidget {
  final Widget child;
  const UpdateGate({super.key, required this.child});
  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) UpdateService.check(context);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
