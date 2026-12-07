import 'package:material_ui/material_ui.dart' hide Page;

import '../api/client.dart';
import '../api/models.dart';
import '../logic/inbox.dart';
import '../state.dart';
import '../widgets/common.dart';
import '../widgets/export_card.dart';
import 'home.dart';
import 'inbox_connect.dart';
import 'inbox_forward.dart';
import 'inbox_form.dart';

export 'inbox_connect.dart' show SnippetCard;

class _Details {
  _Details(Json r)
    : inbox = Inbox(r['inbox'] as Json),
      keys = [for (final k in jsonList(r['keys'])) ApiKey(k)],
      destinations = [
        for (final d in jsonList(r['destinations'])) Destination(d),
      ];
  final Inbox inbox;
  final List<ApiKey> keys;
  final List<Destination> destinations;
}

class InboxSettingsScreen extends StatefulWidget {
  const InboxSettingsScreen({super.key, required this.id, this.initialTab = 0});
  final String id;
  final int initialTab;

  @override
  State<InboxSettingsScreen> createState() => _InboxSettingsScreenState();
}

class _InboxSettingsScreenState extends State<InboxSettingsScreen>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(
    length: 3,
    vsync: this,
    initialIndex: widget.initialTab,
  )..addListener(() => setState(() {}));
  _Details? _data;
  InboxDraft? _draft;
  String _saved = '';
  String? _error;

  /// Bumped to rebuild the form fields from the draft.
  int _revision = 0;

  /// Things shown once. Held here so switching tabs doesn't lose one.
  final fresh = Fresh();
  List<DestinationAddress>? _addresses;
  String? _addressError;

  AppState get _app => AppScope.read(context);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  bool get _dirty => _draft != null && _draft!.fingerprint != _saved;

  /// Reloads the inbox. Unsaved edits survive unless [reset] is set.
  Future<void> _load({bool reset = false}) async {
    final app = _app;
    try {
      final data = _Details(await app.api.get('/inboxes/${widget.id}'));
      if (!mounted) return;
      setState(() {
        final keep = !reset && _dirty;
        _data = data;
        _error = null;
        final next = InboxDraft.fromInbox(data.inbox);
        _saved = next.fingerprint;
        // Rebuilding the form also scrolls it to the top, so only on a change.
        if (!keep && next.fingerprint != _draft?.fingerprint) {
          _draft = next;
          _revision++;
        }
      });
      await loadAddresses();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Cloudflare's verified addresses, needed to know what can be forwarded to.
  Future<void> loadAddresses() async {
    try {
      final r = await _app.api.get('/cloudflare/destinations');
      if (!mounted) return;
      setState(() {
        _addresses = [
          for (final a in jsonList(r['addresses'])) DestinationAddress(a),
        ];
        _addressError = null;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _addressError = e.message);
    }
  }

  /// What stops the email settings from being saved, or null.
  String? get _emailProblem {
    final d = _draft!;
    final m = _data!.inbox;
    final instance = _app.instance;
    if (!d.forwardEnabled ||
        instance == null ||
        !instance.connected(d.forwardProvider)) {
      return null;
    }
    if (d.forwardTo.isEmpty) {
      return 'Add the address that should get the copies.';
    }
    if (!emailPattern.hasMatch(d.senderEmail)) {
      return 'Choose the domain and sender address the copies come from.';
    }
    if (d.forwardProvider == 'cloudflare' && instance.plan == 'free') {
      final verified = {
        for (final a in _addresses ?? const <DestinationAddress>[])
          if (a.verified) a.email,
      };
      final accepted = m.forwardEnabled && m.forwardProvider == 'cloudflare'
          ? m.forwardTo
          : const <String>[];
      final waiting = d.forwardTo
          .where((e) => !verified.contains(e) && !accepted.contains(e))
          .toList();
      if (waiting.isNotEmpty) {
        return '${waiting.join(', ')} must be verified before it can get copies.';
      }
    }
    return null;
  }

  Future<void> _save() async {
    final app = _app;
    final d = _draft!;
    final body = d.toBody();
    // The masked value means "unchanged".
    if (d.turnstileSecret == _data!.inbox.turnstileSecret) {
      body.remove('turnstile_secret');
    }
    final ok = await attempt(
      () => app.api.patch('/inboxes/${widget.id}', body),
      success: 'Saved',
    );
    if (!ok || !mounted) return;
    FocusScope.of(context).unfocus();
    await Future.wait([_load(reset: true), app.refreshQuietly()]);
  }

  Future<void> _toggleStatus() async {
    final app = _app;
    final active = _data!.inbox.status == 'active';
    final ok = await attempt(
      () => app.api.patch('/inboxes/${widget.id}', {
        'status': active ? 'paused' : 'active',
      }),
      success: active ? 'Inbox paused' : 'Inbox resumed',
    );
    if (ok && mounted) await Future.wait([_load(), app.refreshQuietly()]);
  }

  Future<void> _sendTest() async {
    final app = _app;
    try {
      final r = await app.api.post('/inboxes/${widget.id}/send-test');
      toast(
        r['forwarded'] == true
            ? 'Test message added, and a copy was emailed'
            : 'Test message added to the inbox',
      );
    } on ApiError catch (e) {
      toast(
        e.data?['record_id'] != null
            ? 'The test message is in the inbox, but the email copy failed: ${e.message}'
            : e.message,
      );
    }
    await app.refreshQuietly();
    if (mounted) await _load();
  }

  Future<void> _delete() async {
    final name = _data!.inbox.name;
    if (!await confirm(
      context,
      title: 'Delete “$name”?',
      body: 'This deletes the inbox, its keys and all its messages. Forms posting to it will get a “not found”.',
    )) {
      return;
    }
    if (!mounted) return;
    final app = _app;
    final navigator = Navigator.of(context);
    if (!await attempt(
      () => app.api.delete('/inboxes/${widget.id}'),
      success: 'Inbox deleted',
    )) {
      return;
    }
    _saved = _draft!.fingerprint; // nothing left to discard
    await app.refreshQuietly();
    if (mounted) navigator.pop(const MailView());
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final data = _data;
    if (data == null) {
      return Scaffold(
        appBar: AppBar(),
        body: _error == null
            ? const Loading()
            : EmptyState(
                title: 'Couldn\'t load this inbox',
                text: _error!,
                action: OutlinedButton(
                  onPressed: _load,
                  child: const Text('Try again'),
                ),
              ),
      );
    }
    final m = data.inbox;
    final d = _draft!;
    final problem = _emailProblem;

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (await confirm(
              context,
              title: 'Discard changes?',
              body: 'Your edits to this inbox haven\'t been saved.',
              action: 'Discard',
            ) &&
            mounted) {
          setState(() => _saved = d.fingerprint);
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => navigator.pop(result),
          );
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                m.name,
                style: context.text.titleMedium!.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '${m.status} · ${kindTitle(m.kind)} · from ${m.mode == 'server' ? 'a service' : 'the browser'}',
                style: context.muted,
              ),
            ],
          ),
          actions: [
            PopupMenuButton<String>(
              onSelected: (v) => switch (v) {
                'open' => Navigator.of(
                  context,
                ).maybePop(MailView(inboxId: m.id)),
                'test' => _sendTest(),
                _ => _toggleStatus(),
              },
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'open', child: Text('Open inbox')),
                const PopupMenuItem(
                  value: 'test',
                  child: Text('Send a test message'),
                ),
                PopupMenuItem(
                  value: 'status',
                  child: Text(m.status == 'active' ? 'Pause' : 'Resume'),
                ),
              ],
            ),
          ],
          bottom: TabBar(
            controller: _tabs,
            tabs: const [
              Tab(text: 'Connect'),
              Tab(text: 'Forward'),
              Tab(text: 'Settings'),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabs,
          children: [
            InboxConnectTab(
              inbox: m,
              keys: data.keys,
              fresh: fresh,
              reload: _load,
            ),
            Page(
              key: ValueKey('forward-$_revision'),
              onRefresh: () => Future.wait([_load(), app.refreshInstance()]),
              children: [
                Section(
                  title: 'Email',
                  description: 'Optional. The inbox keeps every message; this also emails a copy of new ones. Changes here are saved with “Save changes”.',
                  children: [
                    EmailCopies(
                      draft: d,
                      onChanged: () => setState(() {}),
                      addresses: _addresses,
                      addressError: _addressError,
                      reloadAddresses: loadAddresses,
                    ),
                  ],
                ),
                DestinationsSection(
                  inboxId: m.id,
                  destinations: data.destinations,
                  reload: _load,
                ),
              ],
            ),
            Page(
              key: ValueKey('settings-$_revision'),
              children: [
                InboxFormSections(
                  draft: d,
                  slug: m.slug,
                  onChanged: () => setState(() {}),
                ),
                ExportCard(inboxId: m.id, inboxName: m.name),
                Section(
                  danger: true,
                  title: 'Danger zone',
                  description:
                      'Removes the inbox, its keys and every stored message.',
                  children: [
                    OutlinedButton.icon(
                      onPressed: _delete,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: context.colors.error,
                      ),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Delete inbox'),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        bottomNavigationBar: _tabs.index == 0
            ? null
            : SafeArea(
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: context.colors.outlineVariant),
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          problem ??
                              (_dirty
                                  ? 'You have unsaved changes.'
                                  : 'All changes saved.'),
                          style: context.muted,
                        ),
                      ),
                      TextButton(
                        onPressed: _dirty
                            ? () => setState(() {
                                _draft = InboxDraft.fromInbox(m);
                                _revision++;
                              })
                            : null,
                        child: const Text('Discard'),
                      ),
                      BusyButton(
                        label: 'Save changes',
                        onPressed: _dirty && problem == null ? _save : null,
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
