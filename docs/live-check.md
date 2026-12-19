# Live check — v1 (2026-12-19)

Server built with `dart compile exe`, connected to Claude Desktop (Windows,
Microsoft Store build) through `claude_desktop_config.json`. Tools called
one after another against the real MusicBrainz, ListenBrainz and Wikipedia.

| Tool | Input | Result | Time |
|---|---|---|---|
| `search_ukrainian_artists` | city Lviv, genre rock | 10 real Lviv bands (Okean Elzy, Mertvyi Piven, Braty Hadiukiny, Taras Chubai, Somali Yacht Club…) | a few s |
| `get_artist_profile` | «Океан Ельзи» | OK: members, 15 links, Ukrainian Wikipedia summary, CC BY-SA source | a few s |
| `detect_song_language` | «Стефанія» | ukrainian / medium / letters | instant |
| `find_similar_ukrainian_artists` | «ДахаБраха» | Onuka, Okean Elzy (ListenBrainz), Tanok na Maidani Kongo, Vopli Vidopliasova, Ana Danch (tags) | 5 s |
| `find_ukrainian_alternative` | Imagine Dragons | The Hardkiss, Boombox, Green Grey, Skriabin, Tartak (tags) | 4 s |
| `get_ukrainian_discography` | «Tina Karol» | 175 releases, 141 Ukrainian / 133 other / 143 unknown recordings | 10 s |

## Problems found

1. **First run: MusicBrainz 503** on similar/alternative (too many requests).
   Fixed before this check: batched candidate search, no per-candidate area
   lookups, backoff 2/4/8 s.
2. **«Тіна Кароль» not found.** MusicBrainz stores "Tina Karol" with a
   Russian-spelled alias; the Ukrainian spelling matches neither as a phrase.
3. **A neo-Nazi band was suggested** by the genre-tag fallback for
   DakhaBrakha (Nokturnal Mortum, tagged NSBM). Must never be recommended.
4. **Answers are bloated.** The seed artist in similar/alternative carries
   every link (60+ for Imagine Dragons); the discography answer is ~79 KB
   with duplicate titles.
