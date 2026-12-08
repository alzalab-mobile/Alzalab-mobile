import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String formatAmount(num v) {
  final isInt = v == v.roundToDouble();
  final parts = (isInt ? v.toStringAsFixed(0) : v.toStringAsFixed(2)).split('.');
  parts[0] = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (m) => ',',
  );
  return parts.join('.');
}

String formatDateTime(String? iso) {
  final d = DateTime.tryParse(iso ?? '')?.toLocal();
  if (d == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}/${two(d.month)}/${two(d.day)}  ${two(d.hour)}:${two(d.minute)}';
}

String formatDateOnly(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}/${two(d.month)}/${two(d.day)}';
}

num toNum(dynamic v) => num.tryParse('$v') ?? 0;

/// شريط تنقل الجهاز يظهر فوق التطبيق ولا يُبلَّغ دائماً كهامش: نرفع الأزرار العائمة فوقه
const double navBarLift = 56;
Widget liftFab(Widget fab) =>
    Padding(padding: const EdgeInsets.only(bottom: navBarLift), child: fab);

/// نوع الطلب كنص: نقد / إيداع • جيب / مصروف عام
String kindLabel(Map<String, dynamic> r) {
  switch (r['kind']) {
    case 'deposit':
      final w = (r['wallet'] as String?) ?? '';
      return w.isEmpty ? 'إيداع' : 'إيداع • $w';
    case 'general':
      return 'مصروف عام';
    default:
      return r['voucher'] == true ? 'سند صرف' : 'نقد';
  }
}

class KindChip extends StatelessWidget {
  final Map<String, dynamic> request;
  const KindChip(this.request, {super.key});

  @override
  Widget build(BuildContext context) {
    Color bg, fg;
    switch (request['kind']) {
      case 'deposit':
        bg = const Color(0xFFEDE9FE);
        fg = const Color(0xFF5B21B6);
        break;
      case 'general':
        bg = const Color(0xFFFEF3C7);
        fg = const Color(0xFF92400E);
        break;
      default:
        bg = const Color(0xFFDBEAFE);
        fg = const Color(0xFF1E40AF);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        kindLabel(request),
        style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// رسالة عربية مفهومة من خطأ قاعدة البيانات
/// هل الخطأ بسبب انقطاع الاتصال بالإنترنت؟
bool isOfflineError(Object? e) {
  if (e == null || e is PostgrestException) return false;
  final s = e.toString().toLowerCase();
  return s.contains('socketexception') ||
      s.contains('failed host lookup') ||
      s.contains('clientexception') ||
      s.contains('network is unreachable') ||
      s.contains('connection refused') ||
      s.contains('connection closed') ||
      s.contains('connection reset') ||
      s.contains('connection timed out') ||
      s.contains('connection abort') ||
      s.contains('timeoutexception') ||
      s.contains('handshakeexception') ||
      s.contains('xmlhttprequest') ||
      s.contains('no address associated');
}

const offlineMessage = 'لا يتوفر اتصال بالإنترنت. تحقق من اتصالك ثم حاول مرة أخرى';

/// رسالة مناسبة بدل الخطأ التقني الطويل عند فشل التحميل
class LoadError extends StatelessWidget {
  final Object? error;
  final String what;
  final VoidCallback? onRetry;
  const LoadError({
    super.key,
    required this.error,
    this.what = 'تعذّر تحميل البيانات',
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final offline = isOfflineError(error);
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(offline ? Icons.wifi_off_rounded : Icons.error_outline,
              size: 44,
              color: offline ? const Color(0xFF9A7818) : const Color(0xFFB91C1C)),
          const SizedBox(height: 12),
          Text(offline ? 'لا يتوفر اتصال بالإنترنت' : what,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF121619))),
          const SizedBox(height: 6),
          Text(
              offline
                  ? 'تحقق من اتصالك بالشبكة ثم حاول مرة أخرى.'
                  : 'حدث خطأ غير متوقع. حاول مرة أخرى.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Color(0xFF5B6572))),
          if (onRetry != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ],
      ),
    );
  }
}

String arabicError(Object e) {
  if (isOfflineError(e)) return offlineMessage;
  final raw = e is PostgrestException ? e.message : e.toString();
  final m = raw.toLowerCase();
  if (m.contains('insufficient allowance')) {
    final avail = num.tryParse(raw.split(':').last.trim()) ?? 0;
    return 'المبلغ يتجاوز سقف حسابك (الرصيد الدائن المتاح: ${formatAmount(avail)} ر.ي). لا تملك صلاحية تجاوز السقف';
  }
  if (m.contains('exceeds allowance')) {
    final avail = num.tryParse(raw.split(':').last.trim()) ?? 0;
    return 'المبلغ يتجاوز المتاح للمستخدم (${formatAmount(avail)} ر.ي)';
  }
  if (m.contains('exceeds remaining')) {
    final rem = num.tryParse(raw.split(':').last.trim()) ?? 0;
    return 'المبلغ أكبر من المتبقي من راتب الشهر (${formatAmount(rem)} ر.ي)';
  }
  if (m.contains('salary required')) return 'حدّد راتب الموظف أولاً';
  if (m.contains('undo blocked')) {
    final avail = num.tryParse(raw.split(':').last.trim()) ?? 0;
    return 'لا يمكن التراجع: جزء من القسط سُحب بالفعل. الرصيد المتاح الحالي ${formatAmount(avail)} ر.ي أقل من مبلغ القسط';
  }
  if (m.contains('window expired')) {
    return 'انتهت مهلة التأكيد. سيبقى الطلب معلّقاً حتى يؤكّده الزميل من حسابه';
  }
  if (m.contains('amount unchanged')) return 'المبلغ لم يتغيّر';
  if (m.contains('invalid amount')) return 'اكتب مبلغاً صحيحاً';
  if (m.contains('reason required')) return 'اكتب السبب';
  if (m.contains('empty suggestion')) return 'اكتب اقتراحك أولاً';
  if (m.contains('cannot delete yourself')) return 'لا يمكنك حذف حسابك';
  if (m.contains('open request exists')) {
    return 'لديك طلب قيد الإجراء. أكمله أو ألغِه أولاً';
  }
  if (m.contains('previous request not confirmed')) {
    return 'لا يمكن الاعتماد: لدى صاحب الطلب طلب سابق لم يؤكد استلامه';
  }
  if (m.contains('exceeds allowance')) {
    final avail = num.tryParse(raw.split(':').last.trim()) ?? 0;
    return 'المبلغ يتجاوز المتاح لصاحب الطلب (${formatAmount(avail)} ر.ي)';
  }
  if (m.contains('window expired')) {
    return 'انتهت مهلة التأكيد. يؤكد صاحب الطلب من حسابه الرسمي';
  }
  if (m.contains('reason required')) return 'السبب مطلوب';
  if (m.contains('invalid amount')) return 'اكتب مبلغاً صحيحاً';
  if (m.contains('amount unchanged')) return 'المبلغ لم يتغير';
  if (m.contains('cannot delete yourself')) return 'لا يمكنك حذف حسابك';
  if (m.contains('empty suggestion')) return 'اكتب اقتراحك أولاً';
  if (m.contains('statement required')) return 'اكتب البيان';
  if (m.contains('invalid wallet')) return 'اختر المحفظة';
  if (m.contains('deposit number required')) return 'اكتب رقم الإيداع';
  if (m.contains('cannot approve own') ||
      m.contains('cannot reject own') ||
      m.contains('cannot disburse own')) {
    return 'لا يمكنك معالجة طلبك الخاص';
  }
  if (m.contains('previous payment not confirmed')) {
    return 'لا يمكن الصرف: لم يؤكد المستخدم استلام صرف يوم سابق';
  }
  if (m.contains('already paid today')) return 'صُرف هذا المصروف اليوم مسبقاً';
  if (m.contains('item not found')) return 'المصروف غير موجود';
  if (m.contains('user required')) return 'اختر المستخدم';
  if (m.contains('supplier invalid')) return 'اختر المورد';
  if (m.contains('customer invalid')) return 'العميل أو الحالة غير صحيحة';
  if (m.contains('item missing in catalog')) return 'الصنف غير موجود في قاعدة الأصناف';
  if (m.contains('override not allowed')) return 'لا تملك صلاحية تجاوز سقف الحساب';
  if (m.contains('same order')) return 'الصنف موجود في طلبية هذا المورد نفسها';
  if (m.contains('order not draft')) return 'هذه الطلبية ليست مسودة';
  if (m.contains('order not sent')) return 'هذه الطلبية ليست مُرسلة';
  if (m.contains('invalid entry kind')) return 'نوع القيد غير صحيح';
  if (m.contains('note required')) return 'اكتب البيان';
  if (m.contains('qty required')) return 'اكتب كمية صحيحة';
  if (m.contains('defect required')) return 'اكتب العيب أو العطل';
  if (m.contains('name required')) return 'اكتب الاسم';
  if (m.contains('report not found')) return 'السجل غير موجود';
  if (m.contains('not authorized') || m.contains('not allowed')) {
    return 'غير مصرّح لك بهذه العملية';
  }
  if (m.contains('invalid request status') ||
      m.contains('request not approved') ||
      m.contains('not disbursed') ||
      m.contains('request not pending') ||
      m.contains('cannot book')) {
    return 'تغيّرت حالة الطلب، حدّث القائمة';
  }
  if (m.contains('cannot cancel')) return 'لا يمكن إلغاء هذا الطلب بعد مراجعته';
  if (m.contains('account name exists')) return 'يوجد حساب بنفس الاسم';
  if (m.contains('account has entries')) return 'لا يمكن حذف حساب عليه قيود';
  if (m.contains('same account')) return 'الحساب المقابل يجب أن يختلف عن الحساب';
  if (m.contains('bad amount')) return 'أدخل مبلغاً صحيحاً أكبر من صفر';
  if (m.contains('not allowed')) return 'ليست لديك صلاحية لهذه العملية';
  if (m.contains('phone already registered')) return 'رقم المستخدم مسجّل مسبقاً';
  // رسالة غير معروفة: نُلحق التفاصيل التقنية لتسهيل تشخيص المشكلة (يمكن حذف السطر لاحقاً)
  final detail = raw.replaceAll('\n', ' ').trim();
  return detail.isEmpty
      ? 'تعذّر تنفيذ العملية'
      : 'تعذّر تنفيذ العملية\n(${detail.length > 180 ? detail.substring(0, 180) : detail})';
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmText = 'تأكيد',
  String cancelText = 'تراجع',
  Color? confirmColor,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message, style: const TextStyle(height: 1.6)),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(cancelText)),
        FilledButton(
          style: confirmColor == null
              ? null
              : FilledButton.styleFrom(backgroundColor: confirmColor),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmText),
        ),
      ],
    ),
  );
  return ok == true;
}

/// نافذة إدخال نص. تُرجع null عند التراجع، ونصاً (قد يكون فارغاً إن لم يكن إلزامياً).
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String label,
  String? message,
  bool required = false,
  String confirmText = 'تأكيد',
  Color? confirmColor,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _AskTextDialog(
      title: title,
      label: label,
      message: message,
      required: required,
      confirmText: confirmText,
      confirmColor: confirmColor,
    ),
  );
}

class _AskTextDialog extends StatefulWidget {
  final String title;
  final String label;
  final String? message;
  final bool required;
  final String confirmText;
  final Color? confirmColor;
  const _AskTextDialog({
    required this.title,
    required this.label,
    required this.message,
    required this.required,
    required this.confirmText,
    required this.confirmColor,
  });

  @override
  State<_AskTextDialog> createState() => _AskTextDialogState();
}

class _AskTextDialogState extends State<_AskTextDialog> {
  final _c = TextEditingController();
  String? _err;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.message != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(widget.message!, style: const TextStyle(height: 1.6)),
            ),
          TextField(
            controller: _c,
            autofocus: true,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: widget.label,
              errorText: _err,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('تراجع')),
        FilledButton(
          style: widget.confirmColor == null
              ? null
              : FilledButton.styleFrom(backgroundColor: widget.confirmColor),
          onPressed: () {
            final t = _c.text.trim();
            if (widget.required && t.isEmpty) {
              setState(() => _err = 'هذا الحقل مطلوب');
              return;
            }
            Navigator.pop(context, t);
          },
          child: Text(widget.confirmText),
        ),
      ],
    );
  }
}


/// منتقي تاريخ: نقرة على يوم تحدده، ونقرة ثانية على نفس اليوم تعتمده مباشرة (أو زر «تم»).
Future<DateTime?> pickDayQuick({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
}) {
  var cur = initialDate;
  return showDialog<DateTime>(
    context: context,
    builder: (ctx) => Dialog(
      child: SizedBox(
        width: 340,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CalendarDatePicker(
            initialDate: initialDate,
            firstDate: firstDate,
            lastDate: lastDate,
            onDateChanged: (d) {
              final same = d.year == cur.year &&
                  d.month == cur.month &&
                  d.day == cur.day;
              cur = d;
              if (same) Navigator.pop(ctx, d);
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إلغاء')),
              TextButton(
                  onPressed: () => Navigator.pop(ctx, cur),
                  child: const Text('تم')),
            ]),
          ),
        ]),
      ),
    ),
  );
}
