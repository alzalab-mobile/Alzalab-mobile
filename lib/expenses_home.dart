import 'package:flutter/material.dart';

import 'account_tabs.dart';
import 'app_state.dart';
import 'brand.dart';
import 'disburse_page.dart';
import 'periodic_page.dart';
import 'main.dart' show supabase;
import 'requests_page.dart';
import 'review_pages.dart';
import 'staff_entries_page.dart';

/// شاشة قسم المصروفات: تختلف التبويبات حسب دور المستخدم.
class ExpensesHome extends StatefulWidget {
  final String name;
  final String roleLabel;
  final String role;

  /// التبويب الذي يُفتح أولاً: review | request | disburse | statement | cash
  final String? initialTab;
  const ExpensesHome({
    super.key,
    required this.name,
    required this.roleLabel,
    required this.role,
    this.initialTab,
  });

  @override
  State<ExpensesHome> createState() => _ExpensesHomeState();
}

class _ExpensesHomeState extends State<ExpensesHome> {
  RequestCounts _counts = const RequestCounts();
  bool _hasMine = false; // لديه مصاريف دورية مسجّلة باسمه

  @override
  void initState() {
    super.initState();
    appRefresh.addListener(_refreshAll);
    _refreshAll();
  }

  Future<void> _refreshAll() async {
    await loadPerms();
    try {
      final m = await supabase.rpc('periodic_has_mine');
      _hasMine = m == true;
    } catch (_) {}
    if (!mounted) return;
    setState(() {});
    _loadCounts();
  }

  @override
  void dispose() {
    appRefresh.removeListener(_refreshAll);
    super.dispose();
  }

  Future<void> _loadCounts() async {
    try {
      final c = await fetchCounts(widget.role);
      if (!mounted) return;
      setState(() {
        _counts = c;
      });
    } catch (_) {}
  }

  Tab _tab(String text, int n) => Tab(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text),
            if (n > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                decoration: BoxDecoration(
                  color: brandGold,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('$n',
                    style: const TextStyle(
                        color: brandDark,
                        fontSize: 11,
                        fontWeight: FontWeight.w800)),
              ),
            ],
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final role = widget.role;
    final tabs = <Tab>[];
    final views = <Widget>[];
    final keys = <String>[];

    if (can('approve_requests')) {
      keys.add('review');
      tabs.add(_tab('المراجعة', _counts.review));
      views.add(const ReviewPage());
    }
    if (can('tab_request')) {
      keys.add('request');
      tabs.add(_tab('تقديم طلب', _counts.mine));
      views.add(RequestsHome(name: widget.name, role: role));
    }
    final disburseTab = can('disburse_cash') ||
        can('execute_deposit') ||
        can('periodic_disburse');
    if (disburseTab) {
      keys.add('disburse');
      tabs.add(_tab('الصرف', _counts.cash + _counts.deposit));
      views.add(DisbursePage(role: role));
    }
    if (can('tab_statement')) {
      keys.add('statement');
      tabs.add(const Tab(text: 'كشف حسابي'));
      views.add(MyStatementTab(name: widget.name));
    }
    if (can('entries_view_all')) {
      keys.add('entries');
      tabs.add(const Tab(text: 'القيود'));
      views.add(const StaffEntriesTab());
    } else if (can('tab_statement')) {
      keys.add('entries');
      tabs.add(const Tab(text: 'العمليات'));
      views.add(StaffOperationsTab(name: widget.name));
    }
    if (can('view_cash_statement')) {
      keys.add('cash');
      tabs.add(const Tab(text: 'كشف الصندوق'));
      views.add(const CashStatementTab());
    }
    if (!disburseTab &&
        (can('periodic_view') || can('periodic_manage') || _hasMine)) {
      keys.add('periodic');
      tabs.add(const Tab(text: 'م. الدورية'));
      views.add(const PeriodicTab());
    }

    if (tabs.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          backgroundColor: brandDark,
          foregroundColor: Colors.white,
          title: const Text('إدارة المصروفات',
              style: TextStyle(color: Colors.white, fontSize: 17)),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Text('لا توجد تبويبات متاحة لك حالياً. تواصل مع الإدارة.',
                textAlign: TextAlign.center),
          ),
        ),
      );
    }

    return DefaultTabController(
      key: ValueKey(tabs.length),
      length: tabs.length,
      initialIndex: () {
        final t = widget.initialTab;
        if (t == null) return 0;
        var i = keys.indexOf(t);
        if (i < 0 && t == 'periodic') i = keys.indexOf('disburse');
        return i < 0 ? 0 : i;
      }(),
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: brandDark,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: Colors.white),
          title: const Text('إدارة المصروفات',
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Colors.white)),
          bottom: TabBar(
            tabs: tabs,
            isScrollable: tabs.length > 3,
            tabAlignment: tabs.length > 3 ? TabAlignment.start : null,
            labelColor: brandGold,
            unselectedLabelColor: const Color(0xFF9CA3AF),
            indicatorColor: brandGold,
            indicatorWeight: 3,
            dividerColor: const Color(0x1AFFFFFF),
            labelStyle:
                const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            unselectedLabelStyle:
                const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
        body: TabBarView(children: views),
      ),
    );
  }
}
