# Aaruush Crew

An app for the people who run Aaruush: volunteers, members, heads, project coordinators and organisers.

**[Download it for Android](https://tadipro250.github.io/aaruush-crew/)**. One file for every phone with Android 7 or later, and the page shows how to install it. You need a join code from your team to sign in. There is no iPhone version to download yet.

<p>
  <img src="docs/today.webp" width="250" alt="Today: a countdown to the next meeting, what to bring and the week ahead">
  <img src="docs/meeting.webp" width="250" alt="A meeting: time and place, things to bring and the agenda">
  <img src="docs/pass.webp" width="250" alt="An overnight pass, with each approval so far">
</p>

- **Today**: one page for the person holding the phone. What is next and how long until it starts, what to bring, their week, tasks and passes
- **Meetings**: online or offline, with an agenda, what to bring, a joining link or venue, and who is going
- **Countdown**: a time bar in the phone's notifications before each meeting, with the place and what is still to be packed
- **Tasks**: heads and above assign them, whoever has the task marks it done
- **Team chat**: live, one per team, with unread counts
- **Late permits, overnight passes and OD**: apply in the app and follow the approval step by step
- **Teams**: domains, committees, Team Envision and its divisions, and a crew for any event

The public [Aaruush Connect](https://aaruush.org) app is for fest participants. This one is only for the team. It is one Flutter codebase for Android and iPhone, with Supabase behind it.

## Who can do what

| | Volunteer | Member | Head | Project coordinator | Organiser |
|---|:-:|:-:|:-:|:-:|:-:|
| See meetings, chat, tasks; apply for passes and OD | ✓ | ✓ | ✓ | ✓ | ✓ |
| Schedule meetings, assign tasks, create event crews | | | ✓ | ✓ | ✓ |
| Add people | | | below head | below coordinator | anyone |
| Approve passes and OD | | | first step | first step | first two steps |
| Create divisions | | | | | ✓ |

- Heads and above keep their role in every sub-team. People in a division also see the parent team. People in an event crew see only that crew.
- Approvers (QA head, QA organiser, secretary, faculty coordinator) and admins are set by an admin in You, "Approvers".
- These rules live in the database (`supabase/migrations`), so a modified app can't get around them.

## Accounts

There is no open sign-up. Someone above you adds your name and email, and the app gives them a one-time code to pass on. "Copy code" copies the code alone; "Share as a message" sends it with instructions. You enter it with your email and choose a password. The code lasts 14 days. Until it is used, the person is listed under "Waiting to join", where the code can be replaced or cancelled.

Someone who already has a login needs no code: they are added at once and told. Forgotten passwords work with a one-day reset code. No email service is needed.

## Reminders

The person picks how long before a meeting they want to know: 10, 15 or 30 minutes, 1 hour, or never. Saying "Can't make it" also stops the reminder.

| | Android | iPhone |
|---|---|---|
| Before a meeting | A live countdown with a time bar, the place, what to bring, and a Join button. Also in the status bar on Android 16 and later | A notification at the chosen time, and one when it starts |
| Something new while the app is closed | Checked about every 15 minutes | Checked when iOS allows, often less |
| Works with the app closed | Yes | Yes |

The phone does this by itself (`Countdown.kt` and `Phone.swift`), from what the app last handed it. The background check uses a key that can only read that person's news, never their login. Signing out or changing the password stops it.

- An iPhone app can only start a live countdown from a closed state through Apple's push service, which needs the paid developer account.
- Samsung puts apps that are rarely opened to sleep, which delays the checks. Settings, Battery, Background usage limits, "Never sleeping apps" prevents it.
- For Google Play, the exact alarm permission (`USE_EXACT_ALARM`) has to be declared as "calendar or alarm" use.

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

To see the app with made-up data and no database: `flutter run -t test/demo_app.dart --dart-define=STARTS=9`, where 9 is the minutes until the next meeting.

On an Android device or emulator, run `adb reverse tcp:57321 tcp:57321` first. Sign in as `organiser@demo.local`, `head@demo.local`, `member@demo.local`, `volunteer@demo.local` or `faculty@demo.local`. `supabase stop` shuts the database down and keeps its data; `supabase db reset` wipes it.

If `env/local.json` stops working, copy `PUBLISHABLE_KEY` from `supabase status -o env` into it.

## Tests

```bash
flutter test                      # everyday use, on made-up data. Seconds, needs nothing running
flutter test test/shots.dart      # every screen, dark and light, as pictures in build/shots
python3 tests/backend_test.py     # permissions and approval rules, through the real API
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart \
  -d <device> --dart-define-from-file=env/local.json   # drives the app; screenshots go to build/shots
python3 tests/closed_app.py       # Android: countdowns and news with the app closed, and silence after signing out
```

The last three need the local database running. Give the backend test a fresh one (`supabase db reset`); the other two need the demo data, and the last one a debug build signed in as `member@demo.local`. Run one device at a time: a simulator, an emulator and Docker together will max out a laptop.

## The look

The Aaruush mark is a rising sun, so colour means time of day. The horizon on Today runs from midnight to midnight with the sun at the present; on a meeting it is the wait until the start. Every colour of a meeting or pass comes from `Grade.at(time)` in `lib/brand.dart`.

- `tool/art.sh` draws the launcher icons, launch screens and status bar icon from the same painter
- `tool/icons.py` builds the icon font and `lib/icons.dart` from the Lucide icons it lists
- Times are always written as 5:00 PM, in the app, the notifications and the database texts

## The online version

It runs on the Supabase project `aaruush-crew` (Mumbai, free plan).

- **Database changes**: add a file in `supabase/migrations`, then `supabase db push`. Never edit a migration that has already been pushed.
- **Login settings**: edit `supabase/config.toml`, then `supabase config push`. Say yes to auth and no to storage. Email confirmation must stay off, because the join code already proves who someone is.
- **First admin**: `python3 supabase/first_admin.py you@example.com "Your Name"` prints a join code.
- **Free plan limits**: 200 people connected at once, and it pauses after about a week of little use. Resume it from the dashboard.

`env/prod.json` holds the online `SUPABASE_URL` and publishable `SUPABASE_KEY`. It is not in git. Never put the secret key in the app.

### Release builds

- **Android**: raise `version` in `pubspec.yaml`, commit and push, then run `tool/release.sh "What changed"`. It builds one file for 64-bit and older 32-bit phones, looks inside it for anything private, and publishes it. The [download page](https://tadipro250.github.io/aaruush-crew/) (`docs/index.html`) always gives the newest one.
- **The signing key** is in `~/.aaruush-crew-release`, with a copy of its passwords in `android/key.properties`. **Back that folder up**: without it, nobody can update the app they already have.
- **From 2027, Android will ask for a registered developer** before it installs an app the usual way, also from outside the Play Store. [Registering](https://developer.android.com/developer-verification) is free for up to 50 phones, or $25 once for any number.
- **iPhone**: needs a paid Apple Developer account. Set the team in Xcode, then `flutter build ipa --dart-define-from-file=env/prod.json` and share it through TestFlight.

## Not built yet

- Instant push notifications with the app closed. They need Firebase, and the Apple account for iPhone. Until then news arrives with the next background check.
- A link to the LP App. An approval here does not reach the warden, so it isn't a valid hostel pass until that is connected.
- Attendance, and deleting your account in the app, which the App Store requires.

## Credits

The Aaruush name and logo belong to Aaruush, SRM Institute of Science and Technology. Montserrat and the Lucide icons come with their licences in `assets/fonts/LICENSES.txt`.
