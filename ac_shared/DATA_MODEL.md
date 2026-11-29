# AC SMART SERVE – Firestore data model

Every collection the three apps use, and what each field means.
Fields marked **new** were added in this update. Old documents that do
not have them still work: the apps fill in safe defaults.

---

## users/{uid}
| field | type | notes |
|---|---|---|
| name, email, phone | string | profile (edited in Settings) |
| address | string | the service address as ONE line, e.g. `No. 12, Jalan Mawar 3, Taman Bunga Raya, 43000 Kajang, Selangor` (still written, so older screens keep working) |
| addressDetails **new** | map | the same address in parts: `{unit, street, area, postcode, city, state, pin}`. `unit`, `street`, `postcode` (5 numbers), `city` and `state` are required; `area` is optional; `pin` (GeoPoint) only when the customer used GPS or the map. Customers only. Old profiles without it still work: their one-line `address` is shown in "Street" for the customer to tidy up. |
| role | string | `customer`, `technician` or `admin`. Users can never change their own role (security rules). Admin is only set in the Firebase console. |
| notificationPrefs **new** | map | `{requests: true, schedule: true, feedback: true, iot: true}` – a `false` hides that kind of in-app notification |
| deviceUnitId **new, future** | string | only for a `role: device` account (a real AC controller) |
| lastMaintenanceReminder **new** | string | e.g. `2026-10-20`: the service due date the customer was already reminded about (so the reminder is added once) |
| createdAt, updatedAt | timestamp | |

## technicians/{uid}  (document id = the technician's uid)
| field | type | notes |
|---|---|---|
| name, email, phone | string | |
| role | string | job title, e.g. `AC Technician` |
| status | string | availability: `Available`, `Busy`, `Off Duty` |
| userId | string | same as the document id |
| approvalStatus **new** | string | `pending` → `approved` or `rejected`. **Missing = approved** (technicians who existed before this update keep working). |
| approvalReason **new** | string | why the admin rejected the application |
| appliedAt, reviewedAt **new** | timestamp | |
| reviewedBy **new** | string | admin uid |
| skills, serviceAreas **new** | list of strings | edited by the technician in Settings |

## serviceRequests/{docId}
The document id stays the internal id (used for links and rules).
`requestId` is a copy of the document id.

| field | type | notes |
|---|---|---|
| requestNo **new** | int | 1001, 1002, … taken from `counters/serviceRequests` in a transaction. Never changes. |
| requestCode **new** | string | `SR-1042` – what people see |
| customerId, customerName, phone | string | |
| issue | string | service type (list comes from `settings/app`) |
| location | string | the service address as one line (old field, still written) |
| locationDetails **new** | map | the service address in parts, same shape as `users.addressDetails` (`{unit, street, area, postcode, city, state, pin}`). Filled from the customer's saved address, or a different one typed for this booking. The customer can change it until the technician starts the work (timeline: `Address changed`). Old requests have only `location`. |
| description, imageBase64 | string | description includes the questionnaire answers |
| airConditionerId, airConditionerName **new** | string | optional, the AC this booking is about |
| status | string | `Pending`, `Assigned`, `In Progress`, `On Hold` (**new 2026**), `Completed`, `Cancelled`. Old `Approved` is read as `Assigned`. On Hold + `returnVisitAt` is shown as "Rescheduled". |
| technicianId, technicianName | string / null | |
| technicianResponse **new** | string | `''` (not answered) or `Accepted` |
| workStage **new** | string | technician detail while Assigned, e.g. `On The Way` |
| preferredAt **new** | timestamp | customer's **preferred** date + time (must be in the future) |
| preferredNote **new** | string | e.g. "after 3pm please" |
| scheduleStatus **new** | string | `Preferred` until someone confirms, then `Confirmed` |
| confirmedAt **new** | timestamp | the **confirmed** appointment |
| confirmedBy, confirmedByRole **new** | string | admin or technician who confirmed |
| date, time | string | old text fields (`14 Oct 2026`, `10:00 AM`). Still written, now hold the confirmed appointment. `time` is empty until confirmed. |
| delayReason, delayedUntil, delayedAt, delayCount **new** | | technician delay + new arrival time |
| cancelReason, cancelledAt, cancelledBy, cancelledByRole **new** | | |
| lastRejection **new** | map | `{technicianId, technicianName, reason, at}` – last technician who rejected |
| rejectedTechnicianIds **new** | list | everyone who rejected this job |
| assignedAt, acceptedAt, startedAt, completedAt **new** | timestamp | |
| reportId **new** | string | the service report that completed it |
| timeline **new** | list of maps | history: `{action, byUid, byName, byRole, at, note}` – only grows |
| createdAt, updatedAt | timestamp | |

**New in the AC Care update (plans, quotations, return visits):**

| field | type | notes |
|---|---|---|
| subscriberPlan | map | `{planId, planName}` – the customer's plan when they booked (only if the plan was active). The admin sorts by it; the rules check it against `subscriptions/{uid}`. |
| preferredTechnicianId, preferredTechnicianName | string | Standard / Premium "same technician when available": who last finished a job on this AC unit. A wish, not a promise. |
| reServiceOf, reServiceOfCode | string | free workmanship re-service of an earlier job (rules: inside that job's re-service period) |
| holdReason, holdDetails | string | why the job is On Hold (`Waiting for spare parts`, …, `Other` + details) |
| workProgress | string | what was already done |
| missingParts | list of maps | `[{name, qty}]` |
| expectedReturnAt | timestamp | the technician's guess (not confirmed) |
| returnVisitAt, returnVisitNote | timestamp, string | the return visit the admin confirmed |
| heldAt, resumedAt | timestamp | |
| visitCount | int | 1 for the first visit, +1 every time the technician resumes. Missing = 1. |
| lastVisitId | string | the latest unfinished visit |
| paymentStatus | string | set at completion: `Pending Payment`, `No Payment Needed`; then only the payment server / admin: `Processing`, `Paid`, `Failed`, `Refunded` (**new**) |
| paymentId, paidAt | string, timestamp | the payment that paid the job |
| quotationTotalSen | int | the final total in sen (copy of the quotation) |

## serviceRequests/{docId}/visits/{visitId}  **new – unfinished visits**
One document each time the technician chooses **Incomplete**. A job finished
in one visit has none. The final visit is the report + quotation.

| field | type | notes |
|---|---|---|
| visitNo | int | 1, 2, … |
| outcome | string | `Incomplete` |
| reason, details | string | from the reason list; `Other` needs details |
| progress, workDone | string | work done so far |
| missingParts | list | `[{name, qty}]` |
| expectedReturnAt | timestamp / null | |
| nextVisitNotes | string | notes for the next visit |
| photoCount | int | 0–2 photos, saved like the report photos, in `serviceRequests/{docId}/visitPhotos/{visitId}_1` and `{visitId}_2` (written together with the visit) |
| technicianId, technicianName, startedAt, createdAt | | |

Nobody can change or delete a visit afterwards (only the admin can delete).

## serviceRequests/{docId}/messages/{id}  **new – job chat**
| field | type | notes |
|---|---|---|
| senderId, senderName | string | who wrote it (rules: must be yourself) |
| senderRole | string | `customer`, `technician` or `admin` (rules: must be your real role) |
| text | string | 1–1000 characters |
| createdAt | timestamp | server time |

Readable by the request's customer, its assigned technician and the admin.
New messages only while the request is Assigned / In Progress; afterwards
the chat is read-only. Nobody but the admin can edit or delete a message.

## serviceRequests/{docId}/reportPhotos/{before | after}  **new – Before / After Service photos**
One document per photo (so at most two per job). Saved like the request
photo already is: a small JPEG as base64 text inside Firestore.

| field | type | notes |
|---|---|---|
| kind | string | `before` or `after` (same as the document id) |
| requestId, requestCode, customerId | string | the job it belongs to |
| technicianId, technicianName | string | who took it (rules: must be the assigned technician) |
| imageBase64 | string | the JPEG. The phone shrinks it first: long side ≤ 1280 px, ≤ 600 KB, hidden photo details (EXIF, GPS) removed |
| contentType | string | always `image/jpeg` |
| sizeBytes, width, height | int | |
| uploadedAt | timestamp | server time of the upload |

Readable by the job's customer, its assigned technician and the admin.
Only the assigned technician can add or replace them, and only while the
job is **In Progress**. After Completed they are locked (only the admin can
delete one).

## counters/serviceRequests  **new**
`{ next: 1043 }` – the next request number. Created automatically by the first booking.

## serviceReports/{id}
Same fields as before (requestId, customer, service, technicianId, technicianName,
componentConditions, recommendation, …) plus **new** `customerId` and `requestCode`, and
**new** `beforePhoto` / `afterPhoto`: `{path, technicianId, uploadedAt, sizeBytes}` –
a link to the photo documents above (no image data in the report). The rules
only accept a new report when both photos exist and were taken by that
technician. Reports made before this update have no photos (or the old
`beforeImageUrl` / `afterImageUrl` links, which are still shown).
Older reports have no `customerId`; the admin runs **Settings → Link old reports to customers** once.

**New in the AC Care update:** `workDone`, `findings` (both required), `partsUsed`
(list of text, e.g. `Capacitor × 2`), `gasCheck` (`{pressurePsi, result, leak, note}`,
only on Premium visits that include a general service), `visitCount`, and
`outcome: 'Complete'`. The rules only accept a report from the job's own
technician, while the job is In Progress, and only together with the job's
completion (one report per job).

## feedback/{requestDocId}  **new**
Document id = the request's document id → **one rating per job**.
| field | type | notes |
|---|---|---|
| requestId, requestCode, service | string | |
| customerId, customerName | string | only the owner of a **Completed** request can create it |
| technicianId, technicianName | string | must match the request |
| rating | int 1–5 | |
| comment | string ≤ 500 | |
| createdAt, editedAt | timestamp | `editedAt` is set when the customer edits ("Edited") |

## airConditioners/{id}
| field | type | notes |
|---|---|---|
| name, location, brand **new** | string | |
| ownerId **new** | string | customer uid (customers add their own units) |
| customerName | string | |
| status | string | maintenance status: `Operational`, `Needs Maintenance`, `Under Repair`, `Offline` (admin) |
| power, setTemperature, fanSpeed, mode **new**, temperature, lastSeen | | **CONFIRMED** state – what the AC reports |
| desiredPower, desiredSetTemperature, desiredFanSpeed, desiredMode **new** | | **DESIRED** state – what the customer asked for |
| commandId, commandStatus **new** | string | `idle`, `pending`, `success`, `failed` |
| commandRequestedAt, commandRequestedBy, commandAckAt, commandError **new** | | |
| simulated **new** | bool | `true` = no hardware; the app plays the AC's part and the screen says "Simulated" |

## notifications/{eventId_recipient}  **new**
| field | type | notes |
|---|---|---|
| recipientId | string | user uid, or `admins` |
| title, body | string | |
| type | string | `request_created`, `request_assigned`, `request_accepted`, `request_rejected`, `request_cancelled`, `request_delayed`, `schedule_confirmed`, `status_changed`, `request_completed`, `feedback_received`, `tech_application`, `tech_approved`, `tech_rejected`, `location_changed` (the customer changed the service address); **new 2026:** `request_on_hold`, `return_expected`, `return_scheduled`, `request_resumed`, `request_unassigned`, `payment_paid`, `payment_failed`, `payment_duplicate`, `subscription_activated`, `subscription_payment_failed`, `subscription_renewal`, `subscription_expired`, `subscription_cancelled` |
| category | string | `requests`, `schedule`, `feedback`, `iot`, `account` (matches notificationPrefs) |
| requestId, requestCode | string | which request to open |
| read | bool | |
| createdAt, createdBy, readAt | | |

Each notification is written **in the same transaction** as the change it
describes, with the id `<eventId>_<recipient>`, so one change can never
create two copies.

## settings/app  **new**
`{ serviceCategories: ['Air Conditioner Cleaning', 'Maintenance', 'Repair'] }` – edited in the admin's Settings.

## settings/plans  **new – AC Care plans (admin can change everything here)**
Created by the admin app the first time it opens (`CareService.ensureSettings`),
edited in **Settings → AC Care Plans**. The payment server and the security
rules read the prices and benefits from HERE, so nothing is hard-coded.

| field | type | notes |
|---|---|---|
| plans | map | `{basic, standard, premium}`, each: `name`, `priceSen` (per AC unit per month), `freeServicesPerYear`, `discountPercent`, `freeTransport`, `reServiceDays`, `priority` (0 normal, 1 priority, 2 highest), `intervalMonths` (maintenance reminder), `sameTechnician`, `gasCheck`, `detailedHistory`, `fastVisitTarget` (Premium "same / next day when a technician is free" – a target, never a promise) |
| generalServiceFeeSen | int | price of one general service (what a free service covers) |
| transportFeeSen | int | transport fee (waived for free-transport plans inside the service area) |
| serviceAreaStates | list | default `['Selangor', 'W.P. Kuala Lumpur', 'W.P. Putrajaya']` – written exactly like the state names in the address form |
| maxUnits | int | AC units one plan may cover |
| renewDays | int | days one payment lasts (30) |
| terms | map | the plan terms shown to customers (`allowance`, `discount`, `generalService`, `reService`, `renewal`, `exclusions`) |
| updatedAt, updatedBy | | |

Defaults: Basic RM15 (1 free service a year, 5%, 14-day re-service, normal queue,
12-month reminder), Standard RM25 (2 free, 10%, priority, free transport, 30-day
re-service, same technician, 6 months), Premium RM40 (4 free, 15%, highest
priority, same/next-day target, free transport, 30-day re-service, gas check,
detailed history, 3 months).

## quotations/{requestDocId}  **changed – the final quotation of a job**
Document id = the request's document id → one final quotation per job.
Written by the technician in the SAME transaction that completes the job.
The security rules repeat the whole calculation (plan, discount, free
service, re-service, transport), so a changed amount is refused.

| field | type | notes |
|---|---|---|
| requestId, requestCode, customerId, customerName, technicianId, technicianName, acId, acName | string | |
| generalQty, generalUnitSen, generalSen | int | general service (price from `settings/plans`) |
| labourSen, labourNote, parts `[{description, qty, unitSen, amountSen}]`, partsSen, gasSen, gasNote, otherSen, otherNote | | the charges (≤ 8 parts) |
| transportApplies, transportSen, transportWaivedSen | | |
| planId, planName, discountPercent, discountSen | | plan discount on labour + parts (no labour discount on a re-service) |
| freeService, coveredGeneralSen, yearKey | | one free general service used (covered AC unit, allowance left) |
| reService, coveredWorkmanshipSen, reServiceDays | | workmanship re-service covered; days the customer may ask for a re-service of THIS job |
| totalSen | int | what the customer pays |
| status | string | `Pending Payment`, `No Payment Needed`; then server/admin only: `Processing`, `Paid`, `Failed`, `Refunded` (**new**, cannot be paid again) |
| paymentId, pendingPaymentId, paidAt | | |
| note, notes | | technician note; why a benefit was (not) applied |
| createdAt | timestamp | |

Old sample quotations from before this update (`amount` text, no `totalSen`) are shown as "older quotation" and cannot be paid online.

## payments/{id}  **ToyyibPay + manual**
Written ONLY by the Cloud Function, or by the admin with `gateway: 'Manual'`
(cash / bank transfer). Customers can read their own; they can never write.

| field | type | notes |
|---|---|---|
| kind | string | `subscription` (a plan month) or `service` (a job's final quotation) |
| customerId, customerName, email | string | |
| plan, planId, unitCount, unitIds | | subscription bills |
| requestId, requestCode | string | service bills |
| amountSen, amount (RM), amountText | | decided by the SERVER (plan price × units, or the saved quotation total) |
| channel | string | `fpx` or `card` |
| gateway | string | `ToyyibPay` or `Manual` |
| sandbox | bool | `true` = ToyyibPay test mode (shown as "Test payment") |
| status | string | `pending`, `paid` (verified = "successful"), `failed` (declined / bill not made), `cancelled` (**new**: nobody paid before the bill closed), `refunded` (**new**: set only by the server's `recordRefund`) |
| billCode, paymentUrl, invoiceNo, error | string | |
| transactionId, paymentMethod, gatewayPaidAt **new** | string | from ToyyibPay `getBillTransactions` when it is paid (`transactionId` = ToyyibPay invoice no., `paymentMethod` e.g. `FPX`) |
| callbackRefNo, callbackAt **new** | | the `refno` of ToyyibPay's signed callback |
| failReason **new** | string | `declined`, `expired`, `not_started` |
| refundedAt, refundedBy, refundedByName, refundReference, refundNote **new** | | admin refund (money returned outside the app first) |
| duplicateOf | string | a second paid bill for something already paid: kept, marked here, and the admin gets a refund notice. It never activates or pays anything twice. |
| method, reference, recordedByName | string | manual payments |
| createdAt, paidAt | timestamp | |

## subscriptions/{uid}
One document per customer, written ONLY by the payment server after a
verified payment (or by the admin recording a manual payment / changing
covered units / cancelling). The customer may only switch `autoRenew`.

| field | type | notes |
|---|---|---|
| planId, plan, price, monthlySen | | the plan and its monthly price (per unit × units) |
| coveredUnits | list | `[{id, name}]` – the AC units the plan covers |
| coveredUnitIds | list | the ids of `coveredUnits` (the security rules use it to check a free service) |
| lastServiceRequestId | string | the last completed job that counted as a plan service |
| status | string | `Active`, `Expired`, `Cancelled` (an Active plan whose `expiresAt` has passed is shown as Expired and gives no benefits) |
| startedAt | timestamp | first activation |
| periodStart, expiresAt | timestamp | the paid month |
| yearStart, yearKey | timestamp, string | the subscription year the free services are counted in (`2026-10-16`) |
| yearEnd, nextYearKey **new** | timestamp, string | when the current year ends and the key of the next year. From `yearEnd` on, the next year's count is used (fresh free services) even if nothing was renewed on that day. |
| allowance | map | `{acId: {yearKey, used}}` – free services used per unit this year (+1 when a job that used one is completed) |
| unitService | map | `{acId: {lastServiceAt, requestId}}` – last qualifying service, for the next maintenance date |
| autoRenew | bool | remind me before the end (there is NO automatic charge) |
| paymentId, paidVia, sandbox | | the payment that activated the current month |
| customerId, customerName | string | |

Old documents (`startDate`, `nextServiceDate`, `nextPaymentDate` as text) are
still read. The admin runs **Settings → Update old subscriptions** once so
they get `expiresAt` / `yearKey`; until then they give no plan benefits.

## Language
Everything SAVED stays in English (statuses, reasons, timeline, notification
texts, dates like `14 Oct 2026`). The phone app only translates what it SHOWS.

## users/{uid} – new fields for plans
`lastPlanReminder` (string, e.g. `renew-2026-11-15`): the plan reminder already added, so it is added once.
`maintenanceReminders` (map `{acId: 'yyyy-mm-dd'}`): the due date already announced for each covered AC unit, so each unit gets one "AC service reminder" per due date (`notifications/maintenance_<uid>_<acId>_<date>`). Without a plan, the old `lastMaintenanceReminder` text is used.

## Unchanged
`scheduleJobs` (no longer used).
