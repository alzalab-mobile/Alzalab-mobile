import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_state.dart';
import 'main.dart' show supabase;
import 'notify_service.dart';
import 'utils.dart';

String latinDigits(String input) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  var s = input;
  for (var i = 0; i < arabic.length; i++) {
    s = s.replaceAll(arabic[i], '$i');
  }
  return s;
}

void toastOf(BuildContext context, String text, {bool error = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(text),
    backgroundColor: error ? const Color(0xFFB91C1C) : null,
  ));
}

/// حذف منطقي لعملية (للمدير أو من مُنح الصلاحية). يُرجع true عند النجاح.
Future<bool> deleteOperation(
    BuildContext context, Map<String, dynamic> r, String who) async {
  final amount = formatAmount(toNum(r['amount']));
  final ok = await confirmDialog(
    context,
    title: 'حذف العملية',
    message: 'ستُحذف عملية $who بمبلغ $amount ر.ي.\n\n'
        'تنبيه: الحذف يغيّر الأرصدة والكشوف، إذ تُستبعد العملية من كشف '
        'الحساب وكشف الصندوق ومن السقف المستخدم. ويُحفظ في السجل من حذفها ومتى ولماذا.',
    confirmText: 'متابعة',
    confirmColor: const Color(0xFFB91C1C),
  );
  if (!ok || !context.mounted) return false;
  final reason = await askText(
    context,
    title: 'سبب الحذف',
    label: 'اكتب سبب الحذف',
    required: true,
    confirmText: 'حذف العملية',
    confirmColor: const Color(0xFFB91C1C),
  );
  if (reason == null || !context.mounted) return false;
  try {
    await supabase.rpc('delete_request',
        params: {'p_id': r['id'], 'p_reason': reason});
    unawaited(NotifyService.instance.dismissEverywhere('req:${r['id']}', requestId: '${r['id']}'));
    toastOf(context, 'تم حذف العملية');
    notifyChanged();
    return true;
  } on PostgrestException catch (e) {
    toastOf(context, arabicError(e), error: true);
  } catch (_) {
    toastOf(context, 'تعذّر الاتصال. تحقق من الإنترنت وحاول مرة أخرى', error: true);
  }
  return false;
}

/// تعديل مبلغ الطلب من الإدارة. يُرجع true عند النجاح.
Future<bool> modifyAmountFlow(
    BuildContext context, Map<String, dynamic> r, String who) async {
  final current = toNum(r['amount']);
  final value = await showDialog<num>(
    context: context,
    builder: (_) => _AmountDialog(who: who, current: current),
  );
  if (value == null || !context.mounted) return false;
  Future<void> call(bool override) => supabase.rpc('modify_amount', params: {
        'p_id': r['id'],
        'p_new': value,
        'p_override': override,
      });
  try {
    await call(false);
  } on PostgrestException catch (e) {
    if (e.message.toLowerCase().contains('exceeds allowance')) {
      final avail = num.tryParse(e.message.split(':').last.trim()) ?? 0;
      if (!context.mounted) return false;
      if (!can('override_cap')) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: const Text('تنبيه: تجاوز سقف الحساب'),
              content: Text(
                  'المبلغ ${formatAmount(value)} ر.ي يتجاوز سقف حساب $who '
                  '(المتاح ${formatAmount(avail)} ر.ي).\n'
                  'لا تملك صلاحية تجاوز سقف الحساب.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('حسناً')),
              ],
            ),
          ),
        );
        return false;
      }
      final go = await confirmDialog(
        context,
        title: 'تنبيه: تجاوز سقف الحساب',
        message: 'المبلغ ${formatAmount(value)} ر.ي يتجاوز سقف حساب $who '
            '(المتاح ${formatAmount(avail)} ر.ي).\n'
            'يمكنك المتابعة وسيُسجَّل التجاوز في السجل.',
        confirmText: 'متابعة مع التجاوز',
        confirmColor: const Color(0xFF92400E),
      );
      if (!go || !context.mounted) return false;
      try {
        await call(true);
      } on PostgrestException catch (e2) {
        toastOf(context, arabicError(e2), error: true);
        return false;
      } catch (_) {
        toastOf(context, 'تعذّر الاتصال. تحقق من الإنترنت وحاول مرة أخرى', error: true);
        return false;
      }
    } else {
      toastOf(context, arabicError(e), error: true);
      return false;
    }
  } catch (_) {
    toastOf(context, 'تعذّر الاتصال. تحقق من الإنترنت وحاول مرة أخرى', error: true);
    return false;
  }
  unawaited(NotifyService.instance.dismissEverywhere('req:${r['id']}:review', tab: 'review', requestId: '${r['id']}'));
  if (context.mounted) {
    toastOf(context, 'أُرسل المبلغ المعدّل إلى $who بانتظار رده');
  }
  notifyChanged();
  return true;
}

class _AmountDialog extends StatefulWidget {
  final String who;
  final num current;
  const _AmountDialog({required this.who, required this.current});

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final _c = TextEditingController(
      text: formatAmount(widget.current).replaceAll(',', ''));
  String? _err;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تعديل المبلغ'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'المبلغ المطلوب من ${widget.who}: ${formatAmount(widget.current)} ر.ي.\n'
            'سيصل المستخدم إشعار بالمبلغ الجديد ليقبله أو يرفضه.',
            style: const TextStyle(height: 1.6, fontSize: 13),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            autofocus: true,
            keyboardType: TextInputType.number,
            textDirection: TextDirection.ltr,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩.,]')),
            ],
            decoration: InputDecoration(
              labelText: 'المبلغ الجديد',
              suffixText: 'ر.ي',
              errorText: _err,
              isDense: true,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('تراجع')),
        FilledButton(
          onPressed: () {
            final v =
                num.tryParse(latinDigits(_c.text).replaceAll(',', '').trim());
            if (v == null || v <= 0) {
              setState(() => _err = 'اكتب مبلغاً صحيحاً');
              return;
            }
            if (v == widget.current) {
              setState(() => _err = 'المبلغ لم يتغير');
              return;
            }
            Navigator.pop(context, v);
          },
          child: const Text('إرسال'),
        ),
      ],
    );
  }
}

/// قبول المبلغ المعدّل أو رفضه (من صاحب الطلب)
Future<bool> answerModifiedAmount(
    BuildContext context, Map<String, dynamic> r, bool accept) async {
  final reqId = '${r['id']}';
  try {
    if (accept) {
      await supabase.rpc('accept_modified_amount', params: {'p_id': r['id']});
      toastOf(context, 'تم قبول المبلغ، والطلب الآن معتمد');
    } else {
      final reason = await askText(
        context,
        title: 'رفض المبلغ المعدّل',
        label: 'سبب الرفض',
        message: 'سيُنهى الطلب برفضك.',
        required: true,
        confirmText: 'رفض الطلب',
        confirmColor: const Color(0xFFB91C1C),
      );
      if (reason == null || !context.mounted) return false;
      await supabase.rpc('reject_modified_amount',
          params: {'p_id': r['id'], 'p_reason': reason});
      toastOf(context, 'تم رفض المبلغ المعدّل وإنهاء الطلب');
    }
    unawaited(NotifyService.instance.dismissEverywhere(
        'req:$reqId:awaiting', tab: 'request', requestId: reqId));
    notifyChanged();
    return true;
  } on PostgrestException catch (e) {
    final m = e.message.toLowerCase();
    if (m.contains('not awaiting') || m.contains('invalid request status') || m.contains('already')) {
      unawaited(NotifyService.instance.dismissEverywhere(
          'req:$reqId:awaiting', tab: 'request', requestId: reqId));
      notifyChanged();
      toastOf(context, 'تم التعامل مع هذا الطلب مسبقاً');
      return true;
    }
    toastOf(context, arabicError(e), error: true);
  } catch (_) {
    toastOf(context, 'تعذّر الاتصال. تحقق من الإنترنت وحاول مرة أخرى', error: true);
  }
  return false;
}
