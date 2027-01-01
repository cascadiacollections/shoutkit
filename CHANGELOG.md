# Changelog

All notable changes to ShoutKit (this app; it was named Holmdel between 2026-08-24 and
2026-11-20, and Holmdel is still its internal code name) are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow
[Semantic Versioning](https://semver.org).

> **0.1.0 through 0.3.0 were internal milestones, not releases.** None was tagged, and
> no build from them reached a user. `v0.4.0` was tagged 2026-08-30 and moved to `9c3363e`
> on 2026-11-07, but its GitHub Release was never published. The first public release is
> 0.5.1, below (`docs/RELEASING.md`, 2026-11-20). Those milestone sections stay as the
> development record. See `docs/RELEASING.md` for how a release is cut and `DECISIONS.md`
> (2026-08-13) for why the numbering continues rather than restarting at 1.0.0.

## [Unreleased]

### Changed
- **The playback engine now uses AudioStreaming 1.5.1, plus one fix that is not in a release yet.** The tagged release includes the stall, skip, and loop-tracking fixes that previously lived only on the fork, and later stall-recovery refinements: a 60-second wait for a stream's first data, a length check before resuming a stream that cannot seek, and a one-shot gap timer. Starting playback right after the player is created still waits until the real audio unit exists. A normal live station still opens one request through ShoutKit's own source. The pin stays a commit on a fork until upstream tags a release that includes the remaining fix.

### Fixed
- **Pausing no longer cuts off or scrambles a moment of audio.** Audio that was
  still arriving when you paused could be played out of order on resume, and the
  end of a finished programme, such as an hourly newscast, could be lost.
- **Prevent iOS from closing ShoutKit when iCloud sync runs in the background.**
  With iCloud sync on, listening-history and station updates made while ShoutKit
  is in the background now wait in memory until you open the app again, instead
  of waking iCloud mirroring right as playback pauses or the phone locks.

## [0.5.1] — 2026-12-25

### Added
- **The bar above the tabs offers your last station back.** With nothing
  playing, it shows the station you last listened to and plays it in one tap,
  on every tab. It used to say "Not Playing" and do nothing, and still says
  that when there is no play history.
- **A quiet aurora on Now Playing while a station plays.** The hero backdrop
  picks up a slow SwiftUIShaders aurora, nudged by the same live level meter
  already on that screen. Reduce Motion, Low Power Mode, leaving the app,
  pausing, or turning the visualizer off returns the original still backdrop.
- **A short sparkle on a few confirmations.** Adding a favorite, starting a
  sleep timer, and saving a station by URL burst a brief sparkle in the
  artwork accent or the favorite highlight color. Removals, cancelled timers,
  refused adds, and iCloud sync stay still, and Reduce Motion skips the
  sparkle.
- **A toast when the result isn't under the tap.** Starting a sleep timer,
  saving a station by URL, and importing favorites that add at least one
  station show a brief confirmation. Cancel, a refused add, and an import
  that adds nothing stay quiet. Reduce Motion keeps the toast and skips the
  slide.
- **A glow when you add a favorite.** On Now Playing, tapping the heart to add
  a favorite briefly lights it in the artwork's accent color. The same glow,
  in the favorite highlight color, plays on the station you added from Listen
  Now, Search, or Favorites. Removing a favorite, switching stations, and
  iCloud sync leave the station still, and Reduce Motion skips the glow.
- **A glow on a few other confirmations.** Starting a sleep timer lights the
  timer control, saving a station by URL lights the add button, and importing
  favorites that adds at least one station lights Import Favorites. Cancel,
  a refused add, and an import that adds nothing stay still, and Reduce
  Motion skips these glows too.
- **Shake to Report.** On iPhone, iPad and Mac, shake the device to open a problem
  report. Settings → Feedback & Support has the same report, a Shake to Report
  switch, and the existing GitHub issues link. The report can include a screenshot,
  a short description, and recent in-app logs with stream addresses reduced to host
  and port. Nothing is sent until you share it or open a GitHub issue. The switch
  starts on in Debug and TestFlight builds and off in App Store builds.
- **Stations that link to a playlist now play, and try every server in it.** When a
  station's address is a `.pls`, `.m3u`, `.xspf` or `.asx` playlist, ShoutKit reads it
  and plays the streams inside: on iPhone, iPad and Mac, and on Apple TV and Apple Watch
  when the playlist's address starts with `https`. If the first server doesn't answer,
  the next one in the list is tried before the station shows as reconnecting. A station
  whose address has no playlist name but turns out to be one is read once, the first
  time it fails to play. Playlists that point to other playlists are followed, two
  levels deep.
- **Add a station by its URL.** In Favorites, tap + and paste a stream address, or a
  `.pls`, `.m3u`, `.xspf` or `.asx` playlist link, to listen to a station that isn't in
  the directory. It is saved to Favorites and syncs with your other devices like any
  other favorite.
- **Search and Favorites on Apple TV.** A Search tab finds stations by name with the
  on-screen keyboard. Hold Select on any station to add it to Favorites, or use the
  button beside Play and Stop for the one that is playing. Favorites get their own
  shelf at the top of Listen, and sync with your other devices when iCloud sync is on.
- **ShoutKit says whether iCloud sync is working.** Beside the Sync with iCloud switch
  on iPhone, iPad, Mac, Apple Watch and Apple TV, a status now reads "Syncing", or says
  why not, for example when the device is not signed in to iCloud.
- **A genre to start with.** The first time you open ShoutKit, the welcome screen
  offers Christmas, Talk, Rock, News, Jazz, or Country. Listen Now opens on the
  one you leave selected. From November 15 through December 31, Christmas starts
  selected; you can clear it. Leaving nothing selected shows popular stations,
  as before.
- **Open a genre from a link.** A ShoutKit link can start you on Christmas, Talk, Rock,
  News, Jazz, or Country. The first time you open the app, that chip is already selected.
  After that, Listen Now switches to it. Any other value is ignored, and the choice stays
  on your device.
- **Your stations follow you.** Favorites, recently played stations and listening history now
  sync through your own iCloud account between iPhone, iPad, Mac, Apple Watch and Apple TV.
  It is on by default and can be turned off on each device: in Settings → iCloud on iPhone,
  iPad and Mac, and at the bottom of the main screen on Apple Watch and Apple TV.
- **The app is called ShoutKit.** The Home Screen, Siri and Shortcuts, the widgets, the watch
  and Apple TV apps and Settings all say ShoutKit. Beta builds up to 0.5.1 (31) said Holmdel.
  Nothing else changed: favorites, recents and settings carry over.
- **Bars that move with the music.** Now Playing, the mini player and the Apple TV app show
  a live level meter, drawn from the audio you're hearing, with peak caps that hold and fall.
  It eases to rest when you pause, can be turned off in Settings, and is hidden when Reduce
  Motion is on.
- **The Quick Play widget shows what's playing.** While a station plays, the widget
  shows its album art (or the station's own artwork), the station, and the current
  track, and goes back to a one-tap play button when you stop. It stays in color on
  tinted and clear Home Screens and on the Mac desktop.

### Changed
- **Now Playing fills the inner screen of an iPhone Duo.** Unfolded, the
  player showed its artwork and controls in a strip across the middle of the
  sheet. It now stacks them as it does on the outer screen, in a centred
  column.
- **Stations with no logo are easier to tell apart.** Their initials now sit
  on one of twelve colours chosen so the letters stay readable. On a tile in
  the grid or on the shelf there is also a pattern of rings picked from the
  station's name, so two stations that share a colour still look different.
- **More stations on every iPhone screen.** Listen Now's grid is three across
  where it was two, and its first screen shows nine or ten stations where it
  showed four. Search results are plain rows, eight to a screen where there
  were seven cards, and Favorites shows eight rows where it showed five.
  A row no longer ends in a play button: the whole
  row plays, its trailing edge only shows which station is on, and names
  have the width the button used to take.
- **Listen Now's grid leaves out what the shelf already shows.** A station on the Recently
  Played shelf is left out of Popular Stations under it. A station you start
  from the grid stays where it is until you come back to the screen, so the
  tile under your finger doesn't change.
- **Now Playing is readable on any artwork.** The screen is dark in both
  appearances and keeps the station's colour without letting it wash out the
  controls: white text and buttons hold their contrast over a white album
  sleeve as well as a black one. The status (Live, Connecting, Paused) sits
  over the station's name, a short level meter under it while the station
  plays, and a saved station shows a red heart on white. The handle at the
  top of the screen is drawn in white so it can be seen on every backdrop,
  and tapping it closes the screen. At the largest text sizes the track line
  has room for the artist.
- **Now Playing keeps a logo's colour.** A yellow logo gives an amber
  backdrop where it gave an olive one. A logo too small to fill the artwork
  sits on an even plate in its own colour, where it sat on a blotchy dark
  square.
- **Search offers genres, not directory tags.** The chips under the search
  field used to include countries, languages and "Radio". They now show
  sixteen genres, with the rest behind More Genres, and each is a full-size
  touch target.
- **The line under a station is its genre.** It used to be the first thing
  the directory had tagged the station with, which was often a year, a stream
  format or a country: "1930" under Classic Vinyl HD, "Aac" under France Info.
  It now shows the first tag that is a genre, written as Search writes it
  ("1980s", "EDM"). A station tagged with decades and a style shows the style.
  Stations you played before the update are corrected too, and the same
  genre shows in the player, on the lock screen, in CarPlay, and on Apple TV
  and Apple Watch. A favorite saved with one of the old captions keeps it
  until you remove it and add it again.
- **Typing a name finds the station called that.** A search for "jazz" used
  to put stations that list every genre in their name above stations named
  for jazz. A station that only mentions the search far into a long name now
  comes after the ones named for it; the directory's order is kept
  otherwise. Picking a genre chip is not reordered.
- **The first screen shows every starting genre.** The six choices are a grid
  that fits the screen, where two used to sit off the edge of a row that
  scrolled sideways. The one you picked has a white ring and a checkmark,
  and Get Started is the only filled button.
- **Settings starts with sound.** Sound and Playback come first, then iCloud
  and Favorites Backup, Privacy, Feedback & Support, and About. Two of the
  explanations under the switches are shorter.
- **The saved-station heart can be seen on any logo.** On a tile it is a red
  heart on a small white disc in the corner of the artwork, where a white
  heart used to vanish on a pale logo. In a list, where a saved station had
  no mark at all, it is a small heart beside the genre.
- **Favorites' sections are titled the way Listen Now's are**, and the list
  starts closer under the title. Search results and Listen Now's large-text
  rows line up with the headings above them.
- **Large text gets a list.** At the accessibility text sizes Listen Now
  shows stations as rows with their whole names, and section titles stay
  smaller than the screen's title.
- **TestFlight builds now include What to Test notes.** Xcode Cloud reads
  `TestFlight/WhatToTest.en-US.txt`, and a manual GitHub Actions upload sets
  the same notes through App Store Connect after the IPA is accepted.
- **The playback engine carries four AudioStreaming fixes that are not in a release yet.** On the library's own stream source, a dead connection is noticed after 15 seconds instead of 60, a loop-tracking race is closed, and a second skip in quick succession starts the item that was asked for. Starting playback right after the player is created now waits until the real audio unit exists, instead of starting a placeholder that never plays. A normal live station still opens one request through ShoutKit's own source, with the same 60-second timeout and the same 30-second stall limit. The pin is a commit on a fork until upstream tags a release that includes the fixes.
- **Siri's get-ready step spends less.** Before Siri plays a station, ShoutKit warms the
  connection to it. It no longer does this in Low Data Mode (it already skipped it in
  Low Power Mode), and it connects to the same server at most once a minute.
- **Less battery use while a station plays with the screen on.** The small moving bars
  on the playing station's artwork no longer take processor time to animate.
- **Now Playing is easier on the battery.** The level meter under the artwork moves
  the same way, and with it on screen ShoutKit uses about a quarter of the processor
  time it did.
- **Station logos and Now Playing art stay downloaded.** Scrolling back to a
  station, or opening Now Playing again for the same art, reuses the image
  instead of fetching it every time. A download that fails is not remembered,
  so the next look tries again.
- **No change to what you hear.** The one-minute station list and the waits
  before a dropped station reconnects are unchanged. Tests can now move those
  clocks forward instead of waiting on the wall clock.
- **Stations start playing faster.** On KEXP, the time from tapping a station to hearing it
  dropped from about 3.4 seconds to about 1.8. ShoutKit used to connect to every station twice
  before playing; it now connects once.
- **Listen Now starts with stations near you.** The most-played stations in your region
  come first, followed by the most-played stations worldwide. Your region comes from your
  device's region setting, not your location, so ShoutKit never asks for location access.
  Search and genres still cover the whole world. (#146)
- **Simpler privacy settings.** The Privacy section now explains only the settings you can
  change. The "Share diagnostics" switch, which had no effect outside internal builds, is
  no longer shown.
- **A smaller download.** Two Apple utility libraries were replaced by a few lines of
  ShoutKit's own code, and the debug-only network inspector no longer ships in release
  builds, and every library is now optimized for size. The iPhone app binary is up to
  40% smaller (8.1 → 4.7 MB) and the Watch app about 1.2 MB smaller. A database library
  that only internal diagnostics used is gone as well; that saving is not in these numbers
  and has not been measured yet.
- **The Mac app now requires Apple silicon.** Intel Macs are no longer supported, which
  roughly halves the Mac app's code size.

### Fixed
- **Folding or unfolding an iPhone Duo keeps your place.** Listen Now and
  Search results stayed at the same distance down the page, which is a
  different station when the grid goes from seven columns to three. The
  station at the top of the screen now stays there, and so it does when you
  rotate the phone.
- **Search no longer goes blank after you unfold an iPhone Duo.**
  Clearing a search or starting another from the end of the results could
  show an empty screen until you scrolled. Search now opens from the top
  whenever its content changes.
- **A Search country filter finds stations again.** Filtering by country
  returned nothing for the United States, the United Kingdom, the Netherlands
  and many others, because the directory's long country names never matched
  the shorter ones the app compared them with.
- **Now Playing no longer skips songs that sound like a station plug.**
  "Not Like Us", "People Like Us" and every track by Don Airey were taken for
  promotional copy, so the previous song stayed on screen. Plugs are now
  recognised only as whole words.
- **Search filters can be reached on iPhone.** The Filters button sat in a
  toolbar that is off screen while the search field is active, which on
  iPhone is whenever the Search tab is open. It is now at the top of the
  results, and shows how many filters are set and a way to clear them.
- **The tab bar and the bar above it stay readable while you scroll.** Their
  labels could sit directly over a bright station logo. The stations now fade
  out under both bars.
- **VoiceOver says which station is on.** The current station's row is read
  as selected in Favorites, Search and Listen Now's large-text list.
- **A search result you tap shows that it is playing.** The station started,
  but its row in the results went on looking like the others. The playing
  result now has its name in the accent colour and bars at its trailing
  edge, as rows in Favorites do.
- **Play Last on Apple Watch counts a station once.** When the watch had no recent
  stations of its own and played the one synced from the phone, that play was counted
  twice, which pushed the station up the most-played order on every device.
- **Reduced the risk of iOS closing ShoutKit when you lock the phone.**
  ShoutKit now keeps the library database in the app’s private storage and
  shares a snapshot of favorites with the widget. Existing favorites, recent
  stations and listening history carry over. If background time runs out,
  pending library saves wait until you return to the app.
- **Directory stations and station links with a broken address are left out.** A
  Radio-Browser station whose stream address was garbled (such as
  `https://xn--a.example/`) was listed and could be saved as a favorite, but a backup
  of that favorite would not restore. Those stations are now skipped, and a shared
  station link drops such an address. The rest of the list is unchanged.
- **Playlists and backups refuse the same broken addresses as "Add station by URL".** A
  station address whose internationalized host name was garbled (such as
  `https://xn--a.example/`) could be played from a playlist or restored from a backup,
  but not added by hand. It is now skipped everywhere, so the next server in a playlist
  is tried instead. A playlist entry with a login in its address is skipped even when
  the login is written in an unusual way.
- **Station links keep their tags.** A shared station link whose first tag was an
  invisible character lost or changed tags when it was opened and shared again.
- **Restoring a favorites backup only adds stations that can play.** A backup file can
  come from anywhere, and a favorite in it whose address was not a web address (such as
  a `file:` link) was added and synced to every device. Those are now left out, artwork
  that is not `https` is dropped, and a favorite with a blank name is skipped.
- **Genres are listed once.** Two directory tags that read the same once capitalized
  (`rock` and `Rock`) showed as two Rock genres. With a SHOUTcast key, a station or
  genre the directory listed twice now shows once, blank ones are dropped, and a
  negative listener count or a zero bitrate is no longer shown.
- **An error from being offline goes away when you come back.** If Listen Now, a genre,
  or a search failed while the connection was down, the error stayed until you tapped
  Try Again. Returning to ShoutKit, including from turning Wi-Fi back on, now loads
  them again. On Apple TV, the Popular Stations shelf and Search do the same.
- **A station that never starts no longer shows "Connecting" for good.** A stream
  that neither played nor failed was never given up on, and in a playlist it kept the
  next server from being tried. It now gets 30 seconds from the moment it starts,
  however often it reports that it is still buffering.
- **A playlist link added by URL keeps working.** Adding a station by an `https`
  playlist link now saves the link itself, rather than the first stream inside it,
  whose address can carry a session key that later expires. `http` playlist links are
  still saved as their first stream, so Apple TV and Apple Watch can play them.
- **Logs no longer record full stream addresses**, which can carry a listener's key.
  Only the server's name is logged.
- **Song titles are not read from the wrong bytes** when a server announces its
  metadata interval as `+16` or similar. Only a plain number is accepted.
- A station that iCloud had briefly copied twice no longer shows twice on Apple TV
  or Apple Watch.
- **A station that keeps hanging up is no longer retried forever.** Each time a stream
  started playing again, the reconnect attempts were refilled, so a station that drops
  a few seconds after every rejoin never stopped trying. A drop within 30 seconds of
  playing now counts against the same three attempts; after that, the error and its
  Retry button show.
- **One bad station record no longer empties a search or the genre list.** A record
  with a field of the wrong type is kept without that field, and one with no station ID
  is skipped, instead of failing the whole page. A directory server that answers with a
  web page or an empty body, or with more than 4 MB, now fails over to the next server
  instead of showing an error.
- **Saved Listen Now stations count as stale after the clock is set back.** The saved
  copy looked newer than it was and skipped the refresh until the clock caught up.
- **The Quick Play widget no longer shows a station as playing after the clock is set
  back.** If ShoutKit was closed without stopping, the widget kept showing the station
  until the clock caught up, plus 20 minutes. It now shows the quick-play tile instead.
- **Adding a station from a playlist with a broken first entry.** A `.pls` or `.m3u`
  whose first entry was not a full address, such as `http:/live.mp3`, saved a station
  that could never play. That entry is now skipped for the next one. Typing `[]` as a
  stream address is refused instead of being saved, and a station is never left
  without a name.
- **Stream metadata no longer shows as a track title in two more cases.** Text like
  `key="value"` sent in a title or artist field, or left alone before a dash with no
  title after it, is hidden like other unreadable metadata.
- **Two crashes on malformed input.** A MetricKit report with a launch histogram whose
  sample counts don't fit in an integer crashed the app when it arrived, and again each
  time saved reports were read. Such a histogram is now skipped. A stream whose
  metadata interval changes to a smaller one mid-stream no longer crashes playback.
- **AirPlay from the Mac.** Choosing an AirPlay speaker in the Mac app could leave
  playback silent, and several speakers at once could not play. The Mac version now
  uses an output that takes part in AirPlay 2. Track titles follow the audio you hear.
  iPhone, iPad and Apple TV are unchanged.
- **A station played on two devices before they sync stays in Recently Played.** If one
  device had played it again in the meantime, each device could keep its own copy and delete
  the other's, and the station disappeared from recents on both. The newest play time and
  every play are kept. Devices still on an older version can do this until they update.
- **Track titles keep their apostrophes and semicolons.** "Don't Stop Believin'" no
  longer shows as "Dont Stop Believin", and "Earth; Wind & Fire" is no longer cut to "Earth".
- **Unplugging headphones while a dropped stream reconnects pauses it.** The reconnect used
  to carry on through the speaker, or leave the player spinning. Plugging back in resumes.
- **A favorite added on two devices before they sync is kept.** If one device had reordered
  its favorites, each device could keep the other's copy and delete its own, and the station
  disappeared from both.
- **Pausing, or the sleep timer ending, no longer hides a playback error** behind a plain
  play button, and Retry gets the full set of automatic reconnects.
- **Adding a station by URL accepts more playlists:** an `.m3u` entry written as a path
  relative to the playlist, a playlist saved with a byte-order mark, and an address whose
  query contains another URL.
- **Background listening should warm the phone less.** A locked-screen stream was decoded at 44.1 kHz and then converted again to the iPhone's 48 kHz route, on every audio callback, for the whole session. Playback now decodes at the route's own rate, and the audio hardware is asked to wake less often. The level meter, the lock screen, and reconnects are unchanged. A sleep-timer countdown no longer ticks once a second while the screen is off, and choosing the Normal equalizer removes the equalizer instead of leaving it running flat.
- **Switching stations no longer risks crashing while the previous player is torn down.**
  A live stream that advertises a length shorter than its own header no longer does
  either, and a reconnect whose first request fails is retried. The fixes are in
  AudioStreaming 1.5.0, which the playback engine now uses.
- **Background refresh is not reported as failed when only the station list fails.**
  A directory error while fetching popular stations marked the whole background wake as
  failed, even when your favorites and the Quick Play widget had refreshed. iOS uses that
  result to decide how often to give ShoutKit background time. A wake now reports failure
  only when iOS stopped it early. (#283)
- **Siri and Shortcuts suggest your favorites in your order.** After you reordered
  favorites, Siri, Shortcuts and Spotlight still offered them newest-added first. They now
  follow the order on the Favorites screen. (#281)
- **Listen Now no longer crashes on a station played on two devices.** With iCloud sync
  on, the same station can briefly have two Recently Played entries until ShoutKit
  merges them. Listen Now crashed if it drew in that moment. It now shows the most
  recent play, and playing the station again merges the two entries. (#282)
- **Genre chips come back after a failed load.** When the station list was
  saved and the genre list was not, Listen Now kept the stations and left the
  chips empty for up to six hours. It now fetches just the chips, and leaves
  the station list as it was.
- **Unplugging headphones while a station is still connecting pauses it.**
  The pause already happened once audio was playing or buffering. During the
  moment before that — the screen still says Connecting, but the stream has
  started — the station kept going on the built-in speaker. It now pauses,
  and plugging back in starts it again.
- **The Quick Play widget no longer plays a different station.** If you set
  the widget to a favorite and later remove that favorite, the tile played
  whichever favorite was left at the top of the list. It now says the station
  is gone and waits for you to pick another. A widget you have not configured
  still plays your first favorite.
- **Changing region no longer shows the previous region's stations.** The
  saved list already refetched after a region change. For about a minute
  after that, the in-memory copy could still hand back the old list. It now
  follows the region too.
- **A brief dropout no longer dips the volume.** Coming back from a short
  buffer underrun used to cut the audio and fade it back up, because that
  fade runs for a fresh start, a resume, and a reconnect. It now runs only
  for those.
- **Repeated titles no longer rewrite listening history.** A station re-sends
  the current song's title for as long as it plays. When the catalog has no
  art for it, each repeat was saving the library on the main thread. The
  lookup can still retry, but an unchanged miss does not touch history or the
  lock screen again.
- **Old Shoutcast stations start cleanly.** Some stations put their real headers
  in the stream body. When those headers arrived in more than one piece, the
  first piece was played as audio, and a body that started like a header but
  never finished one kept every following byte in memory for the rest of the
  session. Headers are now assembled before any audio is played, and a block
  that never ends is given up at 8 KB.
- **Filtered searches fill the list.** With a bitrate, tag or country filter on, a directory
  that filters on the device could return a short or empty list when the first matches failed
  the filter. It now looks further before giving up. Radio-Browser, the default directory,
  filters on the server and was not affected. (#259)
- **A rejected SHOUTcast key fails at once.** A 4xx answer from the optional SHOUTcast
  directory was retried twice before the error showed. Only timeouts (408), rate limits (429)
  and server errors are retried now. (#258)

### Removed
- **Station prewarming** (`prewarmStations`, internal-only, never enabled). Measured on
  2026-11-14, it made no difference to how fast a station starts.

### Not yet enabled
- **CarPlay** is built, as a list of favorites and recents, and cannot be opened. Apple has
  not granted this team the CarPlay audio entitlement it needs.

## [0.4.0] — 2026-11-01

First public release of Holmdel, the app, and of ShoutKit, the MIT-licensed radio library
under `Packages/`. 0.1.0 through 0.3.0 were internal milestones; the features recorded in
those sections are in this build. A draft of the notes below was opened on GitHub on
2026-09-02 from the 2026-08-30 tag and was never published. Everything merged after that
draft is included here.

Features that are built and still switched off are listed under **Not yet enabled**. They
are not part of what this release turns on.

### Added

- **Favorites backup.** Settings → Favorites Backup exports and imports favorites as a JSON
  file. Import merges by station id: favorites already on the device keep their order, and
  new ones append. Recents and recently heard tracks stay on the device and are not in the
  file
- **iPhone app icon.** The home-screen icon is the Icon Composer beacon (a radio mark on a
  blue gradient), in place of the generated placeholder. The Apple Watch and Apple TV icons
  are still their earlier artwork

### Changed
- **Holmdel now runs on Mac.** The main app has a Mac Catalyst destination with the same
  library, search, and playback experience as iPhone and iPad. iOS-only Live Activities,
  widgets, and the embedded Watch app stay out of the Mac build
- **Menus now grow out of the button you pressed.** The sleep timer's duration list used to
  fade in as a panel over the top of its own button, and long-pressing a station squared off
  the corners of the card under your finger before its menu appeared. Both now animate out of
  the control you touched and settle back into it
- **Picking a genre slides the highlight across.** In Search, the selected genre chip used to
  blink off one chip and on at another. The highlight now travels to the chip you tapped. The
  "removed" banner on Listen Now also forms in place instead of sliding up the screen
- **Station artwork stopped looking blurry.** Many stations publish a small logo, and the app
  was stretching those across a full tile, which made a good half of the grid look out of
  focus. Small logos now appear at a size they actually hold, resting on a soft wash of their
  own colours. Stations with no artwork at all get a card in a colour of their own with their
  initials on it, instead of the same grey radio icon every other artwork-less station had
- **Listen Now shows every station as artwork.** The screen used to put ten stations in a
  side-scrolling strip of covers and then list the rest as small rows underneath — the same
  list twice, in two shapes. It is now one grid, and every station gets the same large cover
  the first ten used to get to themselves
- **The play button on the Now Playing screen is much bigger.** It was a circle with a lot of
  empty space either side of it; it now stretches across the row between the heart and the
  sleep timer, so the control you press most is the easiest one to hit. Favorite and sleep
  timer are unchanged
- **The mini player at the bottom of the screen is just the station and play/pause now.** The
  heart moved out of it — it sat right beside play/pause in a bar the height of a single row,
  which made both easy to hit by mistake. Favoriting is on the Now Playing screen, and in the
  menu you get by pressing and holding any station. A favorited station now shows a small
  heart on its cover in the grid
- **The Favorites tab is shorter.** Recently Heard listed every track the app had ever seen,
  below everything else, so the more you used the app the more scrolling it took to reach
  anything. It now sits behind a row of its own, under Top Tracks. Nothing was removed
- **The app is now named Holmdel.** ShoutKit remains the name of this repo's MIT-licensed radio
  SDK (`Packages/`); Holmdel is the distributed app built on it. This changes the app's bundle
  identifier (`com.cascadiacollections.holmdel`), its shared app group, and its `holmdel://` deep
  link scheme — a fresh install, not an update, for anyone who had a build under the old identity.
  See `DECISIONS.md` (2026-08-24) and `TRADEMARK.md`.
- **A docs-only or CI-only push no longer ships a new TestFlight beta.** Pushes to `main`
  still archive in Xcode Cloud when they change the app or the libraries. A push that only
  touches GitHub Actions, docs, or the marketing site does not upload. (#229)

### Fixed
- **No motion permission prompt on first launch.** Holmdel asked for Motion & Fitness
  access the first time it opened, before onboarding, even though Spatial Audio is off by
  default and the prompt itself says motion data is used only when you turn it on. It now
  asks only when you switch on Spatial Audio.
- **Now Playing fits small windows on iPad.** In a window only slightly wider than it is
  tall, the artwork took most of the width and the menu, sleep timer and level meter were
  cut off at the edge. Now Playing switches to the side-by-side layout only when the
  controls have room beside the artwork, and stacks them otherwise. (#149)
- **The Apple Watch app keeps playing after the wrist drops.** Background audio had been
  declared on `WKBackgroundModes`, a key watchOS only accepts for session types such as
  workouts, so App Store upload validation rejected the archive. Background audio now uses
  `UIBackgroundModes`, the same key as the iPhone app, and CI checks the built watch bundle
  for that
- **Narrow screens stay readable at the largest text sizes.** On an iPhone SE-sized layout
  with accessibility text sizes, station captions wrap to two lines, the Recently Played
  shelf keeps the next tile in view, and the mini player's second line follows the tab bar's
  own text-size cap. Now Playing already scrolls

- Coalesce concurrent album-art lookups into one request and reject malformed artwork URLs.
- **Pause now always means silence, even while a station is connecting or switching.** Late
  callbacks from an old connection can no longer restart audio, replace the current station's
  status, or trigger another retry after the listener has paused. Switching stations also stops
  the outgoing stream before the next address is resolved
- **Failed and stalled streams explain what is happening and offer the right next action.** The
  player now shows reconnecting while it retries, gives up sooner when a stream is stuck, and
  changes its main control to Retry for failures that need a tap. An iOS audio-system reset also
  stays stopped until the listener chooses to resume
- **Now Playing remains usable in landscape and with larger text.** Its content scrolls when it
  needs more room, controls adapt to compact heights, and error controls expose accurate VoiceOver
  labels instead of announcing Play or Pause for a retry or dismissal action
- **The app no longer quits if the audio system restarts while a station is failing to
  connect.** iOS occasionally restarts its audio system out from under an app, and Holmdel
  rebuilds its player when that happens. If a station happened to be in the middle of
  retrying a dead or timing-out stream at that moment, the app closed itself instead of
  recovering
- **Stations in the Home Screen widget open the app again.** Renaming the app changed the
  link the widget hands to iOS, but not the link the app was listening for, so tapping a
  station in the widget opened nothing — or an older copy of the app, if one was still
  installed. The same break affected Shortcuts and shared station links
- **Wide station logos are no longer cut in half.** A logo shaped like a banner rather than a
  square was cropped to fit, which sliced the station's own name out of the middle of it. The
  whole logo is now shown
- **Genres appear the moment you open Search.** The list used to arrive a beat after the
  screen did, so Search opened to an empty space that filled itself in. It now starts with a
  set of genres already there, replaced by the live list as soon as it arrives — and if that
  list can't be fetched, the genres you can browse stay on screen instead of vanishing
- **Bluetooth car stereos are offered album art only once the image is in hand.** In a car,
  artwork either stayed frozen on whatever had played before Holmdel or never appeared at all —
  not the track's cover, not even the station's own. Two things were behind it. A change meant to stop artwork downloads from
  competing with the audio stream put them in the queue the system deprioritizes hardest, so while
  a station was playing the image often never arrived at all. And when you started playing, or
  switched stations, the app told the car about artwork it hadn't downloaded yet — a car asks for
  cover art once and doesn't ask again, so that one request was spent on an image that wasn't
  ready. Artwork the lock screen, Dynamic Island, and car are waiting on now downloads at normal
  priority, and the app waits until it has the image in hand before announcing it, in every case
  rather than most of them. In-app artwork still yields to the stream, which is what that change
  was for. A car has not yet confirmed this; that check is issue #147
- **Artwork recovers after a tunnel or a dead cell instead of staying blank for the rest of the
  drive.** If a cover failed to download once — no signal for a moment — the app gave up on that
  image until you stopped playback entirely, so a station could go the whole drive with nothing.
  It now retries a few times over a couple of minutes, and picks the artwork back up when signal
  returns

The notes below are the 2026-08-30 draft, corrected where they described a feature that stays off.

### Fixed
- **Playback no longer pops when it rejoins a station after Siri, a TTS announcement, or a
  phone call interrupts it.** Live radio has no position to resume from, so every rejoin
  reconnects at the live edge — but it used to do that at full volume, which read as an
  audible click or jump-cut. It now fades in over a third of a second instead
- **Album art no longer shows as a broken/undefined image on Tesla right after the first
  track of a stream starts.** A station with no artwork of its own had nothing on screen yet
  when the first track's album art resolved, and that "nothing yet" state was mistaken for the
  one case where advertising unfetched art immediately is fine (switching stations). The art is
  now held back until its bytes are actually in hand, same as every other track boundary
- **Spatial Audio no longer crashes the app on launch.** The feature's head-tracking touches
  `CMHeadphoneMotionManager` at bootstrap regardless of whether Spatial Audio is turned on, but
  the app's Info.plist never declared `NSMotionUsageDescription` — iOS aborted the process on
  every launch as a result. The missing usage-description key is added
- **The Apple Watch app now actually installs with the phone app.** It has been built, tested,
  and listed in the README for a month, and no one could get it: nothing bundled it into the
  iPhone app, so there was nothing for your watch to install. It ships inside the app now,
  along with its "Play Last" complication
- **Stations that broadcast a fixed-length programme no longer repeat themselves.** A station
  like NPR's hourly newscast played through to the end and then started over — several times,
  before stopping with an error. The app treated the end of a broadcast the same way it treats a
  live stream dropping, because to a player those look identical. It can tell them apart now: a
  programme that finishes stops, and the play button replays it. If you *want* it to start over,
  Settings → Playback → **Loop Finished Broadcasts** does that; it's off by default, and it has
  no effect on continuous stations, which never end on their own

### Changed
- **VoiceOver now reads the sleep timer's remaining time.** The button announced only that a
  timer was running — the countdown was on screen and nowhere else, so the number that matters
  was available only if you could read it. It now says how long is left, to the nearest minute
  (updating it every second would make VoiceOver talk over itself)
- **The play/pause button grows with your text size.** It was pinned to one size no matter how
  large you set text. It's the main control on the Now Playing screen, and if you've turned text
  up, the buttons were probably hard to hit too
- **Station and track are announced together.** VoiceOver used to stop on the station name, then
  again on the track — on both the Now Playing screen and the mini-player. They're one thought,
  and the second half means nothing on its own
- **Three tabs instead of four**: Browse showed the same popular stations as Listen Now — as a row
  of cards and then again as a list right underneath — and offered the same genre chips as Search.
  Listen Now now carries the full station list under a **More Stations** heading (the stations that
  aren't already in the row of cards above it), and genres live in Search. Nothing is gone: every
  station, genre, and control is still one tap away, just not two places at once
- **Genre chips browse the genre**: tapping "Jazz" in Search used to search for stations whose
  *name* contains "Jazz". It now asks the directory for stations that actually are jazz, and the
  tapped chip stays highlighted so you can see what you're looking at. Clear the search field to
  get back to the full genre list
- **Now Playing is easier to hit**: Stop used to sit right next to play/pause, so a slip ended the
  stream and closed the screen. Play/pause is bigger and centered now, with the favorite heart on
  one side and the sleep timer on the other; Stop and "View in Apple Music" moved into the **⋯**
  menu next to the station name. AirPlay sits on its own at the bottom
- **Recently Played reads correctly at every text size**: the section on Listen Now was drawn at a
  fixed row height, so the last row clipped once you increased text size. To remove a station from
  the list, press and hold it and choose **Remove from Recently Played** (the swipe is gone); the
  **Undo** banner now appears above the mini-player instead of behind it
- **Better contrast in Dark Mode**: the blue accent and the favorited heart were a single fixed
  color tuned for a white background, which left them dim on a dark one. Both now have a dark-mode
  appearance, and station cards use the system's paired background colors so they stay visibly
  distinct from the surface behind them in both appearances
- **Artwork prefetch backs off when the battery is low or data is limited.** Rows about to
  scroll into view still get their thumbnails ahead of time. That look-ahead stops in Low Power
  Mode and on a constrained or cellular network, because it is a guess about what you will scroll
  to next. Artwork for stations on screen, the station directory, and playback are unchanged.
  Opening connections to top stations at launch is a separate switch and stays off; see
  "Not yet enabled"
- **Stations are there the moment you open the app**: Listen Now now saves the
  station list to disk and paints it instantly on the next launch, instead of showing
  "Tuning in…" while the directory answers. Within six hours of the last successful update the
  saved list is used as-is and no request is made at all, so opening the app repeatedly shows the
  same stations rather than a reshuffled ranking. Pull to refresh (or leave the app for a few
  hours) to get a fresh list
- **The station list survives losing your connection**: if the directory can't be reached, the
  saved stations stay on screen with a short "showing saved stations" note, rather than being
  replaced by a "Directory Unavailable" page. The error page now only appears when there's nothing
  saved yet — a first launch with no connection. Favorites, recents, and playback were already
  offline-capable and are unchanged. Genre chips still need a connection
- **iOS 27 now-playing surface**: on iOS 27 the lock screen / Control Center / Dynamic Island
  now-playing surface is driven by the new typed `MediaSession` / `RadioContent` framework instead
  of the legacy `MPNowPlayingInfoCenter` bridge; iOS 26 is unchanged. Transport controls, artwork,
  and live track metadata behave the same — the change is internal, selected by OS version
- **Smoother list scrolling**: the Listen Now and Search station lists now prefetch artwork for
  rows about to scroll into view, so thumbnails are decoded ahead of time instead of stalling as
  each row appears. Repeated loads of the same artwork are also coalesced so a prefetch and a
  visible row never fetch the same image twice

### Added
- **Search filters.** Search can narrow stations by minimum and maximum bitrate, a tag,
  and a country code, using Radio-Browser's own query fields. Genre chips still browse a
  genre rather than searching for its name
- **Top Tracks**: the Library tab now shows your most-played songs — over the last week, the
  last month, or all time — with cover art where it's available, right alongside Recently
  Heard
- **Apple TV app**: Holmdel on tvOS, built for the Siri Remote — a now-playing banner over
  Recent and Popular station shelves, with play/pause and stop, and the system Now Playing panel
  (TV button) showing artwork and responding to the remote's transport controls. It runs the same
  audio engine as the iPhone app, so the current track's title and artist appear alongside the
  station name; stations that send no track information show their genre instead. Recents come
  from the Apple TV itself — there is no sync with your phone
- **Home Screen quick-play widget**: a small/medium Home Screen widget that plays a favorite
  station in one tap. Long-press → **Edit Widget** to choose which favorite it plays (it falls back
  to your first favorite until you pick one); tapping the tile opens Holmdel straight onto that
  station and starts playback via the same `holmdel://station?…` deep link Shortcuts uses. The app
  mirrors your favorites to the widget through the shared App Group and refreshes it whenever the
  list changes or is reordered
- **iPadOS support**: on iPad the root tab bar adopts the sidebar-adaptable style (an Apple
  Music-style sidebar with a built-in toggle back to a top tab bar; iPhone is unchanged), and the
  station lists in Listen Now, Browse, and Search flow into adaptive multi-column grids on wide
  layouts — full-screen iPad, Split View, and Stage Manager — instead of stretching rows across
  the whole window. The app already declared both device families and all four iPad orientations,
  so multitasking and rotation worked before; this makes the layouts native to the space
- **Reorderable Favorites**: the Favorites tab now supports drag-to-reorder. Tap **Edit** (or
  long-press a row) to drag favorites into any order; the arrangement is persisted across launches
  via a new `sortIndex` on the favorite. New favorites append to the bottom so they never disturb
  your ordering, and existing users' lists are re-based from their previous newest-first order on
  first launch, so nothing looks different until you reorder.
- **Album art discovery**: when ICY stream metadata contains both artist and title, the app
  queries the iTunes Search API (keyless, best-effort) and shows the resolved album artwork in
  the Now Playing hero, mini-player thumbnail, and lock screen / Control Center. Falls back to
  the station's own artwork if the lookup fails or returns no result. Opt-out via
  **Settings → Privacy → Fetch Album Artwork** (defaults on)
- **Open in Apple Music**: long-press the Now Playing artwork to reveal **View in Apple Music**,
  which opens the matched song in the Apple Music app (or its web player). The link comes from the
  same iTunes Search lookup that resolves album art — no extra network request — so it honors the
  same **Settings → Privacy → Fetch Album Artwork** toggle. The menu appears only when a link is
  found for the current track
- Settings → About shows the build's short git commit next to the version (`0.2.0 (12) · a1b2c3d`),
  so a beta tester's screenshot maps to an exact source revision for bug repro. Stamped at build
  time via the `GIT_COMMIT_SHA` setting; the line stays clean (no commit) for local dev builds
- On iOS 27, lock screen / Control Center / Dynamic Island playback now uses the new NowPlaying
  framework (`MediaSession` + `RadioContent`, WWDC26) with system-managed artwork loading;
  iOS 26 devices keep the proven MediaPlayer path. Selected at runtime — deployment target is
  unchanged
- 0.3.0 release plan (`docs/releases/0.3.0.md`): iOS 27 platform adoption — App Intents entity
  schemas for the new Siri, quick-play widget, and an iOS 27 QA checklist
- **Station Spotlight discoverability**: `StationEntity` now conforms to `IndexedEntity`, and
  the app pushes known stations (favorites, curated, recents) into Spotlight's semantic index
  once per launch, so Siri and system search can resolve "play ⟨station⟩" for a station played
  in a previous session, not only ones searched or played this run. iOS 27's newer
  `AssistantSchema`/`@AssistantEntity` macros are deliberately not adopted yet — their generated
  conformances are `@available(iOS 27, *)` only, which would make `StationEntity` unavailable
  below iOS 27 while the deployment target stays 26 (see `DECISIONS.md`)

### Changed
- **Tighter playback error → user-message mapping**: `PlaybackError` gains two new typed cases —
  `.noInternet` and `.stationNotAvailable(errorCode:)` — mirroring Pocket Casts iOS's
  `PlaybackManager.PlaybackError` pattern. Each case now carries `userMessage` (full-length,
  for the Now Playing screen) and `shortUserMessage` (compact, for the mini player and lock
  screen) computed directly on the type; the UI layer no longer interprets raw error codes or
  supplies fallback strings. `AVPlayerAudioOutput` translates `PlaybackFailure` into the
  appropriate typed case instead of collapsing to `.streamFailed(String)`. `RadioDirectoryError`
  gains the same `userMessage`/`shortUserMessage` pair so `.directory` errors delegate cleanly.
  The mini player now shows the typed short message (e.g. "No connection", "Unavailable") in
  place of the previous hardcoded "Tap to retry"
- **Typed playback failures**: `PlaybackState.failed`/`AudioStatus.failed` carry a new
  `PlaybackError` (`.streamFailed`/`.directory`) instead of a raw `String`, mirroring
  `RadioDirectoryError`'s `errorDescription`/`isRetryable` shape. The bounded auto-reconnect now
  asks the error itself whether a failure is retryable rather than special-casing
  `RadioDirectoryError` inline. No user-visible behavior change
- Adopted swift-async-algorithms (Apple-maintained, Apache-2.0, pinned to a stable release;
  recorded in `THIRD_PARTY_LICENSES.md` and shown in Settings → Licenses), revisiting the
  FOSS audit's initial rejection: `removeDuplicates()` replaces two hand-rolled
  duplicate-suppression loops, and Search's 300 ms debounce
  moves from a cancel-and-resleep task to a query stream with `debounce(for:)` — behavior
  unchanged (see `DECISIONS.md`)
- Adopted the first two third-party dependencies after a FOSS audit (both Apple-maintained,
  Apache-2.0, pinned to stable releases; recorded in `THIRD_PARTY_LICENSES.md` and shown in
  Settings → Licenses): swift-algorithms replaces RadioDirectory's three hand-rolled
  de-duplication helpers with `uniqued(on:)`, and swift-collections replaces the Now Playing
  artwork store's dictionary-plus-eviction-order bookkeeping with an `OrderedDictionary`.
  Candidates evaluated and rejected as not paying for themselves: Nuke, GRDB, Defaults,
  Alamofire, and initially swift-async-algorithms — adopted after the wider re-score above
  (see `DECISIONS.md`)
- **Runtime memory hygiene for older devices**: all artwork is now decoded at the size its
  surface actually needs (ImageIO downsampling) instead of the server's native resolution —
  including the lock-screen artwork that stays resident while listening in the background.
  List, card, and mini-player thumbnails moved from `AsyncImage` to a shared thumbnail
  pipeline whose decoded-image cache auto-evicts under system memory pressure; the Now Playing
  artwork store likewise purges when the system signals pressure. The shared URL byte cache is
  explicitly sized (2 MB memory / 64 MB disk), shifting raw-byte caching from RAM to disk and
  letting artwork survive relaunches
- **Background battery hygiene**: playback left paused for 10 minutes now releases the player
  and the audio session (lock-screen controls keep working — play restarts the live stream),
  instead of holding the `audio` background assertion for as long as the app stays paused.
  A stream that stalls buffering for over 30 seconds is parked as paused instead of
  retrying the network indefinitely in the background
- Album-art lookups now also cache definitive catalog misses, so a track iTunes doesn't know
  no longer re-queries the API on every ICY repeat; Now Playing artwork is fetched and decoded
  once per URL and shared across the backdrop, hero, and tint views (previously three decodes)

### Fixed
- **Album art is ready before a Bluetooth track change is announced**: track titles and artists were arriving
  fine, but the artwork either never changed or stayed on whatever was playing before Holmdel —
  an album cover left over from Apple Music, for instance. A car receives cover art on a separate,
  slow channel *after* it is told the track changed, so it needs the image ready at that moment and
  it needs to be told once, not twice. Holmdel was doing neither: it only started downloading
  artwork when the system asked for it (with a forced network round-trip in front of every
  request), and it announced a track change twice per song — once with the station's logo the
  instant a new title arrived, then again with the real cover a moment later. Artwork is now
  downloaded and held in memory before the track change is announced, and the announcement happens
  once, with the cover already in hand. The station's own logo still stands in for tracks with no
  cover art, and lock-screen behaviour is unchanged
- **Stations that stream over plain http now play**: a misspelled App Transport Security key meant
  the app's cleartext exception was silently ignored, so any station whose stream isn't served over
  https was blocked by iOS before a single byte arrived. A large share of the Radio-Browser and
  SHOUTcast catalogue is http-only, and those stations simply failed to start. Everything Holmdel
  itself talks to — the directory, artwork, the album-art lookup — remains https
- **Scrolling a carousel or swiping a row no longer jumps you to another tab**: a swipe-between-tabs
  gesture on the root view ran alongside, rather than instead of, whatever you were actually
  swiping, so dragging the Popular Stations carousel, swiping a station away in Favorites or Listen
  Now, or swiping back from a genre could all switch tabs. Tabs are now changed by tapping them, as
  in Apple Music
- **Search no longer gets stuck on the spinner**: typing a trailing space (or accepting an
  autocorrection) while a search was still running cancelled it without starting a new one, leaving
  the spinner up until the query was edited again
- **Notifications, calls, and Siri no longer strand your station**: an ordinary notification now
  ducks live radio for its sound instead of pausing it outright, and when a real interruption
  (call, alarm, Siri) ends, playback comes back even in the cases where iOS doesn't tell the app
  it should — as long as nothing else has started playing meanwhile and the interruption was
  short. Pausing during a call still means paused when it ends, and an interruption that starts
  while you're already paused can no longer cause playback to start itself later
- **Playback survives the system refusing the audio session**: resuming right after a call or
  Siri could leave the app showing "playing" with no sound, because the audio session activation
  failed and the failure was ignored. Activation is now verified and retried briefly, and a
  stream is only started once the session is really active — otherwise it reconnects
- **An audio-server restart no longer needs an app relaunch**: if iOS resets media services
  mid-listen (which invalidates every audio object in the app), playback used to go permanently
  silent. The player and audio session are now rebuilt and the station rejoined automatically
- Unplugging headphones while nothing was playing no longer replaces an on-screen playback error
  with a silent paused state, or cancels a reconnect that was already in flight
- iOS playback now declares itself as long-form audio (like the watch app already did), which is
  what the system uses for AirPlay 2 routing and volume handling on shared routes
- Strict Bluetooth AVRCP clients are answered with cover art at the pixel size they ask for.
  A car has not confirmed that this is what a Tesla shows; that check is issue #147
- **Playback recovery hardening** (comprehensive bug sweep):
  - Pausing during a phone call no longer auto-resumes playback against the user's wish when
    the call ends
  - A failed stream's dead player is torn down before reconnecting, so pause-then-play after a
    mid-play failure restarts the stream instead of silently doing nothing; the give-up path no
    longer keeps the player and audio session resident behind a terminal "failed" state
  - A stream-endpoint lookup that fails mid-reconnect now uses the remaining retry budget
    instead of surfacing failure immediately, and a failed state can always be retried from the
    mini-player and lock screen (previously the active station was forgotten)
  - Unplugging headphones (or a phone call) while a reconnect was pending no longer lets the
    reconnect fire and resurrect audio on the speaker / mid-call
  - A reconnect no longer blanks the last-known track and artwork from the lock screen while
    the stream re-buffers
  - Out-of-order ICY metadata loads can no longer regress the displayed track to the previous
    song; a transient artwork-download failure at play start no longer leaves the lock screen
    artless for the whole session
- **Play/pause no longer gets stuck after a pause**: tapping play after a pause could do nothing
  at all — no audio, no error — leaving the only way out switching to another station and back.
  The streaming engine refuses to resume a player whose stream is already gone, and did so
  silently, which happened whenever its own state had drifted from the app's: the system stops the
  audio engine for an interruption (call, Siri, alarm) without informing it, and a live stream the
  server closes ends the same way. Now:
  - An interruption pauses the engine as well as the app's state machine, so the two can't drift
  - A live stream the server drops is surfaced instead of swallowed, so the app reconnects rather
    than showing a dead stream as playing
  - A resume the engine doesn't act on within a couple of seconds rejoins the stream — the
    switch-stations workaround, done automatically, for any playback backend
- **Artwork race fixes**: rapidly switching stations can no longer leave the previous station's
  artwork (or ambient backdrop tint) permanently on the Now Playing screen, and a reused list
  row no longer shows the previous station's logo while the new one loads. The ambient backdrop's
  color mesh was vertically mirrored relative to the artwork for small favicons
- **Directory robustness**: PLS playlist and SHOUTcast XML parsing are now locale-independent
  (they could fail entirely on Turkish-locale devices), a `File1=` playlist entry with no value
  no longer produces a garbage stream URL, searches containing `+` (e.g. "C+C Music Factory")
  are no longer corrupted server-side, permanent directory errors (bad API key) surface
  immediately instead of after a retry backoff, and concurrent mixed-limit top-station fetches
  no longer duplicate requests or downgrade a fresher cache
- The now-playing equalizer animation no longer runs while the app is backgrounded or the screen
  is locked. It was the app's only continuous UI render loop (~8 fps); it now rests whenever the
  scene isn't foreground-active, so hours of background/locked playback do no needless UI work
- Resuming after a stream failure (or after pausing while a station was still loading) no longer
  re-logs the station to recents and re-reports the play to Radio-Browser

### Library

ShoutKit (`Packages/`) since the 2026-08-30 tag:

- **Pause stays paused.** `Playback` treats the listener's intent as final for that attempt.
  A late callback from a connection they have already left cannot restart audio, replace the
  current station's status, or schedule another retry. Switching stations stops the outgoing
  stream before the next address is resolved. A stream that stalls while buffering gives up
  sooner. After iOS resets the audio system, playback stays stopped until the listener resumes
- **AudioStreaming 1.4.5.** `PlaybackEngineAudioStreaming` pins `exact: "1.4.5"`. The
  one-second grace period that kept a discarded player alive across a media-services reset is
  gone; the pin moves because that release fixes the upstream timer-lifetime bug the grace
  period was standing in for
- **Album art lookups share one request** per track, and relative or non-HTTP(S) artwork URLs
  are rejected
- **Favorites transfer.** `LibraryStore` exports and imports a versioned JSON document.
  Import skips station ids the library already has and appends the rest, preserving order
- **Deep links use the `holmdel` scheme.** `StationLink.appScheme` matches the app's URL
  type. The widget, Shortcuts, and shared station links all use it
- **Dependency pins** (Apple packages remain Apache-2.0; Factory remains MIT): Factory 3.4.1,
  swift-algorithms 1.2.1, swift-async-algorithms 1.1.7, swift-collections 1.7.2
- **Ranked station lists stop reading once they have enough rows.** `LibraryStore` fills a
  capped favorites-then-recents list (the list CarPlay asks for, and the prewarm candidates)
  and then stops. Order, station-id dedupe, and shared-URL dedupe are unchanged. Prewarming
  itself stays off; see "Not yet enabled". (#231)

### Not yet enabled

Built, tested, and off in Release. Issue #146. `recommendations` was deleted on 2026-08-13
and is not in the app.

- **Geo stations** (`geoStations`, internal-only, off). Region-filtered discovery and the
  precise-location opt-in do not run. The directory cache still stores a region key so a
  later opt-in would not reuse another region's saved stations
- **Station prewarming** (`prewarmStations`, internal-only, off). Launch-time DNS and TLS
  warming of top stations does not run. Artwork prefetch for rows about to scroll on screen
  is a different path, and that path does back off when the device is conserving power or data
- **Live Activity** (`liveActivity`, internal-only, off). The ActivityKit lock screen and
  Dynamic Island surface, including its artwork, is not shown. Lock screen, Control Center,
  and the system now-playing UI are on. Pause-state and artwork races on the dormant Live
  Activity path were fixed in this tree; they have no effect while the flag is off
- **Diagnostics** (`diagnostics`, internal-only, off, and staying off). Settings includes a
  Share diagnostics toggle. Collection also requires the internal flag, so a Release build
  does not subscribe to MetricKit, and nothing is uploaded
- **CarPlay** is implemented as a list of favorites and recents and does not launch. The
  restricted CarPlay audio entitlement is not granted to this team; declaring it broke
  signing, so the entitlement is not in the app

## [0.2.0] — milestone, never released (planned as the first TestFlight beta)

### Added
- **Sleep timer** in Now Playing (15/30/45/60 minutes) with a live countdown; pauses playback
  when it fires so resuming is one tap
- **Settings & About** (gear on Listen Now): a privacy toggle for Radio-Browser play reporting,
  app version, source/issues/support links, and the full license texts in-app
- A first-run welcome screen shown once on first launch
- An app icon
- Infrastructure for community translations (String Catalogs across every package; English only
  for now)
- Keyless station discovery via Radio-Browser: search, genre browsing, popular stations —
  no API key or account
- Apple Music-style persistent mini-player docked above the tab bar, expanding to a full
  Now Playing surface with live ICY track metadata
- Lock screen / Control Center playback controls and artwork
- Lock screen + Dynamic Island now-playing Live Activity. Built in this milestone and
  still off; see the 0.4.0 "Not yet enabled" section. Lock screen and Control Center
  controls are the system Now Playing surface and are part of the app
- Favorites and recents (on-device SwiftData); swipe to remove
- Siri / Shortcuts: "Play ⟨station⟩ on ShoutKit" (the phrase is now "Play ⟨station⟩ on Holmdel")
- Audio-session interruption and route-change handling (calls pause and auto-resume;
  unplugging headphones pauses)
- Retry buttons on recoverable network failures
- Privacy manifest: no tracking, no data collection
- Project licensing (GPL-3.0 app / MIT packages), DCO contribution policy, CI

### Changed
- Bundle identifier is now `com.cascadiacollections.shoutkit`
- Discovery requests are cached and coalesced (single fetch per launch across tabs)
- The featured-station spotlight banner (Listen Now + Browse) is configured off for beta 1 —
  it was a static first-result pick, not editorial content; the card stays behind a flag
  (`BrowseConfiguration.showsFeaturedSpotlight`) for a possible return

### Fixed
- Raw ICY/broadcaster metadata no longer appears on screen. Rather than whitelisting each
  broadcaster's exact field names, the parser now detects the `key=value` wire format
  structurally — single- or double-quoted, separated by `;`, `,`, *or* a bare space — and only
  ever surfaces recognized title-bearing fields — everything else (e.g. Triton Digital-style
  `TrackId=…,length=…,text=…` cue metadata) is suppressed instead of leaking onto the lock
  screen. Covers classic ICY `StreamTitle='…';StreamUrl='…';`, comma/double-quoted
  `title="…",artist=…` (Z100/iHeartRadio), and both comma- and space-separated `text="…"`
  cue metadata (Z100's ad-break marker `text="Spot Block End" amgTrackId="…" length="…"`);
  handles apostrophes in titles (including tricky cases like `Rock 'n' Roll`), unquoted values,
  and case-insensitive keys. Nested dialects unwrap recursively — iHeart wraps whole cue blocks
  inside `StreamTitle=' - text="…" …';` (captured live from Z100) — ad-break markers
  (`Spot Block Start/End`) show the station name instead of a fake title, and anything that
  still looks like `key="value"` soup after unwrapping is suppressed as a last resort.
  Metadata extraction prefers the explicit title item — never a URL item — from the newest
  timed-metadata group
- ICY titles with an empty artist (`" - Title"`) no longer parse the separator into the title

## [0.1.0] — milestone, never released (dated 2026-06-25)

### Added
- Initial scaffold: iOS 26 SwiftUI app shell, modular Swift packages, SHOUTcast directory
  client (key-gated), bundled KEXP streams, basic browse-and-play
