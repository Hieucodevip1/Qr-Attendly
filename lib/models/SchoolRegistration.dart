import 'package:qr_attendly/config/school_countries.dart';

/// Pending requests are not schools and never grant administrative privileges.
class SchoolRegistration {
  final String schoolId, name, countryCode, website, representativeName;
  const SchoolRegistration({
    required this.schoolId, required this.name, required this.countryCode,
    required this.website, required this.representativeName,
  });

  static String normalizeId(String value) => value.trim().toLowerCase();
  static bool validId(String value) =>
      RegExp(r'^[a-z0-9][a-z0-9-]{1,39}$').hasMatch(value);
  static bool validName(String value) =>
      value.trim().length >= 2 && value.trim().length <= 120;
  static bool validWebsite(String value) {
    final raw = value.trim();
    final uri = Uri.tryParse(raw);
    return raw.startsWith('https://') && raw.length <= 250 && !RegExp(r'\s').hasMatch(raw)
        && uri != null && uri.scheme == 'https' && uri.host.contains('.')
        && uri.userInfo.isEmpty;
  }

  bool get isValid => validId(schoolId) && validName(name)
      && SchoolCountries.normalize(countryCode) == countryCode && countryCode.isNotEmpty
      && validWebsite(website) && validName(representativeName);

  Map<String, dynamic> pendingFields(String email) {
    if (!isValid || email.trim().isEmpty || email.length > 254) {
      throw ArgumentError('Invalid school registration.');
    }
    return {
      'schoolId': schoolId, 'name': name.trim(), 'countryCode': countryCode,
      'website': website.trim(), 'representativeName': representativeName.trim(),
      'contactEmail': email, 'status': 'pending',
    };
  }
}
