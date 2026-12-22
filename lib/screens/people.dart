import 'package:flutter/material.dart' hide Page;
import 'package:get/get.dart';

import '../models.dart';
import '../session.dart';
import '../ui.dart';

class PeopleView extends StatefulWidget {
  const PeopleView(this.team, {super.key});
  final Team team;
  @override
  State<PeopleView> createState() => _PeopleViewState();
}

class _PeopleViewState extends State<PeopleView> {
  late Future<List<Person>> people = session.people(widget.team.id);
  void reload() => setState(() => people = session.people(widget.team.id));

  void manage(Person p) {
    final t = widget.team;
    Get.bottomSheet(
      SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 12), children: [
          ListTile(title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)), subtitle: Text(p.role.label)),
          for (final r in t.role.grantable.where((r) => r != p.role))
            ListTile(
                title: Text('Make ${r.label.toLowerCase()}'),
                onTap: () async {
                  Get.back();
                  await attempt(() => db.rpc('set_role', params: {'p_team': t.id, 'p_target': p.id, 'p_role': r.name}));
                  if (mounted) reload();
                }),
          ListTile(
              title: const Text('Give a password reset code'),
              onTap: () async {
                Get.back();
                await attempt(refresh: false, () async {
                  final code = await db.rpc('issue_reset', params: {'p_target': p.id}) as String;
                  showCode('Reset code', p.name, code, 'Open the app, tap Forgot password, and enter this code. It works once and lasts one day.');
                });
              }),
          ListTile(
              title: Text('Remove from ${t.name}'),
              onTap: () async {
                Get.back();
                if (await confirm('Remove ${p.name} from ${t.name}?', 'Remove')) {
                  await attempt(() => db.rpc('remove_member', params: {'p_team': t.id, 'p_target': p.id}));
                  if (mounted) reload();
                }
              }),
        ]),
      ),
      backgroundColor: Theme.of(context).colorScheme.surface,
      isScrollControlled: true,
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: people,
        builder: (_, s) {
          if (s.hasError) return Center(child: TextButton(onPressed: reload, child: Text('${friendly(s.error!)} Tap to retry.')));
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final mine = widget.team.role;
          return Page(refresh: false, children: [
            if (s.data!.isEmpty) const Empty('Nobody here yet.'),
            for (final role in Role.values.reversed)
              if (s.data!.any((p) => p.role == role)) ...[
                Heading(role.label),
                for (final p in s.data!.where((p) => p.role == role))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(p.id == session.me ? '${p.name} (you)' : p.name),
                    trailing: p.direct && p.id != session.me && mine.leads && (mine == Role.organiser || mine.index > p.role.index)
                        ? IconButton(tooltip: 'Manage ${p.name}', icon: const Icon(Icons.more_vert), onPressed: () => manage(p))
                        : null,
                  ),
              ],
          ]);
        },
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

  Future<void> save() => attempt(refresh: false, () async {
        final who = name.text.trim();
        final code = await db.rpc('add_person', params: {
          'p_email': email.text,
          'p_name': who,
          'p_team': widget.team?.id,
          'p_role': widget.team == null ? null : role.name,
          'p_office': widget.team == null ? office.name : null,
        }) as String?;
        if (code == null) {
          say('They already have a login, so they were added straight away.');
        } else {
          await showCode('Join code', who, code, 'Install Aaruush Crew, tap "I have a join code", and use ${email.text.trim()}. It works once and lasts 14 days.');
        }
        name.clear();
        email.clear();
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.team == null ? 'Add an approver' : 'Add person')),
        body: Page(refresh: false, children: [
          Muted(widget.team?.name ?? 'Approvers sign off passes and OD for every team.'),
          Labelled('Name', TextField(controller: name, textCapitalization: TextCapitalization.words)),
          Labelled('Email', TextField(controller: email, keyboardType: TextInputType.emailAddress, autocorrect: false)),
          Labelled(
              'Role',
              widget.team == null
                  ? DropdownButtonFormField<Office>(
                      initialValue: office,
                      items: [for (final o in Office.values) DropdownMenuItem(value: o, child: Text(o.label))],
                      onChanged: (v) => office = v!)
                  : DropdownButtonFormField<Role>(
                      initialValue: role,
                      items: [for (final r in widget.team!.role.grantable) DropdownMenuItem(value: r, child: Text(r.label))],
                      onChanged: (v) => role = v!)),
          const SizedBox(height: 28),
          ActionButton('Get join code', save),
        ]),
      );
}
