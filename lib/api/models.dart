import 'client.dart';

List<String> _strings(Object? v) => [
  for (final x in (v as List? ?? const [])) '$x',
];
List<Json> jsonList(Object? v) => [
  for (final x in (v as List? ?? const [])) x as Json,
];
int _int(Object? v) => (v as num?)?.toInt() ?? 0;
int? _intOrNull(Object? v) => (v as num?)?.toInt();

class MatchRule {
  MatchRule({this.field = '', this.op = 'is', this.value = ''});
  factory MatchRule.fromJson(Json j) => MatchRule(
    field: j['field'] as String? ?? '',
    op: j['op'] as String? ?? 'is',
    value: j['value'] as String? ?? '',
  );
  String field;
  String op;
  String value;
  Json toJson() => {'field': field, 'op': op, 'value': value};
}

class Filters {
  Filters({
    this.requiredFields = const [],
    this.allowedFields = const [],
    this.maxFieldLength = 5000,
    this.maxLinks = 3,
    this.blockedKeywords = const [],
    this.blockedEmailDomains = const [],
    this.allowedEmailDomains = const [],
    this.blockedIps = const [],
    this.stripHtml = true,
    this.requireValidReplyTo = false,
  });

  factory Filters.fromJson(Json j) => Filters(
    requiredFields: _strings(j['requiredFields']),
    allowedFields: _strings(j['allowedFields']),
    maxFieldLength: _intOrNull(j['maxFieldLength']) ?? 5000,
    maxLinks: _intOrNull(j['maxLinks']),
    blockedKeywords: _strings(j['blockedKeywords']),
    blockedEmailDomains: _strings(j['blockedEmailDomains']),
    allowedEmailDomains: _strings(j['allowedEmailDomains']),
    blockedIps: _strings(j['blockedIps']),
    stripHtml: j['stripHtml'] != false,
    requireValidReplyTo: j['requireValidReplyTo'] == true,
  );

  List<String> requiredFields;
  List<String> allowedFields;
  int maxFieldLength;
  int? maxLinks;
  List<String> blockedKeywords;
  List<String> blockedEmailDomains;
  List<String> allowedEmailDomains;
  List<String> blockedIps;
  bool stripHtml;
  bool requireValidReplyTo;

  Json toJson() => {
    'requiredFields': requiredFields,
    'allowedFields': allowedFields,
    'maxFieldLength': maxFieldLength,
    'maxLinks': maxLinks,
    'blockedKeywords': blockedKeywords,
    'blockedEmailDomains': blockedEmailDomains,
    'allowedEmailDomains': allowedEmailDomains,
    'blockedIps': blockedIps,
    'stripHtml': stripHtml,
    'requireValidReplyTo': requireValidReplyTo,
  };
}

class InboxStats {
  InboxStats(Json j)
    : total = _int(j['total']),
      unread = _int(j['unread']),
      spam = _int(j['spam']),
      forwardFailed = _int(j['forward_failed']),
      destinations = _int(j['destinations']),
      destinationFailed = _int(j['destination_failed']);
  final int total, unread, spam, forwardFailed, destinations, destinationFailed;
}

class Inbox {
  Inbox(this.json);
  final Json json;

  String get id => json['id'] as String;
  String get slug => json['slug'] as String;
  String get name => json['name'] as String;
  String get description => json['description'] as String? ?? '';
  String get status => json['status'] as String;
  bool get paused => status == 'paused';
  String get mode => json['mode'] as String;
  String get kind => json['kind'] as String? ?? 'generic';
  String get signingScheme => json['signing_scheme'] as String? ?? '';
  bool get signingConfigured => json['signing_configured'] == true;
  List<MatchRule> get forwardRules => [
    for (final r in jsonList(json['forward_rules'])) MatchRule.fromJson(r),
  ];
  String get forwardMatch => json['forward_match'] as String? ?? 'all';
  bool get forwardEnabled => json['forward_enabled'] == true;
  String get forwardProvider =>
      json['forward_provider'] as String? ?? 'cloudflare';
  List<String> get forwardTo => _strings(json['forward_to']);
  String get senderEmail => json['sender_email'] as String? ?? '';
  String get senderName => json['sender_name'] as String? ?? '';
  String get subjectTemplate => json['subject_template'] as String? ?? '';
  String get replyToField => json['reply_to_field'] as String? ?? '';
  List<String> get allowedOrigins => _strings(json['allowed_origins']);
  String get honeypotField => json['honeypot_field'] as String? ?? '';
  String get turnstileSecret => json['turnstile_secret'] as String? ?? '';
  bool get turnstileEnabled => json['turnstile_enabled'] == true;
  Filters get filters => Filters.fromJson(json['filters'] as Json? ?? const {});
  int get rateLimitMax => _int(json['rate_limit_max']);
  int get rateLimitWindow => _int(json['rate_limit_window']);
  int get dailyLimit => _int(json['daily_limit']);
  int? get retentionDays => _intOrNull(json['retention_days']);

  /// Only present in the inbox list.
  InboxStats get stats => InboxStats(json['stats'] as Json? ?? const {});
}

class ApiKey {
  ApiKey(Json j)
    : id = j['id'] as String,
      name = j['name'] as String,
      scope = j['scope'] as String,
      prefix = j['prefix'] as String,
      lastUsedAt = _intOrNull(j['last_used_at']),
      revoked = j['revoked_at'] != null;
  final String id, name, scope, prefix;
  final int? lastUsedAt;
  final bool revoked;
}

class Destination {
  Destination(Json j)
    : id = j['id'] as String,
      type = j['type'] as String,
      name = j['name'] as String,
      summary = j['summary'] as String,
      enabled = j['enabled'] == true,
      rules = [for (final r in jsonList(j['rules'])) MatchRule.fromJson(r)],
      lastStatus = j['last_status'] as String?,
      lastError = j['last_error'] as String?,
      lastAt = _intOrNull(j['last_at']);
  final String id, type, name, summary;
  final bool enabled;
  final List<MatchRule> rules;
  final String? lastStatus, lastError;
  final int? lastAt;
}

class Delivery {
  Delivery(Json j)
    : name = j['name'] as String? ?? '',
      status = j['status'] as String? ?? '',
      error = j['error'] as String?;
  final String name, status;
  final String? error;
}

typedef Field = (String, String);

class Message {
  Message({
    required this.id,
    required this.inboxId,
    this.inboxName,
    this.inboxKind,
    this.status = 'received',
    this.isTest = false,
    this.read = false,
    this.starred = false,
    this.errorCode,
    this.errorMessage,
    this.subject = '',
    this.replyTo,
    this.payload = const [],
    this.forwardStatus,
    this.forwardTo = const [],
    this.forwardErrorCode,
    this.forwardErrorMessage,
    this.forwardHeld = false,
    this.deliveries = const [],
    this.emailId,
    this.visitorHash,
    this.country,
    this.origin,
    this.userAgent,
    this.authVia,
    this.contentType,
    this.event,
    this.createdAt = 0,
  });

  factory Message.fromJson(Json j) => Message(
    id: j['id'] as String,
    inboxId: j['inbox_id'] as String,
    inboxName: j['inbox_name'] as String?,
    inboxKind: j['inbox_kind'] as String?,
    status: j['status'] as String,
    isTest: j['is_test'] == true,
    read: j['read'] == true,
    starred: j['starred'] == true,
    errorCode: j['error_code'] as String?,
    errorMessage: j['error_message'] as String?,
    subject: j['subject'] as String? ?? '',
    replyTo: j['reply_to'] as String?,
    payload: [
      for (final p in (j['payload'] as List? ?? const []))
        if (p is List && p.length > 1) ('${p[0]}', '${p[1]}'),
    ],
    forwardStatus: j['forward_status'] as String?,
    forwardTo: _strings(j['forward_to']),
    forwardErrorCode: j['forward_error_code'] as String?,
    forwardErrorMessage: j['forward_error_message'] as String?,
    forwardHeld: j['forward_held'] == true,
    deliveries: [for (final d in jsonList(j['deliveries'])) Delivery(d)],
    emailId: j['email_id'] as String?,
    visitorHash: j['visitor_hash'] as String?,
    country: j['country'] as String?,
    origin: j['origin'] as String?,
    userAgent: j['user_agent'] as String?,
    authVia: j['auth_via'] as String?,
    contentType: j['content_type'] as String?,
    event: j['event'] as String?,
    createdAt: _int(j['created_at']),
  );

  final String id, inboxId, status, subject;
  final String? inboxName, inboxKind, errorCode, errorMessage, replyTo;
  final String? forwardStatus, forwardErrorCode, forwardErrorMessage;
  final String? emailId, visitorHash, country, origin, userAgent, authVia;
  final String? contentType, event;
  final bool isTest, forwardHeld;
  bool read, starred;
  final List<Field> payload;
  final List<String> forwardTo;
  final List<Delivery> deliveries;
  final int createdAt;

  bool get spam => status != 'received';
}

class DestinationAddress {
  DestinationAddress(Json j)
    : id = j['id'] as String,
      email = j['email'] as String,
      verified = j['verified'] == true,
      usedBy = _strings(j['used_by']);
  final String id, email;
  final bool verified;
  final List<String> usedBy;
}

class Instance {
  Instance(Json j)
    : authMode = j['auth_mode'] as String,
      defaultRetentionDays = _int(j['default_retention_days']),
      cfConnected = (j['cloudflare'] as Json)['token_configured'] == true,
      cfUnreadable = (j['cloudflare'] as Json)['token_unreadable'] == true,
      cfSource = (j['cloudflare'] as Json)['token_source'] as String?,
      cfAccountName = (j['cloudflare'] as Json)['account_name'] as String?,
      resendConnected = (j['resend'] as Json)['configured'] == true,
      resendUnreadable = (j['resend'] as Json)['unreadable'] == true,
      resendSource = (j['resend'] as Json)['source'] as String?,
      planSetting = (j['forwarding'] as Json)['plan_setting'] as String,
      plan = (j['forwarding'] as Json)['plan'] as String,
      planDetected = (j['forwarding'] as Json)['plan_detected'] as String?;
  final String authMode, planSetting, plan;
  final int defaultRetentionDays;
  final bool cfConnected, cfUnreadable, resendConnected, resendUnreadable;
  final String? cfSource, cfAccountName, resendSource, planDetected;

  bool connected(String provider) =>
      provider == 'resend' ? resendConnected : cfConnected;
}
