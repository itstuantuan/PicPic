import 'package:flutter/material.dart';

import 'features/auth/account_service.dart';
import 'features/auth/auth_gate.dart';
import 'theme.dart';
import 'viewfinder.dart';

export 'poses.dart';
export 'viewfinder.dart';

void main() =>
    runApp(const PoseDemo(demo: bool.fromEnvironment('PICPIC_DEMO')));

class PoseDemo extends StatelessWidget {
  const PoseDemo({super.key, this.demo = false});
  final bool demo;
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'PicPic',
    theme: buildTheme(),
    home: AuthGate(
      service: account,
      builder: (logout) => Viewfinder(demo: demo, onLogout: logout),
    ),
  );
}
