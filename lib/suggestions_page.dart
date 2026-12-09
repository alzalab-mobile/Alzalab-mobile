import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_state.dart';
import 'brand.dart';
import 'main.dart' show supabase, roleNames;
import 'notify_service.dart';
import 'utils.dart';

/// نافذة كتابة/تعديل اقتراح. تُرجع النص أو null عند التراجع.
Future<String?> _askSuggestionText(BuildContext context,
    {String initial = '', required String title}) {
  final c = TextEditingController(text: initial);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(ctx).viewInsets.bottom,
          left: 16,
          right: 16,
          top: 16),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: brandDark)),
              const SizedBox(height: 10),
              TextField(
                controller: c,
                autofocus: true,
                minLines: 5,
                maxLines: 10,
                maxLength: 2000,
                decoration: brandDecPlain(hint: 'اكتب هنا...'),
              ),
              const SizedBox(height: 8),
              FilledButton(
                style: brandButton(),
                onPressed: () {
                  final t = c.text.trim();
                  if (t.isEmpty) return;
                  Navigator.pop(ctx, t);
                },
                child: const Text('حفظ'),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    ),
  );
}

void _toast(BuildContext context, String t, {bool error = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(t),
    backgroundColor: error ? const Color(0xFFB91C1C) : null,
  ));
}


const _reactions = <String, List<dynamic>>{
  'seen': ['تم الاطلاع', Icons.visibility_outlined],
  'like': ['أعجبني اقتراحك', Icons.thumb_up_alt_outlined],
  'thanks': ['شكراً لك', Icons.favorite_border],
  'will_do': ['سننفّذ الاقتراح', Icons.check_circle_outline],
};

/// فقاعة رد الإدارة (تظهر لصاحب الاقتراح وللإدارة)
Widget _replyBox(Map<String, dynamic> s) {
  if (s['replied_at'] == null) return const SizedBox.shrink();
  final react = _reactions['${s['reaction'] ?? ''}'];
  final text = '${s['reply_body'] ?? ''}'.trim();
  return Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 10),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: const Color(0xFFFBF7E9),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: brandGold.withOpacity(0.6)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.reply, size: 16, color: brandGoldDark),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                  'رد الإدارة${'${s['replied_name'] ?? ''}'.isEmpty ? '' : ' (${s['replied_name']})'}',
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: brandGoldDark)),
            ),
            Text(formatDateTime(s['replied_at'] as String?),
                style: const TextStyle(fontSize: 10.5, color: Color(0xFF9CA3AF))),
          ],
        ),
        if (react != null) ...[
          const SizedBox(height: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(react[1] as IconData, size: 18, color: _greenR),
              const SizedBox(width: 5),
              Text(react[0] as String,
                  style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _greenR)),
            ],
          ),
        ],
        if (text.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(text, style: const TextStyle(height: 1.6, fontSize: 13.5)),
        ],
      ],
    ),
  );
}

const _greenR = Color(0xFF15803D);

/// نافذة رد الإدارة: تفاعل سريع + نص اختياري
Future<void> _replyDialog(BuildContext context, Map<String, dynamic> s) async {
  final c = TextEditingController(text: '${s['reply_body'] ?? ''}');
  var react = '${s['reaction'] ?? ''}';
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Padding(
        padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
            left: 16,
            right: 16,
            top: 16),
        child: SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('الرد على الاقتراح',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: brandDark)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final e in _reactions.entries)
                      ChoiceChip(
                        avatar: Icon(e.value[1] as IconData, size: 16),
                        label: Text(e.value[0] as String),
                        selected: react == e.key,
                        selectedColor: brandGoldLight,
                        onSelected: (v) => setS(() => react = v ? e.key : ''),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: c,
                  minLines: 3,
                  maxLines: 8,
                  maxLength: 1000,
                  decoration: brandDecPlain(hint: 'اكتب ردك (اختياري)...'),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  style: brandButton(),
                  onPressed: () {
                    if (c.text.trim().isEmpty && react.isEmpty) return;
                    Navigator.pop(ctx, true);
                  },
                  child: const Text('إرسال الرد'),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  if (ok != true) return;
  try {
    await supabase.rpc('reply_suggestion', params: {
      'p_id': s['id'],
      'p_text': c.text,
      'p_reaction': react.isEmpty ? null : react,
    });
    notifyChanged();
    _toast(context, 'تم إرسال الرد إلى صاحب الاقتراح');
  } catch (e) {
    _toast(context, arabicError(e), error: true);
  }
}

/// اقتراحاتي: قائمة اقتراحاتي مع زر إضافة دائم، وتعديل وحذف حسب الصلاحية.
class SuggestionPage extends StatefulWidget {
  const SuggestionPage({super.key});

  @override
  State<SuggestionPage> createState() => _SuggestionPageState();
}

class _SuggestionPageState extends State<SuggestionPage> {
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final me = supabase.auth.currentUser!.id;
    final rows = await supabase
        .from('suggestions')
        .select()
        .eq('user_id', me)
        .order('created_at', ascending: false)
        .limit(200);
    try {
      await supabase.rpc('suggestion_reply_seen');
      notifyChanged();
    } catch (_) {}
    return List<Map<String, dynamic>>.from(rows);
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
  }

  Future<void> _add() async {
    final t = await _askSuggestionText(context, title: 'اقتراح جديد');
    if (t == null) return;
    try {
      await supabase.rpc('submit_suggestion', params: {'p_text': t});
      notifyChanged();
      _toast(context, 'وصل اقتراحك إلى الإدارة. شكراً لمشاركتك');
      _reload();
    } catch (e) {
      _toast(context, arabicError(e), error: true);
    }
  }

  Future<void> _edit(Map<String, dynamic> s) async {
    final t = await _askSuggestionText(context,
        initial: '${s['body']}', title: 'تعديل الاقتراح');
    if (t == null) return;
    try {
      await supabase
          .rpc('update_suggestion', params: {'p_id': s['id'], 'p_text': t});
      notifyChanged();
      _toast(context, 'تم تعديل الاقتراح');
      _reload();
    } catch (e) {
      _toast(context, arabicError(e), error: true);
    }
  }

  Future<void> _delete(Map<String, dynamic> s) async {
    final ok = await confirmDialog(context,
        title: 'حذف الاقتراح',
        message: 'هل تريد حذف هذا الاقتراح؟',
        confirmText: 'حذف',
        confirmColor: const Color(0xFFB91C1C));
    if (!ok) return;
    try {
      await supabase.rpc('delete_suggestion', params: {'p_id': s['id']});
      notifyChanged();
      _toast(context, 'تم حذف الاقتراح');
      _reload();
    } catch (e) {
      _toast(context, arabicError(e), error: true);
    }
  }

  Widget _card(Map<String, dynamic> s) {
    final seen = s['read_at'] != null;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF1F2F4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(formatDateTime(s['created_at'] as String?),
                    style: const TextStyle(
                        color: Color(0xFF9CA3AF), fontSize: 11)),
              ),
              if (s['edited_at'] != null)
                const Padding(
                  padding: EdgeInsets.only(left: 8),
                  child: Text('معدَّل',
                      style: TextStyle(fontSize: 11, color: brandGoldDark)),
                ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: seen ? const Color(0xFFDCFCE7) : const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(seen ? 'اطّلعت عليه الإدارة' : 'لم يُقرأ بعد',
                    style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: seen
                            ? const Color(0xFF166534)
                            : const Color(0xFF6B7280))),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text('${s['body']}', style: const TextStyle(height: 1.6, fontSize: 14)),
          _replyBox(s),
          if (can('sug_edit_own') || can('sug_delete_own'))
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (can('sug_edit_own'))
                    TextButton.icon(
                      onPressed: () => _edit(s),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('تعديل'),
                    ),
                  if (can('sug_delete_own'))
                    TextButton.icon(
                      onPressed: () => _delete(s),
                      style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFFB91C1C)),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('حذف'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('اقتراحاتي')),
      floatingActionButton: can('submit_suggestion')
          ? liftFab(FloatingActionButton.extended(
              backgroundColor: brandDark,
              foregroundColor: brandGold,
              onPressed: _add,
              icon: const Icon(Icons.add),
              label: const Text('اقتراح جديد'),
            ))
          : null,
      body: RefreshIndicator(
        onRefresh: () async {
          _reload();
          await _future;
        },
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return ListView(children: const [
                Padding(
                    padding: EdgeInsets.all(48),
                    child: Center(child: CircularProgressIndicator())),
              ]);
            }
            if (snap.hasError) {
              return ListView(children: [
                LoadError(
                    error: snap.error,
                    what: 'تعذّر تحميل اقتراحاتك',
                    onRetry: _reload),
              ]);
            }
            final rows = snap.data!;
            if (rows.isEmpty) {
              return ListView(children: const [
                Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(
                      child: Text(
                          'لا توجد اقتراحات بعد.\nاضغط «اقتراح جديد» لإرسال أول اقتراح.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Color(0xFF5B6572), height: 1.7))),
                ),
              ]);
            }
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
              children: [for (final s in rows) _card(s)],
            );
          },
        ),
      ),
    );
  }
}

/// صفحة الاقتراحات للإدارة
class SuggestionsAdminPage extends StatefulWidget {
  const SuggestionsAdminPage({super.key});

  @override
  State<SuggestionsAdminPage> createState() => _SuggestionsAdminPageState();
}

class _SuggestionsAdminPageState extends State<SuggestionsAdminPage> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  bool _archive = false;
  String? _open;

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await supabase
        .from('suggestions')
        .select()
        .eq('archived', _archive)
        .order('created_at', ascending: false)
        .limit(200);
    return List<Map<String, dynamic>>.from(rows);
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
  }

  Future<void> _toggle(Map<String, dynamic> s) async {
    final id = s['id'] as String;
    final opening = _open != id;
    setState(() => _open = opening ? id : null);
    if (opening && s['read_at'] == null) {
      try {
        await supabase.rpc('mark_suggestion_read', params: {'p_id': id});
        unawaited(NotifyService.instance.dismissEverywhere('sug:$id', tab: 'suggestions', requestId: id));
        s['read_at'] = DateTime.now().toIso8601String();
        notifyChanged();
        if (mounted) setState(() {});
      } catch (_) {}
    }
  }

  Future<void> _archiveIt(Map<String, dynamic> s) async {
    try {
      await supabase.rpc('archive_suggestion',
          params: {'p_id': s['id'], 'p_archived': !_archive});
      notifyChanged();
      _reload();
    } on PostgrestException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(arabicError(e))));
      }
    } catch (_) {}
  }

  Future<void> _editIt(Map<String, dynamic> s) async {
    final t = await _askSuggestionText(context,
        initial: '${s['body']}', title: 'تعديل الاقتراح');
    if (t == null) return;
    try {
      await supabase
          .rpc('update_suggestion', params: {'p_id': s['id'], 'p_text': t});
      notifyChanged();
      _toast(context, 'تم تعديل الاقتراح');
      _reload();
    } catch (e) {
      _toast(context, arabicError(e), error: true);
    }
  }

  Future<void> _deleteIt(Map<String, dynamic> s) async {
    final ok = await confirmDialog(context,
        title: 'حذف الاقتراح',
        message: 'سيُحذف اقتراح «${s['sender_name']}». هل أنت متأكد؟',
        confirmText: 'حذف',
        confirmColor: const Color(0xFFB91C1C));
    if (!ok) return;
    try {
      await supabase.rpc('delete_suggestion', params: {'p_id': s['id']});
      notifyChanged();
      _toast(context, 'تم حذف الاقتراح');
      _reload();
    } catch (e) {
      _toast(context, arabicError(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الاقتراحات')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('الواردة')),
                ButtonSegment(value: true, label: Text('الأرشيف')),
              ],
              selected: {_archive},
              onSelectionChanged: (v) {
                setState(() {
                  _archive = v.first;
                  _open = null;
                  _future = _load();
                });
              },
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                _reload();
                await _future;
              },
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return ListView(children: const [
                      Padding(
                          padding: EdgeInsets.all(48),
                          child: Center(child: CircularProgressIndicator())),
                    ]);
                  }
                  if (snap.hasError) {
                    return ListView(padding: const EdgeInsets.all(20), children: [
                      Text('تعذّر التحميل\n${snap.error}',
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(color: Color(0xFFB91C1C))),
                    ]);
                  }
                  final rows = snap.data!;
                  if (rows.isEmpty) {
                    return ListView(children: const [
                      Padding(
                        padding: EdgeInsets.all(40),
                        child: Center(
                            child: Text('لا توجد اقتراحات',
                                style: TextStyle(color: Color(0xFF5B6572)))),
                      ),
                    ]);
                  }
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [for (final s in rows) _card(s)],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> s) {
    final unread = s['read_at'] == null;
    final open = _open == s['id'];
    final role = roleNames[s['sender_role']] ?? '${s['sender_role'] ?? ''}';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: unread ? brandGold : const Color(0xFFF1F2F4),
            width: unread ? 1.6 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _toggle(s),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (unread)
                    const Padding(
                      padding: EdgeInsets.only(left: 6),
                      child: CircleAvatar(radius: 4, backgroundColor: brandGold),
                    ),
                  Expanded(
                    child: Text('${s['sender_name']}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 14)),
                  ),
                  Text(formatDateTime(s['created_at'] as String?),
                      style: const TextStyle(
                          color: Color(0xFF9CA3AF), fontSize: 11)),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                  '$role${(s['sender_phone'] ?? '') == '' ? '' : ' • ${s['sender_phone']}'}',
                  style: const TextStyle(color: Color(0xFF9A7818), fontSize: 12)),
              const SizedBox(height: 8),
              Text('${s['body']}',
                  maxLines: open ? null : 2,
                  overflow: open ? TextOverflow.visible : TextOverflow.ellipsis,
                  style: const TextStyle(height: 1.6, fontSize: 14)),
              _replyBox(s),
              if (open)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Wrap(
                    children: [
                      TextButton.icon(
                        onPressed: () async {
                          await _replyDialog(context, s);
                          _reload();
                        },
                        icon: const Icon(Icons.reply, size: 18),
                        label: Text(s['replied_at'] == null
                            ? 'رد / تفاعل'
                            : 'تعديل الرد'),
                      ),
                      if (can('sug_edit_all') ||
                          (s['user_id'] == supabase.auth.currentUser?.id &&
                              can('sug_edit_own')))
                        TextButton.icon(
                          onPressed: () => _editIt(s),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('تعديل'),
                        ),
                      if (can('sug_delete_all') ||
                          (s['user_id'] == supabase.auth.currentUser?.id &&
                              can('sug_delete_own')))
                        TextButton.icon(
                          onPressed: () => _deleteIt(s),
                          style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFFB91C1C)),
                          icon: const Icon(Icons.delete_outline, size: 18),
                          label: const Text('حذف'),
                        ),
                      TextButton.icon(
                        onPressed: () => _archiveIt(s),
                        icon: Icon(
                            _archive
                                ? Icons.unarchive_outlined
                                : Icons.archive_outlined,
                            size: 18),
                        label: Text(_archive ? 'إلغاء الأرشفة' : 'أرشفة'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
