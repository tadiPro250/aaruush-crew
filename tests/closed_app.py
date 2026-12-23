"""What an Android phone shows while the app is closed and someone else changes things.
Needs the local database with demo data, and one emulator with the debug app installed, notifications allowed and
member@demo.local signed in. Signs that person out at the end. Takes about a minute."""
import re, subprocess, sys, time
from datetime import datetime, timedelta, timezone
from api import User, sql

APP = 'org.aaruush.crew'
bad = 0
# By name, because adb's own -e also picks a real phone that is connected over Wi-Fi.
EMULATOR = next((l.split()[0] for l in subprocess.run(['adb', 'devices'], capture_output=True, text=True).stdout.splitlines()
                 if re.match(r'emulator-\d+\s+device$', l)), None) or sys.exit('Start an emulator first')


def sh(*a):
    return subprocess.run(['adb', '-s', EMULATOR, 'shell', *a], capture_output=True, text=True).stdout


def shade():
    """(kind, title, small text beside it, text, bundle) of every notification from the app"""
    out = []
    for n in sh('dumpsys', 'notification', '--noredact').split('NotificationRecord(')[1:]:
        kind = re.search(r'tag=(\S+)', n)[1]
        if f'pkg={APP}' in n.split('\n')[0] and kind in ('countdown', 'news'):
            field = lambda k: (re.search(rf'android\.{k}=(?:String|SpannableString|CharSequence)? ?\((.*)\)', n) or [None, ''])[1]
            out.append((kind, field('title'), field('subText'), field('text'), re.search(r'groupKey=(\S+)', n)[1]))
    return out


def until(f, seconds=12):
    end = time.time() + seconds
    while time.time() < end and not f(shade()):
        time.sleep(.4)
    return shade()


def check(what, ok, seen=''):
    global bad
    print(('ok   ' if ok else 'FAIL ') + what + ('' if ok else f'   saw: {seen}'), flush=True)
    bad += not ok


def tap(want):
    for _ in range(6):
        sh('uiautomator', 'dump', '/sdcard/w.xml')
        hits = []
        for n in re.findall(r'<node [^>]*>', sh('cat', '/sdcard/w.xml')):
            get = lambda k: re.search(rf' {k}="([^"]*)"', n)[1]
            if want in (get('text'), get('content-desc')):
                hits.append(list(map(int, re.findall(r'\d+', get('bounds')))))
        if hits:
            x1, y1, x2, y2 = hits[-1]
            sh('input', 'tap', str((x1 + x2) // 2), str((y1 + y2) // 2))
            return time.sleep(1.2)
        sh('input', 'swipe', '540', '1700', '540', '700', '250')
        time.sleep(.6)
    sys.exit(f'"{want}" is not on the screen')


soon = lambda minutes: (datetime.now(timezone.utc) + timedelta(minutes=minutes)).isoformat()
ask = lambda: sh('cmd', 'jobscheduler', 'run', '-f', APP, '1')  # the 15 minute check, now
start = lambda: (sh('am', 'start', '-n', f'{APP}/org.aaruush.aaruush_crew.MainActivity'), time.sleep(6))
kept = lambda: sh('run-as', APP, 'cat', 'shared_prefs/crew.xml')
alarms = lambda: len(re.findall(r'Alarm\{[^}]*' + re.escape(APP) + r'\}', sh('dumpsys', 'alarm')))  # still to come, not the history
phones = lambda: int(sql('select count(*) from public.devices'))
counting = lambda r, title: next((x for x in r if x[0] == 'countdown' and x[1] == title), None)
told = lambda r, title: any(x[0] == 'news' and x[1] == title for x in r)

head = User('head@demo.local')
team = next(t['id'] for t in head.get('teams?select=id,name') if t['name'].startswith('Embedded'))
sh('input', 'keyevent', 'HOME')
for _ in range(20):
    time.sleep(1)
    sh('am', 'kill', APP)
    if not sh('pidof', APP).strip():
        break
else:
    sys.exit('The app would not close, so nothing below would prove anything')

m = head.post('meetings', team_id=team, title='Battery swap', online=False, place='Lab 3', starts_at=soon(20), ends_at=soon(50), prerequisites=['Charger', 'Spare cells'])
change = lambda **row: (head.patch(f'meetings?id=eq.{m["id"]}', **row), ask())
ask()
r = until(lambda r: counting(r, 'Battery swap'))
check('a new meeting is announced', told(r, 'New meeting: Battery swap'), r)
c = counting(r, 'Battery swap')
check('it counts down with the place and what to bring', c and c[2].endswith(', Lab 3') and c[3] == 'Bring: Charger, Spare cells', r)

change(place='Mini Hall 2')
r = until(lambda r: (counting(r, 'Battery swap') or ' ' * 3)[2].endswith('Mini Hall 2'))
check('a new venue reaches the countdown and is announced', (counting(r, 'Battery swap') or ' ' * 3)[2].endswith('Mini Hall 2') and told(r, 'Meeting changed: Battery swap'), r)
c = counting(r, 'Battery swap')
check('it is not folded into a bundle with the news', c and c[4] not in [x[4] for x in r if x[0] == 'news'], r)
change(starts_at=soon(300), ends_at=soon(330))
r = until(lambda r: not counting(r, 'Battery swap'))
check('moved to later, the countdown goes away', not counting(r, 'Battery swap'), r)
change(starts_at=soon(15), ends_at=soon(45))
r = until(lambda r: counting(r, 'Battery swap'))
check('moved back, it returns', counting(r, 'Battery swap') and alarms(), (r, alarms()))
change(cancelled=True)
r = until(lambda r: told(r, 'Cancelled: Battery swap') and not counting(r, 'Battery swap'))
check('cancelled, it says so and stops counting', told(r, 'Cancelled: Battery swap') and not counting(r, 'Battery swap'), r)
before = sum(x[0] == 'news' for x in r)
ask()
time.sleep(3)
check('nothing is announced twice', sum(x[0] == 'news' for x in shade()) == before, shade())

sql('delete from public.devices')  # what a new password does
ask()
until(lambda r: not r)
time.sleep(1.5)
check('a phone the server no longer knows falls silent', shade() == [] and '<map />' in kept() and alarms() == 0, (shade(), alarms()))
start()
check('opening the app brings its reminders back', phones() == 1 and 'starts' in kept(), phones())
tap('You')
tap('Sign out')
tap('Sign out')
time.sleep(2.5)
check('signing out leaves nothing behind', phones() == 0 and shade() == [] and '<map />' in kept() and alarms() == 0, (phones(), shade(), alarms()))
sys.exit(bad > 0)
