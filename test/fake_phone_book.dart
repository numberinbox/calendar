import 'package:flutter/widgets.dart';
import 'package:numberinbox_calendar/numberinbox_calendar.dart';

/// Contacts in memory. A number without + is local, and takes +1.
class FakePhoneBook implements PhoneBook {
  List<Contact> saved = const [
    Contact(name: 'Dana', number: '+1 212 555 0133'),
    Contact(name: 'Alex', number: '212 555 0134'),
  ];

  /// When set, the country question is given up.
  bool gaveUp = false;

  /// Whose number each country question was about.
  final asked = <String?>[];

  /// The countries chosen so far, by the number as saved.
  final chosen = <String, String>{};

  @override
  Future<List<Contact>> contacts() async => saved;

  @override
  Future<Map<String, String>> names() async => {
    for (final contact in saved)
      ?international(contact.number) ?? chosen[contact.number]: contact.name,
  };

  @override
  String? international(String typed) {
    final number = typed.replaceAll(RegExp(r'[^0-9+]'), '');
    return number.startsWith('+') && number.length > 8 ? number : null;
  }

  @override
  Future<String?> withCountry(
    BuildContext context,
    String local, {
    String? name,
  }) async {
    asked.add(name);
    return gaveUp
        ? null
        : chosen[local] = '+1${local.replaceAll(RegExp(r'\D'), '')}';
  }
}
