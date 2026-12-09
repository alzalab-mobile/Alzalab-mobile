import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_drawer.dart';
import 'app_lock.dart';
import 'app_state.dart';
import 'brand.dart';
import 'config.dart';
import 'forgot_password_page.dart';
import 'logo_data.dart';
import 'messages_page.dart';
import 'unbooked_entries.dart';
import 'modules_home.dart';
import 'notify_service.dart';
import 'push_service.dart';
import 'register_page.dart';
import 'splash_page.dart';
import 'tasks_schedule_page.dart';
import 'users_admin_page.dart';
import 'registrations_page.dart';
import 'utils.dart';

String? _cairoFamily;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _Boot());
}

/// يعرض شاشة الإقلاع (الشعار والحلقة الذهبية المتحركة) أثناء تجهيز التطبيق.
class _Boot extends StatefulWidget {
  const _Boot();

  @override
  State<_Boot> createState() => _BootState();
}

class _BootState extends State<_Boot> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final started = DateTime.now();
    try {
      _cairoFamily = GoogleFonts.cairo().fontFamily;
      GoogleFonts.cairo(fontWeight: FontWeight.bold);
      await GoogleFonts.pendingFonts();
    } catch (_) {}
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
    final left = 900 - DateTime.now().difference(started).inMilliseconds;
    if (left > 0) await Future<void>.delayed(Duration(milliseconds: left));
    if (mounted) setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return const ExpenseApp();
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: AppSplash(),
    );
  }
}

final supabase = Supabase.instance.client;

final _logoBytes = base64Decode(logoBase64);

const emailDomain = 'users.example.com';
const secureStorage = FlutterSecureStorage();

String normalizePhone(String input) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  var s = input;
  for (var i = 0; i < arabic.length; i++) {
    s = s.replaceAll(arabic[i], '$i');
  }
  var d = s.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('00967')) {
    d = d.substring(5);
  } else if (d.startsWith('967') && d.length > 9) {
    d = d.substring(3);
  }
  if (d.startsWith('0')) d = d.substring(1);
  return d;
}

String phoneToEmail(String phone) => '${normalizePhone(phone)}@$emailDomain';

const roleNames = {
  'manager': 'مدير',
  'deputy': 'نائب',
  'cashier': 'أمين صندوق',
  'storekeeper': 'أمين مخازن',
  'employee': 'موظف',
};

final navKey = GlobalKey<NavigatorState>();

class ExpenseApp extends StatelessWidget {
  const ExpenseApp({super.key});

  @override
  Widget build(BuildContext context) {
    NotifyService.instance.navKey = navKey;
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: brandGold).copyWith(
        primary: brandDark,
        onPrimary: brandGold,
        secondary: brandGold,
      ),
      scaffoldBackgroundColor: brandBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        titleTextStyle: TextStyle(
            fontSize: 17, fontWeight: FontWeight.w800, color: brandDark),
      ),
    );
    return MaterialApp(
      title: 'الزلب موبايل',
      navigatorKey: navKey,
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: base.copyWith(
        textTheme: base.textTheme.apply(fontFamily: _cairoFamily),
        primaryTextTheme: base.primaryTextTheme.apply(fontFamily: _cairoFamily),
      ),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: supabase.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = supabase.auth.currentSession;
        return session == null
            ? const LoginPage()
            : const AppLockGate(child: HomePage());
      },
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _phone = TextEditingController();
  final _phoneFocus = FocusNode();
  final _password = TextEditingController();
  bool _loading = false;
  bool _remember = true;
  bool _showPass = false;
  String? _error;
  List<String> _savedPhones = [];

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    try {
      final phone = await secureStorage.read(key: 'phone');
      final pass = await secureStorage.read(key: 'pass');
      final list = await secureStorage.read(key: 'phones');
      if (!mounted) return;
      if (list != null) {
        _savedPhones = List<String>.from(jsonDecode(list) as List);
      }
      if (phone != null) _phone.text = phone;
      if (pass != null) _password.text = pass;
      setState(() => _remember = pass != null || phone == null);
    } catch (_) {}
  }

  Future<void> _savePhone(String phone) async {
    final list = [phone, ..._savedPhones.where((p) => p != phone)];
    if (list.length > 6) list.removeRange(6, list.length);
    _savedPhones = list;
    await secureStorage.write(key: 'phones', value: jsonEncode(list));
  }

  @override
  void dispose() {
    _phone.dispose();
    _phoneFocus.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final phone = _phone.text.trim();
    final pass = _password.text.trim();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await supabase.auth.signInWithPassword(
        email: phoneToEmail(phone),
        password: pass,
      );
      try {
        await _savePhone(normalizePhone(phone));
        await secureStorage.write(key: 'phone', value: phone);
        if (_remember) {
          await secureStorage.write(key: 'pass', value: pass);
        } else {
          await secureStorage.delete(key: 'pass');
        }
      } catch (_) {}
    } on AuthException catch (e) {
      var msg = e.statusCode == '400'
          ? 'رقم الجوال أو كلمة المرور غير صحيحة'
          : 'تعذّر تسجيل الدخول (${e.statusCode ?? '-'}): ${e.message}';
      if (e.statusCode == '400') {
        try {
          final st = await supabase.rpc('registration_state', params: {
            'p_phone': normalizePhone(phone),
            'p_password': pass,
          });
          if (st == 'pending') {
            msg = 'طلب تسجيلك قيد المراجعة من الإدارة. '
                'سيمكنك الدخول بعد الاعتماد.';
          } else if (st == 'rejected') {
            msg = 'تم رفض طلب التسجيل. تواصل مع الإدارة.';
          } else if (st == 'reset_pending') {
            msg = 'طلب تغيير كلمة المرور قيد المراجعة. '
                'ستعمل كلمة المرور الجديدة بعد اعتماد الإدارة.';
          } else if (st == 'reset_rejected') {
            msg = 'تم رفض طلب تغيير كلمة المرور. استخدم كلمة مرورك القديمة أو تواصل مع الإدارة.';
          }
        } catch (_) {}
      }
      if (mounted) setState(() => _error = msg);
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'تعذّر الاتصال. تحقق من الإنترنت وحاول مرة أخرى: $e');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      backgroundColor: brandBg,
      body: SingleChildScrollView(
        child: Column(
          children: [
            // الرأس الداكن
            Container(
              width: double.infinity,
              color: brandDark,
              padding: EdgeInsets.fromLTRB(24, top + 28, 24, 64),
              child: Column(
                children: [
                  Image.memory(_logoBytes,
                      width: 132,
                      height: 132,
                      fit: BoxFit.contain,
                      gaplessPlayback: true),
                  const SizedBox(height: 10),
                  const Text('الزلب موبايل',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0x0DFFFFFF),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0x1AFFFFFF)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircleAvatar(radius: 3.5, backgroundColor: brandGold),
                        SizedBox(width: 8),
                        Text('مرحباً بعودتك',
                            style: TextStyle(
                                color: brandGold,
                                fontWeight: FontWeight.w800,
                                fontSize: 14)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text('قم بتسجيل الدخول للمتابعة إلى النظام',
                      style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 13)),
                ],
              ),
            ),
            // المحتوى الفاتح المتداخل مع الرأس
            Transform.translate(
              offset: const Offset(0, -32),
              child: Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: brandBg,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
                ),
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    children: [
                      brandCard(Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          brandLabeled(
                            'رقم المستخدم',
                            RawAutocomplete<String>(
                              textEditingController: _phone,
                              focusNode: _phoneFocus,
                              optionsBuilder: (v) {
                                final t = v.text.trim();
                                return _savedPhones
                                    .where((p) => p != t && p.contains(t));
                              },
                              onSelected: (v) => _phone.text = v,
                              fieldViewBuilder: (ctx, ctrl, focus, onSubmit) =>
                                  TextField(
                                controller: ctrl,
                                focusNode: focus,
                                keyboardType: TextInputType.phone,
                                textDirection: TextDirection.ltr,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 16),
                                decoration: brandDec(
                                  Icons.smartphone_outlined,
                                  hint: '77XXXXXXX',
                                  suffix: _savedPhones.isEmpty
                                      ? null
                                      : IconButton(
                                          icon: const Icon(
                                              Icons.keyboard_arrow_down),
                                          onPressed: () {
                                            focus.unfocus();
                                            focus.requestFocus();
                                          },
                                        ),
                                ),
                              ),
                              optionsViewBuilder: (ctx, onSelected, options) =>
                                  Align(
                                alignment: Alignment.topCenter,
                                child: Material(
                                  elevation: 6,
                                  borderRadius: BorderRadius.circular(16),
                                  color: Colors.white,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                        maxHeight: 220, maxWidth: 380),
                                    child: ListView(
                                      padding: EdgeInsets.zero,
                                      shrinkWrap: true,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 8),
                                          decoration: const BoxDecoration(
                                            color: brandGoldLight,
                                            borderRadius: BorderRadius.vertical(
                                                top: Radius.circular(16)),
                                          ),
                                          child: const Text(
                                              'الأرقام المحفوظة على الجهاز',
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFF8F6D13))),
                                        ),
                                        for (final o in options)
                                          ListTile(
                                            dense: true,
                                            leading: Container(
                                              width: 32,
                                              height: 32,
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: brandDark,
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              child: const Icon(
                                                  Icons.history,
                                                  size: 18,
                                                  color: brandGold),
                                            ),
                                            title: Text(o,
                                                textDirection:
                                                    TextDirection.ltr,
                                                textAlign: TextAlign.right,
                                                style: const TextStyle(
                                                    fontWeight:
                                                        FontWeight.w800)),
                                            onTap: () => onSelected(o),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          brandLabeled(
                            'كلمة المرور',
                            TextField(
                              controller: _password,
                              obscureText: !_showPass,
                              autocorrect: false,
                              enableSuggestions: false,
                              textCapitalization: TextCapitalization.none,
                              textDirection: TextDirection.ltr,
                              onSubmitted: (_) => _signIn(),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 16),
                              decoration: brandDec(
                                Icons.lock_outline,
                                hint: 'اكتب كلمة المرور',
                                suffix: IconButton(
                                  icon: Icon(_showPass
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined),
                                  onPressed: () =>
                                      setState(() => _showPass = !_showPass),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Transform.scale(
                                scale: 0.75,
                                child: Switch(
                                  value: _remember,
                                  onChanged: (v) => setState(() => _remember = v),
                                  activeColor: brandGold,
                                  activeTrackColor: brandDark,
                                  inactiveThumbColor: Colors.white,
                                  inactiveTrackColor: const Color(0xFFD1D5DB),
                                  trackOutlineColor: WidgetStateProperty.all(
                                      Colors.transparent),
                                ),
                              ),
                              const Expanded(
                                child: Text('تذكرني',
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF4B5563))),
                              ),
                              TextButton(
                                style: TextButton.styleFrom(
                                    foregroundColor: brandGoldDark),
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                      builder: (_) => ForgotPasswordPage(
                                          initialPhone: _phone.text.trim())),
                                ),
                                child: const Text('نسيت كلمة المرور؟',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800)),
                              ),
                            ],
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 6),
                            Text(_error!,
                                style:
                                    const TextStyle(color: Color(0xFFB91C1C))),
                          ],
                          const SizedBox(height: 12),
                          FilledButton(
                            style: brandButton(),
                            onPressed: _loading ? null : _signIn,
                            child: _loading
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: brandGold))
                                : const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text('دخول'),
                                      SizedBox(width: 8),
                                      Icon(Icons.login, size: 20),
                                    ],
                                  ),
                          ),
                        ],
                      )),
                      const SizedBox(height: 40),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('لا تملك حساب؟ ',
                              style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF6B7280))),
                          InkWell(
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                  builder: (_) => const RegisterPage()),
                            ),
                            child: Container(
                              padding: const EdgeInsets.only(bottom: 2),
                              decoration: const BoxDecoration(
                                border: Border(
                                    bottom:
                                        BorderSide(color: brandGold, width: 2)),
                              ),
                              child: const Text('إنشاء حساب',
                                  style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: brandDark)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late Future<Map<String, dynamic>> _profile = _load();

  Future<Map<String, dynamic>> _load() async {
    final p = Map<String, dynamic>.from(await supabase
        .from('profiles')
        .select('full_name, role, phone, avatar')
        .eq('id', supabase.auth.currentUser!.id)
        .single());
    p['pending_regs'] = 0;
    p['suggestions_unread'] = 0;
    await loadPerms();
    refreshMsgCounts();
    refreshTaskCounts();
    NotifyService.instance.start(supabase.auth.currentUser!.id, '${p['role']}',
        name: '${p['full_name'] ?? ''}');
    PushService.instance.register();
    if (can('manage_users')) {
      try {
        final n = await supabase.rpc('pending_registrations_count');
        p['pending_regs'] = (n as num).toInt();
      } catch (_) {}
    }
    if (can('view_suggestions')) {
      try {
        final n = await supabase.rpc('suggestions_unread_count');
        p['suggestions_unread'] = (n as num).toInt();
      } catch (_) {}
    }
    return p;
  }

  @override
  void initState() {
    super.initState();
    appRefresh.addListener(_reload);
  }

  @override
  void dispose() {
    appRefresh.removeListener(_reload);
    NotifyService.instance.stop();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _profile = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _profile,
      builder: (context, snapshot) {
        final done = snapshot.connectionState == ConnectionState.done;
        final data = snapshot.data;
        return Scaffold(
          backgroundColor: brandBg,
          appBar: AppBar(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            centerTitle: true,
            title: const Text('الرئيسية',
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: brandDark)),
            leading: data == null
                ? null
                : Builder(
                    builder: (ctx) => IconButton(
                      tooltip: 'القائمة',
                      style: IconButton.styleFrom(
                        backgroundColor: brandBg,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: Badge(
                        isLabelVisible: (((data['pending_regs'] as int?) ?? 0) +
                                ((data['suggestions_unread'] as int?) ?? 0)) >
                            0,
                        label: Text(
                            '${((data['pending_regs'] as int?) ?? 0) + ((data['suggestions_unread'] as int?) ?? 0)}'),
                        child: const Icon(Icons.menu),
                      ),
                      onPressed: () => Scaffold.of(ctx).openDrawer(),
                    ),
                  ),
            actions: [
              if (data != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: IconButton(
                    tooltip: 'قفل الجلسة',
                    style: IconButton.styleFrom(
                      backgroundColor: brandBg,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.lock_outline, color: brandDark),
                    onPressed: () => AppLock.lockSession(context),
                  ),
                ),
              if (data != null && can('book_accounting'))
                const Padding(
                  padding: EdgeInsetsDirectional.only(end: 6),
                  child: UnbookedButton(),
                ),
              if (data != null && can('tasks_view'))
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: TasksAlertButton(role: '${data['role']}'),
                ),
              if (data != null && can('messages_read'))
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: MessagesButton(role: '${data['role']}'),
                ),
              if (data == null)
                IconButton(
                  tooltip: 'تسجيل الخروج',
                  icon: const Icon(Icons.logout),
                  onPressed: () async {
                    await PushService.instance.unregister();
                    AppLockController.instance.reset();
                    await supabase.auth.signOut();
                  },
                ),
            ],
          ),
          drawer: data == null
              ? null
              : AppDrawer(profile: data, onChanged: _reload),
          body: (!done && data == null)
              ? const Center(child: LogoSpinner(size: 90))
              : snapshot.hasError
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: LoadError(
                          error: snapshot.error,
                          what: 'تعذّر تحميل بياناتك',
                          onRetry: _reload,
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        if (((data!['pending_regs'] as int?) ?? 0) > 0)
                          Material(
                            color: const Color(0xFFFEF3C7),
                            child: InkWell(
                              onTap: () => Navigator.of(context)
                                  .push(MaterialPageRoute(
                                      builder: (_) => UsersAdminPage(
                                          isManager:
                                              data['role'] == 'manager',
                                          pendingRegs:
                                              (data['pending_regs'] as int?) ??
                                                  0)))
                                  .then((_) => _reload()),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 12),
                                child: Row(
                                  children: [
                                    const Icon(Icons.person_add_alt_1,
                                        color: Color(0xFF92400E)),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'لديك ${data['pending_regs']} طلب تسجيل جديد بانتظار المراجعة',
                                        style: const TextStyle(
                                            color: Color(0xFF92400E),
                                            fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                    const Icon(Icons.chevron_left,
                                        color: Color(0xFF92400E)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        Expanded(
                          child: ModulesHome(
                            name: (data!['full_name'] as String?)?.trim() ?? '',
                            roleLabel:
                                roleNames[data['role']] ?? '${data['role']}',
                            role: '${data['role']}',
                          ),
                        ),
                      ],
                    ),
        );
      },
    );
  }
}
