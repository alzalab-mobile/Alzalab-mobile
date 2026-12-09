import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_state.dart';
import 'brand.dart';
import 'brand_tabs.dart';
import 'main.dart' show supabase;
import 'notify_service.dart';
import 'utils.dart';

// ألوان تمييز الرسائل: العامة ذهبية، الخاصة زرقاء
const _genBg = Color(0xFFFBF7E9);
const _genBorder = Color(0xFFD4AF37);
const _genText = Color(0xFF7A5C0B);
const _prvBg = Color(0xFFE0F2FE);
const _prvBorder = Color(0xFF38BDF8);
const _prvText = Color(0xFF075985);

/// أيقونة الرسائل في الشريط العلوي (مع العدّاد)
class MessagesButton extends StatelessWidget {
  final String role;
  const MessagesButton({super.key, required this.role});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MsgCounts>(
      valueListenable: msgCounts,
      builder: (context, c, _) {
        // أزرق إن وُجدت خاصة غير مقروءة، وإلا ذهبي للعامة
        final color = c.priv > 0 ? _prvBorder : _genBorder;
        return IconButton(
          tooltip: 'الرسائل',
          style: IconButton.styleFrom(
            backgroundColor: brandBg,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: Badge(
            isLabelVisible: c.total > 0,
            backgroundColor: color,
            textColor: c.priv > 0 ? Colors.white : brandDark,
            label: Text('${c.total}'),
            child: const Icon(Icons.chat_bubble_outline, color: brandDark),
          ),
          onPressed: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => MessagesPage(role: role)))
              .then((_) => refreshMsgCounts()),
        );
      },
    );
  }
}

class MessagesPage extends StatelessWidget {
  final String role;
  const MessagesPage({super.key, required this.role});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        title: const Text('الرسائل',
            style: TextStyle(
                fontSize: 18, fontWeight: FontWeight.w800, color: brandDark)),
      ),
      body: ValueListenableBuilder<MsgCounts>(
        valueListenable: msgCounts,
        builder: (context, c, _) => BrandSegmentedTabs(
          labels: const ['الجميع', 'مستخدم'],
          icons: const [Icons.campaign_outlined, Icons.person_outline],
          badges: [c.general, c.priv],
          badgeColors: const [_genBorder, _prvBorder],
          views: [
            _Chat(role: role, otherId: null, otherName: ''),
            _PrivateTab(role: role),
          ],
        ),
      ),
    );
  }
}

/// تبويب «مستخدم»: قائمة المستخدمين ظاهرة مباشرة، والنقر على أي منهم يفتح محادثة خاصة
class _PrivateTab extends StatefulWidget {
  final String role;
  const _PrivateTab({required this.role});

  @override
  State<_PrivateTab> createState() => _PrivateTabState();
}

class _PrivateTabState extends State<_PrivateTab> {
  List<Map<String, dynamic>> _users = [];
  Map<String, int> _unread = {};
  Map<String, DateTime> _lastAt = {}; // آخر رسالة مع كل مستخدم
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    appRefresh.addListener(_loadUnread);
  }

  @override
  void dispose() {
    appRefresh.removeListener(_loadUnread);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final me = supabase.auth.currentUser!.id;
      final rows = await supabase
          .from('profiles')
          .select('id, full_name')
          .eq('active', true)
          .isFilter('deleted_at', null)
          .neq('id', me)
          .order('full_name');
      _users = List<Map<String, dynamic>>.from(rows);
    } catch (_) {}
    await _loadUnread();
    if (mounted) {
      setState(() {
        _loading = false;
      });
    }
  }

  Future<void> _loadUnread() async {
    try {
      final me = supabase.auth.currentUser!.id;
      final rows = await supabase
          .from('messages')
          .select('sender_id')
          .eq('recipient_id', me)
          .eq('is_general', false)
          .isFilter('read_at', null);
      final m = <String, int>{};
      for (final r in rows) {
        final s = r['sender_id'];
        if (s != null) m['$s'] = (m['$s'] ?? 0) + 1;
      }
      _unread = m;
      final all = await supabase
          .from('messages')
          .select('sender_id, recipient_id, created_at')
          .eq('is_general', false)
          .or('sender_id.eq.$me,recipient_id.eq.$me')
          .order('created_at', ascending: false)
          .limit(1500);
      final last = <String, DateTime>{};
      for (final r in all) {
        final other = '${r['sender_id']}' == me ? '${r['recipient_id']}' : '${r['sender_id']}';
        final t = DateTime.tryParse('${r['created_at']}');
        if (t != null && !last.containsKey(other)) last[other] = t;
      }
      _lastAt = last;
    } catch (_) {}
    if (mounted) setState(() {});
  }

  String _q = '';

  Future<void> _open(Map<String, dynamic> u) async {
    await _openPrivateChat(context, widget.role, '${u['id']}', '${u['full_name']}');
    refreshMsgCounts();
    _loadUnread();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final q = _q.trim();
    final list = _users
        .where((u) => q.isEmpty || '${u['full_name']}'.contains(q))
        .toList()
      ..sort((a, b) {
        final ta = _lastAt['${a['id']}'];
        final tb = _lastAt['${b['id']}'];
        if (ta != null && tb != null) {
          final c = tb.compareTo(ta); // الأحدث أولاً
          if (c != 0) return c;
        } else if (ta != null) {
          return -1;
        } else if (tb != null) {
          return 1;
        }
        return '${a['full_name']}'.compareTo('${b['full_name']}');
      });
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: TextField(
            onChanged: (v) => setState(() => _q = v),
            decoration: brandDecPlain(
              hint: 'بحث عن مستخدم',
              suffix: const Icon(Icons.search, color: Color(0xFF9CA3AF)),
            ),
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(
                  child: Text('لا يوجد مستخدمون',
                      style: TextStyle(color: Color(0xFF5B6572))))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final u = list[i];
                    final n = _unread['${u['id']}'] ?? 0;
                    final name = '${u['full_name']}';
                    return Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _open(u),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                                color: n > 0
                                    ? _prvBorder
                                    : const Color(0xFFE5E7EB)),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 20,
                                backgroundColor: _prvBg,
                                child: Text(
                                    name.isEmpty ? '?' : name.characters.first,
                                    style: const TextStyle(
                                        color: _prvText,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16)),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: brandDark)),
                              ),
                              if (n > 0)
                                Container(
                                  constraints: const BoxConstraints(
                                      minWidth: 24, minHeight: 24),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _prvBorder,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text('$n',
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800)),
                                ),
                              const SizedBox(width: 4),
                              const Icon(Icons.chevron_left,
                                  color: Color(0xFF9CA3AF)),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// يفتح محادثة خاصة مع مستخدم في صفحة مستقلة
Future<void> _openPrivateChat(
    BuildContext context, String role, String id, String name) {
  return Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => Scaffold(
      backgroundColor: brandBg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        title: Text(name,
            style: const TextStyle(
                fontSize: 16, fontWeight: FontWeight.w800, color: brandDark)),
      ),
      body: _Chat(role: role, otherId: id, otherName: name),
    ),
  ));
}

/// محادثة: otherId == null تعني الرسائل العامة
class _Chat extends StatefulWidget {
  final String role;
  final String? otherId;
  final String otherName;
  const _Chat({
    super.key,
    required this.role,
    required this.otherId,
    required this.otherName,
  });

  @override
  State<_Chat> createState() => _ChatState();
}

class _ChatState extends State<_Chat> {
  final _input = TextEditingController();
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  bool _sending = false;
  String? _error;

  bool get _general => widget.otherId == null;
  String get _me => supabase.auth.currentUser!.id;
  bool get _canSend => _general ? can('messages_general') : can('messages_private');

  @override
  void initState() {
    super.initState();
    _load();
    appRefresh.addListener(_load);
  }

  @override
  void dispose() {
    appRefresh.removeListener(_load);
    _input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final q = supabase.from('messages').select(
          'id, sender_id, sender_name, recipient_id, is_general, body, created_at, read_at');
      final List<dynamic> rows;
      if (_general) {
        rows = await q
            .eq('is_general', true)
            .order('created_at', ascending: false)
            .limit(200);
      } else {
        final o = widget.otherId!;
        rows = await q
            .eq('is_general', false)
            .or('and(sender_id.eq.$_me,recipient_id.eq.$o),and(sender_id.eq.$o,recipient_id.eq.$_me)')
            .order('created_at', ascending: false)
            .limit(200);
      }
      _rows = List<Map<String, dynamic>>.from(rows);
      _error = null;
      // وضع علامة القراءة
      if (_general) {
        await supabase.rpc('mark_general_read');
        unawaited(NotifyService.instance
            .dismissEverywhere('msg:general', tab: 'messages'));
      } else if (_rows.any((r) => r['sender_id'] == widget.otherId && r['read_at'] == null)) {
        await supabase
            .rpc('mark_conversation_read', params: {'p_other': widget.otherId});
        unawaited(NotifyService.instance.dismissEverywhere(
            'msg:private:${widget.otherId}', tab: 'messages'));
      }
      refreshMsgCounts();
    } on PostgrestException catch (e) {
      _error = arabicError(e);
    } catch (e) {
      _error = isOfflineError(e) ? offlineMessage : 'تعذّر تحميل الرسائل';
    }
    if (mounted) {
      setState(() {
        _loading = false;
      });
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _sending = true;
    });
    try {
      await supabase.rpc('send_message',
          params: {'p_recipient': widget.otherId, 'p_body': text});
      _input.clear();
      await _load();
    } on PostgrestException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(arabicError(e)),
            backgroundColor: const Color(0xFFB91C1C)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('تعذّر الإرسال'),
            backgroundColor: Color(0xFFB91C1C)));
      }
    }
    if (mounted) {
      setState(() {
        _sending = false;
      });
    }
  }

  Future<void> _delete(Map<String, dynamic> m) async {
    final ok = await confirmDialog(
      context,
      title: 'حذف الرسالة',
      message: 'ستختفي الرسالة من عند الجميع. هل تريد حذفها؟',
      confirmText: 'حذف',
      confirmColor: const Color(0xFFB91C1C),
    );
    if (!ok) return;
    try {
      await supabase.rpc('delete_message', params: {'p_id': m['id']});
      await _load();
    } on PostgrestException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(arabicError(e)),
            backgroundColor: const Color(0xFFB91C1C)));
      }
    } catch (_) {}
  }

  /// الرد على صاحب رسالة عامة برسالة خاصة
  Future<void> _replyPrivate(String id, String name) async {
    await _openPrivateChat(context, widget.role, id, name);
    refreshMsgCounts();
  }

  Widget _bubble(Map<String, dynamic> m) {
    final mine = m['sender_id'] == _me;
    final bg = _general ? _genBg : _prvBg;
    final border = _general ? _genBorder : _prvBorder;
    final fg = _general ? _genText : _prvText;
    final canDelete = mine || widget.role == 'manager';
    final sender = mine ? 'أنا' : '${m['sender_name'] ?? ''}';
    return Align(
      alignment:
          mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: GestureDetector(
        onLongPress: canDelete ? () => _delete(m) : null,
        child: Container(
          constraints:
              BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border.withOpacity(mine ? 1 : 0.5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_general || !mine)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(sender,
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: fg)),
                    if (_general && !mine && m['sender_id'] != null &&
                        can('messages_private')) ...[
                      const SizedBox(width: 8),
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _replyPrivate(
                            '${m['sender_id']}', '${m['sender_name'] ?? ''}'),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: _prvBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: _prvBorder),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: const [
                              Icon(Icons.reply, size: 14, color: _prvText),
                              SizedBox(width: 3),
                              Text('رد خاص',
                                  style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: _prvText)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              SelectableText('${m['body']}',
                  style: const TextStyle(
                      fontSize: 14, height: 1.5, color: brandDark)),
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(formatDateTime(m['created_at'] as String?),
                      style: const TextStyle(
                          fontSize: 10.5, color: Color(0xFF6B7280))),
                  if (!_general && mine) ...[
                    const SizedBox(width: 6),
                    Icon(
                      m['read_at'] != null ? Icons.done_all : Icons.done,
                      size: 15,
                      color: m['read_at'] != null
                          ? const Color(0xFF0284C7)
                          : const Color(0xFF9CA3AF),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Text(_error!,
                          style: const TextStyle(color: Color(0xFFB91C1C))))
                  : _rows.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              _general
                                  ? 'لا توجد رسائل عامة بعد'
                                  : 'ابدأ المحادثة مع ${widget.otherName}',
                              style: const TextStyle(color: Color(0xFF5B6572)),
                            ),
                          ),
                        )
                      : ListView.builder(
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                          itemCount: _rows.length,
                          itemBuilder: (_, i) => _bubble(_rows[i]),
                        ),
        ),
        if (_canSend)
          SafeArea(
            top: false,
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 1000,
                      style: const TextStyle(fontSize: 14),
                      decoration: brandDecPlain(
                              hint: _general
                                  ? 'اكتب رسالة للجميع…'
                                  : 'اكتب رسالة إلى ${widget.otherName}…')
                          .copyWith(counterText: ''),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    style: IconButton.styleFrom(
                        backgroundColor: brandDark, foregroundColor: brandGold),
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          )
        else
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.all(12),
            child: Text(
              _general
                  ? 'الرسائل العامة للقراءة فقط. لا تملك صلاحية الإرسال للجميع.'
                  : 'لا تملك صلاحية إرسال رسائل خاصة.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF6B7280), fontSize: 12.5),
            ),
          ),
      ],
    );
  }
}
