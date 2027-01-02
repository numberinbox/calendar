import 'package:flutter/material.dart';
import 'package:numberinbox_calendar/src/event_pages.dart';
import 'package:numberinbox_calendar/src/phone_book.dart';

/// Picks a contact or a typed number; gives the number in international form.
class GuestPicker extends StatefulWidget {
  const GuestPicker({super.key, required this.phoneBook});

  final PhoneBook phoneBook;

  @override
  State<GuestPicker> createState() => _GuestPickerState();
}

class _GuestPickerState extends State<GuestPicker> {
  List<Contact> _contacts = const [];
  Map<String, String> _names = const {};
  String _query = '';

  @override
  void initState() {
    super.initState();
    widget.phoneBook.names().then((names) {
      if (mounted) setState(() => _names = names);
    });
    widget.phoneBook.contacts().then((contacts) {
      if (!mounted) return;
      setState(
        () => _contacts = [
          ...contacts,
        ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
      );
    });
  }

  Future<void> _pick(String saved, {String? name}) async {
    final number =
        widget.phoneBook.international(saved) ??
        await widget.phoneBook.withCountry(context, saved, name: name);
    if (number != null && mounted) Navigator.pop(context, number);
  }

  static final _typedNumber = RegExp(r'^\+?[\d\s().-]{5,}$');

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final found = [
      for (final contact in _contacts)
        if (contact.name.toLowerCase().contains(query) ||
            contact.number.contains(query))
          contact,
    ];
    final typed = _typedNumber.hasMatch(query) ? _query.trim() : null;
    return Scaffold(
      appBar: AppBar(title: const Text('Add guests')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              decoration: const InputDecoration(hintText: 'Name or number'),
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: found.length + (typed == null ? 0 : 1),
              itemBuilder: (context, i) {
                if (typed != null && i == 0) {
                  return ListTile(
                    leading: const Icon(Icons.dialpad),
                    title: Text(switch (_names[widget.phoneBook.international(
                      typed,
                    )]) {
                      final name? => 'Invite $name',
                      null => 'Invite',
                    }),
                    subtitle: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: WholeWord(
                        widget.phoneBook.international(typed) ?? typed,
                      ),
                    ),
                    onTap: () => _pick(typed),
                  );
                }
                final contact = found[i - (typed == null ? 0 : 1)];
                return ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(contact.name),
                  subtitle: Text(contact.number),
                  onTap: () => _pick(contact.number, name: contact.name),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
