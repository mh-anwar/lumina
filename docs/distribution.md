# Android distribution checklist

Lumina is an MIT-licensed fork of [Luminar](https://github.com/snwagbata/luminar). Retain the upstream notice and bundled font licences. Check ownership of `app.luminar.luminar` before submitting anywhere. Changing that ID or signing with a different certificate prevents an in-place update from the GitHub APK. Back up lights privately and verify a restore before uninstalling anything.

## F-Droid

- Check the [inclusion policy](https://f-droid.org/docs/Inclusion_Policy/), including every Flutter plugin, native dependency and bundled asset. Document the fork's changes and check the catalogue for an ID conflict.
- Add [listing metadata](https://f-droid.org/docs/Submitting_to_F-Droid_Quick_Start_Guide/) with descriptions, icon, phone screenshots and a changelog by version code. After approval for release, tag the exact source and propose an fdroiddata build recipe pinned to that commit and the Flutter SDK. Verify a clean source build with the locked dependencies.
- For upgrades across distribution channels, verify [reproducible builds](https://f-droid.org/docs/Reproducible_Builds/) against the developer-signed APK. Otherwise explain the signature difference and migration steps.

## Google Play

- Confirm the Play Console account and package registration. Build a signed Android App Bundle with `flutter build appbundle --release`. The current workflow produces APKs only. Configure [Play App Signing](https://developer.android.com/studio/publish/app-signing) with the existing distribution key for compatible updates. Keep the upload key separate. Check the version code against previously distributed split APKs.
- Inspect the final manifest. Flutter 3.47.5 targets API 36, meeting the [current phone requirement](https://support.google.com/googleplay/android-developer/answer/11926878?hl=en). Explain Nearby devices and the Android 11 and earlier location permission for BLE discovery.
- Prepare listing copy, icon, feature graphic, screenshots, support contact, audience, rating, ads declaration and reviewer instructions for compatible hardware. Publish a privacy policy and complete [Data safety](https://support.google.com/googleplay/android-developer/answer/10787469?hl=en), including a review of plugins, local keys and user-initiated sharing.
- Test installation, upgrade, Bluetooth permissions, setup and backup migration on real phones. For [affected personal accounts](https://support.google.com/googleplay/android-developer/answer/14151465?hl=en), keep at least 12 testers opted in continuously for 14 days before applying for production access.
