// A port of MailLess's shared/message-view.ts, shared/severity.ts, src/lib/message.ts and
// src/lib/hints.ts, so a message reads the same on the phone as on the web.
// Keep them in step.
import 'dart:convert';

import 'package:intl/intl.dart';

import '../api/models.dart';

/// The object or list a stored value holds, if it holds one.
Object? parseJsonValue(String v) {
  if (!RegExp(r'^\s*[\[{]').hasMatch(v)) return null;
  try {
    final p = jsonDecode(v);
    return p is Map || p is List ? p as Object : null;
  } on FormatException {
    return null; // cut short when stored, or just text that starts with a bracket
  }
}

/// The fields with their structure back. A form post has none.
List<(String, Object?)> toData(List<Field> fields, [String? contentType]) => [
  for (final (k, v) in fields)
    (k, contentType == 'form' ? v : parseJsonValue(v) ?? v),
];

enum Source { form, github, data, text }

Source sourceOf(Message m) {
  // A browser post comes from a stranger, who can put anything in its headers.
  if (m.authVia == 'origin') return Source.form;
  if ((m.event?.startsWith('github:') ?? false) ||
      (m.userAgent?.startsWith('GitHub-Hookshot/') ?? false)) {
    return Source.github;
  }
  if (m.inboxKind == 'form') return Source.form;
  return toData(m.payload, m.contentType).any((e) => e.$2 is! String)
      ? Source.data
      : Source.text;
}

Map<String, Object?> _objectFrom(Object? v) {
  if (v is Map) return v.cast<String, Object?>();
  if (v is! String) return {};
  final out = <String, Object?>{};
  final line = RegExp(r'^\s*"?(\w+)"?: "?(.*?)"?,?$', multiLine: true);
  for (final m in line.allMatches(v)) {
    out.putIfAbsent(m.group(1)!, () => m.group(2));
  }
  return out;
}

String _text(Object? v) => v is String || v is num ? '$v' : '';

class GithubView {
  GithubView(
    this.event,
    this.title,
    this.actor,
    this.repo,
    this.url,
    this.body,
    this.facts,
  );
  final String event, title, actor, repo, url, body;
  final List<Field> facts;
}

String _guessEvent(Map<String, Object?> d) {
  if (d.containsKey('zen')) return 'ping';
  if (d.containsKey('comment')) {
    return d.containsKey('issue')
        ? 'issue_comment'
        : 'pull_request_review_comment';
  }
  if (d.containsKey('review')) return 'pull_request_review';
  for (final k in ['pull_request', 'release', 'workflow_run']) {
    if (d.containsKey(k)) return k;
  }
  if (d.containsKey('issue')) return 'issues';
  return d.containsKey('ref') && d.containsKey('commits') ? 'push' : 'event';
}

GithubView githubView(Message m) {
  var d = <String, Object?>{for (final (k, v) in toData(m.payload)) k: v};
  // Rejected before the form-encoded body was unwrapped: one `payload` field.
  if (m.payload.length == 1 && d['payload'] is Map) {
    d = (d['payload'] as Map).cast<String, Object?>();
  }

  var event = m.event?.replaceFirst(RegExp(r'^github:'), '') ?? '';
  if (event.isEmpty) event = _guessEvent(d);
  final action = _text(d['action']).replaceAll('_', ' ');
  final repository = _objectFrom(d['repository']);
  final issue = _objectFrom(d['issue']);
  final pr = _objectFrom(d['pull_request']);
  final comment = _objectFrom(d['comment']);
  final review = _objectFrom(d['review']);
  final release = _objectFrom(d['release']);
  final run = _objectFrom(d['workflow_run']);
  final thing = d['pull_request'] != null ? pr : issue;
  final ref = _text(d['ref']);
  final branch = ref.replaceFirst(RegExp(r'^refs/(heads|tags)/'), '');
  final commits = d['commits'] is List
      ? (d['commits'] as List).whereType<Map>().toList()
      : const <Map>[];
  final repo = _text(repository['full_name']);
  final number = _text(thing['number']);
  final about = [
    if (number.isNotEmpty) '#$number',
    _text(thing['title']),
  ].where((s) => s.isNotEmpty).join(' ');
  String of(String head, String tail) => tail.isEmpty ? head : '$head: $tail';
  String on(String head) => about.isEmpty ? head : '$head on $about';

  String title;
  var body = '';
  var url = '';
  switch (event) {
    case 'ping':
      title = of('Webhook connected', repo);
      body = _text(d['zen']);
    case 'issues':
      title = of('Issue $action'.trim(), about);
      body = _text(issue['body']);
      url = _text(issue['html_url']);
    case 'pull_request':
      final what = action == 'closed' && '${pr['merged']}' == 'true'
          ? 'merged'
          : action == 'synchronize'
          ? 'updated'
          : action;
      title = of('Pull request $what'.trim(), about);
      body = _text(pr['body']);
      url = _text(pr['html_url']);
    case 'issue_comment' || 'pull_request_review_comment':
      title = on(
        action.isNotEmpty && action != 'created'
            ? 'Comment $action'
            : 'New comment',
      );
      body = _text(comment['body']);
      url = _text(comment['html_url']);
    case 'pull_request_review':
      final state = _text(review['state']).replaceAll('_', ' ');
      title = on('Review ${state.isEmpty ? action : state}'.trim());
      body = _text(review['body']);
      url = _text(review['html_url']);
    case 'push':
      final what = ref.startsWith('refs/tags/') ? 'tag' : 'branch';
      title = '${d['deleted']}' == 'true'
          ? 'Deleted $what $branch'
          : what == 'tag'
          ? 'Pushed tag $branch'
          : '${commits.length} ${commits.length == 1 ? 'commit' : 'commits'} pushed to $branch';
      body = commits
          .map((c) => '• ${_text(c['message']).split('\n').first}')
          .join('\n');
      url = _text(d['compare']);
    case 'release':
      final tag = _text(release['tag_name']);
      title = of(
        'Release $action'.trim(),
        tag.isEmpty ? _text(release['name']) : tag,
      );
      body = _text(release['body']);
      url = _text(release['html_url']);
    case 'workflow_run':
      final name = _text(run['name']);
      final conclusion = _text(run['conclusion']);
      title = of(
        '${name.isEmpty ? 'Workflow' : name} ${(conclusion.isEmpty ? action : conclusion).replaceAll('_', ' ')}'
            .trim(),
        _text(run['head_branch']),
      );
      body = _text(run['display_title']);
      url = _text(run['html_url']);
    default:
      title = of('GitHub ${event.replaceAll('_', ' ')}', action);
  }

  final labels = thing['labels'] is List
      ? (thing['labels'] as List)
            .map((l) => _text(_objectFrom(l)['name']))
            .where((s) => s.isNotEmpty)
            .join(', ')
      : '';
  final head = _text(_objectFrom(pr['head'])['ref']);
  final base = _text(_objectFrom(pr['base'])['ref']);
  final facts = <Field>[
    ('Repository', repo),
    ('Event', event.replaceAll('_', ' ')),
    ('State', _text(thing['state'])),
    (
      'Branch',
      head.isNotEmpty && base.isNotEmpty
          ? '$head → $base'
          : event == 'push'
          ? branch
          : _text(run['head_branch']),
    ),
    ('Labels', labels),
  ];

  if (url.isEmpty) url = _text(repository['html_url']);
  return GithubView(
    event,
    title,
    _text(_objectFrom(d['sender'])['login']),
    repo,
    url.startsWith('https://github.com/') ? url : '',
    body,
    [
      for (final f in facts)
        if (f.$2.isNotEmpty) f,
    ],
  );
}

// ---- severity ------------------------------------------------------------

enum Tone { danger, warn, success, info }

final _tones = <(RegExp, Tone)>[
  (
    RegExp(
      r'^(error|err|fail(ed|ure)?|critical|crit|fatal|down|alert|panic|broken)$',
      caseSensitive: false,
    ),
    Tone.danger,
  ),
  (
    RegExp(r'^(warn(ing)?|degraded|slow|retry|flaky)$', caseSensitive: false),
    Tone.warn,
  ),
  (
    RegExp(
      r'^(ok|success(ful)?|pass(ed)?|up|resolved|done|healthy|recovered|complete(d)?)$',
      caseSensitive: false,
    ),
    Tone.success,
  ),
  (
    RegExp(
      r'^(info|notice|started|running|deployed|debug)$',
      caseSensitive: false,
    ),
    Tone.info,
  ),
];
final _severityField = RegExp(
  r'^(level|severity|status|state|result|priority)$',
  caseSensitive: false,
);

({String label, Tone tone})? severityOf(Message m) {
  if (m.inboxKind == 'form') return null;
  for (final (k, v) in m.payload) {
    if (!_severityField.hasMatch(k) || v.trim().isEmpty) continue;
    final value = v.trim();
    if (value.length > 24) return null;
    for (final (re, tone) in _tones) {
      if (re.hasMatch(value)) return (label: value.toLowerCase(), tone: tone);
    }
    return null;
  }
  return null;
}

// ---- who, what, when -----------------------------------------------------

String _field(Message m, String pattern) {
  final re = RegExp(pattern, caseSensitive: false);
  for (final (k, v) in m.payload) {
    if (re.hasMatch(k) && v.trim().isNotEmpty) return v.trim();
  }
  return '';
}

String _nameIn(String value) {
  if (!value.startsWith('{') &&
      !RegExp(r'^(login|name|full_name): ').hasMatch(value)) {
    return value;
  }
  return RegExp(
        r'^\s*"?(?:login|name|full_name)"?: "?([^"\n]+)',
        multiLine: true,
      ).firstMatch(value)?.group(1) ??
      '';
}

({String name, String email, String label}) senderOf(Message m) {
  final email = m.replyTo ?? _field(m, r'e-?mail');
  var name = _field(m, r'^(full[ _-]?)?name$');
  if (name.isEmpty) {
    name = [
      _field(m, r'^first[ _-]?name$'),
      _field(m, r'^last[ _-]?name$'),
    ].where((s) => s.isNotEmpty).join(' ');
  }
  if (name.isEmpty &&
      email.isEmpty &&
      m.inboxKind != null &&
      m.inboxKind != 'form') {
    name = _nameIn(
      _field(m, r'^(source|service|app|bot|sender|from|host|system)$'),
    );
    if (name.isEmpty) name = m.inboxName ?? '';
  }
  return (
    name: name,
    email: email,
    label: name.isNotEmpty ? name : (email.isNotEmpty ? email : 'Anonymous'),
  );
}

List<String> forwardedTo(Message m) => [
  if (m.forwardStatus == 'sent') ...m.forwardTo,
  for (final d in m.deliveries)
    if (d.status == 'sent') d.name,
];

String bodyOf(Message m, [bool orLongest = true]) {
  final named = _field(
    m,
    r'^(message|body|text|report|summary|comments?|details|question|feedback|description|content|markdown)$',
  );
  if (named.isNotEmpty || !orLongest) return named;
  var longest = '';
  for (final (_, v) in m.payload) {
    if (v.length > longest.length) longest = v;
  }
  return longest;
}

String snippetOf(Message m, [int max = 140]) {
  final source = sourceOf(m);
  String line;
  if (source == Source.github) {
    final v = githubView(m);
    line = [v.repo, v.body].where((s) => s.isNotEmpty).join(' · ');
  } else if (source == Source.form) {
    line = bodyOf(m);
  } else {
    line = bodyOf(m, false);
    if (line.isEmpty ||
        (source == Source.data && RegExp(r'^\s*[\[{]').hasMatch(line))) {
      line = toData(m.payload, m.contentType)
          .map((e) => e.$2 is! String ? '${e.$1} {…}' : '${e.$1}: ${e.$2}')
          .join(' · ');
    }
  }
  line = line.replaceAll(RegExp(r'\s+'), ' ');
  return line.length > max ? line.substring(0, max) : line;
}

String displaySubject(Message m) {
  final prefix = m.inboxName == null ? '' : '[${m.inboxName}] ';
  final subject = prefix.isNotEmpty && m.subject.startsWith(prefix)
      ? m.subject.substring(prefix.length)
      : m.subject;
  // GitHub events stored before they got their own subject.
  return subject == 'New message' && sourceOf(m) == Source.github
      ? githubView(m).title
      : subject;
}

String initials(String label) {
  final parts = label
      .replaceFirst(RegExp(r'@.*$'), '')
      .split(RegExp(r'[\s._-]+'))
      .where((s) => s.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  final first = String.fromCharCode(parts.first.runes.first);
  final last = parts.length > 1
      ? String.fromCharCode(parts.last.runes.first)
      : '';
  return (first + last).toUpperCase();
}

int hueOf(String s) {
  var h = 0;
  for (final c in s.codeUnits) {
    h = (h * 31 + c) % 360;
  }
  return h;
}

DateTime _at(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

/// Time today, "Mon 3:04 PM" this week, otherwise the date.
String listTime(int ms) {
  final d = _at(ms);
  final now = DateTime.now();
  if (DateUtilsSameDay.same(d, now)) return DateFormat.jm().format(d);
  if (now.difference(d).inDays < 6) {
    return '${DateFormat.E().format(d)} ${DateFormat.jm().format(d)}';
  }
  return d.year == now.year
      ? DateFormat.MMMd().format(d)
      : DateFormat.yMMMd().format(d);
}

abstract final class DateUtilsSameDay {
  static bool same(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

String fullTime(int ms) =>
    '${DateFormat.yMMMMEEEEd().format(_at(ms))} at ${DateFormat.jm().format(_at(ms))}';

String timeAgo(int? ms) {
  if (ms == null || ms == 0) return 'never';
  var s = ((DateTime.now().millisecondsSinceEpoch - ms) / 1000).round();
  if (s < 1) s = 1;
  if (s < 60) return '${s}s ago';
  if (s < 3600) return '${(s / 60).round()}m ago';
  if (s < 86400) return '${(s / 3600).round()}h ago';
  return '${(s / 86400).round()}d ago';
}

// ---- explanations --------------------------------------------------------

const hints = <String, String>{
  'E_RECIPIENT_PLAN_RESTRICTED': 'An address isn\'t a verified destination. On the Workers Free plan Cloudflare only sends to verified addresses: verify it in the inbox\'s Forward tab, or, if this account is on Workers Paid, set the plan under Account settings → Cloudflare.',
  'E_RECIPIENT_NOT_ALLOWED': 'An address isn\'t allowed, or the sender domain isn\'t onboarded to Email Sending.',
  'E_SENDER_DOMAIN_NOT_AVAILABLE': 'The sender domain isn\'t onboarded to Email Sending (Compute → Email Service → Email Sending → Onboard domain).',
  'E_SENDER_DOMAIN_NOT_CONFIGURED':
      'The sender domain has no Email Sending configuration yet.',
  'E_EMAIL_SENDING_NOT_READY':
      'Domain onboarding is still finishing. Try again in a few minutes.',
  'E_RATE_LIMIT_EXCEEDED':
      'Cloudflare\'s per-zone sending rate was exceeded. Try again shortly.',
  'E_DAILY_LIMIT_EXCEEDED': 'Cloudflare\'s daily sending quota was reached.',
  'E_RECIPIENT_SUPPRESSED':
      'An address is on Cloudflare\'s suppression list (e.g. after a bounce).',
  'E_RESEND_DOMAIN_NOT_VERIFIED': 'The sender domain isn\'t verified in Resend. Add the DNS records Resend shows for it, then try again.',
  'E_RESEND_TEST_DOMAIN': 'Resend only lets its test domain send to your own address. Use a domain you\'ve verified in Resend.',
  'E_RESEND_BAD_KEY': 'Resend didn\'t accept the API key. Create a new one and reconnect under Account settings → Resend.',
  'E_RESEND_RATE_LIMIT': 'Resend\'s rate limit was hit. Try again in a moment.',
  'E_RESEND_QUOTA': 'Your Resend sending quota is used up.',
  'invalid_signature': 'The request said it was signed, but the signature didn\'t check out, so it was refused and nothing was emailed. The content below is exactly what arrived and is not trusted. Check that the sender uses the secret under Connect → Signed webhooks, that nothing in between changes the body, and for Standard Webhooks that the sender\'s clock is right.',
  'honeypot': 'A hidden field was filled in, which is almost always a bot.',
  'marked_spam': 'You moved this to Spam.',
  'blocked_keyword': 'A blocked keyword matched the content.',
  'too_many_links': 'More links than this inbox allows. You can raise the limit under the inbox\'s Settings → Limits.',
  'field_too_long': 'A field was longer than this inbox allows. You can raise the limit under the inbox\'s Settings → Limits.',
  'missing_field': 'A required field was missing.',
  'invalid_email': 'The reply-to field wasn\'t a valid email address.',
};

const spamLabels = <String, String>{
  'invalid_signature': 'Signature failed',
  'honeypot': 'Spam trap',
  'marked_spam': 'Marked as spam',
  'blocked_keyword': 'Blocked keyword',
  'too_many_links': 'Too many links',
  'field_too_long': 'Too long',
  'missing_field': 'Missing field',
  'invalid_email': 'Invalid email',
};
