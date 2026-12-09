import 'package:url_launcher/url_launcher.dart';

Future<bool> launchAgreement(String url) async {
  try {
    return await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } on Exception {
    return false;
  }
}
