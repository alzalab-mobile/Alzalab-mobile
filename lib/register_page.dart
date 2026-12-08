import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'main.dart' show supabase;

/// حروف إنجليزية أو أرقام فقط، ولا تقل عن 5
final passwordRegex = RegExp(r'^[A-Za-z0-9]{5,}$');

const passwordRule =
    'حروف إنجليزية أو أرقام فقط، ولا تقل عن 5 (مثل ab123 أو 12345)';

final _nameRegex = RegExp(r'^[A-Za-zء-ي ]+$');

String latinDigits(String input) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  var s = input;
  for (var i = 0; i < arabic.length; i++) {
    s = s.replaceAll(arabic[i], '$i');
  }
  return s;
}

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _pass = TextEditingController();
  bool _show = false;
  bool _busy = false;
  bool _done = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _pass.dispose();
    super.dispose();
  }

  String? _validate(String name, String phone, String pass) {
    if (name.isEmpty || !_nameRegex.hasMatch(name)) {
      return 'الاسم يجب أن يكون حروفاً فقط (بدون أرقام أو رموز)';
    }
    if (name.length < 8) return 'الاسم لا يقل عن 8 أحرف';
    if (!RegExp(r'^[0-9]{9}$').hasMatch(phone)) {
      return 'رقم المستخدم يتكوّن من 9 أرقام فقط';
    }
    if (phone.startsWith('0')) return 'رقم المستخدم لا يبدأ بصفر';
    if (!passwordRegex.hasMatch(pass)) return 'كلمة المرور: $passwordRule';
    return null;
  }

  Future<void> _submit() async {
    final name = _name.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final phone = latinDigits(_phone.text.trim());
    final pass = _pass.text.trim();
    final bad = _validate(name, phone, pass);
    if (bad != null) {
      setState(() => _error = bad);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await supabase.rpc('request_registration',
          params: {'p_name': name, 'p_phone': phone, 'p_password': pass});
      if (mounted) setState(() => _done = true);
    } on PostgrestException catch (e) {
      final m = e.message;
      String t;
      if (m.contains('phone already registered')) {
        t = 'رقم المستخدم هذا مسجّل مسبقاً';
      } else if (m.contains('registration already pending')) {
        t = 'لديك طلب تسجيل بهذا الرقم قيد المراجعة بالفعل';
      } else if (m.contains('too many pending')) {
        t = 'تعذّر استقبال الطلب حالياً، تواصل مع الإدارة';
      } else {
        t = 'تعذّر إرسال الطلب، تحقّق من البيانات وحاول مرة أخرى';
      }
      if (mounted) setState(() => _error = t);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر الاتصال. تحقق من الإنترنت وحاول مرة أخرى');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تسجيل مستخدم جديد')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: _done ? _success(context) : _form(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _success(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 24),
        const Icon(Icons.check_circle_outline,
            size: 84, color: Color(0xFF9A7818)),
        const SizedBox(height: 16),
        const Text('تم استلام طلبك',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        const Text(
          'سيتم مراجعة الطلب واعتماده في أقرب وقت، وتحديد وظيفتك وصلاحياتك من الإدارة.\n'
          'بعد الاعتماد يمكنك تسجيل الدخول برقم المستخدم وكلمة المرور التي أدخلتها.',
          textAlign: TextAlign.center,
          style: TextStyle(height: 1.6, color: Color(0xFF5B6572)),
        ),
        const SizedBox(height: 28),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('العودة إلى تسجيل الدخول'),
          ),
        ),
      ],
    );
  }

  Widget _form() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'أدخل بياناتك وسيصل طلبك إلى الإدارة للمراجعة والاعتماد.',
          style: TextStyle(color: Color(0xFF5B6572), height: 1.5),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _name,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[A-Za-zء-ي ]')),
          ],
          decoration: const InputDecoration(
            labelText: 'اسم المستخدم',
            helperText: 'حروف فقط، لا يقل عن 8 أحرف',
            border: OutlineInputBorder(),
            filled: true,
            fillColor: Colors.white,
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.number,
          textDirection: TextDirection.ltr,
          maxLength: 9,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩]'))],
          decoration: const InputDecoration(
            labelText: 'رقم المستخدم',
            helperText: '9 أرقام فقط بدون رموز',
            counterText: '',
            border: OutlineInputBorder(),
            filled: true,
            fillColor: Colors.white,
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _pass,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
          ],
          obscureText: !_show,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.none,
          textDirection: TextDirection.ltr,
          maxLength: 32,
          decoration: InputDecoration(
            labelText: 'كلمة المرور',
            helperText: 'حروف إنجليزية أو أرقام فقط، ولا تقل عن 5',
            helperMaxLines: 2,
            counterText: '',
            border: const OutlineInputBorder(),
            filled: true,
            fillColor: Colors.white,
            suffixIcon: IconButton(
              icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
              onPressed: () => setState(() => _show = !_show),
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C))),
        ],
        const SizedBox(height: 20),
        SizedBox(
          height: 52,
          child: FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('إرسال طلب التسجيل',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          ),
        ),
      ],
    );
  }
}
