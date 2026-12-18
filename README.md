# PostSink app

The phone app for [PostSink](https://github.com/PostSink/postsink), an inbox for contact forms and webhooks.

Signing in happens on the app's own screens: **PostSink Cloud** with Google or email and password, or, through
*Use self deployed*, your own instance (in a build without a PostSink Cloud address, that is the only choice). After that the app is the PostSink website, on the whole screen. The dashboard, and
anything new in it, comes from the server you signed in to, so the app doesn't need an update when the web dashboard changes.

## Install (Android)

The app will be on **Google Play (coming soon)**. Until then, and after, the APKs on GitHub work too: download one from the
[latest release](https://github.com/PostSink/postsink-app/releases/latest) and open it on your phone. Android asks you to
allow installs from your browser the first time. Most phones want the `arm64-v8a` file; the `universal` one works on all of
them.

The Google Play app and the APKs are the same app but signed with different keys, so Android won't update one with the
other. Pick one. The app's package name is `com.postsink.app` (earlier versions used `com.hkware.postsink`, which installs
beside the new one: uninstall it).

## Signing in

- **Google** uses Android's own account picker. It needs a phone with Google Play services.
- **Creating an account or resetting the password** sends an email link. Opened on the phone, it comes to the app, which
  asks for the new password. If it opens in the browser instead, finish there and sign in to the app.
- **Your own server**: the app signs you in, sets the first password of a new instance, and resets a forgotten one with the
  `ADMIN_PASSWORD` secret. It must be `https://`; plain `http://` is accepted only for `localhost` and local-network
  addresses.
- **Cloudflare Access** in front of your own server: its sign-in is Cloudflare's web page, shown in the app. This hasn't
  been tried. Signing in to Access with Google won't work there.
- Cloudflare's sign-in, when you connect an account, also stays in the app. A Cloudflare account that only signs in with
  Google has to be connected from a browser.
- The session is the website's: a cookie in the app's web view, which ends after 7 days. The app stores no password.

## What the app adds to the website

- Notifications for new messages and failed relays, from any server that has been given a Firebase key (below).
- **App settings**, behind the gear beside your name in the menu: notifications, the server, the version.
- Android's Back closes an open message, menu or panel, then goes back a page.
- Data export opens the share sheet, so you can save the file or send it.
- Links to other sites open in your browser. Connecting a Cloudflare account stays in the app, so that it comes back to
  you signed in.

## Notifications

The server you are signed in to, PostSink Cloud or your own, pushes them through Firebase Cloud Messaging. The app asks once, after your first sign-in. In App settings
you choose new messages, relay failures, which inboxes, and whether a notification shows the sender and subject (that
text passes through Google). They stop when you sign out, and after 30 days without opening the app. While the app is
on screen, Android shows none.

The app starts Firebase with one of two projects:

- **The one it was built with**: `android/app/google-services.json`, from your Firebase project's Android app
  (`com.postsink.app`). It is not kept in git; the release workflow writes it from the `GOOGLE_SERVICES_JSON` secret, and
  without that secret warns and builds without it. The Firebase project needs an Android app named `com.postsink.app`; one
  added for the old `com.hkware.postsink` does not match, so add a new one and put its `google-services.json` in the secret.
- **The one the server names**: a server that sends notifications can also say which Firebase project to use, as its
  `push_config` (the four values `apiKey`, `appId`, `messagingSenderId`, `projectId` of that project's Android app, which
  are not secret). Connecting to such a server, the app keeps them, **restarts**, and from then on uses them in place of the
  built-in project. Connecting to a server that names none, PostSink Cloud for one, puts the built-in one back, again with a
  restart. This is what lets the published app be used with your own Firebase project, with no build of your own.
  Self-hosting is set up in [PostSink's README](https://github.com/PostSink/postsink#notifications-on-your-phone-optional).
  A build with no `google-services.json` at all can get its project this way too.

The server needs the other half either way: the `FCM_SERVICE_ACCOUNT` secret, a service account key **of the same Firebase
project**, since a token only works with the project that made it. So:

- **You, building the official app**: the built-in project is yours. Put its key on PostSink Cloud's Worker and on your own
  self-hosted Worker, and that one build is sent notifications by both. (Name the project on a Worker, and the app uses that
  instead, which is what you want for testing another one.)
- **Someone using the published app with their own deployment**: make a Firebase project, add an Android app
  `com.postsink.app` to it, and give your Worker the service account key and `FCM_CLIENT_CONFIG`. Nothing is built.
- **Someone building the app from source**: either of those, or bake your own `google-services.json` in.
- Without the file or a server that names a project the app has no notifications; without the secret the server sends none,
  and App settings says which half is missing.

The project a server names is only ever used for notifications: it can show a notification that opens a message on the
server you are signed in to, which that server could do anyway.

## Not in the app

- Notifications need the Firebase setup above. Without it, add an **ntfy** relay to an inbox for alerts on your phone.
- Online only.
- No iOS download. The Xcode project is here but has not been built or tested.

## Build it

With Flutter 3.50.1:

```bash
flutter pub get
flutter run                  # on a connected phone or emulator
flutter build apk --release  # build/app/outputs/flutter-apk/app-release.apk
flutter build appbundle --release  # build/app/outputs/bundle/release/app-release.aab, for Google Play
```

A local release build is signed with the debug key, so it can't be installed over a downloaded release (or the other way
round) without uninstalling first.

## Release it

Push a version tag. The [release workflow](.github/workflows/release.yml) tests, builds, signs and publishes the APKs and the app bundle (`.aab`):

```bash
git tag v0.4.0 && git push origin v0.4.0
```

PostSink Cloud is in the app only if the build is told where it is: the workflow passes the repository **variable**
`CLOUD_URL` (Settings → Secrets and variables → Actions → Variables) as `--dart-define=CLOUD_URL=...`. Without it, as in a
fork or a build from source, the app has no PostSink Cloud and no Google sign-in: it opens on the address of your own
instance. Nothing about Google is set at build time; the sign-in client comes from the server, and only the official key
is registered with it.

```bash
gh variable set CLOUD_URL --body https://in.postsink.com
```

That one variable is the only place the address lives. The emailed set-password link opens the app for the same host: Gradle reads
it from the `CLOUD_URL` the build is given and fills it into the manifest. Without a `CLOUD_URL` that link is not claimed by the app.

To try a build first, run the same workflow by hand (`gh workflow run release.yml`). It signs the APKs and the bundle with
the release key and keeps them with the run, without publishing anything.

Google sign-in and the emailed link recognise the app by that key. For another key, change the fingerprint in the service's
`worker/phone-app.ts` and in its Google *Android* client; a build signed with the debug key gets neither. The app from Google
Play is signed with Google's own key (below), so its fingerprint needs adding the same way, next to the first one.

The bundle is signed with the same key and the same two secrets, which is the **upload key** for Google Play (below). It needs two repository secrets: `ANDROID_KEYSTORE_BASE64` (a PKCS12 keystore with the alias `mailless`) and
`ANDROID_KEYSTORE_PASSWORD`, and for notifications `GOOGLE_SERVICES_JSON` (the whole file):

```bash
gh secret set GOOGLE_SERVICES_JSON < android/app/google-services.json
```

Keep a backup of the keystore: without it, no new version can update an installed one.

The Android build number is the workflow's run number. Renaming or recreating `release.yml` restarts it at 1, and phones
refuse an update with a lower number, so add an offset to it if you ever do that.

If you fork this, change the application ID in `android/app/build.gradle.kts` and use your own key.

## Google Play

The workflow builds the bundle; these steps are the owner's, in the [Play Console](https://play.google.com/console):

1. **Create the app** with the package name `com.postsink.app`. It can't be changed afterwards.
2. **Turn on Play App Signing** (on by default for new apps). The key in `ANDROID_KEYSTORE_BASE64` is then only the *upload
   key*: Google holds the key that signs what people install. Under *Test and release → App signing*, copy the SHA-1 and
   SHA-256 of the *app signing key certificate* and add them where the release key's fingerprint is used (Google sign-in's
   *Android* client and `worker/phone-app.ts`, above). Without that, the Google Play app has no Google sign-in and doesn't
   claim the emailed set-password link.
3. **Upload the `.aab`** from a release (or from a manual run of the workflow) to a release in a test track.
4. **Closed test**: a personal developer account made after November 2023 has to run a closed test with at least 12 testers
   opted in for 14 days in a row before it can apply for production access. Do this first, then apply for production.
5. **Store listing**: the privacy policy is `https://postsink.com/privacy`. The *Data safety* form lists: email address
   (account), message contents (the messages the web view shows and the notification text), and the push token (device or
   other IDs, used for notifications). The app has no ads or analytics of its own.
6. **Firebase**: in the Firebase console add an Android app `com.postsink.app` to the project, download its
   `google-services.json`, and set it as the `GOOGLE_SERVICES_JSON` secret (above). Also add the Play app signing SHA-1
   there if it asks for one.

## Tests

```bash
flutter analyze
flutter test
```

Run it as PostSink Cloud's app with `--dart-define=CLOUD_URL=https://...`, or point it at a local `wrangler dev` with
`--dart-define=CLOUD_URL=http://localhost:8787` and `adb reverse tcp:8787 tcp:8787`. Without `CLOUD_URL`, the app connects to
your own instance only; type the local address in then (the tests cover both).

## Working with the web app

The app has its own screens for getting in (`lib/onboarding.dart`, `lib/server.dart`, `lib/sign_in/`) and App settings.
Signing in calls these routes, and hands the `Set-Cookie` headers they answer with to the web view:

- PostSink Cloud: `/api/auth/email/login`, `/link`, `/password`, and `/api/auth/google/app`;
- your own instance: `/api/admin/login`, `/setup`, `/recover`;
- both: `/api/admin/session`, which says how to sign in.

For notifications, with the web view's own cookie, the app also calls the server's `/api/admin/inboxes` and
`PUT /api/admin/push`, and `/api/push/forget` once signed out; `/api/admin/session` says whether the server can send them
(`push`, and the project to use as `push_config`: at the top for your own instance, in `extension` for PostSink Cloud). A tapped notification opens
`/mail/inbox/{id}?m={message}`.

The website knows the app by the JavaScript channel named `PostSinkApp`, and shows its gear when there is one named
`PostSinkAppSettings`. The app, in turn, relies on a few things in it:

- being signed out shows as `/login`, `/signup`, `/reset` or `/set-password`, which is when the app takes over again;
- exports are downloaded through a `blob:` link with a `download` name;
- dark mode is a class on `<html>`;
- an open dialog or menu has a `dialog`, `alertdialog`, `menu` or `listbox` role and closes on Escape.

## License

[MIT](LICENSE)
