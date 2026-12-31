/// The general GitHub-programs build: `--dart-define=PROGRAMS_EDITION=true`.
/// Otzaria is one card there; the regular build is unchanged.
const bool programsEdition = bool.fromEnvironment('PROGRAMS_EDITION');

/// Both editions' window titles; either build may have to find the other.
abstract final class WindowTitles {
  static const otzariaHe = 'עדכוני אוצריא';
  static const otzariaEn = 'Otzaria Updates';
  static const programsHe = 'עדכוני תוכנות';
  static const programsEn = 'Program Updates';

  static const all = [otzariaHe, otzariaEn, programsHe, programsEn];
}
