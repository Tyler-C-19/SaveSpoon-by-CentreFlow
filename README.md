<p align="center">
  <img src="docs/assets/banner.svg" alt="SaveSpoon by CentreFlow" width="100%">
</p>

<p align="center">
  The campus marketplace for surplus food. Vendors list what they made today but haven't sold.<br>
  Students order it for less and collect it at the stall.
</p>

<p align="center">
  <a href="https://www.savespoon.com"><b>🌐 savespoon.com</b></a> ·
  <a href="https://github.com/Tyler-C-19/SaveSpoon-by-CentreFlow/releases/latest"><b>⬇️ Download for Android</b></a> ·
  <a href="https://www.savespoon.com/faq/">FAQ</a> ·
  <a href="https://www.savespoon.com/terms/">Terms</a> ·
  <a href="https://www.savespoon.com/privacy/">Privacy</a>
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

SaveSpoon has three kinds of users: **students** (customers), **campus food vendors**, and **system administrators** who verify vendors, manage accounts and handle reports.

### 👩‍🎓 Customers
- **Sign up and log in** with email and password or Google, with email code verification and password reset
- **Home** with What's New, Running Out Soon, Your Favourites and Order Again
- **Search** by food or stall, with **filters and sorting** (category, halal, price, favourites)
- **Map view** of stalls with food left nearby
- **Stall pages** with photos, details and everything the stall has on sale
- **Food details** with photos, price, stock, pickup time, allergens and halal status
- **Cart and checkout**, paying **at pickup**, or by **card in the app** through Stripe in **test mode** (no real money is taken)
- **Pickup QR code** that the vendor scans to confirm collection, and **tell the vendor when you'll arrive**
- **Order history** and **cancellation**, with test card payments refunded
- **Push notifications** when an order is confirmed, collected or cancelled
- **Report** a listing, a listing photo or a stall
- **Profile**: details, profile picture, password, payment (default method and saved test cards) and account deletion

### 🧑‍🍳 Vendors
- **Vendor Home** with **sales insights**: sales, items sold, orders and best sellers
- **Business profile** with a pickup location pinned on Google Maps and up to 3 stall photos
- **Create, edit, delete and relist listings** with photos, stock, pickup times, allergens and halal status
- **AI allergen suggestions** from the item's name and description (Gemini), checked by the vendor
- **Manage orders**: confirm them or cancel with a reason, then **scan the customer's QR** (or type its code) and mark them collected
- **Payments**: every stall takes pay at pickup, and can also accept test-mode card payments
- **Verified badge** once the team has checked the vendor
- **Push notifications** for new orders and cancellations
- **Report a customer** from one of their orders

### 🛡️ Administrators (web dashboard)
- **Overview**: app-wide totals, figures per stall and an AI summary (Gemini)
- **Verify sellers**, which gives them the verified badge, with a reason and a history of every decision
- Planned next: **moderating** users and listings, and **handling reports**

### 🌐 Website
- [savespoon.com](https://www.savespoon.com): what SaveSpoon is, the team, an FAQ, the Terms of Use and Privacy Policy, and the Android download
- Plain HTML, CSS and JavaScript in [`site/`](site), with no cookies, analytics or trackers

> Features are delivered across four sprints. See the [roadmap](#-roadmap) for what's in each one.

## 🔄 How it works

<p align="center">
  <img src="docs/assets/how-it-works.svg" alt="How it works: a vendor lists surplus food, a customer finds it and orders, the order is paid at pickup or by test card, the vendor scans the QR at pickup, and the food is saved" width="100%">
</p>

An order moves through these states. A card order waits for payment first and is cancelled if it isn't paid within 15 minutes. Vendors can also mark a pending order collected in one step:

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
| ✨ AI | Gemini API for allergen suggestions (natural-language search and smart matching planned next) |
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
│       └── features/    # auth, home, listings, map, cart, orders, payments, vendor_orders, sales, reports, notifications, profile, seller_profile
├── backend/             # Node.js + Express REST API
│   ├── src/             # routes, controllers, models, middleware, services, validators
│   ├── seed/            # sample data scripts
│   ├── scripts/         # admin account and location refresh scripts
│   └── test/
├── dashboard/           # React admin dashboard
├── site/                # savespoon.com landing page
└── docs/                # README assets
```

## 🚀 Getting started

**Just want to use SaveSpoon?** [Download the Android app](https://github.com/Tyler-C-19/SaveSpoon-by-CentreFlow/releases/latest). SaveSpoon is a course project that ends this semester. Separately, the savespoon.com domain expires on **9 November 2027**; after that the app can no longer connect. The rest of this section is for running your own copy from the source code.

### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) and an Android emulator or device
- [Node.js](https://nodejs.org/) 20 or later
- A [MongoDB Atlas](https://www.mongodb.com/atlas) database of your own (the free tier is enough)
- Your own keys for the services you want to use: Google sign-in and Places, Gemini, Cloudinary, Firebase, email and Stripe (test mode keys only)

### 1. Backend

```bash
cd backend
```

```bash
npm install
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
| `npm run seed` | Fill your database with sample users, vendors, listings and orders |
| `npm run seed -- --demo` | Add items every sample stall sells daily, tomorrow pickups, a bundle, past orders and ratings (add `--dry-run` to only list them) |
| `npm run seed-history` | Add past orders for the admin dashboard (removable on their own) |
| `npm run seed-vendors` | Add demo stalls in every verification state for the dashboard |
| `npm run create-admin` | Create an admin account from the details in `.env` |
| `npm run refresh-locations` | Refresh saved Google Places coordinates (run at least every 30 days) |

> ⚠️ `npm run seed -- --reset` deletes everything in the database before adding the samples.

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

### 3. Admin dashboard

```bash
cd dashboard
```

```bash
npm install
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

## 🗺️ Roadmap

| Sprint | Dates | Status | Focus | Stories |
|---|---|---|---|---|
| 🌱 **Sprint 1** | 2–15 Nov | ✅ Done | Accounts and the core marketplace | Registration and login · Role-based access · Seller profile · Create listings · Browse food · Food details and ordering · Keyword search · User profile |
| 🌿 **Sprint 2** | 16–29 Nov | ✅ Done | Richer listings and orders | Edit and delete listings · Quantity and availability · Filter and sort · Image upload · Seller and pickup info · Order history · Cancel orders · Push notifications · Map discovery |
| 🌳 **Sprint 3** | 7–20 Dec | 🚧 In progress | Pickup, trust and payments | Vendor order management · Pickup QR · Verify pickup · Seller verification · Admin dashboard · Reports · Stripe and pay at pickup · Stall pages and photos · Vendor Home and sales insights · Website |
| 🍎 **Sprint 4** | 21 Dec–3 Jan | 📅 Planned | Moderation, AI and polish | User and listing moderation · Handle reports · Repeat listings and Add for tomorrow · Testing and bug fixing · UI refinement · Gemini natural-language search · Smart matching |

## 🤝 How we work

Agile, with four two-week sprints, each with planning, a review and a retrospective. Jira holds the backlog and sprints, GitHub the code and pull requests, and Figma the wireframes. Each story gets its own branch, every commit starts with its Jira key (for example `SVS-7: add listing creation screen`), and every pull request is reviewed by at least one other member.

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

## ™️ Third-party trademarks

Visa and Mastercard names and logos are trademarks of Visa Inc. and Mastercard International Incorporated. SaveSpoon shows them only to identify the card a customer paid with, using the brands' official artwork unaltered (Visa Brand Center: Visa Brand Mark, Blue; Mastercard Brand Center: Mastercard Symbol). Other card brands are shown as a plain card icon. This is a student project and is not endorsed by either brand. Card payments use Stripe in test mode.

---

<p align="center">
  <img src="docs/assets/logo-round.png" alt="SaveSpoon" width="48"><br>
  <sub>Made with 💚 by Group CentreFlow, a student project at UTM, not a registered business.<br>
  The <a href="https://www.savespoon.com">savespoon.com</a> domain expires on 9 November 2027.</sub>
</p>
