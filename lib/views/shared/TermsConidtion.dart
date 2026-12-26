import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/app_contact.dart';

class TermsCondition extends StatelessWidget {
  const TermsCondition({super.key});

  @override
  Widget build(BuildContext context) {
    const sections = [
      ['terms1Title', 'terms1Body'],
      ['terms2Title', 'terms2Body'],
      ['terms3Title', 'terms3Body'],
      ['terms4Title', 'terms4Body'],
      ['terms5Title', 'terms5Body'],
      ['terms6Title', 'terms6Body'],
      ['terms7Title', 'terms7Body'],
      ['terms8Title', 'terms8Body'],
    ];

    return Scaffold(
      appBar: AppBar(title: Text('termsConditions'.tr)),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 16),
              for (final section in sections) ...[
                Text(
                  section[0].tr,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(section[1].tr, style: const TextStyle(fontSize: 16)),
                const SizedBox(height: 16),
              ],
              const SizedBox(height: 6),
              Text(
                'privacyEmail'.trArgs([AppContact.email]),
                style: const TextStyle(
                  fontSize: 16,
                  fontStyle: FontStyle.italic,
                  color: Colors.blue,
                ),
              ),
              const SizedBox(height: 30),
              Center(
                child: Text(
                  'copyright'.tr,
                  style: const TextStyle(fontSize: 14, color: Colors.grey),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
