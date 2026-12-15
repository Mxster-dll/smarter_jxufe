import 'package:smarter_jxufe/features/tice/data/models/tice_models.dart';
import 'package:smarter_jxufe/features/tice/domain/tice_student_profile.dart';

/// One account-scoped read of the profile and any requested test years.
///
/// An empty [results] map is a profile-only read. A null read means the selected
/// account has no verifiably owned student profile; callers must not guess its
/// fitness-test student number from the login name.
class TiceAccountRead {
  const TiceAccountRead({required this.profile, required this.results});

  final TiceStudentProfile profile;
  final Map<int, TiceResult> results;
}

/// Account identity, profile lookup, network query and response ownership seam.
///
/// GUI may allow a verified online student-info refresh; CLI callers normally
/// keep this false so account selection cannot silently trigger IMS login.
abstract interface class TiceAccountReader {
  Future<TiceAccountRead?> read(
    String account, {
    Iterable<int> years = const [],
    bool allowProfileRefresh = false,
  });
}
