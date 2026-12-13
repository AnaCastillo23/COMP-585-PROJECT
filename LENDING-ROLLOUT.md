# Roll out one item per lending category

This branch includes the prior staff changes and the category policy. The demo
and regular app share the same code and rules. A camera model is an item
listing, while `Cameras` is the lending category. Legacy `Audio` counts as
`Audio Equipment` and `Lighting` counts as `Lighting Equipment`.

- A borrower can have one open loan **or** one active pickup hold in each
  category. Picking up the exact reserved unit converts the hold into a loan.
  Returning the loan, canceling the hold, or reaching the 24-hour pickup
  deadline releases the category.
- A borrower can wait for several models in an unoccupied category. A
  reservation or checkout invalidates those positions atomically. Other
  categories are unaffected, and canceled or expired reservations do not
  restore old positions. Old private records/tickets may still exist in
  Firestore, but the app excludes their irrevocably forfeited queue pass
  when offering units and measuring anyone's position. Queue passes do not
  contain student IDs or Firebase UIDs.
- In Staff Checkout, select as many units as the student needs, one per
  category, and confirm once. The app checks a larger cart before saving and
  writes groups of at most two units to stay within Firestore's rules limits.
  If a later group fails, the dialog lists which units were confirmed and keeps
  the rest selected for review. **×** closes a dialog before saving, but does
  not undo completed checkouts.
- The student sees whether an existing checkout or a pending pickup blocks
  another request in the same category, with instructions for what to do next.

## Demo on your PC

1. From this branch, run `npm.cmd --prefix firebase-demo ci`.
2. Stop the old emulator, then run
   `npx.cmd firebase-tools emulators:start --config firebase.demo.json --only auth,firestore --project demo-csun-lending`.
   Start with fresh emulator data, not an old emulator import.
3. In a second PowerShell in this same worktree:

   ```powershell
   $env:CSUN_FIRESTORE_EMULATOR_PORT = '8181'
   npm.cmd --prefix firebase-demo run seed
   flutter run -d chrome --web-port=7357 --dart-define=CSUN_DEMO_EMULATORS=true --dart-define=CSUN_FIRESTORE_EMULATOR_PORT=8181
   ```

   Use `DEMO.md` for test accounts and scenarios. For Firestore tests with the
   emulator running, set `$env:CSUN_TEST_FIRESTORE_PORT = '8181'` and run
   `npm.cmd --prefix firebase-demo test` in another terminal.

## Shared Firebase project (do this with your team, after the demo passes)

For operators with access to `comp585-project`: have a team-approved backup or
recovery plan and use a short maintenance window for lending. Old clients
cannot create reservations, loans, or waitlist entries once the new rules are
published. New clients won't create them until the migration has completed.
Profile features and returning/canceling existing items remain available.
Use a staging Firebase project first if your team has one.

1. Open a fresh PowerShell in the reviewed branch, with
   `FIRESTORE_EMULATOR_HOST` unset. Install Google Cloud CLI if you don't
   already have it, and authenticate this terminal using an approved account
   with Firestore access:

   ```powershell
   gcloud auth application-default login
   npm.cmd --prefix firebase-demo ci
   npm.cmd --prefix firebase-demo run migrate:categories -- --project=comp585-project
   ```

   The last command is **read-only**. It reports how many live records would
   be linked and how many waitlist entries would be forfeited under the new
   rule. If it flags duplicate open loans/holds, missing records, or more
   than 400 writes, stop. Resolve those records with the team rather than
   forcing the migration or marking equipment returned that is still out.

2. After a clean audit and with the team ready to switch, publish just the
   verified rules using a Firebase-authorized account (`firebase login`
   is separate from the Google Cloud CLI credentials above):

   ```powershell
   npx.cmd firebase-tools deploy --only firestore:rules --project comp585-project
   ```

3. Backfill existing active loans, pending pickups and waitlist entries, then
   enable lending in a single transaction:

   ```powershell
   npm.cmd --prefix firebase-demo run migrate:categories -- --project=comp585-project --apply --confirm-project=comp585-project
   ```

   Proceed only if the output says `"applied": true` or
   `"alreadyEnabled": true`. The script does not modify returned loan
   history, and won't apply partial changes if it reports conflicts. It
   removes only waitlist entries that the policy forfeits and empty old
   queue tickets. No Cloud Functions or special backend process is needed.

4. Run the regular app without emulator flags. To make a normal production
   web build instead, use `flutter build web --release`:

   ```powershell
   flutter pub get
   flutter run -d chrome --web-port=7357
   ```

   Teammates only need Flutter and a valid account in the shared project for a
   normal run. They do not start the emulators, run the demo seed, or run the
   migration on their own computers.

   Use a team-approved test account for the smoke test. Check that staff dark
   mode and the notification count persist after sign-in, an alert opens its
   item, and a current Camera loan blocks a second camera reservation and
   staff checkout. Return the test camera and verify the category is open.
