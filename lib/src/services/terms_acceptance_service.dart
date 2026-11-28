import '../database/simple_database.dart';
import 'terms_document.dart';

class TermsAcceptanceService {
  final SimpleDatabase _database;
  final String policyVersion;

  TermsAcceptanceService(
    this._database, {
    this.policyVersion = TermsDocument.currentVersion,
  });

  Future<bool> hasAcceptedCurrent(String userId) async {
    if (userId.trim().isEmpty) return false;
    return await _database.getAcceptedTermsVersion(userId) == policyVersion;
  }

  Future<bool> hasAcceptedCurrentForEmail(String email) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty) return false;
    final user = await _database.getUserByEmail(normalizedEmail);
    if (user == null) return false;
    return hasAcceptedCurrent(user.id);
  }

  Future<void> recordAcceptance(String userId) async {
    await _database.setAcceptedTermsVersion(userId, policyVersion);
  }
}
