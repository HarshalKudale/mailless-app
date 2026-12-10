import 'package:material_ui/material_ui.dart' hide Page;

import '../api/client.dart';
import '../api/models.dart';
import '../logic/inbox.dart';
import '../state.dart';
import '../widgets/common.dart';
import '../widgets/export_card.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.initialTab = 0});
  final int initialTab;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  void initState() {
    super.initState();
    attempt(AppScope.read(context).refreshInstance);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final instance = app.instance;
    return DefaultTabController(
      length: 4,
      initialIndex: widget.initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Account settings'),
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'General'),
              Tab(text: 'Access'),
              Tab(text: 'Cloudflare'),
              Tab(text: 'Resend'),
            ],
          ),
        ),
        body: instance == null
            ? EmptyState(
                title: 'Loading settings',
                action: BusyButton(
                  filled: false,
                  label: 'Try again',
                  onPressed: () => attempt(app.refreshInstance),
                ),
              )
            : TabBarView(
                children: [
                  Page(
                    children: [
                      _Retention(days: instance.defaultRetentionDays),
                      const ExportCard(),
                      Section(
                        title: 'This app',
                        description: app.isCloud
                            ? 'Signed in to MailLess Cloud (v${app.version}).'
                            : 'Connected to ${app.serverUrl} (v${app.version}).',
                        children: [
                          OutlinedButton.icon(
                            onPressed: app.signOut,
                            icon: const Icon(Icons.logout, size: 18),
                            label: const Text('Sign out'),
                          ),
                          OutlinedButton.icon(
                            onPressed: app.isCloud
                                ? () async {
                                    await app.forgetServer();
                                    app.chooseOwnServer();
                                  }
                                : app.forgetServer,
                            icon: const Icon(Icons.swap_horiz, size: 18),
                            label: Text(
                              app.isCloud
                                  ? 'Use my own server instead'
                                  : 'Use a different address',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Page(
                    children: [
                      if (instance.authMode == 'accounts')
                        const Section(
                          title: 'Sign-in: MailLess Cloud',
                          description: 'To change your password, sign out and choose Forgot password.',
                          children: [],
                        )
                      else if (instance.authMode == 'access')
                        const Section(
                          title: 'Sign-in: Cloudflare Access',
                          description: 'This dashboard is protected by Cloudflare Access, so password sign-in is turned off.',
                          children: [],
                        )
                      else
                        const _ChangePassword(),
                    ],
                  ),
                  Page(
                    onRefresh: () => attempt(app.refreshInstance),
                    children: [
                      const _Cloudflare(),
                      if (instance.cfConnected) ...[
                        const _Plan(),
                        const _Addresses(),
                      ],
                    ],
                  ),
                  const Page(children: [_Resend()]),
                ],
              ),
      ),
    );
  }
}

class _Retention extends StatefulWidget {
  const _Retention({required this.days});
  final int days;
  @override
  State<_Retention> createState() => _RetentionState();
}

class _RetentionState extends State<_Retention>
    with AutomaticKeepAliveClientMixin {
  late String _value = '${widget.days}';

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final n = int.tryParse(_value.trim());
    final valid = n != null && n >= 0 && n <= 3650 && n != widget.days;
    return Section(
      title: 'Message retention',
      description:
          'How long messages are kept before they\'re deleted automatically.',
      children: [
        Input(
          label: 'Keep messages for (days)',
          value: _value,
          keyboard: TextInputType.number,
          help: 'Use 0 to keep them forever. An inbox can override this.',
          onChanged: (v) => setState(() => _value = v),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: BusyButton(
            label: 'Save',
            onPressed: !valid
                ? null
                : () async {
                    final app = AppScope.read(context);
                    await attempt(() async {
                      await app.api.put('/settings', {
                        'default_retention_days': n,
                      });
                      await app.refreshInstance();
                    }, success: 'Retention saved');
                  },
          ),
        ),
      ],
    );
  }
}

class _ChangePassword extends StatefulWidget {
  const _ChangePassword();
  @override
  State<_ChangePassword> createState() => _ChangePasswordState();
}

class _ChangePasswordState extends State<_ChangePassword> {
  String _current = '', _password = '', _confirm = '';
  String? _field, _message;
  int _revision = 0;

  void _fail(String? field, String message) => setState(() {
    _field = field;
    _message = message;
  });

  Future<void> _submit() async {
    if (_password.length < 12) {
      return _fail('password', 'Use at least 12 characters.');
    }
    if (_password != _confirm) {
      return _fail('confirm', 'The passwords don\'t match.');
    }
    final app = AppScope.read(context);
    try {
      await app.api.post('/password', {
        'current': _current,
        'password': _password,
      });
      toast('Password changed. Other devices have been signed out.');
      if (!mounted) return;
      setState(() {
        _current = _password = _confirm = '';
        _field = _message = null;
        _revision++;
      });
    } on ApiError catch (e) {
      if (mounted) _fail(e.field, e.message);
    }
  }

  Widget _input(
    String field,
    String label,
    String value,
    ValueChanged<String> onChanged,
  ) => Input(
    key: ValueKey('$field-$_revision'),
    label: label,
    value: value,
    secret: true,
    error: _field == field ? _message : null,
    onChanged: onChanged,
  );

  @override
  Widget build(BuildContext context) => Section(
    title: 'Change password',
    description: 'Changing it signs you out everywhere else.',
    children: [
      _input('current', 'Current password', _current, (v) => _current = v),
      _input('password', 'New password', _password, (v) => _password = v),
      _input('confirm', 'Confirm new password', _confirm, (v) => _confirm = v),
      if (_message != null && _field == null)
        Text(_message!, style: TextStyle(color: context.colors.error)),
      Align(
        alignment: Alignment.centerLeft,
        child: BusyButton(label: 'Change password', onPressed: _submit),
      ),
    ],
  );
}

class _Cloudflare extends StatefulWidget {
  const _Cloudflare();
  @override
  State<_Cloudflare> createState() => _CloudflareState();
}

class _CloudflareState extends State<_Cloudflare> {
  String _token = '';
  bool _replacing = false;
  ApiError? _error;

  /// Checks the token, then saves it. The server validates again on save.
  Future<void> _connect([String? accountId]) async {
    final app = AppScope.read(context);
    final token = _token.trim();
    setState(() => _error = null);
    try {
      final r = await app.api.post('/cloudflare/token/check', {
        'token': token,
        'account_id': ?accountId,
      });
      await app.api.put('/cloudflare/token', {
        'token': token,
        'account_id': (r['account'] as Json)['id'],
      });
      _token = '';
      _replacing = false;
      await app.refreshInstance();
      toast('Cloudflare connected');
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final i = app.instance!;
    final connected = i.cfConnected && !_replacing;
    final accounts = _error?.data?['accounts'];
    return Section(
      title: 'Cloudflare connection',
      description: 'Optional, only needed for email copies: it lets MailLess see your domains, send from one, and verify recipients.',
      children: [
        if (connected) ...[
          Note(
            icon: Icons.check_circle_outline,
            child: Text(
              'Connected${i.cfAccountName == null ? '' : ' · ${i.cfAccountName}'}',
            ),
          ),
          if (i.cfSource == 'env')
            Text(
              'This token comes from the CF_API_TOKEN Worker secret, so it can only be changed there.',
              style: context.muted,
            )
          else
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => setState(() => _replacing = true),
                  child: const Text('Use a different token'),
                ),
                TextButton(
                  onPressed: () async {
                    if (!await confirm(
                      context,
                      title: 'Disconnect Cloudflare?',
                      body: 'The saved token is removed.',
                      action: 'Disconnect',
                    )) {
                      return;
                    }
                    await attempt(() async {
                      await app.api.delete('/cloudflare/token');
                      await app.refreshInstance();
                    }, success: 'Disconnected');
                  },
                  child: const Text('Disconnect'),
                ),
              ],
            ),
        ] else ...[
          if (i.cfUnreadable)
            const Note(
              child: Text(
                'The saved token can\'t be read any more. Create a new one.',
              ),
            ),
          const Text(
            '1. Create the token. Cloudflare opens with the permissions filled in.\n2. On Cloudflare, Continue to summary, then Create Token.\n3. Copy the token and paste it here.',
          ),
          OutlinedButton.icon(
            onPressed: () => openLink(tokenLink()),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('Create token on Cloudflare'),
          ),
          Input(
            label: 'Paste your token',
            secret: true,
            value: _token,
            onChanged: (v) => _token = v,
          ),
          if (_error != null)
            Note(color: context.colors.error, child: Text(_error!.message)),
          if (_error?.field == 'zone')
            const Text('Add the permission: Zone · Zone · Read (all zones).'),
          if (_error?.field == 'routing')
            const Text(
              'Add the permission: Account · Email Routing Addresses · Edit.',
            ),
          for (final a in jsonList(accounts))
            OutlinedButton(
              onPressed: () => _connect(a['id'] as String),
              child: Text('${a['name'] ?? a['id']}'),
            ),
          BusyButton(label: 'Connect', onPressed: _connect),
          Text(
            'Stored encrypted and never shown again. It permits: ${tokenPermissions.map((p) => p.label.toLowerCase()).join('; ')}.',
            style: context.muted,
          ),
        ],
      ],
    );
  }
}

class _Plan extends StatelessWidget {
  const _Plan();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final i = app.instance!;
    String label(String p) => p == 'paid' ? 'Workers Paid' : 'Workers Free';
    return Section(
      title: 'Your Cloudflare plan',
      description:
          'Currently treated as ${label(i.plan)}. If this is wrong, choose the right one.',
      children: [
        Choices(
          value: i.planSetting,
          onChanged: (v) => attempt(() async {
            await app.api.put('/settings', {'workers_plan': v});
            await app.refreshInstance();
          }, success: 'Plan saved'),
          options: [
            (
              'auto',
              'Automatic',
              i.planDetected == null
                  ? 'Uses what Cloudflare reports. When it can\'t tell, we assume Free.'
                  : 'Cloudflare reports ${label(i.planDetected!)} for the connected account.',
            ),
            ('free', 'Workers Free', 'Copies only go to verified addresses.'),
            (
              'paid',
              'Workers Paid',
              'Copies can go to any address. Nothing to verify.',
            ),
          ],
        ),
      ],
    );
  }
}

class _Addresses extends StatefulWidget {
  const _Addresses();
  @override
  State<_Addresses> createState() => _AddressesState();
}

class _AddressesState extends State<_Addresses> {
  String _email = '';
  int _revision = 0;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Loader<List<DestinationAddress>>(
      load: () async => [
        for (final a in jsonList(
          (await app.api.get('/cloudflare/destinations'))['addresses'],
        ))
          DestinationAddress(a),
      ],
      builder: (context, addresses, reload) => Section(
        title: 'Addresses',
        description: app.instance?.plan == 'paid'
            ? 'On Workers Paid you can forward to any address; this list matters only on Free.'
            : 'On the Free plan copies only go to addresses on this list. Add one and Cloudflare emails it a link to confirm.',
        trailing: IconButton(
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh),
          onPressed: reload,
        ),
        children: [
          Input(
            key: ValueKey(_revision),
            label: 'Add an address',
            hint: 'you@example.com',
            keyboard: TextInputType.emailAddress,
            value: _email,
            onChanged: (v) => _email = v,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: BusyButton(
              label: 'Add',
              onPressed: () async {
                final email = _email.trim().toLowerCase();
                if (!emailPattern.hasMatch(email)) {
                  return toast('Enter a valid email address');
                }
                if (!await attempt(
                  () => app.api.post('/cloudflare/destinations', {
                    'email': email,
                  }),
                  success: 'Verification email sent to $email',
                )) {
                  return;
                }
                if (mounted) {
                  setState(() {
                    _email = '';
                    _revision++;
                  });
                }
                await reload();
              },
            ),
          ),
          if (addresses.isEmpty)
            Text('No addresses yet.', style: context.muted),
          for (final a in addresses)
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a.email,
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      Text(
                        '${a.verified ? 'verified' : 'pending'}${a.usedBy.isEmpty ? '' : ' · used by ${a.usedBy.join(', ')}'}',
                        style: context.muted,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Delete ${a.email}',
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () async {
                    final body = a.usedBy.isEmpty
                        ? 'It will no longer be a verified destination.'
                        : '${a.usedBy.join(', ')} still forward to it, and on the Free plan those copies will fail until it\'s verified again.';
                    if (!await confirm(
                      context,
                      title: 'Remove ${a.email}?',
                      body: body,
                      action: 'Remove',
                    )) {
                      return;
                    }
                    await attempt(
                      () => app.api.delete(
                        '/cloudflare/destinations/${Uri.encodeComponent(a.id)}',
                      ),
                      success: 'Address removed',
                    );
                    await reload();
                  },
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Resend extends StatefulWidget {
  const _Resend();
  @override
  State<_Resend> createState() => _ResendState();
}

class _ResendState extends State<_Resend> {
  String _key = '';
  String? _error;
  bool _replacing = false;

  Future<void> _connect() async {
    final app = AppScope.read(context);
    setState(() => _error = null);
    try {
      await app.api.put('/resend/key', {'key': _key.trim()});
      _key = '';
      _replacing = false;
      await app.refreshInstance();
      toast('Resend connected');
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final i = app.instance!;
    final connected = i.resendConnected && !_replacing;
    return Section(
      title: 'Resend connection',
      description: 'Optional. Another way to send email copies, to any address, from a domain you\'ve verified with Resend.',
      children: [
        if (connected) ...[
          const Note(
            icon: Icons.check_circle_outline,
            child: Text('Connected'),
          ),
          Loader<Json>(
            load: () => app.api.get('/resend/domains'),
            builder: (context, r, _) {
              final domains = jsonList(r['domains']);
              if (r['domains_readable'] != true) {
                return Text(
                  'This key can only send email, so domains can\'t be listed. You\'ll type the sender domain on the inbox.',
                  style: context.muted,
                );
              }
              if (domains.isEmpty) {
                return Text(
                  'No domains yet. Add and verify one in Resend.',
                  style: context.muted,
                );
              }
              return Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final d in domains)
                    Pill(
                      '${d['name']}${d['verified'] == true ? '' : ' (not verified)'}',
                    ),
                ],
              );
            },
          ),
          if (i.resendSource == 'env')
            Text(
              'This key comes from the RESEND_API_KEY Worker secret, so it can only be changed there.',
              style: context.muted,
            )
          else
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => setState(() => _replacing = true),
                  child: const Text('Use a different key'),
                ),
                TextButton(
                  onPressed: () async {
                    if (!await confirm(
                      context,
                      title: 'Disconnect Resend?',
                      body: 'The saved key is removed.',
                      action: 'Disconnect',
                    )) {
                      return;
                    }
                    await attempt(() async {
                      await app.api.delete('/resend/key');
                      await app.refreshInstance();
                    }, success: 'Disconnected');
                  },
                  child: const Text('Disconnect'),
                ),
              ],
            ),
        ] else ...[
          if (i.resendUnreadable)
            const Note(
              child: Text(
                'The saved key can\'t be read any more. Create a new one.',
              ),
            ),
          OutlinedButton.icon(
            onPressed: () => openLink('https://resend.com/api-keys'),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('Create API key on Resend'),
          ),
          Input(
            label: 'Paste your API key',
            hint: 're_…',
            secret: true,
            value: _key,
            error: _error,
            onChanged: (v) => _key = v,
          ),
          BusyButton(label: 'Connect', onPressed: _connect),
          Text(
            'Choose Full access so MailLess can list your domains. The key is stored encrypted and never shown again.',
            style: context.muted,
          ),
        ],
      ],
    );
  }
}
