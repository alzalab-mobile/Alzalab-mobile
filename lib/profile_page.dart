import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_drawer.dart';
import 'app_lock.dart';
import 'main.dart';

final passwordRule = RegExp(r'^[A-Za-z0-9]{5,}$');

class ProfilePage extends StatefulWidget {
  final Map<String, dynamic> profile;
  const ProfilePage({super.key, required this.profile});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _newPass = TextEditingController();
  final _confirm = TextEditingController();
  String? _avatar;
  bool _busyPhoto = false;
  bool _busyPass = false;

  @override
  void initState() {
    super.initState();
    _avatar = widget.profile['avatar_url'] as String?;
  }

  @override
  void dispose() {
    _newPass.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _msg(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error ? const Color(0xFFB91C1C) : null,
      ),
    );
  }

  Future<void> _pickPhoto() async {
    setState(() => _busyPhoto = true);
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 80,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final uid = supabase.auth.currentUser!.id;
      final path = '$uid/avatar.jpg';
      await supabase.storage.from('avatars').uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(
              upsert: true,
              contentType: 'image/jpeg',
            ),
          );
      final url = supabase.storage.from('avatars').getPublicUrl(path);
      final busted = '$url?t=${DateTime.now().millisecondsSinceEpoch}';
      await supabase.rpc('set_my_avatar', params: {'p_url': busted});
      if (mounted) setState(() => _avatar = busted);
      _msg('تم تحديث الصورة');
    } catch (e) {
      _msg('تعذّر رفع الصورة: $e', error: true);
    } finally {
      if (mounted) setState(() => _busyPhoto = false);
    }
  }

  Future<void> _changePassword() async {
    final p = _newPass.text.trim();
    if (!passwordRule.hasMatch(p)) {
      _msg('كلمة المرور: حروف إنجليزية أو أرقام فقط، ولا تقل عن 5', error: true);
      return;
    }
    if (p != _confirm.text.trim()) {
      _msg('تأكيد كلمة المرور غير مطابق', error: true);
      return;
    }
    setState(() => _busyPass = true);
    try {
      await supabase.auth.updateUser(UserAttributes(password: p));
      try {
        if (await secureStorage.read(key: 'pass') != null) {
          await secureStorage.write(key: 'pass', value: p);
        }
      } catch (_) {}
      _newPass.clear();
      _confirm.clear();
      _msg('تم تغيير كلمة المرور');
    } catch (e) {
      _msg('تعذّر تغيير كلمة المرور: $e', error: true);
    } finally {
      if (mounted) setState(() => _busyPass = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = (widget.profile['full_name'] as String?)?.trim() ?? '';
    final phone = (widget.profile['phone'] as String?) ?? '';
    final role = widget.profile['role'] as String? ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('حسابي')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: Stack(
              children: [
                UserAvatar(url: _avatar, name: name, radius: 56),
                Positioned(
                  bottom: 0,
                  left: 0,
                  child: Material(
                    color: const Color(0xFF9A7818),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _busyPhoto ? null : _pickPhoto,
                      child: Padding(
                        padding: const EdgeInsets.all(9),
                        child: _busyPhoto
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(
                                Icons.photo_camera_outlined,
                                size: 18,
                                color: Colors.white,
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text(
              name,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            elevation: 0,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: const Text('الصفة'),
                  trailing: Text(roleNames[role] ?? role),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.phone_outlined),
                  title: const Text('رقم المستخدم'),
                  trailing: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(phone),
                  ),
                ),
                const Divider(height: 1),
                const AppLockTile(),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            'تغيير كلمة المرور',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _newPass,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
            ],
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'كلمة المرور الجديدة (5 حروف أو أرقام فأكثر)',
              border: OutlineInputBorder(),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _confirm,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
            ],
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'تأكيد كلمة المرور',
              border: OutlineInputBorder(),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: FilledButton(
              onPressed: _busyPass ? null : _changePassword,
              child: _busyPass
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('حفظ كلمة المرور'),
            ),
          ),
        ],
      ),
    );
  }
}
