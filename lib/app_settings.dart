/// The app's own settings, opened from the dashboard's menu. Everything else is
/// the website's.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'device.dart';
import 'notifications.dart';
import 'theme.dart';
import 'ui.dart';

/// The website's inbox colours, picked from an inbox's id the same way, so a
/// dot here is the dot in the dashboard.
const _hues = [
  Color(0xFFED756E),
  Color(0xFF4CB86A),
  Color(0xFF4BA3F7),
  Color(0xFFD179CA),
  Color(0xFFC99500),
  Color(0xFF00B9C3),
  Color(0xFF9E8CF4),
  Color(0xFFE97292),
];

Color inboxColour(String id) =>
    _hues[id.codeUnits.fold(0, (h, c) => (h * 31 + c) % 360) % _hues.length];

/// What the screen can say about notifications.
enum _State {
  loading,

  /// This build was made without Firebase (README, Notifications).
  unbuilt,

  /// Your own server hasn't been given its Firebase key.
  unconfigured,

  /// They can't be set up right now: not reached, or MailLess Cloud isn't
  /// sending.
  unavailable,

  /// Android won't show them.
  blocked,
  on,
}

class AppSettings extends StatefulWidget {
  const AppSettings({
    super.key,
    required this.home,
    required this.cloud,
    required this.notifications,
    required this.onChangeServer,
  });

  final Uri home;
  final bool cloud;
  final Notifications notifications;
  final VoidCallback onChangeServer;

  @override
  State<AppSettings> createState() => _AppSettingsState();
}

class _AppSettingsState extends State<AppSettings> with WidgetsBindingObserver {
  Notifications get _notifications => widget.notifications;
  _State _state = _State.loading;
  List<Inbox>? _inboxes;
  String _version = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_look());
    unawaited(
      appVersion().then((v) {
        if (mounted) setState(() => _version = v);
      }),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from Android's settings, where the answer may have changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_look());
  }

  Future<void> _look() async {
    _State state;
    try {
      state = !await _notifications.push.available()
          ? _State.unbuilt
          : !await _notifications.serverSends()
          ? (widget.cloud ? _State.unavailable : _State.unconfigured)
          : await _notifications.push.allowed()
          ? _State.on
          : _State.blocked;
    } catch (_) {
      state = _State.unavailable;
    }
    if (!mounted) return;
    setState(() => _state = state);
    if (state != _State.on) return;
    unawaited(_notifications.sync());
    try {
      final api = _notifications.server;
      if (api == null) return;
      final inboxes = await api.inboxes(await readCookies(api.origin));
      if (mounted) setState(() => _inboxes = inboxes);
    } catch (_) {
      // The switches above still work without the list.
    }
  }

  Future<void> _choose({
    bool? newMessages,
    bool? relayFailures,
    bool? previews,
    Set<String>? muted,
  }) async {
    await _notifications.choose(
      newMessages: newMessages,
      relayFailures: relayFailures,
      previews: previews,
      muted: muted,
    );
    if (!mounted) return;
    setState(() {});
    if (!await _notifications.sync() && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Kept on this phone. It takes effect once MailLess is reached.',
            ),
          ),
        );
    }
  }

  Future<void> _allow() async {
    // Android stops showing its question after two refusals.
    if (!await _notifications.push.ask()) await openNotificationSettings();
    await _look();
  }

  @override
  Widget build(BuildContext context) {
    final muted = _notifications.muted;
    final inboxes = _inboxes;
    return AirScreen(
      child: Column(
        children: [
          BrandBar(onBack: () => Navigator.pop(context), title: 'App settings'),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                const _Heading('Notifications'),
                _Card([
                  ...switch (_state) {
                    _State.loading => const [_Row('Checking…')],
                    _State.unbuilt => const [
                      _Row(
                        'Not in this app',
                        text:
                            'This build was made without Firebase. For alerts '
                            'on this phone, add an ntfy relay to an inbox.',
                      ),
                    ],
                    _State.unconfigured => const [
                      _Row(
                        'Not set up on your server',
                        text:
                            'Give it the FCM_SERVICE_ACCOUNT secret, or add an '
                            'ntfy relay to an inbox.',
                      ),
                    ],
                    _State.unavailable => const [
                      _Row(
                        'Not available',
                        text:
                            'Notifications can\'t be set up right now. Check '
                            'your connection.',
                      ),
                    ],
                    _State.blocked => [
                      _Row(
                        'Notifications are off',
                        text: 'Android isn\'t showing them for MailLess.',
                        trailing: const _Link('Turn on'),
                        onTap: _allow,
                      ),
                    ],
                    _State.on => [
                      _Switch(
                        'New messages',
                        text: 'As soon as they arrive',
                        value: _notifications.newMessages,
                        onChanged: (v) => _choose(newMessages: v),
                      ),
                      _Switch(
                        'Relay failures',
                        text: 'When a message couldn\'t be sent on',
                        value: _notifications.relayFailures,
                        onChanged: (v) => _choose(relayFailures: v),
                      ),
                      _Switch(
                        'Show sender and subject',
                        text: 'Off: only “New message”',
                        value: _notifications.previews,
                        onChanged: (v) => _choose(previews: v),
                      ),
                      _Row(
                        'Sound and vibration',
                        text: 'Opens Android\'s settings',
                        trailing: Icon(
                          Icons.north_east,
                          size: 18,
                          color: context.paint.muted,
                        ),
                        onTap: openNotificationSettings,
                      ),
                    ],
                  },
                ]),
                if (_state == _State.on &&
                    inboxes != null &&
                    inboxes.isNotEmpty) ...[
                  const _Heading('Notify me about'),
                  _Card([
                    for (final inbox in inboxes)
                      _Switch(
                        inbox.name,
                        leading: Dot(inboxColour(inbox.id), size: 10),
                        value: !muted.contains(inbox.id),
                        onChanged: (v) => _choose(
                          muted: v
                              ? ({...muted}..remove(inbox.id))
                              : {...muted, inbox.id},
                        ),
                      ),
                  ]),
                ],
                const _Heading('This app'),
                _Card([
                  _Row(
                    'Server',
                    text:
                        '${widget.cloud ? 'MailLess Cloud' : widget.home.host}'
                        ' · Change signs you out',
                    trailing: const _Link('Change'),
                    onTap: widget.onChangeServer,
                  ),
                  _Row(
                    'Version',
                    trailing: Text(
                      _version,
                      style: TextStyle(
                        fontFamily: mono,
                        fontSize: 13,
                        color: context.paint.muted,
                      ),
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: context.paint.muted,
        ),
      ),
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card(this.rows);
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final p = context.paint;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: p.paper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final (i, row) in rows.indexed) ...[
              if (i > 0) Divider(height: 1, color: p.line),
              row,
            ],
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.title, {this.text, this.leading, this.trailing, this.onTap});
  final String title;
  final String? text;
  final Widget? leading, trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (text != null)
                    Text(
                      text!,
                      style: TextStyle(
                        fontSize: 13,
                        color: context.paint.muted,
                      ),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ],
        ),
      ),
    ),
  );
}

/// A row that is a switch: the whole of it can be tapped.
class _Switch extends StatelessWidget {
  const _Switch(
    this.title, {
    required this.value,
    required this.onChanged,
    this.text,
    this.leading,
  });
  final String title;
  final String? text;
  final Widget? leading;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: _Row(
      title,
      text: text,
      leading: leading,
      onTap: () => onChanged(!value),
      trailing: Switch(value: value, onChanged: onChanged),
    ),
  );
}

class _Link extends StatelessWidget {
  const _Link(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: context.paint.primary,
    ),
  );
}
