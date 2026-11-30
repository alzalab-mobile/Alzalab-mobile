import 'dart:convert';

import 'package:flutter/material.dart';

import 'app_state.dart';
import 'brand.dart';
import 'expenses_home.dart';
import 'logo_data.dart';
import 'phones_cash_page.dart';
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

const _soon = <_Module>[
  _Module('مهام وتوجيهات', 'قيد التجهيز', Icons.assignment_outlined),
  _Module('إدارة المخازن', 'الجرد والأصناف', Icons.inventory_2_outlined),
  _Module('إدارة الصيانة', 'استلام وتسليم الأجهزة', Icons.settings_outlined),
  _Module('إدارة المرتجعات', 'فواتير الاسترجاع', Icons.reply),
  _Module('إدارة المشتريات', 'طلبات الموردين', Icons.shopping_cart_outlined),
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

  void _soonToast(BuildContext context, _Module m) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${m.title} قيد التطوير وسيُطلق قريباً')));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final columns = c.maxWidth > 900 ? 4 : (c.maxWidth > 600 ? 3 : 2);
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            _welcome(),
            const SizedBox(height: 12),
            SummaryCard(role: role),
            const SizedBox(height: 22),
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
                      '${can('phones_cash') ? 2 : 1} مفعّل من ${_soon.length + (can('phones_cash') ? 2 : 1)}',
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF9CA3AF))),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _activeCard(context, _expenses, () => _open(context), badge: true),
            const SizedBox(height: 12),
            if (can('phones_cash')) ...[
              _activeCard(
                context,
                _phones,
                () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const PhonesCashPage())),
              ),
              const SizedBox(height: 12),
            ],
            GridView.count(
              crossAxisCount: columns,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.4,
              children: [for (final m in _soon) _soonCard(context, m)],
            ),
          ],
        );
      },
    );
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
      {bool badge = false}) {
    final card = Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: brandGold, width: 2),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x38D4AF37), blurRadius: 20, offset: Offset(0, 6)),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: brandDark,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(m.icon, color: brandGold, size: 26),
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
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: brandDark)),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0x33D4AF37),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text('نشط',
                              style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF8F6D13))),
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
    if (!badge) return card;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        card,
        PositionedDirectional(
          top: -8,
          end: 14,
          child: _CountsBadge(role: role),
        ),
      ],
    );
  }

  Widget _soonCard(BuildContext context, _Module m) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _soonToast(context, m),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFF1F2F4)),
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
                      color: brandBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(m.icon, color: const Color(0xFF4B5563), size: 18),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text('قريباً',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF6B7280))),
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
                      style: const TextStyle(
                          fontSize: 10, color: Color(0xFF9CA3AF))),
                ],
              ),
            ],
          ),
        ),
      ),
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
