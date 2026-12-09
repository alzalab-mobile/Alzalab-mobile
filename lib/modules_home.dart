import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'update_service.dart';

import 'app_state.dart';
import 'brand.dart';
import 'employees_hub.dart';
import 'expenses_home.dart';
import 'logo_data.dart';
import 'phones_cash_page.dart';
import 'purchases_page.dart';
import 'requests_page.dart';
import 'returns_page.dart';
import 'tasks_schedule_page.dart';
import 'utils.dart';
import 'summary_card.dart';

class _Module {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool enabled;
  const _Module(this.title, this.subtitle, this.icon, {this.enabled = false});
}

const _expenses = _Module(
  'إدارة المصروفات',
  'الطلبات والمراجعة والصرف والكشوف',
  Icons.account_balance_wallet_outlined,
  enabled: true,
);

const _phones = _Module(
  'نقدية الجوالات',
  'الحسابات والأرصدة: مدين ودائن (له وعليه)',
  Icons.phone_android,
  enabled: true,
);

const _returns = _Module(
  'مرتجعات الموردين',
  'تقارير العيوب والأعطال وإرفاقها مع الصنف للمورد',
  Icons.assignment_return_outlined,
  enabled: true,
);

const _staffMod = _Module(
  'إدارة الموظفين',
  'المستخدمون والرواتب والقيود',
  Icons.groups_2_outlined,
  enabled: true,
);

const _tasksMod = _Module(
  'جدولة المهام',
  'المهام اليومية والمجدولة والتوجيهات',
  Icons.task_alt_outlined,
  enabled: true,
);

const _soon = <_Module>[
  _Module('إدارة المشتريات', 'طلبات الموردين', Icons.shopping_cart_outlined),
  _Module('إدارة الصيانة', 'استلام وتسليم الأجهزة', Icons.settings_outlined),
];

class ModulesHome extends StatelessWidget {
  final String name;
  final String roleLabel;
  final String role;
  const ModulesHome({
    super.key,
    required this.name,
    required this.roleLabel,
    required this.role,
  });

  void _open(BuildContext context) {
    Navigator.of(context)
        .push(
      MaterialPageRoute(
        builder: (_) =>
            ExpensesHome(name: name, roleLabel: roleLabel, role: role),
      ),
    )
        .then((_) => notifyChanged());
  }

  Future<void> _openModule(BuildContext context, _Module m) async {
    if (m.title == 'إدارة المشتريات' && can('purchases_view')) {
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const PurchasesHome()));
      notifyChanged();
      return;
    }
    if (m.title == _staffMod.title && canOpenEmployeesHub()) {
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => EmployeesHubPage(role: role)));
      notifyChanged();
      return;
    }
    if (m.title == _tasksMod.title && can('tasks_view')) {
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => TasksSchedulePage(role: role)));
      notifyChanged();
      refreshTaskCounts();
      return;
    }
    _soonToast(context, m);
  }

  void _soonToast(BuildContext context, _Module m) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${m.title} قيد التطوير وسيُطلق قريباً')));
  }

  @override
  Widget build(BuildContext context) {
    return UpdateGate(child: LayoutBuilder(
      builder: (context, c) {
        final columns = c.maxWidth > 900 ? 4 : (c.maxWidth > 600 ? 3 : 2);
        return RefreshIndicator(
          color: brandDark,
          onRefresh: () async {
            notifyChanged();
            await Future<void>.delayed(const Duration(milliseconds: 900));
          },
          child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            SummaryCard(role: role, name: name, roleLabel: roleLabel),
            const SizedBox(height: 12),
            _quickActions(context),
            const SizedBox(height: 18),
            Row(
              children: [
                const Expanded(
                  child: Text('الأقسام الإدارية',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: brandDark)),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFF1F2F4)),
                  ),
                  child: Text(
                      '${1 + (can('phones_cash') ? 1 : 0) + (can('returns_view') ? 1 : 0) + (can('purchases_view') ? 1 : 0) + (canOpenEmployeesHub() ? 1 : 0) + (can('tasks_view') ? 1 : 0)} مفعّل من ${_soon.length + 5}',
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF9CA3AF))),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (can('mod_expenses')) ...[
              _activeCard(context, _expenses, () => _open(context), badge: true),
              const SizedBox(height: 10),
            ],
            if (can('phones_cash') || can('returns_view')) ...[
              IntrinsicHeight(
                child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (can('phones_cash'))
                    Expanded(
                      child: _activeCard(
                        context,
                        _phones,
                        () async {
                          await Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => const PhonesCashPage()));
                          notifyChanged();
                        },
                        badgeWidget: const _PhonesBadge(),
                        compact: true,
                      ),
                    ),
                  if (can('phones_cash') && can('returns_view'))
                    const SizedBox(width: 10),
                  if (can('returns_view'))
                    Expanded(
                      child: _activeCard(
                        context,
                        _returns,
                        () async {
                          await Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => const ReturnsHome()));
                          notifyChanged();
                        },
                        compact: true,
                      ),
                    ),
                ],
              )),
              const SizedBox(height: 12),
            ],
            GridView.count(
              crossAxisCount: columns,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.4,
              children: [
                if (canOpenEmployeesHub()) _soonCard(context, _staffMod),
                if (can('tasks_view')) _soonCard(context, _tasksMod),
                for (final m in _soon) _soonCard(context, m),
              ],
            ),
          ],
        ));
      },
    ));
  }


  Future<void> _quickExpense(BuildContext context) async {
    final kinds = <String, String>{
      if (can('submit_cash')) 'cash': 'طلب نقد',
      if (can('submit_deposit')) 'deposit': 'طلب إيداع',
      if (can('submit_general')) 'general': 'طلب مصروف عام',
    };
    if (kinds.isEmpty) return;
    String? kind = kinds.length == 1 ? kinds.keys.first : null;
    kind ??= await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in kinds.entries)
                ListTile(
                  title: Text(e.value,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () => Navigator.pop(ctx, e.key),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (kind == null || !context.mounted) return;
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: NewRequestSheet(kind: kind!, showApprover: !isAdminRole(role)),
      ),
    );
    if (created == true) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(isAdminRole(role)
                ? 'تم إرسال الطلب، وهو معتمد وبانتظار التنفيذ'
                : 'تم إرسال الطلب إلى الإدارة')));
      }
      notifyChanged();
    }
  }

  Widget _quickChip(IconData icon, String label, VoidCallback onTap,
      {bool primary = false}) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
          decoration: BoxDecoration(
            color: primary ? brandGold : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: primary ? brandGold : const Color(0xFFE5E7EB)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: brandDark),
              const SizedBox(width: 5),
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: brandDark)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickActions(BuildContext context) {
    final items = <Widget>[];
    if (can('submit_cash') || can('submit_deposit') || can('submit_general')) {
      items.add(_quickChip(Icons.add_circle_outline_rounded, 'طلب مصروف',
          () => _quickExpense(context),
          primary: true));
    }
    if (can('returns_create')) {
      items.add(_quickChip(Icons.assignment_return_outlined, 'تقرير مرتجع', () async {
        await openNewReturnReport(context);
        notifyChanged();
      }));
    }
    if (can('returns_view')) {
      items.add(_quickChip(Icons.search_rounded, 'بحث عن صنف',
          () => openItemsSearch(context)));
    }
    if (items.isEmpty) return const SizedBox.shrink();
    final spaced = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      if (i > 0) spaced.add(const SizedBox(width: 8));
      spaced.add(items[i]);
    }
    return Row(children: spaced);
  }

  Widget _welcome() {
    return Row(
      children: [
        Image.memory(base64Decode(logoBase64),
            width: 56, height: 56, fit: BoxFit.contain, gaplessPlayback: true),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('أهلاً بعودتك،',
                  style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7280))),
              Text(name.isEmpty ? 'مرحباً' : name,
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: brandDark)),
              const SizedBox(height: 3),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: brandGoldLight,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0x4DD4AF37)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircleAvatar(radius: 3, backgroundColor: brandGold),
                    const SizedBox(width: 6),
                    Text(roleLabel,
                        style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: brandGoldDark)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _activeCard(BuildContext context, _Module m, VoidCallback onTap,
      {bool badge = false, Widget? badgeWidget, bool compact = false}) {
    final card = Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.all(compact ? 9 : 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: brandGold, width: 1.5),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x38D4AF37), blurRadius: 20, offset: Offset(0, 6)),
            ],
          ),
          child: compact
              ? Row(children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: brandDark,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(m.icon, color: brandGold, size: 19),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(m.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13,
                            height: 1.2,
                            fontWeight: FontWeight.w800,
                            color: brandDark)),
                  ),
                ])
              : Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: brandDark,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(m.icon, color: brandGold, size: 23),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(m.title,
                              style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: brandDark)),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                              color: Color(0xFF16A34A), shape: BoxShape.circle),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(m.subtitle,
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF6B7280))),
                  ],
                ),
              ),
              Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(
                    color: brandGoldLight, shape: BoxShape.circle),
                child: const Icon(Icons.chevron_left,
                    color: Color(0xFFB89225), size: 22),
              ),
            ],
          ),
        ),
      ),
    );
    if (!badge && badgeWidget == null) return card;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        card,
        PositionedDirectional(
          top: -8,
          end: 14,
          child: badgeWidget ?? _CountsBadge(role: role),
        ),
      ],
    );
  }

  Widget _soonCard(BuildContext context, _Module m) {
    final active = (m.title == 'إدارة المشتريات' && can('purchases_view')) ||
        (m.title == _staffMod.title && canOpenEmployeesHub()) ||
        (m.title == _tasksMod.title && can('tasks_view'));
    final isTasks = m.title == _tasksMod.title;
    final card = Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _openModule(context, m),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
                color: active ? brandGold : const Color(0xFFF1F2F4),
                width: active ? 1.5 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: active ? brandDark : brandBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(m.icon,
                        color: active ? brandGold : const Color(0xFF4B5563),
                        size: 18),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: active
                          ? const Color(0xFFDCFCE7)
                          : const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(active ? 'مفعّل' : 'قريباً',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: active
                                ? const Color(0xFF15803D)
                                : const Color(0xFF6B7280))),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.title,
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: brandDark)),
                  const SizedBox(height: 1),
                  Text(m.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 10, color: Color(0xFF9CA3AF))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!isTasks) return card;
    return ValueListenableBuilder<TaskCounts>(
      valueListenable: taskCounts,
      builder: (context, tc, _) {
        final n = tc.cardBadgeTotal;
        if (n <= 0) return card;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            card,
            PositionedDirectional(
              top: -7,
              end: 10,
              child: Container(
                constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFDC2626),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: Text(n > 99 ? '99+' : '$n',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w900)),
              ),
            ),
          ],
        );
      },
    );
  }
}


/// فقاعة حمراء بمجموع العمليات المعلّقة (مراجعة + صرف + إيداع + طلباتي)
class _CountsBadge extends StatefulWidget {
  final String role;
  const _CountsBadge({required this.role});

  @override
  State<_CountsBadge> createState() => _CountsBadgeState();
}

class _CountsBadgeState extends State<_CountsBadge> {
  int _total = 0;

  @override
  void initState() {
    super.initState();
    appRefresh.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    appRefresh.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final c = await fetchCounts(widget.role);
      final t = c.mine + c.review + c.cash + c.deposit;
      if (mounted && t != _total) setState(() => _total = t);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_total <= 0) return const SizedBox.shrink();
    return Container(
      constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
      padding: const EdgeInsets.symmetric(horizontal: 7),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFDC2626),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [
          BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
      child: Text(_total > 99 ? '99+' : '$_total',
          style: const TextStyle(
              color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900)),
    );
  }
}


/// فقاعة حمراء بعدد إشعارات نقدية الجوالات غير المقروءة
class _PhonesBadge extends StatefulWidget {
  const _PhonesBadge();

  @override
  State<_PhonesBadge> createState() => _PhonesBadgeState();
}

class _PhonesBadgeState extends State<_PhonesBadge> {
  int _total = 0;

  @override
  void initState() {
    super.initState();
    appRefresh.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    appRefresh.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final n = await Supabase.instance.client.rpc('pc_unread_total');
      final t = (n as num).toInt();
      if (mounted && t != _total) setState(() => _total = t);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_total <= 0) return const SizedBox.shrink();
    return Container(
      constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
      padding: const EdgeInsets.symmetric(horizontal: 7),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFDC2626),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [
          BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
      child: Text(_total > 99 ? '99+' : '$_total',
          style: const TextStyle(
              color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900)),
    );
  }
}
