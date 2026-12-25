# App Store listing draft

Drafted 2026-11-20 for the first public release (0.5.1), and rechecked against `main`
(`17c910f`) on 2026-12-25, after the iPhone redesign (#391). Apple's field rules were
rechecked the same day.
Nothing here has been entered in App Store Connect. Recheck the feature list if the build you
submit differs. The steps around it are in
[`RELEASING.md`](RELEASING.md).

## Text

| Field | Limit | Draft |
|---|---|---|
| Name | 30 | `ShoutKit` (fall back to `ShoutKit Radio` if the plain name is taken) |
| Subtitle | 30 | `Free radio. No account, no ads` |
| Promotional text | 170 | `Free, open-source internet radio. Tens of thousands of stations from the community Radio-Browser directory, with no ads, no account and no tracking.` |
| Keywords | 100 | `radio,internet radio,fm,am,stations,stream,music,news,talk,jazz,rock,live,widget,sleep timer` |
| Primary category | | Music |
| Secondary category | | News, or none |
| Price | | Free, no in-app purchases |
| Copyright | | Required. The year and the owner's legal name, without the © sign |

Check the name is free in App Store Connect before anything else: the listing, the screenshots
and the site all depend on it.

The keywords no longer include `kexp`, `shoutcast` or `icecast`. Apple's
[field rules](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/)
say names of other apps or companies aren't allowed there, and
[guideline 2.3.7](https://developer.apple.com/app-store/review/guidelines/) says the same of
trademarked terms.

**Description**

```text
ShoutKit is free, open-source internet radio. Pick a station and it plays. There are no ads from us, no account to create and nothing tracking what you listen to.

FIND SOMETHING TO LISTEN TO
• Stations from Radio-Browser, a free directory run by its community
• Listen Now starts with the most-played stations in your region
• Search by name, or narrow by genre, country and bitrate
• Browse by genre
• Add any station by its stream or playlist address
• One tap brings back the last station you played

LISTEN YOUR WAY
• Live track titles and album art for the song on air, on a player that takes its color from the artwork
• Lock Screen and Control Center controls, and playback in the background
• Favorites, recently played stations and the tracks you heard, synced through your own iCloud
• Sleep timer, equalizer presets and a live level meter
• Opt-in Spatial Audio for supported headphones

EVERYWHERE ON YOUR DEVICES
• Quick Play widget for your Home Screen
• "Play KEXP on ShoutKit" with Siri and Shortcuts
• Apple Watch app with a Play Last complication
• iPad layouts with a sidebar, Split View and Stage Manager

PRIVATE BY DESIGN
• No analytics, no ads and no accounts
• The app talks only to what radio needs: the station directory, the streams you play, Apple's iTunes Search for album art, and anonymous play counts that help the directory rank stations. The last two can be turned off in Settings.
• Favorites and history sync only through your own private iCloud, which the developer can't read, and you can turn that off. Back up favorites to a file whenever you like.

OPEN SOURCE
ShoutKit's source is public under GPL-3.0 at github.com/cascadiacollections/shoutkit. You can read exactly what it does.

Stations are provided by their broadcasters. ShoutKit doesn't host or control their content, and some stations carry their own ads.
```

Left out on purpose: CarPlay (not reachable without the entitlement), Apple TV and Mac
(not part of this submission), and Handoff and the "View in Apple Music" link (true, but not
worth a line).

**What's New (0.5.1)**

App Store Connect doesn't offer this field for an app's first version (same field rules), so
there is nowhere to enter it if 0.5.1 is the first. It is kept for the GitHub Release or an
announcement.

```text
The first App Store release. Since the first beta:
• Redesigned iPhone screens that show more stations at once
• A Now Playing screen that stays readable over any artwork
• One tap brings back the last station you played
• Search puts the station you named first, and its filters are easy to reach
• Add a station by its stream or playlist address
• Stations start playing in about half the time
• A live level meter on Now Playing and the mini player
• The Quick Play widget shows what's playing
• Listen Now starts with popular stations in your region
• Pick a genre to start with the first time you open the app
• Favorites, recently played stations and listening history sync with iCloud across your iPhone, iPad, Mac and Apple Watch
• A smaller download
• The app is now called ShoutKit
```

## URLs

| Field | Value |
|---|---|
| Support URL | `https://github.com/cascadiacollections/shoutkit/issues` |
| Marketing URL | `https://cascadiacollections.github.io/shoutkit/` |
| Privacy Policy URL | `https://cascadiacollections.github.io/shoutkit/privacy/` |

Apple says the Support URL must lead to actual contact information, such as an email address.
The issues page shows none, so add a contact there or point the field at a page that has one.

## App privacy questionnaire

Suggested answer: **Data Not Collected**. This is a judgment call that is Kevin's to make, so
the reasoning is spelled out.

Apple counts data as collected when it is sent off the device in a way that lets the developer
or a partner keep it beyond serving the request. ShoutKit has no server, no analytics SDK and
no account, so the developer receives nothing. The app's own privacy manifests declare no
collected data types and no tracking. What does leave the device goes straight to public
third-party services, with no identifier attached:

| Request | Goes to | Contains | Can be turned off |
|---|---|---|---|
| Directory queries | Radio-Browser mirrors (or SHOUTcast with a developer key) | Search terms, genre names, station ids | No |
| Streams and station artwork | The station you chose | A plain HTTP request | No |
| Play reports | Radio-Browser | The station's public id | Yes, Settings → Privacy |
| Album-art lookups | Apple's iTunes Search API | Artist and title of the track on air | Yes, Settings → Privacy |
| iCloud sync | The listener's own private iCloud database | Favorites, recently played stations, listening history | Yes, Settings → iCloud |

iCloud sync is not collection either, by the same definition: the data goes to the listener's
private CloudKit database, which the developer cannot read. The privacy manifests stay at zero
collected data types.

Each of those services sees the device's IP address, as any server does. If Apple or a
reviewer reads "search terms sent to a third party" as collecting Search History, the
fallback answer is Search History, not linked to identity, not used for tracking, purpose App
Functionality.

Tracking: **No**.

## Age rating

A suggestion, not a ruling: answer "None" to every content question except these three, and
expect **13+**. Apple's
[current ratings](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/)
are 4+, 9+, 13+, 16+ and 18+, so the 12+ this draft used to predict no longer exists.

- Mature or suggestive themes: Infrequent. Stations are live, third-party broadcasts and
  some play music with explicit lyrics.
- Profanity or crude humor: Infrequent, for the same reason.
- Alcohol, tobacco, or drug use or references: Infrequent, for the same reason. This is the
  answer that makes it 13+; the other two alone give 9+.

Unrestricted web access: No. The app plays audio streams and has no browser.
User-generated content, messaging and advertising: No. The app has none of its own.

## App Review notes

```text
ShoutKit is an internet radio player. There is no account and no login, so no demo credentials are needed.

To test: open the app, tap any station on Listen Now, and playback starts within a few seconds. Lock the device to confirm background audio and the Lock Screen controls; this is why the app declares the audio background mode.

Stations come from Radio-Browser (radio-browser.info), a public community directory. The streams belong to their broadcasters; the app does not host, record or redistribute them.

The app is open source under GPL-3.0 with an additional permission for App Store distribution: https://github.com/cascadiacollections/shoutkit

The Apple Watch app is included. Motion access is requested only if the user turns on Spatial Audio in Settings.
```

## Screenshots

None at store size are in the repo; the ones in `site/assets/screens` are for the website.
Take them from the build you submit, so they show the redesign: Listen Now with the Recently
Played shelf, Now Playing with the level meter and album art, Search results with filters set,
Favorites, and the Quick Play widget. Don't show CarPlay.

Sizes in portrait pixels, from Apple's
[specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
on 2026-12-25. Images can't have transparency.

| Device | Needed because | Size |
|---|---|---|
| iPhone | The app runs on iPhone | 1206 × 2622 or 1179 × 2556 |
| iPad 13-inch | The app runs on iPad | 2064 × 2752 or 2048 × 2732 |
| Apple Watch | The watch app is embedded | One size throughout, such as 416 × 496 (Series 10 to 12) or 422 × 514 (Ultra 3 and 4) |

If this submission also offers the Mac app, it needs Mac screenshots too (2880 × 1800, for
example), and the description would need a Mac line.
