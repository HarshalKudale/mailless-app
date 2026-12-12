/// Signing in to MailLess Cloud: Google, or an address and password.
library;

import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../device.dart';
import '../theme.dart';
import '../ui.dart';
import 'page.dart';

enum _Step { signIn, signUp, forgot, sent }

class CloudSignIn extends StatefulWidget {
  const CloudSignIn({
    super.key,
    required this.api,
    required this.google,
    required this.onSignedIn,
    required this.footer,
    this.signUp = false,
  });

  final Api api;
  final AskGoogle google;
  final Future<void> Function(List<String> cookies) onSignedIn;

  /// The way to another server.
  final Widget? footer;

  /// Opens on making an account.
  final bool signUp;

  @override
  State<CloudSignIn> createState() => _CloudSignInState();
}

class _CloudSignInState extends State<CloudSignIn> with Sending {
  final _email = TextEditingController();
  final _password = TextEditingController();
  late _Step _step = widget.signUp ? _Step.signUp : _Step.signIn;

  /// Which of the two buttons is waiting.
  bool _withGoogle = false;

  /// Until the server says otherwise: an address and password.
  ServerInfo _info = const ServerInfo(Mode.accounts, email: true);

  @override
  void initState() {
    super.initState();
    _ask();
  }

  Future<void> _ask() async {
    try {
      final info = await widget.api.info();
      if (mounted) setState(() => _info = info);
    } on ApiError catch (e) {
      if (mounted) setState(() => error = e.message);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _go(_Step step) => startOver(() => _step = step);

  Future<void> _signIn() => send(() async {
    _withGoogle = false;
    await widget.onSignedIn(
      await widget.api.emailSignIn(_email.text.trim(), _password.text),
    );
  });

  Future<void> _link() => send(() async {
    await widget.api.emailLink(_email.text.trim());
    _step = _Step.sent;
  });

  Future<void> _google(String clientId) => send(() async {
    _withGoogle = true;
    final String? token;
    try {
      token = await widget.google(clientId);
    } on GoogleSignInException catch (e) {
      final why = e.description ?? '';
      // Backing out needs no message. An app Google doesn't recognise is also
      // reported as cancelled, though, so anything else is said.
      final backedOut = why.toLowerCase();
      if (backedOut.contains('cancelled by user') ||
          backedOut.contains('user cancelled')) {
        return;
      }
      throw ApiError('Google sign-in didn\'t finish. $why'.trim());
    }
    if (token == null) {
      throw ApiError('Google didn\'t say who you are. Try again.');
    }
    await widget.onSignedIn(await widget.api.googleSignIn(token));
  });

  Widget _emailField({VoidCallback? onSubmitted}) => Field(
    'Email',
    _email,
    hint: 'you@example.com',
    keyboard: TextInputType.emailAddress,
    autofill: AutofillHints.email,
    onSubmitted: onSubmitted,
  );

  Widget _switch(String before, String label, _Step to) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Wrap(
      alignment: before.isEmpty ? WrapAlignment.center : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (before.isNotEmpty)
          Text(before, style: TextStyle(color: context.paint.muted)),
        TextButton(onPressed: () => _go(to), child: Text(label)),
      ],
    ),
  );

  Widget _legal(String label, String url) => TextButton(
    onPressed: () =>
        launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
    child: Text(label),
  );

  @override
  Widget build(BuildContext context) {
    final back = _step == _Step.signIn ? null : () => _go(_Step.signIn);
    if (_step == _Step.sent) {
      return SignInPage(
        picture: _Posted(_email.text.trim()),
        title: 'It\'s in the post.',
        text:
            'Check ${_email.text.trim()} for the link, and open it on this '
            'phone to set your password. It works for an hour; look in spam '
            'if it isn\'t there.',
        onBack: back,
        footer: widget.footer,
        children: [
          OutlinedButton(
            onPressed: () => _go(_Step.signIn),
            child: const Text('Back to sign in'),
          ),
        ],
      );
    }
    if (_step == _Step.forgot) {
      return SignInPage(
        title: 'Lost the password?',
        text: 'We\'ll post you a link to set a new one.',
        onBack: back,
        footer: widget.footer,
        children: [
          _emailField(onSubmitted: _link),
          Failure(error),
          Submit('Email me a link', busy: busy, onTap: _link),
          _switch('', 'Back to sign in', _Step.signIn),
        ],
      );
    }
    final signingUp = _step == _Step.signUp;
    final clientId = _info.googleClientId;
    return SignInPage(
      title: signingUp ? 'Get your address.' : 'Welcome back.',
      text: signingUp
          ? 'An account takes a minute.'
          : 'Your mail kept arriving.',
      onBack: back,
      footer: widget.footer,
      children: [
        if (clientId != null) ...[
          OutlinedButton.icon(
            onPressed: busy ? null : () => _google(clientId),
            icon: busy && _withGoogle
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const _G(),
            label: const Text('Continue with Google'),
          ),
          const SizedBox(height: 14),
        ],
        if (clientId != null && _info.email) ...[
          Row(
            children: [
              const Expanded(child: Divider()),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'or with your email',
                  style: TextStyle(fontSize: 13, color: context.paint.muted),
                ),
              ),
              const Expanded(child: Divider()),
            ],
          ),
          const SizedBox(height: 14),
        ],
        if (_info.email) ...[
          _emailField(onSubmitted: signingUp ? _link : null),
          if (!signingUp)
            Field(
              'Password',
              _password,
              secret: true,
              autofill: AutofillHints.password,
              onSubmitted: _signIn,
              aside: TextButton(
                onPressed: () => _go(_Step.forgot),
                child: const Text('Forgot it?'),
              ),
            ),
        ],
        Failure(error),
        if (_info.email)
          Submit(
            signingUp ? 'Email me a link' : 'Sign in',
            busy: busy && !_withGoogle,
            onTap: signingUp ? _link : _signIn,
          ),
        signingUp
            ? _switch('Already have an account?', 'Sign in', _Step.signIn)
            : _switch('New here?', 'Get your inbox address', _Step.signUp),
        const Spacer(),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            if (_info.terms != null) _legal('Terms', _info.terms!),
            if (_info.privacy != null) _legal('Privacy', _info.privacy!),
          ],
        ),
      ],
    );
  }
}

/// The envelope with the link in it, addressed.
class _Posted extends StatelessWidget {
  const _Posted(this.to);
  final String to;

  @override
  Widget build(BuildContext context) {
    final p = context.paint;
    return Arrive(
      from: -28,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Envelope(
          tilt: -3,
          child: SizedBox(
            height: 150,
            child: Stack(
              children: [
                Positioned(
                  right: 14,
                  top: 14,
                  child: Container(
                    width: 46,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: Border.all(color: p.primary, width: 2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: MailGlyph(24, color: p.primary),
                  ),
                ),
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: 20,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('To', style: TextStyle(color: p.muted)),
                      Text(
                        to,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: mono, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Google's mark, in its four colours, as on the website's button.
class _G extends StatelessWidget {
  const _G();

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size.square(18), painter: _GPainter());
}

class _GPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final ring = Rect.fromLTWH(
      size.width * .1,
      size.height * .1,
      size.width * .8,
      size.height * .8,
    );
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * .2;
    // Angles in radians, clockwise from three o'clock.
    for (final (colour, from, sweep) in const [
      (0xFFEA4335, 3.66, 1.92),
      (0xFFFBBC05, 2.62, 1.04),
      (0xFF34A853, 0.79, 1.83),
      (0xFF4285F4, 0.0, 0.79),
    ]) {
      canvas.drawArc(ring, from, sweep, false, stroke..color = Color(colour));
    }
    canvas.drawRect(
      Rect.fromLTRB(
        size.width * .5,
        size.height * .4,
        size.width,
        size.height * .6,
      ),
      Paint()..color = const Color(0xFF4285F4),
    );
  }

  @override
  bool shouldRepaint(_GPainter old) => false;
}
