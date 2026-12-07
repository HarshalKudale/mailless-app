// A port of the draft handling in MailLess's src/components/inbox-form.tsx, src/lib/kinds.ts,
// src/lib/site.ts, src/lib/cloudflare-link.ts and the integration snippets.
import 'dart:convert';

import '../api/models.dart';

const inboxKinds =
    <({String value, String title, String text, String defaultName})>[
      (
        value: 'form',
        title: 'Website form',
        text: 'A contact or support form on your site. Shows who wrote, with Reply.',
        defaultName: 'Contact form',
      ),
      (
        value: 'webhook',
        title: 'Webhook',
        text:
            'Reports and alerts from automations and CI. Shows what happened.',
        defaultName: 'Webhook',
      ),
      (
        value: 'generic',
        title: 'General',
        text: 'Anything else that can POST. Plain list, no assumptions.',
        defaultName: 'Notifications',
      ),
    ];

String kindTitle(String kind) => inboxKinds
    .firstWhere((k) => k.value == kind, orElse: () => inboxKinds.last)
    .title;

class InboxDraft {
  String name = '';
  String description = '';
  String mode = 'browser';
  String kind = 'form';
  bool forwardEnabled = false;
  String forwardProvider = 'cloudflare';
  List<String> forwardTo = [];
  List<MatchRule> forwardRules = [];
  String forwardMatch = 'all';
  String senderLocal = 'contact';
  String senderDomain = '';
  String senderName = '';
  String subjectTemplate = '[{{inbox}}] New message from {{name}}';
  String replyToField = 'email';
  List<String> allowedOrigins = [];
  String honeypotField = 'website';
  String turnstileSecret = '';
  Filters filters = Filters(requiredFields: ['email', 'message']);
  String rateLimitMax = '5';
  String rateLimitWindow = '60';
  String dailyLimit = '200';
  String retentionDays = '';

  InboxDraft();

  factory InboxDraft.fromInbox(Inbox m) {
    final at = m.senderEmail.indexOf('@');
    final local = at < 0 ? m.senderEmail : m.senderEmail.substring(0, at);
    return InboxDraft()
      ..name = m.name
      ..description = m.description
      ..mode = m.mode
      ..kind = m.kind
      ..forwardEnabled = m.forwardEnabled
      ..forwardProvider = m.forwardProvider
      ..forwardTo = m.forwardTo
      ..forwardRules = m.forwardRules
      ..forwardMatch = m.forwardMatch
      ..senderLocal = local.isEmpty ? 'contact' : local
      ..senderDomain = at < 0 ? '' : m.senderEmail.substring(at + 1)
      ..senderName = m.senderName
      ..subjectTemplate = m.subjectTemplate
      ..replyToField = m.replyToField
      ..allowedOrigins = m.allowedOrigins
      ..honeypotField = m.honeypotField
      ..turnstileSecret = m.turnstileSecret
      ..filters = m.filters
      ..rateLimitMax = '${m.rateLimitMax}'
      ..rateLimitWindow = '${m.rateLimitWindow}'
      ..dailyLimit = '${m.dailyLimit}'
      ..retentionDays = m.retentionDays?.toString() ?? '';
  }

  /// Sensible starting settings for a new inbox of this kind.
  void applyKind(String value) {
    kind = value;
    switch (value) {
      case 'form':
        mode = 'browser';
        rateLimitMax = '5';
        honeypotField = 'website';
        replyToField = 'email';
        filters = Filters(requiredFields: ['email', 'message']);
      case 'webhook':
        mode = 'server';
        rateLimitMax = '60';
        honeypotField = '';
        replyToField = '';
        filters = Filters(maxLinks: null, maxFieldLength: 20000);
      default:
        mode = 'server';
        rateLimitMax = '60';
        honeypotField = '';
        replyToField = 'email';
        filters = Filters();
    }
  }

  void applyMode(String value) {
    mode = value;
    rateLimitMax = value == 'server' ? '60' : '5';
    filters.requiredFields = value == 'server' ? [] : ['email', 'message'];
  }

  /// "" until a domain is chosen, so an inbox that never forwards has no sender.
  String get senderEmail => senderDomain.trim().isEmpty
      ? ''
      : '${senderLocal.trim().toLowerCase()}@${senderDomain.trim().toLowerCase()}';

  static num? _number(String s) =>
      s.trim().isEmpty ? 0 : num.tryParse(s.trim());

  Map<String, dynamic> toBody() {
    final browser = mode == 'browser';
    return {
      'name': name.trim(),
      'description': description.trim(),
      'mode': mode,
      'kind': kind,
      'forward_enabled': forwardEnabled,
      'forward_provider': forwardProvider,
      'forward_to': forwardTo,
      'forward_rules': [
        for (final r in forwardRules)
          if (r.field.trim().isNotEmpty) r.toJson(),
      ],
      'forward_match': forwardMatch,
      'sender_email': senderEmail,
      'sender_name': senderName.trim(),
      'subject_template': subjectTemplate,
      'reply_to_field': replyToField.trim(),
      'allowed_origins': browser ? allowedOrigins : <String>[],
      'honeypot_field': browser ? honeypotField.trim() : '',
      'turnstile_secret': browser ? turnstileSecret : '',
      'filters': filters.toJson(),
      'rate_limit_max': _number(rateLimitMax),
      'rate_limit_window': _number(rateLimitWindow),
      'daily_limit': _number(dailyLimit),
      'retention_days': retentionDays.trim().isEmpty
          ? null
          : _number(retentionDays),
    };
  }

  String get fingerprint => jsonEncode(toBody());
}

final emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
final domainPattern = RegExp(r'^([a-z0-9-]+\.)+[a-z]{2,}$');
final originPattern = RegExp(r'^https?://(\*\.)?[A-Za-z0-9.-]+(:\d+)?$');

bool _isIp(String h) => RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(h);

/// Turns what a person types ("example.com") into allowed CORS origins.
List<String> originsFromSite(String input) {
  final t = input.trim();
  if (t.isEmpty) return [];
  final u = Uri.tryParse(
    RegExp(r'^https?://', caseSensitive: false).hasMatch(t) ? t : 'https://$t',
  );
  if (u == null) return [];
  final host = u.host.toLowerCase();
  if (host != 'localhost' && !domainPattern.hasMatch(host) && !_isIp(host)) {
    return [];
  }
  final port = u.hasPort ? ':${u.port}' : '';
  final scheme = u.scheme.toLowerCase();
  final origins = ['$scheme://$host$port'];
  if (host.startsWith('www.')) {
    origins.add('$scheme://${host.substring(4)}$port');
  } else if (!_isIp(host) &&
      host != 'localhost' &&
      host.split('.').length == 2) {
    origins.add('$scheme://www.$host$port');
  }
  return origins;
}

const _hosted = [
  '.workers.dev',
  '.pages.dev',
  '.netlify.app',
  '.vercel.app',
  '.github.io',
  '.onrender.com',
  '.herokuapp.com',
];

String senderDomainFromSite(String input) {
  final origins = originsFromSite(input);
  if (origins.isEmpty) return '';
  final host = Uri.parse(origins.first).host
      .replaceFirst(RegExp(r'^www\.'), '');
  if (host == 'localhost' || _isIp(host) || _hosted.any(host.endsWith)) {
    return '';
  }
  return host;
}

const tokenPermissions = [
  (key: 'zone', type: 'read', label: 'See your domains'),
  (
    key: 'email_routing_address',
    type: 'edit',
    label: 'Verify the addresses that get email copies',
  ),
  (
    key: 'email_sending',
    type: 'edit',
    label: 'Set up your domains for sending',
  ),
];

/// Cloudflare's "Create API token" page with the permissions filled in.
String tokenLink() {
  final keys = jsonEncode([
    for (final p in tokenPermissions) {'key': p.key, 'type': p.type},
  ]);
  return 'https://dash.cloudflare.com/profile/api-tokens'
      '?permissionGroupKeys=${Uri.encodeComponent(keys)}'
      '&accountId=%2A&zoneId=all&name=MailLess';
}

/// (title, code) pairs showing how to post to this inbox.
List<(String, String)> snippets(Inbox m, String baseUrl, [String? apiKey]) {
  final url = '$baseUrl/v1/send/${m.slug}';
  if (m.mode == 'server') {
    final key = apiKey ?? 'cmfr_YOUR_API_KEY';
    return [
      (
        'curl',
        'curl -X POST \'$url\' \\\n  -H \'Authorization: Bearer $key\' \\\n  -H \'Content-Type: application/json\' \\\n  -d \'{"title":"Nightly report","message":"All 42 checks passed.","status":"ok"}\'',
      ),
      (
        'Node',
        'const res = await fetch("$url", {\n  method: "POST",\n  headers: {\n    Authorization: `Bearer \${process.env.CONTACTME_KEY}`, // keep the key in a server-side secret\n    "Content-Type": "application/json",\n  },\n  body: JSON.stringify({ title: "Nightly report", message: "All 42 checks passed.", status: "ok" }),\n});\nif (!res.ok) throw new Error((await res.json()).error.message);',
      ),
      (
        'Python',
        'import os, requests\n\nr = requests.post(\n    "$url",\n    headers={"Authorization": f"Bearer {os.environ[\'CONTACTME_KEY\']}"},\n    json={"title": "Nightly report", "message": "All 42 checks passed.", "status": "ok"},\n    timeout=10,\n)\nr.raise_for_status()',
      ),
    ];
  }
  final reply = m.replyToField.isEmpty ? 'email' : m.replyToField;
  final trap = m.honeypotField.isEmpty
      ? ''
      : '\n  <!-- spam trap: leave empty -->\n  <input name="${m.honeypotField}" tabindex="-1" autocomplete="off" aria-hidden="true"\n         style="position:absolute;left:-9999px">\n';
  final turnstile = m.turnstileEnabled
      ? '\n  <div class="cf-turnstile" data-sitekey="YOUR_SITE_KEY"></div>\n  <script src="https://challenges.cloudflare.com/turnstile/v0/api.js" async defer></script>\n'
      : '';
  return [
    (
      'fetch()',
      'const form = document.querySelector("form");\nform.addEventListener("submit", async (e) => {\n  e.preventDefault();\n  const button = form.querySelector("button");\n  button.disabled = true;\n  try {\n    const res = await fetch("$url", {\n      method: "POST",\n      headers: { "Content-Type": "application/json" },\n      body: JSON.stringify(Object.fromEntries(new FormData(form))),\n    });\n    const data = await res.json();\n    if (data.ok) {\n      form.reset();\n      alert("Thanks! Your message was sent.");\n    } else {\n      alert(data.error.message);\n    }\n  } catch {\n    alert("Couldn\'t send your message. Please try again.");\n  }\n  button.disabled = false;\n});',
    ),
    (
      'HTML form',
      '<form action="$url" method="POST">\n  <input name="name" placeholder="Your name" required>\n  <input name="$reply" type="email" placeholder="Email" required>\n  <textarea name="message" required></textarea>\n$trap$turnstile\n  <button>Send</button>\n</form>',
    ),
  ];
}
