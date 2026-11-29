# ToyyibPay – sandbox test sheet and going live

Do the setup in `PAYMENT_SETUP.md` first (Blaze plan, Secret Key, deploy).
Everything here uses the **ToyyibPay sandbox** (https://dev.toyyibpay.com):
no real money moves, and every screen says "Test payment".

You need: one customer account **with a phone number**, one approved
technician, the admin app, and `firebase functions:log` open in a Command
Prompt to watch the server.

Automatic checks you can run any time (no ToyyibPay account needed):

```
cd "C:\Users\End User\Desktop\AC SMART SERVE\ac_smartserve\e2e_test"
npm test                      -> 80 passed, 0 failed
cd ..\functions
npm test                      -> 17 passed
cd ..
flutter test                  -> admin app, incl. the Payments page
cd "C:\Users\End User\Desktop\ac_smartserve2(user ui)\ac_smartserve"
flutter test                  -> customer/technician app, incl. PDF receipt and technician Payments
```

## The 15 scenarios

| # | Scenario | How to test | Expected result |
|---|---|---|---|
| 1 | Successful subscription payment | Customer → Subscription → pick a plan and AC unit(s) → **Pay** → in the sandbox choose a test bank and approve | App shows **Payment Successful**; My Subscription is **Active** with start and expiry dates; Payment History has the receipt; admin Payments shows it **Paid** and Subscription Revenue goes up (test payments are listed but not counted as revenue) |
| 2 | Failed subscription payment | Same as 1, but choose the bank's **fail / reject** option | App shows **Payment not completed**; the plan does not change; notification "Subscription payment failed"; admin sees **Failed** |
| 3 | Successful DSR (service) payment | Technician completes a job with charges (**Finish service → Complete**). Customer → the request → **Final quotation → Pay RMxx** → approve in sandbox | Request shows **Paid**, **View receipt** appears; technician gets "Payment received" and sees **Paid** in **Payments**; admin sees it under Service (DSR) |
| 4 | Failed DSR payment | As 3 but fail at the bank | Request shows **Payment failed** with "No money was taken"; **Pay** is offered again |
| 5 | User cancels payment | Open the bill, press **Cancel** / back on the ToyyibPay page | Nothing is paid. The bill stays Processing until ToyyibPay reports a fail, or until the daily check closes it as **Cancelled** after 2 days; the customer can pay again at any time |
| 6 | User closes the page before finishing | Open the bill, close the browser tab | Same as 5. Pressing **Pay** again within 20 hours reuses the same open bill |
| 7 | Duplicate callback | After scenario 1, in `firebase functions:log` find the callback; or run the e2e test **H3** (sends the same signed callback twice) | Second callback answers OK and changes nothing: one payment, one month added, one notification |
| 8 | Delayed confirmation | Pay, then turn on airplane mode before returning to the app; return later | The waiting screen checks again when the app opens (**Check payment** button too); the 08:00 daily job also re-checks open bills. It turns **Paid** without paying twice |
| 9 | Invalid payment reference | Open `https://asia-southeast1-ac-smart-serve.cloudfunctions.net/toyyibCallback?order_id=../x` in a browser, or a valid id with a wrong hash | `400 Bad request` for a bad id, `403 Forbidden` for a wrong hash or another bill code; nothing changes (e2e **G22**, **H1**, **H2**) |
| 10 | Unauthorized payment access | Log in as customer B and try to open customer A's receipt / pay A's job | Refused by the security rules and the server ("not your job"); e2e **G21** |
| 11 | Duplicate Pay Now clicks | Press **Pay** twice quickly, or pay, go back and press **Pay** again | The same open bill is returned (one payment record). If two different bills are somehow both paid, the second is marked **Duplicate – refund needed** for the admin; nothing is paid twice (e2e **G6**, **G14**) |
| 12 | Firebase update failure | Hard to cause by hand; the server writes the payment, subscription / job and notifications in **one transaction** | Either everything is saved or nothing is; ToyyibPay's retry, **Check payment** or the daily job then finishes it. Errors show in `firebase functions:log` |
| 13 | Paid but the user never returns | Pay in the sandbox, close the browser, do not open the app | The callback alone activates the plan / marks the job Paid. Open the admin app: it is **Paid** already |
| 14 | Admin sees the update | Keep admin **Payments** open during scenario 1 or 3 | The row turns **Paid** by itself (live), the cards and chart update; search by customer name or transaction ID finds it; **Export CSV** includes it |
| 15 | Technician sees the update | Keep the technician's **Payments** page open during scenario 3 | The job moves from **Awaiting payment** to **Paid** by itself |

Extra checks for this update:

- **Refund**: admin → Payments → View a paid test payment → **Record refund** (needs a reference and the tick). It shows **Refunded**; the customer is notified; a refunded job cannot be paid online again. Customers and technicians cannot do this (e2e **H4**, **H5**).
- **PDF receipt**: customer → Payment History → a receipt → **Download receipt** → the phone's share sheet opens with the PDF.

## If the callback is refused

ToyyibPay documents the callback `hash` as MD5(Secret Key + status + order_id + refno + "ok").
If `firebase functions:log` shows `callback refused: bad hash` for a real
sandbox payment, payments still complete (the return page, **Check
payment** and the daily job all ask ToyyibPay directly), but tell me so I
can match ToyyibPay's current format.

## Going live (real money)

1. Register a real ToyyibPay account at https://toyyibpay.com and finish the business / bank verification.
2. Create a Category there; put its code in `functions\.env` as `TOYYIB_CATEGORY_CODE`.
3. In `functions\.env` set `TOYYIB_BASE_URL=https://toyyibpay.com`.
4. `firebase functions:secrets:set TOYYIB_SECRET_KEY` and paste the **real** User Secret Key.
5. `firebase deploy --only functions,firestore:rules`
6. Make one small real payment (e.g. a RM1 test plan made by the admin in Settings → AC Care Plans, then set the price back) and check it arrives in the ToyyibPay dashboard and shows **Paid** without "Test payment".
7. Set a Google Cloud budget alert and check `firebase functions:log` for errors in the first days.
8. Never put the Secret Key in the app, in Firestore or in Git. If it leaks, make a new one in ToyyibPay and repeat step 4.
