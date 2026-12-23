import 'package:flutter/material.dart';
import 'package:get/get.dart' show Obx;

import '../icons.dart';
import '../models.dart';
import '../phone.dart';
import '../session.dart';
import '../theme.dart';
import '../ui.dart';
import 'people.dart';

class ProfileTab extends StatelessWidget {
  const ProfileTab({super.key});

  Future<void> _code() async {
    final code = await ask('Enter a join code', 'Join', detail: 'For when another team or role gives you a code for ${session.details['email']}.', hint: 'ABCD-EFGH', code: true);
    if (code != null) await attempt(() => session.redeemCode(code), done: "You're in. Your teams are up to date.");
  }

  @override
  Widget build(BuildContext context) => Obx(() {
        final d = session.details, c = context.colors, own = session.teams.where((t) => t.direct).toList();
        Line detail(String label, String key, IconData icon) {
          final v = (d[key] ?? '') as String;
          return Line(v.isEmpty ? 'Add your ${label.toLowerCase()}' : v, icon: icon, detail: label, onTap: () => open(const DetailsForm()), trailing: const SizedBox.shrink());
        }

        return TabPage('You', children: [
          Row(children: [
            Avatar(session.name.value, size: 64),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(session.name.value, style: T.heading.copyWith(fontSize: 21)),
                Muted(d['email'] ?? '', lines: 1),
              ]),
            ),
          ]),
          Heading('Your details', action: 'Edit', onAction: () => open(const DetailsForm())),
          Group(children: [
            detail('Registration number', 'reg_no', Ic.hash),
            detail('Phone', 'phone', Ic.phone),
            detail('Hostel', 'hostel', Ic.building2),
            detail('Room', 'room', Ic.doorOpen),
          ]),
          const Padding(padding: EdgeInsets.fromLTRB(4, 10, 4, 0), child: Muted('Passes and OD fill themselves in with these. Only you and your approvers see them.')),
          const Heading('Your roles'),
          Group(children: [
            for (final o in session.offices) Line(o.label, icon: Ic.stamp, detail: 'Across all teams'),
            for (final t in own) Line(t.name, icon: TeamMark.icons[t.kind], detail: t.role.label),
            Line('Enter a join code', icon: Ic.keyRound, onTap: _code),
            if (session.isAdmin) Line('Approvers', icon: Ic.shieldCheck, detail: 'Who signs off passes and OD', onTap: () => open(const ApproversScreen())),
          ]),
          const Heading('Meeting reminders'),
          Segments<int>(options: Session.leads, value: session.lead.value, onChanged: session.setLead),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: session.access.value == 'granted'
                ? Muted(session.lead.value == 0
                    ? 'Your phone stays quiet before meetings.'
                    : 'Your phone ${Phone.countsDown ? 'starts counting down' : 'reminds you'} ${fmtSpan(Duration(minutes: session.lead.value)).replaceFirst(' h', ' hour')} before each meeting, with what to bring.')
                : Row(children: [
                    const Expanded(child: Muted('Notifications are off for this app, so nothing will show.')),
                    TextButton(onPressed: session.turnOnNotifications, child: Text(session.access.value == 'denied' ? 'Open settings' : 'Turn on')),
                  ]),
          ),
          const Heading('Appearance'),
          Segments<ThemeMode>(
              options: const {ThemeMode.system: 'Like my phone', ThemeMode.light: 'Light', ThemeMode.dark: 'Dark'}, value: session.look.value, onChanged: session.setLook),
          const SizedBox(height: 30),
          ActionButton('Sign out', () async {
            if (await confirm('Sign out?', 'Sign out', detail: 'Reminders on this phone stop until you sign in again.', no: 'Stay signed in')) await attempt(session.signOut, refresh: false);
          }, icon: Ic.logOut, tonal: true),
          const SizedBox(height: 18),
          FutureBuilder(
              future: Phone.version(), builder: (_, s) => Muted('Aaruush Crew ${s.data ?? ''}'.trim(), align: TextAlign.center, style: T.tiny.copyWith(color: c.outline))),
        ]);
      });
}

class DetailsForm extends StatefulWidget {
  const DetailsForm({super.key});
  @override
  State<DetailsForm> createState() => _DetailsFormState();
}

class _DetailsFormState extends State<DetailsForm> {
  final name = TextEditingController(text: session.name.value);
  late final c = {for (final f in ['reg_no', 'phone', 'hostel', 'room']) f: TextEditingController(text: session.details[f] ?? '')};

  @override
  void dispose() {
    for (final x in [name, ...c.values]) {
      x.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (name.text.trim().isEmpty) return say('Enter your name.', icon: Ic.circleAlert);
    final Json row = {for (final e in c.entries) e.key: e.value.text.trim()};
    if (await attempt(() => session.saveDetails(name.text.trim(), row))) {
      close();
      say('Details saved', icon: Ic.check);
    }
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Your details',
        action: ActionButton('Save', save),
        child: Body(refresh: false, children: [
          Labelled('Name', Input(name, max: 80, caps: TextCapitalization.words)),
          Labelled('Registration number', Input(c['reg_no']!, caps: TextCapitalization.characters, correct: false, max: 40)),
          Labelled('Phone', Input(c['phone']!, keyboard: TextInputType.phone, max: 20)),
          Labelled('Hostel', Input(c['hostel']!, caps: TextCapitalization.words, max: 60)),
          Labelled('Room', Input(c['room']!, caps: TextCapitalization.characters, max: 20, last: true)),
        ]),
      );
}
