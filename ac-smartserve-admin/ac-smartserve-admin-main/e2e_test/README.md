# End-to-end tests A–G (optional)

80 automatic checks of the whole AC Care workflow (spec section 13, tests A to G):
plan payment → plan active → booking → technician Incomplete (On Hold) →
return visit → Resume → Complete with the plan benefits → job payment →
receipt, plus the security and failure cases (other customers' records,
wrong discounts, duplicate and failed payments, invalid status changes).

They use:
- a LOCAL fake Firestore (the emulator, port 8086) with the REAL `firestore.rules`,
- the REAL payment server (`functions/index.js` and `period.js`),
- a fake ToyyibPay (no money, no internet needed for payments).

They never touch your real database.

Needs: Node.js 18+ and Java 11+ installed.

    cd "C:\Users\End User\Desktop\AC SMART SERVE\ac_smartserve\e2e_test"
    npm install --legacy-peer-deps
    npm test

You should see `80 passed, 0 failed` at the end. (Run them with the PC on
Malaysia time; a few date checks assume it.) One `INFO` line says that
an approved technician can read a customer's plan document (a known
limitation, see the AC Care guide).

`dart_port.mjs` repeats the app's database writes (from `ac_shared`) in
JavaScript, so the tests send exactly what the app sends.
