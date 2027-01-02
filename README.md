<p align="center">
  <img src="docs/assets/banner.svg" alt="SaveSpoon by CentreFlow" width="100%">
</p>

<p align="center">
  The campus marketplace for surplus food. Vendors list what they made today but haven't sold.<br>
  Students order it for less and collect it at the stall.
</p>

<p align="center">
  <a href="https://savespoon.com"><b>🌐 savespoon.com</b></a> ·
  <a href="https://github.com/Tyler-C-19/SaveSpoon-by-CentreFlow/releases/latest"><b>⬇️ Download for Android</b></a> ·
  <a href="https://savespoon.com/faq/">FAQ</a> ·
  <a href="https://savespoon.com/terms/">Terms</a> ·
  <a href="https://savespoon.com/privacy/">Privacy</a> ·
  <a href="docs/api.md">API docs</a>
</p>

<p align="center">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-02569B?style=for-the-badge&logo=flutter&logoColor=white">
  <img alt="Dart" src="https://img.shields.io/badge/Dart-0175C2?style=for-the-badge&logo=dart&logoColor=white">
  <img alt="Node.js" src="https://img.shields.io/badge/Node.js-339933?style=for-the-badge&logo=nodedotjs&logoColor=white">
  <img alt="Express" src="https://img.shields.io/badge/Express-000000?style=for-the-badge&logo=express&logoColor=white">
  <img alt="MongoDB" src="https://img.shields.io/badge/MongoDB-47A248?style=for-the-badge&logo=mongodb&logoColor=white">
  <img alt="React" src="https://img.shields.io/badge/React-20232A?style=for-the-badge&logo=react&logoColor=61DAFB">
</p>
<p align="center">
  <img alt="Google Maps" src="https://img.shields.io/badge/Google%20Maps-4285F4?style=flat-square&logo=googlemaps&logoColor=white">
  <img alt="Gemini" src="https://img.shields.io/badge/Gemini%20API-8E75B2?style=flat-square&logo=googlegemini&logoColor=white">
  <img alt="Firebase" src="https://img.shields.io/badge/Firebase%20FCM-FFCA28?style=flat-square&logo=firebase&logoColor=black">
  <img alt="Stripe" src="https://img.shields.io/badge/Stripe-635BFF?style=flat-square&logo=stripe&logoColor=white">
  <img alt="Cloudinary" src="https://img.shields.io/badge/Cloudinary-3448C5?style=flat-square&logo=cloudinary&logoColor=white">
  <img alt="Vercel" src="https://img.shields.io/badge/Vercel-000000?style=flat-square&logo=vercel&logoColor=white">
  <img alt="Platform" src="https://img.shields.io/badge/platform-Android-3DDC84?style=flat-square&logo=android&logoColor=white">
  <img alt="Jira" src="https://img.shields.io/badge/Jira-SVS-0052CC?style=flat-square&logo=jira&logoColor=white">
</p>

<p align="center">
  <a href="#-why-savespoon">Why</a> ·
  <a href="#-features">Features</a> ·
  <a href="#-how-it-works">How it works</a> ·
  <a href="#-tech-stack">Tech stack</a> ·
  <a href="#-getting-started">Getting started</a> ·
  <a href="#-tests">Tests</a> ·
  <a href="#-if-savespoon-is-no-longer-maintained">After the project</a> ·
  <a href="#-roadmap">Roadmap</a> ·
  <a href="#-how-we-work">How we work</a> ·
  <a href="#-the-team">Team</a>
</p>

---

## 🌱 Why SaveSpoon?

Food waste is a national problem: SWCorp estimates that around **24% of Malaysia's daily food waste is still edible** ([The Star](https://www.thestar.com.my/news/education/2024/02/04/when-good-food-goes-to-waste)). Campuses show the same pattern on a smaller scale. Cafeterias, stalls and kiosks cook in advance without knowing how many students will turn up, so unsold food is thrown away at closing time and vendors lose the cost of ingredients and labour. At the same time, students on tight budgets look for affordable meals with no reliable way to know where and when surplus food is available. Word of mouth and group chats can't keep up with what's left, how much, and until when.

**SaveSpoon connects the two.** Surplus doesn't mean second best: it's the same food vendors made today, just not sold yet. Vendors post it at a lower price before closing time. Students find what's nearby, order and pay in the app or at the stall, and collect it with a QR code.

**Goal:** reduce food waste by making surplus food easier to discover, purchase and collect.

<details>
<summary><b>Objectives</b> (from the project proposal)</summary>

1. **Easier surplus food management:** vendors publish and manage listings with descriptions, quantities, discounted prices, pickup periods and allergen information.
2. **Better food access and discovery:** students browse and search surplus food from nearby campus vendors through location-based listings.
3. **Smoother ordering and collection:** order management and QR-code pickup verification help vendors and students track collection accurately.
4. **Clearer communication and management:** notifications for order updates, and an administration dashboard for managing the platform.
5. **A validated system:** tested with users and shown in a demonstration video.

</details>

| 🍱 For students | 🏪 For vendors | 🌍 For the campus |
|---|---|---|
| Cheaper meals close to class | Earn something from food that would be thrown out | Less food waste |
| See what's available right now, on a list or a map | List surplus in under a minute | Fewer students going hungry |
| Order ahead, skip the queue | Confirm orders and scan pickups in one place | A visible sustainability effort |

### 🎯 UN Sustainable Development Goals

| Goal | How SaveSpoon helps |
|---|---|
| **SDG 2: Zero Hunger** | Easier access to affordable food for students |
| **SDG 12: Responsible Consumption and Production** | Surplus meals get another chance to be sold, so less edible food is wasted |
| **SDG 17: Partnerships for the Goals** | Food vendors, students and the university community working together |

## ✨ Features

SaveSpoon has three kinds of users: **students** (customers), **campus food vendors**, and **system administrators** who verify vendors, manage accounts and listings, and review reports.

### 👩‍🎓 Customers
- **Home** with For You, What's New, Running Out Soon, Your Favourites and Order Again
- **Filters and Sorting:** category, halal, price, allergens to avoid and favourites
- **Map\*** of stalls with food left nearby
- **Stall Pages** with photos, details, best sellers, ratings and everything on sale
- **Food Details** with photos, price, stock, pickup time, allergens and halal status
- **One Cart, Several Stalls:** up to 10 items, with one **pickup QR** for each stall
- **Two Ways to Pay:** at pickup, or by card\* through Stripe in **test mode** (no real money is taken)
- **Easier Pickup:** tell the stall when you'll arrive, and get reminders before pickup opens and before it ends
- **Order History** and **cancellation**, with test card payments refunded
- **Ratings:** 1 to 5 stars for a stall, within 3 days of collecting
- **Reporting** for a listing, a listing photo or a stall
- **Profile:** details, profile picture, food preferences, password, payment and account deletion

### 🧑‍🍳 Vendors
- **Vendor Home** with today's sales, best sellers and quick actions
- **Flexible Listings:** sell today, take pre-orders for tomorrow, or repeat on chosen days
- **Easy Relisting:** put a past item back on sale, with a hint of how many it usually sells
- **Orders in One Place:** confirm one order or all that are waiting, and cancel one or all of today's with a reason
- **Scan to Hand Over:** scan the customer's QR, or type its code, to mark an order collected
- **Sales Insights:** sales, items sold, orders, best sellers and how much of the stock sold
- **Reporting** for a customer, from one of their orders
- **Business Profile:** pickup location pinned on Google Maps\*, up to 3 stall photos and a **Verified Badge** once the team has checked the stall's details

### 🛡️ Administrators (web dashboard)
- **Overview:** app-wide totals and the 5 busiest stalls
- **Verification:** verify stalls, with a reason and a history of every decision
- **Moderation:** review reports, send warnings, remove listings and suspend accounts
- **Exports:** save accounts, reports and the overview as files (CSV or PDF)

### 🤖 SaveSpoon AI\*
Powered by Google Gemini.
- **Smart Search:** type what you want in your own words, such as "halal rice under RM5 near FC". It understands Malay and English food words
- **For You:** Gemini identifies your tastes from the names of food you've ordered or favourited. Our own scoring formula then ranks the food using those tastes, your past orders and favourites, the discount, time left, stock, distance and stall ratings. Food that doesn't fit your food preferences is left out
- **Allergen Suggestions:** suggests allergens from an item's name and description, checked by the vendor before posting
- **Admin Summaries:** sums up app activity and reports; an administrator makes every decision

### 📱 Across the app
- **Sign-In** by email with a verification code\*, or with Google\*
- **Live Updates** for orders, with push notifications\*
- **Quick Tour** the first time you sign in on a phone

### 🌐 Website
- [savespoon.com](https://savespoon.com): what SaveSpoon is, the team, an FAQ, the Terms of Use and Privacy Policy, and the Android download
- Plain HTML, CSS and JavaScript in [`site/`](site), with no cookies, analytics or trackers

<sub>\* Relies on an outside service, so it may change or stop working once SaveSpoon is [no longer maintained](#-if-savespoon-is-no-longer-maintained).</sub>

## 🔄 How it works

<p align="center">
  <img src="docs/assets/how-it-works.svg" alt="How it works: a vendor lists surplus food, a customer finds it and orders, the order is paid at pickup or by test card, the vendor scans the QR at pickup, and the food is saved" width="100%">
</p>

An order moves through these states. A card order waits for payment first and is cancelled if it isn't paid within 15 minutes, or before pickup ends if that is sooner. Vendors can also mark a pending order collected in one step:

<p align="center">
  <img src="docs/assets/order-states.svg" alt="Order states: order placed, awaiting payment for card orders, pending, confirmed, collected; pay at pickup skips payment; vendors can mark a pending order collected in one step; unpaid or cancelled orders end in cancelled" width="100%">
</p>

## 🏗️ Architecture

<p align="center">
  <img src="docs/assets/architecture.svg" alt="Architecture: the Flutter app and the React dashboard call the Node.js and Express REST API, which uses MongoDB Atlas and calls Google Places, Gemini, Cloudinary, email, Firebase Messaging and Stripe; the website is static" width="100%">
</p>

## 🧰 Tech stack

| Layer | Technology |
|---|---|
| 📱 Mobile app | Flutter / Dart, Provider, go_router, Material 3 green theme |
| ⚙️ Backend | Node.js, Express, Mongoose, JWT |
| 🍃 Database | MongoDB Atlas with GeoJSON pickup locations |
| 🖥️ Admin dashboard | React + Vite |
| 🌐 Website | Plain HTML, CSS and JavaScript on Vercel |
| 🗺️ Maps | Google Maps (`google_maps_flutter`) and Google Places address search |
| ✨ AI | Gemini API for smart search, For You, allergen suggestions and admin summaries |
| 🖼️ Images | Cloudinary |
| 🔔 Notifications | Firebase Cloud Messaging |
| 💳 Payments | Stripe (test mode) and pay at pickup |
| 📷 Pickup QR | `qr` to draw codes, `mobile_scanner` to scan them |
| 📋 Project tools | Jira (key `SVS`), GitHub, Figma |

## 📂 Project structure

```
SaveSpoon-by-CentreFlow/
├── mobile/              # Flutter app (Android)
│   └── lib/
│       ├── core/        # theme, routing, constants, shared widgets, API client
│       └── features/    # auth, onboarding, home, listings, map, cart, orders, payments, vendor_orders, sales, reports, notifications, profile, seller_profile
├── backend/             # Node.js + Express REST API
│   ├── src/             # routes, controllers, models, middleware, services, validators
│   ├── seed/            # sample data scripts
│   ├── scripts/         # admin account and location refresh scripts
│   └── test/
├── dashboard/           # React admin dashboard
├── site/                # savespoon.com landing page
└── docs/                # API guide, pickup link notes and README pictures
```

## 🚀 Getting started

**Just want to use SaveSpoon?** [Download the Android app](https://github.com/Tyler-C-19/SaveSpoon-by-CentreFlow/releases/latest). It stops working when the savespoon.com domain expires on **9 November 2027**, so [uninstall it by then](#-if-savespoon-is-no-longer-maintained). The rest of this section is for running your own copy from the source code.

### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) and an Android emulator or device
- [Node.js](https://nodejs.org/) 24 (24.12 or later)
- A [MongoDB Atlas](https://www.mongodb.com/atlas) database of your own (the free tier is enough)
- Your own keys for the services you want to use: Google sign-in and Places, Gemini, Cloudinary, Firebase, email and Stripe (test mode keys only)

### 1. Backend

```bash
cd backend
```

```bash
npm ci
```

Copy `backend/.env.example` to `backend/.env` and fill in your own values; the file says what each one is for. Never commit `.env`.

```bash
npm run dev
```

The API runs on `http://localhost:5000` by default.

| Script | What it does |
|---|---|
| `npm run dev` | Start the API with auto-reload |
| `npm test` | Run the backend tests |
| `npm run seed` | Fill an empty database with sample users, vendors, listings and orders |
| `npm run seed-history` | Add past orders for the admin dashboard (removable on their own) |
| `npm run seed-vendors` | Add demo stalls in every verification state for the dashboard |
| `npm run create-admin` | Create an admin account from `ADMIN_EMAIL` and `ADMIN_PASSWORD` in `.env` |
| `npm run refresh-locations` | Refresh saved Google Places coordinates (run at least every 30 days) |

Some scripts take options, written after `--`, such as `npm run seed -- --demo`. The others take none.

<details>
<summary><b>All script options</b></summary>

| Script | Option | What it does |
|---|---|---|
| `seed` | `--demo` | Add items every sample stall sells daily, tomorrow pickups, a bundle, past orders and ratings |
| `seed` | `--ratings` | Add sample ratings to collected orders |
| `seed` | `--dry-run` | With `--demo` or `--ratings`: only list what would be added |
| `seed` | `--listings` | If there are no listings yet: add the samples, with orders, sales history and a cart |
| `seed` | `--search-samples` | Add or refresh the listings used to try out search |
| `seed` | `--sales-records` | Add about a month of sales history |
| `seed` | `--images` | Add sample photos (needs Cloudinary keys) |
| `seed` | `--favourites` | Add sample favourites |
| `seed` | `--notifications` | Add sample notifications |
| `seed` | `--reports` | Add sample reports for the admin dashboard |
| `seed` | `--remove-reports` | Delete every report sent by the sample accounts |
| `seed` | `--restore-accounts` | Bring back sample accounts and stalls that were deleted |
| `seed` | `--reset --confirm-wipe-shared-data` | Wipe the database and start again (see the warning below) |
| `seed-history` | `--remove` | Remove the past orders it added |
| `seed-vendors` | `--reset` | Put the demo stalls back to the start |
| `seed-vendors` | `--remove` | Remove the demo stalls |

</details>

> ⚠️ `npm run seed -- --reset --confirm-wipe-shared-data` deletes every customer and vendor account, stall, listing, order, report and other user data in the database set in `MONGODB_URI`, even a cloud one, before adding the samples. Admin accounts, admin history and AI summaries stay. Without the second flag, nothing changes.

**Email without a domain:** leave `RESEND_API_KEY` empty, then set `EMAIL_USER` to a Gmail address and `EMAIL_APP_PASSWORD` to its app password. Some hosts' free plans block email ports; it works from your own computer.

**Try it without email:** `npm run seed` adds sample accounts that are already verified, and prints their password. Use it only on your own database.

### 2. Mobile app

```bash
cd mobile
```

```bash
flutter pub get
```

Add your Google Maps key to `mobile/android/local.properties`:

```properties
MAPS_API_KEY=your-key-here
```

Download the Android config file from your own Firebase project and put it at `mobile/android/app/google-services.json` (see `google-services.json.example` beside it). Never commit it.

```bash
flutter run
```

On the Android emulator the app reaches the backend at `http://10.0.2.2:5000`. To point it somewhere else:

```bash
flutter run --dart-define=API_BASE_URL=http://your-server:5000
```

Card payments also need your Stripe test publishable key (the same `pk_test_` value as in `backend/.env`):

```bash
flutter run --dart-define=STRIPE_PUBLISHABLE_KEY=pk_test_your-key
```

**Google sign-in:** in your own Google Cloud project, create a **Web** client and an **Android** client (package `com.centreflow.savespoon` and your key's SHA-1). Put the Web client ID in `GOOGLE_CLIENT_ID` in `backend/.env`, and give the app the same ID:

```bash
flutter run --dart-define=GOOGLE_SERVER_CLIENT_ID=your-web-client-id
```

If your Maps key is limited to Android apps, add the same package and SHA-1 to it.

**Release builds need your own HTTPS server.** A release build can't use an `http://` address. If you don't pass one, it uses api.savespoon.com, which will no longer be maintained after the course ends and won't be ours after 9 November 2027. Always pass your own:

```bash
flutter build apk --release --dart-define=API_BASE_URL=https://your-server
```

**Pickup QRs hold a savespoon.com link.** In your own copy, change `pickupLinkBase` in `mobile/lib/features/orders/domain/pickup_link.dart` to your own site, or to an empty text so QRs hold only the code. [Pickup QR links](docs/pickup-links.md) explains how they work.

To sign it with your own key, copy `mobile/android/key.properties.example` to `mobile/android/key.properties` and fill it in. Without that file, the debug key signs the app. Never commit `key.properties` or your key file.

### 3. Admin dashboard

```bash
cd dashboard
```

```bash
npm ci
```

Copy `dashboard/.env.example` to `dashboard/.env` and set `VITE_API_URL` to your API's address.

```bash
npm run dev
```

### 4. Website

The site needs no build step. Serve the `site/` folder and open the address it prints:

```bash
npx serve site
```

## 🧪 Tests

Our code includes comprehensive automated tests for the server, app and dashboard. They help safeguard orders, payments and accounts by catching a change that breaks something that used to work.

| Part | Run it in | Command | What it checks |
|---|---|---|---|
| Server | `backend` | `npm test` | The rules: who may do what, stock, totals, order and payment steps, pickup codes, ratings, reports, sign-in |
| App | `mobile` | `flutter test` | What people see and tap: pages, buttons, messages, forms, and layouts on small screens and with large text |
| Dashboard | `dashboard` | `npm test` | Moderation choices, report wording, filters and exports |

`flutter analyze` (in `mobile`) and `npm run lint` (in `dashboard`) also look for mistakes without running the app.

The tests use made-up data and stand-ins for the database and outside services. They need no keys and don't change real data.

**Reading the results**

| Result | What it means |
|---|---|
| All passed | Everything the tests cover still works as written. It doesn't prove there are no bugs. |
| One or a few failed | Read the test's name first: it says what should have happened. Either the change broke something, or the behaviour changed on purpose and the test needs updating. |
| Nearly all failed | Usually setup, not the code: run `npm ci` or `flutter pub get` and check the Node.js and Flutter versions. |
| Failed once, then passed | The test may depend on timing or a busy computer. Find out why instead of ignoring it. |

Tests can't check the real Google, Stripe, Gemini, email or push services, the camera, or how the app feels on a phone. Check those by hand.

**Known limits:** we've made every effort to keep SaveSpoon free of bugs, but we can't guarantee it. We tested mainly on a Pixel 10 Pro XL emulator, and also on a Samsung Galaxy A15 5G. The app is built to adapt to different screen sizes, but you may still see small layout issues on some phones.

## 📦 If SaveSpoon is no longer maintained

SaveSpoon is a course project. The team stops maintaining it when the course ends, and the savespoon.com domain expires on **9 November 2027**.

> ⚠️ **Installed SaveSpoon before 9 November 2027?** Uninstall it by that date. From that day the app shows an end notice and stops connecting, because someone else could own savespoon.com. It goes by your phone's date, so don't rely on it: don't open the app or sign in after that date. If you used the same password anywhere else, change it there.

| After the domain expires | What happens |
|---|---|
| Released Android app | Shows an end notice and stops connecting. Don't install it, and uninstall it if you have it. |
| savespoon.com and its links | No longer ours. Don't trust anything shown there. |
| Emails from savespoon.com | Not from us. |
| This source code | Still here. You can run your own copy. |

To run your own copy, follow [Getting started](#-getting-started). It needs your own accounts for these services, and their rules or free plans may change:

| Service | Without it |
|---|---|
| MongoDB | The server doesn't start |
| Gmail or Resend | No email codes, so no email sign-up or password reset. The server also needs these settings filled in to start. |
| Google sign-in | Email and password still work, but `GOOGLE_CLIENT_ID` can't be empty or the server doesn't start |
| Google Maps and Places | No maps or address search |
| Gemini | Search falls back to simpler rules; no AI suggestions or summaries |
| Cloudinary | No photo uploads |
| Firebase | No push notifications |
| Stripe (test mode) | Pay at pickup only |

Package versions are fixed in the lock files, so install with `npm ci`.

## 🗺️ Roadmap

| Sprint | Dates | Status | Focus | Stories |
|---|---|---|---|---|
| 🌱 **Sprint 1** | 2–15 Nov | ✅ Done | Accounts and the core marketplace | Registration and login · Role-based access · Seller profile · Create listings · Browse food · Food details and ordering · Keyword search · User profile |
| 🌿 **Sprint 2** | 16–29 Nov | ✅ Done | Richer listings and orders | Edit and delete listings · Quantity and availability · Filter and sort · Image upload · Seller and pickup info · Order history · Cancel orders · Push notifications · Map discovery |
| 🌳 **Sprint 3** | 7–20 Dec | ✅ Done | Pickup, trust and payments | Vendor order management · Pickup QR · Verify pickup · Seller verification · Admin dashboard · Reports · Stripe and pay at pickup · Stall pages and photos · Vendor Home and sales insights · Website |
| 🍎 **Sprint 4** | 21 Dec–3 Jan | ✅ Done, **v1.0.0** | Moderation, AI and polish | User and listing moderation · Handle reports · Repeat listings and Add for tomorrow · Vendor ratings · One pickup QR per stall order · Gemini natural-language search · Smart matching · Admin exports · App-wide UI and onboarding · Testing and bug fixing · Final website and API docs |

## 🤝 How we work

Agile, with four two-week sprints, each with planning, a review and a retrospective. Jira holds the backlog and sprints, GitHub the code and pull requests, and Figma the wireframes. Each story gets its own branch, every commit starts with its Jira key (for example `SVS-24: add suspended accounts`), and every pull request is reviewed by at least one other member.

## 👥 The team

<p align="center"><b>Group CentreFlow</b> · SECR3104 Application Development · UTM</p>

| Member | Role | Lead area |
|---|---|---|
| **Tyler Chok Ke Qing** | Project Manager / Business Lead | Team, scope, sprint planning and stakeholder communication |
| **Goh Kok Wei** | Main Application Developer | User interface, vendor listings, orders and the collection workflow |
| **Tan Li Jia** | AI / Data Lead | Data collection plan, natural-language search, smart matching and impact metrics |
| **Chua Kai Loon** | React Dashboard / Database / Backend Lead | Admin dashboard, data storage, authentication, permissions, listing status and notifications |
| **Tang Wei Yang** | Research / UX / Safety Lead / Assistant Application Developer | Vendor and user feedback, usability testing, food-safety and privacy requirements, app screens |

<sub>Roles show each member's lead area; members also take Jira stories outside their roles.</sub>

## 📄 Third-party software

The app, server and dashboard use open-source packages, listed in their `pubspec.yaml` and `package.json` files. These are used in the dashboard's PDF reports:

| Software | Licence |
|---|---|
| [jsPDF](https://github.com/parallax/jsPDF) and [jspdf-autotable](https://github.com/simonbengtsson/jsPDF-AutoTable) | MIT |
| Noto Sans SC, a trimmed copy for Chinese names | [SIL Open Font License 1.1](dashboard/public/fonts/noto-sans-sc-OFL.txt) |

## ™️ Third-party trademarks

Visa and Mastercard names and logos are trademarks of Visa Inc. and Mastercard International Incorporated. SaveSpoon shows them only to identify the card a customer paid with, using the brands' official artwork unaltered (Visa Brand Center: Visa Brand Mark, Blue; Mastercard Brand Center: Mastercard Symbol). Other card brands are shown as a plain card icon. This is a student project and is not endorsed by either brand. Card payments use Stripe in test mode.

---

<p align="center">
  <img src="docs/assets/logo-round.png" alt="SaveSpoon" width="48"><br>
  <sub>Made with 💚 by Group CentreFlow, a student project at UTM, not a registered business.<br>
  The <a href="https://savespoon.com">savespoon.com</a> domain expires on 9 November 2027.</sub>
</p>
