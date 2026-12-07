import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Page;

import '../api/client.dart';
import '../api/models.dart';
import '../logic/message.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'home.dart';

const _pageSize = 30;
const _pollEvery = Duration(seconds: 20);

/// The message list for one folder or inbox, with search and bulk actions.
class MailList extends StatefulWidget {
  const MailList({
    super.key,
    required this.view,
    required this.drawer,
    required this.onOpen,
    required this.onRemoved,
    required this.onNewInbox,
    this.onInboxSettings,
    this.selectedId,
  });

  final MailView view;
  final Widget drawer;
  final String? selectedId;
  final ValueChanged<Message> onOpen;
  final ValueChanged<Set<String>> onRemoved;
  final VoidCallback onNewInbox;
  final VoidCallback? onInboxSettings;

  @override
  State<MailList> createState() => MailListState();
}

class MailListState extends State<MailList> with WidgetsBindingObserver {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _poll, _debounce;

  List<Message> _messages = [];
  int? _nextBefore;
  bool _loading = true, _loadingMore = false, _working = false;
  bool _searching = false, _unreadOnly = false, _foreground = true;
  String? _error;
  final _picked = <String>{};

  /// Bumped whenever the query changes, so a slow answer to an old one is dropped.
  int _generation = 0;

  AppState get _app => AppScope.read(context);
  String get _folder => widget.view.folder;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400 && _error == null) _loadMore();
    });
    // New mail is checked for only while the app is on screen.
    _poll = Timer.periodic(_pollEvery, (_) {
      if (_foreground && (ModalRoute.of(context)?.isCurrent ?? true)) {
        _refreshTop();
      }
    });
    reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final was = _foreground;
    _foreground = state == AppLifecycleState.resumed;
    if (!was && _foreground) {
      _refreshTop();
      _app.refreshQuietly();
    }
  }

  Future<Json> _fetch([int? before]) {
    final search = _search.text.trim();
    final query = Uri(
      queryParameters: {
        'limit': '$_pageSize',
        'folder': _folder,
        'inbox': ?widget.view.inboxId,
        if (_unreadOnly) 'unread': '1',
        if (search.isNotEmpty) 'search': search,
        if (before != null) 'before': '$before',
      },
    ).query;
    return _app.api.get('/messages?$query');
  }

  List<Message> _parse(Json r) => [
    for (final j in jsonList(r['messages'])) Message.fromJson(j),
  ];

  /// Starts again from the newest page.
  Future<void> reload() async {
    final generation = ++_generation;
    try {
      final r = await _fetch();
      if (!mounted || generation != _generation) return;
      setState(() {
        _messages = _parse(r);
        _nextBefore = (r['next_before'] as num?)?.toInt();
        _loading = false;
        _loadingMore = false;
        _error = null;
        _picked.retainAll(_messages.map((m) => m.id));
      });
    } on ApiError catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = e.message;
      });
    }
  }

  /// Merges the newest page in, keeping any older pages already scrolled to.
  Future<void> _refreshTop() async {
    if (_loading || _loadingMore) return;
    final generation = _generation;
    try {
      final r = await _fetch();
      if (!mounted || generation != _generation) return;
      final fresh = _parse(r);
      final next = (r['next_before'] as num?)?.toInt();
      final isNew =
          fresh.isNotEmpty &&
          (_messages.isEmpty ||
              fresh.first.createdAt > _messages.first.createdAt);
      setState(() {
        final older = next == null || fresh.isEmpty
            ? <Message>[]
            : _messages
                  .where((m) => m.createdAt < fresh.last.createdAt)
                  .toList();
        if (older.isEmpty) _nextBefore = next;
        _messages = [...fresh, ...older];
        _error = null;
      });
      // Counts per inbox are expensive for the database, so only on new mail.
      if (isNew) _app.refreshQuietly();
    } on ApiError {
      // A missed poll is not worth interrupting anyone for.
    }
  }

  Future<void> _loadMore() async {
    final before = _nextBefore;
    if (before == null || _loading || _loadingMore) return;
    final generation = _generation;
    setState(() => _loadingMore = true);
    try {
      final r = await _fetch(before);
      if (!mounted || generation != _generation) return;
      setState(() {
        final have = _messages.map((m) => m.id).toSet();
        _messages = [
          ..._messages,
          ..._parse(r).where((m) => !have.contains(m.id)),
        ];
        _nextBefore = (r['next_before'] as num?)?.toInt();
        _loadingMore = false;
      });
    } on ApiError catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() => _loadingMore = false);
      toast(e.message);
    }
  }

  /// A message changed elsewhere (read, starred).
  void update(Message changed) {
    if (!mounted) return;
    if (_folder == 'starred' && !changed.starred) return remove({changed.id});
    setState(() {
      for (final m in _messages) {
        if (m.id == changed.id) {
          m.read = changed.read;
          m.starred = changed.starred;
        }
      }
    });
  }

  void remove(Set<String> ids) {
    if (!mounted) return;
    setState(() {
      _messages = _messages.where((m) => !ids.contains(m.id)).toList();
      _picked.removeAll(ids);
    });
    widget.onRemoved(ids);
  }

  void _queryChanged() {
    setState(() {
      _loading = true;
      _picked.clear();
    });
    reload();
  }

  Future<void> _star(Message m) async {
    final starred = !m.starred;
    setState(() => m.starred = starred);
    if (await attempt(
      () => _app.api.patch('/messages/${m.id}', {'starred': starred}),
    )) {
      if (!starred && _folder == 'starred') remove({m.id});
    } else if (mounted) {
      setState(() => m.starred = !starred);
    }
  }

  Future<void> _bulk(String action) async {
    final ids = _picked.toList();
    if (action == 'delete' &&
        !await confirm(
          context,
          title:
              'Delete ${ids.length} ${ids.length == 1 ? 'message' : 'messages'}?',
          body: 'They\'re removed from your database for good. Email copies that were already sent aren\'t affected.',
        )) {
      return;
    }
    if (!mounted) return;
    final app = _app;
    setState(() => _working = true);
    var count = 0;
    final ok = await attempt(() async {
      // The server takes at most 200 at a time.
      for (var i = 0; i < ids.length; i += 200) {
        final r = await app.api.post('/messages/bulk', {
          'ids': ids.sublist(i, (i + 200).clamp(0, ids.length)),
          'action': action,
        });
        count += (r['count'] as num).toInt();
      }
    });
    if (ok) {
      toast(switch (action) {
        'spam' => '$count moved to Spam',
        'not_spam' =>
          '$count moved to the inbox${count < ids.length ? '. Failed signature checks stay in Spam.' : ''}',
        'delete' => '${ids.length} deleted',
        _ => '${ids.length} marked as $action',
      });
      if (mounted &&
          (action == 'delete' || action == 'spam' || action == 'not_spam')) {
        widget.onRemoved(ids.toSet());
      }
    }
    if (!mounted) return;
    setState(() {
      _working = false;
      _picked.clear();
    });
    await Future.wait([reload(), app.refreshQuietly()]);
  }

  Future<void> _markAllRead() async {
    final app = _app;
    final ok = await attempt(
      () => app.api.post('/messages/read-all', {'inbox': widget.view.inboxId}),
      success: 'All marked as read',
    );
    if (ok && mounted) await Future.wait([reload(), app.refreshQuietly()]);
  }

  void _togglePick(Message m) => setState(
    () => _picked.contains(m.id) ? _picked.remove(m.id) : _picked.add(m.id),
  );

  AppBar _appBar(String title, int unread) {
    if (_picked.isNotEmpty) {
      Widget action(String label, IconData icon, String name) => IconButton(
        tooltip: label,
        icon: Icon(icon),
        onPressed: _working ? null : () => _bulk(name),
      );
      return AppBar(
        leading: IconButton(
          tooltip: 'Clear selection',
          icon: const Icon(Icons.close),
          onPressed: () => setState(_picked.clear),
        ),
        title: Text('${_picked.length}'),
        actions: [
          IconButton(
            tooltip: 'Select all loaded',
            icon: const Icon(Icons.select_all),
            onPressed: () =>
                setState(() => _picked.addAll(_messages.map((m) => m.id))),
          ),
          if (_folder == 'spam')
            action('Not spam', Icons.verified_user_outlined, 'not_spam')
          else ...[
            action('Mark as read', Icons.mark_email_read_outlined, 'read'),
            action(
              'Mark as unread',
              Icons.mark_email_unread_outlined,
              'unread',
            ),
            action('Mark as spam', Icons.report_gmailerrorred, 'spam'),
          ],
          action('Delete selected', Icons.delete_outline, 'delete'),
        ],
      );
    }
    if (_searching) {
      return AppBar(
        leading: IconButton(
          tooltip: 'Close search',
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            _debounce?.cancel();
            final had = _search.text.trim().isNotEmpty;
            _search.clear();
            setState(() => _searching = false);
            if (had) _queryChanged();
          },
        ),
        title: TextField(
          controller: _search,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search ${title.toLowerCase()}',
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
          onChanged: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 300), () {
              if (mounted) _queryChanged();
            });
          },
        ),
      );
    }
    return AppBar(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: context.text.titleMedium!.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (_folder == 'inbox' && unread > 0)
            Text('$unread unread', style: context.muted),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Search',
          icon: const Icon(Icons.search),
          onPressed: () => setState(() => _searching = true),
        ),
        if (widget.onInboxSettings != null)
          IconButton(
            tooltip: 'Inbox settings',
            icon: const Icon(Icons.tune),
            onPressed: widget.onInboxSettings,
          ),
        PopupMenuButton<String>(
          onSelected: (v) {
            if (v == 'unread') {
              _unreadOnly = !_unreadOnly;
              _queryChanged();
            } else {
              _markAllRead();
            }
          },
          itemBuilder: (context) => [
            if (_folder == 'inbox')
              CheckedPopupMenuItem(
                value: 'unread',
                checked: _unreadOnly,
                child: const Text('Only unread'),
              ),
            if (_folder == 'inbox')
              PopupMenuItem(
                value: 'all',
                enabled: unread > 0,
                child: const Text('Mark all as read'),
              ),
            if (_folder != 'inbox')
              const PopupMenuItem(
                enabled: false,
                child: Text('Long-press a message to select'),
              ),
          ],
        ),
      ],
    );
  }

  Widget _empty(Inbox? inbox, bool noInboxes) {
    if (_search.text.trim().isNotEmpty || _unreadOnly) {
      return const EmptyState(
        title: 'No matches',
        text: 'Try a different search, or clear the unread filter.',
      );
    }
    if (noInboxes) {
      return EmptyState(
        title: 'Create your first inbox',
        text: 'An inbox gives you an address your contact form can post to. Messages show up here.',
        action: FilledButton(
          onPressed: widget.onNewInbox,
          child: const Text('New inbox'),
        ),
      );
    }
    if (_folder == 'spam') {
      return const EmptyState(
        title: 'No spam',
        text: 'Messages caught by spam protection land here, never in your inbox.',
      );
    }
    if (_folder == 'starred') {
      return const EmptyState(
        title: 'No starred messages',
        text: 'Star a message to find it again quickly.',
      );
    }
    if (inbox != null) {
      return EmptyState(
        title: 'No messages yet',
        text: 'Send one from your site, or send a test from this inbox\'s settings.',
        action: OutlinedButton(
          onPressed: widget.onInboxSettings,
          child: const Text('Open inbox settings'),
        ),
      );
    }
    return const EmptyState(
      title: 'Nothing here yet',
      text: 'Messages from all your inboxes show up here.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final inbox = app.inboxById(widget.view.inboxId);
    final title =
        inbox?.name ??
        switch (_folder) {
          'starred' => 'Starred',
          'spam' => 'Spam',
          _ => 'All inboxes',
        };
    final unread = inbox != null
        ? inbox.stats.unread
        : (app.inboxes ?? const <Inbox>[]).fold(
            0,
            (n, i) => n + i.stats.unread,
          );

    final Widget body;
    if (_loading) {
      body = const Loading();
    } else {
      final rows = <Widget>[
        if (inbox != null) _InboxStrip(inbox),
        if (_unreadOnly)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                label: const Text('Only unread'),
                onDeleted: () {
                  _unreadOnly = false;
                  _queryChanged();
                },
              ),
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Note(color: context.colors.error, child: Text(_error!)),
          ),
        if (_messages.isEmpty && _error == null)
          _empty(inbox, app.inboxes?.isEmpty ?? false),
      ];
      body = RefreshIndicator(
        onRefresh: () => Future.wait([reload(), app.refreshQuietly()]),
        child: ListView.builder(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom,
          ),
          itemCount:
              rows.length + _messages.length + (_nextBefore == null ? 0 : 1),
          itemBuilder: (context, index) {
            if (index < rows.length) return rows[index];
            final i = index - rows.length;
            if (i >= _messages.length) {
              return Padding(
                padding: const EdgeInsets.all(12),
                child: Center(
                  child: _loadingMore
                      ? const Spinner()
                      : OutlinedButton(
                          onPressed: _loadMore,
                          child: const Text('Load older'),
                        ),
                ),
              );
            }
            final m = _messages[i];
            return _Row(
              key: ValueKey(m.id),
              m: m,
              active: m.id == widget.selectedId,
              inbox: widget.view.inboxId == null
                  ? app.inboxById(m.inboxId)
                  : null,
              picked: _picked.contains(m.id),
              onTap: () => _picked.isEmpty ? widget.onOpen(m) : _togglePick(m),
              onPick: () => _togglePick(m),
              onStar: () => _star(m),
            );
          },
        ),
      );
    }

    return PopScope(
      canPop: _picked.isEmpty && !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          if (_picked.isNotEmpty) {
            _picked.clear();
          } else {
            _searching = false;
            _search.clear();
            _loading = true;
            reload();
          }
        });
      },
      child: Scaffold(
        appBar: _appBar(title, unread),
        drawer: widget.drawer,
        body: body,
      ),
    );
  }
}

/// What this inbox does with a message besides keeping it.
class _InboxStrip extends StatelessWidget {
  const _InboxStrip(this.inbox);
  final Inbox inbox;

  @override
  Widget build(BuildContext context) {
    final to = inbox.forwardTo;
    final stats = inbox.stats;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: context.colors.outlineVariant),
        ),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          if (inbox.paused) const Pill('Paused', icon: Icons.pause),
          Pill(
            inbox.forwardEnabled && to.isNotEmpty
                ? '${inbox.forwardRules.isNotEmpty ? 'Matching messages' : 'Copies'} emailed to ${to.length == 1 ? to.first : '${to.length} addresses'}'
                : 'No email copies',
            icon: Icons.forward_to_inbox,
          ),
          if (stats.destinations > 0)
            Pill(
              'Also sent to ${stats.destinations} ${stats.destinations == 1 ? 'destination' : 'destinations'}',
              icon: Icons.notifications_active_outlined,
            ),
          if (stats.destinationFailed > 0)
            Pill(
              '${stats.destinationFailed} destination ${stats.destinationFailed == 1 ? 'is' : 'are'} failing',
              icon: Icons.warning_amber,
              color: context.colors.error,
            ),
          if (stats.forwardFailed > 0)
            Pill(
              '${stats.forwardFailed} copy failed',
              icon: Icons.warning_amber,
              color: context.colors.error,
            ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.m,
    required this.active,
    required this.inbox,
    required this.picked,
    required this.onTap,
    required this.onPick,
    required this.onStar,
  });
  final Message m;
  final bool active, picked;
  final Inbox? inbox;
  final VoidCallback onTap, onPick, onStar;

  @override
  Widget build(BuildContext context) {
    final who = senderOf(m);
    final severity = severityOf(m);
    final unread = !m.spam && !m.read;
    final sentTo = forwardedTo(m);
    final subject = displaySubject(m);
    final snippet = snippetOf(m);
    final strong = unread ? FontWeight.w700 : FontWeight.w500;
    final pills = <Widget>[
      if (inbox != null) Pill(inbox!.name, dot: inboxColor(context, inbox!.id)),
      if (severity != null)
        Pill(severity.label, color: toneColor(context, severity.tone)),
      if (m.spam)
        Pill(
          spamLabels[m.errorCode] ?? 'Blocked',
          icon: Icons.report_gmailerrorred,
          color: context.colors.error,
        ),
      if (m.isTest) const Pill('test', icon: Icons.science_outlined),
      if (m.forwardStatus == 'failed')
        Pill(
          'copy failed',
          icon: Icons.warning_amber,
          color: context.colors.error,
        ),
      if (sentTo.isNotEmpty) Pill(sentTo.join(', '), icon: Icons.forward),
    ];

    return Material(
      color: picked || active
          ? context.colors.secondaryContainer
          : unread
          ? context.colors.primary.withValues(alpha: 0.05)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onPick,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: context.colors.outlineVariant),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                button: true,
                label: 'Select message from ${who.label}',
                child: GestureDetector(
                  onTap: onPick,
                  child: picked
                      ? CircleAvatar(
                          radius: 18,
                          backgroundColor: context.colors.primary,
                          child: Icon(
                            Icons.check,
                            color: context.colors.onPrimary,
                            size: 20,
                          ),
                        )
                      : MessageAvatar(m),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            who.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: strong),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          listTime(m.createdAt),
                          style: context.muted.copyWith(
                            color: unread ? context.colors.primary : null,
                            fontWeight: unread ? FontWeight.w600 : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
                    Text(
                      subject.isEmpty ? '(no subject)' : subject,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyMedium!.copyWith(
                        fontWeight: unread ? FontWeight.w600 : null,
                      ),
                    ),
                    Text(
                      snippet.isEmpty ? '—' : snippet,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.muted,
                    ),
                    if (pills.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Wrap(spacing: 5, runSpacing: 4, children: pills),
                      ),
                  ],
                ),
              ),
              if (!m.spam)
                IconButton(
                  tooltip: m.starred ? 'Remove star' : 'Star',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    m.starred ? Icons.star : Icons.star_outline,
                    size: 20,
                    color: m.starred ? star : context.colors.outline,
                  ),
                  onPressed: onStar,
                )
              else
                const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}
