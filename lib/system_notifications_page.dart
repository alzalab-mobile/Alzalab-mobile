import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'notify_service.dart';
import 'utils.dart';

class NotifOption {
  final String key;
  final String group;
  final String title;
  final String subtitle;
  final IconData icon;
  const NotifOption({
    required this.key,
    required this.group,
    required this.title,
    required this.subtitle,
    required this.icon,
  });
}

const systemNotifOptions = <NotifOption>[
  NotifOption(
    key: 'req_review',
    group: 'الطلبات والصرف',
    title: 'طلبات بانتظار المراجعة والاعتماد',
    subtitle: 'إشعار عند تقديم طلب جديد أو تسجيل اعتراض على الاستلام',
    icon: Icons.fact_check_outlined,
  ),
  NotifOption(
    key: 'req_status',
    group: 'الطلبات والصرف',
    title: 'تحديثات حالة طلباتك',
    subtitle: 'القبول، الرفض، أو تعديل مبلغ الطلب',
    icon: Icons.assignment_turned_in_outlined,
  ),
  NotifOption(
    key: 'req_disburse',
    group: 'الطلبات والصرف',
    title: 'طلبات جاهزة للصرف وسندات الصرف',
    subtitle: 'تنبيهات أمين الصندوق ومنفّذ الإيداعات',
    icon: Icons.payments_outlined,
  ),
  NotifOption(
    key: 'req_receipt',
    group: 'الطلبات والصرف',
    title: 'إشعارات الصرف وتأكيد الاستلام',
    subtitle: 'تنبيه عند صرف المبلغ أو إيداعه لتأكيد الاستلام',
    icon: Icons.mark_chat_read_outlined,
  ),
  NotifOption(
    key: 'msg_general',
    group: 'الرسائل',
    title: 'الرسائل العامة',
    subtitle: 'الرسائل الموجهة للجميع في شاشة الرسائل',
    icon: Icons.campaign_outlined,
  ),
  NotifOption(
    key: 'msg_private',
    group: 'الرسائل',
    title: 'الرسائل الخاصة',
    subtitle: 'المحادثات المباشرة بين المستخدمين',
    icon: Icons.chat_bubble_outline,
  ),
  NotifOption(
    key: 'phones_cash',
    group: 'الأقسام والحسابات',
    title: 'نقدية الجوالات',
    subtitle: 'إشعارات إضافة أو تعديل أو حذف قيود الحسابات المرتبطة بك',
    icon: Icons.phone_android_outlined,
  ),
  NotifOption(
    key: 'periodic',
    group: 'الأقسام والحسابات',
    title: 'المصروفات الدورية',
    subtitle: 'إشعارات صرف المصروفات الدورية أو الاعتراض عليها',
    icon: Icons.event_repeat_outlined,
  ),
  NotifOption(
    key: 'staff_entries',
    group: 'الأقسام والحسابات',
    title: 'قيود الموظفين والرواتب',
    subtitle: 'الإضافي، الخصم، أقساط السلف، وإثبات الراتب',
    icon: Icons.badge_outlined,
  ),
  NotifOption(
    key: 'unbooked',
    group: 'الأقسام والحسابات',
    title: 'فواتير المردود غير المقيّدة',
    subtitle: 'تنبيه عند اعتماد مردود مشتريات يحتاج قيداً محاسبياً',
    icon: Icons.receipt_long_outlined,
  ),
  NotifOption(
    key: 'suggestions',
    group: 'الأقسام والحسابات',
    title: 'ردود الاقتراحات',
    subtitle: 'تنبيه عند رد الإدارة على أحد اقتراحاتك',
    icon: Icons.lightbulb_outline,
  ),
  NotifOption(
    key: 'registrations',
    group: 'الأقسام والحسابات',
    title: 'طلبات التسجيل الجديدة',
    subtitle: 'تنبيه عند وجود طلب انضمام مستخدم جديد',
    icon: Icons.person_add_alt_1_outlined,
  ),
  NotifOption(
    key: 'tasks',
    group: 'الأقسام والحسابات',
    title: 'جدولة المهام والتوجيهات',
    subtitle: 'تنبيهات المهام المجدولة وتوجيهات الإدارة وردودها',
    icon: Icons.task_alt_outlined,
  ),
];

/// جسم شاشة إشعارات النظام (يُستخدم داخل بيانات النظام أو كشاشة مستقلة).
class SystemNotificationsBody extends StatefulWidget {
  const SystemNotificationsBody({super.key});

  @override
  State<SystemNotificationsBody> createState() =>
      _SystemNotificationsBodyState();
}

class _SystemNotificationsBodyState extends State<SystemNotificationsBody> {
  final _sb = Supabase.instance.client;
  final Map<String, bool> _prefs = {};
  final Set<String> _saving = {};
  bool _loading = true;
  Object? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final rows = await _sb.rpc('get_my_notif_prefs');
      _prefs.clear();
      if (rows is List) {
        for (final r in rows) {
          if (r is Map) {
            _prefs['${r['pref_key']}'] = r['enabled'] == true;
          }
        }
      }
      NotifyService.instance.setPrefsMap(_prefs);
    } catch (e) {
      _err = e;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _toggle(String key, bool val) async {
    final prev = _prefs[key] ?? true;
    setState(() {
      _prefs[key] = val;
      _saving.add(key);
    });
    NotifyService.instance.setLocalPref(key, val);
    try {
      await _sb.rpc('set_my_notif_pref', params: {
        'p_key': key,
        'p_enabled': val,
      });
    } catch (e) {
      if (mounted) {
        setState(() => _prefs[key] = prev);
        NotifyService.instance.setLocalPref(key, prev);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(arabicError(e)),
          backgroundColor: const Color(0xFFB91C1C),
        ));
      }
    } finally {
      if (mounted) setState(() => _saving.remove(key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<NotifOption>>{};
    for (final o in systemNotifOptions) {
      groups.putIfAbsent(o.group, () => []).add(o);
    }
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_err != null) {
      return LoadError(
        error: _err,
        what: 'تعذّر تحميل إعدادات الإشعارات',
        onRetry: _load,
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: const Color(0xFFFBF7E9),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: brandGold.withOpacity(0.5)),
            ),
            child: const Row(
              children: [
                Icon(Icons.notifications_active_outlined,
                    color: brandGoldDark, size: 22),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'تحكّم في نوع الإشعارات التي تصلك على هذا الحساب في جميع أجهزتك.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: brandDark,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (final entry in groups.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
              child: Text(
                entry.key,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF6B7280),
                ),
              ),
            ),
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < entry.value.length; i++) ...[
                    if (i > 0)
                      const Divider(height: 1, color: Color(0xFFF1F2F4)),
                    Builder(builder: (_) {
                      final o = entry.value[i];
                      final enabled = _prefs[o.key] ?? true;
                      final busy = _saving.contains(o.key);
                      return SwitchListTile(
                        secondary: Icon(o.icon,
                            color: enabled
                                ? brandGoldDark
                                : const Color(0xFF9CA3AF)),
                        title: Text(
                          o.title,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: brandDark,
                          ),
                        ),
                        subtitle: Text(
                          o.subtitle,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                        value: enabled,
                        activeColor: brandGoldDark,
                        onChanged: busy ? null : (v) => _toggle(o.key, v),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class SystemNotificationsPage extends StatelessWidget {
  const SystemNotificationsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(title: const Text('إشعارات النظام')),
      body: const SystemNotificationsBody(),
    );
  }
}
