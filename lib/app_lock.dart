import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'brand.dart';
import 'main.dart' show secureStorage, supabase;
import 'push_service.dart';
import 'utils.dart';

/// وحدة تحكم بقفل الجلسة داخل التطبيق (تُستدعى عند النقر على زر القفل مباشرة).
class AppLockController extends ChangeNotifier {
  AppLockController._();
  static final instance = AppLockController._();

  bool _locked = false;
  bool get locked => _locked;

  void lockNow() {
    if (!_locked) {
      _locked = true;
      notifyListeners();
    }
  }

  void unlockNow() {
    if (_locked) {
      _locked = false;
      notifyListeners();
    }
  }

  void reset() {
    _locked = false;
    notifyListeners();
  }
}

/// إعداد «قفل التطبيق بالبصمة» وقفل الجلسة المباشر (خاص بالجهاز، يُحفظ في التخزين المشفّر).
class AppLock {
  static const _key = 'app_lock_bio';
  static const _store = FlutterSecureStorage();
  static final LocalAuthentication _auth = LocalAuthentication();

  /// هل يدعم الجهاز بصمة/قفل شاشة؟
  static Future<bool> supported() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  static Future<bool> enabled() async {
    try {
      return (await _store.read(key: _key)) == '1';
    } catch (_) {
      return false;
    }
  }

  static Future<void> setEnabled(bool v) async {
    try {
      if (v) {
        await _store.write(key: _key, value: '1');
      } else {
        await _store.delete(key: _key);
      }
    } catch (_) {}
  }

  /// يطلب البصمة (أو قفل الجهاز). true عند النجاح.
  static Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(localizedReason: reason);
    } catch (_) {
      return false;
    }
  }

  /// يقفل التطبيق مباشرة عند النقر على أيقونة القفل.
  static Future<void> lockSession([BuildContext? context]) async {
    AppLockController.instance.lockNow();
  }
}

/// يغلّف الشاشة الرئيسية: يقفل فوراً عند الضغط على زر القفل، أو عند الفتح/الغياب إذا كانت البصمة مفعّلة.
/// للعودة: يُدخل المستخدم كلمة مرور حسابه أو يستخدم البصمة إذا كانت مفعّلة.
class AppLockGate extends StatefulWidget {
  final Widget child;
  const AppLockGate({super.key, required this.child});
  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  static const _grace = Duration(minutes: 1);
  bool _checking = true;
  bool _bioOn = false;
  bool _prompting = false;
  bool _verifyingPass = false;
  bool _showPass = false;
  String? _passError;
  DateTime? _pausedAt;
  final _passC = TextEditingController();

  bool get _locked => AppLockController.instance.locked;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppLockController.instance.addListener(_onLockChange);
    _init();
  }

  @override
  void dispose() {
    _passC.dispose();
    AppLockController.instance.removeListener(_onLockChange);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onLockChange() {
    if (!mounted) return;
    if (_locked) {
      _passC.clear();
      _passError = null;
      _refreshBioAndPrompt();
    }
    setState(() {});
  }

  Future<void> _refreshBioAndPrompt() async {
    final on = await AppLock.enabled() && await AppLock.supported();
    if (!mounted) return;
    setState(() => _bioOn = on);
    if (on) _promptBio();
  }

  Future<void> _init() async {
    final on = await AppLock.enabled() && await AppLock.supported();
    if (!mounted) return;
    _bioOn = on;
    if (on) {
      AppLockController.instance.lockNow();
    }
    setState(() => _checking = false);
    if (on) _promptBio();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _pausedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final at = _pausedAt;
      _pausedAt = null;
      if (_prompting || at == null) return;
      if (DateTime.now().difference(at) >= _grace) _relock();
    }
  }

  Future<void> _relock() async {
    final on = await AppLock.enabled() && await AppLock.supported();
    if (!on || !mounted) return;
    setState(() {
      _bioOn = true;
      _passC.clear();
      _passError = null;
    });
    AppLockController.instance.lockNow();
    _promptBio();
  }

  Future<void> _promptBio() async {
    if (_prompting || !_bioOn) return;
    _prompting = true;
    final ok = await AppLock.authenticate('أكّد هويتك لفتح الزلب موبايل');
    _prompting = false;
    _pausedAt = null;
    if (ok && mounted) {
      _passC.clear();
      _passError = null;
      AppLockController.instance.unlockNow();
    }
  }

  Future<void> _unlockWithPassword() async {
    final pass = _passC.text.trim();
    if (pass.isEmpty) {
      setState(() => _passError = 'أدخل كلمة المرور');
      return;
    }
    final email = supabase.auth.currentUser?.email;
    if (email == null) {
      await _signOut();
      return;
    }
    setState(() {
      _verifyingPass = true;
      _passError = null;
    });
    try {
      await supabase.auth.signInWithPassword(email: email, password: pass);
      if (!mounted) return;
      _passC.clear();
      AppLockController.instance.unlockNow();
    } on AuthException {
      if (mounted) {
        setState(() => _passError = 'كلمة المرور غير صحيحة');
      }
    } catch (e) {
      if (isOfflineError(e)) {
        try {
          final saved = await secureStorage.read(key: 'pass');
          if (saved != null && saved == pass) {
            if (!mounted) return;
            _passC.clear();
            AppLockController.instance.unlockNow();
            return;
          }
        } catch (_) {}
        if (mounted) {
          setState(() => _passError = offlineMessage);
        }
      } else if (mounted) {
        setState(() => _passError = 'تعذّر التحقق من كلمة المرور');
      }
    } finally {
      if (mounted) setState(() => _verifyingPass = false);
    }
  }

  Future<void> _signOut() async {
    await PushService.instance.unregister();
    AppLockController.instance.reset();
    await supabase.auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(
        backgroundColor: brandDark,
        body: Center(child: CircularProgressIndicator(color: brandGold)),
      );
    }
    return PopScope(
      canPop: !_locked,
      child: Stack(
        children: [
          Offstage(offstage: _locked, child: widget.child),
          if (_locked)
            Positioned.fill(
              child: Scaffold(
                backgroundColor: brandDark,
                body: SafeArea(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(26),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 400),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withOpacity(0.06),
                                border: Border.all(
                                    color: brandGold.withOpacity(0.55)),
                              ),
                              child: const Icon(Icons.lock_outline,
                                  size: 36, color: brandGold),
                            ),
                            const SizedBox(height: 14),
                            const Text('الزلب موبايل',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900)),
                            const SizedBox(height: 6),
                            Text(
                              _bioOn
                                  ? 'أدخل كلمة المرور أو افتح بالبصمة'
                                  : 'التطبيق مقفل — أدخل كلمة مرور حسابك للعودة',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 13.5),
                            ),
                            const SizedBox(height: 24),
                            TextField(
                              controller: _passC,
                              obscureText: !_showPass,
                              autocorrect: false,
                              enableSuggestions: false,
                              textCapitalization: TextCapitalization.none,
                              textDirection: TextDirection.ltr,
                              onSubmitted: (_) => _unlockWithPassword(),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16),
                              decoration: InputDecoration(
                                hintText: 'كلمة مرور المستخدم',
                                hintStyle:
                                    const TextStyle(color: Colors.white38),
                                prefixIcon: const Icon(Icons.key_outlined,
                                    color: brandGold),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _showPass
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    color: Colors.white70,
                                  ),
                                  onPressed: () =>
                                      setState(() => _showPass = !_showPass),
                                ),
                                filled: true,
                                fillColor: Colors.white.withOpacity(0.08),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide:
                                      const BorderSide(color: Colors.white24),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                      color: brandGold, width: 1.6),
                                ),
                              ),
                            ),
                            if (_passError != null) ...[
                              const SizedBox(height: 10),
                              Text(
                                _passError!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Color(0xFFFCA5A5), fontSize: 13),
                              ),
                            ],
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: brandGold,
                                  foregroundColor: brandDark,
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16)),
                                  textStyle: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900),
                                ),
                                onPressed: _verifyingPass
                                    ? null
                                    : _unlockWithPassword,
                                child: _verifyingPass
                                    ? const SizedBox(
                                        width: 22,
                                        height: 22,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2, color: brandDark),
                                      )
                                    : const Text('فتح التطبيق'),
                              ),
                            ),
                            if (_bioOn) ...[
                              const SizedBox(height: 22),
                              InkWell(
                                borderRadius: BorderRadius.circular(60),
                                onTap: _promptBio,
                                child: Container(
                                  width: 82,
                                  height: 82,
                                  decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                          color: brandGold, width: 2)),
                                  child: const Icon(Icons.fingerprint,
                                      size: 48, color: brandGold),
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text('الدخول بالبصمة',
                                  style: TextStyle(
                                      color: Colors.white70, fontSize: 13)),
                            ],
                            const SizedBox(height: 20),
                            TextButton(
                              onPressed: _signOut,
                              child: const Text(
                                'تسجيل الخروج / تغيير الحساب',
                                style: TextStyle(color: Colors.white60),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// مفتاح تشغيل/إيقاف القفل بالبصمة في صفحة «حسابي».
class AppLockTile extends StatefulWidget {
  const AppLockTile({super.key});
  @override
  State<AppLockTile> createState() => _AppLockTileState();
}

class _AppLockTileState extends State<AppLockTile> {
  bool _on = false;
  bool _supported = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await AppLock.supported();
    final e = await AppLock.enabled();
    if (mounted) {
      setState(() {
        _supported = s;
        _on = e && s;
        _loading = false;
      });
    }
  }

  Future<void> _toggle(bool v) async {
    final ok = await AppLock.authenticate(
        v ? 'أكّد البصمة لتفعيل قفل التطبيق' : 'أكّد البصمة لإيقاف قفل التطبيق');
    if (!ok) return;
    await AppLock.setEnabled(v);
    if (mounted) setState(() => _on = v);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.fingerprint),
          title: const Text('قفل التطبيق بالبصمة'),
          subtitle: Text(
            _supported
                ? 'تُطلب البصمة عند فتح التطبيق أو العودة من الخلفية (أو استخدم كلمة مرورك)'
                : 'الجهاز لا يدعم البصمة أو قفل الشاشة غير مفعّل',
            style: const TextStyle(fontSize: 12),
          ),
          value: _on,
          onChanged: (_loading || !_supported) ? null : _toggle,
        ),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.lock_outline, color: brandGoldDark),
          title: const Text('قفل التطبيق الآن'),
          subtitle: const Text(
            'يقفل الجلسة فوراً ويعود بكلمة مرورك أو البصمة',
            style: TextStyle(fontSize: 12),
          ),
          trailing: const Icon(Icons.chevron_left),
          onTap: () {
            Navigator.of(context).pop();
            AppLockController.instance.lockNow();
          },
        ),
      ],
    );
  }
}
