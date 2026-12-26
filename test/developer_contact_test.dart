import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/config/app_contact.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';

void main() {
  test('developer contact is shared across both languages', () {
    expect(AppContact.email, 'duchieungopt@gmail.com');
    for (final locale in AppTranslations().keys.values) {
      expect(locale['privacyEmail'], contains('%s'));
      expect(locale['developerContact'], contains('%s'));
      expect(locale['schoolMissingHint'], contains('%s'));
      expect(locale.values.any((v) => v.contains('nashonnsemwa@gmail.com')), isFalse);
    }
  });
}
