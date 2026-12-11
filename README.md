# MailLess app

The phone app for [MailLess](https://github.com/HarshalKudale/mailless), an inbox for contact forms and webhooks.

It is the MailLess website in an app: a welcome screen, then the sign-in page of **MailLess Cloud**, then the dashboard on
the whole screen. *Use self deployed*, under the sign-in page, switches to your own instance. The screens, and anything new
in them, come from the server you sign in to, so the app doesn't need an update when the web dashboard changes.

## Install (Android)

Download an APK from the [latest release](https://github.com/HarshalKudale/mailless-app/releases/latest) and open it on your
phone. Android asks you to allow installs from your browser the first time. Most phones want the `arm64-v8a` file; the
`universal` one works on all of them.

Updating from 0.1: choose your server and sign in once more.

## Signing in

- **Google sign-in doesn't work inside apps**; Google blocks it. Use your email and password. An account made with Google
  gets a password from *Forgot it?*. This also applies to Cloudflare's own sign-in when you connect an account: a Cloudflare
  account that only signs in with Google has to be connected from a browser.
- **Creating an account or resetting the password** sends an email link, which opens in your browser. Finish there, then sign
  in to the app.
- **Your own server** must be `https://`. Plain `http://` is accepted only for `localhost` and local-network addresses.
- **Cloudflare Access** in front of your own server: its sign-in opens in the app, but this hasn't been tried. Signing in to
  Access with Google won't work.
- The session is the website's: a cookie in the app's web view, which ends after 7 days. The app stores no password.

## What the app adds to the website

- Android's Back closes an open message, menu or panel, then goes back a page.
- Data export opens the share sheet, so you can save the file or send it.
- Links to other sites open in your browser. Connecting a Cloudflare account stays in the app, so that it comes back to
  you signed in.

## Not in the app

- No push notifications. For alerts on your phone, add an **ntfy** relay to an inbox.
- Online only.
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

Point the app at another deployment (a local `wrangler dev`, say) with `--dart-define=CLOUD_URL=http://localhost:8787` and
`adb reverse tcp:8787 tcp:8787`.

## Working with the web app

`lib/` is only the shell. The one thing the website knows about it is the JavaScript channel named `MailLessApp`: when that
exists, the page leaves out Google sign-in. The shell, in turn, relies on a few things in the website:

- the signed-out pages are `/login`, `/signup`, `/reset` and `/set-password` (that is where *Use self deployed* shows);
- exports are downloaded through a `blob:` link with a `download` name;
- dark mode is a class on `<html>`;
- an open dialog or menu has a `dialog`, `alertdialog`, `menu` or `listbox` role and closes on Escape.

## License

[MIT](LICENSE)
