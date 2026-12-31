# SaveSpoon API

The REST API used by the SaveSpoon app and the admin dashboard. It has 135 routes, and all of them take and return JSON unless noted.

[openapi.json](openapi.json) has the full details of every route: each field, limit, result and error. Import it into Postman or [Swagger Editor](https://editor.swagger.io) to browse it and try requests.

| Server | Address |
|---|---|
| Your own copy | `http://localhost:5000` |
| Hosted, until 9 November 2027 | `https://api.savespoon.com` |

Try things out on your own copy. The hosted server has real accounts and orders. The [README](../README.md) shows how to set up your own.

## Logging in

1. Send the email and password:

   ```bash
   curl -X POST http://localhost:5000/api/auth/login \
     -H "Content-Type: application/json" \
     -d '{"email": "you@example.com", "password": "your-password"}'
   ```

2. Keep the `token` from the answer:

   ```json
   { "token": "eyJhbGciOi...", "user": { "name": "Aina", "role": "customer" } }
   ```

3. Send it with every other request:

   ```bash
   curl http://localhost:5000/api/listings -H "Authorization: Bearer eyJhbGciOi..."
   ```

| Account | Log in with | Token lasts |
|---|---|---|
| Customer or vendor | `POST /api/auth/login` or `POST /api/auth/google` | 7 days |
| Admin | `POST /api/admin/login` | 8 hours |

Changing or resetting the password ends every older token. Suspending an account ends its access at once.

## Good to know

- **Roles:** every route is for a customer, a vendor, an admin or everyone. The wrong role gets `403`.
- **IDs:** 24 characters, such as `665f1c2ab8e4d90012a3b4c5`.
- **Money:** numbers in RM, such as `4.5`.
- **Times:** ISO 8601 with the time zone, such as `2026-12-28T11:30:00.000Z`. Days follow Malaysia time.
- **Map points:** `[longitude, latitude]`, in that order.
- **Pages:** send `page=2` for the next page. `hasMore` says if there is another.
- **Photos:** sent as `multipart/form-data` in a field named `photo`. JPEG, PNG or WebP, up to 5 MB.
- **Web pages:** browsers can only call the API from the addresses in `CORS_ORIGINS`.

## Errors

Every error has a message that can be shown to people. Some also have a `code` for the app to act on:

```json
{ "error": "Sorry, Nasi Lemak has just sold out.", "code": "SOLD_OUT" }
```

A few errors add one more field, such as `available` when there isn't enough stock.

| Status | Meaning |
|---|---|
| `400` | Something sent is missing or not valid |
| `401` | Not logged in, the token has expired, or the account is suspended (`ACCOUNT_SUSPENDED`) |
| `403` | Logged in, but not allowed, or logging in to a suspended account (`ACCOUNT_SUSPENDED`) |
| `404` | Not found, or it belongs to someone else |
| `409` | It clashes with how things are now, such as food that just sold out |
| `429` | Too many tries. The message says when to try again |
| `500` | Something went wrong on the server |
| `502`, `503` | An outside service, such as Stripe or Gemini, is not set up or did not answer |

## Limits

| What | Limit |
|---|---|
| Log-in tries | 10 an hour for one email from one network, and 200 an hour from one network |
| Sign-ups and emailed codes | 30 an hour from one network |
| Trying an emailed code | 20 an hour for one email from one network, and 200 an hour from one network |
| Admin log-in | 10 an hour from one network. 5 wrong tries lock the email for 15 minutes |
| Wrong passwords in My Profile | 3, then a 15-minute wait |
| Cancelled orders | 5 in 24 hours |
| Reports | 3 in 24 hours |
| Smart search with AI | 30 an hour. After that it uses word rules |
| Allergen suggestions | 10 an hour |
| AI summaries for administrators | 10 an hour for the overview, 30 an hour for reports |
| Photo changes | 10 a day for a profile picture, 20 for listings and 20 for a stall |

Log-in, sign-up and admin log-in limits by network don't count requests from the server's own computer.

## Ordering

1. Find a listing with `GET /api/listings`.
2. Order it. Make a new `requestId` for each order:

   ```bash
   curl -X POST http://localhost:5000/api/orders \
     -H "Authorization: Bearer eyJhbGciOi..." \
     -H "Content-Type: application/json" \
     -d '{"listingId": "665f1c2ab8e4d90012a3b4c5", "quantity": 1, "requestId": "a3f1c9d2-order-1"}'
   ```

3. The customer shows the order's `pickupCode` at the stall, and the vendor marks it collected with `POST /api/orders/vendor/{id}/collect`.

If the connection drops, send the same request again with the same `requestId`. It returns the first order and doesn't make a second one.

To order several items at once, add them with `POST /api/cart/items` and send `POST /api/cart/checkout`.

### Paying by card

1. Order with `"paymentMethod": "card"`. The total must be at least RM 2, and every stall must take card.
2. Open Stripe's payment sheet with the `payment` in the answer. The food is held for 15 minutes, or until the first pickup in the checkout ends if that is sooner.
3. Ask `GET /api/payments/{intentId}` for the result: `paid`, `awaiting_payment` or `payment_failed`. An order that can no longer go ahead, for example because its listing was removed, is cancelled and refunded.
4. If the customer closes the sheet, send `POST /api/payments/{intentId}/cancel`.

Stripe also tells the server about payments and refunds through `POST /api/payments/webhook`.

## Routes

A `?` marks something that can be left out.

- [Health](#health) (1)
- [Log in and sign up](#log-in-and-sign-up) (9)
- [Profile](#profile) (14)
- [Stall](#stall) (11)
- [Address search](#address-search) (2)
- [Browse and search](#browse-and-search) (10)
- [Favourites](#favourites) (3)
- [Vendor listings](#vendor-listings) (15)
- [Cart](#cart) (7)
- [Orders](#orders) (8)
- [Vendor orders](#vendor-orders) (9)
- [Payments](#payments) (6)
- [Notifications](#notifications) (10)
- [Reports](#reports) (2)
- [Admin log-in and overview](#admin-log-in-and-overview) (6)
- [Admin vendors](#admin-vendors) (6)
- [Admin users and listings](#admin-users-and-listings) (9)
- [Admin reports](#admin-reports) (7)

### Health

Shows that the server is running.

| Route | Who | What it does | Send |
|---|---|---|---|
| `GET /api/health` | Public | Check that the server is running | – |

### Log in and sign up

Codes sent by email have 6 digits, last 5 minutes and allow 5 tries. A new code can be sent once a minute.

| Route | Who | What it does | Send |
|---|---|---|---|
| `POST /api/auth/register` | Public | Create an account and email a code | `role`, `name`, `email`, `phone`, `password`, `acceptedTerms` |
| `POST /api/auth/verify-email` | Public | Confirm the email code and log in | `email`, `code` |
| `POST /api/auth/resend-verification` | Public | Send a new email code | `email` |
| `POST /api/auth/login` | Public | Log in with email and password | `email`, `password` |
| `POST /api/auth/forgot-password` | Public | Send a password reset code | `email` |
| `POST /api/auth/reset-password` | Public | Set a new password with a reset code | `email`, `code`, `newPassword` |
| `POST /api/auth/google` | Public | Log in with Google | `idToken` |
| `POST /api/auth/google/complete` | Public | Finish signing up with Google | `idToken`, `role`, `phone`, `acceptedTerms` |
| `GET /api/auth/me` | Any account | Get the logged-in account | – |

### Profile

The account of the customer or vendor who is logged in.

| Route | Who | What it does | Send |
|---|---|---|---|
| `GET /api/users/me` | Customer or vendor | Get my profile | – |
| `PATCH /api/users/me` | Customer or vendor | Change my name or phone number | `name`?, `phone`? |
| `DELETE /api/users/me` | Customer or vendor | Delete my account | `password`?, `confirm`? |
| `GET /api/users/me/summary` | Customer or vendor | Count what would stop me deleting my account | – |
| `POST /api/users/me/password` | Customer or vendor | Change my password | `currentPassword`, `newPassword` |
| `POST /api/users/me/email` | Customer or vendor | Ask to change my email | `newEmail`, `currentPassword` |
| `POST /api/users/me/email/resend` | Customer or vendor | Send the email change code again | – |
| `POST /api/users/me/email/verify` | Customer or vendor | Confirm the new email with its code | `code` |
| `DELETE /api/users/me/email` | Customer or vendor | Cancel an email change | – |
| `PUT /api/users/me/photo` | Customer or vendor | Upload my profile picture | Form: `photo`, crop? |
| `PATCH /api/users/me/photo` | Customer or vendor | Reframe my profile picture | `crop` |
| `DELETE /api/users/me/photo` | Customer or vendor | Remove my profile picture | – |
| `GET /api/users/me/food-preferences` | Customer | Get my food preferences | – |
| `PUT /api/users/me/food-preferences` | Customer | Set my food preferences | `halalOnly`, `avoid` |

### Stall

The vendor's own stall and its photos.

| Route | Who | What it does | Send |
|---|---|---|---|
| `GET /api/vendors/me` | Vendor | Get my stall | – |
| `POST /api/vendors/me` | Vendor | Set up my stall | `stallName`, `phone`, `address`, `description`?, `location`, `placeId`?, `acceptsCard`? |
| `PATCH /api/vendors/me` | Vendor | Change my stall description | `description`? |
| `PUT /api/vendors/me` | Vendor | Replace my stall details | `stallName`, `phone`, `address`, `description`?, `location`, `placeId`?, `acceptsCard`? |
| `GET /api/vendors/me/photos` | Vendor | Get my stall photos | – |
| `POST /api/vendors/me/photos` | Vendor | Add a stall photo | Form: `photo`, crop? |
| `PUT /api/vendors/me/photos/order` | Vendor | Reorder my stall photos | `ids` |
| `PUT /api/vendors/me/photos/{photoId}` | Vendor | Replace a stall photo | Form: `photo`, crop? |
| `PATCH /api/vendors/me/photos/{photoId}` | Vendor | Reframe a stall photo | `crop` |
| `DELETE /api/vendors/me/photos/{photoId}` | Vendor | Remove a stall photo | – |
| `POST /api/vendors/me/reverify` | Vendor | Ask for my rejected stall to be checked again | – |

### Address search

Finds a stall's address with Google Places.

| Route | Who | What it does | Send |
|---|---|---|---|
| `GET /api/places/suggestions` | Vendor | Suggest addresses | Query: `q`, `sessionToken` |
| `GET /api/places/{placeId}/location` | Vendor | Get the map point of a suggested address | Query: `sessionToken` |

### Browse and search

What customers see. Only food that is on sale is listed: in stock, turned on, and with pickup still ahead or open.

| Route | Who | What it does | Send |
|---|---|---|---|
| `GET /api/listings` | Customer | List food on sale, newest first | Query: `page`? |
| `GET /api/listings/running-out` | Customer | List up to 6 items with 5 or fewer left | – |
| `GET /api/listings/recommendations` | Customer | Get For You and the items that saved the most meals today | Query: `lat`?, `lng`? |
| `GET /api/listings/favourites` | Customer | List up to 6 Favourites on sale | – |
| `GET /api/listings/search` | Customer | Search food by keyword, filters and sort | Query: `q`?, `category`?, `halal`?, `maxPrice`?, `avoid`?, `favourites`?, `openNow`?, `card`?, `within`?, `lat`?, `lng`?, `sort`?, `page`? |
| `GET /api/listings/smart-search` | Customer | Search food with a sentence | Query: `q`, `lat`?, `lng`?, `results`? |
| `GET /api/listings/map` | Customer | List stalls with food on sale, for the map | Query: `q`?, `category`?, `halal`?, `maxPrice`?, `avoid`?, `favourites`?, `openNow`?, `card`?, `within`?, `lat`?, `lng`? |
| `GET /api/listings/{id}` | Customer | Get one listing | – |
| `GET /api/listings/{id}/vendor` | Customer | Get a listing's stall and up to 4 other items | Query: `all`? |
| `GET /api/listings/{id}/stall` | Customer | Get the stall page | – |

### Favourites

A customer can save up to 200 listings.

| Route | Who | What it does | Send |
|---|---|---|---|
| `GET /api/favourites/ids` | Customer | List the IDs of my Favourites | – |
| `PUT /api/favourites/{listingId}` | Customer | Add a Favourite | – |
| `DELETE /api/favourites/{listingId}` | Customer | Remove a Favourite | – |

### Vendor listings

The vendor's own listings. Most changes only work until pickup ends.

| Route | Who | What it does | Send |
|---|---|---|---|
| `POST /api/listings` | Vendor | Add a listing | `title`, `description`?, `category`, `isHalal`, `originalPrice`, `discountedPrice`, `quantityAvailable`, `pickupStart`, `pickupEnd`, `allergens`?, `otherAllergens`?, `repeat`? |
| `GET /api/listings/mine` | Vendor | List my listings | – |
| `GET /api/listings/mine/sales` | Vendor | Get my sales figures | Query: `period`? |
| `GET /api/listings/mine/{id}` | Vendor | Get one of my listings | – |
| `GET /api/listings/mine/{id}/sales` | Vendor | Get how an item usually sells | – |
| `PATCH /api/listings/{id}` | Vendor | Edit a listing | Same as adding one, with `expectedQuantity` |
| `DELETE /api/listings/{id}` | Vendor | Delete a listing | – |
| `PATCH /api/listings/{id}/stock` | Vendor | Change the stock | `quantity`, `expectedQuantity` |
| `PATCH /api/listings/{id}/availability` | Vendor | Turn a listing on or off | `paused` |
| `POST /api/listings/{id}/relist` | Vendor | Relist a finished listing | `quantityAvailable`, `pickupStart`, `pickupEnd`, `paused`? |
| `PUT /api/listings/{id}/repeat` | Vendor | Repeat a listing on chosen weekdays | `days`, `quantity`? |
| `PUT /api/listings/{id}/photo` | Vendor | Upload a listing photo | Form: `photo`, crop? |
| `PATCH /api/listings/{id}/photo` | Vendor | Reframe a listing photo | `crop` |
| `DELETE /api/listings/{id}/photo` | Vendor | Remove a listing photo | – |
| `POST /api/listings/allergen-suggestions` | Vendor | Suggest allergens with AI | `title`, `description`? |

### Cart

A cart holds up to 10 items. Prices and stock are checked again each time it is opened.

| Route | Who | What it does | Send |
|---|---|---|---|
| `GET /api/cart` | Customer | Get my cart | – |
| `DELETE /api/cart` | Customer | Empty my cart | – |
| `POST /api/cart/items` | Customer | Add an item | `listingId`, `quantity` |
| `PATCH /api/cart/items/{listingId}` | Customer | Change an item's quantity | `quantity` |
| `DELETE /api/cart/items/{listingId}` | Customer | Remove an item | – |
| `DELETE /api/cart/unavailable` | Customer | Remove items that can't be ordered | – |
| `POST /api/cart/checkout` | Customer | Order everything in my cart | `requestId`, `expectedTotal`, `paymentMethod`? |

### Orders

The customer's own orders. The pickup code is only sent while an order is open.

| Route | Who | What it does | Send |
|---|---|---|---|
| `POST /api/orders` | Customer | Order one listing | `listingId`, `quantity`, `requestId`, `paymentMethod`? |
| `GET /api/orders` | Customer | List my orders | Query: `tab`?, `page`? |
| `GET /api/orders/again` | Customer | List up to 6 items I ordered before that are on sale | – |
| `GET /api/orders/{id}` | Customer | Get one order | – |
| `GET /api/orders/{id}/bundle` | Customer | Get all orders of the same checkout and stall | – |
| `POST /api/orders/{id}/cancel` | Customer | Cancel an order | `reason`?, `wholeCheckout`?, `wholeBundle`? |
| `PUT /api/orders/{id}/arrival` | Customer | Set when I will arrive | `arriveAround` |
| `PUT /api/orders/{id}/rating` | Customer | Rate the stall | `stars` |

### Vendor orders

Orders at the vendor's own stall. They show the customer's first name only. Unpaid card orders are never shown.

| Route | Who | What it does | Send |
|---|---|---|---|
| `GET /api/orders/vendor` | Vendor | List my stall's orders | Query: `tab`?, `listing`?, `page`? |
| `GET /api/orders/vendor/summary` | Vendor | Get what to prepare today | Query: `listing`? |
| `POST /api/orders/vendor/confirm-all` | Vendor | Confirm all pending orders | `listing`? |
| `POST /api/orders/vendor/cancel-all` | Vendor | Cancel today's open orders | `reason`, `listing`? |
| `GET /api/orders/vendor/code/{code}` | Vendor | Find an order by its pickup code | – |
| `GET /api/orders/vendor/{id}` | Vendor | Get one order with the rest of its checkout | – |
| `POST /api/orders/vendor/{id}/confirm` | Vendor | Confirm an order | `wholeGroup`? |
| `POST /api/orders/vendor/{id}/cancel` | Vendor | Cancel an order | `reason`, `wholeGroup`?, `alsoSameItem`? |
| `POST /api/orders/vendor/{id}/collect` | Vendor | Mark an order collected | `wholeGroup`? |

### Payments

Card payments and saved cards, through Stripe. Full card numbers never reach the SaveSpoon server.

| Route | Who | What it does | Send |
|---|---|---|---|
| `POST /api/payments/webhook` | Stripe | Receive payment events from Stripe | Stripe event |
| `GET /api/payments/cards` | Customer | List my saved cards | – |
| `POST /api/payments/cards/setup` | Customer | Start saving a card | – |
| `DELETE /api/payments/cards/{cardId}` | Customer | Remove a saved card | – |
| `GET /api/payments/{intentId}` | Customer | Check a payment | – |
| `POST /api/payments/{intentId}/cancel` | Customer | Stop an unpaid payment and cancel its orders | `declined`? |

### Notifications

The bell list keeps notifications for 30 days.

| Route | Who | What it does | Send |
|---|---|---|---|
| `GET /api/notifications` | Customer or vendor | List my latest 50 notifications | – |
| `DELETE /api/notifications` | Customer or vendor | Clear all notifications | – |
| `GET /api/notifications/unread-count` | Customer or vendor | Count unread notifications | – |
| `POST /api/notifications/read-all` | Customer or vendor | Mark all as read | – |
| `POST /api/notifications/{id}/read` | Customer or vendor | Mark one as read | – |
| `DELETE /api/notifications/{id}` | Customer or vendor | Clear one notification | – |
| `PUT /api/notifications/devices` | Customer or vendor | Send notifications to this phone | `token` |
| `DELETE /api/notifications/devices` | Customer or vendor | Stop notifications on this phone | `token` |
| `GET /api/notifications/preferences` | Customer or vendor | Get my notification settings | – |
| `PUT /api/notifications/preferences` | Customer or vendor | Change my notification settings | `prefs` |

### Reports

Customers report listings, photos and stalls. Vendors report customers.

| Route | Who | What it does | Send |
|---|---|---|---|
| `POST /api/reports` | Customer or vendor | Send a report | `type`, `reason`, `details`?, `listingId`?, `orderId`? |
| `GET /api/reports/customer/{orderId}` | Vendor | Get the customer's name before reporting them | – |

### Admin log-in and overview

For the admin dashboard.

| Route | Who | What it does | Send |
|---|---|---|---|
| `POST /api/admin/login` | Public | Log in to the dashboard | `email`, `password` |
| `GET /api/admin/overview` | Admin | Get the overview figures | Query: `range`? |
| `GET /api/admin/health` | Admin | Get the server's health | – |
| `GET /api/admin/summary` | Admin | Get the latest AI summary | – |
| `POST /api/admin/summary` | Admin | Write a new AI summary of the figures | `range`? |
| `GET /api/admin/tasks` | Admin | Count what is waiting for an admin | – |

### Admin vendors

Checks stalls for the Verified badge. An unverified stall can still sell.

| Route | Who | What it does | Send |
|---|---|---|---|
| `GET /api/admin/vendors` | Admin | List stalls | Query: `status`? |
| `GET /api/admin/vendors/version` | Admin | Check if any stall changed | – |
| `GET /api/admin/vendors/{id}` | Admin | Get one stall with its history | – |
| `POST /api/admin/vendors/{id}/verify` | Admin | Give the Verified badge | `detailsVersion`? |
| `POST /api/admin/vendors/{id}/reject` | Admin | Reject a waiting stall | `reason`, `note`?, `detailsVersion`? |
| `POST /api/admin/vendors/{id}/unverify` | Admin | Remove the Verified badge | `reason`, `note`?, `detailsVersion`? |

### Admin users and listings

Suspends accounts and removes listings. Lists have 30 rows a page. Exports have up to 5,000 rows.

| Route | Who | What it does | Send |
|---|---|---|---|
| `GET /api/admin/users` | Admin | List accounts | Query: `q`?, `role`?, `status`?, `page`? |
| `GET /api/admin/users/export` | Admin | Get accounts for a CSV export | Query: `role`?, `status`? |
| `GET /api/admin/users/{id}` | Admin | Get one account | – |
| `POST /api/admin/users/{id}/suspend` | Admin | Suspend an account | `reason`, `note`?, `whenOrdersEnd`?, `report`? |
| `POST /api/admin/users/{id}/unsuspend` | Admin | Lift or cancel a suspension | `note`?, `report`? |
| `GET /api/admin/listings` | Admin | List listings | Query: `q`?, `status`?, `stall`?, `page`? |
| `GET /api/admin/listings/{id}` | Admin | Get one listing | – |
| `POST /api/admin/listings/{id}/remove` | Admin | Remove a listing | `reason`, `note`?, `cancelOrders`?, `report`? |
| `POST /api/admin/listings/{id}/restore` | Admin | Restore a removed listing | `note`?, `report`? |

### Admin reports

Reviews the reports that customers and vendors send.

| Route | Who | What it does | Send |
|---|---|---|---|
| `GET /api/admin/reports` | Admin | List reports | Query: `q`?, `status`?, `type`?, `page`? |
| `GET /api/admin/reports/export` | Admin | Get reports for a CSV export | Query: `status`?, `type`? |
| `GET /api/admin/reports/{id}` | Admin | Get one report | – |
| `POST /api/admin/reports/{id}/resolve` | Admin | Resolve a report | `outcome`, `note`?, `closeOthers`?, `action`? |
| `POST /api/admin/reports/{id}/dismiss` | Admin | Dismiss a report | `note`, `closeOthers`? |
| `GET /api/admin/report-summary` | Admin | Get the AI summary of a stall's or customer's reports | Query: `stall`?, `customer`? |
| `POST /api/admin/report-summary` | Admin | Write a new AI summary of the reports | `stall`?, `customer`? |
