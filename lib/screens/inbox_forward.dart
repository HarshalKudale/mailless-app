import 'dart:math';

import 'package:material_ui/material_ui.dart' hide Page;
import 'package:flutter/services.dart';

import '../api/client.dart';
import '../api/models.dart';
import '../logic/inbox.dart';
import '../logic/message.dart';
import '../state.dart';
import '../widgets/common.dart';
import 'settings.dart';

const _maxRecipients = 10;
const _sendingPage =
    'https://dash.cloudflare.com/?to=/:account/email-service/sending';

/// Forward → Email. Edits go into [draft] and are saved by the screen.
class EmailCopies extends StatefulWidget {
  const EmailCopies({
    super.key,
    required this.draft,
    required this.onChanged,
    required this.addresses,
    required this.addressError,
    required this.reloadAddresses,
  });
  final InboxDraft draft;
  final VoidCallback onChanged;
  final List<DestinationAddress>? addresses;
  final String? addressError;
  final Future<void> Function() reloadAddresses;

  @override
  State<EmailCopies> createState() => _EmailCopiesState();
}

class _EmailCopiesState extends State<EmailCopies>
    with AutomaticKeepAliveClientMixin {
  final _address = TextEditingController();

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  InboxDraft get d => widget.draft;

  void _set(void Function() change) {
    change();
    widget.onChanged();
  }

  void _add(String raw) {
    final email = raw.trim().toLowerCase();
    if (email.isEmpty) return;
    if (!emailPattern.hasMatch(email)) {
      return toast('Enter a valid email address');
    }
    if (!d.forwardTo.contains(email)) {
      if (d.forwardTo.length >= _maxRecipients) {
        return toast('At most $_maxRecipients addresses');
      }
      _set(() => d.forwardTo = [...d.forwardTo, email]);
    }
    _address.clear();
  }

  Future<void> _verify(String email) async {
    final app = AppScope.read(context);
    final ok = await attempt(
      () => app.api.post('/cloudflare/destinations', {'email': email}),
      success:
          'Verification link sent to $email. Open it, then press “Check again”.',
    );
    if (ok) await widget.reloadAddresses();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final app = AppScope.of(context);
    final instance = app.instance;
    if (instance == null) return const Loading();
    final provider = d.forwardProvider;
    final connected = instance.connected(provider);
    final name = provider == 'resend' ? 'Resend' : 'Cloudflare';
    final reconnect = provider == 'resend'
        ? instance.resendUnreadable
        : instance.cfUnreadable;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: spaced([
        Choices(
          value: provider,
          onChanged: (v) => _set(() => d.forwardProvider = v),
          options: const [
            (
              'cloudflare',
              'Cloudflare Email',
              'Sends from a domain on your Cloudflare account.',
            ),
            (
              'resend',
              'Resend',
              'Sends from a domain verified in Resend, to any address.',
            ),
          ],
        ),
        if (!connected) ...[
          if (d.forwardEnabled && d.forwardTo.isNotEmpty)
            Note(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Copies are on · ${d.forwardTo.join(', ')}. They keep being sent.',
                  ),
                  TextButton(
                    onPressed: () => _set(() => d.forwardEnabled = false),
                    child: const Text('Turn off'),
                  ),
                ],
              ),
            ),
          Note(
            title: reconnect ? 'Reconnect $name' : 'Configure $name',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  reconnect
                      ? 'The saved credentials can\'t be read any more.'
                      : provider == 'resend'
                      ? 'Requires a Resend API key and a domain verified in Resend.'
                      : 'Requires a domain on Cloudflare.',
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => SettingsScreen(
                          initialTab: provider == 'resend' ? 3 : 2,
                        ),
                      ),
                    );
                    await attempt(app.refreshInstance);
                    await widget.reloadAddresses();
                  },
                  child: Text('Configure $name'),
                ),
              ],
            ),
          ),
        ] else ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Also email me a copy'),
            subtitle: const Text(
              'Every message always lands in this inbox. This also emails all of them, or only the ones you choose.',
            ),
            value: d.forwardEnabled,
            onChanged: (v) => _set(() => d.forwardEnabled = v),
          ),
          if (!d.forwardEnabled)
            Text(
              'Off: messages stay in this inbox only.',
              style: context.muted,
            ),
          if (d.forwardEnabled) ...[
            const Divider(height: 8),
            const Text(
              'Which messages',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            RulesEditor(
              rules: d.forwardRules,
              match: d.forwardMatch,
              onChanged: (v) => _set(() => d.forwardRules = v),
              onMatchChanged: (v) => _set(() => d.forwardMatch = v),
            ),
            if (d.forwardRules.isNotEmpty)
              Text(
                'Messages that don\'t match stay in this inbox, marked as not emailed.',
                style: context.muted,
              ),
            const Divider(height: 8),
            const Text('From', style: TextStyle(fontWeight: FontWeight.w600)),
            _Sender(
              key: ValueKey(provider),
              draft: d,
              onChanged: widget.onChanged,
            ),
            const Divider(height: 8),
            const Text('To', style: TextStyle(fontWeight: FontWeight.w600)),
            ..._recipients(context, instance),
          ],
        ],
      ]),
    );
  }

  List<Widget> _recipients(BuildContext context, Instance instance) {
    final cloudflare = d.forwardProvider == 'cloudflare';
    final needsVerifying = cloudflare && instance.plan == 'free';
    final known = widget.addresses ?? const <DestinationAddress>[];
    String status(String email) {
      for (final a in known) {
        if (a.email == email) return a.verified ? 'verified' : 'pending';
      }
      return 'unknown';
    }

    final picks = cloudflare
        ? known
              .where((a) => a.verified && !d.forwardTo.contains(a.email))
              .toList()
        : const <DestinationAddress>[];
    return [
      if (cloudflare && widget.addressError != null)
        Note(color: context.colors.error, child: Text(widget.addressError!)),
      for (final email in d.forwardTo)
        Container(
          padding: const EdgeInsets.fromLTRB(12, 2, 2, 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: context.colors.outlineVariant),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      email,
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                    if (needsVerifying)
                      Text(switch (status(email)) {
                        'verified' => 'verified',
                        'pending' => 'link sent, waiting',
                        _ => 'needs to be verified',
                      }, style: context.muted),
                  ],
                ),
              ),
              if (needsVerifying && status(email) != 'verified')
                TextButton(
                  onPressed: () => _verify(email),
                  child: Text(
                    status(email) == 'pending' ? 'Send again' : 'Verify',
                  ),
                ),
              IconButton(
                tooltip: 'Remove $email',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => _set(
                  () => d.forwardTo = d.forwardTo
                      .where((x) => x != email)
                      .toList(),
                ),
              ),
            ],
          ),
        ),
      TextField(
        controller: _address,
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        onSubmitted: _add,
        decoration: InputDecoration(
          labelText: d.forwardTo.isEmpty
              ? 'Send copies to'
              : 'Add another address',
          hintText: 'you@gmail.com',
          suffixIcon: IconButton(
            tooltip: 'Add address',
            icon: const Icon(Icons.add),
            onPressed: () => _add(_address.text),
          ),
        ),
      ),
      if (picks.isNotEmpty)
        Wrap(
          spacing: 6,
          children: [
            for (final a in picks)
              ActionChip(
                avatar: const Icon(Icons.add, size: 16),
                label: Text(a.email),
                onPressed: () => _add(a.email),
              ),
          ],
        ),
      if (needsVerifying && d.forwardTo.any((e) => status(e) != 'verified'))
        Align(
          alignment: Alignment.centerLeft,
          child: BusyButton(
            filled: false,
            icon: Icons.refresh,
            label: 'Check again',
            onPressed: widget.reloadAddresses,
          ),
        ),
      Text(
        !cloudflare
            ? 'Resend sends to any address, so there\'s nothing to verify. Up to $_maxRecipients.'
            : needsVerifying
            ? 'On the Free plan, Cloudflare only sends to verified addresses: add one, press Verify, and open the link Cloudflare emails it.'
            : 'Workers Paid: copies can go to any address. Up to $_maxRecipients.',
        style: context.muted,
      ),
    ];
  }
}

typedef _Domains = ({
  List<String> ready,
  List<String> others,
  bool readable,
  String readyLabel,
  String othersLabel,
});

/// Where copies come from.
class _Sender extends StatefulWidget {
  const _Sender({super.key, required this.draft, required this.onChanged});
  final InboxDraft draft;
  final VoidCallback onChanged;

  @override
  State<_Sender> createState() => _SenderState();
}

class _SenderState extends State<_Sender> {
  _Domains? _domains;
  bool _loading = true, _typing = false;
  String? _onboarded;
  List<String> _records = const [];

  InboxDraft get d => widget.draft;
  bool get _resend => d.forwardProvider == 'resend';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final app = AppScope.read(context);
    _Domains? found;
    try {
      if (_resend) {
        final r = await app.api.get('/resend/domains');
        final all = jsonList(r['domains']);
        found = (
          ready: [
            for (final x in all)
              if (x['verified'] == true) x['name'] as String,
          ],
          others: [
            for (final x in all)
              if (x['verified'] != true) x['name'] as String,
          ],
          readable: r['configured'] == true && r['domains_readable'] == true,
          readyLabel: 'verified',
          othersLabel: 'not verified yet',
        );
      } else {
        final r = await app.api.get('/cloudflare/domains');
        final ready = [
          for (final x in jsonList(r['domains']))
            if (x['enabled'] == true) x['name'] as String,
        ];
        found = (
          ready: ready,
          others: [
            for (final z in (r['zones'] as List? ?? const []))
              if (!ready.contains(z)) z as String,
          ],
          readable: r['configured'] == true,
          readyLabel: 'ready to send',
          othersLabel: 'your domain',
        );
      }
    } on ApiError catch (e) {
      toast(e.message);
    }
    if (mounted) {
      setState(() {
        _domains = found;
        _loading = false;
      });
    }
  }

  void _set(void Function() change) {
    setState(change);
    widget.onChanged();
  }

  Future<void> _onboard(String domain) async {
    final app = AppScope.read(context);
    await attempt(() async {
      final r = await app.api.post('/cloudflare/domains', {'domain': domain});
      final result = r['domain'] as Json;
      if (!mounted) return;
      setState(() {
        _onboarded = result['name'] as String;
        _records = [
          for (final x in jsonList(result['records']))
            '${x['type']} ${x['name']} → ${x['content']}',
        ];
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Loading();
    final domains = _domains;
    final options = [...?domains?.ready, ...?domains?.others];
    final listed = (domains?.readable ?? false) && options.isNotEmpty;
    final known = options.contains(d.senderDomain);
    final showInput =
        !listed || _typing || (d.senderDomain.isNotEmpty && !known);
    final domain = d.senderDomain;
    final ready = domains?.ready.contains(domain) ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: spaced([
        if (listed)
          DropdownButtonFormField<String>(
            initialValue: showInput
                ? (_typing || domain.isNotEmpty ? '' : null)
                : (domain.isEmpty ? null : domain),
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Send copies from',
              hintText: 'Choose a domain',
            ),
            items: [
              for (final x in domains!.ready)
                DropdownMenuItem(
                  value: x,
                  child: Text(
                    '$x · ${domains.readyLabel}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              for (final x in domains.others)
                DropdownMenuItem(
                  value: x,
                  child: Text(
                    '$x · ${domains.othersLabel}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              const DropdownMenuItem(value: '', child: Text('Another domain…')),
            ],
            onChanged: (v) => _set(() {
              _typing = v == '';
              d.senderDomain = v ?? '';
            }),
          ),
        if (showInput)
          Input(
            label: 'Domain',
            hint: 'example.com',
            keyboard: TextInputType.url,
            value: domain,
            onChanged: (v) => _set(
              () => d.senderDomain = v.trim().toLowerCase().replaceFirst(
                RegExp(r'^@'),
                '',
              ),
            ),
          ),
        Input(
          label: 'Sender address',
          value: d.senderLocal,
          suffix: '@${domain.isEmpty ? 'your-domain' : domain}',
          help: 'Replying goes to the visitor.',
          formatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9._+-]')),
          ],
          onChanged: (v) => _set(() => d.senderLocal = v),
        ),
        if (_resend &&
            domain.isNotEmpty &&
            (domains?.readable ?? false) &&
            !ready)
          Note(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$domain isn\'t verified in Resend yet. Resend only sends from verified domains.',
                ),
                TextButton(
                  onPressed: () => openLink('https://resend.com/domains'),
                  child: const Text('Verify in Resend'),
                ),
              ],
            ),
          ),
        if (!_resend && _onboarded == domain && domain.isNotEmpty)
          Note(
            icon: Icons.check_circle_outline,
            title: '$domain is onboarded for sending',
            child: Text(
              'Cloudflare is adding the DNS records. That can take a few minutes.${_records.isEmpty ? '' : '\n\n${_records.join('\n')}'}',
            ),
          )
        else if (!_resend &&
            domains != null &&
            domainPattern.hasMatch(domain) &&
            !ready)
          Note(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$domain isn\'t set up for sending yet. Turning it on adds a few DNS records in your Cloudflare account.',
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    BusyButton(
                      filled: false,
                      label: 'Onboard for sending',
                      onPressed: () => _onboard(domain),
                    ),
                    TextButton(
                      onPressed: () => openLink(_sendingPage),
                      child: const Text('Do it in Cloudflare'),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ]),
    );
  }
}

// ---- chat and push --------------------------------------------------------

const _types = {
  'discord': 'Discord',
  'slack': 'Slack',
  'telegram': 'Telegram',
  'ntfy': 'ntfy',
};

IconData _typeIcon(String type) => switch (type) {
  'telegram' => Icons.send_outlined,
  'ntfy' => Icons.notifications_active_outlined,
  _ => Icons.chat_bubble_outline,
};

/// Unlike the email settings, each change here is saved straight away.
class DestinationsSection extends StatelessWidget {
  const DestinationsSection({
    super.key,
    required this.inboxId,
    required this.destinations,
    required this.reload,
  });
  final String inboxId;
  final List<Destination> destinations;
  final Future<void> Function() reload;

  @override
  Widget build(BuildContext context) => Section(
    title: 'Chat and push',
    description: 'Optional. Also send new messages to Discord, Slack, Telegram or your phone (ntfy). Spam and rejected requests are never sent.',
    children: [
      if (destinations.isEmpty) Text('None yet.', style: context.muted),
      for (final d in destinations)
        _DestinationTile(
          key: ValueKey(d.id),
          inboxId: inboxId,
          d: d,
          reload: reload,
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: destinations.length >= 5
              ? null
              : () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => _AddDestination(inboxId: inboxId),
                    ),
                  );
                  await reload();
                },
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Add destination'),
        ),
      ),
      Text(
        'Saved as soon as you add or change one.${destinations.length >= 5 ? ' (5 is the most per inbox.)' : ''}',
        style: context.muted,
      ),
    ],
  );
}

class _DestinationTile extends StatefulWidget {
  const _DestinationTile({
    super.key,
    required this.inboxId,
    required this.d,
    required this.reload,
  });
  final String inboxId;
  final Destination d;
  final Future<void> Function() reload;

  @override
  State<_DestinationTile> createState() => _DestinationTileState();
}

class _DestinationTileState extends State<_DestinationTile> {
  bool _editing = false;
  late List<MatchRule> _rules = _copy();

  List<MatchRule> _copy() => [
    for (final r in widget.d.rules) MatchRule.fromJson(r.toJson()),
  ];
  String get _path => '/inboxes/${widget.inboxId}/destinations/${widget.d.id}';

  Future<void> _run(
    Future<Object?> Function(ApiClient api) action, [
    String? success,
  ]) async {
    final app = AppScope.read(context);
    final reload = widget.reload;
    await attempt(() => action(app.api), success: success);
    await reload();
    await app.refreshQuietly();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                _typeIcon(d.type),
                size: 18,
                color: context.colors.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.name,
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                    Text(
                      '${d.summary}${d.lastAt == null ? '' : ' · last tried ${timeAgo(d.lastAt)}'}',
                      style: context.muted,
                    ),
                  ],
                ),
              ),
              Switch(
                value: d.enabled,
                onChanged: (v) =>
                    _run((api) => api.patch(_path, {'enabled': v})),
              ),
            ],
          ),
          if (d.lastStatus == 'failed')
            Text(
              d.lastError ?? 'The last delivery failed.',
              style: context.muted.copyWith(color: context.colors.error),
            ),
          if (d.lastStatus == 'ok' && d.enabled)
            Text('Working', style: context.muted),
          Wrap(
            children: [
              TextButton(
                onPressed: () =>
                    _run((api) => api.post('$_path/test'), 'Test sent'),
                child: const Text('Test'),
              ),
              TextButton(
                onPressed: () => setState(() => _editing = !_editing),
                child: Text(
                  d.rules.isEmpty
                      ? 'Conditions'
                      : 'Conditions (${d.rules.length})',
                ),
              ),
              TextButton(
                onPressed: () async {
                  if (await confirm(
                    context,
                    title: 'Remove ${d.name}?',
                    body: 'Its address or token has to be entered again to add it back.',
                    action: 'Remove',
                  )) {
                    await _run((api) => api.delete(_path), 'Removed');
                  }
                },
                child: const Text('Remove'),
              ),
            ],
          ),
          if (_editing) ...[
            const Divider(),
            const SizedBox(height: 10),
            RulesEditor(
              rules: _rules,
              onChanged: (v) => setState(() => _rules = v),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: BusyButton(
                label: 'Save conditions',
                onPressed: () => _run(
                  (api) => api.patch(_path, {
                    'rules': [for (final r in _rules) r.toJson()],
                  }),
                  'Conditions saved',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A topic on ntfy.sh is public, so the name is the password.
String _newTopic() {
  final random = Random.secure();
  const alphabet = 'abcdefghijklmnopqrstuvwxyz234567';
  return 'mailless-${List.generate(12, (_) => alphabet[random.nextInt(32)]).join()}';
}

class _AddDestination extends StatefulWidget {
  const _AddDestination({required this.inboxId});
  final String inboxId;

  @override
  State<_AddDestination> createState() => _AddDestinationState();
}

class _AddDestinationState extends State<_AddDestination> {
  String _type = 'discord';
  String _name = '';
  final _config = <String, String>{};
  List<MatchRule> _rules = [];
  ApiError? _error;
  int _revision = 0;

  Widget _field(
    String key,
    String label, {
    String? hint,
    String? help,
    bool secret = false,
  }) => Input(
    key: ValueKey('$_type-$key-$_revision'),
    label: label,
    value: _config[key] ?? '',
    hint: hint,
    help: help,
    secret: secret,
    error: _error?.field == key ? _error!.message : null,
    onChanged: (v) {
      _config[key] = v;
      if (_error != null) setState(() => _error = null);
    },
  );

  Future<void> _submit() async {
    final app = AppScope.read(context);
    final navigator = Navigator.of(context);
    try {
      await app.api.post('/inboxes/${widget.inboxId}/destinations', {
        'type': _type,
        'name': _name,
        'config': _config,
        'rules': [for (final r in _rules) r.toJson()],
      });
      toast('Destination added');
      await app.refreshQuietly();
      if (mounted) navigator.pop();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Add a destination')),
    body: Page(
      children: [
        Text(
          'New messages are pushed here as they arrive. The inbox keeps every message either way.',
          style: context.muted,
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final e in _types.entries)
              ChoiceChip(
                label: Text(e.value),
                selected: _type == e.key,
                onSelected: (_) => setState(() {
                  _type = e.key;
                  _config.clear();
                  _error = null;
                }),
              ),
          ],
        ),
        if (_type == 'discord' || _type == 'slack')
          _field(
            'url',
            _type == 'discord' ? 'Webhook URL' : 'Incoming webhook URL',
            hint: _type == 'discord'
                ? 'https://discord.com/api/webhooks/…'
                : 'https://hooks.slack.com/services/…',
            help:
                '${_type == 'discord' ? 'Channel settings → Integrations → Webhooks → New webhook → Copy URL.' : 'In your Slack app: Incoming Webhooks → Add New Webhook to Workspace.'} It\'s a secret: stored encrypted, never shown again.',
            secret: true,
          ),
        if (_type == 'telegram') ...[
          _field(
            'token',
            'Bot token',
            hint: '123456789:AA…',
            help: 'Create a bot with @BotFather and paste its token. Stored encrypted.',
            secret: true,
          ),
          _field(
            'chat_id',
            'Chat ID',
            hint: '-1001234567890 or @mychannel',
            help: 'Add the bot to the chat first, then send it a message so it can reply there.',
          ),
        ],
        if (_type == 'ntfy') ...[
          _field(
            'topic',
            'Topic',
            hint: 'a long, hard-to-guess name',
            help: 'On ntfy.sh topics are public: anyone who knows the name can read it. Subscribe to it in the ntfy app.',
          ),
          OutlinedButton(
            onPressed: () => setState(() {
              _config['topic'] = _newTopic();
              _revision++;
            }),
            child: const Text('Generate a topic'),
          ),
          if ((_config['topic'] ?? '').isNotEmpty)
            CopyBox(value: _config['topic']!, label: 'Topic'),
          _field(
            'server',
            'Server (optional)',
            hint: 'https://ntfy.sh',
            help: 'Leave empty for ntfy.sh, or give your own server\'s https address.',
          ),
          _field(
            'token',
            'Access token (optional)',
            hint: 'tk_…',
            secret: true,
          ),
        ],
        Input(
          label: 'Name (optional)',
          hint: _types[_type],
          value: _name,
          onChanged: (v) => _name = v,
        ),
        const Text(
          'Send only when',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        RulesEditor(
          rules: _rules,
          onChanged: (v) => setState(() => _rules = v),
        ),
        if (_error != null &&
            !const [
              'url',
              'token',
              'chat_id',
              'topic',
              'server',
            ].contains(_error!.field))
          Note(color: context.colors.error, child: Text(_error!.message)),
        BusyButton(label: 'Add destination', onPressed: _submit),
      ],
    ),
  );
}
