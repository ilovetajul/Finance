# Google Drive backup – external configuration required

This part **cannot be verified from the source code or from CI**. It lives in your
Google Cloud project. Nothing in this repository contains (or should contain) credentials.

## What the code expects (verified by reading `backup_screen.dart`)

```dart
GoogleSignIn(scopes: ['email', 'https://www.googleapis.com/auth/drive.appdata'])
```

* No `clientId` and no `serverClientId` are passed. On Android, `google_sign_in`
  therefore uses native Google Play Services sign-in, and Google decides whether
  the app is allowed by matching **package name + signing-certificate SHA-1**
  against an **Android-type OAuth client** in your Google Cloud project.
* It reads `account.authentication.accessToken` and calls the Drive REST API
  (`drive/v3/files`, `spaces=appDataFolder`) directly with `package:http`.
  Each upload creates a new `financeflow_backup_<timestamp>_<uuid>.json` file
  in the hidden `appDataFolder`. The old `financeflow_backup.json` is still
  listed for restore. No file is automatically overwritten or deleted.
* A Firebase/Google Services configuration file is **not used**: no
  `com.google.gms.google-services` plugin is applied and no Firebase package is a
  dependency. The stale placeholder `google-services.json` was removed in Phase 3.
  Do not create or edit one to try to fix native Android sign-in.

## Package ID

`com.ilovetajul.financeflow` – identical in `android/app/build.gradle` (namespace and
applicationId) and `MainActivity.kt`. The previous placeholder package ID is no
longer used. Any OAuth client registered for an earlier package must be replaced
or supplemented with one for `com.ilovetajul.financeflow`.

## What you must configure in Google Cloud (I cannot do or check this)

1. **Google Drive API** enabled in the project.
2. **OAuth consent screen** configured, including the scope
   `https://www.googleapis.com/auth/drive.appdata`. While the consent screen is in
   *Testing* status, only accounts listed as test users can sign in.
3. An **OAuth client ID of type "Android"** with:
   * Package name: `com.ilovetajul.financeflow`
   * SHA-1 certificate fingerprint of the key that signs the APK being installed.
4. If the app is ever published through Google Play with *Play App Signing*, also add
   the SHA-1 of Play's app-signing key (shown in Play Console).

Get your local debug SHA-1:

```
keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey \
        -storepass android -keypass android
```

## Signing key and CI-built APKs

GitHub Actions Run #40 confirmed that the configured release keystore was used and that the universal and ABI-split
release APKs were signed by the same certificate. The release certificate SHA-1 is
`E7:79:DD:AB:43:F1:4C:2D:6D:99:D2:09:E5:E0:4C:60:7F:8A:AC:67`. Register an Android OAuth
client for package `com.ilovetajul.financeflow` with this SHA-1 in Google Cloud.
If the release keystore changes, or Google Play App Signing is enabled, register
the corresponding new certificate fingerprint as well. CI can verify the APK
signature but cannot verify the external Google Cloud OAuth client.

## Symptoms when it is misconfigured

Sign-in fails and the app shows "Google লগইন করা যায়নি।" followed by a short diagnostic line in
brackets, for example `(PlatformException code=sign_in_failed message=...ApiException: 10:)`. The same
line is written to the log (`adb logcat`, tag `I/flutter`, prefix `[FinanceFlow] signIn:`), also in release
builds. It contains only the exception type, the plugin error code and a sanitised message (e-mail
addresses and token-like strings are removed). Typical meanings (from general knowledge of `google_sign_in`
on Android, not reproduced against your project): `ApiException: 10` = developer error (package/SHA-1 not
registered for the installed APK), `12500` = consent screen / Play Services configuration, `7` = network.

## Why no `serverClientId` / Web client ID is set

The app only needs an access token for the Drive REST API, which Google issues based on the **Android**
OAuth client (package + SHA-1). A Web client ID is only needed to obtain an ID token or a server auth code
for a backend, which this app does not use. Setting `serverClientId` also requires the Web client to be in
the same Google Cloud project as the Android client, which adds a failure mode without adding a feature.

## Local backups do not depend on any of this

Local backup/restore (file export, share sheet, file picker) works without Google.
