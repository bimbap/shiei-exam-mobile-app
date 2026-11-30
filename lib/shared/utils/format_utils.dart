import '../../core/i18n/locale_controller.dart';

/// Utility helpers for formatting durations, numbers, and strings across Shiei Mobile.
class FormatUtils {
  /// Converts minutes into human-readable hours and minutes.
  /// Respects the active [LocaleController] language (ID / EN).
  static String formatDurationHoursMinutes(dynamic durationMinutes, {bool shortSuffix = false}) {
    final mins = int.tryParse(durationMinutes?.toString() ?? '') ?? 0;
    final isEn = LocaleController.instance.isEn;

    if (isEn) {
      final minUnit = shortSuffix ? 'Min' : (mins == 1 ? 'Minute' : 'Minutes');
      if (mins <= 0) return '0 ${shortSuffix ? 'Min' : 'Minutes'}';

      final hours = mins ~/ 60;
      final remMins = mins % 60;
      final hrUnit = shortSuffix ? 'Hr' : (hours == 1 ? 'Hour' : 'Hours');
      final remMinUnit = shortSuffix ? 'Min' : (remMins == 1 ? 'Minute' : 'Minutes');

      if (hours > 0 && remMins > 0) {
        return '$hours $hrUnit $remMins $remMinUnit';
      } else if (hours > 0) {
        return '$hours $hrUnit';
      } else {
        return '$remMins $minUnit';
      }
    }

    final minUnit = shortSuffix ? 'Mnt' : 'Menit';
    if (mins <= 0) return '0 $minUnit';

    final hours = mins ~/ 60;
    final remMins = mins % 60;

    if (hours > 0 && remMins > 0) {
      return '$hours Jam $remMins $minUnit';
    } else if (hours > 0) {
      return '$hours Jam';
    } else {
      return '$remMins $minUnit';
    }
  }
}
