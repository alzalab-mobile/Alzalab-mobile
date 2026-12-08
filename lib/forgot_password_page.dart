import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'main.dart' show supabase, normalizePhone;
import 'register_page.dart' show passwordRegex, passwordRule, latinDigits;

class ForgotPasswordPage extends StatefulWidget {
  final String initialPhone;
  const ForgotPasswordPage({super.key, this.initialPhone = ''});

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  late final _phone = TextEditingController(text: widget.initialPhone);
  final _name = TextEditingController();
  final _pass = TextEditingController();
  bool _show = false;
  bool _busy = false;
  bool _done = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _name.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final phone = normalizePhone(latinDigits(_phone.text));
    final name = _name.text.trim();
    final pass = latinDigits(_pass.text.trim());
    if (phone.isEmpty) {
      setState(() => _error = 'اكتب رقم المستخدم');
      return;
    }
    if (name.isEmpty) {
      setState(() => _error = 'اكتب اسمك المسجّل');
      return;
    }
    if (!passwordRegex.hasMatch(pass)) {
      setState(() => _error = 'كلمة المرور: $passwordRule');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await supabase.rpc('request_password_reset', params: {
        'p_phone': phone,
        'p_name': name,
        'p_password': pass,
      });
      if (mounted) setState(() => _done = true);
    } on PostgrestException catch (e) {
      final m = e.message;
      String msg = 'تعذّر إرسال الطلب';
      if (m.contains('verification failed')) {
        msg = 'الرقم أو الاسم غير مطابق لبيانات حسابك';
      } else if (m.contains('reset already pending')) {
        msg = 'لديك طلب سابق قيد المراجعة';
      } else if (m.contains('too many')) {
        msg = 'محاولات كثيرة، حاول لاحقاً';
      }
      if (mounted) setState(() => _error = msg);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر الاتصال. تحقق من الإنترنت وحاول مرة أخرى');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _step(String n, String t, bool active) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? brandDark : brandGoldLight,
                shape: BoxShape.circle,
                border: active
                    ? null
                    : Border.all(color: const Color(0x66D4AF37)),
              ),
              child: Text(n,
                  style: TextStyle(
                      color: active ? brandGold : brandGoldDark,
                      fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(t,
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: active ? brandDark : const Color(0xFF374151))),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text('استعادة كلمة المرور',
            style: TextStyle(fontWeight: FontWeight.w800, color: brandDark)),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: brandGoldLight,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0x66D4AF37)),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 16,
                      backgroundColor: brandDark,
                      child: Icon(Icons.info_outline,
                          size: 18, color: brandGold),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'أدخل رقمك واسمك المسجّل واختر كلمة مرور جديدة. سيصل الطلب إلى الإدارة للتحقق منه واعتماده.',
                        style: TextStyle(
                            color: Color(0xFF5C470C),
                            fontWeight: FontWeight.w600,
                            height: 1.6),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (_done)
                brandCard(
                  Column(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: brandGoldLight,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: const Icon(Icons.check_circle_outline,
                            size: 32, color: Color(0xFFB89225)),
                      ),
                      const SizedBox(height: 12),
                      const Text('تم إرسال طلبك للإدارة بنجاح',
                          style: TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      const Text(
                        'طلبك قيد المراجعة الآن. فور الاعتماد ستتمكن من الدخول بكلمة المرور الجديدة.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Color(0xFF6B7280), height: 1.7),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(46),
                                foregroundColor: const Color(0xFF374151),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              onPressed: () => setState(() => _done = false),
                              child: const Text('تعديل البيانات'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              style: brandButton().copyWith(
                                  minimumSize: const WidgetStatePropertyAll(
                                      Size.fromHeight(46))),
                              onPressed: () => Navigator.pop(context),
                              child: const Text('العودة للدخول',
                                  style: TextStyle(fontSize: 14)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  border: brandGold,
                  w: 2,
                )
              else
                brandCard(Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    brandLabeled(
                      'رقم المستخدم',
                      TextField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                        decoration: brandDec(Icons.smartphone_outlined,
                            hint: '77XXXXXXX'),
                      ),
                    ),
                    const SizedBox(height: 14),
                    brandLabeled(
                      'الاسم المسجّل',
                      TextField(
                        controller: _name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                        decoration: brandDec(Icons.person_outline,
                            hint: 'الاسم الكامل المسجّل'),
                      ),
                    ),
                    const SizedBox(height: 14),
                    brandLabeled(
                      'كلمة المرور الجديدة',
                      TextField(
                        controller: _pass,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
                        ],
                        obscureText: !_show,
                        autocorrect: false,
                        enableSuggestions: false,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                        decoration: brandDec(
                          Icons.key_outlined,
                          hint: 'اكتب كلمة المرور الجديدة',
                          suffix: IconButton(
                            icon: Icon(_show
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined),
                            onPressed: () => setState(() => _show = !_show),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6, right: 4),
                      child: Text(passwordRule,
                          style: const TextStyle(
                              fontSize: 12, color: Color(0xFF6B7280))),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(_error!,
                            style: const TextStyle(color: Color(0xFFB91C1C))),
                      ),
                    const SizedBox(height: 16),
                    FilledButton(
                      style: brandButton(),
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: brandGold))
                          : const Text('إرسال الطلب'),
                    ),
                  ],
                )),
              const SizedBox(height: 16),
              brandCard(Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('آلية اعتماد كلمة المرور الجديدة:',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF9CA3AF))),
                  _step('١', 'الإدارة تراجع الطلب وتعتمده', true),
                  _step('٢', 'تُعتمد كلمة المرور الجديدة', false),
                  _step('٣', 'سجّل الدخول بكلمة المرور الجديدة', false),
                ],
              )),
            ],
          ),
        ),
      ),
    );
  }
}
