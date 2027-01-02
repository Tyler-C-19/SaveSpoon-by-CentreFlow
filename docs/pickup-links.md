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

## Camera scans

A normal phone camera sees a savespoon.com link. With SaveSpoon installed, Android opens it in the app (App Links):

- **The stall:** the order opens, found by its code as Scan QR does.
- **A customer:** a short message says the stall scans it.
- **Signed out:** the app asks to log in, then opens the order.

`PickupLinks` holds the code until a page can open it, and `PickupLinkOpener` opens it, so a link never replaces the page that is open. Without the app, the link opens in the browser: the site serves `/p/<code>` as one page, which says what the code is for and shows no order details.

## App Links setup

Android trusts the link only when all of these match:

- The intent filter in `mobile/android/app/src/main/AndroidManifest.xml` names `savespoon.com` and `/p/`.
- `https://savespoon.com/.well-known/assetlinks.json` (from `site/.well-known/`) opens **without a redirect**. savespoon.com must be the main domain, with www redirecting to it.
- That file lists the SHA-256 of the key that signs the app. Debug keys differ on every PC, and a release key needs its own line:
  ```
  keytool -list -v -keystore <key file> -alias <alias>
  ```

To check on a phone:

```
adb shell pm verify-app-links --re-verify com.centreflow.savespoon
adb shell pm get-app-links com.centreflow.savespoon
adb shell am start -a android.intent.action.VIEW -d "https://savespoon.com/p/K7MQ4P"
```

`get-app-links` should show `savespoon.com: verified`.

## When the domain expires

savespoon.com expires on 9 November 2027. From that day, an app that uses our server shows an end notice, so it makes no more QRs.

A copy with its own server carries on. Before that date, change its `pickupLinkBase` to your own site (with your own intent filter and `assetlinks.json`), or to an empty text so QRs hold the bare code. Otherwise camera scans could land on someone else's site.
