/// Song language detection: MusicBrainz data first, then marker letters,
/// otherwise an honest `unknown`.
library;

enum SongLanguage { ukrainian, russian, other, unknown }

enum Confidence { high, medium }

class LanguageVerdict {
  const LanguageVerdict(this.language, this.confidence, this.basis);

  static const unknown = LanguageVerdict(SongLanguage.unknown, null, 'none');

  final SongLanguage language;

  /// Null when [language] is [SongLanguage.unknown].
  final Confidence? confidence;

  /// `musicbrainz`, `letters` or `none`.
  final String basis;

  Map<String, Object?> toJson() => {
        'language': language.name,
        'confidence': confidence?.name,
        'basis': basis,
      };

  @override
  String toString() => 'LanguageVerdict(${toJson()})';
}

const _ukrainianLetters = {'і', 'ї', 'є', 'ґ'};
const _russianLetters = {'ы', 'э', 'ё', 'ъ'};
const _belarusianLetter = 'ў';

/// Detects the language of a song from its title and, when known, the
/// ISO 639-3 language of its release ([mbLanguage]).
LanguageVerdict detectLanguage(String title, {String? mbLanguage}) {
  switch (mbLanguage) {
    case 'ukr':
      return const LanguageVerdict(
          SongLanguage.ukrainian, Confidence.high, 'musicbrainz');
    case 'rus':
      return const LanguageVerdict(
          SongLanguage.russian, Confidence.high, 'musicbrainz');
    case null || 'mul' || 'zxx':
      break;
    default:
      return const LanguageVerdict(
          SongLanguage.other, Confidence.high, 'musicbrainz');
  }

  final letters = title.toLowerCase().split('');
  final hasUkrainian = letters.any(_ukrainianLetters.contains);
  final hasRussian = letters.any(_russianLetters.contains);

  if (letters.contains(_belarusianLetter)) {
    return const LanguageVerdict(
        SongLanguage.other, Confidence.medium, 'letters');
  }
  if (hasUkrainian && !hasRussian) {
    return const LanguageVerdict(
        SongLanguage.ukrainian, Confidence.medium, 'letters');
  }
  if (hasRussian && !hasUkrainian) {
    return const LanguageVerdict(
        SongLanguage.russian, Confidence.medium, 'letters');
  }
  return LanguageVerdict.unknown;
}

/// Uses the most frequent release language; a tie or no data falls back to
/// the title's letters.
LanguageVerdict detectFromReleases(
  String title,
  List<String> releaseLanguages,
) {
  final counts = <String, int>{};
  for (final lang in releaseLanguages) {
    counts[lang] = (counts[lang] ?? 0) + 1;
  }
  if (counts.isEmpty) return detectLanguage(title);
  final best = counts.values.reduce((a, b) => a > b ? a : b);
  final winners = counts.entries.where((e) => e.value == best).toList();
  if (winners.length > 1) return detectLanguage(title);
  return detectLanguage(title, mbLanguage: winners.single.key);
}
