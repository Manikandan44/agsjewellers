import 'package:flutter/material.dart';

/// App bar button that goes straight back to the Dashboard (the first screen
/// after login), closing every screen opened on top of it.
class DashboardButton extends StatelessWidget {
  const DashboardButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Back to Dashboard',
      icon: const Icon(Icons.home_rounded),
      onPressed: () => Navigator.of(context).popUntil((route) => route.isFirst),
    );
  }
}
