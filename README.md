# Ukrainian Music MCP

[![CI](https://github.com/gudymsasha-lgtm/ukrainian-music-mcp/actions/workflows/ci.yml/badge.svg)](https://github.com/gudymsasha-lgtm/ukrainian-music-mcp/actions/workflows/ci.yml)
![Dart](https://img.shields.io/badge/Dart-3.4%2B-0175C2?logo=dart)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

An [MCP](https://modelcontextprotocol.io) server that makes AI assistants
(Claude, Copilot, Cursor…) knowledgeable about **Ukrainian music**: it finds
Ukrainian artists, tells whether a song is in Ukrainian, and suggests Ukrainian
alternatives to foreign artists. Built for DJs, bars, playlist curators — and
anyone who wants more Ukrainian music in their life.

![demo](docs/demo.gif)

## Features

### Tools

| Tool | What it does |
|---|---|
| `search_ukrainian_artists` | Find Ukrainian artists by name, genre, city, decade, or only active ones. |
| `get_artist_profile` | Years, city, genres and links, plus a short summary from Ukrainian Wikipedia. |
| `find_similar_ukrainian_artists` | Ukrainian artists similar to a Ukrainian artist. |
| `detect_song_language` | Ukrainian, Russian, other — or an honest `unknown`. |
| `get_ukrainian_discography` | An artist's songs split into Ukrainian-language, other and unknown. |
| `find_ukrainian_alternative` | "If you like Imagine Dragons, try…" — Ukrainian artists in a similar style. |

Every tool returns structured JSON with a `status` (`ok`, `ambiguous`,
`not_found`) and the `sources` the data came from. All tools are read-only.

`get_ukrainian_discography` answers with a **summary** by default: counts of
Ukrainian / other / unknown songs and the first 30 Ukrainian titles, plus a
hint. Pass `detail: "full"` for every song with its language verdict.

### Picks the right artist (elicitation)

When a name matches several artists (there are many bands called «Сонце»),
the server asks you to pick one in a small form — if your client supports
MCP elicitation (VS Code, Cursor, Claude Code). If it does not, if you
decline, or if there is no answer within 2 minutes, the tool returns the
candidates instead and the assistant can ask you in chat.

### Progress

Long operations report progress when the client asks for it: the
discography after every page of releases ("Scanned 100 of 175 releases"),
similar artists and alternatives in four stages.

### Disk cache

Answers from MusicBrainz, ListenBrainz and Wikipedia are kept for **7 days**
on disk, so a restarted server answers repeated questions instantly and
MusicBrainz's one-request-per-second limit is rarely hit.

| OS | Folder |
|---|---|
| Windows | `%LOCALAPPDATA%\ukrainian-music-mcp\cache` |
| macOS / Linux | `$XDG_CACHE_HOME/ukrainian-music-mcp` or `~/.cache/ukrainian-music-mcp` |

Set `UKR_MUSIC_MCP_CACHE_DIR` to use another folder, or
`UKR_MUSIC_MCP_NO_DISK_CACHE=1` to switch it off. Old entries are removed at
start-up; a broken or unwritable cache never breaks a request.

### Resources

- `ukrmusic://genres` — genre tags that work well for searching.
- `ukrmusic://regions` — Ukrainian regions and major cities.
- `ukrmusic://artist/{mbid}` — an artist profile by MusicBrainz ID.

### Prompts

- **friday_bar_playlist** — a Friday-night bar playlist of Ukrainian songs
  (optional genre and city, with autocomplete).
- **retro_90s_evening** — an evening of Ukrainian music from the 1990s.
- **compare_artists** — two artists side by side (artist names autocomplete).
- **ukrainize_playlist** — replace foreign artists in your playlist with
  Ukrainian ones.

## Install

You need the [Dart SDK](https://dart.dev/get-dart) 3.4 or newer (Flutter
includes it).

```sh
git clone https://github.com/gudymsasha-lgtm/ukrainian-music-mcp.git
cd ukrainian-music-mcp
dart pub get
dart compile exe bin/ukrainian_music_mcp.dart -o ukrainian-music-mcp.exe
```

On macOS/Linux you can name the output `ukrainian-music-mcp` instead, or
install it globally:

```sh
dart pub global activate --source git https://github.com/gudymsasha-lgtm/ukrainian-music-mcp
```

## Connect

### Claude Desktop

Add the server to `claude_desktop_config.json` (Settings → Developer → Edit
Config) and restart Claude Desktop. Use the full path to the executable you
compiled:

```json
{
  "mcpServers": {
    "ukrainian-music": {
      "command": "C:\\path\\to\\ukrainian-music-mcp\\ukrainian-music-mcp.exe"
    }
  }
}
```

See [`docs/claude_desktop_config.example.json`](docs/claude_desktop_config.example.json).

### Claude Code

```sh
claude mcp add ukrainian-music -- /path/to/ukrainian-music-mcp
```

### VS Code (Copilot) and Cursor

Add a stdio server whose command is the path to the executable.

Then just ask, for example:

- *"Find Ukrainian rock bands from Lviv."*
- *"Is the song «Стефанія» in Ukrainian?"*
- *"Suggest Ukrainian alternatives to Imagine Dragons."*

## How language detection works

1. **MusicBrainz data first.** If releases of a recording are marked with a
   language, the most frequent one wins (`confidence: high`).
2. **Marker letters next.** Only Ukrainian letters (і ї є ґ) → Ukrainian; only
   Russian letters (ы э ё ъ) → Russian; Belarusian ў → other
   (`confidence: medium`).
3. **Otherwise `unknown`.** Latin titles, mixed letters, or titles without
   marker letters are never guessed as Ukrainian.

An artist counts as Ukrainian when their MusicBrainz country is UA or their
area / begin area lies inside Ukraine (cities are resolved up to their region
and country).

## Architecture

```
bin/            stdio entry point
lib/src/mcp     thin MCP adapter: tools, resources, prompts, completions
lib/src/core    the actual logic (no MCP inside): search, language, similarity
lib/src/sources MusicBrainz, ListenBrainz and Wikipedia clients
lib/src/http    shared gateway: User-Agent, 1 request/s to MusicBrainz, cache, retry
```

The core returns plain JSON-ready maps, so a second transport (Streamable HTTP)
can be added without touching it. Tests run without network access, against
recorded-shape fixtures; one end-to-end test starts the real server and talks
JSON-RPC to it over stdio.

```sh
dart test
```

## Data and licenses

- [MusicBrainz](https://musicbrainz.org) — CC0. The server follows the
  MusicBrainz rule of at most one request per second and sends an identifying
  User-Agent.
- [ListenBrainz](https://listenbrainz.org) — CC0 (similar artists).
- [Wikidata](https://www.wikidata.org) — CC0.
- [Ukrainian Wikipedia](https://uk.wikipedia.org) — CC BY-SA 4.0. Summaries are
  returned with a link to the article.

## Roadmap

- **v0.2 (done):** elicitation, progress, disk cache, discography summary.
  Sampling was dropped: it is deprecated in MCP 2026-07-28 and only one
  client supports it.
- **Next:** online version over Streamable HTTP; more tools (top songs,
  playlists, new releases, Eurovision).
- **Later:** MCP Apps — playlist cards with cover art right in the chat.

## License

[MIT](LICENSE)
