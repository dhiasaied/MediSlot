import 'package:flutter/material.dart';
import 'package:medislot_core/medislot_core.dart';

import '../widgets.dart';

class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});
  @override
  Widget build(BuildContext context) => const OfficePage(
      title: 'Settings',
      maxWidth: 900,
      children: [
        Heading('Colours', help: 'Turn the ring to repaint every screen. The choice stays on this computer.'),
        MediCard(padding: EdgeInsets.all(28), child: ColorStudio()),
        SizedBox(height: 28),
        Heading('Change your password', help: 'Your other devices are signed out.'),
        Align(alignment: Alignment.centerLeft, child: SizedBox(width: 420, child: PasswordChange())),
      ]);
}
