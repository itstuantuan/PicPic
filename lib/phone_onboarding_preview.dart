import 'package:flutter/material.dart';

import 'features/onboarding.dart';
import 'features/auth/auth_gate.dart';
import 'features/auth/account_service.dart';
import 'main.dart' as app;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const previewKey = 'onboarding.devicePreview.regionalLogin.v1';
  if (await onboardingStorage.read(key: previewKey) != null) {
    await app.main();
    return;
  }
  runApp(
    MaterialApp(
      builder: app.statusBarForTheme,
      debugShowCheckedModeBanner: false,
      home: OnboardingLoginFlow(
        service: account,
        previewPlan: true,
        onLogin: (_) async {
          await onboardingStorage.write(key: previewKey, value: '1');
          await app.main();
        },
      ),
    ),
  );
}
