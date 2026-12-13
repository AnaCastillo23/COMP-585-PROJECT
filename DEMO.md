# Run the lending demo locally

This demo uses a local Firebase project named `demo-csun-lending`. Do not
publish rules or use your team's Firebase credentials to run it.

## Start it on Windows

Have Flutter, Node.js 22 or 24, and Java 21 installed. From the project directory, open
PowerShell and run:

```powershell
npm.cmd --prefix firebase-demo ci
npx.cmd firebase-tools emulators:start --only auth,firestore --project demo-csun-lending
```

Keep that window open. When Auth and Firestore are ready, open a second
PowerShell in the same project directory:

```powershell
npm.cmd --prefix firebase-demo run seed
flutter pub get
flutter run -d chrome --web-port=7357 --dart-define=CSUN_DEMO_EMULATORS=true
```

Use `http://localhost:7357` in a regular Chrome window for staff and an
Incognito window for a student. Use the same URL in both windows; there is
no need to start a second Flutter server. The accounts below work **only in
your local emulator**. They all use `DemoOnly585!`.

| Role | Sign-in email | Student ID |
| --- | --- | --- |
| Staff | `local-demo-staff@csun.edu` | — |
| Returning student | `local-demo-borrower@my.csun.edu` | `100000001` |
| First-time student | `local-demo-new@my.csun.edu` | `100000002` |

### If port 8080 is already in use

Stop the previous **Firebase emulator** with Ctrl+C in its own terminal.
Start this from the same branch as your app so it loads the matching
`firestore.rules`. Do not stop an unrelated process that is using port 8080.

```powershell
npx.cmd firebase-tools emulators:start --config firebase.demo.json --only auth,firestore --project demo-csun-lending
```

In a second PowerShell in the same worktree (after installing the npm
dependencies if needed), run:

```powershell
$env:CSUN_FIRESTORE_EMULATOR_PORT = '8181'
npm.cmd --prefix firebase-demo run seed
flutter run -d chrome --web-port=7357 --dart-define=CSUN_DEMO_EMULATORS=true --dart-define=CSUN_FIRESTORE_EMULATOR_PORT=8181
```

For the rules tests on this port, set
`$env:CSUN_TEST_FIRESTORE_PORT = '8181'` in the test terminal.

## What to try

1. **Manual checkout:** Start checkout as staff. Type `100` and see the
   returning student suggested. Continue to the first-time student’s full ID to
   see the suggestion disappear, then use **Find student**. Search and filter
   the eligible units by category. Add one unit from each category the student
   needs, then confirm once. For a three-category test, return the demo recorder
   first, then select a camera, a tripod, and the recorder for the first-time
   borrower. Use the **×** to discard the selection before confirming. Two
   camera models cannot be selected together. Staff also can't select any
   camera while that student already
   has a camera checked out. Checkout warns if other students are waiting
   for selected equipment; continuing leaves those students in the queue.
2. **Return:** Start a return and type the beginning of the unit tag (e.g.
   `100` or `EQ-100`). Pick a matching active loan, verify the student and
   unit, and confirm. Check the student's returned history. A damaged return
   goes to maintenance instead of becoming available again.
3. **Reserve and pick up:** Reserve a camera from the student account. In My
   Rentals, check the 24-hour pickup deadline. Try reserving a second camera:
   the app should explain that the existing reservation has to be picked up or
   canceled first. On the staff dashboard, open
   **Reservations** and select the matching pickup. Confirm checkout and
   verify that the hold became a loan with the two-week due date. Staff can
   also cancel the hold from the reservation list.
4. **Waitlist:** The demo recorder starts checked out as `EQ-2001`. Join its
   waitlist with the other student, then return the recorder as staff. Open
   **Dashboard → Waitlist ready → Offer next pickup**. The student's request
   moves from Waitlist to Pending Pickup. To remove a queue entry, open the
   item's details in Inventory and use **Remove from waitlist**. The staff
   dashboard shows the next waiting student if a unit is free, and hides the
   panel if there is nothing to offer. To check the category rule, put two
   camera models in Maintenance and join both camera waitlists. Release one
   camera and offer its pickup. The student should lose both camera waitlist
   spots, but keep a spot in any other category.
5. **QR:** Show the student code from **Profile → Show student QR**. For a
   unit label, use its QR icon under **Inventory → item details → Units**.
   Display the code on a second screen so the staff device’s camera can see
   it. In staff checkout or return, press the corresponding **Scan** button
   and grant camera permission. Verify the record before confirming. If the
   camera is blocked, close the scanner and use the manual field. Both
   maintenance dialogs support the same unit QR, Code 128/Code 39 labels
   containing unit IDs, or typing a prefix such as `100` to see matches.
6. **Profile and settings:** In each role, use the account menu to open
   **Profile → Edit profile**. Edit the name, add or remove a photo, then
   check both the profile and header. In **Settings**, switch between Light,
   Dark, and Use device setting. Sign in again to check that the choice was saved.
7. **Tour and notifications:** Use **Settings → Replay tutorial** in each
   role. Open the bell to clear the unread number in either role.
   After staff offers that student a pickup or records a return, the number
   should increase. Staff pickup alerts link to Reservations; overdue alerts
   link to the corresponding checkout. Student alerts open My Rentals.

Student QR codes carry only an account reference; unit codes carry the unit
tag. Neither code grants access or substitutes for checking the student's
identity at the desk. No push or email notifications are sent. The bell shows
updates from current reservation and loan records.

## Checks and rollout

```powershell
flutter analyze
flutter test
npm.cmd --prefix firebase-demo test
```

Keep the emulators running for the last command. It uses a separate
`demo-csun-rules-…` project and doesn't clear the demo data.

For the actual shared Firebase database, follow `LENDING-ROLLOUT.md`. It
uses a read-only preflight and backfills existing loans/holds before enabling
the new policy. The staffing offer is manual; it doesn't automatically send
a message or claim a unit on return.
