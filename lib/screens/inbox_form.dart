import 'package:material_ui/material_ui.dart' hide Page;
import 'package:flutter/services.dart';

import '../logic/inbox.dart';
import '../widgets/common.dart';

List<String> _lines(String s) =>
    s.split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();

/// The "Settings" tab of an inbox. Edits go straight into [draft].
class InboxFormSections extends StatelessWidget {
  const InboxFormSections({
    super.key,
    required this.draft,
    required this.slug,
    required this.onChanged,
  });
  final InboxDraft draft;
  final String slug;
  final VoidCallback onChanged;

  void _set(void Function() change) {
    change();
    onChanged();
  }

  Widget _text(
    String label,
    String value,
    void Function(String) apply, {
    String? hint,
    String? help,
    TextInputType? keyboard,
    bool secret = false,
    int lines = 1,
    List<TextInputFormatter>? formatters,
  }) => Input(
    label: label,
    value: value,
    hint: hint,
    help: help,
    keyboard: keyboard,
    secret: secret,
    lines: lines,
    formatters: formatters,
    onChanged: (v) => _set(() => apply(v)),
  );

  @override
  Widget build(BuildContext context) {
    final d = draft;
    final f = d.filters;
    final digits = [FilteringTextInputFormatter.digitsOnly];
    final noSpace = [FilteringTextInputFormatter.deny(RegExp(r'\s'))];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: spaced([
        Section(
          title: 'General',
          children: [
            _text('Name', d.name, (v) => d.name = v),
            CopyBox(value: slug, label: 'Inbox ID'),
            _text(
              'Description (optional)',
              d.description,
              (v) => d.description = v,
              hint: 'Contact form on my portfolio',
            ),
            DropdownButtonFormField<String>(
              initialValue: d.kind,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'What is it for?',
                helperText: 'Only changes how messages are shown. Filters and other settings stay.',
              ),
              items: [
                for (final k in inboxKinds)
                  DropdownMenuItem(value: k.value, child: Text(k.title)),
              ],
              onChanged: (v) => _set(() => d.kind = v!),
            ),
          ],
        ),
        if (d.mode == 'browser')
          Section(
            title: 'Spam protection',
            description: 'Keeps bots and other websites out of your form.',
            children: [
              TagInput(
                label: 'Allowed websites',
                value: d.allowedOrigins,
                hint: 'https://example.com',
                help: 'Only these websites can send messages. https://*.example.com covers subdomains.',
                validate: (v) => originPattern.hasMatch(v)
                    ? null
                    : 'Use scheme + host, e.g. https://example.com',
                onChanged: (v) => _set(() => d.allowedOrigins = v),
              ),
              _text(
                'Spam trap field',
                d.honeypotField,
                (v) => d.honeypotField = v,
                hint: 'website',
                help: 'A hidden field only bots fill in. Those messages are dropped.',
                formatters: noSpace,
              ),
              _text(
                'Cloudflare Turnstile key (optional)',
                d.turnstileSecret,
                (v) => d.turnstileSecret = v,
                hint: '0x4AAAAAAA…',
                help: 'Adds an "are you human" check to every message.',
                secret: true,
              ),
            ],
          ),
        Section(
          title: 'Limits',
          description: 'Stops floods and oversized messages.',
          children: [
            _text(
              d.mode == 'browser' ? 'Messages per visitor' : 'Messages per key',
              d.rateLimitMax,
              (v) => d.rateLimitMax = v,
              keyboard: TextInputType.number,
              formatters: digits,
            ),
            _text(
              'Within (seconds)',
              d.rateLimitWindow,
              (v) => d.rateLimitWindow = v,
              keyboard: TextInputType.number,
              formatters: digits,
            ),
            _text(
              'Daily cap (0 = none)',
              d.dailyLimit,
              (v) => d.dailyLimit = v,
              keyboard: TextInputType.number,
              formatters: digits,
            ),
            _text(
              'Max length per field',
              '${f.maxFieldLength}',
              (v) => f.maxFieldLength = int.tryParse(v) ?? 5000,
              keyboard: TextInputType.number,
              formatters: digits,
            ),
            _text(
              'Max links in a message',
              f.maxLinks?.toString() ?? '',
              (v) => f.maxLinks = int.tryParse(v),
              hint: 'unlimited',
              keyboard: TextInputType.number,
              formatters: digits,
            ),
            if (d.mode == 'server')
              Text(
                'Signed webhooks (GitHub and similar) skip the length and link limits.',
                style: context.muted,
              ),
          ],
        ),
        Section(
          title: 'Filters',
          description: 'Messages these reject go to Spam. Which messages get emailed is set on the Forward tab.',
          children: [
            TagInput(
              label: 'Required fields',
              value: f.requiredFields,
              hint: 'e.g. email',
              help: 'Messages without these are rejected.',
              onChanged: (v) => _set(() => f.requiredFields = v),
            ),
            _text(
              'Blocked words',
              f.blockedKeywords.join('\n'),
              (v) => f.blockedKeywords = _lines(v),
              hint: 'one per line',
              lines: 3,
            ),
            TagInput(
              label: 'Only keep these fields',
              value: f.allowedFields,
              hint: 'empty = keep all',
              help: 'Everything else is dropped.',
              onChanged: (v) => _set(() => f.allowedFields = v),
            ),
            _text(
              'Blocked email domains',
              f.blockedEmailDomains.join('\n'),
              (v) => f.blockedEmailDomains = _lines(v),
              hint: 'mailinator.com',
              lines: 2,
            ),
            _text(
              'Only allow email domains',
              f.allowedEmailDomains.join('\n'),
              (v) => f.allowedEmailDomains = _lines(v),
              hint: 'empty = any domain',
              lines: 2,
            ),
            _text(
              'Blocked IP addresses',
              f.blockedIps.join('\n'),
              (v) => f.blockedIps = _lines(v),
              hint: 'one per line',
              lines: 2,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Remove formatting'),
              subtitle: const Text('Strip HTML tags from messages.'),
              value: f.stripHtml,
              onChanged: (v) => _set(() => f.stripHtml = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Require a real sender email'),
              subtitle: const Text('Reject messages without one.'),
              value: f.requireValidReplyTo,
              onChanged: (v) => _set(() => f.requireValidReplyTo = v),
            ),
          ],
        ),
        Section(
          title: 'Subject, replies and storage',
          children: [
            _text(
              'Subject',
              d.subjectTemplate,
              (v) => d.subjectTemplate = v,
              help: '{{name}} inserts that field from the message, and {{inbox}} this inbox\'s name.',
            ),
            _text(
              'Sender\'s email field',
              d.replyToField,
              (v) => d.replyToField = v,
              hint: 'email',
              help: 'The field that holds the sender\'s email, so “Reply” reaches them.',
              formatters: noSpace,
            ),
            _text(
              'Keep messages for (days)',
              d.retentionDays,
              (v) => d.retentionDays = v,
              hint: 'instance default',
              help: '0 keeps them forever. Empty uses the default.',
              keyboard: TextInputType.number,
              formatters: digits,
            ),
          ],
        ),
      ], 16),
    );
  }
}
