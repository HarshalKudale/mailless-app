import 'package:material_ui/material_ui.dart' hide Page;

import '../api/client.dart';
import '../api/models.dart';
import '../logic/message.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/message_body.dart';

/// One message, its fields, and what happened to it.
class MessageReader extends StatefulWidget {
  const MessageReader({
    super.key,
    required this.id,
    required this.onChanged,
    required this.onRemoved,
    required this.onClose,
    this.embedded = false,
  });
  final String id;
  final ValueChanged<Message> onChanged;
  final ValueChanged<String> onRemoved;
  final VoidCallback onClose;
  final bool embedded;

  @override
  State<MessageReader> createState() => _MessageReaderState();
}

class _MessageReaderState extends State<MessageReader> {
  Message? _message;
  String? _error;
  bool _busy = false;

  AppState get _app => AppScope.read(context);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final app = _app;
    try {
      final r = await app.api.get('/messages/${widget.id}');
      if (!mounted) return;
      final m = Message.fromJson(r['message'] as Json);
      setState(() {
        _message = m;
        _error = null;
      });
      // Opening a message reads it.
      if (!m.spam && !m.read) await _patch(m, read: true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e.status == 404
            ? 'That message isn\'t here any more.'
            : e.message,
      );
      if (e.status == 404) widget.onRemoved(widget.id);
    }
  }

  Future<void> _patch(Message m, {bool? read, bool? starred}) async {
    final app = _app;
    final onChanged = widget.onChanged;
    final ok = await attempt(
      () => app.api.patch('/messages/${m.id}', {
        'read': ?read,
        'starred': ?starred,
      }),
    );
    if (!ok) return;
    m.read = read ?? m.read;
    m.starred = starred ?? m.starred;
    onChanged(m);
    if (mounted) setState(() {});
    if (read != null) await app.refreshQuietly();
  }

  /// A change that takes the message out of the list on screen.
  Future<void> _leave(Future<void> Function() action, String done) async {
    final app = _app;
    final id = widget.id;
    final onRemoved = widget.onRemoved;
    final onClose = widget.onClose;
    setState(() => _busy = true);
    final ok = await attempt(action, success: done);
    if (mounted) setState(() => _busy = false);
    if (!ok) return;
    if (mounted) onClose();
    onRemoved(id);
    await app.refreshQuietly();
  }

  Future<void> _delete() async {
    if (!await confirm(
      context,
      title: 'Delete this message?',
      body: 'It\'s removed from your database for good. An email copy that was already sent isn\'t affected.',
    )) {
      return;
    }
    if (!mounted) return;
    await _leave(() => _app.api.delete('/messages/${widget.id}'), 'Deleted');
  }

  Future<void> _forward() async {
    final app = _app;
    setState(() => _busy = true);
    await attempt(() async {
      final r = await app.api.post('/messages/${widget.id}/forward');
      toast('Copy sent to ${(r['forward_to'] as List).join(', ')}');
    });
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final m = _message;
    final inbox = app.inboxById(m?.inboxId);
    final spam = m?.spam ?? false;
    final canForward =
        m != null &&
        !spam &&
        inbox != null &&
        inbox.forwardEnabled &&
        inbox.forwardTo.isNotEmpty &&
        inbox.senderEmail.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        actions: m == null
            ? null
            : [
                // Only the server-validated reply-to, never the raw form field.
                if (m.replyTo != null && !spam)
                  IconButton(
                    tooltip: 'Reply by email',
                    icon: const Icon(Icons.reply),
                    onPressed: () => openLink(
                      'mailto:${Uri.encodeComponent(m.replyTo!)}?subject=${Uri.encodeComponent('Re: ${displaySubject(m)}')}',
                    ),
                  ),
                if (!spam)
                  IconButton(
                    tooltip: m.starred ? 'Remove star' : 'Star',
                    icon: Icon(
                      m.starred ? Icons.star : Icons.star_outline,
                      color: m.starred ? star : null,
                    ),
                    onPressed: () => _patch(m, starred: !m.starred),
                  ),
                if (spam && m.errorCode != 'invalid_signature')
                  IconButton(
                    tooltip: 'Not spam',
                    icon: const Icon(Icons.verified_user_outlined),
                    onPressed: _busy
                        ? null
                        : () => _leave(
                            () => app.api.patch('/messages/${m.id}', {
                              'spam': false,
                            }),
                            'Moved to the inbox',
                          ),
                  ),
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _busy ? null : _delete,
                ),
                if (!spam)
                  PopupMenuButton<String>(
                    enabled: !_busy,
                    onSelected: (v) {
                      switch (v) {
                        case 'unread':
                          _patch(m, read: false);
                          widget.onClose();
                        case 'spam':
                          _leave(
                            () => app.api.patch('/messages/${m.id}', {
                              'spam': true,
                            }),
                            'Moved to Spam',
                          );
                        case 'forward':
                          _forward();
                      }
                    },
                    itemBuilder: (context) => [
                      if (canForward)
                        const PopupMenuItem(
                          value: 'forward',
                          child: Text('Email a copy now'),
                        ),
                      const PopupMenuItem(
                        value: 'unread',
                        child: Text('Mark as unread'),
                      ),
                      const PopupMenuItem(
                        value: 'spam',
                        child: Text('Mark as spam'),
                      ),
                    ],
                  ),
              ],
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: m == null
          ? (_error == null
                ? const Loading()
                : EmptyState(
                    title: _error!,
                    action: OutlinedButton(
                      onPressed: widget.onClose,
                      child: const Text('Back to the list'),
                    ),
                  ))
          : _content(context, m, inbox, canForward),
    );
  }

  Widget _content(
    BuildContext context,
    Message m,
    Inbox? inbox,
    bool canForward,
  ) {
    final who = senderOf(m);
    final severity = severityOf(m);
    final subject = displaySubject(m);
    final sentTo = forwardedTo(m);
    final notSent = m.deliveries.where((d) => d.status == 'failed').toList();
    final from = who.name.isNotEmpty
        ? who.name
        : who.email.isNotEmpty
        ? who.email
        : m.inboxKind == 'form'
        ? 'Anonymous'
        : inbox?.name ?? 'Webhook';

    return SelectionArea(
      child: Page(
        children: [
          Text(
            subject.isEmpty ? '(no subject)' : subject,
            style: context.text.headlineSmall!.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (severity != null || m.isTest)
            Wrap(
              spacing: 6,
              children: [
                if (severity != null)
                  Pill(
                    severity.label,
                    color: toneColor(context, severity.tone),
                  ),
                if (m.isTest) const Pill('test', icon: Icons.science_outlined),
              ],
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MessageAvatar(m, radius: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      from,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (who.name.isNotEmpty && who.email.isNotEmpty)
                      Text(who.email, style: context.muted),
                    Text(
                      'to ${inbox?.name ?? m.inboxName ?? 'inbox'} · ${fullTime(m.createdAt)}',
                      style: context.muted,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (m.spam)
            Note(
              icon: Icons.report_gmailerrorred,
              color: context.colors.error,
              title: '${spamLabels[m.errorCode] ?? 'Blocked'}: kept in Spam',
              child: Text(
                '${m.errorCode == 'invalid_signature' && m.errorMessage != null ? '${m.errorMessage} ' : ''}'
                '${hints[m.errorCode] ?? m.errorMessage ?? 'This message was rejected by the inbox\'s spam protection.'}'
                '${m.errorCode == 'invalid_signature' || m.errorCode == 'marked_spam' ? '' : ' It was not forwarded.'}',
              ),
            ),
          if (m.forwardStatus == 'failed')
            Note(
              icon: Icons.warning_amber,
              color: context.colors.error,
              title: m.forwardErrorCode ?? 'forward_failed',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'The message is safe in this inbox, but the email copy couldn\'t be sent. ${hints[m.forwardErrorCode] ?? m.forwardErrorMessage ?? ''}',
                  ),
                  if (canForward)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _forward,
                        icon: const Icon(Icons.forward, size: 18),
                        label: const Text('Try again'),
                      ),
                    ),
                ],
              ),
            ),
          if (sentTo.isNotEmpty || (m.forwardHeld && m.forwardStatus == null))
            Note(
              icon: Icons.forward,
              child: Text(
                [
                  if (sentTo.isNotEmpty) 'Forwarded to ${sentTo.join(', ')}.',
                  if (m.forwardHeld && m.forwardStatus == null)
                    'Not emailed: it didn\'t match this inbox\'s conditions.',
                ].join(' '),
              ),
            ),
          if (notSent.isNotEmpty)
            Note(
              icon: Icons.warning_amber,
              color: context.colors.error,
              title: 'Didn\'t reach ${notSent.map((d) => d.name).join(', ')}',
              child: Text(
                notSent.map((d) => '${d.name}: ${d.error ?? ''}').join('\n'),
              ),
            ),
          MessageBody(m),
          _Details(m),
        ],
      ),
    );
  }
}

class _Details extends StatelessWidget {
  const _Details(this.m);
  final Message m;

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[
      (
        'Received via',
        const {
              'api_key': 'API key',
              'url_key': 'URL key',
              'signature': 'Signed webhook',
              'dashboard': 'Dashboard',
            }[m.authVia] ??
            'Website form',
      ),
      if (m.contentType != null)
        ('Format', m.contentType == 'json' ? 'JSON' : 'Form fields'),
      if (m.event != null) ('Event', m.event!),
      if (m.origin != null) ('Website', m.origin!),
      if (m.country != null) ('Country', m.country!),
      if (m.visitorHash != null) ('Visitor', m.visitorHash!),
      (
        'Email copy',
        m.forwardStatus == 'sent'
            ? 'Sent to ${m.forwardTo.join(', ')}'
            : m.forwardStatus == 'failed'
            ? 'Failed'
            : m.forwardHeld
            ? 'Held back by conditions'
            : 'None',
      ),
      if (m.deliveries.isNotEmpty)
        (
          'Chat and push',
          m.deliveries
              .map(
                (d) =>
                    '${d.name}: ${d.status == 'held' ? 'held back by conditions' : d.status}',
              )
              .join('\n'),
        ),
      if (m.emailId != null) ('Email ID', m.emailId!),
      ('Message ID', m.id),
    ];
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        title: Text('Details', style: context.muted),
        shape: const Border(),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          for (final (k, v) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 110, child: Text(k, style: context.muted)),
                  Expanded(child: Text(v, style: context.text.bodySmall)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
