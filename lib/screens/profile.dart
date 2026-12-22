import 'package:flutter/material.dart' hide Page;
import 'package:get/get.dart';

import '../models.dart';
import '../session.dart';
import '../ui.dart';
import 'people.dart';

class ProfileTab extends StatelessWidget {
  const ProfileTab({super.key});
  @override
  Widget build(BuildContext context) => Obx(() {
        final d = session.details;
        Widget row(String label, String? v) => ListTile(
            contentPadding: EdgeInsets.zero, title: Text(label), trailing: Text(v == null || v.isEmpty ? 'Not set' : v));
        return Scaffold(
          appBar: AppBar(title: const Text('Profile')),
          body: Page(children: [
            Text(session.name.value, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
            Muted(d['email'] ?? ''),
            Heading('Your details', trailing: TextButton(onPressed: () => Get.to(() => const DetailsForm()), child: const Text('Edit'))),
            const Muted('Used to fill in passes and OD. Only you and your approvers see them.'),
            row('Registration number', d['reg_no']),
            row('Phone', d['phone']),
            row('Hostel', d['hostel']),
            row('Room', d['room']),
            const Heading('Your roles'),
            for (final o in session.offices) row(o.label, 'All teams'),
            for (final t in session.teams.where((t) => t.direct)) row(t.name, t.role.label),
            const SizedBox(height: 24),
            if (session.isAdmin)
              Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ActionButton('Add an approver', () async => Get.to(() => const AddPersonScreen()))),
            ActionButton('Sign out', () => attempt(db.auth.signOut, refresh: false), tonal: true),
          ]),
        );
      });
}

class DetailsForm extends StatefulWidget {
  const DetailsForm({super.key});
  @override
  State<DetailsForm> createState() => _DetailsFormState();
}

class _DetailsFormState extends State<DetailsForm> {
  static const fields = {'reg_no': 'Registration number', 'phone': 'Phone', 'hostel': 'Hostel', 'room': 'Room'};
  late final c = {for (final f in fields.keys) f: TextEditingController(text: session.details[f] ?? '')};

  @override
  void dispose() {
    for (final x in c.values) {
      x.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Your details')),
        body: Page(refresh: false, children: [
          for (final f in fields.entries)
            Labelled(
                f.value,
                TextField(
                    controller: c[f.key],
                    keyboardType: f.key == 'phone' ? TextInputType.phone : null,
                    textCapitalization: f.key == 'reg_no' ? TextCapitalization.characters : TextCapitalization.words)),
          const SizedBox(height: 28),
          ActionButton('Save', () async {
            final Json row = {for (final e in c.entries) e.key: e.value.text.trim()};
            if (await attempt(() => db.from('profile_details').update(row).eq('profile_id', session.me))) Get.back();
          }),
        ]),
      );
}
