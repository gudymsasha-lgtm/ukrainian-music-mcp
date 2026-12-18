/// Wraps [value] in double quotes for a MusicBrainz Lucene query, escaping
/// backslashes and quotes.
String luceneQuote(String value) =>
    '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
