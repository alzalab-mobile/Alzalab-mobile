import 'package:flutter/foundation.dart';

import 'main.dart' show supabase;

/// عدّاد يرتفع عند أي تغيير (من المستخدم أو من التحديث الفوري)، وكل الشاشات تستمع له.
final ValueNotifier<int> appRefresh = ValueNotifier<int>(0);

void notifyChanged() => appRefresh.value++;

bool isAdminRole(String? role) => role == 'manager' || role == 'deputy';

// ───────────────────────── الصلاحيات ─────────────────────────

/// صلاحيات المستخدم الحالي (تُحمَّل من الخادم). الفرض الحقيقي في قاعدة البيانات،
/// وهذه فقط لإظهار/إخفاء عناصر الواجهة.
Set<String> myPerms = <String>{};

bool can(String perm) => myPerms.contains(perm);

Future<void> loadPerms() async {
  try {
    final rows = await supabase.rpc('my_permissions');
    final s = <String>{};
    for (final r in (rows as List)) {
      if (r['allowed'] == true) s.add('${r['perm']}');
    }
    try {
      final tRows = await supabase.rpc('tasks_my_access');
      for (final r in (tRows as List)) {
        final k = '${r['perm']}';
        if (r['allowed'] == true) {
          s.add(k);
        } else {
          s.remove(k);
        }
      }
    } catch (_) {
      // احتياط قبل تشغيل part52_tasks_schedule.sql
      s.add('tasks_view');
    }
    myPerms = s;
  } catch (_) {}
}

/// أسماء الصلاحيات بالعربية بالترتيب المعروض للمدير
const permLabels = <String, String>{
  'submit_cash': 'تقديم طلب نقد',
  'submit_deposit': 'تقديم طلب إيداع',
  'submit_general': 'تقديم طلب مصروف عام',
  'help_colleague': 'مساعدة زميل (تقديم طلب للغير)',
  'submit_suggestion': 'تقديم اقتراح',
  'approve_requests': 'الموافقة على الطلبات أو رفضها',
  'edit_amount': 'تعديل مبلغ الطلب',
  'disburse_cash': 'الصرف النقدي',
  'execute_deposit': 'تنفيذ الإيداع',
  'book_accounting': 'القيد المحاسبي',
  'view_cash_statement': 'عرض كشف الصندوق ومصروفات الشركة',
  'view_others_statements': 'عرض كشوف حسابات الآخرين',
  'manage_users': 'إدارة المستخدمين وطلبات التسجيل',
  'delete_operations': 'حذف العمليات',
  'view_suggestions': 'عرض الاقتراحات',
  'messages_read': 'استخدام الرسائل (القراءة)',
  'messages_private': 'إرسال رسائل خاصة',
  'messages_general': 'إرسال رسالة عامة للجميع',
  'sug_edit_own': 'اقتراحاتي: تعديل اقتراحاتي',
  'sug_delete_own': 'اقتراحاتي: حذف اقتراحاتي',
  'sug_edit_all': 'الاقتراحات: تعديل أي اقتراح',
  'sug_delete_all': 'الاقتراحات: حذف أي اقتراح',
  'phones_cash': 'نقدية الجوالات (العرض وإضافة القيود)',
  'phones_edit': 'نقدية الجوالات: تعديل القيود وحذفها',
  'phones_accounts': 'نقدية الجوالات: إدارة الحسابات',
  'mod_expenses': 'ظهور قسم إدارة المصروفات',
  'tab_request': 'تبويب «تقديم طلب»',
  'tab_statement': 'تبويب «كشف حسابي»',
  'returns_view': 'مرتجعات الموردين: عرض التقارير',
  'returns_create': 'مرتجعات الموردين: إنشاء التقارير وأوامر الصرف',
  'returns_edit': 'مرتجعات الموردين: تعديل التقارير',
  'returns_delete': 'مرتجعات الموردين: حذف التقارير',
  'returns_transfer': 'مرتجعات الموردين: النقل والتحويل المخزني (تنفيذ وتسجيل)',
  'returns_process': 'مرتجعات الموردين: المعالجة والاعتماد (تنزيل نتائج فحص المورد وفواتير المردود)',
  'returns_lists': 'مرتجعات الموردين: إدارة قائمتي الموردين والعملاء',
  'sysdata_view': 'بيانات النظام: فتح الصفحة من القائمة الجانبية',
  'sysdata_source': 'بيانات النظام: استبدال قاعدة الأصناف (اختيار القاعدة الفعّالة)',
  'sysdata_rename': 'بيانات النظام: تعديل اسم قاعدة الأصناف',
  'sysdata_suppliers': 'بيانات النظام: الموردون',
  'sysdata_customers': 'بيانات النظام: العملاء',
  'suppliers_link': 'الموردون: الربط بالموردين (تعديل الارتباط)',
  'suppliers_all': 'الموردون: عرض كل الموردين (استثناء من الارتباط بمورد)',
  'sysdata_catalog': 'بيانات النظام: قاعدة الأصناف (المجموعات)',
  'sysdata_import': 'بيانات النظام: استيراد الأصناف',
  'periodic_view': 'م. الدورية: عرض التبويب',
  'periodic_manage': 'م. الدورية: إضافة المصاريف وتعديلها وحذفها',
  'periodic_disburse': 'م. الدورية: الصرف (أمين الصندوق)',
  'cash_periodic_delete': 'م. الدورية: حذف عمليات الصرف (من تبويب المصاريف الدورية)',
  'periodic_pay_edit': 'م. الدورية: تعديل مبلغ عمليات الصرف',
  'salaries_manage': 'إدارة الرواتب: إدخال وعرض رواتب الموظفين',
  'entries_add': 'قيود الموظفين: إضافة قيد (إضافي / خصم / قسط سلفة)',
  'entries_view_all': 'قيود الموظفين: عرض قيود كل الموظفين (تبويب القيود)',
  'entries_edit': 'قيود الموظفين: تعديل القيود',
  'entries_delete': 'قيود الموظفين: حذف القيود',
  'entries_voucher': 'قيود الموظفين: سند صرف (صرف مباشر للموظفين أو للمصاريف العامة)',
  'entries_journal': 'قيود الموظفين: القيد العادي (مدين/دائن) والنقل بين الحسابات وإنزال السلف يدويًا',
  'purchases_view': 'إدارة المشتريات: عرض الطلبيات والدفتر',
  'purchases_edit': 'إدارة المشتريات: إضافة الأصناف وتعديل الطلبيات وإرسالها',
  'purchases_cost': 'إدارة المشتريات: رؤية تكلفة الأصناف',
  'override_cap': 'تجاوز سقف الحساب (الطلب أو تعديل المبلغ فوق الرصيد الدائن)',
  'tasks_view': 'جدولة المهام: عرض التبويب والدخول إليه',
  'tasks_assign': 'جدولة المهام: إرسال مهام وتوجيهات إدارية للموظفين',
};

// ───────────────────────── الرسائل ─────────────────────────

class MsgCounts {
  final int priv; // خاصة غير مقروءة
  final int general; // عامة جديدة
  const MsgCounts({this.priv = 0, this.general = 0});
  int get total => priv + general;
}

final ValueNotifier<MsgCounts> msgCounts = ValueNotifier<MsgCounts>(const MsgCounts());

Future<void> refreshMsgCounts() async {
  if (!can('messages_read')) {
    msgCounts.value = const MsgCounts();
    return;
  }
  try {
    final rows = await supabase.rpc('messages_unread');
    final list = rows as List;
    if (list.isEmpty) return;
    final r = Map<String, dynamic>.from(list.first as Map);
    msgCounts.value = MsgCounts(
      priv: ((r['private_count'] ?? 0) as num).toInt(),
      general: ((r['general_count'] ?? 0) as num).toInt(),
    );
  } catch (_) {}
}

// ───────────────────────── تنبيهات جدولة المهام ─────────────────────────

class TaskCounts {
  final int dueReminders; // مهام محدَّد لها تنبيه وحان وقتها
  final int unreadDirectives; // توجيهات إدارية جديدة لم تُقرأ بعد
  final List<Map<String, dynamic>> dueItems;
  const TaskCounts({
    this.dueReminders = 0,
    this.unreadDirectives = 0,
    this.dueItems = const [],
  });
  int get cardBadgeTotal => dueReminders + unreadDirectives;
}

final ValueNotifier<TaskCounts> taskCounts =
    ValueNotifier<TaskCounts>(const TaskCounts());

Future<void> refreshTaskCounts() async {
  if (!can('tasks_view')) {
    taskCounts.value = const TaskCounts();
    return;
  }
  try {
    final res = await supabase.rpc('tasks_alert_summary');
    if (res is Map) {
      final m = Map<String, dynamic>.from(res);
      final rawItems = m['due_items'] as List? ?? const [];
      taskCounts.value = TaskCounts(
        dueReminders: ((m['due_count'] ?? 0) as num).toInt(),
        unreadDirectives: ((m['unread_directives'] ?? 0) as num).toInt(),
        dueItems: [
          for (final it in rawItems)
            if (it is Map) Map<String, dynamic>.from(it),
        ],
      );
    }
  } catch (_) {}
}

// ───────────────────────── العدّادات ─────────────────────────

class RequestCounts {
  final int mine; // طلباتي التي تحتاج متابعة
  final int review; // بانتظار مراجعتي
  final int cash; // جاهزة للصرف النقدي
  final int deposit; // إيداعات جاهزة للتنفيذ
  final int mineCash; // طلباتي من نوع نقد تحتاج متابعة
  final int mineDeposit;
  final int mineGeneral;
  const RequestCounts({
    this.mine = 0,
    this.review = 0,
    this.cash = 0,
    this.deposit = 0,
    this.mineCash = 0,
    this.mineDeposit = 0,
    this.mineGeneral = 0,
  });
}

Future<RequestCounts> fetchCounts(String role) async {
  final me = supabase.auth.currentUser!.id;
  final rows = List<Map<String, dynamic>>.from(await supabase
      .from('expense_requests')
      .select('requester_id, kind, status')
      .inFilter('status', ['pending', 'approved', 'disbursed', 'awaiting_user', 'disputed']));
  int mine = 0, review = 0, cash = 0, deposit = 0;
  int mineCash = 0, mineDeposit = 0, mineGeneral = 0;
  for (final r in rows) {
    final status = r['status'];
    final isMine = r['requester_id'] == me;
    final kind = r['kind'];
    if (isMine &&
        (status == 'approved' ||
            status == 'disbursed' ||
            status == 'awaiting_user')) {
      mine++;
      if (kind == 'cash') mineCash++;
      if (kind == 'deposit') mineDeposit++;
      if (kind == 'general') mineGeneral++;
    }
    if (can('approve_requests') &&
        !isMine &&
        (status == 'pending' || status == 'disputed')) {
      review++;
    }
    if (status == 'approved' &&
        (kind == 'cash' || kind == 'general') &&
        can('disburse_cash') &&
        (!isMine || role == 'cashier')) {
      cash++;
    }
    if (status == 'approved' &&
        kind == 'deposit' &&
        can('execute_deposit') &&
        (!isMine || role == 'cashier')) {
      deposit++;
    }
  }
  return RequestCounts(
      mine: mine,
      review: review,
      cash: cash,
      deposit: deposit,
      mineCash: mineCash,
      mineDeposit: mineDeposit,
      mineGeneral: mineGeneral);
}

Future<Map<String, String>> fetchNames(Iterable<String> ids) async {
  final list = ids.toSet().toList();
  final names = <String, String>{};
  if (list.isEmpty) return names;
  final ps = await supabase
      .from('profiles')
      .select('id, full_name')
      .inFilter('id', list);
  for (final p in ps) {
    names[p['id'] as String] = '${p['full_name'] ?? ''}';
  }
  return names;
}
