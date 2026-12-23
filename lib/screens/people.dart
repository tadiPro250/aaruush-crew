import 'package:flutter/material.dart';

import '../config.dart';
import '../icons.dart';
import '../models.dart';
import '../session.dart';
import '../theme.dart';
import '../ui.dart';

/// What to send someone along with their code.
String inviteText(String email) =>
    'Your Aaruush Crew join code is {code}\n\nGet the app: $downloadPage\n\nThen tap "I have a join code" and use $email. The code works once and lasts 14 days.';

class PeopleView extends StatefulWidget {
  const PeopleView(this.team, {super.key});
  final Team team;
  @override
  State<PeopleView> createState() => PeopleViewState();
}

class PeopleViewState extends State<PeopleView> {
  final _loaded = GlobalKey<LoadedState>();
  void reload() => _loaded.currentState?.reload();

  void manage(Person p) {
    final t = widget.team;
    actions(p.name, detail: p.role.label, [
      for (final r in t.role.grantable.where((r) => r != p.role).toList().reversed)
        Line('Make ${r.label.toLowerCase()}', icon: Ic.shieldCheck, onTap: () async {
          close();
          await attempt(() => session.setRole(t.id, p.id, r), done: '${p.name} is now ${_a(r.label.toLowerCase())}');
          reload();
        }),
      Line('Give a password reset code', icon: Ic.keyRound, onTap: () async {
        close();
        await attempt(refresh: false, () async {
          final code = await session.resetCode(p.id);
          showCode(
              title: 'Reset code for ${p.name}',
              code: code,
              note: 'It works once and lasts one day.',
              message: 'Your Aaruush Crew reset code is {code}\n\nOpen the app, tap "Forgot password", and enter it with your email and a new password. It works once and lasts one day.');
        });
      }),
      Line('Remove from ${t.name}', icon: Ic.userRound, color: context.tones.bad, onTap: () async {
        close();
        if (await confirm('Remove ${p.name}?', 'Remove', detail: 'They lose the chat, meetings and tasks of ${t.name}. Their login keeps working for their other teams.')) {
          await attempt(() => session.removeMember(t.id, p.id), done: '${p.name} was removed');
          reload();
        }
      }),
    ]);
  }

  static String _a(String s) => '${'aeiou'.contains(s[0]) ? 'an' : 'a'} $s';

  @override
  Widget build(BuildContext context) => Loaded<(List<Person>, List<Invite>)>(
        key: _loaded,
        load: () async => (await session.people(widget.team.id), widget.team.role.leads ? await session.invites(widget.team.id) : <Invite>[]),
        waiting: const Body(refresh: false, children: [SizedBox(height: 12), Skeleton(rows: 6)]),
        builder: (context, d) {
          final (people, invites) = d;
          final mine = widget.team.role;
          return RefreshIndicator(
            onRefresh: () async => reload(),
            child: Body(refresh: false, bottom: 110, children: [
              if (people.isEmpty && invites.isEmpty) const Empty('Nobody here yet.', icon: Ic.usersRound),
              for (final role in Role.values.reversed)
                if (people.any((p) => p.role == role)) ...[
                  Heading(people.where((p) => p.role == role).length == 1 ? role.label : '${role.label}s', top: 14, trailing: Muted('${people.where((p) => p.role == role).length}')),
                  Group(children: [
                    for (final p in people.where((p) => p.role == role))
                      Builder(builder: (context) {
                        final can = p.direct && p.id != session.me && mine.leads && (mine == Role.organiser || mine.index > p.role.index);
                        return Line(p.id == session.me ? '${p.name} (you)' : p.name,
                            leading: Avatar(p.name, size: 36),
                            onTap: can ? () => manage(p) : null,
                            trailing: can ? Icon(Ic.ellipsis, size: 19, color: context.colors.outline, semanticLabel: 'Manage ${p.name}') : null);
                      }),
                  ]),
                ],
              WaitingToJoin(invites, reload),
            ]),
          );
        },
      );
}

/// People who have a code but have not used it.
class WaitingToJoin extends StatelessWidget {
  const WaitingToJoin(this.invites, this.changed, {super.key});
  final List<Invite> invites;
  final VoidCallback changed;

  void manage(BuildContext context, Invite i) => actions(i.name, detail: '${i.email}\nThe code runs out ${inline(fmtDay(i.expires))}.', [
        Line('Make a new code', icon: Ic.refreshCw, detail: 'The old one stops working', onTap: () async {
          close();
          await attempt(refresh: false, () async {
            final code = await session.newInviteCode(i.id);
            showCode(title: 'Join code for ${i.name}', code: code, note: 'For ${i.email}. It works once and lasts 14 days.', message: inviteText(i.email));
          });
          changed();
        }),
        Line('Cancel the invite', icon: Ic.ban, color: context.tones.bad, onTap: () async {
          close();
          await attempt(refresh: false, () => session.cancelInvite(i.id), done: 'Invite cancelled');
          changed();
        }),
      ]);

  @override
  Widget build(BuildContext context) => invites.isEmpty
      ? const SizedBox.shrink()
      : Column(children: [
          const Heading('Waiting to join'),
          Group(children: [
            for (final i in invites)
              Line(i.name,
                  leading: Opacity(opacity: .55, child: Avatar(i.name, size: 36)),
                  detail: '${i.role?.label ?? i.office!.label}, ${i.expires.isAfter(clock()) ? 'has a code' : 'code expired'}',
                  onTap: () => manage(context, i),
                  trailing: Icon(Ic.ellipsis, size: 19, color: context.colors.outline, semanticLabel: 'Manage invite for ${i.name}')),
          ]),
        ]);
}

/// Admins only: who signs off passes and OD.
class ApproversScreen extends StatefulWidget {
  const ApproversScreen({super.key});
  @override
  State<ApproversScreen> createState() => _ApproversScreenState();
}

class _ApproversScreenState extends State<ApproversScreen> {
  final _loaded = GlobalKey<LoadedState>();
  void reload() => _loaded.currentState?.reload();

  @override
  Widget build(BuildContext context) => Screen(
        title: 'Approvers',
        action: ActionButton('Add an approver', () async {
          await open(const AddPersonScreen());
          reload();
        }, icon: Ic.userRoundPlus),
        child: Loaded<(List<OfficeHolder>, List<Invite>)>(
          key: _loaded,
          load: () async => (await session.officeHolders(), await session.invites(null)),
          waiting: const Body(refresh: false, children: [Skeleton(rows: 5)]),
          builder: (context, d) {
            final (holders, invites) = d;
            return Body(refresh: false, children: [
              const Muted('They sign off passes and OD for every team. Heads and organisers do it for their own.', style: T.body),
              for (final o in Office.values) ...[
                Heading(o.label, top: 22),
                if (holders.every((h) => h.office != o)) Empty('Nobody yet.', icon: Ic.stamp),
                Group(children: [
                  for (final h in holders.where((h) => h.office == o))
                    Line(h.id == session.me ? '${h.name} (you)' : h.name,
                        leading: Avatar(h.name, size: 36),
                        trailing: h.id == session.me && o == Office.admin
                            ? null
                            : IconButton(
                                tooltip: 'Remove ${h.name} as ${o.label}',
                                icon: Icon(Ic.x, size: 18, color: context.colors.outline),
                                onPressed: () async {
                                  if (await confirm('Remove ${h.name} as ${o.label}?', 'Remove', detail: 'Requests waiting for this step need someone else in the role.')) {
                                    await attempt(() => session.removeOffice(h.id, o));
                                    reload();
                                  }
                                })),
                ]),
              ],
              WaitingToJoin(invites, reload),
            ]);
          },
        ),
      );
}

/// Adds someone to a team, or (admins, no team) gives someone an approval office.
class AddPersonScreen extends StatefulWidget {
  const AddPersonScreen({super.key, this.team});
  final Team? team;
  @override
  State<AddPersonScreen> createState() => _AddPersonScreenState();
}

class _AddPersonScreenState extends State<AddPersonScreen> {
  final name = TextEditingController(), email = TextEditingController();
  Role role = Role.volunteer;
  Office office = Office.qa_head;

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final who = name.text.trim(), mail = email.text.trim();
    if (who.isEmpty) return say('Enter their name.', icon: Ic.circleAlert);
    if (!mail.contains('@')) return say('Enter their email address.', icon: Ic.circleAlert);
    FocusManager.instance.primaryFocus?.unfocus();
    String? code;
    if (!await attempt(refresh: false, () async {
      code = await session.addPerson(mail, who, teamId: widget.team?.id, role: widget.team == null ? null : role, office: widget.team == null ? office : null);
    })) {
      return;
    }
    name.clear();
    email.clear();
    if (code == null) return say('$who has been added', detail: 'They already have a login, so no code is needed.', icon: Ic.check);
    await showCode(title: 'Join code for $who', code: code!, note: 'For $mail. It works once and lasts 14 days.', message: inviteText(mail));
  }

  @override
  Widget build(BuildContext context) => Screen(
        title: widget.team == null ? 'Add an approver' : 'Add person',
        action: ActionButton('Get join code', save),
        child: Body(refresh: false, children: [
          Muted(widget.team == null ? 'Approvers sign off passes and OD for every team.' : 'To ${widget.team!.name}', style: T.body),
          Labelled('Name', Input(name, caps: TextCapitalization.words, max: 80)),
          Labelled('Email', hint: 'They sign in with this.', Input(email, keyboard: TextInputType.emailAddress, correct: false, last: true)),
          Labelled(
              'Role',
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (widget.team == null)
                  for (final o in Office.values) Pill(o.label, on: o == office, onTap: () => setState(() => office = o))
                else
                  for (final r in widget.team!.role.grantable) Pill(r.label, on: r == role, onTap: () => setState(() => role = r)),
              ])),
        ]),
      );
}
