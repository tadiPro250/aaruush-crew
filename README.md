# Aaruush Crew

An app for the people who run Aaruush: volunteers, members, heads, project coordinators and organisers. One Flutter codebase for Android and iPhone, with Supabase behind it.

- **Meetings**: online or offline, with an agenda, a joining link or venue, and who is going
- **Tasks**: heads and above assign them, whoever has the task marks it done
- **Team chat**: live, one per team, with unread counts
- **Late permits, overnight passes and OD**: apply in the app and follow the approval step by step
- **Teams**: domains, committees, Team Envision and its divisions, and a crew for any event

The public [Aaruush Connect](https://aaruush.org) app is for fest participants. This one is only for the team.

## Who can do what

| | Volunteer | Member | Head | Project coordinator | Organiser |
|---|:-:|:-:|:-:|:-:|:-:|
| See meetings, chat, tasks; apply for passes and OD | ✓ | ✓ | ✓ | ✓ | ✓ |
| Schedule meetings, assign tasks, create event crews | | | ✓ | ✓ | ✓ |
| Add people | | | below head | below coordinator | anyone |
| Approve passes and OD | | | first step | first step | first two steps |
| Create divisions | | | | | ✓ |

- Heads and above keep their role in every sub-team. People in a division also see the parent team. People in an event crew see only that crew.
- Approvers (QA head, QA organiser, secretary, faculty coordinator) and admins are set by an admin in Profile, "Add an approver".
- These rules live in the database (`supabase/migrations`), so a modified app can't get around them.

## Accounts

There is no open sign-up. Someone above you adds your name and email, and the app gives them a one-time code to pass on. You enter it with your email and choose a password. Forgotten passwords work the same way with a one-day reset code. No email service is needed.

## Approval steps

| Request | Steps |
|---|---|
| Late permit, overnight pass | Head, Organiser, QA head, QA organiser, Secretary, Faculty |
| OD | Head, Organiser, Faculty |

The pass steps follow Team Envision's LP App. **The OD steps are a guess and need confirming.** Both are rows in the `flow_steps` table, so changing them needs no app update.

## Run it on your computer

Needs Flutter, Docker and the Supabase CLI.

```bash
supabase start -x studio,imgproxy,edge-runtime,logflare,vector,storage-api,postgres-meta,mailpit
python3 tests/demo_data.py        # made-up people, all with password123
flutter run --dart-define-from-file=env/local.json
```

On an Android device or emulator, run `adb reverse tcp:57321 tcp:57321` first. Sign in as `organiser@demo.local`, `head@demo.local`, `member@demo.local`, `volunteer@demo.local` or `faculty@demo.local`. `supabase stop` shuts the database down and keeps its data; `supabase db reset` wipes it.

If `env/local.json` stops working, copy `PUBLISHABLE_KEY` from `supabase status -o env` into it.

## Tests

```bash
python3 tests/backend_test.py     # permissions and approval rules, through the real API
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart \
  -d <device> --dart-define-from-file=env/local.json   # drives the app; screenshots go to build/shots
```

Both need the local database running. The second also needs the demo data. Run one device at a time: a simulator, an emulator and Docker together will max out a laptop.

## Put it online

1. Create a Supabase project, then `supabase link --project-ref <ref>` and `supabase db push`.
2. In the dashboard under Authentication, keep sign-ups on, turn **Confirm email off**, and set the minimum password length to 8. The join code already proves who someone is.
3. Edit the name and email in `supabase/first_admin.sql` and run it once in the SQL editor. It prints the first admin's join code.
4. Create `env/prod.json` with the project's `SUPABASE_URL` and publishable key as `SUPABASE_KEY`. Never put the secret key in the app.
5. Android: create a signing key and replace the debug signing in `android/app/build.gradle.kts`, then `flutter build apk --release --dart-define-from-file=env/prod.json`.
6. iPhone: needs a paid Apple Developer account. Set the team in Xcode, then `flutter build ipa --dart-define-from-file=env/prod.json` and share through TestFlight.

## Not built yet

- Push notifications when the app is closed (needs Firebase, and the Apple account for iPhone). For now they show inside the app.
- A link to the LP App. An approval here does not reach the warden, so it isn't a valid hostel pass until that is connected.
- Editing your own name, attendance, and deleting your account in the app, which the App Store requires.
