import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'main.dart' show supabase, roleNames;
import 'notify_service.dart';
import 'register_page.dart' show latinDigits;
import 'app_state.dart' show notifyChanged;
import 'utils.dart' show confirmDialog;

class RegistrationsPage extends StatefulWidget {
  final bool embedded;
  const RegistrationsPage({super.key, this.embedded = false});

  @override
  State<RegistrationsPage> createState() => _RegistrationsPageState();
}

class _RegistrationsPageState extends State<RegistrationsPage> {
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final r = await supabase.rpc('list_registrations');
    return (r as List).cast<Map<String, dynamic>>();
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
    notifyChanged();
  }

  String _date(String? iso) {
    final d = DateTime.tryParse(iso ?? '')?.toLocal();
    if (d == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}/${two(d.month)}/${two(d.day)}  ${two(d.hour)}:${two(d.minute)}';
  }

  void _toast(String t, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(t),
        backgroundColor: error ? const Color(0xFFB91C1C) : null));
  }

  String _err(Object e) {
    final s = e.toString();
    if (s.contains('phone already registered')) return 'رقم المستخدم مسجّل مسبقاً';
    if (s.contains('request not pending')) return 'تمت معالجة هذا الطلب سابقاً';
    if (s.contains('not allowed')) return 'ليست لديك صلاحية';
    return 'تعذّر تنفيذ العملية';
  }

  Future<void> _approve(Map<String, dynamic> r) async {
    if (r['kind'] == 'reset') {
      final yes = await confirmDialog(
        context,
        title: 'اعتماد تغيير كلمة المرور',
        message: 'اعتماد كلمة المرور الجديدة التي طلبها ${r['full_name']}؟',
        confirmText: 'اعتماد',
      );
      if (!yes) return;
      try {
        await supabase.rpc('approve_reset', params: {'p_id': r['id']});
        unawaited(NotifyService.instance.dismissEverywhere('reg:${r['id']}', tab: 'registrations', requestId: '${r['id']}'));
        _toast('تم اعتماد كلمة المرور الجديدة');
      } catch (e) {
        _toast(_err(e), error: true);
      }
      _reload();
      return;
    }
    final res = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: _ApproveSheet(name: '${r['full_name']}', phone: '${r['phone']}'),
      ),
    );
    if (res == null) return;
    try {
      await supabase.rpc('approve_registration', params: {
        'p_id': r['id'],
        'p_role': res['role'],
        'p_cap': res['cap'],
      });
      unawaited(NotifyService.instance.dismissEverywhere('reg:${r['id']}', tab: 'registrations', requestId: '${r['id']}'));
      _toast('تم اعتماد المستخدم، يمكنه الدخول الآن');
    } catch (e) {
      _toast(_err(e), error: true);
    }
    _reload();
  }

  Future<void> _reject(Map<String, dynamic> r) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('رفض طلب التسجيل'),
        content: TextField(
          controller: c,
          maxLines: 2,
          decoration: const InputDecoration(
              labelText: 'سبب الرفض (اختياري)', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('تراجع')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB91C1C)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('رفض'),
          ),
        ],
      ),
    );
    final reason = c.text.trim();
    if (ok != true) return;
    try {
      await supabase.rpc(
          r['kind'] == 'reset' ? 'reject_reset' : 'reject_registration',
          params: {
            'p_id': r['id'],
            'p_reason': reason.isEmpty ? null : reason,
          });
      unawaited(NotifyService.instance.dismissEverywhere('reg:${r['id']}', tab: 'registrations', requestId: '${r['id']}'));
      _toast('تم رفض الطلب');
    } on PostgrestException catch (e) {
      _toast(_err(e.message), error: true);
    } catch (e) {
      _toast(_err(e), error: true);
    }
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(title: const Text('طلبات التسجيل')),
      body: RefreshIndicator(
        onRefresh: () async {
          _reload();
          await _future;
        },
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _future,
          builder: (context, s) {
            if (s.connectionState != ConnectionState.done) {
              return ListView(children: const [
                Padding(
                    padding: EdgeInsets.all(48),
                    child: Center(child: CircularProgressIndicator())),
              ]);
            }
            if (s.hasError) {
              return ListView(padding: const EdgeInsets.all(24), children: [
                Text('تعذّر التحميل\n${s.error}',
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(color: Color(0xFFB91C1C))),
              ]);
            }
            final rows = s.data!;
            if (rows.isEmpty) {
              return ListView(children: const [
                Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(
                      child: Text('لا توجد طلبات تسجيل جديدة',
                          style: TextStyle(color: Color(0xFF5B6572)))),
                ),
              ]);
            }
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                for (final r in rows)
                  Card(
                    elevation: 0,
                    color: Colors.white,
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (r['kind'] == 'reset')
                            const Padding(
                              padding: EdgeInsets.only(bottom: 4),
                              child: Text('طلب تغيير كلمة المرور',
                                  style: TextStyle(
                                      color: Color(0xFF92400E),
                                      fontWeight: FontWeight.w700)),
                            ),
                          Text('${r['full_name']}',
                              style: const TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 4),
                          Text('رقم المستخدم: ${r['phone']}',
                              style: const TextStyle(
                                  color: Color(0xFF9A7818),
                                  fontWeight: FontWeight.w600)),
                          Text(_date(r['created_at'] as String?),
                              style: const TextStyle(
                                  color: Color(0xFF5B6572), fontSize: 12)),
                          const SizedBox(height: 12),
                          Row(children: [
                            Expanded(
                              child: FilledButton(
                                onPressed: () => _approve(r),
                                child: Text(r['kind'] == 'reset' ? 'اعتماد' : 'مراجعة واعتماد'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFFB91C1C)),
                                onPressed: () => _reject(r),
                                child: const Text('رفض'),
                              ),
                            ),
                          ]),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ApproveSheet extends StatefulWidget {
  final String name;
  final String phone;
  const _ApproveSheet({required this.name, required this.phone});

  @override
  State<_ApproveSheet> createState() => _ApproveSheetState();
}

class _ApproveSheetState extends State<_ApproveSheet> {
  String _role = 'employee';
  final _cap = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _cap.dispose();
    super.dispose();
  }

  void _ok() {
    final t = latinDigits(_cap.text.trim()).replaceAll(',', '');
    num? cap;
    if (t.isNotEmpty) {
      cap = num.tryParse(t);
      if (cap == null || cap < 0) {
        setState(() => _error = 'السقف الشهري غير صحيح');
        return;
      }
    }
    Navigator.pop(context, {'role': _role, 'cap': cap});
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('اعتماد المستخدم',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text('${widget.name} • ${widget.phone}',
                style: const TextStyle(color: Color(0xFF5B6572))),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              value: _role,
              decoration: const InputDecoration(
                  labelText: 'الوظيفة / الصلاحية',
                  border: OutlineInputBorder()),
              items: [
                for (final e in roleNames.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _role = v ?? _role),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _cap,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'السقف الشهري (ر.ي) — فارغ = بدون سقف',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!,
                    style: const TextStyle(color: Color(0xFFB91C1C))),
              ),
            const SizedBox(height: 16),
            SizedBox(
              height: 50,
              child: FilledButton(
                  onPressed: _ok, child: const Text('اعتماد وتفعيل الحساب')),
            ),
          ],
        ),
      ),
    );
  }
}
