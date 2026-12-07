import 'package:material_ui/material_ui.dart' hide Page;

import '../api/models.dart';
import '../logic/inbox.dart';
import '../logic/message.dart';
import '../state.dart';
import '../widgets/common.dart';

/// Things shown once: a new key, a generated signing secret.
class Fresh {
  String? key;
  String? keyScope;
  String? secret;
}

class SnippetCard extends StatefulWidget {
  const SnippetCard({
    super.key,
    required this.inbox,
    this.apiKey,
    this.showUrl = true,
  });
  final Inbox inbox;
  final String? apiKey;
  final bool showUrl;

  @override
  State<SnippetCard> createState() => _SnippetCardState();
}

class _SnippetCardState extends State<SnippetCard> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final base = AppScope.of(context).serverUrl!;
    final all = snippets(widget.inbox, base, widget.apiKey);
    final tab = _tab.clamp(0, all.length - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: spaced([
        if (widget.showUrl)
          CopyBox(
            prefix: 'POST',
            label: 'URL',
            value: '$base/v1/send/${widget.inbox.slug}',
          ),
        if (widget.inbox.mode == 'browser' &&
            widget.inbox.allowedOrigins.isNotEmpty)
          Text(
            'Works on ${widget.inbox.allowedOrigins.map((o) => o.replaceFirst(RegExp(r'^https?://'), '')).join(', ')}',
            style: context.muted,
          ),
        Wrap(
          spacing: 8,
          children: [
            for (final (i, (title, _)) in all.indexed)
              ChoiceChip(
                label: Text(title),
                selected: i == tab,
                onSelected: (_) => setState(() => _tab = i),
              ),
          ],
        ),
        CodeBlock(code: all[tab].$2),
      ], 10),
    );
  }
}

const _keyNames = {'send': 'Send', 'hook': 'URL', 'read': 'Read'};

/// How things get into this inbox, and how scripts read from it.
class InboxConnectTab extends StatefulWidget {
  const InboxConnectTab({
    super.key,
    required this.inbox,
    required this.keys,
    required this.fresh,
    required this.reload,
  });
  final Inbox inbox;
  final List<ApiKey> keys;
  final Fresh fresh;
  final Future<void> Function() reload;

  @override
  State<InboxConnectTab> createState() => _InboxConnectTabState();
}

class _InboxConnectTabState extends State<InboxConnectTab>
    with AutomaticKeepAliveClientMixin {
  late String _method = widget.inbox.signingConfigured
      ? 'signed'
      : _live('hook')
      ? 'url'
      : 'key';
  String _scheme = 'github';
  String _pasted = '';

  @override
  bool get wantKeepAlive => true;

  bool _live(String scope) =>
      widget.keys.any((k) => k.scope == scope && !k.revoked);

  Future<void> _createKey(String scope) async {
    final app = AppScope.read(context);
    final fresh = widget.fresh;
    final reload = widget.reload;
    final n = widget.keys.where((k) => k.scope == scope).length + 1;
    await attempt(() async {
      final r = await app.api.post('/inboxes/${widget.inbox.id}/keys', {
        'name': '${_keyNames[scope]} key $n',
        'scope': scope,
      });
      fresh
        ..key = r['api_key'] as String
        ..keyScope = scope;
      await reload();
    });
  }

  Future<void> _revoke(ApiKey key) async {
    if (!await confirm(
      context,
      title: 'Revoke ${key.name}?',
      body: 'Anything using it will immediately start getting 401.',
      action: 'Revoke',
    )) {
      return;
    }
    if (!mounted) return;
    final app = AppScope.read(context);
    if (await attempt(
      () => app.api.delete('/inboxes/${widget.inbox.id}/keys/${key.id}'),
      success: 'Key revoked',
    )) {
      await widget.reload();
    }
  }

  Future<void> _turnOn(String scheme, [String? secret]) async {
    final app = AppScope.read(context);
    await attempt(() async {
      final r = await app.api.put('/inboxes/${widget.inbox.id}/signing', {
        'scheme': scheme,
        if (secret != null && secret.isNotEmpty) 'secret': secret,
      });
      widget.fresh.secret = r['secret'] as String?;
      toast(
        r['secret'] != null ? 'Signing secret created' : 'Signing secret saved',
      );
      await widget.reload();
    });
  }

  Future<void> _turnOff() async {
    if (!await confirm(
      context,
      title: 'Turn off signed webhooks?',
      body: 'The service will be refused until it is set up again.',
      action: 'Turn off',
    )) {
      return;
    }
    if (!mounted) return;
    final app = AppScope.read(context);
    if (await attempt(
      () => app.api.delete('/inboxes/${widget.inbox.id}/signing'),
      success: 'Signed webhooks turned off',
    )) {
      widget.fresh.secret = null;
      await widget.reload();
    }
  }

  Widget _keys(String scope, String url) {
    final mine = widget.keys.where((k) => k.scope == scope).toList();
    final shown = widget.fresh.keyScope == scope ? widget.fresh.key : null;
    final value = shown != null && scope == 'hook' ? '$url?key=$shown' : shown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: spaced([
        if (value != null)
          Note(
            icon: Icons.key,
            color: context.colors.primary,
            title:
                '${scope == 'hook' ? 'Your new address' : 'New ${_keyNames[scope]!.toLowerCase()} key'}: copy it now, it won\'t be shown again',
            child: CopyBox(
              value: value,
              label: scope == 'hook' ? 'Address' : 'Key',
            ),
          ),
        for (final k in mine)
          Opacity(
            opacity: k.revoked ? 0.5 : 1,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        k.name,
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      Text(
                        '${k.prefix}… · ${k.revoked ? 'revoked' : 'last used ${timeAgo(k.lastUsedAt)}'}',
                        style: context.muted,
                      ),
                    ],
                  ),
                ),
                if (!k.revoked)
                  IconButton(
                    tooltip: 'Revoke ${k.name}',
                    icon: const Icon(Icons.delete_outline, size: 20),
                    onPressed: () => _revoke(k),
                  ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: BusyButton(
            filled: false,
            icon: Icons.add,
            label:
                'New ${scope == 'hook' ? 'URL' : _keyNames[scope]!.toLowerCase()} key',
            onPressed: () => _createKey(scope),
          ),
        ),
      ], 8),
    );
  }

  List<Widget> _signing(String url) {
    final m = widget.inbox;
    final active = m.signingConfigured ? m.signingScheme : '';
    if (active.isEmpty) {
      return [
        Text(
          'The service and this inbox share a secret, which it uses to sign each request, so no key is ever sent. This is what GitHub\'s Secret field is for.',
          style: context.muted,
        ),
        Choices(
          value: _scheme,
          onChanged: (v) => setState(() => _scheme = v),
          options: const [
            ('github', 'GitHub', ''),
            ('standard', 'Standard Webhooks', 'Svix, Resend and others'),
          ],
        ),
        if (_scheme == 'standard')
          Input(
            label: 'Secret from the service (optional)',
            hint: 'whsec_…',
            help: 'Leave empty to create one here.',
            value: _pasted,
            onChanged: (v) => _pasted = v,
          ),
        BusyButton(
          label: 'Turn on signed webhooks',
          onPressed: () =>
              _turnOn(_scheme, _scheme == 'standard' ? _pasted.trim() : null),
        ),
      ];
    }
    return [
      Pill(
        'On for ${active == 'github' ? 'GitHub' : 'Standard Webhooks'}',
        icon: Icons.verified_user_outlined,
      ),
      if (widget.fresh.secret != null)
        Note(
          icon: Icons.key,
          color: context.colors.primary,
          title: 'Signing secret: copy it now, it won\'t be shown again',
          child: CopyBox(value: widget.fresh.secret!, label: 'Secret'),
        ),
      Text(
        active == 'github'
            ? 'In GitHub: your repository → Settings → Webhooks → Add webhook.\n1. Payload URL: the address above\n2. Content type: application/json\n3. Secret: the signing secret from here (not a send key)\n4. Pick the events you want, then save.'
            : 'What the sender must send:\n• POST to the address above\n• Headers webhook-id, webhook-timestamp (unix seconds) and webhook-signature (v1,<base64>)\n• Requests more than 5 minutes old are refused.',
      ),
      Text(
        'Signed payloads up to 512 KB are accepted, whatever the length and link limits say. Very long fields are cut short before they\'re stored (about 64 KB per message).${active == 'github' ? ' GitHub\'s signature has no timestamp, so someone who captured a request could send it again.' : ''}',
        style: context.muted,
      ),
      Wrap(
        spacing: 8,
        children: [
          BusyButton(
            filled: false,
            label: 'Create a new secret',
            onPressed: () async {
              if (await confirm(
                context,
                title: 'Create a new secret?',
                body: 'The current one stops working straight away.',
                action: 'Create',
              )) {
                await _turnOn(active);
              }
            },
          ),
          TextButton(onPressed: _turnOff, child: const Text('Turn off')),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final m = widget.inbox;
    final base = AppScope.of(context).serverUrl!;
    final url = '$base/v1/send/${m.slug}';
    return Page(
      onRefresh: widget.reload,
      children: [
        if (m.mode == 'browser')
          Section(
            title: 'Add it to your site',
            description: 'Post to this address and the message shows up in the inbox. No key needed: only your websites are allowed.',
            children: [SnippetCard(inbox: m)],
          )
        else
          Section(
            title: 'Send messages to this inbox',
            description: 'Pick what is sending. All three ways use this address and work at the same time.',
            children: [
              CopyBox(prefix: 'POST', label: 'URL', value: url),
              Choices(
                value: _method,
                onChanged: (v) => setState(() => _method = v),
                options: const [
                  (
                    'key',
                    'My own code',
                    'A script, CI job or server that can set a header.',
                  ),
                  (
                    'signed',
                    'GitHub or similar',
                    'A service that asks for a webhook secret.',
                  ),
                  (
                    'url',
                    'Only a URL',
                    'A service with nowhere to put a key or secret.',
                  ),
                ],
              ),
              if (_method == 'key') ...[
                Text(
                  'A send key works like a password: your code sends it with every request, in the Authorization header.',
                  style: context.muted,
                ),
                _keys('send', url),
                SnippetCard(
                  inbox: m,
                  showUrl: false,
                  apiKey: widget.fresh.keyScope == 'send'
                      ? widget.fresh.key
                      : null,
                ),
              ],
              if (_method == 'signed') ..._signing(url),
              if (_method == 'url') ...[
                Text(
                  'A URL key is part of the address you paste into the service. Web addresses end up in logs, so use this only when the other two won\'t work.',
                  style: context.muted,
                ),
                _keys('hook', url),
              ],
            ],
          ),
        Section(
          title: 'Read messages from a script',
          description: 'Optional. A read key lets a script take messages out of this inbox. It can\'t send any.',
          children: [
            _keys('read', url),
            Text(
              'Anyone with a read key can see every message here, including senders\' contact details. Keep it on a server.',
              style: context.muted,
            ),
            if (_live('read'))
              CodeBlock(
                code:
                    'curl \'$base/v1/inbox/${m.slug}/messages?unread=1\' \\\n  -H \'Authorization: Bearer YOUR_READ_KEY\'\n\n# then mark one as read:\ncurl -X PATCH \'$base/v1/inbox/${m.slug}/messages/MESSAGE_ID\' \\\n  -H \'Authorization: Bearer YOUR_READ_KEY\' -H \'Content-Type: application/json\' -d \'{"read":true}\'',
              ),
          ],
        ),
      ],
    );
  }
}
