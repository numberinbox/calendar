import 'package:flutter/widgets.dart';

/// Someone saved on the phone. [number] is as saved there.
class Contact {
  const Contact({required this.name, required this.number});

  final String name;
  final String number;
}

/// The phone's contacts and numbers, for inviting. The host app provides it.
abstract interface class PhoneBook {
  /// Empty when the person does not allow it.
  Future<List<Contact>> contacts();

  /// The names the phone has, by number in international form. Nobody is
  /// asked for anything.
  Future<Map<String, String>> names();

  /// [typed] in international form, or null without a country.
  String? international(String typed);

  /// Asks which country [local], saved as [name], belongs to; null when given
  /// up.
  Future<String?> withCountry(
    BuildContext context,
    String local, {
    String? name,
  });
}
