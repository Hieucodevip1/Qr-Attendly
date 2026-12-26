import 'package:flutter/material.dart';
import 'package:about/about.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/app_contact.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

class AboutAppPage extends StatelessWidget {
  const AboutAppPage({super.key});

  @override
  Widget build(BuildContext context) {
    return AboutPage(
      values: {'version': '1.0.0', 'year': DateTime.now().year.toString()},
      title: Text('aboutTitle'.tr),
      applicationVersion: 'versionLabel'.tr,
      applicationIcon: const AuthBrandMark(size: 80),

      applicationLegalese: '© {{ year }} QR Attendly',
      applicationDescription: Text('aboutDescription'.tr),

      children: <Widget>[
        ListTile(
          leading: const Icon(Icons.email),
          title: Text('developerContactTitle'.tr),
          subtitle: const SelectableText(AppContact.email),
        ),
        ListTile(
          leading: const Icon(Icons.link),
          title: Text('githubAccount'.tr),
          subtitle: const SelectableText(AppContact.github),
        ),
      ],
    );
  }
}
