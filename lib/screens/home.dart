import 'package:material_ui/material_ui.dart' hide Page;

import '../api/models.dart';
import '../state.dart';
import '../widgets/common.dart';
import 'inbox_settings.dart';
import 'insights.dart';
import 'mail_list.dart';
import 'new_inbox.dart';
import 'reader.dart';
import 'settings.dart';

/// Which messages are on screen.
class MailView {
  const MailView({this.folder = 'inbox', this.inboxId});
  final String folder;
  final String? inboxId;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  MailView _view = const MailView();

  /// The message in the side pane, on wide screens.
  Message? _open;
  var _list = GlobalKey<MailListState>();

  void _show(MailView view) => setState(() {
    _view = view;
    _open = null;
    _list = GlobalKey<MailListState>();
  });

  Future<void> _push(Widget screen) async {
    final result = await Navigator.of(context)
        .push<Object?>(MaterialPageRoute(builder: (_) => screen));
    if (!mounted) return;
    if (result is MailView) {
      _show(result);
    } else {
      _list.currentState?.reload();
    }
  }

  void _openMessage(Message m, bool wide) {
    if (wide) {
      setState(() => _open = m);
      return;
    }
    final list = _list;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => MessageReader(
          id: m.id,
          onChanged: (x) => list.currentState?.update(x),
          onRemoved: (id) => list.currentState?.remove({id}),
          onClose: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final inbox = app.inboxById(_view.inboxId);
    // The inbox on screen was deleted: fall back to everything.
    if (_view.inboxId != null && app.inboxes != null && inbox == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _show(const MailView());
      });
    }
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final list = MailList(
      key: _list,
      view: _view,
      selectedId: wide ? _open?.id : null,
      drawer: _Drawer(view: _view, onView: _show, onPush: _push),
      onOpen: (m) => _openMessage(m, wide),
      onRemoved: (ids) {
        if (ids.contains(_open?.id)) setState(() => _open = null);
      },
      onNewInbox: () => _push(const NewInboxScreen()),
      onInboxSettings: inbox == null
          ? null
          : () => _push(InboxSettingsScreen(id: inbox.id)),
    );
    if (!wide) return list;
    return Row(
      children: [
        SizedBox(width: 380, child: list),
        const VerticalDivider(width: 1),
        Expanded(
          child: _open == null
              ? const Scaffold(
                  body: Center(
                    child: EmptyState(title: 'Select a message to read it.'),
                  ),
                )
              : MessageReader(
                  key: ValueKey(_open!.id),
                  id: _open!.id,
                  embedded: true,
                  onChanged: (x) => _list.currentState?.update(x),
                  onRemoved: (id) => _list.currentState?.remove({id}),
                  onClose: () => setState(() => _open = null),
                ),
        ),
      ],
    );
  }
}

class _Drawer extends StatelessWidget {
  const _Drawer({
    required this.view,
    required this.onView,
    required this.onPush,
  });
  final MailView view;
  final ValueChanged<MailView> onView;
  final ValueChanged<Widget> onPush;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final inboxes = app.inboxes ?? const <Inbox>[];
    final unread = inboxes.fold(0, (n, i) => n + i.stats.unread);
    final spam = inboxes.fold(0, (n, i) => n + i.stats.spam);

    Widget item(
      String label,
      Widget icon, {
      int count = 0,
      bool selected = false,
      required VoidCallback onTap,
    }) => ListTile(
      dense: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      selected: selected,
      selectedTileColor: context.colors.secondaryContainer,
      selectedColor: context.colors.onSurface,
      leading: SizedBox(width: 22, child: Center(child: icon)),
      title: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.text.bodyLarge,
      ),
      trailing: count > 0 ? Text('$count', style: context.muted) : null,
      onTap: () {
        Navigator.of(context).pop(); // close the drawer first
        onTap();
      },
    );

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(text, style: context.muted),
    );
    bool folder(String f) => view.inboxId == null && view.folder == f;

    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'MailLess',
                    style: context.text.titleLarge!.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    Uri.parse(app.serverUrl!).authority,
                    style: context.muted,
                  ),
                ],
              ),
            ),
            item(
              'All inboxes',
              const Icon(Icons.inbox_outlined, size: 20),
              count: unread,
              selected: folder('inbox'),
              onTap: () => onView(const MailView()),
            ),
            item(
              'Starred',
              const Icon(Icons.star_outline, size: 20),
              selected: folder('starred'),
              onTap: () => onView(const MailView(folder: 'starred')),
            ),
            item(
              'Spam',
              const Icon(Icons.report_gmailerrorred, size: 20),
              count: spam,
              selected: folder('spam'),
              onTap: () => onView(const MailView(folder: 'spam')),
            ),
            heading('Inboxes'),
            for (final i in inboxes)
              item(
                i.name,
                CircleAvatar(
                  radius: 5,
                  backgroundColor: inboxColor(context, i.id, paused: i.paused),
                ),
                count: i.stats.unread,
                selected: view.inboxId == i.id,
                onTap: () => onView(MailView(inboxId: i.id)),
              ),
            item(
              'New inbox',
              const Icon(Icons.add, size: 20),
              onTap: () => onPush(const NewInboxScreen()),
            ),
            const Divider(height: 24),
            item(
              'Insights',
              const Icon(Icons.bar_chart, size: 20),
              onTap: () => onPush(const InsightsScreen()),
            ),
            item(
              'Account settings',
              const Icon(Icons.settings_outlined, size: 20),
              onTap: () => onPush(const SettingsScreen()),
            ),
            item(
              'Sign out',
              const Icon(Icons.logout, size: 20),
              onTap: app.signOut,
            ),
          ],
        ),
      ),
    );
  }
}
