import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

enum OccasionType { birthday, anniversary }

/// A customer birthday / anniversary that falls on today's date.
class Occasion {
  final Map<String, dynamic> customer;
  final OccasionType type;
  final DateTime originalDate;

  const Occasion({
    required this.customer,
    required this.type,
    required this.originalDate,
  });

  String get title =>
      type == OccasionType.birthday ? 'Birthday' : 'Anniversary';

  String get name => '${customer['name'] ?? ''}'.trim();

  String get mobile => '${customer['mobile'] ?? ''}'.trim();

  String get location => '${customer['location'] ?? ''}'.trim();

  int get years => DateTime.now().year - originalDate.year;

  String get dateLabel =>
      '${originalDate.day.toString().padLeft(2, '0')}-'
      '${originalDate.month.toString().padLeft(2, '0')}-'
      '${originalDate.year}';
}

/// Customers whose saved date of birth / anniversary is today (day + month).
List<Occasion> todaysOccasions(
  List<Map<String, dynamic>> customers, [
  DateTime? today,
]) {
  final now = today ?? DateTime.now();
  final result = <Occasion>[];

  for (final customer in customers) {
    final dob = _parseDate(customer['dob']);
    if (dob != null && _isToday(dob, now)) {
      result.add(Occasion(
        customer: customer,
        type: OccasionType.birthday,
        originalDate: dob,
      ));
    }

    final anniversary = _parseDate(customer['anniversary']);
    if (anniversary != null && _isToday(anniversary, now)) {
      result.add(Occasion(
        customer: customer,
        type: OccasionType.anniversary,
        originalDate: anniversary,
      ));
    }
  }

  return result;
}

// Saved dates are yyyy-MM-dd; dd-MM-yyyy is accepted too.
DateTime? _parseDate(dynamic value) {
  final text = '${value ?? ''}'.trim();
  if (text.isEmpty) return null;

  final parts = text.split(RegExp(r'[-/]'));
  if (parts.length != 3) return null;

  final numbers = parts.map(int.tryParse).toList();
  if (numbers.any((n) => n == null)) return null;

  final int year;
  final int month;
  final int day;
  if (parts[0].length == 4) {
    year = numbers[0]!;
    month = numbers[1]!;
    day = numbers[2]!;
  } else {
    day = numbers[0]!;
    month = numbers[1]!;
    year = numbers[2]!;
  }

  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  return DateTime(year, month, day);
}

bool _isToday(DateTime saved, DateTime today) {
  if (saved.month == today.month && saved.day == today.day) return true;

  // 29 Feb dates are celebrated on 28 Feb in non-leap years.
  final leapYear =
      (today.year % 4 == 0 && today.year % 100 != 0) || today.year % 400 == 0;
  return saved.month == 2 &&
      saved.day == 29 &&
      !leapYear &&
      today.month == 2 &&
      today.day == 28;
}

String wishMessage(Occasion occasion) {
  final name = occasion.name;
  if (occasion.type == OccasionType.birthday) {
    return 'Dear $name,\n\n'
        'Warm birthday wishes from AGS Jewellers! 🎂\n'
        'May your day be filled with joy, good health and prosperity.\n\n'
        'Thank you for being our valued customer.\n'
        '- AGS Jewellers';
  }
  return 'Dear $name,\n\n'
      'Happy Anniversary from AGS Jewellers! 💐\n'
      'Wishing you a lifetime of love, happiness and prosperity together.\n\n'
      'Thank you for being our valued customer.\n'
      '- AGS Jewellers';
}

/// Opens WhatsApp with [message] filled in (plain text, like a normal chat).
Future<bool> openWhatsApp({
  required String mobile,
  required String message,
}) async {
  var digits = mobile.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 10) digits = '91$digits';

  final text = Uri.encodeComponent(message);
  final uri = Uri.parse(
    digits.isEmpty ? 'https://wa.me/?text=$text' : 'https://wa.me/$digits?text=$text',
  );

  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (e) {
    debugPrint('WHATSAPP OPEN ERROR: $e');
    return false;
  }
}
