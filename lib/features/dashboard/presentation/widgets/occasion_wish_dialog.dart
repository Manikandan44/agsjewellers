import 'package:flutter/material.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/utils/occasion_notifications.dart';

/// Shows the customer details and an editable wish message,
/// with a button to send it as plain text on WhatsApp.
class OccasionWishDialog extends StatefulWidget {
  final Occasion occasion;

  const OccasionWishDialog({super.key, required this.occasion});

  @override
  State<OccasionWishDialog> createState() => _OccasionWishDialogState();
}

class _OccasionWishDialogState extends State<OccasionWishDialog> {
  late final TextEditingController _message =
      TextEditingController(text: wishMessage(widget.occasion));

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _message.text.trim();
    if (text.isEmpty) return;
    final opened = await openWhatsApp(
      mobile: widget.occasion.mobile,
      message: text,
    );
    if (!mounted || opened) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not open WhatsApp.')),
    );
  }

  Widget _detail(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 100,
          child: Text(label, style: const TextStyle(color: Colors.white60, fontSize: 12)),
        ),
        Expanded(
          child: Text(
            value.isEmpty ? '—' : value,
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final occasion = widget.occasion;
    final isBirthday = occasion.type == OccasionType.birthday;

    return AlertDialog(
      backgroundColor: const Color(0xFF5A100D),
      title: Text(
        '${occasion.title} today',
        style: const TextStyle(color: AppTheme.goldLight, fontWeight: FontWeight.w900),
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _detail('Customer', occasion.name),
              _detail('Mobile', occasion.mobile),
              _detail('Location', occasion.location),
              _detail(isBirthday ? 'Date of Birth' : 'Anniversary', occasion.dateLabel),
              if (occasion.years > 0)
                _detail(isBirthday ? 'Age' : 'Years', '${occasion.years}'),
              const SizedBox(height: 10),
              const Text(
                'Message (you can edit before sending)',
                style: TextStyle(color: AppTheme.goldLight, fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _message,
                minLines: 5,
                maxLines: 8,
                style: const TextStyle(color: Color(0xFF3F0908), fontSize: 14),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: const Color(0xFFFFF8EE),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close', style: TextStyle(color: AppTheme.gold)),
        ),
        FilledButton.icon(
          onPressed: _send,
          icon: const Icon(Icons.send_rounded, size: 18),
          label: const Text('Send on WhatsApp'),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF25D366),
            foregroundColor: Colors.white,
          ),
        ),
      ],
    );
  }
}
