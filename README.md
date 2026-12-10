# MailLess app

The phone app for [MailLess](https://github.com/HarshalKudale/mailless), a self-hosted inbox for contact forms and webhooks
on Cloudflare Workers.

Sign in to **MailLess Cloud** with your email and password, or choose **Use my own server** and enter the address and password of
your own instance. Either way you get the same mail, inbox settings, insights and account settings as the web dashboard. The
app calls the Worker's `/api/admin/*` routes, so a self-hosted instance needs nothing extra deployed.

## Install (Android)

Download an APK from the [latest release](https://github.com/HarshalKudale/mailless-app/releases/latest) and open it on your
phone. Android asks you to allow installs from your browser the first time. Most phones want the `arm64-v8a` file; the
`universal` one works on all of them.

Nothing to set up for MailLess Cloud. For your own server you need a MailLess instance first.

## Signing in

**MailLess Cloud** (the first screen). Enter your email and password. *Create an account* and *Forgot password?* open the
website, which mails a link for setting the password; an account made there with Google gets one the same way. The app
signs in as the website does and keeps the session cookie in the platform's secure storage, not the password. The session
ends after 7 days, so you sign in again weekly. Google sign-in isn't in the app yet.

**Your own server** (second choice, under *Use my own server*):

- The address must be `https://`. Plain `http://` is accepted only for `localhost` and local-network addresses.
- The password isn't stored. The app keeps the session cookie in the platform's secure storage, and the Worker ends a
  session after 7 days, so you sign in again weekly.
- Instances behind **Cloudflare Access** aren't supported yet.

Point the app at another deployment (a local `wrangler dev`, say) with
`flutter run --dart-define=CLOUD_URL=http://10.0.2.2:8787`.

## Not in the app

- No push notifications. For alerts on your phone, add an **ntfy** destination to an inbox (Forward → Chat and push).
  New mail shows up while the app is open (checked every 20 seconds) and on pull-to-refresh.
- Reading is online only.
- No iOS download. The Xcode project is here but has not been built or tested.

## Build it

With Flutter 3.50.1:

```bash
flutter pub get
flutter run                  # on a connected phone or emulator
flutter build apk --release  # build/app/outputs/flutter-apk/app-release.apk
```

A local release build is signed with the debug key, so it can't be installed over a downloaded release (or the other way
round) without uninstalling first.

## Release it

Push a version tag. The [release workflow](.github/workflows/release.yml) tests, builds, signs and publishes the APKs:

```bash
git tag v0.2.0 && git push origin v0.2.0
```

It needs two repository secrets: `ANDROID_KEYSTORE_BASE64` (a PKCS12 keystore with the alias `mailless`) and
`ANDROID_KEYSTORE_PASSWORD`. Keep a backup of the keystore: without it, no new version can update an installed one.

The Android build number is the workflow's run number. Renaming or recreating `release.yml` restarts it at 1, and phones
refuse an update with a lower number, so add an offset to it if you ever do that.

If you fork this, change the application ID in `android/app/build.gradle.kts` and use your own key.

## Tests

```bash
flutter analyze
flutter test
```

`integration_test/app_test.dart` drives the whole app against a real Worker. It sets the password and creates data, so only
point it at a throwaway instance with an empty database:

```bash
# in a MailLess checkout
npx wrangler dev --port 8787 --persist-to /tmp/mailless-throwaway
# here, with an Android emulator running (10.0.2.2 is the host machine)
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart \
  --dart-define=SERVER=http://10.0.2.2:8787
```

## Keeping it in step with the web app

`lib/logic/` is a Dart port of `shared/message-view.ts`, `shared/severity.ts` and the helpers in `src/lib/` from the
MailLess repository. When one of those changes, or an admin route does, update the port too.

## License

[MIT](LICENSE)
