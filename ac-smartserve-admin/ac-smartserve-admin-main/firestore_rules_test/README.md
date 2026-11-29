# Security rules tests (optional)

293 automatic checks that prove the Firestore rules block what they should
(e.g. a customer cannot make themselves admin, a pending technician cannot
see jobs, nobody can rate an unfinished job, a report cannot be sent
without the Before / After photos, a customer cannot see another
customer's photos, a quotation with a wrong discount, free service or
total is refused, nobody but the payment server or the admin can mark
anything Paid, an On Hold job needs a new visit record). The last part runs one whole job from sign-up to the
customer opening the report. They run on a LOCAL fake
Firestore (the emulator), never on your real database.

Needs: Node.js 18+ and Java 11+ installed.

    cd "C:\Users\End User\Desktop\AC SMART SERVE\ac_smartserve\firestore_rules_test"
    npm install --legacy-peer-deps
    npm test

You should see `293 passed, 0 failed` at the end. The red
"PERMISSION_DENIED" lines above it are expected – those are the tests
checking that bad actions are blocked.
