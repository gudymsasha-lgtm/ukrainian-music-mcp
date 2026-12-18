import 'package:test/test.dart';
import 'package:ukr_music_mcp/src/core/language_detector.dart';

void main() {
  void expectVerdict(
    LanguageVerdict v,
    SongLanguage language,
    Confidence? confidence,
    String basis,
  ) {
    expect(v.language, language);
    expect(v.confidence, confidence);
    expect(v.basis, basis);
  }

  test('mb ukr → ukrainian high', () {
    expectVerdict(detectLanguage('Stefania', mbLanguage: 'ukr'),
        SongLanguage.ukrainian, Confidence.high, 'musicbrainz');
  });

  test('mb rus → russian high', () {
    expectVerdict(detectLanguage('Обійми', mbLanguage: 'rus'),
        SongLanguage.russian, Confidence.high, 'musicbrainz');
  });

  test('mb eng → other high', () {
    expectVerdict(detectLanguage('Show Must Go On', mbLanguage: 'eng'),
        SongLanguage.other, Confidence.high, 'musicbrainz');
  });

  test('mb mul falls back to letters', () {
    expectVerdict(detectLanguage('Їжачок', mbLanguage: 'mul'),
        SongLanguage.ukrainian, Confidence.medium, 'letters');
  });

  test('"Їжачок" → ukrainian medium', () {
    expectVerdict(detectLanguage('Їжачок'), SongLanguage.ukrainian,
        Confidence.medium, 'letters');
  });

  test('"Ёлка" → russian medium', () {
    expectVerdict(detectLanguage('Ёлка'), SongLanguage.russian,
        Confidence.medium, 'letters');
  });

  test('"Обійми" → ukrainian medium', () {
    expectVerdict(detectLanguage('Обійми'), SongLanguage.ukrainian,
        Confidence.medium, 'letters');
  });

  test('Belarusian ў → other medium', () {
    expectVerdict(detectLanguage('Ўсё'), SongLanguage.other, Confidence.medium,
        'letters');
  });

  test('"Кохання" (no marker letters) → unknown', () {
    expectVerdict(
        detectLanguage('Кохання'), SongLanguage.unknown, null, 'none');
  });

  test('Latin "Stefania" → unknown', () {
    expectVerdict(
        detectLanguage('Stefania'), SongLanguage.unknown, null, 'none');
  });

  test('mixed "Їжак ы" → unknown', () {
    expectVerdict(detectLanguage('Їжак ы'), SongLanguage.unknown, null, 'none');
  });

  test('empty title → unknown', () {
    expectVerdict(detectLanguage(''), SongLanguage.unknown, null, 'none');
  });

  test('majority of release languages wins', () {
    expectVerdict(detectFromReleases('Song', ['ukr', 'ukr', 'rus']),
        SongLanguage.ukrainian, Confidence.high, 'musicbrainz');
  });

  test('tie in release languages falls back to letters', () {
    expectVerdict(detectFromReleases('Обійми', ['ukr', 'rus']),
        SongLanguage.ukrainian, Confidence.medium, 'letters');
  });

  test('no release languages falls back to letters', () {
    expectVerdict(
        detectFromReleases('Stefania', []), SongLanguage.unknown, null, 'none');
  });

  test('toJson uses enum names', () {
    expect(detectLanguage('Їжак').toJson(),
        {'language': 'ukrainian', 'confidence': 'medium', 'basis': 'letters'});
  });
}
