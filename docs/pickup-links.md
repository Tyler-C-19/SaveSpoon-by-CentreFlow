# Pickup QR links

Each open order gets a pickup QR. One code is shared by a checkout's orders at one stall.

## What the QR holds

`https://savespoon.com/p/<code>`, for example `https://savespoon.com/p/K7MQ4P`.

- The server stores only the 6-character `pickupCode` on the order (`backend/src/services/pickupCodeService.js`).
- The app builds the link from `pickupLinkBase` in `mobile/lib/features/orders/domain/pickup_link.dart`. Changing that line changes every QR shown from then on. Nothing stored has to change.
- `pickupCodeFromScan()` in the same file reads the code back from a scanned link (any host) or from a typed code.

## Rules for vendor scanning

- Read the code with `pickupCodeFromScan()`. **Never open the link.** In-app scanning must keep working even if savespoon.com is down or the domain lapses.
- Show scan errors inside the app ("This isn't a SaveSpoon pickup QR", "No open order with this code at your stall", and so on).

## Camera scans today

A normal phone camera opens the link in the browser. The site (on Vercel) serves `/p/<code>` as one page. That page explains it is a SaveSpoon pickup code and tells vendors to use Scan QR in the app. It shows no order details.

## Later: Android App Links (do this together with release signing)

With App Links, a camera scan offers to open SaveSpoon directly. The steps:

1. **Release signing first.** App Links are verified against the SHA-256 of the key that signs the app. With one release key there is one fingerprint. Debug keys differ on every PC.
   ```
   keytool -list -v -keystore <release.jks> -alias <alias>
   ```
   Copy the `SHA256:` line. While testing, also add each debug key you use:
   ```
   keytool -list -v -keystore %USERPROFILE%\.android\debug.keystore -alias androiddebugkey -storepass android -keypass android
   ```
2. **Site:** add `site/.well-known/assetlinks.json` (served as `application/json`, with no redirect):
   ```json
   [{
     "relation": ["delegate_permission/common.handle_all_urls"],
     "target": {
       "namespace": "android_app",
       "package_name": "com.centreflow.savespoon",
       "sha256_cert_fingerprints": ["AA:BB:...release...", "CC:DD:...debug..."]
     }
   }]
   ```
   Check that `https://savespoon.com/.well-known/assetlinks.json` opens without a redirect (watch `trailingSlash` in `vercel.json`).
3. **App:** add this to the main activity in `mobile/android/app/src/main/AndroidManifest.xml`:
   ```xml
   <intent-filter android:autoVerify="true">
       <action android:name="android.intent.action.VIEW" />
       <category android:name="android.intent.category.DEFAULT" />
       <category android:name="android.intent.category.BROWSABLE" />
       <data android:scheme="https" android:host="savespoon.com" android:pathPrefix="/p/" />
   </intent-filter>
   ```
   Then add a go_router route for `/p/:code`. A vendor gets the vendor order details page (the same lookup as Scan QR). A customer or a signed-out user gets a short in-app message instead.
4. **Test:**
   ```
   adb shell pm verify-app-links --re-verify com.centreflow.savespoon
   adb shell pm get-app-links com.centreflow.savespoon
   adb shell am start -a android.intent.action.VIEW -d "https://savespoon.com/p/K7MQ4P"
   ```
   `get-app-links` should show `savespoon.com: verified`.

## Domain lease

savespoon.com is leased for one year (from November 2026). Before the lease ends, either renew it or change `pickupLinkBase` so QRs hold the bare code. Otherwise camera scans could land on someone else's site.
