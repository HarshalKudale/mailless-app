import 'package:material_ui/material_ui.dart' hide Page;

import '../api/client.dart';
import '../api/models.dart';
import '../logic/inbox.dart';
import '../state.dart';
import '../widgets/common.dart';
import 'home.dart';
import 'inbox_settings.dart';

class NewInboxScreen extends StatefulWidget {
  const NewInboxScreen({super.key});
  @override
  State<NewInboxScreen> createState() => _NewInboxScreenState();
}

class _NewInboxScreenState extends State<NewInboxScreen> {
  final _draft = InboxDraft()..name = 'Contact form';
  final _name = TextEditingController(text: 'Contact form');
  String _site = '';
  Inbox? _created;
  String? _key;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String? get _problem {
    if (_draft.name.trim().isEmpty) return 'Give it a name';
    if (_draft.mode == 'browser' && originsFromSite(_site).isEmpty) {
      return 'Enter your website, e.g. example.com';
    }
    return null;
  }

  void _pickKind(String kind) => setState(() {
    final untouched =
        _name.text.isEmpty ||
        inboxKinds.any((k) => k.defaultName == _name.text);
    _draft.applyKind(kind);
    if (untouched) {
      _name.text = inboxKinds.firstWhere((k) => k.value == kind).defaultName;
    }
    _draft.name = _name.text;
  });

  Future<void> _create() async {
    final app = AppScope.read(context);
    _draft.allowedOrigins = originsFromSite(_site);
    _draft.senderDomain = senderDomainFromSite(_site);
    await attempt(() async {
      final r = await app.api.post('/inboxes', _draft.toBody());
      await app.refreshQuietly();
      if (!mounted) return;
      setState(() {
        _created = Inbox(r['inbox'] as Json);
        _key = r['api_key'] as String?;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final created = _created;
    return Scaffold(
      appBar: AppBar(title: const Text('New inbox')),
      body: created == null ? _form(context) : _done(context, created),
    );
  }

  Widget _form(BuildContext context) => Page(
    children: [
      Text(
        'Every form or app gets its own inbox, so messages never get mixed up.',
        style: context.muted,
      ),
      Choices(
        value: _draft.kind,
        onChanged: _pickKind,
        options: [for (final k in inboxKinds) (k.value, k.title, k.text)],
      ),
      TextField(
        controller: _name,
        onChanged: (v) => setState(() => _draft.name = v),
        decoration: const InputDecoration(
          labelText: 'Name',
          floatingLabelBehavior: FloatingLabelBehavior.always,
        ),
      ),
      if (_draft.kind == 'generic')
        Choices(
          value: _draft.mode,
          onChanged: (v) => setState(() => _draft.applyMode(v)),
          options: const [
            (
              'browser',
              'A form on my website',
              'Visitors fill it in on your site',
            ),
            ('server', 'A webhook or server', 'Posts JSON with a secret key'),
          ],
        ),
      if (_draft.mode == 'browser')
        Input(
          label: 'Your website',
          hint: 'example.com',
          keyboard: TextInputType.url,
          value: _site,
          onChanged: (v) => setState(() => _site = v),
        ),
      if (_problem != null) Text(_problem!, style: context.muted),
      BusyButton(
        label: 'Create inbox',
        icon: Icons.add,
        onPressed: _problem == null ? _create : null,
      ),
    ],
  );

  Widget _done(BuildContext context, Inbox inbox) => Page(
    children: [
      Text(
        '${inbox.name} is ready',
        style: context.text.headlineSmall!.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      Text(
        'Post to it and the messages show up in this inbox.',
        style: context.muted,
      ),
      if (_key != null)
        Note(
          icon: Icons.key,
          color: context.colors.primary,
          title: 'Copy your secret key now: shown once',
          child: CopyBox(value: _key!, label: 'Secret key'),
        ),
      SnippetCard(inbox: inbox, apiKey: _key),
      FilledButton.icon(
        onPressed: () => Navigator.pop(context, MailView(inboxId: inbox.id)),
        icon: const Icon(Icons.arrow_forward, size: 18),
        label: const Text('Open inbox'),
      ),
      OutlinedButton.icon(
        onPressed: () async {
          // Whatever the settings screen asks to show next is passed on.
          final navigator = Navigator.of(context);
          final next = await navigator.push<Object?>(
            MaterialPageRoute(
              builder: (_) => InboxSettingsScreen(id: inbox.id, initialTab: 1),
            ),
          );
          if (mounted) navigator.pop(next ?? MailView(inboxId: inbox.id));
        },
        icon: const Icon(Icons.forward_to_inbox, size: 18),
        label: const Text('Also email me a copy'),
      ),
    ],
  );
}
