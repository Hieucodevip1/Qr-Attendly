import 'package:flutter/material.dart';
import 'package:about/about.dart';
import 'package:get/get.dart';

class AboutAppPage extends StatelessWidget {
  const AboutAppPage({super.key});

  @override
  Widget build(BuildContext context) {
    return AboutPage(
      values: {'version': '1.0.0', 'year': DateTime.now().year.toString()},
      title: Text('aboutTitle'.tr),
      applicationVersion: 'versionLabel'.tr,
      applicationIcon: const CircleAvatar(
        radius: 40,
        backgroundColor: Colors.transparent,
        child: ClipOval(
          child: Image(
            image: AssetImage('assets/icons/logos/appLogo.png'),
            fit: BoxFit.cover,
            height: 80,
            width: 80,
          ),
        ),
      ),

      applicationLegalese: '© {{ year }} QR Attendly Inc.',
      applicationDescription: Text('aboutDescription'.tr),

      children: <Widget>[
        ListTile(
          leading: const Icon(Icons.email),
          title: Text('contactUs'.tr),
          subtitle: const Text('nashonnsemwa@gmail.com'),
        ),
        ListTile(
          leading: const Icon(Icons.link),
          title: Text('githubAccount'.tr),
        ),
      ],
    );
  }
}
