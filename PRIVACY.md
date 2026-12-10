# Mini Deck privacy policy

Last updated: December 10, 2026

Mini Deck is a music controller for macOS made by Michael Uretzky. This policy covers every version of Mini Deck.

## Summary

- Mini Deck has no server and no account system. The developer receives no data from you.
- There are no ads, analytics, tracking or crash reporting.
- Your listening data stays on your Mac.

## Data stored on your Mac

| Data | Why | Where |
| --- | --- | --- |
| Songs, artists and albums you play, with play counts and listening time | Your listening stats | Mini Deck's private app-support folder |
| Spotify history files you choose to import (only titles, artist and album names, track IDs, times and listened time are kept) | Full listening history | Same folder |
| Spotify sign-in token (optional) | Your Spotify account stats | macOS keychain |
| Settings | Your choices | App preferences |

Mini Deck reads play counts and last-played dates from your Music library while it runs. It does not save them.

IP addresses, usernames, locations and device details in Spotify export files are discarded during import.

## Data sent off your Mac

Mini Deck sends data only to provide a feature you use:

- **Spotify (optional):** if you connect your account, Mini Deck signs in with Spotify and requests your top items and recently played tracks. Access is read-only. See [Spotify's privacy policy](https://www.spotify.com/legal/privacy-policy/).
- **Artist audience:** public monthly-listener counts are read from Spotify's public artist pages, without your account or cookies.
- **Update check:** about once a day, Mini Deck asks GitHub for the version number of the latest public release. The request contains only the app's version. You can turn this off with Check for Updates Automatically in the menu bar.
- **Lyrics:** while Show Lyrics is on, the song title, artist, album and song length are sent over HTTPS to [LRCLIB](https://lrclib.net), a free public lyrics library, to show the words. No personal information is included. Turn this off with Show Lyrics in the menu bar.
- **Album and artist details:** artist, album and song names are sent over HTTPS to Apple's iTunes Search, MusicBrainz, Wikidata and Wikipedia to show cover art and short descriptions. No personal information is included.

## Your choices

- Turn off play counting, or clear it, from the menu bar.
- Remove imported history or ongoing Spotify records in Setup & Help. Your original export files are never changed.
- Turn off automatic update checks from the menu bar.
- Disconnect Spotify at any time. This deletes the sign-in token from your keychain.
- Deleting the app removes its private folder.

## Children

Mini Deck does not knowingly collect data from anyone, including children.

## Changes and contact

Changes are posted on this page. Questions: open an issue at [github.com/michaeluretzky/mini-deck/issues](https://github.com/michaeluretzky/mini-deck/issues).
