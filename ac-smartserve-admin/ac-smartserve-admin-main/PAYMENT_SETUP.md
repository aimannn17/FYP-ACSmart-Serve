# ToyyibPay payment – setup guide

Customers pay with **ToyyibPay** (FPX online banking or card) for two things:

1. **AC Care plans** – one month, per covered AC unit (prices come from
   `settings/plans`, edited in the admin app: Basic RM15, Standard RM25, Premium RM40 by default).
2. **Finished jobs** – the final quotation the technician saved when the job was
   **Completed** (with the plan discount, free service, re-service and free
   transport already worked out and checked by the security rules).

A plan turns **Active**, and a job turns **Paid**, only after the server has
checked with ToyyibPay that the money really arrived. Pressing a button in
the app never does it.

## How it works

```
Phone app ──(1) "Pay RM25"──────────▶ Cloud Function createToyyibBill (plan)
                                        │                 or createServiceBill (job)
                                        │ real price decided HERE
                                        │ saves payments/{id} = pending
                                        ▼
                                      ToyyibPay createBill  ──▶ bill link
Phone app ◀─(2) opens ToyyibPay page in the browser, customer pays
ToyyibPay ──(3) "it is paid"────────▶ Cloud Function toyyibCallback
                                        │ does NOT trust the message:
                                        │ asks ToyyibPay again (getBillTransactions)
                                        │ checks status = paid AND amount is right
                                        ▼
                         payments/{id} = paid, and
                           plan: subscriptions/{uid} = Active (new month)
                           job:  quotations/{id} + serviceRequests/{id} = Paid
                         notifications for the customer and the admin
Phone app ◀─(4) sees the change live and shows "Payment Successful"
```

- The ToyyibPay **Secret Key** lives only on the server (Google Secret Manager).
  It is never in the app, in Git or in `.env`.
- The security rules no longer let the app write `subscriptions` or `payments`,
  so a customer cannot switch a plan on without paying.
- The customer can press **Check payment** if ToyyibPay's message is slow.
- ToyyibPay's callback is only accepted when its `hash` matches
  MD5(Secret Key + status + order_id + refno + "ok") and its bill code is
  ours. Even then the server asks ToyyibPay again (getBillTransactions,
  with the Secret Key) and checks the amount before anything is paid.
- A bill nobody paid before it closed becomes **Cancelled**; a declined one **Failed**.
- **Refunds**: ToyyibPay has no refund API. The admin returns the money
  outside the app, then opens the payment in **Payments → View → Record
  refund**. The payment shows **Refunded**; a refunded job cannot be paid
  online again. The plan is not changed (cancel it in Subscriptions if needed).
- A job can only be billed when it is **Completed** and not Paid yet. Jobs that
  are In Progress or **On Hold** cannot be paid.
- If the customer opens the payment twice, the same open bill is reused. If two
  bills are somehow both paid, the second one is marked `duplicateOf` and the
  admin gets a "refund needed" notice; nothing is activated or paid twice.
- A declined payment shows **Failed** (the customer can try again). An expired
  or never-started bill goes back to **Pending Payment**.
- **dailyChecks** (runs every morning, Malaysia time) re-checks open bills,
  sends "renew soon" / "expired" plan reminders and marks ended plans Expired.

## Files

| File | What it is |
|---|---|
| `functions/index.js` | The server code: `createToyyibBill`, `createServiceBill`, `toyyibCallback`, `toyyibReturn`, `checkToyyibPayment`, `recordRefund` (admin), `dailyChecks` |
| `PAYMENT_TESTING.md` | Sandbox test sheet (15 scenarios) and the going-live checklist |
| `functions/period.js` | Plan month / subscription year dates (same rules as the app) |
| `functions/test/period.test.js` | Tests for period.js: `cd functions` then `npm test` |
| `functions/package.json` | Server packages (`firebase-functions`, `firebase-admin`) |
| `functions/env.example.txt` | Copy it to `functions/.env`: Category Code + sandbox/real address (not secret) |
| `firebase.json`, `.firebaserc` | Tell the Firebase CLI where the functions and rules are |
| `firestore.rules` | `subscriptions`, `payments` and Paid statuses are server-only (or the admin for manual payments) |

## One-time setup (Windows)

### 1. ToyyibPay sandbox account
1. Go to **https://dev.toyyibpay.com** and register (free, test money only).
2. Menu **Category** → create one (e.g. "AC Care Plans"). Copy its **Category Code**.
3. Find your **User Secret Key** (in the profile / settings page). Keep it private.

### 2. Firebase Blaze plan
Firebase console → bottom left **Upgrade** → **Blaze**. Add a card.
Set a **budget alert** (e.g. RM5) so you get an email if anything costs money.
A student project normally stays inside the free quota.

### 3. Install Node.js and the Firebase CLI
1. Install **Node.js LTS** from https://nodejs.org (tick "Add to PATH").
2. Open a NEW Command Prompt:
   ```
   npm install -g firebase-tools
   firebase login
   ```

### 4. Put in your Category Code
Make the settings file `functions\.env` from the example (only once):
```
cd "C:\Users\End User\Desktop\AC SMART SERVE\ac_smartserve\functions"
copy env.example.txt .env
code .env
```
In the file that opens, change `TOYYIB_CATEGORY_CODE=PUT_YOUR_CATEGORY_CODE_HERE`
to your code and save. (If `code` does not work, open `.env` from VS Code's file list.)

### 5. Save the Secret Key on the server
```
cd "C:\Users\End User\Desktop\AC SMART SERVE\ac_smartserve"
firebase functions:secrets:set TOYYIB_SECRET_KEY
```
Paste the User Secret Key when it asks (you will not see it while typing) and press Enter.
If it asks to enable the Secret Manager API, answer **Y**.

### 6. Deploy
```
cd functions
npm install
cd ..
firebase deploy --only functions,firestore:rules
```
- The first deploy takes a few minutes and may ask about a "cleanup policy" – press Enter for the default.
- `firestore:rules` publishes the updated rules, so you do not need to paste them in the console this time.

### 7. Phone app
```
cd "C:\Users\End User\Desktop\ac_smartserve2(user ui)\ac_smartserve"
flutter pub get
flutter run
```
(New packages: `cloud_functions` to call the server, `url_launcher` to open the ToyyibPay page.)

## Without Blaze (today)
The app still works without the functions: plans and payments just cannot be
paid online yet (the app says "The payment server is not set up yet"). The
admin can record a **cash / bank transfer** payment instead:
- Admin app → **Subscriptions** → **Record plan payment** (activates the month).
- Admin app → a completed job → **Record payment received** (marks it Paid).
These are saved with `gateway: Manual` and the admin's name.

## Test (sandbox)
1. Customer → Subscription → View plans → pick a plan → **Pay**.
2. The ToyyibPay page opens. Choose a test bank and approve the payment.
3. Come back to the app: it shows **Payment Successful** and the plan is Active.
   The screen says "test mode" so nobody thinks real money was taken.
4. Admin app → Subscriptions shows the plan; Notifications shows "New subscription payment".
5. Try again and **cancel** on the ToyyibPay page → the app shows "Payment not completed" and the plan does not change.
6. Finish a job as the technician (**Finish service → Complete**). As the customer open the
   request → **Final quotation** → **Pay RMxx** → pay in the sandbox → the request shows **Paid**
   and **View receipt** appears. Payment History (⋮ menu) lists it.

The customer must have a **phone number** in their profile (ToyyibPay requires it).

## Going live (real money) – later
1. Register a real account at https://toyyibpay.com (needs business/bank verification).
2. Change `TOYYIB_BASE_URL=https://toyyibpay.com` in `functions\.env`, put the real Category Code.
3. `firebase functions:secrets:set TOYYIB_SECRET_KEY` with the real key, then deploy again.

## If something goes wrong
- See the server log: `firebase functions:log`
- "The payment server is not set up yet" in the app → the functions are not deployed (step 6).
- "ToyyibPay did not return a bill" → wrong Category Code or Secret Key, or sandbox key used with the real address.

## What was tested
The server code was run on the Firebase emulator, with the real security rules,
against a **fake ToyyibPay** (`e2e_test` folder, 80 end-to-end checks, all pass):
plan and job bills use the server's price, a fake "paid" message is ignored and
ToyyibPay is asked again, a wrong amount is refused, paying twice reuses the
open bill, two paid bills count once (the other is marked `duplicateOf`), a
failed payment changes nothing, In Progress / On Hold jobs cannot be billed,
other customers cannot check or pay your bills, and `dailyChecks` marks ended
plans Expired and re-checks open bills.
The security rules tests have 293 checks and the date tests (`functions`,
`npm test`) have 17, all passing.
**Not tested yet:** the real ToyyibPay sandbox – that needs your account (steps 1–6).
