# Decisions

## 2026-12-28 (AudioStreaming pin moves to 1.5.1 plus #174)

**The pin is still a commit.** Upstream `1.5.1` is `f963907737f86c53d8e2616ae308111ee5c78136`, the latest tag. `PlaybackEngineAudioStreaming` now declares `revision: "153c68bf5970d41ed8f3921afdc3c0b60fe1dfbd"` against `https://github.com/KevinTCoughlin/AudioStreaming`, branch `shoutkit/1.5.1-plus-174`. That commit's parent is the `1.5.1` tag. The previous pin was `9ee51418e8974da80361fb8db2a26f3eda8e0147` (`shoutkit/1.5.0-plus-156-169-170-174`, 2026-12-22). Switch the declaration back to an upstream `exact:` tag once [#174](https://github.com/dimitris-c/AudioStreaming/pull/174) is in a release.

**What 1.5.1 contains.** The tag includes [#156](https://github.com/dimitris-c/AudioStreaming/pull/156), with later stall-recovery fixes: a 60 s first-data wait, a known/unchanged length check for non-range resume, and a one-shot gap timer. It also includes [#169](https://github.com/dimitris-c/AudioStreaming/pull/169), [#170](https://github.com/dimitris-c/AudioStreaming/pull/170), and the [#172](https://github.com/dimitris-c/AudioStreaming/pull/172) refactor that moved resume and gap watch into their own types. #156, #169, and #170 were the reason the 2026-12-14 pin stayed on a fork of `1.5.0`; 2026-12-22 added #174 on that same fork. Those three are now in a release, so the fork no longer carries them as unreleased patches.

**What the new commit is.** [#174](https://github.com/dimitris-c/AudioStreaming/pull/174) is still open upstream, so the fork was rebased onto `1.5.1` and kept that pull request. Original author Chrizz Gelbach. `RemoteIOAudioOutput` creates its `AVAudioUnit` asynchronously and used to hold a placeholder unit until then. A player that played right after creation called `start()` on the placeholder; the real unit was never started by that call. The unit is now optional. A `start()` before it exists is remembered and carried out when creation finishes. `pause()`, `stop()`, and `shutdown()` in between cancel the pending start. A lock guards the unit and the pending start. `start()` never waits: creation may need the calling thread. The unit factory can be injected so tests control when creation completes. This is the iOS and tvOS RemoteIO path. Same fix as 2026-12-22, now on top of `1.5.1`.

**Lockfiles were hand-edited.** The three resolved files that pin AudioStreaming (`Packages/PlaybackEngineAudioStreaming`, the workspace, and the nested project workspace) record revision `153c68bf5970d41ed8f3921afdc3c0b60fe1dfbd` and still omit `"version"` because this commit is not a tag. The fork URL did not change, so `originHash` stays. Same shape as 2026-12-22. AudioStreaming's own `Package.swift` is unchanged from the previous pin: same AudioXCFrameworks 1.0.0 ogg and vorbis binaries.

**The license stays MIT.** `THIRD_PARTY_LICENSES.md` names the new revision, branch, `1.5.1`, and #174. The in-app Licenses footer still says the pin is from `KevinTCoughlin/AudioStreaming` until the open fixes are tagged.

**This machine could not run the package tests.** There is no Swift toolchain here. `swift build` and `swift test` were not run. CI's simulator resolve is the check that the revision is fetchable.

## 2026-12-27 (defer background CloudKit writes and keep the store lock covered across post-audio suspension)

TestFlight 0.5.1 (131) hit `EXC_CRASH (SIGKILL)` / `RUNNINGBOARD 0xdead10cc`
again after an 8m 20s session on iPhone OS 27.4 (24D5036l), even after #326
and #340. Thread 0 was parked in the run loop; Thread 12 was inside Core Data
(`NSPersistentCloudKitContainer` / `NSCloudKitMirroringDelegate`) and
`libsqlite3.dylib` with no app or SwiftData frames on the stack. (As in prior
reports, `ogg_*` and `crc_lookup` labels on system library addresses are
false symbolication collisions.)

Five gaps remained in the phone's lock coordination:

1. **Background commits woke uncancellable CloudKit exports.** With iCloud sync
   on, saving listening history on every ICY track change (or refreshed stream
   URLs from background refresh) ran `context.save()` in `.background`, which
   starts `NSCloudKitMirroringDelegate` work on another queue that
   `endBackgroundTask` cannot abort. `StoreLockCoordinator.defersBackgroundSaves`
   (enabled on the phone whenever `ShoutKitModelContainer.isCloudSyncActive`)
   now keeps background edits in memory until the app returns to `.active`,
   reusing the existing deferred-save path.
2. **One expired task poisoned the rest of a background session.** After an
   expiration invalidated the task, `refused` stayed `true` until `.foreground`,
   so later background wakes (`remote-notification`, `BGAppRefreshTask`, Siri
   intents) and the post-audio pause window left CloudKit mirror events
   unprotected. `CoalescedBackgroundAssertion` now distinguishes system refusal
   from expiration, accepts `canRetryAfterExpiration` (checking
   `UIApplication.shared.backgroundTimeRemaining > 10`), and exposes
   `noteBackgroundExecutionRenewed()` for fresh background leases (including
   when streaming transitions from active to paused/stopped/failed).
3. **No tail hold after `noteMirrorEventEnded`.** `endDate != nil` released the
   background task immediately, before trailing Core Data metadata/WAL work.
   When `coversMirrorFollowUp` is on and the last active mirror event ends with
   a live hold (or in the foreground), the coordinator now arms the 1s follow-up
   before releasing that hold.
4. **Unbracketed background `.NSPersistentStoreRemoteChange` work.**
   `LibraryStore.observeRemoteChanges` ran duplicate-merge fetches and saves
   immediately on `.main` while backgrounded. It now records
   `hasDeferredRemoteChange` while `lockCoordinator?.isBackground == true` and
   reconciles once active, before flushing deferred edits.
5. **SwiftUI `.modelContainer` re-enabled autosave.** `HolmdelApp` switched from
   `.modelContainer(services.container)` to
   `.modelContext(services.container.mainContext)` so SwiftUI does not flip
   `autosaveEnabled` back to `true`, `commit()` reasserts
   `autosaveEnabled = false`, and `StoreLifecycleObserver` (in
   `StoreBackgroundAssertion.swift`) hooks UIKit resign-active,
   enter-background, and become-active notifications directly alongside the
   post-audio transition observer.

## 2026-12-25 (Search goes to its top whenever what it shows is replaced)

Scrolled to the end of its results on an iPhone Duo, unfolded, and then
cleared, Search drew nothing: not the genres, and not the next search's
results, until the listener scrolled. After a posture change the outer
`LazyVStack` goes on reporting a height near the old results' (the scroll bar
read "12 pages, 36%" over a genre screen that fits on one), so the old offset
is still in bounds, nothing clamps it, and the new content is above the top
edge. It did the same without the place-keeping of 2026-12-24.

**Search now asks for the top instead of relying on the clamp.**
`keepsScrollPlace(by:startingOverOn:)` takes a value that says what the scroll
view is showing. When it changes, the keeper forgets its item and scrolls to
the top edge. Search passes `SearchViewModel.phase`, which changes for every
replacement: the genres, the spinner, and each set of results. The query was
not used, because the old results stay on screen until the debounce fires and
would have jumped under the listener's typing.

**It is the keeper's job because a scroll view takes one `scrollPosition`**,
and the keeper has it. A `ScrollViewReader` beside it would have been a second
thing moving the same scroll view, unaware of a restore in progress. The top
is let go of after 150 ms, as the keeper's other scrolls are, for the reasons
in the entry below. Until then the keeper's older waits may not release the
position or scroll to the end, or one begun for the old results could drop
the scroll to the top.

**Checked** in the iPhone Duo simulator (iOS 27.3), after seeing the blank
genres and the blank next results on the code before this change (unfolded;
the fold was only tried with the fix). From the end of the results: unfolded
and cleared, then a new search; folded and the search closed; unfolded and the
query added to without clearing it. Each opened from its top. A fold and
unfold in the middle of the results kept the same row at the top both ways.
Like the rest of the place-keeping, it has no unit test.

## 2026-12-24 (iPhone Duo: Now Playing stacks when it has the height, and a grid keeps its place across the fold)

A pass over every screen in the three postures of an iPhone Duo (closed, half
open at 130°, open), in the iOS 27.3 simulator. Two things were wrong and are
changed. The rest is recorded as looked at and left.

**What the Duo gives the app**, measured with a temporary probe that is not
in the tree. The outer screen is 382 × 644 pt of content with an 84 pt
trailing safe area for the status column. The inner screen is 867 × 635 pt
with the same column. Now Playing's sheet is 374 × 636 closed, 459 × 627 half
open, and 653 × 627 open. The fold is a `ReservedRegion` of kind `.division`
at x 455.5, 40 pt wide with 20 pt margins, active only while the hinge is
partly open: not when fully open, and not reported on the outer screen. Half
open, the system already puts sheets and the mini-player in the leading half,
and that needed nothing from the app.

**Now Playing goes side by side only when the container is too short for the
stack** (`NowPlayingLayout.minimumVerticalHeight`, 600 pt). The chooser asked
whether the container was wider than tall and whether a 260 pt column was
left (#149). The open Duo's sheet is 653 × 627: 26 pt wider than tall, so it
went side by side, and drew a 220 pt artwork and its controls as a strip
across the middle of a sheet that was mostly empty above and below. Side by
side exists for an iPhone in landscape, where the stack cannot fit; that is
440 pt of height at most. The stack needs about 370 pt under an artwork of
two fifths of the height, so it fits whole from about 620 pt. 600 is between
the two with room on the landscape side, and at 600 to 620 the stack scrolls
by a few points, which it has always been allowed to do.

**The stack's column stops at 440 pt and is centred**
(`maximumVerticalColumnWidth`). In the 653 × 627 pt sheet the artwork is
centred and 251 pt wide (two fifths of the height; the 280 pt cap of
2026-07-10 is not reached), and the title's leading edge and the play/pause
capsule ran the full width, so the title began 177 pt to the left of the
artwork above it. Capped, it begins 95 pt outside. On an iPhone it is 37 pt
(402 pt wide) to 56 pt (440 pt wide) with a 280 pt artwork, and less on a
narrower one (31 pt at 390): the cap brings the title in towards the artwork
and does not put its edge under it. 440 is wider than any iPhone's column in
portrait (392 pt on the largest), and an iPhone in landscape is side by
side, so no iPhone changes. The same cap applies in an iPad's page sheet and on the Duo's
inner screen held upright. Accessibility text sizes are not capped
(`verticalColumnWidthLimit`): they stack in every container, an iPhone in
landscape included, and the station name and track line need the width more
than they need to sit near the artwork. The first version capped them
too, which review caught.

**A grid comes back to its top item after a size change, not to its offset**
(`keepsScrollPlace(by:)` and `scrollPlaceTargets()`, DesignSystem). The
poster grid is seven columns on the inner screen and three on the outer, so
the same offset is a different station: scrolled so that one row was at the
top unfolded, closing the phone put the row two before it there, and the
error grows with the scroll depth. On Listen Now and Search the modifier
notes the item SwiftUI reports at the top of the scroll view as the listener
scrolls, and once the scroll view's width has held for 300 ms it scrolls
that item back to the top and lets go of it. A rotation is the same change
of width and is handled the same way; so would a resized iPad window be,
which was not looked at here. At
the accessibility text sizes Listen Now draws rows in place of tiles
(`ListenNowStationRows`), and the directory's rows are the targets there;
the Recently Played rows above them are the same view and are not, because
two containers reporting would overwrite each other
(`scrollPlaceTargets(isEnabled:)`).

**It does not leave the scroll view bound to the item.** That is what
`scrollPosition(_:anchor:)` is for, and it was the first form of this: keep
what SwiftUI reports in the binding, and SwiftUI holds that item at the top
through the resize. It held on Listen Now. It went wrong three ways, each
found in the simulator.

- *In Search, an unfold from the middle of the results went to the top.* The
  results are a lazy grid, and in the middle of a posture change its height
  is an estimate: it read 655 pt for 2,644 pt of content, the offset was
  clamped to fit, and the item was not found again. The same unfold with the
  modifier taken out lands near the top too, so there was nothing of
  SwiftUI's to fall back on.
- *Near the end of a list the item is put at the top even when the content
  then ends above the bottom of the scroll view.* Listen Now's 24 popular
  stations are eight rows on the outer screen and four on the inner one, so
  most of the way down the list an unfold left the last rows 108 pt above
  where the list ends, over empty space, until the next drag.
- *Correcting that where it was noticed hung the app.* Scrolling to the
  bottom edge from the geometry callback, at the end of Search's results,
  was reported back through the binding as an item; that item at the top
  was past the end again; and the two went round inside one layout pass.
  Holding the bottom edge afterwards instead made the next search open at
  the end of its results, with none of them drawn.

So the binding's setter only notes the item, and notes nothing while the
width is changing: on an unfold the width goes 382, 466, 382, 867 pt, and
what is reported in between is where the change threw the scroll view. The
width is the view's own (`onGeometryChange`). The container width in the
scroll geometry was tried first and was not reported for every change: one
unfold gave 466 and 382 pt and never 867, the fold back gave nothing, and
deep in Search's results the list was then left five rows early. The
item is put back from a task, after the wait, and only at rest. Where that
leaves the content ending short it scrolls to the bottom edge instead, and a
scroll view found resting past its end for 300 ms is brought back the same
way: at the end of Search's results the restore landed 108 pt past the end a
moment after it had been checked. The position names nothing again as soon
as either has landed. "Past the end" is the visible rectangle reaching
beyond the content plus its bottom inset. The container size
`ScrollGeometry` reports was not usable for this: it read 0 on the outer
screen during a posture change and leaves out the top inset. The cost is a
step that can be seen: for a third of a second after a fold the list is
wherever the resize left it, and then it moves to the row.

**And only once the grid has reached the top of the scroll view.** The first
version followed the item always. SwiftUI reports the first item as the top
one for as long as nothing else is, including while the Recently Played shelf
or Search's filter control is above it, and a fold from near the top of the
screen then scrolled those away. The grid reports when its own top edge has
passed the scroll view's. Until then no item is remembered and nothing is
put back, so the offset is kept, which is right there. The cost is that the
first row is not followed until it is behind the navigation bar, which is
one row of drift at most. The grid says where it is again each time it
appears and never on the way out: clearing on disappearance was tried, a tab
switch is a disappearance, and place-keeping was then off after a visit to
another tab until the listener scrolled back above the grid.

**Left alone, and why.**

- *The large title is drawn over the content after a posture change.* Scrolled
  down, fold or unfold, and "Listen Now" is back at its large size over the
  rows until the next scroll. It does the same with the place-keeping taken
  out, so it is the navigation bar's and not this change's.
- *Grids, lists and the welcome screen span the fold half open.* Keeping
  content out of the 80 pt the division reserves would leave a gutter in a
  grid whose two panes are not the same width (the trailing one is 84 pt
  narrower, because of the status column), and the content scrolls, so
  nothing is ever only under the crease.
- *Now Playing is not an `ArrangementView`.* iOS 27.1's `ArrangementView`
  would put the artwork on one pane and the controls on the other when the
  phone is half open on a table. It is the right API for that, and it is a
  different presentation from the `.large` sheet this app decided on
  (2026-07-11), so it wants its own decision rather than arriving in a layout
  pass. Apple's guidance is to lay out from `ArrangementView` or
  `ReservedRegion` and not from hinge updates, and nothing here reads the
  hinge.
- *Favorites is a full-width list on the inner screen.* It stays a `List`
  for its edit mode (2026-07-11), and a list is at home at that width.
- *The mini-player truncates the station name on the outer screen.* Its
  height is the system's (2026-12-23), the outer screen leaves it about 290 pt
  beside the tab column, and the whole name is one tap away on Now Playing.

**Checked.** In the iPhone Duo simulator (iOS 27.3). On the code that is
committed: Listen Now does not move when folded and unfolded from the top of
the screen; from near the end of the grid an unfold rests where the grid ends,
and folding again puts the same row under the navigation bar (it had been half
behind the bar, so within a row). Unfolded with the second row at the top,
scrolled back up to the shelf and folded, it stays at the shelf. Search, deep
in the results of "rock" with the keyboard up: closed to open and back returns
to the same row (and twice more on the same code with logging in it); from the
end of the results an unfold rests at the end, the app idle, and folding again
is at the end.

On earlier forms of the modifier only, which differ from this one in where
the width is read and how the wait is started: the middle of Listen Now's
grid after a visit to another tab; the offset kept while the grid's header
is still on screen; the rows at an accessibility text size, both ways, and
changing the text size back; Search's filter control staying when folded
from the top after scrolling; a new query after a fold opening from its top.
Now Playing was checked before the place-keeping was rewritten and has not
changed since: all three postures and both screens turned a quarter (outer
landscape is still side by side, inner upright stacks), and the sheet stays
presented through every posture change.

Rotation: on the outer screen, Listen Now turned to landscape and back
keeps the row at the top both ways. Not looked at: an iPad window, an iPad
page sheet.
`NowPlayingLayoutTests` has the three Duo sheet sizes, the outer screen in
landscape, the 600 pt boundary, and the column limit with its accessibility
exemption. The place-keeping has no unit test: it is all SwiftUI scroll
behaviour, and the simulator is where it was exercised.

## 2026-12-23 (Now Playing: the ceiling keeps the hue, and a small logo gets a flat plate)

The two Now Playing items the iPhone redesign entry below left as each
wanting its own change. Measured in the iOS 27.3 simulator on an iPhone 17.
Revises that entry's "holding the hue as well is per-pixel work in the
backdrop and was left" and "the hero for a favicon-sized logo is still an
uneven dark plate".

**The wash is held under a ceiling that keeps its hue.** The stage's
`.darken` layer clamps each channel to 0.45 by itself, so Radio Swiss Jazz's
#F7B222 (41°) had its red brought down and its green left, and the top of the
sheet was #686422 (55°): olive. `BrightnessCeiling` (DesignSystem) scales a
colour by `ceiling / brightest channel`, one factor for all three, and leaves
a colour already under the ceiling alone. `AmbientArtworkBackdrop` takes an
optional `brightnessCeiling` and applies it to whichever wash it draws: the
nine palette colours of the mesh, or, for artwork of 512 px and up, a 96 px
copy of the bitmap with every pixel saturated as the wash always was and then
held. A blur is a weighted average, so no blurred pixel is brighter than the
brightest that went in. Without the parameter the backdrop is as it was. The
top of the same sheet is now #604919, 41°.

**The ceiling on the wash is 0.6, not 0.45** (`NowPlayingStage.washCeiling`),
because the material is drawn over the wash and dims it. Measured at the top
of the sheet with the darken layer off, a wash of 0.45 reaches the screen at
0.34 and one of 0.68 at 0.47; 0.6 is about 0.42, just under 0.45, so the
darken layer has nothing left to do to the wash.

**The `.darken` layer stays, and is still the guarantee.** It is the only
step that sees what the material and the aurora produce, so the arithmetic of
the entry below stands: no channel over 0.45, white at 4.8:1 on the bare
ceiling and 5.4:1 under the gradient. It now only acts where the aurora's
light lifts a channel over 0.45, and a hue bent inside a moving glow is not
an olive stage. If a later OS draws the material brighter, the darken layer
holds the contrast and the cost is a few degrees of hue.

**A shader was built first, and cannot do this.** The plan was a
`colorEffect` in PlayerFeature after the aurora: each pixel of the finished
backdrop scaled by `min(1, ceiling / max(r, g, b))`. It compiled and linked,
and CI would not have needed anything new, since every job that builds the
app already downloads the Metal Toolchain for SwiftUIShaders. It did not see
the backdrop. A shader effect round a view that contains a material is not
given the material's output: with the shader set to show what it was handed,
the colour was black and the alpha ran from 0.06 at the top to 0.27 at the
bottom, which is the backdrop's own legibility scrim and nothing else. The
wash under the material was put through the shader as a separate layer (a
0.45 ceiling there showed as 0.34 on screen, the material's rendering of it),
and the scrim over it as another. Two things follow. The per-pixel step
belongs on the wash, where the pixels are known before anything is drawn, and
that needs no shader, so no `.metal` file was added. And the aurora
(2026-12-21) is not lighting the wash: it is light added to the scrim layer
over the material. It looks the same, and it is why the darken layer has to
stay above it.

**What it costs.** Under bright artwork the lower half of the stage is a
little darker than it was: beside the title a white logo's stage went from
0.34 to 0.30. The darken clamp used to act after the backdrop's own scrim, so
the stage sat at the ceiling all the way down; the wash is now at its ceiling
under that scrim.

White on the stage beside the title, worst pixel, light then dark appearance
(the sheet is the same stage in both): Radio Swiss Jazz's yellow logo 10.6:1
and 10.7:1; NPR 24 Hour Program Stream 12.2:1 and 12.2:1; Radio Swiss Jazz
with an album cover 15.8:1 and 15.4:1; Radio Paradise's near-white logo 9.2:1
and 9.0:1; KEXP's small yellow favicon 10.8:1 and 11.1:1. The brightest part
of any of them is the top of Radio Paradise's sheet, 6.2:1.

**A small logo sits on a flat plate of its own colour**
(`HeroArtworkPlate`). The hero drew a logo too small to fill it over a
blurred copy of itself on the card colour, as a grid tile does. At 280 pt
that was a grey patch round NPR's logo with orange to its left and blue to
its right, on a tile darker than the sheet (0.16 to 0.18 against 0.20 to
0.33). The plate is one colour. Its hue is the logo's average colour,
weighted by opacity so a transparent background does not count as black
(`LoadedArtwork.averageColor`). That is the blurred copy taken to its limit,
so it cannot clash with the logo for the reason a blur cannot (2026-09-03),
and it is not the most common colour: NPR's is whichever of three equal
blocks wins by a pixel. Its brightness comes from the nine palette samples
the wash is made of, halfway between the brightest and their mean, dimmed as
the material and scrims dim the wash and lifted by a quarter
(`base + gain * channel`, 0.08 and 0.53). Measured, plate against the stage at
its top and sides: NPR 0.33 against 0.20 to 0.31, Radio Paradise 0.39 against
0.33 to 0.37, KEXP 0.36 against 0.21 to 0.31, Deutschlandfunk 0.39 against
0.34 to 0.37.

The first version took the brightness from the average as well. The palette
reads a transparent background as black and the average does not, so NPR and
KEXP, whose stages are dark, got a 0.40 plate: a pale slab. A grid tile is a
third the size and keeps its wash (`ArtworkWash`). The station's artwork is
still never its own fallback and the hero is still 280 pt.

**The logo is not drawn larger.** A larger logo, up to 60% of the tile, was
tried at 168 pt. NPR's logo is a 96 px favicon, 32 pt on a 3× screen, and the
120 pt floor already draws it at 3.75 times its size; at 168 pt its edges go
soft, and KEXP's `favicon.ico`, a smear at 120 pt, is a larger smear.
Deutschlandfunk's 128 px logo sat better at 168 pt. Not enough to stretch
every small logo further past the 2.5× that 2026-09-03 set.

**Looked at and left.** A dark logo with a transparent background is still a
dark logo on a dark plate, as it was on the card colour; the plate could turn
light when the average is dark and the bitmap has transparency, and no
station was found to test that on. Carrying an opaque logo's own background
to the tile's edge (a white tile for Radio Paradise) would hide the seam and
put a white 280 pt square on the stage. The plate is tuned for the dark
stage, which is where the hero is drawn in both appearances.

## 2026-12-23 (a station's caption is its first tag that is a genre)

The line under a station's name was the directory's first tag, capitalized.
Radio-Browser has no genre field: it has tags, typed by whoever added the
station and returned in alphabetical order, so the first one is whatever sorts
first. "Classic Vinyl HD" was captioned "1930", France Info "Aac", BBC News
"England". The redesign entry below left this as wanting its own change, and
this is that change. It is based on the redesign branch (#391).

**The rule.** The caption is the first tag `GenreNoise` does not rule out,
printed by the function that prints Search's chips. Two things are passed over
that Search keeps:

- *A decade, while there is a style to print instead.* "1980s, 1990s, hard
  rock" is a hard rock station. A station tagged with nothing but decades
  (".977 80s") keeps the first of them. In Search a decade is something to
  browse, so the chips still offer it.
- *A tag that repeats the record's own `state` or `country`.* "california" on
  Radio Paradise, whose record says California. The record knows where the
  station is, so no list of states and provinces is typed out.

A station with no genre among its tags is captioned with its country, and one
with neither is "Radio", as before.

`GenreNoise` also learned what a per-station caption shows and the top of the
tag list never did: bitrates ("192kbps", "128 kbit/s", "320k"), more stream
formats ("hls", "m3u8", "dab", "flac"), and "national" and "digital". Search
gets these too, since it is one rule.

**Where the rule lives.** `GenreNoise` moved from `SearchFeatureCore` to
`RadioDirectory`, and the label function moved with it as
`StationGenre.label(for:)`. `RadioDirectory` maps the records and cannot
import `SearchFeatureCore`, which depends on it. The alternative was a copy
in each package, and two copies of a word list drift. Both are Foundation
only, so `RadioDirectory` gains no dependency. `GenreCuration` stays in
`SearchFeatureCore`: cutting the list to sixteen chips is Search's question.

**The move changes the rule's license, and the owner agreed to it.**
`SearchFeatureCore` is GPL-3.0-only and `RadioDirectory` is MIT
(`REUSE.toml`), so about 200 lines written for #391 become MIT. They are the
project owner's own and have not shipped. Asked on 2026-12-23 whether the
rule may become MIT by moving, the owner answered "MIT is fine". The way to
have kept it GPL was the one Nuke and the playback engine use:
`RadioDirectory` keeps "first tag" as its default and the app registers the
GPL rule into it at launch. It was not needed.

**When it is applied: both times.**

- *When a record is mapped* (`RadioBrowserDirectoryClient.genre(from:)`).
  `Station.genre` is read in about twenty places and stored in five (favorites,
  recents, favorites backups, the widget's App Group file, station links).
  Fixing the value at the source fixes all of them, and new favorites store a
  real genre.
- *When a caption is drawn* (`Station.displayGenre`). Rows saved by an earlier build still hold the old value, and
  nothing rewrites a favorite. A stored value that is a genre is printed with
  its label repaired ("1980S" reads "1980s", "Edm" reads "EDM"). One that is
  not gives way to the first genre among the stored tags. Recents and cached
  directory lists kept their tags. Favorites did not, so a favorite saved as
  "1930" reads "1930" until it is removed and added again. The own-place
  exception needs the record's `state`, which a `Station` does not keep, so a
  cached "California" stays until the list is fetched again. Seen in the
  simulator over the previous build's cache: Classic Vinyl HD read "Beautiful
  Music" at once, Radio Paradise read "California" until the refresh.

Every surface that prints a genre reads `displayGenre`: the mini-player, Now
Playing, the lock screen and Control Center, CarPlay, the Apple TV and Apple
Watch apps, the Shortcuts subtitle, and the snapshot the app publishes for the
Quick Play widget. The widget itself prints what was published, so it is
corrected the next time the app publishes. What is stored or sent is still
`genre`: favorites, recents, backups, links and the Shortcuts entity keep the
value they were given. The watch and TV apps start the table's warm-up in
their own `bootstrap()`, as the phone does.

Display time alone was not enough: a favorite stores no tags, so there would be
nothing to choose from, and what is stored would stay wrong for every later
build to repair. Mapping time alone left every stored recent as it was.
What a record maps to today is printed unchanged, which a test holds.

**SHOUTcast agrees.** It gives each station one genre in the broadcaster's own
capitals. The client used to pass it through, with "Unknown" when it was
missing. It now takes the same test and label, without capitalizing: "Misc"
and a missing genre are "Radio", "edm" is "EDM", "JPOP" is left alone.

**The cost.** The rule's place-name table is built on first use: 6 ms on an
M5 Mac, measured. Listen Now's first tile would have paid it on the main
thread, so `scheduleLaunchWarmups()` builds it off the main thread. After
that a caption costs about 3 µs.

**Checked against the directory.** 744 stations from Radio-Browser's
most-clicked lists (world, US, UK) on 2026-12-23, 633 of them tagged: 142
captions change. 43 had a first tag that was not a genre, 24 only needed the
label repaired, and the rest are a decade or the station's own state giving
way. 11 tagged stations have no genre at all and show their country.

**Looked at and left.**

- *Cities.* "London" on BBC News, "Monterey", "Brooklyn". The record's `state`
  is England or California, so the own-place rule misses them, and a list of
  cities has no end.
- *Network and owner names* ("Orf", "Bauer Radio", "Capital"). They are true of
  the station and nothing separates them from a genre by spelling.
- *Call signs.* None was a first genre in the 744, and a pattern that catches
  "KEXP" also catches "Kpop" and "Kids".
- *Hashtags* ("#Charts") and a decade with a full stop after it ("70S.").

`Fuzz/` mirrors `RadioBrowserDirectoryClient+Mapping.swift` and
`ShoutcastDirectoryClient.swift`, so `GenreNoise.swift` and
`StationGenre.swift` are linked into the mirror. Both use only Foundation.
The Linux build could not be run on this machine (podman is installed with no
machine set up), so CI's Fuzz jobs were the first compile of them there. Both
passed on the pull request.

## 2026-12-23 (iPhone redesign: more stations a screen, one mark per fact, and a player that stays legible)

Four rounds over the iPhone screens for the next major release. Each round
was built, run in the iOS Simulator, screenshotted in light, dark and a large
text size, and critiqued against the three things a radio listener does:
resume a usual station in one tap, find a specific station, discover something
new. Every round was also critiqued by independent reviewers
who did not see the notes, and the code was reviewed twice with each finding
handed to a second reviewer to refute. The before/after images and the critique history
are attached to the pull request, not committed. What changed, and which
earlier entries it extends or revises:

**The poster grid is three columns on a phone, and the shelf's tiles are a
size smaller.** `ShoutKitLayout.artworkColumns` is `.adaptive(minimum: 104)`
where it was two columns of about 170 pt; a station is recognised from its
logo and name at two thirds of that, and Listen Now's first screen went from
four stations to nine or ten. At the accessibility text sizes Listen Now
draws rows, not this grid (see "Large text" below). `shelfTileWidth` is 96 pt
so the Recently Played shelf does not almost line up with the grid under it.
Extends 2026-09-03 (one poster grid). `posterDecodeSize` drops from 240 to
164, the widest cell the layout now produces: it is also the yardstick for
"is this logo big enough to fill the tile", and at 240 a 400 px logo was
called too small for a 345 px tile. Tile names are one style on the shelf and
in the grid (`shoutKitCardTitle`, 13 pt semibold); two sizes on one screen
bought nothing.

**Listen Now does not show a station twice.** `PopularStationsFilter`
(BrowseFeatureCore) removes from the grid the stations already on the
Recently Played shelf, matched on `Station.id`. Two rules keep it from being
clever. The grid is a function of the shelf as it was when the screen last
settled (appearing, a refresh, returning to the app, leaving or entering a
genre), not of the shelf now: a station played from the grid stays where it
is, and a station that play pushes off a full shelf does not come back,
because either would move the tile under a finger about to tap pause. Only
dismissing a station from the shelf returns its tile at once
(`dismiss`/`restore`); the finger is on the shelf's menu then. And if
removing would leave fewer than six, nothing is removed. The grid is told
the shelf as drawn, so the fifth recent that large text does not show is not
hidden from the grid as well. A different stream
of the same broadcaster is a different station and stays. Extends 2026-08-04
and 2026-09-03.

**The favorite mark on a tile is a red heart on a small white disc.** The
2026-09-03 entry put a badge on the poster so the state stayed visible after
the mini-player lost its heart. As a white heart it was invisible on a pale
logo; on a dark disc it was the heaviest thing on the tile. Moving it into
the caption (round 2) truncated the genre on the 96 pt shelf, and leaving it
off the shelf (round 3) meant "is this one saved?" had two answers depending
on the tile. It is back on the artwork, top trailing, 20 pt, where it costs
the caption nothing and reads on any logo: its own disc is its background. A
row has room and gets a small heart before its metadata line, in the
highlight colour (`shoutKitHighlight`, which lifts to pink in dark; the
tile's is the fixed `shoutKitSavedHeart`, because its disc is always white).
A row had no mark for a saved station before. The
accessibility label and the context menu still say which it is.

**A row no longer ends in a play glyph.** The whole row is the button. The
trailing edge shows state only for the current station: bars while playing,
still bars when paused, a spinner while connecting. Only that row gives up
width for it: holding the slot on every row, so a name would not re-truncate
when its station started, cut "NPR 24 Hour Program Stream" short beside
empty space on every screen it appeared on. The current station's row has
the selected trait, which is how VoiceOver hears what the tint and the bars
show. `StationRow` takes
`showsCardBackground`; a list that gives its rows a surface (Favorites) or
separates them with hairlines (Search results, Listen Now at large text)
turns the row's own card off, and the current station is then marked by its
tinted name and the indicator alone. Favorites is a grouped list with no
header on its first section, and its other sections use the header Listen
Now uses (`SectionHeaderView`), not a form's grey capitals; Search results
are plain rows, eight to a screen where there were seven cards. A row with no
card is pulled out by its own leading padding (`StationRow.leadingPadding`)
so its artwork is on the margin the headers and the search field are on, and
its whole width is the target (`contentShape`): a plain button with a clear
background was only tappable where it drew.

**A row is told when its station starts.** `PlaybackController.phase(for:)`
returned `.idle` at a guard on `activeStation`, which is not observed, before
it read `state`, which is. A row for any station but the active one had read
nothing observable and was never redrawn when it was tapped. Favorites hid
this, because its query changes when a station is played; a search result
played and went on being drawn as idle, which mattered once the row's play
glyph was gone. `state` is now read before the guard
(`PlaybackPhaseObservationTests` fails with the lines the other way round).
`Playback` is shared, so this is the one change here that reaches another
target: the watch app's recent-station rows read the same function while
they draw (`WatchRootView.symbolName(for:)`) and now depend on `state` too.
The value returned is unchanged, so the callers that read it once in an
action (the watch's play-last, the deep link, CarPlay's tap handler) are
unaffected. No watchOS or tvOS file changed, and tvOS does not call it.

**A station with no artwork gets a tile of its own.** `ArtworkPlaceholder`
picks one of twelve fixed tones, a corner and four ring radii from the FNV-1a
hash of the name, under a two-letter monogram. It was the monogram on a
gradient at a hue computed from the same hash, which gave neighbours hues too
close to tell apart and nothing but the letters to tell them by. The tones
are a list, not a computed hue, so each can be held dark enough for an opaque
white monogram:
at least 4.5:1 on the bare tone and 3:1 where a ring passes behind a letter,
both asserted in `ArtworkPlaceholderTests`, which also pins three names to
their tone and corner so a change of hash or palette order is seen. Tiles
under 64 pt draw no rings. Extends 2026-09-03 (artwork, second pass):
generated colour is still only for stations with no image. A tile that has
an address to load is the plain card while it loads, so a logo is not
preceded by a flash of monogram, and takes the placeholder if the load comes
back empty or has run 0.6 s (`ArtworkPlaceholderGrace`): a host that never
answers left an empty square for as long as the row was on screen.

**A clip does not shrink an accessibility frame.** Two things drew outside
their tile and were clipped back: the blurred wash behind a small logo (an
`Image` with `scaleEffect(2.2)`) and the placeholder's rings (circles centred
on a corner). VoiceOver's frame followed the drawing, not the clip: 455 pt
for a 207 pt tile, across its neighbours, and `accessibilityHidden` on the
offending layer changed nothing. The wash is now drawn in a `Canvas`
(`ArtworkWash`) and the rings are intersected with the tile inside
`path(in:)`. Check frames with the accessibility inspector, not by eye.

**The hero artwork lost its glass plate**, which 2026-09-03 named as the next
thing to remove. Glass is for controls. Small and wide artwork sits inset over
a wash of itself (`ArtworkWash`), as tiles do, sized from its longer side so
a wide wordmark is not shrunk to its height.

**Now Playing is a dark stage in both appearances.** The sheet sets
`colorScheme` to dark and tints white (revising 2026-07-06, where the
controls took the artwork's accent: that accent comes from the same palette
as the wash behind them, and now only colours the confirmation glow and
sparkle on the heart and on the sleep timer),
and the backdrop is held under a
brightness ceiling (`NowPlayingStage.backdropCeiling`, a darken blend, plus a
gradient towards the controls) rather than dimmed by a flat amount, so a
station's colour survives and opaque white still clears 5:1 over a white
album sleeve (4.8:1 on the ceiling itself, 5.4:1 under the thinnest part of
the gradient; the status line, at 90% white, is 4.8:1 at its worst). The status is an eyebrow over the name (Live, Connecting,
Reconnecting, Paused, or the error). The level meter is a short run of thin
bars on the title's leading edge, directly under the track line, and is not
drawn when nothing is playing. It has been three other things: centred
between two spacers it was an orphan; over the transport row, and then the
full width of the column, it sat where a scrubber goes and read as one. A
saved station is a red heart on a white disc, the same "on" the play button
uses; a white outline against a white fill read as the same control, and red
on the glass itself fell under 3:1 on a warm backdrop. It is one button in
both states (`.glass(.regular.tint(.white))` when saved), so VoiceOver keeps
its place when it is toggled. The sheet draws its own grabber
(`NowPlayingGrabber`), white at 60%: the system's measured 1.9:1 to 3.0:1 on
these backdrops and it is the only visible way out. It is drawn over the
sheet, not in its content, so it is there side by side and on "Nothing
Playing" too, and it is a button labelled Close: with the system's hidden,
nothing else on the sheet closes it without stopping the stream, for Voice
Control, Switch Control or a keyboard. The ceiling is applied to each
channel, so a yellow logo gives an olive stage and not an amber one; holding
the hue as well is per-pixel work in the backdrop and was left. The two spacers of 2026-09-03 stay. The artwork grows from 272 pt
to 280 pt and stops there: 280 pt at 3x is the decode ceiling of 2026-07-10,
and going past it is a memory decision.

**An idle mini-player offers the last station back.** With nothing loaded and
something in the history, the bar is one button that plays the most recent
station, labelled "Last played". It used to say "Not Playing" on every tab.
Still one control, as 2026-09-03 decided; with no history it is the old
placeholder. It reads the play record, so a station removed from Listen
Now's shelf can still be the one it offers: that removal hides a tile
(2026-08-13) and does not rewrite what was last played.

**The bars at the bottom do not sit on artwork.** The mini-player and tab bar
are glass over whatever scrolls under them, and their labels measured 2.0:1
and 2.8:1 over bright tiles. The system's soft scroll edge leaves the content
legible, which is the problem; its hard one fixed the labels and drew a
hairline across the screen with a flat band under it that cut a caption in
half wherever it fell. Listen Now, Favorites and Search take
`bottomBarScrim()` (DesignSystem) instead: the content fades into the page's
own colour over 36 pt and is gone under the bars. It reads the bars from the
bottom safe area, so it follows the tab bar when it minimises and draws
nothing where there is no bar. The same 36 pt is a bottom margin of the
content, so the end of a list rests above the fade and not under it.

**Search offers genres, not tags.** `GenreCuration` and `GenreNoise`
(SearchFeatureCore) drop the directory tags that are places, languages or
"radio", fold duplicates, repair the labels, and show the first sixteen with
the rest behind More Genres; the tag sent to the directory is unchanged. Chips
are in a flow layout in one `GlassEffectContainer(spacing: 0)` with the
travelling selection of 2026-09-06 kept; they are about 36 pt tall on a 44 pt
pitch with 44 pt targets (`ChipMetrics`, `chipTouchTarget`), their labels take
the label colour, and More Genres is a flat neutral capsule at the end of the
run: not glass, because it is an action among choices, and not tinted,
because in the run a tinted capsule read as a selected genre. Its fill and
rim are the system's fill and separator colours; 8% of the label colour was
about 1.1:1 on a black page. Revises 2026-09-06's "these
chips sit 10 pt apart": 10 within a row, 8 between rows.

**Filters are in the content on iPhone.** The navigation bar's items are off
screen while the search field is active, and this tab focuses its field as it
appears, so the toolbar button could not be reached at all. `SearchFilterBar`
sits at the top of the scrolling content, shows a count and Clear when
filters are set, and scrolls away with the results. Where it shows, the
"no matching stations" state does not repeat Clear Filters. An iPad at regular width
keeps the toolbar button; one or the other is shown, never both.

**A typed search puts the stations called that first.** A name search for
"jazz" showed two keyword-list stations fourth and fifth, above "Jazz Sakura"
and "Instrumental Jazz". The directory matches the name field and orders by
clicks; those stations put a list of genres in their name. `SearchResultRanking`
(SearchFeatureCore) is a stable partition of one response into three tiers,
with the directory's order kept inside each: the folded query begins within
the first 30 scalars of the folded name; it appears only later; it does not
appear. Two rules were tried and dropped. "A word of the name starts with the
query" moves nothing, because a keyword list is made of words. Ranking
word-start matches above mid-word ones sent "Skyrock", the directory's second
answer to "rock", to the bottom of forty. Text is compared a Unicode scalar at
a time so a query that stops before a combining mark still matches. Genre
chips are not ranked. Names are compared folded and never rewritten. Search is
one request today; if paging is added, rank each page by itself and append.
Apple TV search and the Siri entity query still show the directory's order
(2026-12-03 is why the TV does not link this package).

**First run shows all six genres and has one primary action.** Revises
2026-11-24 (first-run genre chips): the row that scrolled sideways hid two
chips with no sign they were there. The chips are a grid, three, two or one
across as the text grows. The screen has its own fixed colours
(`WelcomePalette`) and takes the dark rendering in both appearances, because
white type cannot hold 4.5:1 on both variants of the accent. Get Started is
the only solid white control; the chosen chip is a white ring and a
checkmark, with only a trace more fill than the others so its label is not
the weakest on the screen. A chip is sized by its name alone and the label
is laid over it: with the checkmark in the size, the chosen chip was the
widest, the grid counts columns from the widest, and choosing "Christmas"
(preselected from 15 November) took the grid from three across to two.
The glass is applied by hand (`glassEffect`), not by the `.glass` button
style: an overlay on a styled button is composited under the style's glass.
Chip identifiers (`welcomeGenre.<rawValue>`) are unchanged.

**Settings is ordered by how often a listener comes back.** Sound, Playback,
iCloud, Favorites Backup, Privacy, Feedback & Support, About, Developer. Two
footers are shorter; the looping footer (2026-08-12) says the same thing, and
the Spatial Audio footer still says it is a stereo effect and not Dolby Atmos
(2026-08-14).

**Large text.** At the accessibility sizes Listen Now draws rows, not tiles
(`ListenNowStationRows`): three and a half stations with their whole names
where there was one and a half. Recently Played shows its first four there,
and only the ones that were on it when the screen last settled
(`PopularStationsFilter.settledEntries`): a column grows by a row for each
station, and a play from the rows under it would otherwise push the tapped
row down. Section titles stop growing at the first accessibility size, so
they stay smaller than the screen's title. The Now Playing track line takes
a third line there, as the name does. The welcome screen's chips fade out
before they reach Get Started's own padding.

**The four station-chrome goldens are recorded and committed**, which
2026-12-21 left for a machine with a simulator. They were recorded on the
iOS 27.3 simulator with the Xcode 27.3 beta (build 27C5035i) after these
changes. The AX3 card is
recorded in a 180 by 380 pt cell with the tile at its top, as a grid lays one
out: at 280 pt the tile was squeezed, and at `.sizeThatFits` the artwork,
which takes its height from its width, was not drawn at all. CI stops skipping those tests once
the files exist.

**Looked at and left.** Secondary text in light mode is 3.0–4.0:1: it is the
system's secondary label on the system's grouped background, as before, and a
per-screen override would put the app's greys out of step with the sheets and
menus the system draws over it. At AX3 a section header is smaller than the
rows under it, because headers stop growing and content must not. Rows keep
the bitrate at large text: it is what tells two streams of one station apart.
The mini-player's height, the selected tab's label and the search placeholder
are the system's. "Playing" is drawn three ways (bars on a row, a badge on a
tile, the live meter in the bar), each the mark that fits its container.
The hero for a favicon-sized logo is still an uneven dark plate after the
change above, and a tile's caption is the directory's first tag ("1930"
under Classic Vinyl HD), as it was: each wants its own change. The idle bar's play disc is
the glyph the Listen Now tab uses, and the two sit side by side when the tab
bar minimises; the tab's icon was not changed here.

**Looked at and left.** Hiding saved stations from Recently Played on the
Favorites tab: it is a history, and a history without the stations played
most answers "what did I just have on?" wrongly. Dropping alternate streams
from the Popular grid: sharing artwork or a homepage is not being the same
station. Filling small logos to the tile's edge: that is what made the grid
look out of focus (2026-09-03). The welcome copy and its preselected genre
(2026-11-24).

`ListenNowView` crossed `type_body_length` and `file_length` on the way and
was split along the Recently Played seam (`ListenNowRecentsSection`), and
`StationArtworkView` along the wash (`ArtworkWash`).

## 2026-12-22 (AudioStreaming pin adds #174, the RemoteIO start-before-unit race)

**The pin is still a commit.** Upstream `1.5.0` is still `075952b171e9bc1d4943beb386f5a669f8f7ff4a`, the latest tag. `PlaybackEngineAudioStreaming` now declares `revision: "9ee51418e8974da80361fb8db2a26f3eda8e0147"` against `https://github.com/KevinTCoughlin/AudioStreaming`, branch `shoutkit/1.5.0-plus-156-169-170-174`. That commit's parent is the previous pin `89bc248857ddc28fefeef022bf55494743ba062f` (`shoutkit/1.5.0-plus-156-169-170`, 2026-12-14). Switch the declaration back to an upstream `exact:` tag once the open pull requests are in a release.

**What the new commit is.** [#174](https://github.com/dimitris-c/AudioStreaming/pull/174), cherry-picked onto the fork. Original author Chrizz Gelbach. `RemoteIOAudioOutput` creates its `AVAudioUnit` asynchronously and used to hold a placeholder unit until then. A player that played right after creation called `start()` on the placeholder; the real unit was never started by that call. The unit is now optional. A `start()` before it exists is remembered and carried out when creation finishes. `pause()`, `stop()`, and `shutdown()` in between cancel the pending start. A lock guards the unit and the pending start. `start()` never waits: creation may need the calling thread. The unit factory can be injected so tests control when creation completes. This is the iOS and tvOS RemoteIO path.

**Lockfiles were hand-edited.** The three resolved files that pin AudioStreaming (`Packages/PlaybackEngineAudioStreaming`, the workspace, and the nested project workspace) record revision `9ee51418e8974da80361fb8db2a26f3eda8e0147` and still omit `"version"` because this commit is not a tag. The fork URL did not change, so `originHash` stays. Same shape as 2026-12-14, without the URL rewrite.

**The license stays MIT.** `THIRD_PARTY_LICENSES.md` names the new revision, branch, and #174. The in-app Licenses footer still says the pin is from `KevinTCoughlin/AudioStreaming` until the open fixes are tagged.

**This machine could not run the package tests.** There is no Swift toolchain here. `swift build` and `swift test` were not run. CI's simulator resolve is the check that the revision is fetchable.

## 2026-12-21 (retry the Metal Toolchain probe after download)

`xcodebuild -downloadComponent MetalToolchain` can print "Done downloading"
and return before `xcrun metal` is usable. On `main` runs 50834752850 and
50861059437, `Build app (iOS 27 SDK)` failed that probe ~40-60 ms after the
download, while other jobs on the same `xcode-27-arm64 20261216.0451.1`
image succeeded ~3-4 s later. `.github/scripts/ensure-metal-toolchain.sh`
now retries the probe up to 30 times, one second apart, and prints `xcrun metal -v` plus
`xcodebuild -showComponent MetalToolchain` if it still fails. Each
post-download probe is preceded by a best-effort `xcrun --kill-cache` so a
stale lookup cannot stick while the component mounts. The download itself
is retried up to 3 times, 20 seconds apart, for transient failures such as
Apple's exit 70 catalog fetch. The Ubuntu `testflight-paths` job runs
`--self-test` with stubbed tools, so the retry is checked without another
billed macOS job.

## 2026-12-21 (Vortex sparkles supply their own tagged symbol)

The Release link of #353 failed with an undefined opaque return type of
`View.tag`. Vortex's default `VortexView` symbols call `.tag` inside the
package, and that opaque descriptor did not make it into the app link.
Each feature package now passes its own tagged sparkle image, so `.tag`
is compiled in the module that uses it.

## 2026-12-21 (CI downloads the Metal Toolchain before compiling SwiftUIShaders)

The iOS 27 SDK build of #352 failed with `cannot execute tool 'metal' due to
missing Metal Toolchain`. Xcode 27 on the `xcode-27` image can select the
compiler and still lack `metal` until `xcodebuild -downloadComponent
MetalToolchain` runs. SwiftUIShaders compiles `SwiftUIShaders.metal` into the
app, so every job that builds Holmdel now installs that component when
`xcrun metal` is missing. `.github/scripts/use_xcode_27.sh` covers the
device, host, TestFlight, CodeQL, and docs jobs; the two simulator jobs call
the same helper after they pick a runtime. A warm image skips the download.

## 2026-12-21 (SwiftUIShaders, Vortex, and PopupView stay in the GPL feature packages)

Now Playing, list favorites, the sleep timer, add-by-URL, and favorites
import already answer a listener's tap with a Pow glow. Three more MIT
libraries fill gaps that glow does not: a live wash behind Now Playing, a
short particle burst on the same confirmations, and a named toast when the
result is not sitting under the finger.

**The three libraries stay out of every MIT package.** PlayerFeature may
import SwiftUIShaders 1.0.0 (`exact`). PlayerFeature, BrowseFeature,
SearchFeature, and LibraryFeature may import Vortex 1.0.6 (`exact`).
PlayerFeature, LibraryFeature, and SettingsFeature may import PopupView
5.0.11 (`exact`). DesignSystem, AudioLevels, and the other reusable
packages still declare none of them. The license-boundary script fails if
an MIT manifest or lockfile names any of the three, the same check Pow
already has. `*FeatureCore` stays platform-free and holds the gating,
sparkle, and toast rules `swift test` can run on the Mac host.

**The aurora is `.bcsAurora` on the existing Now Playing backdrop, and it
is off unless every gate is clear.** `.bcsAurora` is the ambient animated
glow in that package; Wave Pool and Underwater Caustics warp the wash more
than a radio player should. PlayerFeature applies the modifier around
`AmbientArtworkBackdrop` so DesignSystem never imports the shaders. The
live effect runs only while Reduce Motion is off, Low Power Mode is off,
the scene is active, playback is playing, and the visualizer setting is
on. Any one of those falling through restores the static backdrop. Band
energy from the existing `AudioLevels` stream only nudges intensity and
speed.

**The sparkle watches the same tap counters as Pow.** Favorite added,
sleep timer started, and station saved by URL increment those counters
only after the listener's action succeeds. The sparkle overlay reads the
counter, bursts for under a second, and unmounts. Removals, station
switches, cancelled timers, refused adds, view appearance, and iCloud
sync never increment the counter. Import is a toast, not a sparkle: that
confirmation is the count of stations added, not a control under the
finger. Reduce Motion skips the burst. Existing accessibility labels,
hints, and traits stay; the overlay ignores hits and is hidden from
VoiceOver.

**Toasts name the outcome the tap does not show.** Sleep timer started
reads "Sleep timer set for 30 min". Saving a station by URL reads
"Saved KEXP". An import that adds stations reads "Imported 12 favorites"
or "Imported 1 favorite". The toast still appears under Reduce Motion,
without the slide. PopupView does not become the key window, taps pass
through, and VoiceOver hears the same sentence. Failures and an import
that adds nothing keep the existing alert.

## 2026-12-21 (snapshot tests for the station chrome, and structured diffs)

A failed `#expect(decoded == station)` prints two station values and leaves
the reader to spot the field. `expectNoDifference` from swift-custom-dump
1.7.3 (`exact`, MIT) prints the field that changed. It is on the
RadioDirectory and Persistence test targets only, and it replaces the
equality check in three places where the value is a model rather than a
string: the station JSON round trip, the favorites backup round trip, and
the recents merge that used to compare names and play counts separately.
Other equality checks stay as they are. The library is not in the app, for
the same reason swift-clocks is not (2026-11-28): the listener never runs
it, and the in-app Licenses screen lists what ships.

swift-snapshot-testing 1.19.7 (`exact`, MIT) is a test-only dependency of
DesignSystem, and only the `SnapshotTesting` product. `InlineSnapshotTesting`
is the product that pulls in swift-syntax, and these tests do not use it.
SwiftPM still resolves swift-syntax 604.0.0 and swift-custom-dump 1.7.3 into
DesignSystem's lockfile, because the snapshot-testing manifest declares them.
The test target does not link either one. swift-syntax is Apache-2.0, which
the third-party list already accepts.
The suite is Swift Testing, `@Suite(.snapshots(record: .never))` plus
`assertSnapshot`, and it covers the layouts that have already regressed:
`StationCard` at AX3, where the caption used to truncate to one line;
`StationRow` in light and dark; and `StationArtworkView` with a 5:1
wordmark, which must inset rather than crop. Traits pin `displayScale` to 2
because the simulator job picks whichever iPhone the image has installed.
`perceptualPrecision` is 0.98 so a font rasterization difference between
simulator builds is not a failure. No extra macOS job and no device matrix.

**A missing reference fails the test, and this checkout cannot render the
PNGs.** `assertSnapshot` in 1.19.7 writes a missing reference when record
mode is `.missing` and then still records a failure, so the following run
can compare. `.never` fails without writing. `DesignSystemTests` runs in
the iOS Simulator job on a non-draft pull request. Committing the suite
with no PNGs would turn that job red, and this machine has no simulator to
record them. On CI, a test whose PNG is absent is skipped. Locally, record
mode is `.missing`: the first run writes the PNG and fails, the second run
compares. CI stays on `.never` even after the PNGs land, because the job
retries a failed test and a rewrite on the first failure would make the
retry pass. Once the four PNGs are committed, the skip no longer fires and
CI compares them.

The wordmark snapshot cannot wait on the view's `.task`. `assertSnapshot`
draws the first frame, and the load finishes later, so the picture would be
the placeholder. `StationArtworkView.showingForSnapshot` holds a provided
bitmap and skips the load. The public initializers are unchanged.

**Not snapshotted: the Now Playing title block.** It is a method on
`NowPlayingView` in PlayerFeature, which has no test target. Drawing it
needs a `PlaybackController`, dismiss, `openURL`, and the glass overflow
menu. That is a brittle simulator suite, not a DesignSystem snapshot, so it
was left out.

CI's license-boundary job now also fails if either package, or the
`SnapshotTesting` or `CustomDump` product, appears on a library target or
in the app project file.

## 2026-12-21 (Pow expands to the feature packages, still tap-driven)

The Now Playing heart glow from earlier today was the right effect and the
wrong scope. Adding a favorite from Listen Now, Search, or Favorites is the
same confirmation, and starting a sleep timer, saving a station by URL, and
importing favorites are the other listener-initiated moments that currently
end with no tactile answer.

**Pow is a dependency of the GPL-3.0 feature packages, and of nothing MIT.**
PlayerFeature, BrowseFeature, SearchFeature, LibraryFeature, and
SettingsFeature may import Pow 1.0.6 (`exact`). DesignSystem stays MIT and
reusable, so it still does not import Pow: list rows and poster tiles keep
their presentational contract, and each feature wraps the card or row after
its own tap. `StationCarousel` gained a `decorateCard` builder for that wrap,
because the shelf builds its cards internally. The `*FeatureCore` packages
stay platform-free and hold the trigger rules `swift test` can run on the
Mac host; they do not import Pow.

**Every effect still watches a tap counter, not the model.** Binding Pow to
`isFavorite`, `sleepTimer.isActive`, or an imported favorites list would fire
on remove, station switch, countdown tick, timer expiry, and iCloud sync.
The counter increments only after the listener's own action succeeds:
adding a favorite, starting a sleep-timer duration, saving a station by URL,
or finishing an import that added at least one favorite. Removing a
favorite, cancelling a timer, a refused add, and an import that added
nothing stay still. Reduce Motion skips the increment and disables the
change effect. Favorite glows on lists use `shoutKitHighlight`, the same
color as the favorited heart; Now Playing keeps the artwork accent.
Existing accessibility labels, hints, and traits stay.

**The mini-player still has no heart, and play/pause still has no glow.**
The 2026-09-03 entry removed that heart on purpose. Play and pause are the
controls people hit constantly; a glow there would be noise. Genre chips
already morph their glass, and the Listen Now undo banner already
materializes, so those stay as they are.

## 2026-12-21 (Pow stays in PlayerFeature, and the favorite glow is tap-driven)

Now Playing needed a short confirmation when a listener favorites the station
they are hearing. Pow 1.0.6 (`exact`, MIT) already has that glow as a change
effect, so the heart does not grow a hand-rolled shadow animation.

**Pow is a PlayerFeature dependency and nothing else's.** PlayerFeature is
GPL-3.0, like the other feature packages, so an MIT animation library can sit
there. DesignSystem is MIT and reusable, and the house rule is that those
packages do not take app-specific dependencies. PlayerFeatureCore stays
platform-free so `swift test` can run the trigger rule on the Mac host; it
does not import Pow.

**The glow watches a tap counter, not `isFavorite`.** Binding Pow to the
favorite flag would fire on every path that flips the heart: removing a
favorite, opening Now Playing on a different station, and iCloud sync
rewriting `favoriteIDs`. The counter increments only when this screen's heart
is tapped and `toggleFavorite` reports that the station is now a favorite.
Reduce Motion skips the increment and disables the change effect. The glow
uses the artwork accent, falling back to the same highlight the filled heart
already uses. The existing "Add favorite" / "Remove favorite" labels stay.

## 2026-12-20 (keep the phone library out of the widget’s App Group)

TestFlight 0.5.1 (100) saw another `RUNNINGBOARD 0xdead10cc`. Thread 5 was in
Core Data and SQLite while the main thread was in the run loop. This fits
[a lock held at suspension](https://developer.apple.com/documentation/xcode/sigkill).
The report identifies neither the file nor the operation. The Ogg labels on
kernel addresses do not identify decoder work.

The December 16 entry assumed omitting a URL kept the library private.
SwiftData defaults to [automatic group selection](https://developer.apple.com/documentation/swiftdata/modelconfiguration/groupcontainer-swift.struct/automatic).
Holmdel has an App Group entitlement, but Quick Play only reads snapshots.
A timer after a save cannot cover every SQLite operation Core Data schedules
on another queue. The phone now uses the same private URL for local and
iCloud opens. Widget snapshots, watch, TV and the schema stay as they were.

On upgrade, ask SwiftData for the previous URL and the private root. When
the library is shared, request background time and use Core Data to copy the
store into a staging directory. Rename the directory into place only after
the copy succeeds, so an interrupted copy can be retried. Keep the source
for rollback. The private store takes precedence on subsequent launches.
Downgrading to an older build can show the old snapshot and edits made there
are not merged back by this migration. If UIKit refuses time, keep the
original for that launch. A location or copy error uses the existing visible
in-memory fallback and leaves the original intact.

End an expired task inside [UIKit’s expiration callback](https://developer.apple.com/documentation/uikit/uiapplication/beginbackgroundtask(withname:expirationhandler:)).
Previously the callback queued cleanup, then the coordinator requested more
time for outstanding mirror events. Expiration now blocks new assertions
and defers further library saves until the app returns to the foreground.

## 2026-12-20 (TestFlight What to Test notes are checked in, and duplicated)

Xcode Cloud fills TestFlight "What to Test" from `TestFlight/WhatToTest.<locale>.txt`
in the same folder as the workspace or the xcodeproj. The workflow that archives
`main` is configured in App Store Connect, not in this repository, and
`ci_scripts/` is already kept in two places because that workflow may point at
`Holmdel.xcworkspace` or at `HolmdelApp/Holmdel.xcodeproj`. The notes follow the
same rule: `TestFlight/WhatToTest.en-US.txt` and
`HolmdelApp/TestFlight/WhatToTest.en-US.txt` are identical twins, and CI fails
if they drift.

The notes are tester-facing, so `testflight-changes.sh` treats `TestFlight/` as
shipping. A notes-only push still uploads; otherwise Xcode Cloud would never
attach the new text. The GitHub Actions TestFlight upload does not go through
Xcode Cloud, so after `altool` or `iTMSTransporter` succeeds it polls App Store
Connect and writes `betaBuildLocalizations.whatsNew`. A poll timeout is a
warning. The IPA is already accepted, and failing the job would invite a second
upload of the same build number.

## 2026-12-19 (Shake to Report stays on-device, GPL, and out of MetricKit)

Shake to Report is a listener-facing bug report, not a revival of the internal
`diagnostics` MetricKit instrument (2026-08-13). The report is assembled on the
device from the app version, OS, hardware identifier, an optional screenshot,
and this process's recent `OSLogStore` lines. Those lines go through
`URL.playbackLogLabel` so a stream token in a path or query never leaves in the
share text. MetricKit payloads stay in `DiagnosticsPayloadStore` and are not
exported.

The feature lives in GPL `SettingsFeature` and `SettingsFeatureCore`. The
toggle is stored in that package's UserDefaults key rather than MIT
`Persistence.SettingsStore`, so an MIT package never has to know about a GPL
report flow. `playbackLogLabel` is public so the redaction rule stays in
Playback instead of being copied.

Shake detection uses `UIWindow.motionEnded(.motionShake)` and needs no Motion
permission. watchOS and tvOS do not install the listener. Debug and TestFlight
builds default the switch on (`sandboxReceipt`); App Store builds default it
off. Delivery is the system share sheet, plus a prefilled GitHub issue URL
that matches `bug_report.yml` and truncates to a conservative length cap.

## 2026-12-19 (Rattle-proved ICY demuxer stays a Linux tool)

The ICY demuxer's framing is small enough to model twice: once in the Swift
playback engine, and once as a Rattle crate under `Tools/rattle-icy/`. The
crate is not a SwiftPM package and is not linked into the app. Putting it
under `Packages/` would pull a Linux-only prover into the MIT package graph
and into Xcode; putting it under `Fuzz/` would mix a proof harness with the
libFuzzer mirrors.

Rattle (Anthropic, research preview, x86-64 Linux with AVX2) can prove the
Rust-dialect model never panics on arbitrary bytes, caps a metadata block at
`255 * 16`, and keeps audio no longer than the input. The same source is
stripped of contracts and compiled with `rustc`; CI checks the two transcripts
match. Title decoding stays in Swift: `ICYText` produces a `String`, and
Swift `String` is UTF-16, while the framing itself is bytes.

The workflow is Linux only. A macOS job could not run the prover, and this
repository already spends its billed minutes on the Xcode jobs. CI runs the
dual build through `KevinTCoughlin/rattle-action` pinned at the `v1` commit, which installs the same
pinned rattleup toolchain and refuses an unproved fallback. The golden
transcript, Swift framing reference, and optional C ABI check stay in the
ShoutKit workflow beside that action.

## 2026-12-17 (directory records and station links take the backup's URL rule)

#331 gave the add-station field, playlist entries and backup import one host rule, and left two doors out. A Radio-Browser record's stream URL only had to parse (`URL(string:)`), and a `holmdel://` link's only had to be https. A record or link with `https://xn--a.example/` or `http://%41.example/` was shown, played and saved as a favorite, and then that favorite's backup did not restore, because import refuses it. Both now go through `StreamPlaylists.stationURL(from:allowing:)`, which is the import rule itself (`FavoritesTransferDocument` calls it too): one of the allowed schemes, a host by `hasHost`, and text both `URL` and `URLComponents` read as written. Credentials stay allowed, as the field and import allow them; a playlist entry still refuses them.

A record that fails is dropped, as a nameless one is, one record at a time, so the rest of the page stays. The address checked is the one played, `url_resolved` or `url` when that is blank: a good `url` does not rescue a bad `url_resolved`. Lookups by id take the same rule, so a refreshed favorite cannot pick up a bad address either. A link keeps its station and drops only the bad stream or artwork URL, as it already did for http. SHOUTcast listings carry no stream URL, and their tune-in playlists already go through the playlist entry rules. The on-disk discovery snapshot is not filtered: it holds what the directory returned, and the next refresh replaces it.

`url-rules` now also feeds each line to a Radio-Browser record (decoded the way a response is, beside a good record that must survive) and, for https, to a link. Either the record or link keeps the address and a backup restores what was kept and the field takes it, or both drop it. The text a backup writes is the URL's `absoluteString`, which can differ from the record's: Foundation writes an IDN host as punycode. `station-emit` expects a link to drop an https URL the rule refuses. The policy is unchanged: an IPv6 zone and `xn--l(-0fu` pass here, and Android refuses both (shoutkit-android does the same for its directory records).

## 2026-12-17 (fuzz round 3: long runs, IDN hosts, Android parity)

Each `Fuzz/` target ran about 15 minutes (four at a time, `-rss_limit_mb=2048`), seeded with playlists in all five formats whose entries had IDN and punycode hosts, IPv6 literals with zones, userinfo, odd ports, BOMs, CRLF mixes and UTF-16; ICY titles in Latin-1 and split UTF-8; Radio-Browser JSON with numbers past `Int`; and SHOUTcast attribute values. `Fuzz/Dictionaries/` now gives libFuzzer the tokens of each format. The longer runs mattered for the playlist, ICY stream and Radio-Browser targets, which were still finding new coverage after 13 to 15 minutes. `log-label`, `image-payload`, `audio-levels`, `teaser-state` and `station-text` found nothing new after their first seconds, which is the code under them being small; `custom-station` did too, and that one was the harness (below).

**Hosts, after shoutkit-android#391.** That bug was OkHttp printing a non-ASCII host as punycode it then refused. Here the same kind of host splits two Foundation types: for a punycode label that does not decode (`xn--`, `xn--a.example`), `URL.host()` returns it as written and `URLComponents.host` returns `nil`. The add-station field reads hosts through `URLComponents` and refused these. A playlist entry and a backed-up favorite read them through `URL` and kept them, so a stream could be played and backed up but not added by hand. `StreamPlaylists.hasHost(_:)` now asks both, and the playlist rules and `FavoritesTransferDocument` use it. The same rule refuses a host that IDNA maps into a URL delimiter, also found by `url-rules`: U+FF0F becomes `/`, so `https://radio／example/` reports the host `radio/example`, is written `https://radio/example/`, and that text names the host `radio`. A backup kept it and the add-station field refused it; browsers and OkHttp refuse it too. That one is Foundation on Linux: on macOS (CI's package tests) `URL(string:)` refuses such a host outright, so there the check only backs it up. A percent-encoded delimiter in a host (`http://%40`) went the other way, kept by the field and refused by the backup, so `CustomStation` now asks `hasHost` as well, and the three paths share one rule. `hasHost` also refuses any percent escape in a host name (`http://İ%6B` came out of the field as `http://xn--i%6b-qwc`), except in an IPv6 zone (`%25en0`). Browsers decode `%41.example` to `a.example` and take it; no real station address looks like that, so this client refusing it is the safer difference. A backup's stream must also be text `URLComponents` reads, as the field reads it: `URL` takes `http://1.` followed by U+FEFF, and `URLComponents` does not. And `isPlayableStreamURL` read a playlist entry's user and password decoded, so credentials that are not UTF-8 once decoded (`http://:%90:@i`) read as `nil` and passed for none. It now reads them percent-encoded. A label that decodes to something odd (`xn--l(-0fu`, which Android also refuses) still passes: Foundation reads it on every path, and the browser extension accepts it too, so refusing it would make this client the odd one out. A new target, `url-rules`, feeds one address to every rule that reads it and fails when they disagree.

**Log labels.** `playbackLogLabel` wrote an IPv6 host without brackets, so `::1:8000` could be an address and a port or an address alone. It now writes `[::1]:8000`, as Android's `LogRedaction` does.

**A byte-order mark is padding.** A `holmdel://` link whose `tags` held a tag that was only U+FEFF kept it, and the link built from that station put it first, where Foundation on Linux drops a BOM while percent-decoding. Tags and link values now trim U+FEFF with white space (`CharacterSet.stationTextPadding`), so the round trip does not depend on that.

**Harness.** `custom-station` stopped finding coverage a second into a run: it only reached the address rules. It now serves the rest of its input as the playlist a typed `.pls`/`.m3u` address returns, through `CustomStation.resolveStreamURL`. The `playlist-entries` property now asks that every entry parses again as itself and still plays, which is the property #391 broke on Android.

## 2026-12-16 (don't suspend while the library store is locked)

TestFlight 0.5.1 (86) was killed once, `EXC_CRASH (SIGKILL)`, `RUNNINGBOARD 0xdead10cc`, on an iPhone 19,4 running iPhone OS 27.3. The process had been alive for about 76 minutes. Thread 0 was idle in the run loop. Thread 8 was inside `libsqlite3` via Core Data, on a dispatch queue. The symbol names elsewhere in the log are scrambled (ogg symbols attributed to the kernel), so the library names are the part that can be trusted.

Apple's note on `0xdead10cc` is that the process was suspended while it held a file lock or a SQLite lock. The fix they describe is `beginBackgroundTask` before the write, ended only after the lock is released. A task per query is the other failure: enough overlapping power assertions that SpringBoard gets killed. If a task cannot be started because the process is already suspending, the write does not start.

**What was holding the lock.** Not the App Group. `ShoutKitModelContainer` opens with `ModelConfiguration(schema:cloudKitDatabase:)` and no store URL, so the file stays in the app sandbox. The widget does not open it; favorites cross the process through a JSON file in `group.com.cascadiacollections.holmdel`. The crashing thread is Core Data, which is the library store (and, only if the listener turned diagnostics on, `diagnostics.store`).

The main thread was not inside `context.save()`. The lock outlived the call that started it. Two writes do that while the app is not foreground. `PlaybackController.onTrackHeard` records listening history, including during background audio, and `LibraryStore.save` commits it. `BackgroundRefreshController` then saves a refreshed stream URL. iCloud sync defaults to on, and with it on `save()` returning is not the end of the lock: CloudKit's export and import keep using the store on their own queue. SwiftData's default autosave can also start a write as the scene goes to the background, outside any of those calls. The diagnostics store already turns autosave off; the library context did not.

**What changed.** The phone installs one `StoreLockCoordinator`. A save while the app is foreground takes no assertion. A save while it is inactive or background acquires one shared task before `context.save()`, and releases it after. When sync is on, that task stays up for a second after the save and for as long as a CloudKit event (setup, import, export) is in progress, which is the gap the crash stack shows. Nested saves share the task; they do not each create one. Fetches are not wrapped. If `beginBackgroundTask` returns `.invalid`, or it has already returned that once and the app has not been foreground since, the save is skipped. The edits stay in the context, autosave stays off so nothing else writes them during the suspend, and the next foreground flushes them. An expired task invalidates the tickets that were holding it, so a later release cannot end a replacement task. Rows already on disk are not deleted, the store is not moved, and the migration plan is untouched.

Watch and TV construct `LibraryStore` without a coordinator, so they get autosave off and the same explicit saves as before, and no assertion. The crash was the phone. The diagnostics store is still unbracketed: sharing defaults to off, its autosave was already off, and its persist runs off the main actor. A listener who turned diagnostics on can still hit this with that file.

## 2026-12-16 (prewarm gating, warm-up bytes, time to first audio)

The goal is zero-tap play that starts fast without spending data or battery the listener did not agree to. This entry covers three parts: when a warm-up may run, what it downloads, and a time-to-first-audio (TTFA) measurement to judge it by. Context-aware station scoring and new warm-up triggers are not part of it.

**When a warm-up may run.** `PrewarmPolicy` (pure, so it runs on Linux) decides for each `StationConnectionPrewarmer.prewarm(streamURLs:trigger:)` call. The NWPathMonitor glue (`SystemNetworkPathMonitor`) and the `NWConnection` are behind `#if canImport(Network)`, and the path, power and warm function are injected.

| Trigger | Unmetered | Cellular / hotspot (`isExpensive`) | Low Data Mode (`isConstrained`) | No network | Path not known yet | Low Power Mode |
|---|---|---|---|---|---|---|
| `.speculative` | up to 2 hosts, connection refuses expensive and constrained paths | skip | skip | skip | skip | skip |
| `.userIntent` | 1 host, connection refuses constrained paths | 1 host, connection refuses constrained paths | skip | skip | 1 host, connection refuses constrained paths | skip |

The two triggers differ because they spend data for different reasons. A speculative warm-up guesses which station comes next, and is only worth it when it costs nothing. No production code makes one today, because launch prewarming was deleted on 2026-11-20. The rule is here for whatever comes next. An intent warm-up (Siri's `warmupAudioQueue`, which comes right before `playAudio`) is for a station the listener asked for. The play will connect to that host on cellular anyway, so cellular does not stop it, but Low Data Mode still does. Two layers enforce that: the decision itself, and `NWParameters.prohibitConstrainedPaths` on the connection. That setting is the connection-level form of `URLSessionConfiguration.allowsConstrainedNetworkAccess = false`; the warm-up has never used a `URLSession`. "Not known yet" lets an intent through because a cold launch from Siri asks before the monitor's first update lands, and the connection's own Low Data Mode refusal still applies. Low Power Mode skips the intent warm-up too, as it did before: it opens a second connection beside the one the play opens, which is the kind of spend the mode asks apps to drop. A refused path leaves an `NWConnection` `.waiting`. The warm-up now ends there instead of sitting out its 4 s timeout.

**Sparingly.** `PrewarmHostLedger` gives each host (host, port and TLS) a 60 s cooldown after an attempt, whatever the trigger. The claim is atomic, so two overlapping calls warm a host once. Each call is one burst: one connection per host, all at once, with no retries. `maxHosts` went from 5 to 2 for speculative warm-ups, and is 1 for intents.

**What a warm-up downloads.** The prewarmer opens a TCP or TLS connection and cancels it at `.ready`. It writes no request, so no server has anything to answer. This was measured on Linux against local servers that count the bytes they send before the client closes or resets. The stations used a 64 KiB start burst, then 128 kbps.

| Server | This warm-up (connect, close at ready) | `HEAD` via URLSession | `GET`, `.cancel` in `didReceive response` |
|---|---|---|---|
| Correct `HEAD` (Icecast 2.4 style) | 0 B | 124 B of headers | 161 KB, not cancelled (Linux) |
| Ignores the method, `ICY 200 OK` (SHOUTcast v1) | 0 B | 67 KB sent; FoundationNetworking rejects the status line | 67 KB sent, same rejection |
| Ignores the method, `HTTP/1.0 200` + `icy-*` (Icecast-like) | 0 B | 66-67 KB sent; the client discards it | 161 KB, not cancelled (Linux) |
| Streams on accept, before any request (pathological) | 0 B when closed at ready; 67 KB if the client lingers 50 ms | n/a | n/a |

So the warm-up stays at the connection level. A `HEAD` would pull the start burst from servers that treat it as `GET`. On Linux, FoundationNetworking did not honour `.cancel` from `didReceive response`: the task ran to its 6 s probe limit. Darwin's documented behaviour is to cancel. Neither of those could be checked here, and neither could two Darwin-side questions: how CFNetwork treats an `ICY 200 OK` status line, and whether the TLS session that `NWConnection` resumes is reused by AudioStreaming's `URLSession`. The 2026-11-14 measurement says only DNS is shared. The probe and servers were session scratch, not in the repo.

**Time to first audio.** `PlaybackController.play(_:trigger:)` starts a `TimeToFirstAudioMeasurement` on the controller's clock, and the first `.playing` after it completes the measurement. Both engines report `.playing` only once time is advancing. A pause, stop, failure or failover before then drops the sample, and so does a `resume()`: a resume rejoins a stream the listener had already chosen, which is a different question. The measurement records:

- `PlayTrigger`: `tap`, `link` (widget, Live Activity, Handoff, URL), `appIntent`, `carPlay`, `watch`.
- `NetworkKind` at the moment of the request.
- Whether the resolved stream's host had a completed warm-up within the 60 s window. This is read from the prewarmer's ledger, never from the URL itself.

`TimeToFirstAudioSample.redactedFields` holds only enum values and a bucket (`<0.5s` up to `>=10s`): no station, URL, host or token. ShoutKit has no analytics, so samples go to the `TapToAudio` log line and, in Debug, to Pulse (`DebugPlaybackLog`). `TapToAudioLatencyTrace` now times on the injected clock instead of `Date()`, and keeps its signposts and log fields. The watch measures with network `unknown` and is never warm: it has no prewarmer, and running a path monitor there only for a log line was not worth the battery. tvOS uses the default trigger, `tap`.

## 2026-12-16 (fuzz round 2: backups, SHOUTcast, genres, redaction, playlist round trips)

`Fuzz/` was compared with every parser that reads input the app does not control. Playlists (all four formats, nested resolution), ICY headers and metadata blocks, Radio-Browser, links, the widget files and the discovery snapshot already had targets. Five were added; three found bugs.

**A favorites backup gets the rules of the app's other doors.** `importFavoritesJSONData` stored any `streamURL` and `artworkURL` string, so a backup from someone else could put a `file:`, `javascript:` or host-less URL into the library, and iCloud synced it everywhere. The pure part of the import moved to `FavoritesTransferDocument.importableFavorites(from:)` (no SwiftData, so `Fuzz/` and Linux can run it): a stream URL must be http or https with a host (as `CustomStation.streamURL(from:)` accepts; credentials stay allowed, since a station added by URL may carry them and its own backup must restore), and a favorite whose stream breaks that is left out; artwork that is not https is dropped and the favorite kept (directory mappings never produce http artwork, and ATS blocks it); a blank ID or name is left out, names are trimmed, and a blank URL field means no URL. Order and first-ID-wins are unchanged. `FavoritesImportResult` did not gain a count for what was left out: the message still says how many were added. Android's import got the URL scheme rule in shoutkit-android#365.

**A genre's name is its identity, so each is listed once.** Radio-Browser tags `rock` and `Rock ` both capitalize to `Rock`, and two `Genre`s with one `id` in the genre strip's `ForEach` is undefined. The first, which has more stations, is kept. The SHOUTcast parser now does what the Radio-Browser mapping already did: IDs and genre names trimmed and blank ones dropped, each station ID and genre name once, counts below zero read as none, a bitrate of zero as unknown. SHOUTcast is used only with a developer key.

**Not bugs.** `URL.playbackLogLabel` leaked nothing in 7M runs with secrets planted in the user, password, path, query and fragment, and on any text read alone or as a relative entry under a base with a token. Every playlist's entries, written out as PLS, M3U, XSPF and ASX with hostile titles beside them, read back the same (1M runs), except that an ASX `<ref>` whose escaped `href` is longer than the 2000-character attribute window is skipped; entries may be 2000 characters, so one near that limit survives M3U, PLS and XSPF but not ASX. That window is the extension's and was kept. Each input repeated to 64 KiB parsed within the time limit (21k runs), so no quadratic pattern was found. About 4.5 minutes per target, on Linux.

**SHOUTcast XML is fuzzed through generated, well-formed documents.** Foundation's `XMLParser` on Linux traps on some malformed ones, which is why the target was missing; the attribute values are the input, escaped. Malformed SHOUTcast XML (entity expansion, deep nesting) still runs only through Apple's parser, which never resolves external entities by default.

## 2026-12-16 (sibling bug round: stalls, tokens, strict metaint, errors on return)

Checked against shoutkit-browser-extension#290, bauhaus-tv#11 and podr#232.

**The stall ceiling starts when the engine is handed the stream, and a repeated `.buffering` does not restart it.** It used to be armed by the engine's `.buffering` report and re-armed by every one after that. An engine that never reported anything (a connection that hangs before the player changes state, an audio session that never activates) left the controller in `.loading` for good, and a playlist never reached its next entry: the extension's #290 bug. An engine that repeated `.buffering` pushed the ceiling back each time. Now `startPlayback` arms it after `output.start`, `handleBuffering` arms it only when the state was not already `.loading` or `.buffering` (a stream that played, or was paused, gets a new window), and the timer fires from either state. The window stays 30 s per entry. The extension gives an entry 8 s; a shorter window for an entry with another one behind it was not done, because a slow first server on a bad cell link would then be skipped. Reconnect after an entry has played already went to that entry only (#327); a resume after the paused-release teardown is a fresh start and reads the playlist again.

**Stations added by an `https` playlist link are saved as the link.** The 2026-12-05 rule saved the first entry, because the engine could not play a playlist; #327 kept it. An entry can carry a session token (`?token=`, `?sid=`) that expires, and saved as a favorite it synced everywhere and then stopped playing, the extension's last-station bug. Playback reads playlists now, so an `https` link is saved as given, after one read that refuses a playlist naming no stream. An `http` link is still saved as its first entry: Apple TV and Apple Watch cannot read an `http` playlist under their ATS (media-only arbitrary loads), and that is an owner decision this does not take. Directory stations were already fine: the played entry lives only in `PlaybackController.streamCandidates`, and the station, recents, the watch's last station and the favorite snapshot keep the directory URL.

**Logs name a stream by host and port.** #327 logged full playlist and entry URLs with `privacy: .public`, which reaches sysdiagnoses. `URL.playbackLogLabel` keeps the host, as `TapToAudioLatencyTrace` already did, and the resolution is summarized without its URLs.

**`icy-metaint` is 1 to 15 ASCII digits or no metadata** (`ICYMetadataDemuxer.metadataStep(fromHeaderValue:)`, used by `SingleRequestStreamSource` and `ICYInBodyHeaders`). `Int(_:)` takes a sign, so `+16` meant 16; `0x10` and `1.6e1` were already refused. `Content-Length` is parsed by URLSession, not here.

**A failed load is retried when the app comes back.** `BrowseViewModel.retryAfterReturning()` and `SearchViewModel.retryAfterReturning()` reload only what failed (the station list or its offline note, a genre filter, a search), and the views call them when `scenePhase` becomes `.active`. Turning Wi-Fi or Airplane Mode back on from Control Center or Settings returns the app to the foreground, so no `NWPathMonitor` was added. The Apple TV Popular Stations shelf and Search do the same in their views. A failed station in the player is not retried: starting audio on return is the listener's call.

**Keys.** ShoutKit has no episodes. Top tracks are keyed by title and artist, and phone lists by model identity. The Apple TV shelves and the watch's recents were keyed by station ID, which a second iCloud row for one station (before the duplicate merge) repeats; they now show one entry per station.

## 2026-12-16 (playlist station URLs: read at play time, with fall-over)

Checked against shoutkit-browser-extension#287 and #289 and shoutkit-android#383. Before this, iOS read playlists in two places only: the SHOUTcast tune-in `.pls`, and a pasted `.pls`/`.m3u` in "Add station by URL" (2026-12-05). Both took the first entry. A Radio-Browser station whose `url_resolved` is a playlist, a favorite synced from another client, or an `.xspf`/`.asx` link was handed to the engine as is, and failed.

**Parsers.** `PlaylistParsers` in RadioDirectory reads PLS, M3U, XSPF and ASX with the extension's rules: format by extension, then Content-Type, then a sniff of the first 1 KiB; BOM and CRLF tolerated; XML without `XMLParser`, so no DTD is read and only the five predefined entities and numeric references decode; comments skipped; CDATA kept as is. The XSPF and ASX tag scans are #289's linear ones, with the same 200- and 2000-character attribute limits, and a test compares them with #287's expressions on generated tag soup. `StreamPlaylists` decides what may be played: http or https with a host, no user or password, no white space or markup, at most 2000 characters, at most 100 entries, duplicates dropped. HLS (`#EXT-X-` at a line start) is never read as a plain list, and a plain list never counts as HLS. The old `PlaylistParser.firstStreamURL` is now a wrapper, so SHOUTcast and the add sheet read files the same way.

**Resolution happens when a station plays.** `PlaybackController` takes an optional `PlaylistResolver`; all three apps pass `.live` (URLSession). When the stream URL's extension names a playlist, it is read before the engine starts: at most 5 entries, nested playlists two deep, loops skipped, 64 KiB per body, 10 s for the whole read (Android's figure; the extension uses 8 s). A body that turns out to be audio, a binary first 512 bytes, or a media Content-Type ends the read with the URL itself as the stream. Relative entries resolve against the final URL after redirects. The 2026-12-05 rule stays: the add sheet still stores the first entry. It reuses the same parser, so it gains XSPF and ASX.

**Fall-over, as on Android.** `StreamCandidates` holds the entries. Before anything has played, a failure or a stall moves to the next entry without spending the reconnect budget. After the last entry the list rewinds and the failure spends one reconnect, which walks the list again. Once an entry plays, later drops reconnect to that entry only. A playlist that could not be reached plays its own URL and is read again on the reconnect, rather than being cached for the choice.

**The unnamed-playlist check runs once, after a failure.** The extension fetches every URL without an audio extension before playing it. Here that would add a request to every station start, so the check waits until the engine reports `.streamFailed` (a body it can't read), for a single non-playlist URL whose extension is not audio, once per `play(_:)`. While it runs the station shows as reconnecting.

**Deliberate differences.** A relative entry must contain `/` or `.`, so an error page's single word is not taken for a path next to the playlist. `.m3u8` is HLS and plays without a request, since both engines play HLS (the extension can't). SHOUTcast tune-in still takes only the first entry, which is what its directory returns for a station. No playlist-specific error text was added: a playlist with nothing playable fails the way its URL would.

**Apple TV and Apple Watch read only https playlists.** Their Info.plists allow arbitrary loads for media only, which covers AVFoundation and not URLSession. An http playlist fails to load there and its URL is played as before. Widening ATS for this is a separate decision.

**Tests.** The extension's fixtures, byte for byte (also Android's), are in `Tests/RadioDirectoryTests/Fixtures/Playlists`, with `* -text` so Git keeps CRLF and BOMs. The Android and extension parser and resolver cases are ported. Seeded property tests (`PLAYLIST_RUNS`, `PLAYLIST_SEED`) check that parsers never trap, only safe URLs come out, a BOM or CRLF changes nothing, and generated playlists round-trip; hostile 64 KiB bodies must parse in 500 ms, and 1 MiB of repeated tag starts in 2 s. `Fuzz/` gains `playlist-entries` and `playlist-resolve`. `URLSessionPlaylistSource` is not mirrored in `Fuzz/`: `URLSession.bytes(for:)` is not in Foundation on Linux. Its response rules live in `PlaylistResponseReader`, which is.

## 2026-12-15 (Android parity: reconnect budget, Radio-Browser robustness)

Four Android fixes from 2026-12-15 were checked against this tree. Two applied here.

**Reaching `.playing` no longer refills the reconnect budget.** `handlePlaying` set `reconnectAttempts = 0`, so a live station that hangs up a few seconds after every rejoin was retried forever: each rejoin reached `.playing` and refunded the attempt it had just spent. shoutkit-android#377 found the same loop. Now `.playing` starts a stopwatch on the controller's clock, and `attemptReconnect` refills the budget only when the stream had stayed up for `stablePlaybackWindow` (30 s, injectable like the other windows). Otherwise a drop spends the same three attempts and then parks as `.failed` with Retry. A fresh `play`, `resume` from failed, a resume watchdog rejoin and a clean end of stream still reset it, as before. The stopwatch reads the same `ContinuousClock` as the timers, so time asleep counts.

**Radio-Browser: per-record decoding, and a body must look like JSON.** As on Android (#382): a field of the wrong type or `null` reads as absent, a record that still fails (no `stationuuid` string) is dropped rather than failing the page, and the tags list gets the same treatment. A 200 whose body is empty or does not open with `[` or `{` (after whitespace and a BOM) fails that attempt inside `retryingData`, so the next mirror is tried; before, it was decoded after the retry loop and surfaced as a parse error. Bodies are capped at 4 MiB: `HTTPTransporting.send(_:maximumBodyBytes:)` reads the whole body and checks by default, and `URLSessionHTTPTransport` streams it and stops at the limit. Only the Radio-Browser client asks for the cap; artwork and SHOUTcast are unchanged. The discovery snapshot's freshness treats a capture dated after "now" as stale, so a clock set back no longer keeps it fresh. The Quick Play widget's now-playing snapshot (`NowPlayingWidgetSnapshot.isShowable`) follows the same rule: one written after "now" does not show, because if the app died without writing `.stopped`, it would otherwise keep a dead station on air until the clock caught up plus `maximumAge`. A running app rewrites it within one heartbeat (5 minutes).

**Not applicable here.** iOS does not discover mirrors (no `/json/servers` lookup), so the Android items about the last-resort mirror and `"name": null` in the server list have nothing to fix. The fixed list is `all.api` then `de1`; on 2026-12-15 `/json/servers` listed only `de1`, and `all` resolved to the same address. The ICY cases (shoutkit.koplugin#9, shoutkit-browser-extension#285) were already handled by `ICYMetadataParser`, and the koplugin's two inputs are now test arguments. The sleep timer fires on `ContinuousClock`, which keeps counting while the device sleeps, so the Android drift (#376) does not apply.

## 2026-12-14 (pin the iOS builds to Xcode 27 and check the device SDK)

**The mac jobs were already on the Xcode 27 image.** Every iOS compile uses `runs-on: xcode-27`. The 2026-12-13 `main` run ([49167219229](https://github.com/cascadiacollections/shoutkit/actions/runs/49167219229)) selected Xcode 27.2 (27B52) and compiled with `iPhoneSimulator27.2.sdk`, `WatchSimulator27.2.sdk`, and `AppleTVSimulator27.2.sdk`. Nothing in that log printed the device SDK. `xcrun --sdk iphoneos --show-sdk-version` was not a step.

**The free image still does not have that SDK.** Checked 2026-12-14 against `actions/runner-images`. `macos-26-arm64` image `20261207.0551.1` tops out at Xcode 26.6 (17F113). Its newest iOS SDK is 26.5, for Xcode 26.5 and 26.6. That is the SDK named by ITMS-90725. `xcode-27-arm64` image `20261123.0387.2` is the hosted image that has Xcode 27: 27.2 (27B52), 27.1 (27A9275, the image default), and 27.0 (27A266a), with iOS SDKs 27.2, 27.1, and 27.0. The label is `xcode-27`. `runner-image-watch.yml` still opens an issue only when 27 shows up on `macos-26`.

**Selection is the newest Xcode 27, not whichever bundle sorts last.** `sort -V | tail -1` follows a beta the image adds later. `.github/scripts/select_xcode_27.py` keeps major version 27 and the highest minor, and it refuses an `iphoneos` SDK whose major is not 27. `.github/scripts/use_xcode_27.sh` runs `xcodebuild -version` and `xcrun --sdk iphoneos --show-sdk-version` and fails the job otherwise. The simulator jobs still pair an Xcode with a matching runtime, and they skip any Xcode whose simulator SDK is not 27, then apply the same device-SDK check. `--self-test` covers the picker on Ubuntu.

**One job compiles for the device SDK and does not upload.** `Build app (iOS 27 SDK)` builds the Holmdel scheme, Release, `generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`, with `Shipping.xcconfig`. The log has to contain `iPhoneOS27`. It runs on non-draft pull requests and on `main`, after lint. It is another billed compile on `xcode-27`, on the order of the Release step already in `release-checks`. Drafts skip it.

**Xcode Cloud is untouched.** Pushes to `main` that change the app still archive there. The Xcode version for that workflow is an App Store Connect environment setting, not a file in this repository. This change does not start that workflow, does not dispatch TestFlight, and does not upload. A TestFlight binary built with Xcode 26.5 keeps the ITMS-90725 warning until that environment is an Xcode 27.

**Not changed.** The deployment target stays iOS 26.0. No package pin moved.

## 2026-12-14 (AudioStreaming is pinned to a fork commit until #156, #170, and #169 ship)

**The pin is a commit.** Upstream `1.5.0` is `075952b171e9bc1d4943beb386f5a669f8f7ff4a` (7 Dec 2026), and that commit is still the latest tag and the HEAD of upstream `main`. Three pull requests are open on top of it. `PlaybackEngineAudioStreaming` declares `revision: "89bc248857ddc28fefeef022bf55494743ba062f"` against `https://github.com/KevinTCoughlin/AudioStreaming`, branch `shoutkit/1.5.0-plus-156-169-170`. Switch the declaration back to an upstream `exact:` tag once those pull requests are in a release. The 2026-12-01 entry is the same shape: a commit, because waiting on a tag leaves the fixes out, and a branch reference is what the license table rules out.

**What the commit contains, in order, each with its original author (Chrizz Gelbach):**

- [#156](https://github.com/dimitris-c/AudioStreaming/pull/156), already rebased onto 1.5.0. Fast-forwarded, so the commits stay `80afc89` and `3fa0dcb`. The remote-source request timeout goes from 60 s to 15 s. A network path change reopens a stream that has received no data for 2 s. A stream without range support, and without ICY metadata or a restructured MP4, resumes by dropping bytes the player has already read, after checking the first 4 KB still match.
- [#170](https://github.com/dimitris-c/AudioStreaming/pull/170), cherry-picked from `927510d`. `playedEntries` and `currentLoopIteration` move into one `Atomic` `LoopTracking`. They were written from the source queue and the serialization queue with no common lock.
- [#169](https://github.com/dimitris-c/AudioStreaming/pull/169), cherry-picked from `4a2fb3b`. A second `stop()` / `play()` in quick succession starts the second item. `processSource` takes the next entry under the serialization queue, and the queue is cleared only when nothing was added since that entry was chosen.

**One conflict, in `AudioPlayer.swift`, between #170 and #169.** #156 does not touch that file. #170 applied cleanly onto #156. #169's patch then conflicted in two places, both the loop-tracking state #170 had just replaced:

- The stored properties. #170's `loopTracking` stays. #169's `enqueueGeneration` is added beside it. `playedEntries` and `currentLoopIteration` do not come back.
- The reset in `play(audioEntry:)`. It writes a fresh `LoopTracking()` and then increments `enqueueGeneration`.

The rest of #169 applied on its own. Checked after the fact: the branch's `AudioPlayer` files differ from #169's tree by exactly #170's patch (+33/−38), #170's cherry-pick matches `927510d` in those files, `StopThenPlayTests.swift` matches #169, and `RemoteAudioSource` matches #156. No conflict markers remain.

**Fork `main` was left where it is.** It is `ba5e07be`, the merge of fork pull request #2 (`shoutkit/sample-buffer-output-c5ce6c5`). That history is the sample-buffer work 1.5.0 replaced. It does not contain `075952b`. Moving `main` onto the tag would be a force-push, which this change does not do, and merging the tag into `main` would mix that superseded branch into the pin. The new branch is cut from the tag. Fork pull request #2 and `shoutkit/sample-buffer-output-c5ce6c5` are untouched.

**This machine could not run the package tests.** `AudioStreaming`'s manifest is iOS, macOS, and tvOS. There is no Swift toolchain here. `swift build` and `swift test` were not run.

**ShoutKit's own stall path stays.** A live http(s) URL goes through `SingleRequestStreamSource`, which opens one request and ignores the seek offset (DECISIONS.md, 2026-11-14). #156 edits `RemoteAudioSource`, which that path does not use. The fallback `play(url:)`, after the single-request source hands the stream back, does use it, so a fallback gets the 15 s timeout and the path-change reopen. An ICY stream, the usual radio case, is one of the streams #156 leaves on the old resume: a reopen starts from the beginning, which for a live server is the live edge.

`SingleRequestStreamSource` still sets `timeoutInterval` to 60. Its comment said that matched `RemoteAudioSource`. Matching #156 would make the request fail at 15 s, before the controller's 30 s stall ceiling (`PlaybackController`, `stallTimeout`), and the failure would be a stream error rather than the stall reconnect that ceiling already runs. That is a behavior change on the path #156 does not cover. The timeout stays 60. The comment now says why.

**Lockfiles were hand-edited.** The three resolved files that pin AudioStreaming (`Packages/PlaybackEngineAudioStreaming`, the workspace, and the nested project workspace) record the fork URL and revision `89bc248857ddc28fefeef022bf55494743ba062f`, and drop `"version"` because this commit is not a tag. `originHash` hashes the manifest and the dependency locations. The URL changed, so the stored hash is stale, and the first resolve on a toolchain will rewrite it. That is a re-resolution, not a failure. Same note as 2026-12-01.

**The license stays MIT.** GitHub reports MIT on the fork, which is upstream's license file at 1.5.0. `THIRD_PARTY_LICENSES.md` and the in-app Licenses footer name the fork as the pin and dimitris-c as the upstream. The vendored ICY notice is unchanged. libogg and libvorbis are still the AudioXCFrameworks binaries inside the package.

## 2026-12-13 (fuzz targets, built from the package sources on Linux)

`Fuzz/` is a SwiftPM package of libFuzzer targets for the code that reads input the app does not control: ICY and HLS metadata, the ICY demuxer and in-body headers, PLS and M3U playlists, Radio-Browser responses through the whole client, `holmdel://` links, the discovery snapshot and widget files, MetricKit payloads, and the iTunes Search response. Each target checks properties, not only that nothing traps. `Fuzz/README.md` lists them.

**Linux, not macOS.** The seeded random harness that found the two crashes in #317 lived outside the repository and ran on copies of the sources. Keeping it meant putting it somewhere it runs unattended. A fuzz run is minutes of CPU per target per night, and the only Mac runner that builds this tree is the billed `xcode-27` label; a standard Linux runner is free. Swift's libFuzzer support is also documented for swift.org toolchains, and whether the toolchain inside Xcode links it was not checked, there being no Mac in the loop when this was written.

**The real files, not copies.** The packages do not build on Linux (string catalogs, Factory, SwiftData, `os`). The files worth fuzzing mostly need none of that. Each mirrored target in `Fuzz/Sources/<Module>/` is a set of symbolic links to individual files in `Packages/`, under the real module's name so their `import`s resolve, with small stand-in modules for `os`, `OSLog` and `AudioToolbox`, and a `LinuxSupport` module imported by compiler flag for `Bundle.module`, `String(localized:bundle:)`, and Foundation's networking and XML halves. All of `RadioDirectory` except its Factory container and its URLSession transport builds this way, so `RadioBrowserDirectoryClient` is fuzzed end to end over a canned transport.

**One production change to make that possible.** `HTTPTransport.swift` held both the `HTTPTransporting` protocol with its retry helper and the URLSession-backed actor, and the actor sets session options Foundation on Linux does not have. The protocol, its error type and its extensions moved to `HTTPTransporting.swift`, unchanged. The fuzz package links that file and supplies a transport that refuses.

**Two jobs.** `fuzz-replay` in `ci.yml` builds the targets and runs every committed input once, on each pull request; it fuzzes nothing. It will also fail when a mirrored file starts using an Apple-only API, which is a cost: the answer is a stand-in or dropping the link, and the README says so. `fuzz.yml` fuzzes nightly, three minutes a target and four at a time, carries what it finds between runs in a cache, and uploads failing inputs.

**What it cannot say.** These run against Foundation on Linux. Much of that is the code Apple ships; some is not. `XMLParser` there traps on malformed documents this code never sees fail on Apple platforms, so the SHOUTcast XML lists are not fuzzed, and a case-insensitive search mishandles a NUL, so one target skips those inputs. A finding is confirmed by a test in the package's own suite, which CI runs on a Mac. SwiftData, SwiftUI, AVFoundation and Accelerate code is out of reach, and so is `PlaybackController`.

**What the first runs found, all fixed here with package tests:** a playlist entry with a scheme and no host (`http:/live.mp3`, `http:live.mp3`) was returned as the stream; `CustomStation.streamURL(from: "[]")` returned `https://[]`; a custom station on the host `www.` got an empty name; a tag starting with a combining mark merged with the tag before it when the tags column was read back, because the list was split on `Character` commas; and a SHOUTcast station named only `[HD]` was kept with an empty name (found by reading, since that path cannot be fuzzed here). Left alone: `AutoGain` keeps an infinite reference for good after one infinite level, which the analyzer cannot produce because it clamps to 0…1; `StationNameFormatter.normalize` is not idempotent for nested brackets; a `title=`/`artist=` field pair is not checked for `key="value"` soup the way a combined title is; a widget snapshot dated in the future stays showable until that date passes; and a station URL whose host Foundation rewrites into text it then refuses (`http://˚` becomes `http://xn-- -gcb`, with a space) makes a discovery snapshot that saves and does not load, so the directory is asked again, and is dropped from a `holmdel://` link built from a station that has one.

## 2026-12-12 (Linux CI rejects shipping configs that bloat the binary)

`ENABLE_TESTABILITY = YES` passes `-enable-testing` to swiftc. That is what the Debug configuration is for: the project-level Debug build settings turn it on, which is what lets a test reach an internal symbol. The same flag on Release, Beta, or any other configuration keeps internal symbols reachable and blocks optimizations that shrink the binary. It still builds. `STRIP_INSTALLED_PRODUCT` defaults to YES, which strips the symbol table when the product is installed. Setting it to NO leaves those symbols in a shipping archive. Debug may set NO; that is the old Xcode Debug template, and it does not change what an archive installs. Leaving the setting unset is also fine, which is what this tree does.

Neither mistake shows up in the per-PR Debug simulator job. The Release compile that would carry the larger binary runs on `main`, on the billed `xcode-27` runner, and it does not measure size. `.github/scripts/check-release-build-settings.py` reads `HolmdelApp/Holmdel.xcodeproj/project.pbxproj` and `HolmdelApp/Config/*.xcconfig` as text. `ENABLE_TESTABILITY = YES` and `STRIP_INSTALLED_PRODUCT = NO` fail the job unless they are scoped to Debug: a configuration named `Debug`, `Debug.xcconfig`, or a `[config=Debug]` / `[config=Debug*]` condition with no other `config` condition. An unconditional line in `Release.xcconfig`, `Beta.xcconfig`, or `Shipping.xcconfig` fails. Beta includes Release, and the shipping file is what Xcode Cloud and the Release CI build apply to every target. `COPY_PHASE_STRIP` and `ENABLE_TESTING_SEARCH_PATHS` are different settings and are not part of this check.

The job is `release-build-settings` in `.github/workflows/ci.yml`. It runs on `ubuntu-latest` on every pull request and on `main`, beside the other text checks. The mac jobs do not wait on it, and it never runs on `xcode-27`. `--self-test` builds failing fixtures, including edits of a copy of this project, so a parser that stopped seeing the Debug `ENABLE_TESTABILITY` line cannot pass.

## 2026-12-12 (a manual Actions workflow can sign and upload to TestFlight)

**Xcode Cloud still uploads pushes to `main`.** The post-clone gate, the App Store Connect file rule, and Apple-managed signing are unchanged. `release.yml` still only drafts a GitHub Release.

**GitHub Actions can archive the iOS app when someone asks it to.** `.github/workflows/testflight.yml` is `workflow_dispatch` only. It does not run on push or on a pull request, and the job refuses every ref except `main` and a `v*` tag. The workflow file is the program that receives the signing secrets, so a dispatch from a branch would run that branch's copy. The runner is `xcode-27` because the deployment target is iOS 26. That label is billed, which is why this job is not on the CI graph. `upload` defaults to off: a dispatch signs and exports an IPA and stops. Uploading is the checkbox, and it requires a `build_number`. The committed `CURRENT_PROJECT_VERSION` stays `2`. The number is an `xcodebuild` override for that archive, so a local archive is unchanged unless the same script is given `BUILD_NUMBER`.

**What the archive contains.** Scheme Holmdel, Release, `generic/platform=iOS`, with `HolmdelApp/Config/Shipping.xcconfig` set the way Xcode Cloud and a hand archive set it. The watch app is embedded (`Watch/HolmdelWatchApp.app`, companion id `com.cascadiacollections.holmdel`). The phone widget and the watch widget are embedded with it. tvOS is scheme `HolmdelTVApp` and bundle `com.cascadiacollections.holmdel.tv`, a different App Store Connect app, so it is not an input. Mac Catalyst is a destination of the Holmdel scheme and is not in this destination. Whether the store build offers the Mac app is still open (`docs/RELEASING.md`).

**Signing stays automatic.** The project is `CODE_SIGN_STYLE = Automatic`, team `9L45FNA7XM`. An App Store Connect API key (`-authenticationKeyPath`, `-allowProvisioningUpdates`) creates or downloads profiles for the four iOS bundle ids. Apple does not store the private key of a distribution certificate created on a Mac, and the TestFlight builds were signed with one that already exists, so the workflow imports that `.p12` into a temporary keychain instead of minting a certificate on every run. The keychain, the `.p12`, and the `.p8` are deleted in an `if: always()` step. Profiles are not a secret: one profile secret cannot cover the app, the widget, the watch app, and the watch widget, and it goes stale when an entitlement changes. The IPA is not uploaded as a GitHub artifact. The repository is public.

**The script is the one a Mac runs.** `.github/scripts/testflight-archive.sh` archives, exports with method `app-store-connect` and `testFlightInternalTestingOnly` false (what `docs/TESTFLIGHT.md` already requires), and uploads with `xcrun altool` when asked. `xcodebuild`'s own upload destination ignores the API key and wants a signed-in Apple ID, which the runner does not have. Without the CI secrets the script uses the login keychain, so the hand `xcodebuild archive` steps still work. CI runs `--self-test` on Ubuntu. That test does not archive and does not talk to Apple.

**Not done.** The workflow does not submit for Beta App Review, does not add the build to the external group, and does not coordinate its build number with Xcode Cloud's counter. Both can upload 0.5.1, and App Store Connect rejects a duplicate. The five secrets are documented in `docs/RELEASING.md` and are not in the repo. Until they are set, a dispatch fails the preflight and uploads nothing.

## 2026-12-07 (AudioStreaming 1.5.0, and AirPlay on the Mac without the fork)

**The pin is upstream `exact: "1.5.0"`.** That tag is `075952b171e9bc1d4943beb386f5a669f8f7ff4a` (7 Dec 2026), which is also `main`. [The compare](https://github.com/dimitris-c/AudioStreaming/compare/1.4.6...1.5.0) is [#167](https://github.com/dimitris-c/AudioStreaming/pull/167), the opt-in `AVSampleBufferAudioRenderer` output, and the release commit. `PlaybackEngineAudioStreaming` declares `exact: "1.5.0"` against `dimitris-c/AudioStreaming`. The three resolved files record that revision and `"version" : "1.5.0"`. The URL did not change, so `originHash` stays. `THIRD_PARTY_LICENSES.md` records 1.5.0 as MIT.

**#298 does not land.** It is still open. It pins `KevinTCoughlin/AudioStreaming` at `f514c49e` so Mac Catalyst can use an unmerged sample-buffer output (upstream PR 158, which #167 supersedes). A fork with no recognized license is what the dependency review warns about. Nothing in `Package.swift`, the resolved files, or `project.pbxproj` points at that fork. This change does not start from that branch. It takes the same Catalyst-only scope and uses the release.

**Catalyst builds the player in `.renderer`. iOS and tvOS stay on `.remoteIO`.** `AudioPlayerOutputMode.renderer` is the whole opt-in. The default, and `AudioPlayer()`, remain the output audio unit. On Mac Catalyst that unit does not follow a device picked in `AVRoutePickerView`, so the Mac build goes silent and more than one AirPlay room cannot work. iPhone, iPad and tvOS already follow the session route, which is why #298 did not change them and this does not either. The mode is fixed for one player's life, same as `outputSampleRate`, so `PlaybackRenderFormat.playerConfiguration` passes `audioOutputMode` when the player is built. It is not flipped when a route appears: on Catalyst the player has to be a renderer before the picker is used. The session category was already `.playback` with `.longFormAudio`, which is what the renderer asks for.

`AudioPlayerConfiguration`'s other fields are the ones the 2026-12-05 entry spelled out so the player matches `.default` apart from the rate: logs off, underrun threshold 7, `flushQueueOnSeek` false, `assumeEncoderDelay` false. `outputMode` defaults to `.remoteIO` in both `.default` and the public initializer, so naming it does not turn the logger on. On iOS and tvOS the value passed is `.remoteIO`.

**What the renderer changes, read from 1.5.0.** The engine still renders. The EQ and the attached nodes stay in front of the output. The renderer asks for audio on its own queue.

- Metadata, item changes, progress and the end of the queue are reported when they are heard, through boundary observers on the synchronizer (`metadataReceived` calls `notifyWhenHeard`). On `.remoteIO`, `notifyWhenHeard` runs the block immediately.
- A stall sets the synchronizer rate to 0 instead of playing silence, and resumes once enough audio is back. The player state goes to `.bufferring` and then `.playing`. That is the existing buffering report. It is not a `.stopped` failure.
- A media-services reset rebuilds the renderer and continues from what was heard, unless another reset landed within two seconds or the renderer failed for another reason. That second failure stops the player in `.error`.
- On device outputs the renderer stays about a route-latency plus 0.25 s ahead. On AirPlay, CarPlay, Mac Catalyst and an iOS app running on a Mac, it does not cap that lead, because AirPlay needs the room to buffer.
- `volume` in renderer mode sets the renderer's volume, not the mixer. AirPlay speakers ignore it and use the system volume. The fade-in still runs. On AirPlay it does not change the speaker.
- Frame filters are fed the audio as it is heard, from the buffers already sent to the renderer, not from a mixer tap that runs when the audio is rendered. The level meter on the Mac therefore matches what is heard. Those buffers are taken before the renderer's volume, so the meter does not show the fade-in. On iOS the tap is still the mixer, after the fade.

**The level-meter deadlock does not need a workaround here.** `FrameFilterProcessor` used to hold its entries lock while removing the mixer tap, and `removeTap` waits for a tap block that takes the same lock. 1.5.0 takes the lock only to copy or edit the list, and a second lock covers install and remove. The tap block never takes that second lock. Our teardown is `frameFiltering.remove` when the last plug-in goes, `remove` then `add` when the filter is reinstalled, and dropping the player on `start()`, rejoin and media-services reset. There was no local workaround to delete. The 1.5.0 split covers those calls.

**The fork's metadata timing patch is not reimplemented.** `f514c49e` delayed ICY titles by `bufferedSeconds` and, on a seek or a new item, dropped pending titles instead of delivering them. 1.5.0 delays titles until the audio is heard, which is the part that mattered, and it does it from the output clock rather than a fixed delay. Its flush, which a new item and a seek both use, delivers pending `notifyWhenHeard` blocks rather than dropping them. ShoutKit does not need a second delay, and it does not need to drop titles itself:

- Every `start()` and every rejoin calls `replacePlayer()`, which drops the previous player. `AudioPlayer.deinit` calls `output.shutdown()`, and that removes pending heard-callbacks without delivering them.
- A callback that was already queued still carries the old player. `executeOnMainActor(for:)` ignores it unless that player is still `self.player`. A title from the station just left cannot land on the new one.
- The same player is not kept across a station switch. The one `play` on an existing player is the single-request fallback, and it is the same URL. A title flushed at that moment is a title for the station still playing.

Live radio does not seek. Nothing in ShoutKit schedules its own metadata delay.

**Renderer failure is `.audioSystemError(.playerStartError)`, and it retries.** The #167 description says `AudioSystemError.rendererFailure` is a new public case. The tagged `AudioSystemError` has no such case. `SampleBufferAudioOutput.handleRendererFailure` calls `onFailure`, and `AudioPlayer` turns that into `raiseUnexpected(error: .audioSystemError(.playerStartError))` with the comment that a new case would break exhaustive switches. `start()` uses the same case when the output throws. `AudioStreamingPlaybackError.classify` switches over every `AudioPlayerError` and every `AudioSystemError`. `.playerStartError` becomes `PlaybackError.streamFailed`, which is retryable: the Now Playing copy is the existing "tap to retry", and the bounded reconnect runs. A URL error is still unwrapped first, so a dropped connection stays `.noInternet` when that is what it is. The session's own media-services reset still replaces the player and reports `.audioServicesReset`, which is not retried and waits for the listener. A late error from the player just dropped fails the identity check.

**The 2026-12-05 energy change is untouched.** `playerConfiguration` still sets `outputSampleRate` to the route rate (44.1, 48 or 96 kHz). `configureSession` still asks for a 40 ms IO buffer before the first `setActive`. `.normal` still detaches the equalizer instead of leaving a flat one in the graph. The sleep-timer countdown still mounts only while `scenePhase == .active`. The IO-buffer preference is what the output unit uses. The renderer pulls on its own queue. The preference stays, because iOS and tvOS are still on that unit, and setting it on Catalyst does not change the rate match or the equalizer.

**Not heard on a speaker.** This was read from 1.5.0 and from #298, and the package tests lock the mode and the error mapping. Nobody has picked an AirPlay speaker from the Mac build, or from an iPhone on the default output, with this pin. A stall, a media-services reset, and a station change while a title is still ahead of the audio are the same gap.

## 2026-12-06 (the playing indicator is animated by Core Animation, and costs nothing behind a sheet)

Profiled on an iPhone 18 Pro (iOS 27.3, Release with `Shipping.xcconfig`), streaming in the foreground with Show Visualizer off so nothing else moved: the main thread still used 2 to 3.5% of a core, on Listen Now and with Now Playing covering it alike. It was `PlayingIndicator`, the three bars over the playing station's artwork.

It was a `TimelineView(.animation(minimumInterval: 0.12))`, so about eight SwiftUI updates a second, each a graph update, a layout pass and a commit that takes a few milliseconds in this view tree. The 2026-08-03 change pauses it when the scene is not active. A sheet does not make the scene inactive, so with Now Playing open, which is where a listener with the screen on mostly is, it kept ticking under the sheet where nobody could see it.

`PlayingIndicator` now hosts `PlayingIndicatorBarsView`: three layers, each with one repeating, auto-reversing `CABasicAnimation` on its height, offset in time so the bars are never in step. The render server runs them, and this process does nothing per frame, visible or covered. Measured: main thread 0.0% in the same runs, whole process 3.7 to 4.4% down to 0.45%.

- **Same motion, to the eye.** The period (about 1.05 s) and the stagger between bars are the old sine's. The curve is ease-in-out between 4 and 14 points, which follows a sine closely.
- **Animations are put back when the view returns to a window.** Core Animation removes them when a view leaves its window or the app is backgrounded. A test covers pause, resume and leaving the window.
- **Still rests** when the caller isn't playing, under Reduce Motion, and when the scene isn't active.

## 2026-12-06 (the level meter is drawn by Core Animation, not by SwiftUI on every frame)

Profiled on an iPhone 18 Pro (iOS 27.3, Release with `Shipping.xcconfig`), streaming with Now Playing on screen: the app used 18.4% of a core, and about 4% with Show Visualizer off. Almost all of the difference was the main thread and SwiftUI's render thread. The analysis the 2026-11-10 entry costed (ten DFTs a second) was 0.1%.

**What cost it.** `AudioLevelsView` gave SwiftUI a new frame ten times a second and `.animation(_:value:)` to ease between them. SwiftUI runs that on the display's refresh rate, 120 Hz on this phone, and each pass is a graph update, a layout pass and a commit on the main thread.

**What didn't fix it.** Drawing the 24 bands as two animatable shapes in place of 72 views changed nothing that mattered (18.0% against 18.4%): the cost is running an update per display frame, not how many views are in it. A `Canvas` on a 30 Hz `TimelineView` with its own easing got to 14.6%, because each tick is still a SwiftUI update, and each one here takes about three milliseconds.

**What did.** `LiveAudioLevelsView` on UIKit platforms now hosts `LevelMeterLayerView`: two `CAShapeLayer`s, bars and caps. A frame from the engine sets each layer's path and adds one `CABasicAnimation` from the path on screen to the new one. The render server interpolates it at the display's rate, so the motion is as smooth as before and this process works ten times a second, not 120. Frames go to the layer through a plain object SwiftUI does not observe (`LevelMeterSurface`), and the auto-gain state is a local in the metering task, so a frame is no longer a view update at all. Measured: 5.0% of a core, wakeups 112 to 67 a second.

- **Paths must keep their shape.** Core Animation interpolates two paths only when they have the same elements. `LevelBarsLayout` builds every capsule from the same ten elements whatever its size, and a cap for a silent band is an empty rectangle in place, not a missing one. A test pins the element count.
- **The layer meter draws in the tint color.** A `UIView` can't read SwiftUI's foreground style, but `.tint` does reach `tintColor`. All three call sites use `.foregroundStyle(.tint)`, so nothing changes on screen. A caller that wants another color sets `.tint`.
- **`AudioLevelsView` stays, as the data-driven view and the macOS and watchOS path.** It is now the `Canvas` version described above, eased by `LevelMotion`, and its timeline stops when the bars reach the newest frame. Its `animation: Animation?` parameter became `easing: Easing?` (a duration; the curve is ease-out), because a SwiftUI `Animation` can't be evaluated by hand. `LiveAudioLevelsView.restAnimation` is `restEasing` for the same reason. Nothing outside this repository used either.
- **Reduce Motion** still hides the live meter, and the layer view adds no animation when it is on.

Background streaming was measured in the same session and left alone: under 1% of a core, under one wakeup a second and 49 MB, with or without this change.

## 2026-12-06 (duplicate recents keep the same row on every device: schema version 3)

**`RecentStation` has a new optional attribute, `syncID`, and the duplicate-recents merge keeps the row with the smallest one.** The 2026-12-05 entry fixed the favorites half of this and left recents, because nothing on a `RecentStation` was immutable. The merge kept the most recently played row, but `playedAt` changes on every play: a device that played the station again before the other device's row arrived thinks its own row is newest, the other device thinks the opposite, each deletes the other's, and both deletes sync. `syncID` is a random UUID string written once at insert (the initializer's default) and never changed, so every device ranks the rows the same way. The kept row then takes the newest play's `playedAt`, hidden flag and station details from whichever copy had them, and the sum of the play counts, so the result reads as the old merge's did. `LibraryStore.logRecent` collapses through the same code.

**Schema version 3 is additive, as CloudKit requires.** `syncID` is optional with no unique constraint, and nothing is renamed or removed. `ShoutKitSchemaV2` is now frozen in its own file (the `CONTRIBUTING.md` steps), and the plan's new stage is `.lightweight`: existing rows migrate with `syncID == nil`. They are not backfilled, because two devices writing different random IDs to the same row would disagree until the conflict resolved, which is the problem this fixes. A row with a `syncID` outranks one without; between two rows without one the merge falls back to the latest `playedAt`, the old rule. So a recent written before this version, or by a device still on an older build, can still lose both copies the old way. That window stays open for an older row until it is trimmed from the 25-row history, and for a device until it updates. `RecentStation.latestByStationID`, which only picks a row to show and deletes nothing, still prefers the latest play.

**The production CloudKit schema must be deployed before a build with version 3 ships.** The new field (`CD_syncID` on `CD_RecentStation`) appears in the Development environment the first time a debug build syncs; "Deploy Schema Changes" in the CloudKit Console copies it to Production (`docs/RELEASING.md`, "iCloud sync"). Until then a TestFlight or App Store build cannot save recents to iCloud. It is a one-way, owner-only step, and deploying it early should be harmless, since older builds do not read the field.

## 2026-12-05 (duplicate favorites keep the oldest row, and route loss reaches a reconnect)

**The favorite kept by the duplicate merge is chosen by `createdAt`, not `sortIndex`.** The 2026-11 iCloud entry said both devices pick the same survivor because the merge sorts on synced values. Synced is not the same as equal at the moment of the merge: `sortIndex` changes on every reorder, so a device whose reorder hasn't uploaded holds a different value from the device it merges with. Each then kept the other's row and deleted its own, and both deletes synced, removing the station everywhere. `createdAt` is written once at insert. The survivor takes the best `sortIndex` among its copies, so the list position is kept. Recents have the same weakness through `playedAt` (a play on one device before the other's row arrives), and nothing on a `RecentStation` is immutable, so fixing that needs a new schema version; not done.

**The AudioStreaming engine reports `.routeLost` whatever its player is doing.** It used to send it only while the player was playing or buffering. During a reconnect's backoff the player is stopped, so an unplug was never reported and the pending reconnect started the stream on the speaker. `PlaybackController.handleRouteLost` already decides by its own state and ignores a paused or idle one. During a backoff it now cancels the reconnect and parks as paused, and a returning route restarts the stream. The watch engine keeps its own check (`timeControlStatus != .paused`); whether it has the same gap has not been checked on a watch.

**The vendored ICY metadata parser keeps apostrophes and semicolons.** It was copied from AudioStreaming, which deletes every `'` and splits on every `;`, so "Don't Stop Believin'" showed as "Dont Stop Believin" and "Earth; Wind & Fire" as "Earth". A quoted value now ends at a `'` followed by `;` and then the next `key=` or the end, the boundary `ICYMetadataParser.fields(from:)` already uses. `ICYMetadataParser`'s own tests never caught it because they feed it the raw block, not the value the demuxer extracts.

## 2026-12-05 (stations added by URL are favorites with their own stream URL)

A station that isn't in Radio-Browser or SHOUTcast could not be played at all. Favorites now has an Add Station by URL sheet: paste a stream URL, or a `.pls`/`.m3u` playlist link, and optionally a name.

**No schema change.** `FavoriteStation` already stores `streamURLString`, and every directory the app builds is wrapped in `PreferredRadioDirectory`, whose `streamEndpoint(for:)` plays `preferredStreamURL` before asking its backend. A custom station is therefore an ordinary `Station` saved through `LibraryStore.addFavorite`. It plays, reorders, syncs over iCloud, appears in recents, and resolves for Siri like any other favorite. A separate `CustomStation` model was considered and rejected: it would have been a CloudKit schema change (`docs/RELEASING.md`, "iCloud sync") for no behaviour the favorite row lacks.

**Ids are `custom-<uuid>`.** The prefix means the id never parses as a UUID, so `RadioBrowserDirectoryClient.reportPlay` skips it and no play report is sent to the community directory for a stream it doesn't list. A test asserts that.

**Playlists are resolved when the station is added, not when it plays.** The engine plays streams, not `.pls`/`.m3u` files. Resolving at add time stores a playable URL, reuses `PlaylistParser`, and puts the one network failure where the listener can see it and correct the address. The cost: if a station moves its stream behind the same playlist link, the listener re-adds it. `.m3u8` is HLS and is stored as given.

**Input rules.** Whitespace is trimmed. An address with no scheme is read as https, as a browser would. Only http and https are accepted; http is allowed because many Icecast servers serve nothing else, and ATS already permits it for streams. A stream URL already saved as a favorite is refused instead of creating a second row.

The parsing and resolution live in `RadioDirectory` (`CustomStation`, MIT), so they are host-testable; the sheet is `LibraryFeature/AddCustomStationView`. The transport-error mapping the SHOUTcast client had privately moved to `RadioDirectoryError(wrapping:)` so both use it.

Not done: editing a custom station's name or URL (delete and re-add), and custom artwork. The Android client does not have this yet.

## 2026-12-05 (release readiness: the version check, and the commit in TestFlight builds)

Going through `docs/ROADMAP.md`'s release-readiness list before the first public release turned up two things that would have gone wrong on the day.

**Tagging `v0.5.1` would have failed `release.yml`.** `check-marketing-version.sh` required exactly twelve `MARKETING_VERSION` entries. The UI-test target added in #248 (2026-11-14) made it fourteen, all reading `0.5.1`, so the script exits 1 at "appears 14 times; expected 12" for any tag. Nothing ran the script except a tag push, so nothing noticed. The count is gone: the check is that every entry carries one value, which is what App Store validation needs. It now also runs on every PR, in the existing `deep-links` job, so a target that drifts fails where it was introduced. A tag that differs from the project now fails instead of warning; `v0.4.0` stays exempt, because it was tagged against `0.5.1` on purpose (2026-11-01). The 2026-11-01 entry said to make the mismatch a failure once the two were back in step, and the first tag that would be is `v0.5.1`.

**No TestFlight build has shown its commit.** `Release.xcconfig` defaults `GIT_COMMIT_SHA` to `local`, which `AppInfo` hides, and the docs said "CI and the deploy scripts pass the real value". GitHub Actions doesn't archive, and Xcode Cloud, which does every upload since #229, never set it. The post-clone hook (both copies) now rewrites that one line to the first seven characters of `CI_COMMIT` before running the TestFlight gate. A build setting can't be passed to Xcode Cloud's `xcodebuild` any other way short of an `XCODE_XCCONFIG_FILE`, and that variable is already `Shipping.xcconfig`. The rewrite touches only the clone. If it can't stamp it warns and carries on: a missing commit in Settings is not worth a failed upload. It is verified by running the hook against a stub repository, not yet on Xcode Cloud; the next upload is the check (Settings → About should read `0.5.1 (N) · <sha>`).

**Build numbers.** Xcode Cloud numbers archives from its own counter, not the committed `CURRENT_PROJECT_VERSION = 2`. The constraint that matters is that the next 0.5.1 upload is above 31; that is a setting in the Xcode Cloud workflow, and step 4 of `docs/RELEASING.md` now says to check it.

`docs/APP_STORE_LISTING.md` was also stale: its description said favorites and history stay on the device, which stopped being true when iCloud sync shipped on by default. The description and What's New now say what syncs and where.

## 2026-12-05 (background listen: match the route's sample rate, and wake the renderer less often)

Reported from Settings > Battery on this date: ShoutKit at 4% over 36 minutes, 0 minutes on screen, 36 minutes in the background, and the phone hot, for one live station with the screen locked. Heat on a screen-off audio session is CPU on the render thread, not the radio by itself.

**Checked, and not the steady-state cost.** Each of these already stops, or never starts, while the screen is locked:

- The level meter. `LiveAudioLevelsView` meters only when `isActive && scenePhase == .active`, and cancelling that task ends the stream, which removes the mixer tap (`PlaybackController.audioLevels`). The DFT cost in the 2026-11-10 entry is while a meter is on screen.
- `PlayingIndicator` pauses its timeline on `scenePhase != .active` (2026-08-03).
- Now Playing is pushed on a track change and a playback-state change. Nothing writes `MPNowPlayingInfoPropertyElapsedPlaybackTime` on a timer. Lock-screen artwork is one fetch per URL.
- Album art is one lookup per track, retried on a duplicate ICY title only when that lookup produced nothing (2026-11-25). A repeated title does not rewrite listening history.
- ICY metadata arrives in the stream. It is not polled.
- Watch connectivity sends one application context when a station is chosen. It does not poll.
- There is no analytics SDK. MetricKit is the opt-in diagnostics subscriber; it delivers about once a day.
- `DebugResourceMonitor` is `#if DEBUG`, every 30 seconds, and compiles out of Release.
- The Quick Play widget heartbeat is a file write every five minutes and does not reload the widget.
- The PCM ring is already 10 seconds (`AudioPlayerConfiguration.default`). A live station sends at realtime; a larger buffer does not let the radio sleep. `networkServiceType` is already `.avStreaming`. Reconnects stay bounded and run only after a failure.
- AudioStreaming's latest release is still 1.4.6 (3 Dec 2026). `main` is one README commit past that tag. Nothing newer fixes CPU or energy. The lever 1.4.6 added is `outputSampleRate`, which the 2026-12-03 entry left unused.

**The render thread was converting twice.** `AudioPlayer()` is `AudioPlayerConfiguration.default`: output rate 44.1 kHz, logs off. `play(source:format:)` ignores `format` and decodes to that rate. The iPhone playback route runs at 48 kHz, so the output unit resamples 44.1 → 48 on every hardware callback for the whole session. Upstream's note on #146 describes the 48 kHz source as worse (48 → 44.1 in the decoder, then 44.1 → 48 in the output unit). `streamOutputFormat()` was that same 44.1 kHz layout and is still passed, now at the player's rate, so the ignored argument cannot drift.

The player is built at 44.1, 48, or 96 kHz, whichever the active session reports within 1 Hz. Anything else — 0 before activation, a voice rate — stays on 44.1. `sampleRate` is read after `setActive`, because it is 0 until then; if that differs from the player just built, the player is replaced before the stream starts. A resume whose route rate changed does the same and then rejoins, because the replacement is not in `.paused`. A same-rate resume still calls `player.resume()`. A route change during playback does not rebuild: that would cut a stream that is already coming out of the new route. The mismatch lasts until the next start, resume, or rejoin.

The public initializer's defaults are not `.default` (`enableLogs` is `true` there). The configuration is spelled out and a test locks the 44.1 kHz case to `AudioPlayerConfiguration.default`, so logs stay off.

**The hardware callback was whatever the route picked.** The 2026-08-03 power review left `setPreferredIOBufferDuration` open: a longer buffer is fewer render wakeups, and it trades against latency. It is now 40 ms, set in `configureSession` (launch and media-services reset), before the first `setActive`. Not on every resume — setting it on an active session can reconfigure the hardware. 40 ms is about 1920 frames at 48 kHz and 3840 at 96 kHz, under AudioStreaming's 8192-frame `maxFramesPerSlice`. The route may clamp it. Playback does not depend on the call succeeding. A route change can restore a shorter buffer until the next time the session is configured; that is accepted rather than re-set from the route notification, which would risk a notification loop.

**`.normal` was leaving an equalizer in the graph.** `reattachEqualizerIfNeeded()` skips `.normal`, but `setEqualizerPreset(.normal)` attached a five-band unit and zeroed it. Those biquads stay on the render thread until the next rebuild. `.normal` now detaches the node. A listener who never leaves Normal is unchanged after the first `start()`, which already rebuilt without the node.

**The sleep-timer countdown ticked while locked.** The 1 Hz `TimelineView` was mounted whenever the timer was running, including with Now Playing still up and the screen off. It now mounts only while the scene is foreground-active. `SleepTimer`'s task still fires the pause. The countdown freezes on the last date until the scene is active again.

Not measured here. This environment has no iOS device. The numbers that matter — CPU time on the audio thread, wakeup count, thermal state, battery over 30 minutes of locked playback — are the on-device plan in the pull request. The values stand or get revised from that, before merge.

## 2026-12-03 (AudioStreaming goes back to a release: `exact: "1.4.6"`)

**Upstream tagged.** `1.4.6` is `3e484f78eb7a68dacedbf19f51df22aa9699b22b` (3 Dec 2026). The 2026-12-01 entry pinned `main` at `c5ce6c5a` because the crash fixes were untagged, and said the pin goes back to `exact:` when upstream tags. It has, so `PlaybackEngineAudioStreaming` declares `exact: "1.4.6"` and `THIRD_PARTY_LICENSES.md` drops its exception.

**What 1.4.6 adds over `c5ce6c5a`: two commits, one in the library** ([the compare](https://github.com/dimitris-c/AudioStreaming/compare/c5ce6c5a113bc12e6e176e12a89f3bcb876b4a2e...1.4.6)).

- [#146](https://github.com/dimitris-c/AudioStreaming/pull/146) adds `AudioPlayerConfiguration.outputSampleRate`, default 44100, and builds the player's output format from it once, in `init`. `play(source:entryId:format:)` and `queue(source:entryId:format:)` keep their signatures but now ignore `format` and decode to the player's own format. We call `AudioPlayer()` with the default configuration and pass `streamOutputFormat()`, which is that same 44.1 kHz stereo float format, so nothing changes for us: no source edit, same audio. `streamOutputFormat()` is now an argument nobody reads; it stays until the parameter is removed upstream.
- [#166](https://github.com/dimitris-c/AudioStreaming/pull/166) reworks the sample app. Nothing under `AudioStreaming/` but the three files of #146.

The vendored ICY parsers and MIME table were rechecked at `c5ce6c5a`; neither commit touches their originals, so their headers stand. The codec binaries are the same AudioXCFrameworks 1.0.0 as on 2026-12-01.

**Not taken up: `outputSampleRate`.** Upstream's note is that a 48 kHz device resamples twice when the player stays at 44100 (source to 44100, then 44100 to the hardware rate). Matching `AVAudioSession.sampleRate` would remove one conversion, but the rate is fixed for the player's lifetime and the route can change under it, so it needs the player replaced on a rate change and a listen on real hardware. A separate change, if it is worth it.

**Lockfiles were hand-edited again.** No Swift toolchain here. The three resolved files that pin AudioStreaming now record the tag's revision and `"version" : "1.4.6"`. `originHash` is left as it was; if a toolchain rewrites it, commit the churn.

**The AirPlay branch still needs a fork.** #298 pins `KevinTCoughlin/AudioStreaming` for upstream PR 158, which is open and not in 1.4.6. Before it merges, its branch wants rebasing from `c5ce6c5a` onto 1.4.6 so it does not move the app back off the release's two commits.

## 2026-12-03 (Apple TV gets Search and a Favorites shelf, without linking `SearchFeatureCore`)

**What changed.** The tvOS app was one screen: Recent and Popular shelves, with no way to reach a station that was in neither. It is now two tabs. Listen is the old screen plus a Favorites shelf. Search is the system search tab (`Tab(role: .search)` hosting `.searchable`), with results in a grid of the same cards. A station is saved from its card's context menu, which the Siri Remote opens with a long press on Select, or from a button beside Play and Stop in the now-playing banner. Favorites are the same `FavoriteStation` rows the phone writes, so with iCloud sync on they are one list across devices.

**Why the search is forty lines in `TVSearchView` and not `SearchViewModel`.** The view model's default initializer resolves its directory through Factory, and `TVAppDependencies` bypasses Factory on purpose so nothing on the TV can resolve a stub. Linking `SearchFeatureCore` would bring FactoryKit into the tvOS binary for one debounce. Genre chips and filters, the rest of what the model holds, have no surface on this screen. `task(id:)` on the trimmed query gives the same cancel-and-supersede behavior. If the TV grows genre browsing or filters, that is the point to link the package and pass `directory:` explicitly.

**Two differences from the phone, both deliberate.** The debounce is 500 ms, not 300: a letter on the TV keyboard is a swipe and a click. And the previous results stay on screen while the next query loads, because a spinner replacing the grid on every keystroke moves focus off the results.

**The iCloud switch now says whether sync is running.** Checked while adding the shelf, since a Favorites list is only one list if sync works. The wiring from 2026-11-22 is all there for the TV: the entitlement and container, `remote-notification`, `observeRemoteChanges()`, and the CI check that the six container names agree. What was missing is any sign of the outcome. `ShoutKitModelContainer.isCloudSyncActive` was written and never read, on any platform, so a build that fell back to a local store looked the same as one that synced. Under the TV's switch there is now one line: syncing, not signed in to iCloud (`CKContainer.accountStatus()`), or iCloud not available to this build. The account is only asked about when the container opened with sync, because CloudKit ends a process that has no entitlement. The phone and watch got the same line in the change after this one, which also moved the logic into `Persistence` as `CloudSyncStatus`.

**Not verified on hardware.** This was written on a machine with no Xcode. `swiftformat --lint` passes locally; SwiftLint and the tvOS compile run in CI (`release-checks`, dispatched by hand on the branch, since that job does not run on pull requests). Nobody has driven it with a remote yet: focus movement between the keyboard and the grid, and the long-press menu, are the things to try first.

## 2026-12-01 (AudioStreaming moves off 1.4.5 onto main `c5ce6c5`, because the crash fixes are untagged)

**The latest tag is still the pin we had.** `1.4.5` is `e28a74b7` (14 Sep 2026). Nothing newer is tagged. `main` is 17 commits ahead, at `c5ce6c5a113bc12e6e176e12a89f3bcb876b4a2e` (1 Dec 2026, [the compare](https://github.com/dimitris-c/AudioStreaming/compare/1.4.5...c5ce6c5a113bc12e6e176e12a89f3bcb876b4a2e)). `THIRD_PARTY_LICENSES.md` says dependencies are pinned to stable releases and never to a branch. This pin is a commit, not a branch: the two fixes below abort the process, and waiting on a tag leaves them out. When upstream tags, the pin goes back to `exact:`.

**Why this commit, checked in the source rather than the titles.**

- [#148](https://github.com/dimitris-c/AudioStreaming/pull/148) stops the audio hardware in `AudioPlayer.deinit` before the render buffers are freed. `replacePlayer()` drops the previous player on every `start()`, every rejoin, and every media-services reset, and it does not call `stop()` first. That is the discard path the 2026-09-21 entry already decided was safe for the timer bug. It was not safe for this one: the IO thread keeps pulling until the hardware stops.
- [#140](https://github.com/dimitris-c/AudioStreaming/pull/140) guards `AudioEntry.audioDataLengthBytes()`. 1.4.5 already returns 0 when `source.length` is 0, which is what `SingleRequestStreamSource` reports, so the single-request path does not hit it. A stream that reports a positive length shorter than the parsed header offset still traps on the unsigned subtraction. That is `play(url:)` — the MP4 fallback and anything `canStream` declines.
- [#143](https://github.com/dimitris-c/AudioStreaming/pull/143) sends a failed reconnect probe into the retry path. `RemoteAudioSource.performOpen` still starts with `Range: bytes=0-1` and cancels it; the comment added there says every reconnect starts with that request. The single-request source stays. The retry matters for the fallback.
- [#142](https://github.com/dimitris-c/AudioStreaming/pull/142) resets the converter before raising a codec error, so the next stream is not handed a converter left mid-failure.
- [#164](https://github.com/dimitris-c/AudioStreaming/pull/164) stops `stop()`'s deferred teardown from clearing a `play` that arrived in between. We still replace the player on `start()`, so this is not load-bearing here. It is the right behavior for any path that reuses one.

The MP4 commits ([#151](https://github.com/dimitris-c/AudioStreaming/pull/151), [#154](https://github.com/dimitris-c/AudioStreaming/pull/154), [#160](https://github.com/dimitris-c/AudioStreaming/pull/160), [#161](https://github.com/dimitris-c/AudioStreaming/pull/161), [#163](https://github.com/dimitris-c/AudioStreaming/pull/163), [#147](https://github.com/dimitris-c/AudioStreaming/pull/147)) are on the fallback path: find `moov` without buffering the whole `mdat`, accept `m4b`, stop misaligned loads, ignore trailing bytes after `mdat`. [#152](https://github.com/dimitris-c/AudioStreaming/pull/152) and [#141](https://github.com/dimitris-c/AudioStreaming/pull/141) are seek fixes. Live radio does not seek.

**Gapless ([#162](https://github.com/dimitris-c/AudioStreaming/pull/162)) is accepted, not enabled.** Trimming from a packet table (MP4 edit list, LAME tag, ALAC) is unconditional. `assumeEncoderDelay` defaults to `false`, and `AudioPlayer()` is still constructed with that default, so a stream with no packet table — a live ICY stream — is not trimmed and holds nothing back. `playedToEndOfContent` already tolerates `max(3, duration * 0.02)`, which covers the few milliseconds a real table removes. A live stream that falsely advertises a short packet table would look finished and reconnect. That is the residual. There is no public switch to turn table trimming off.

**The codec binaries moved, and the slices were checked, not assumed.** [#165](https://github.com/dimitris-c/AudioStreaming/pull/165) deletes the `sbooth/ogg-binary-xcframework` and `sbooth/vorbis-binary-xcframework` `exact: "0.1.2"` packages and vendors binary targets from [dimitris-c/AudioXCFrameworks 1.0.0](https://github.com/dimitris-c/AudioXCFrameworks/releases/tag/1.0.0): libogg 1.3.6 and libvorbis 1.3.7, still dynamic frameworks. The zips match the checksums in that `Package.swift` (`73417f0f…` and `4efebfe7…`). Both carry `ios-arm64`, the iOS simulator, Mac Catalyst, macOS, `tvos-arm64` and the tvOS simulator. Neither carries watchOS, and AudioStreaming's manifest is still `.iOS(.v15)`, `.macOS(.v13)`, `.tvOS(.v16)`. The watch app stays on `WatchRadioPlaybackEngine`. The Xiph BSD texts in the Licenses screen are unchanged (ogg's notice, vorbis `Copyright (c) 2002-2020`). What changed is who built them and where CI downloads them: `github.com/dimitris-c/AudioXCFrameworks/releases/download/1.0.0/`. The 2026-08-05 availability note now applies to that release, not sbooth's. libogg 1.3.6 is the bump the 2026-11-01 entry left behind because 1.4.5 pinned ogg 0.1.2.

**What did not come out.** The probe is still there, so `SingleRequestStreamSource` stays. The ICY parsers and the MIME table are still `internal`; `git diff 1.4.5 c5ce6c5` does not touch them except `audio/m4b`, `audio/x-m4b` and the `m4b` extension in `AudioFileType.swift`. The vendored table gained those three, mapped to `kAudioFileM4AType` like upstream, so an `m4b` response hands back to `play(url:)` instead of being parsed as an unknown stream. The volume-ramp arm, the stop-classification grace, and `replacePlayer()` stay; none of the commits removes the reason for them. `streamOutputFormat()` is still 44.1 kHz stereo float, matching `AudioPlayer.outputAudioFormat`, which is still private and still that value.

**Public API.** `AudioPlayerConfiguration` gained `assumeEncoderDelay` with a default of `false`. Every existing call compiles. Nothing else we call changed signature. No Swift 6 or tools-version change: the manifest is still `swift-tools-version:5.10`.

**Lockfiles were hand-edited.** No Swift toolchain here. The three resolved files that pin AudioStreaming (`Packages/PlaybackEngineAudioStreaming`, the workspace, the nested project workspace) now record revision `c5ce6c5a113bc12e6e176e12a89f3bcb876b4a2e` and no `version`, and drop the two sbooth pins. `originHash` is a hash of identities and locations, not versions, so it is stale and the first resolve on a toolchain will rewrite it. That is a re-resolution, not a failure; commit the churn when it appears. Same note as 2026-09-21.

## 2026-11-29 (`--disable-xctest` comes out; MetricKit stays on `MXMetricManager` for now)

**The flag.** `swift test --disable-xctest` skipped the empty legacy XCTest pass because Xcode 27
beta 3's xctest agent segfaulted in it on the macOS 26 runner. The condition the notes gave for
dropping it, a stable Xcode 27 on the image, holds for the `xcode-27` image: the 2026-11-28 `main`
run selected Xcode 27.2 (27B52), a GA build. With that same build, all twelve host-tested
packages pass with the pass enabled (582 tests, no crash). That was on a macOS 27 host, though,
and the crash was on macOS 26, so this PR's own `host-tests` run on the runner is the check that
counts. If it crashes, put the flag back.

What did **not** change: the jobs stay on the billed `xcode-27` label. The free `macos-26` image
(20261123) still stops at Xcode 26.6, and `runner-image-watch.yml` already opens an issue the
week that changes.

**MetricKit: flagged, not migrated.** The iOS 27 SDK marks `MXMetricManager`, its subscriber
protocol and the payload classes `API_TO_BE_DEPRECATED` ("Use MetricManager instead"). That is
a soft deprecation: no compiler warning and no removal date. We are not moving yet, for four
reasons:

- **The old path stays either way.** `MetricManager` (`metricReports` and `diagnosticReports`
  as `AsyncSequence`s of `Codable` `MetricReport`/`DiagnosticReport`) is iOS 27 only, and the
  floor is iOS 26. Adopting it adds a second ingestion path; it removes nothing.
- **The stored format would change.** `diagnostic_payloads` holds `MXMetricPayload` JSON, and
  `DiagnosticsMetricSummaryExtractor` parses those keys (`applicationLaunchMetrics`,
  `histogrammedTimeToFirstDraw`). The new reports encode a different schema, so the store needs
  a format marker and the extractor needs a second parser.
- **It cannot be verified here.** MetricKit does not deliver in the simulator, and on a
  device it delivers about once a day.
- **Part of the extractor matches nothing.** The `networkTransactionMetrics` branch has no
  counterpart in either API in the 27.2 SDK, old or new. Remove it or explain it when this is
  revisited.

Revisit when the iOS floor reaches 27, or when the old API gets a hard deprecation, whichever
comes first.

## 2026-11-28 (tests that depend on task order run on one serial queue)

After the clock change, the tests that still leaned on scheduling luck were
about task order, not time: 50 bare `Task.yield()`s (`drainMainQueue`) before
asserting that a cancelled start never happened, album-art lookups that
"outlasted" a track change by yielding 200 or 400 times, a meter detach
polled for 50 yields, and directory fakes that held a request open for a real
150 or 200 ms while the test slept 20 or 30 ms to land a second one beside it.
Several of those were negative checks, so a slow hop made them pass without
testing anything.

Those tests now run inside swift-concurrency-extras' `withMainSerialExecutor`,
which sends every global-executor job to the main queue for its duration.
With one FIFO queue, `Task.megaYield()` runs everything already queued and
what that queues in turn, in the same order every time. The magic yield
counts became gates the test opens (`Gate` in Playback, a held genre lookup
in BrowseFeatureCore) or a `TestClock` sleep (the RadioDirectory fake).

The hook is process-wide, and `withMainSerialExecutor` restores the previous
value when it returns, so two overlapping calls can undo each other. Swift
Testing runs suites in parallel, and `.serialized` only orders tests within
the suite it is on. So each test target has exactly one `.serialized` suite
that uses it: `MainSerialExecutorTests` in Playback (the timer suites and the
controller suites are nested under it; it replaces `PlaybackTimingTests`),
`CachingRadioDirectoryInFlightTests` in RadioDirectory, and
`BrowseViewModelTests` in BrowseFeatureCore. Other suites keep running in
parallel. While the hook is on, their jobs also run on the main queue, which
is slower but not different, because none of them block the main thread
waiting for another task. The library's documentation gives no Swift Testing
guidance beyond its warnings about that global; this is the narrowest setup
that keeps two scopes from overlapping.

swift-concurrency-extras 1.4.3 is `exact`, MIT, and a test-only dependency of
RadioDirectory, Playback, and BrowseFeatureCore. It is not linked into the app.

Left alone: SearchFeatureCore's debounce tests (the time is the behavior under
test, and the view model has no clock seam yet), Persistence's
`DiagnosticsService` and remote-change tests (they wait on an `Observations`
hop and a `NotificationCenter` post on the main dispatch queue, which the hook
does not reorder), PlaybackEngineAudioStreaming's `eventually` (stream
callbacks from Foundation's own threads), DesignSystem's coalescing test
(iOS-only, so it cannot be run on the host to check a change), and
`waitForStart`'s bounded poll, which only waits for a condition with a
30-second failure deadline.

## 2026-11-28 (Nuke replaces the hand-rolled artwork caches)

Station logos and Now Playing art went through two caches in DesignSystem: a
6-entry FIFO of decoded heroes (`OrderedDictionary` from swift-collections) and
a 16 MB `NSCache` of list thumbnails, both filled by `URLSession` plus
`ImageIODownsample`. That was enough to coalesce a hero that several views ask
for at once, and not enough to keep a logo across launches or to share one
download between a list row and the hero.

Nuke 13.2.3 (`exact`, MIT) now owns that path. One `ImagePipeline` does the
fetch, the in-flight coalescing, the memory cache, the disk cache, and the
ImageIO thumbnail decode off the main thread. Palette extraction, placeholders,
and the album-art fallback stay where they were: Nuke does not know the
station-versus-track policy, and `LazyImage` would have replaced it. NukeUI is
not linked.

**Nuke lives in an app-side package, not in DesignSystem.** DesignSystem is MIT
and reusable, and the rule (CLAUDE.md) is that a reusable package does not take
a heavyweight or app-specific dependency — the pipeline also carries this app's
disk-cache directory name and its speculative-lane header. So the pipeline is
`Packages/ArtworkPipelineNuke` (GPL-3.0 like the app target, no `LICENSE`
file), and DesignSystem exposes a seam instead: `ArtworkImageSource.register(_:)`
takes a `@Sendable (ArtworkImageRequest) async -> CGImage?`. The app target
registers `NukeArtworkPipeline.image(...)` in `installProcessWideServices()`,
next to `registerProductionPlaybackEngine()`, the same shape as
PlaybackEngineAudioStreaming. With nothing registered (previews, package tests,
an adopter), DesignSystem fetches through the request's transport and
downsamples with `ImageIODownsample`, uncached. A closure rather than the
package depending on DesignSystem, because DesignSystem is iOS-only: this way
`ArtworkPipelineNuke` builds on the mac host and its suite runs in `host-tests`.
CI also asserts DesignSystem's manifest and lockfile name no Nuke.

The production loader is still `URLSessionHTTPTransport.artwork` for something
on screen and `.speculative` for prefetch, so the background service type and
the Low Data Mode / cellular refusal are unchanged. `imageData(for:)` still
rejects an HTML body before the pipeline sees it, which is the 2026-11-10
rule. Failures are not cached. A second request for another pixel size reuses
the encoded original (`dataCachePolicy = .storeOriginalData`) instead of
downloading again.

Review fixes, each with a test in `ArtworkPipelineNukeTests`:

- **A visible load never joins a speculative download.** Nuke coalesces
  downloads on URL, cache policy, and `allowsCellularAccess` — not headers — so
  the lane header alone let an on-screen row join a queued prefetch and inherit
  the speculative session's refusal on cellular, keeping its placeholder. The
  speculative request now carries a different cache policy, used only as part
  of Nuke's key; both lanes go out with the same one. Caches are still shared.
- **Bytes that are not an image are not handed to Nuke.** Nuke writes the
  original to disk before decoding it. ImageIO must recognize a container with
  at least one image first. (Nuke 13.2.3 does re-download when a disk copy
  fails to decode, so this was wasted disk and a failed decode per request, not
  a stuck placeholder.)
- **Only class transports get a cached pipeline.** `value as? AnyObject`
  succeeds for a struct by boxing it, and a freed box's address can be reused,
  which would route one struct transport through another's pipeline. Structs
  now get a one-off pipeline. Pipelines for other class transports have no
  disk cache and are dropped once their transport is (held weakly); before,
  each one made a UUID-named directory in Caches and lived for the process.
- **A row scrolled away does not cancel its download.** `ArtworkImageSource`
  runs each load in an unstructured task, as `InFlightThumbnails` and
  `ArtworkStore` did, so a fetch that has started completes into the cache and
  the next appearance is a hit. The cost is a download nobody may look at;
  prefetch already pays that deliberately, and the alternative re-downloads a
  logo every time a fast scroll passes it.

`.reloadIgnoringLocalCacheData` skips reading `URLCache`, not writing it.
Artwork responses still land in `URLCache.shared`, which is kept on purpose:
the lock screen's `nowPlayingArtwork` session reads the same URL with
`.returnCacheDataElseLoad` and is served those bytes.

Cache ceilings, because Nuke's defaults are a large fraction of device RAM and
a 150 MB disk:

- **App:** 24 MB decoded, 80 images, a single entry may be 40% of that so an
  840 px hero (~2.8 MB) is eligible, 32 MB of encoded originals on disk.
- **App extension:** 4 MB decoded, 12 images, 8 MB on disk. A widget is
  jetsam-killed around 30 MB. The Quick Play widget does not call this pipeline
  (it reads a file the app wrote), and DesignSystem is iOS-only, so the watch
  and tvOS apps do not either. The extension budget is what the pipeline uses
  if it is ever created inside an `.appex`.

Two behavior changes are deliberate and worth a look:

- **Disk hits do not revalidate.** The previous request policy was
  `.reloadRevalidatingCacheData`. Nuke's data cache serves the stored bytes
  until the size limit evicts them. Album-art URLs are effectively immutable;
  a station logo that changes at the same URL can stay stale until then.
- **Decoded images are dropped when the app backgrounds.** Nuke's memory cache
  does that on its own, and also on a memory warning, which replaces the
  dispatch source the FIFO used. The disk copy is what makes the next
  foreground paint cheap.

swift-collections leaves with the FIFO. Nothing else imported
`OrderedCollections`, so its notice leaves the Licenses screen too. Nuke 14.0.0
(2026-11-22) is newer and wants the same Xcode 27 this tree already builds
with; this stays on the latest 13.x, which is 13.2.3.

**Binary size: +105 KB on the phone binary.** Release, generic iOS,
`XCODE_XCCONFIG_FILE=HolmdelApp/Config/Shipping.xcconfig`, Xcode 27 beta,
symbols stripped with `strip` as an archive would: 4,027,360 bytes at
`1d79b24` (main before this change, with swift-collections) and 4,135,320
after (Nuke in, swift-collections and the hand-rolled caches out), +107,960
bytes or 2.7%. `__TEXT` grew 112 KB (2,506,752 → 2,621,440). That is net of
the code removed; it buys a disk cache and download sharing the old path did
not have.

## 2026-11-28 (a clock for the minute cache and the playback timers)

The one-minute discovery cache and the playback timers (`OneShotTimer`:
reconnect backoff, the stall ceiling while a station is still connecting, the
paused-release and resume watchdog, the hintless-interruption window) and the
sleep timer all slept on the real clock. Tests either injected a `Date` closure
(the cache) or waited out a shortened delay (playback). The waits were real,
and a backoff of "not yet, then now" could not be asserted without sleeping.

The seam is an initializer parameter, not a Factory registration.
`PlaybackController` and `SleepTimer` take `any Clock<Duration>`, and
`CachingRadioDirectory` is generic over its clock; every default is
`ContinuousClock`, which is what production already used, and the composition
roots pass nothing. A first draft also registered `Container.clock`, but the
cache's concrete clock type meant the registration was read and then dropped,
and nothing else resolved it. A registration that cannot take effect is worse
than none, so it went. Tests that need to move time pass a `TestClock` into the
initializer, which also keeps one suite's clock out of the next. The cache
stores the clock's `Instant` for the in-memory minute; the on-disk snapshot
still stamps `Date`, because that file has to mean something after the
process is gone.

swift-clocks 1.1.1 is `exact` and MIT, and it is a **test** dependency of
RadioDirectory and Playback only. `TestClock` needs it. Production code uses
`ContinuousClock` from the standard library, so the library is not in the app
binary and it is not on the in-app Licenses screen. swift-concurrency-extras
1.4.3 and swift-issue-reporting 2.1.2 come in with it, also test-only. Linking
swift-clocks into the app so its notice could appear in Settings would spend
binary size on a type the listener never runs; the 2026-11-07 size pass is why
that was not done. Say if the notice should ship anyway.

`OneShotTimer` and `SleepTimer` take their deadline when the timer is
scheduled and sleep until it inside the task (`sleeper(on:for:)`). Taking it
inside the task, as `sleep(for:)` does, added the task's start-up delay to the
timeout, and a test that advanced a `TestClock` before the task ran moved time
before the deadline existed. Timer tests wait until the sleep is registered
on the clock before they move it or assert that nothing has fired yet.
Nothing about the delays themselves changed: reconnect is still base, then
double, then double again, and a stall still gives the stream 30 seconds
before it is torn down.

## 2026-11-27 (a station id is `Station.ID`, a hand-rolled type, not `Tagged`)

`Station.id` was a `String`, and so was every parameter that carried one:
`reportPlay(stationID:)`, `station(id:)`, `LibraryStore.removeFavorite(stationID:)`,
`favoriteIDs` and about thirty more. Nothing stopped a station name, a stream URL or
an App Intents identifier being passed in its place. It is now `Station.ID`, a struct
of about 20 lines in `RadioDirectoryModels.swift`, and the Swift APIs that pass a
station id around take it.

`pointfreeco/swift-tagged` would give the same type with less code. It was not used:

- `RadioDirectory` is MIT and meant to be adopted outside the app. `Tagged` would sit in
  its public API, so every adopter would take the dependency and see `Tagged<Station,
  String>` in signatures.
- The repo prefers a few lines of its own over a small dependency (2026-11-07, where
  swift-algorithms and swift-async-algorithms were replaced by 10 to 15 lines each).
- It would not remove any conversion. What is stored or synced stays `String` either
  way: a deployed CloudKit field cannot change type (docs/RELEASING.md, "iCloud sync").

Worth revisiting only if several id types of this kind appear.

The encoding has not changed. `Station.ID` encodes as a bare string, so Radio-Browser
and SHOUTcast decoding, the discovery snapshot on disk, Handoff, the watch sync payload
and anything else that encodes a `Station` produce the same bytes as before. A test
compares an encoded `Station` with a literal JSON string.

`String` stays, with an explicit `rawValue` / `init(rawValue:)` at the boundary, in:

- SwiftData models (`FavoriteStation`, `RecentStation`, `RecentlyHeardTrack` and the
  frozen `ShoutKitSchemaV1` copies). No model property or schema version changed. Each
  live model gains a computed `typedStationID`. `#Predicate` compares the stored
  `String`, so callers convert first.
- App Intents identifiers (`StationEntity`, `LiveRadioStationEntity`) and the
  `IntentStationCache` defaults entry, which Shortcuts and older installs have
  persisted.
- `NowPlayingActivityCore` (`NowPlayingWidgetSnapshot`, `QuickPlayStationSnapshot`).
  The widget extension links that target with no dependencies, and adding
  `RadioDirectory` to it was not worth a type on two App Group payloads.
- `LibraryFeatureCore`, for the same reason: it has no dependencies.
- System APIs that take a string or `Any`: Handoff `userInfo` and
  `targetContentIdentifier`, URL query items, MediaSession content ids, log messages.
  Handoff is the one place a wrong type would still compile, since `userInfo` is
  `[String: Any]`; its existing round-trip test fails if the id is not a `String`.

The type does not prevent duplicate rows for one station, as in #282. Those were two
rows with the same id, which a distinct type allows just as a `String` did.

`ExpressibleByStringLiteral` is there for tests and previews, where ids are literals.
It takes only literals, so a string read at runtime still needs `init(rawValue:)`.
Interpolated test ids are converted explicitly. The struct is named `ID` because
`Identifiable` calls it that, which needs a `swiftlint:disable:this type_name`.

## 2026-11-27 (a background wake fails only when it is cancelled)

`BackgroundRefreshController.runRefresh()` returned success only when the
`topStations` warm-up succeeded. The favorite stream-URL refresh, the Quick Play
publish and the genres warm-up could all have worked, but a directory error on that
one fetch completed the `BGAppRefreshTask` with `success: false`. iOS uses that flag
when deciding how often to offer background time, so a run of directory outages could
push the widget and favorite-URL refreshes further apart.

Every step of the wake is best effort and already logs its own failure. The wake now
reports success when it was not cancelled, and failure when it was: either before any
work ran, or by the expiration handler, which still completes the task with `false`.
A directory that is down for every request still counts as a successful wake. Treating
that as failure would only make iOS wake the app less often, which does not help it
reach the directory sooner.

The work moved to `refresh(store:directory:discoveryCache:)` so a test can drive it
with a failing directory. Whether iOS actually wakes the app more often as a result
needs a device and is not checked.

## 2026-11-27 (Siri and Shortcuts suggest favorites in the listener's order)

`StationEntityQuery.knownStations()` fetched favorites by `createdAt` descending, an
order from before favorites could be reordered. The Favorites tab, the Quick Play
widget and `LibraryStore.orderedFavorites()` all use `sortIndex` ascending, so after a
reorder the station Siri, Shortcuts and the Spotlight index offered first was not the
one at the top of the listener's list. It now sorts by `sortIndex` too. Playback by id
was never affected; only the order of suggestions was.

The body moved to `static knownStations(in:cached:)` so a test can pass an in-memory
context and an empty Shortcuts cache. The instance method still bootstraps the app's
dependencies, as before.

## 2026-11-27 (Listen Now and `logRecent` tolerate two recents for one station)

Schema version 2 dropped the unique constraint on `stationID` (2026-11-22), and
`mergeDuplicateStations()` runs at store creation and after a remote change. Between
an import landing and that merge, two `RecentStation` rows can share an id while
Listen Now is on screen. `displayedRecentStations` built its lookup with
`Dictionary(uniqueKeysWithValues:)`, which traps on that, and `logRecent` updated
`matches.first` and left the other row.

`RecentStation.latestByStationID(_:)` now builds the lookup and keeps the latest
`playedAt` per station, the same survivor the merge picks, so the view shows what it
will show after the merge. `logRecent` collapses its matches the same way before it
updates the row: the latest play survives and the others' play counts are added to
it. The merge still runs as before; this only removes the window in which a
duplicate could crash the screen or survive a new play.

The lookup lives in `Persistence`, not the view, because `BrowseFeature` depends on
`DesignSystem` and cannot be tested on the mac host. Only the one-line call site in
`ListenNowView` is untested.

## 2026-11-27 (the in-memory discovery cache follows the region)

The on-disk snapshot is checked against `snapshotIdentity` on every read, and
a fetch does not carry the other region's half into the new file. The
60-second memory cache was not. `genres()` and `topStations(limit:)` compared
only the TTL, so a region change — or any other identity change — inside that
minute still returned the previous region's list. Pull-to-refresh hid it,
because that path drops the memory cache. An automatic refresh did not.

Each memory entry now records the identity it was fetched under. A read
misses when the identity differs, and an in-flight fetch is shared only with
callers for that same identity. A fetch that finishes after the identity has
moved on is not stored: writing it would label the old region's stations with
the new one, in memory and, through `persist`, on disk. Switching back within
the minute still hits the entry for that region.

## 2026-11-27 (a removed Quick Play favorite is not replaced)

`QuickPlayProvider.resolved` treated a configured id that was no longer in
the App Group snapshot the same as an unset configuration: both returned
`favorites.first`. That is right for a widget the listener has never edited.
It is wrong once they have chosen a station. Removing that favorite — or
the snapshot briefly not containing it — made the tile open a different
station, with that station's name on it, and no sign the choice had changed.

The choice now lives on `QuickPlayFavoritesStore.station(matching:in:)`,
which the widget calls. A missing configured id returns nil. The tile shows
that the station is no longer a favorite and has no `widgetURL`, so a tap
opens the app and does not auto-play someone else. An unset configuration
still uses the first favorite.

## 2026-11-27 (unplugging headphones during Connecting pauses the stream)

`handleRouteLost()` paused for `.playing` and `.buffering` only. That matched
the engine's "only when the player is active" check, and it missed the gap
`handleInterruptionBegan` already closes: `state` stays `.loading` until the
first stream status, while `output.start` has already run. AudioStreaming
emits `.routeLost` as soon as its player is buffering. When that callback won
the race with `.buffering`, the controller ignored it, the buffering status
then moved the state forward with `playbackRequested` still set, and the
station came out of the speaker.

The loading case now does what a pause or an interruption during loading
does: cancel the resolve, tear down a started player, and show paused. It
also arms `resumeAfterRouteChange`, so a route coming back restarts the
stream. A later explicit pause or stop still clears that arm. A late status
from the torn-down player is dropped with the generation, the same boundary
as every other teardown.

## 2026-11-27 (a fresh station snapshot still fetches genres that were never saved)

Genres are non-fatal on the landing surfaces. A launch can persist
`topStations` and leave `genres` nil. Freshness is the oldest half that is
present, so that snapshot is fresh, and `BrowseViewModel.refresh` returned
before any directory call. The genre strip then stayed empty until the
six-hour window ended or the listener pulled to refresh. Refetching
everything to fill the strip would also refetch popular stations, which is
the reshuffle the window exists to prevent.

When the painted snapshot is fresh and its genre half is nil, the automatic
refresh now calls `genres()` only and keeps the saved station list and its
saved origin. A failure leaves the stations up and records `genresError`;
the next launch tries the strip again, because a failed genres fetch is not
cached. A snapshot that already has a genre half, including an empty one, is
unchanged: the window still skips the directory entirely.

## 2026-11-25 (the rejoin fade does not run when a buffer underrun recovers)

`fadeInVolume()` ran on every AudioStreaming transition into `.playing`.
That is the right moment for a rejoin: `silenceForUpcomingPlayback()` has
just set the mixer to zero in `start`, `resume`, and `replayCurrentStream`,
and the fade brings it back over 350 ms so the live edge does not arrive as
a click. The 2026-08-20 entry describes that and nothing else.

AudioStreaming also enters `.playing` when a buffer underrun ends. The
player is already at full volume. The fade still waited one step, then set
the mixer to 1/14 and swelled back to full. The listener heard the stream
return, then a dip. Nothing in that path calls `silenceForUpcomingPlayback()`.

The fade is now armed only by that silence. A `.playing` that was not armed
leaves the current volume alone, and it does not cancel a fade that is
already running. Cancelling one there would freeze the mixer wherever the
ramp had reached.

## 2026-11-25 (a repeated ICY title retries the lookup, and publishes only when the answer changes)

Album art for the current track is resolved once, then again on a duplicate
ICY push when that resolution produced neither an image nor an Apple Music
link. The duplicate is the only retry for a transient failure: `AlbumArtLookup`
caches hits and definitive misses, and deliberately does not cache a timeout
or a transport error. That retry stays.

What does not stay is publishing the same answer again. `resolveTrackResources`
called `onTrackHeard` and `nowPlayingCenter.update` after every attempt,
including a miss that matched the URLs already published. `onTrackHeard` is
the app's listening-history write, and it runs on the main actor. Stations
repeat `StreamTitle` for the whole song, often about once a metadata
interval, including while the app is backgrounded for audio. A song the
catalog does not know was therefore a SwiftData fetch and save on the main
thread at that interval.

The first answer still publishes when both URLs are nil. That `.resolved`
push is what releases the artwork hold taken at the track boundary. A later
attempt publishes only when an URL actually changes, which is how a retry
that finally succeeds still reaches the lock screen and the history row.

## 2026-11-25 (in-body ICY headers are assembled, with a hard size cap)

`ICYInBodyHeaders` was ported from AudioStreaming's `IcycastHeadersProcessor`
on 2026-11-14, including the part that does not reassemble a header block
split across reads. Each unfinished chunk was passed straight through as
audio, and the bytes were also kept. `URLSession` chooses the chunk sizes.
On an old Shoutcast server (the only responses this reader runs for: two
HTTP headers or fewer, real headers in the body) the first callback is often
shorter than the block, so the decoder was handed `ICY 200 OK...` as audio.
If that body started with `ICY ` or `HTTP` and never sent a blank line, the
kept buffer grew by every later byte for the rest of the session.

The reader now holds bytes only while they might still be a header. A single
audio byte that cannot be `ICY ` or `HTTP` is returned immediately, so a
normal stream is not delayed. A real block is returned as fields plus the
audio after the blank line, including when the block spans callbacks. At
8 KB without a blank line the buffer is released and treated as audio. Bytes
still held when the connection ends are flushed, so a short body is not
dropped. The 8 KB cap is far above a real ICY status block (a few hundred
bytes) and is what stops a malformed stream from pinning the session.

## 2026-11-24 (Pages deploy lists the artifact from a later job)

The publish workflow built the docs and deployed in one job. `actions/deploy-pages`
v5.0.1 asks the artifact service for `github-pages` the moment
`upload-pages-artifact` returns. That list is briefly empty. The same pins
found the artifact on 2026-11-22 (run 45053740996, about 400 ms after
finalize). On 2026-11-23 (run 45110530463) and 2026-11-24 (run 45355719942)
the list came back with zero artifacts a few hundred milliseconds after
finalize, and the deploy step failed in under a second. The archive was
uploaded: run 45355719942's artifact 14901864786 is named `github-pages` and
is still listed by the REST API. Permissions, the `github-pages` environment,
and the Pages source were unchanged from the successful run. This is
[actions/deploy-pages#451](https://github.com/actions/deploy-pages/issues/451).
It was intermittent through October and, from 2026-11-22, started failing
most same-job publishes. No released `deploy-pages` accepts an artifact id or
retries the lookup (the retry is an open pull request, not a tag).

The 2026-08-13 two-job layout was reverted because `actions/upload-artifact`
rejects `:` in filenames and DocC writes those names. That handoff is not
what this split does. The build job still tars the site with
`upload-pages-artifact`. The deploy job only runs `deploy-pages`, which reads
that one archive. It runs on `ubuntu-latest`, so the lookup does not keep the
billed `xcode-27` runner. One retry, 20 seconds later, runs only when the
first attempt never created a deployment, which is the empty-list failure. A
two-second pause between jobs was already not enough on the morning of
2026-11-24. Re-running the failed same-job deploy is the wrong recovery: the
re-run uploads a second `github-pages` artifact and the next lookup fails
with "multiple artifacts".

## 2026-11-24 (`holmdel://welcome?genre=` presets the first-run genre)

A custom-scheme link can name one of the six welcome chips. `holmdel://welcome?genre=rock`
selects Rock. The same six tokens the chips use are the whole allow-list. Anything else —
unknown genre, empty, whitespace, a token longer than 32 characters — is ignored and is not
written down. Scheme, host, and the `genre` query name are matched case-insensitively, and the
value is trimmed and lowercased before it is compared, because a link is untrusted input.
`station` and `play` are still station links. `welcome` is handled first, in `onOpenURL`, and
`StationLink` continues to reject that host.

The value stored is the chip's raw token and nothing else. Other query items are not read.
There is no clipboard read, no identifier, and no request. UserDefaults already declares
`CA92.1`, so the privacy manifest stays as it is. A custom scheme does nothing when the app is
not installed. This is for someone who already has ShoutKit, and for the Open button on a
Custom Product Page, not a deferred install attribution.

Before first run, the link moves the chip on the welcome screen, including when it arrives
after that screen is already up, unless the listener has already tapped a chip. After first
run, it switches to Listen Now and selects that genre there. Selecting the genre already on
screen does not clear it: `toggleGenreFilter` would. The pending value waits in
`WelcomeGenreRouter` the same way a station link waits in `StationLaunchRouter`, so a cold
launch is not dropped.

The allow-list tests live in `HolmdelTests`, beside the seasonal-default tests, because the
type lives in the app target (see the first-run genre chips entry). `StationLinkTests` gains the `welcome`
URL as a link that must not parse as a station.

## 2026-11-24 (first-run genre chips, on the device)

The welcome screen stays one screen. Above Get Started is a row of six chips —
Christmas, Talk, Rock, News, Jazz, Country — in that order. On a narrow phone
the row scrolls sideways. It does not page, and it is not a second step. Each
chip is a button VoiceOver reads by its genre name, with the selected trait on
the one that is held. Tapping the held chip clears it. Get Started with nothing
held is the path the screen had before: Listen Now shows popular stations.

What starts held is a saved campaign genre when one is stored, otherwise
Christmas from 15 November through 31 December in the device calendar, otherwise
nothing. The window is that calendar, so the day turns over when the listener's
day does. The seasonal choice is computed when the screen is shown and is not
written down. January does not inherit December. A stored string that is not one
of the six chips is ignored, including one that is merely very long.

Christmas is absent from `Genre.paintTimeDefaults` because that list is the
year-round top of Radio-Browser's tag list, and a seasonal tag would reshuffle
the Search strip for the other eleven months. It is a real tag. A check of
`de1.api.radio-browser.info` on 2026-11-24 reported 126 stations tagged
`christmas` (170 tagged `christmas music`). The chip uses `christmas`,
capitalised to `Christmas` the same way `RadioBrowserDirectoryClient` capitalises
tag names, and the client lowercases the tag again on the request. The genre
fetch asks for 30 stations, so 126 is enough to fill it.

`BrowseViewModel.toggleGenreFilter` already fetched that list into `genrePhase`,
and Listen Now never read it. Search has its own genre query. A chip would have
loaded stations the home screen did not show. While a genre is selected, Listen
Now draws that list in place of the popular grid, with All Stations to clear it.
Recently Played stays; those are the listener's own stations. The request is the
same `stations(inGenre:)` call Search already makes: a directory query whose
genre name is already in the README's list of network traffic. It is not a new
host, not an identifier, and the per-genre list is still not persisted.

The only new stored value is the campaign genre, one UserDefaults string under
`firstRunGenrePreset`, and only when something has saved one. This screen reads
it. UserDefaults is already declared as `CA92.1`. `PrivacyInfo.xcprivacy` is
unchanged. The type lives in the app target. A seasonal welcome preset is
ShoutKit's onboarding; `RadioDirectory` is the MIT package other clients import.
The date boundaries are unit-tested in `HolmdelTests`.

## 2026-11-23 (a Black Friday banner that removes itself)

The marketing site gets a Black Friday / Cyber Monday 2026 notice: a dismissible
banner and a short section for people who would rather not buy another app that
week. The copy stays inside claims the site, the README and the privacy manifest
already make. The TestFlight beta is free, there are no ads and no account, and
the manifest declares no tracking. It does not name an App Store price, because
that price is undecided (`SHOUTKIT_LINKS.appstore` is still empty), and it does
not say the phone is silent on the network. Directory lookups, play reports and
album-art requests stay described in the privacy section, where the caveats are.

The window is 2026-11-27 00:00 through 2026-12-01 23:59 America/Los_Angeles,
inclusive of that last minute. Black Friday 2026 is the 27th; the extra day
through the 1st is the window that was asked for, not a claim that Cyber Monday
falls on December 1. It lives in one object, `PROMO`, inside the inline script
`#shoutkit-bf2026` in `site/index.html`. The page is not generated. `pages.yml`
publishes `site/` as it is committed, so there is no build that could strip the
markup after December, and a build-time check would never run. The markup ships
`hidden`, and the CSS keeps `display` from overriding that attribute. The script
shows it only inside the window, or when the URL has `?promo=bf2026`, so it can
be reviewed on any day. With JavaScript off it stays hidden. Outside the window
the script returns without touching layout, so the page paints as it did before
this change. The holiday bar and the "For the holidays" section are not part of
this notice. They already run through 2027-01-07 and are left alone.

Dismissal is stored in `localStorage` under a key named in that same object. No
cookie, no extra request, no analytics. The preview query does not write the
key, so trying the banner before the window does not suppress the real one.
Dismissing moves focus to the site name. Escape dismisses only while focus is
inside the notice. The social image stays the evergreen `og-image.png`. Crawlers
do not run the date check, and the 2026-11-12 entry already left that image
season-less so a later edit does not have to regenerate it.

## 2026-11-22 (iCloud sync is on, for every app that has a library)

The schema has been CloudKit-compatible since the entry below. This one turns sync on.

**Decided with the maintainer:** everything in the library syncs (favorites, recents,
recently heard tracks), and sync is on by default with a switch to turn it off.

- **Private database, one container:** `iCloud.com.cascadiacollections.holmdel`. The
  identifier lives in the app target (`AppDependencies.cloudKitContainerIdentifier`) and the
  entitlements file. `Persistence` only takes it as a parameter, so the package stays
  adoptable.
- **Every local open now says `cloudKitDatabase: .none`.** The default is `.automatic`, which
  syncs any store as soon as the process has an iCloud entitlement. With the entitlement
  added, leaving the default would have turned sync on behind the Settings switch's back,
  and for the diagnostics store's neighbours in tests.
- **Sync failing to start is not the library failing to open, with one exception that
  crashes.** The open sequence is: with sync, then the two local opens from the
  versioned-schema entry; `isCloudSyncActive` records which one won. That covers failures
  that throw. A process with no `com.apple.developer.icloud-services` entitlement does not
  get an error: CloudKit raises an exception on its own queue and the app dies at launch.
  The first CI run of this change found it, because CI builds with `CODE_SIGNING_ALLOWED=NO`
  and an unsigned build carries no entitlements. Both the unit-test host and
  `FirstLaunchUITests` crashed on launch.
- **So an unsigned build never asks for sync.** iOS has no public API for reading a
  process's entitlements, but whether a build was signed is known at build time. Each app's
  `Info.plist` has `ShoutKitCodeSigningAllowed = $(CODE_SIGNING_ALLOWED)`, and
  `CloudSyncEntitlement.isPresent()` returns `false` only when that reads `NO`. Anything
  else, an unexpanded or missing value included, counts as signed: the wrong guess that way
  crashes an unsigned build, which CI launches on every pull request, while the wrong guess
  the other way would turn sync off in a shipped build with no symptom. **Consequence: CI
  never opens the store with sync.** A signed build whose entitlements file was stripped or
  edited by hand still crashes; `CONTRIBUTING.md` says what a fork without the capability
  has to do.
- **The switch takes effect at the next launch.** The setting is read once, when the
  container is built. Swapping a live `ModelContainer` under every `@Query` in the app is a
  larger change than the feature is worth.
- **Remote changes are reconciled, not only merged.** `LibraryStore.favoriteIDs` is a cache
  the import does not touch, so a favorite added on another device would not light its heart.
  `observeRemoteChanges()` reloads it and runs `mergeDuplicateStations()`.
- **Both devices must pick the same survivor**, or each deletes the other's row. The merge
  orders by `sortIndex` then `createdAt` (favorites) and by `playedAt` (recents), all synced
  values, so the choice is the same everywhere short of an exact timestamp tie.
- **Watch and Apple TV sync too, each with its own switch.** Neither has a Settings screen,
  so the toggle sits at the bottom of the watch's list and under the TV's shelves. The
  setting is per device and is not itself synced: turning sync off on the phone says nothing
  about the watch. Each app got an entitlements file and the `remote-notification`
  background mode.
- **Six places name the container** (an entitlements file and a constant per app), and a
  mismatch builds: the synced open fails and the library opens locally, silently.
  `.github/scripts/check-icloud-container.sh` fails CI when they disagree.
- **"Nothing leaves the device" is no longer true** and the README, the store-listing notes
  and the Settings footer say what does. The privacy manifest is unchanged: data in the
  listener's private database is not collected by the developer.

**Not verified, and not verifiable from CI:** that two devices actually sync. That needs a
signed build, an iCloud account and the container (`docs/RELEASING.md`, "iCloud sync"). Also
unchecked: whether the Mac Catalyst build accepts `aps-environment` from the shared
entitlements file or needs `com.apple.developer.aps-environment`, whether App Store upload
validation accepts `remote-notification` in the watch app's `UIBackgroundModes` (that plist
has been rejected at upload before for a wrong background-mode key), and what the simulator
does at launch with the entitlement and no account. CI covers the last one for the phone.

## 2026-11-22 (schema version 2: the library becomes CloudKit-compatible, sync not yet on)

The decision is to sync favorites, recents and recently heard tracks through the listener's
private iCloud database, on by default with a switch to turn it off. That needs SwiftData's
CloudKit mode, and CloudKit rejects two things the V1 models had: a unique attribute
(`stationID` on favorites and recents) and non-optional attributes without a default.

**This entry is the half that can be tested without an iCloud account.** Turning sync on
(entitlements, the CloudKit container, the Settings switch, the privacy wording) is a second
change, and it needs a signed build on real devices.

- **`ShoutKitSchemaV2` drops the constraint and adds defaults.** V1 is now frozen copies in
  `ShoutKitSchemaV1.swift`; the stage between them is lightweight, since no row is rewritten.
- **`LibraryStore` owns "one row per station" now.** It already looked before inserting, in
  `addFavorite`, `logRecent` and the favorites import, so nothing local relied on the
  constraint. What is new is `mergeDuplicateStations()`, for the case the constraint could
  never have handled: two devices add the same station before they sync. Favorites keep the
  row highest in the list; recents keep the latest play and add the play counts together.
  It runs when the store is created, and the sync change will call it after remote merges.
- **Recently heard tracks are not merged.** A row is an event, not an identity: the same song
  heard on two devices is two listens.
- **The fallback open from the entry below still applies**, and now covers the migration too.

**Not verified here:** written without a Swift toolchain. `ShoutKitSchemaTests` migrates a V1
store, written both with and without a versioned schema, through the plan and checks the
rows; until CI runs it, that migration is a belief. If SwiftData gives V1 and V2 the same
checksum, the plan is rejected outright and every container test fails, which is the signal
to make the stage custom.

## 2026-11-22 (the library store gets a versioned schema and a migration plan)

`ShoutKitModelContainer` opened the store with a bare `Schema([...])`. Every model change so
far was an added property with a default, which SwiftData migrates on its own, so nothing
recorded what shape any released build wrote. The first change that is not additive (dropping
`@Attribute(.unique)` for CloudKit, say) would have had no "from" version to migrate from, and
a store that fails to open falls back to in-memory: an empty library that forgets what is
added to it.

**Decision: pin today's shape as `ShoutKitSchemaV1` and open through
`ShoutKitMigrationPlan`.** One version, no stages. Nothing migrates today; the point is that
the next change has a named starting point.

- **V1 lists the live classes.** Frozen copies are only needed once a V2 exists, and
  `CONTRIBUTING.md` ("Changing a SwiftData model") says how to make them then.
- **A second open without the plan is the fallback.** A staged migration refuses a store whose
  shape matches no listed version. A tester whose store was last written before `playCount`
  or `sortIndex` existed has exactly that. Opening without the plan migrates it the way every
  earlier build did, and the next launch finds a V1 store. This replaces the old second
  attempt, which repeated the same open.
- **The tests carry the claims.** `ShoutKitSchemaTests` writes a store with the unversioned
  schema and reopens it under the plan, writes a pre-`sortIndex` store and opens it through
  the production sequence, and pins V1's entity and attribute names so that a model edit
  without a new version fails.
- **The diagnostics store stays unversioned.** Its rows expire in 30 days.

**Not verified here:** written without a Swift toolchain; CI is the first compile and run.
The pre-V1 test proves the favorites survive, not which of the two opens accepted the store.

## 2026-11-22 (GRDB is gone; diagnostics payloads move to a SwiftData store of their own)

The 2026-11-07 size entry ended "GRDB is load-bearing". It was load-bearing for one file.
`DiagnosticsPayloadStore.swift` was the only `import GRDB` in the repository, and it used it
for one table (`id`, `kind`, `payload`, `receivedAt`) with an insert, a 30-day trim and a
"latest N" read. That file backs the diagnostics instrument, which is double-gated, off by
default and has no UI (2026-08-13). GRDB measured 1,570 KB of the 4.73 MB phone binary at
`-Osize`, so about a third of the binary served a feature no listener can turn on.

**Decision: remove GRDB and keep the store on SwiftData**, the framework `Persistence`
already uses for everything else. `DiagnosticsPayloadPersisting` is unchanged, so
`DiagnosticsService` and its tests did not move.

- **A separate store file, not a fourth model in `ShoutKitModelContainer`.** The record
  lives in `Application Support/ShoutKit/diagnostics.store` with its own `ModelContainer`.
  A schema change to a developer instrument must never be able to stop the favorites store
  from opening, and that store falls back to in-memory when it fails to open.
- **A `ModelContext` per call, not a `@ModelActor`.** The protocol is synchronous and
  `Sendable`, and `DiagnosticsService` already serializes calls on its ingest actor. A fresh
  context per call needs no isolation of its own.
- **`batchIndex` replaces the autoincrement id as the tie-break.** Payloads written by one
  `persist` call share a `receivedAt`; SwiftData has no rowid to order them by.
- **Expired rows are fetched and deleted, not batch-deleted.** The table holds a few dozen
  rows, and this is the same shape `LibraryStore` uses for its trims.
- **Old rows are not migrated.** The default initializer deletes `diagnostics.sqlite` and
  its journal files. The rows were developer diagnostics with 30 days to live.
- **The system `SQLite3` module was the alternative**, at the same binary cost of zero. It
  would have kept the old file readable, for about 100 lines of hand-managed statements and
  a second persistence idiom in the package. Not worth it for data nobody needs to keep.

`DiagnosticsPayloadStore.init(path:)` became `init(url:)`. The app only calls `init()`.

**Not verified here:** this was written without a Swift toolchain, so CI is the first
compile and test run. The size saving is an expectation from the 2026-11-07 link map, not a
measurement. Re-run the Release archive and record the phone and watch numbers; the
`Shipping.xcconfig` and `docs/RELEASING.md` figures still describe the build with GRDB in it.

## 2026-11-20 (the public name is ShoutKit again; Holmdel stays as the code name)

The 2026-08-24 entry split the names: Holmdel for the app, ShoutKit for the packages. Since
then the public surfaces drifted apart. The marketing site has called the app ShoutKit since
2026-11-08 (#236) and told beta testers it was "being renamed ShoutKit", the Android app is
ShoutKit, the repo is `shoutkit`, the README and `TRADEMARK.md` still said Holmdel, and App
Store Connect says Squan. Three names for one app, before a single store listing exists.

**Decision: one public name, ShoutKit, on every platform.** It is the name people already
see on the site, on Android and in the repo URL, and it is the name the launch will use.

**What changed:** the display name of the iOS app, widgets, watch app, watch widgets and tvOS
app (`CFBundleDisplayName`); every user-visible "Holmdel" string (onboarding, Settings, App
Intent titles and descriptions, the widget empty state, the watch title and complication, the
CarPlay tab, the motion usage string); `README.md`, `TRADEMARK.md`, `CHANGELOG.md`,
`docs/ROADMAP.md`, `docs/RELEASING.md` and the site's beta note. Siri phrases use
`\(.applicationName)`, so they follow the display name without an edit. The About footer
keeps the Bell Labs story as the origin of the code name.

**What deliberately did not change:** the bundle ids, the app group, the `holmdel://` scheme,
the Handoff activity type, target, scheme and workspace names, log subsystems, and the
`Holmdel/0.1` User-Agent. None is visible to a listener. Changing the bundle id would mean a
new App Store Connect record and losing the TestFlight group, and the 2026-08-24 entry's
warning about hand-editing `project.pbxproj` applies to renaming targets a second time. The
DocC landing page is still titled Holmdel for the same reason: its name may be part of
published URLs, and nobody checked.

**Still by hand:** the App Store Connect record is named Squan and has to be renamed there.
Builds up to 0.5.1 (31) keep installing as Holmdel until a newer build is uploaded.

## 2026-11-20 (the first public release is 0.5.1; the 0.4.0 draft is not published)

The 2026-11-07 entry moved `v0.4.0` to `9c3363e` so the tag matched the `[0.4.0]` changelog
section, and left publishing the draft as the remaining step. It was never published. In the
meantime TestFlight has had 0.5.1 since 2026-10-25, and `[Unreleased]` holds the changes that
matter most to a first listener: one-request stream start (about 3.4 s to 1.8 s), the level
meter, the smaller binary, and now the name.

Publishing 0.4.0 first would make the first public release older than the beta, with a
different version number from the only build anyone has. So the first public release is
0.5.1, cut from `[Unreleased]` once this change is merged. The steps are in
`docs/RELEASING.md`. The `v0.4.0` tag stays as history; its draft release is deleted.

The reason behind both entries today: the code is ahead of the distribution. There are about
515 tests, green CI and three open issues, and no way for a stranger to install the app.
Until there is, there is nothing to choose the next feature by, so `docs/ROADMAP.md` now
schedules release work only.

## 2026-11-20 (`prewarmStations` is deleted; two directory bugs fixed)

**`prewarmStations`.** The 2026-11-14 measurement found no difference (3.52 s off, 3.49 s on)
and left the decision pending. It is deleted: the flag, the launch-warmup block in
`AppDependencies+Warmups.swift`, and `PlaybackController.tapToAudioPrewarmEnabledProvider`,
which only labelled a log line. `TapToAudioBaselineUITests` keeps one test,
`testTapToAudio`, with the same three-second head start so its numbers stay comparable.
`FeatureCatalog` is down to `diagnostics`.

Left in place on purpose: `StationConnectionPrewarmer`, because `WarmupRadioAudioQueueIntent`
calls it with no flag, and `LibraryStore.prewarmStreamURLs(limit:)`, which now has no
production caller. Removing it means reworking the `requireStreamURL` half of
`collectRankedStations` and five ranking tests, which is a separate change.

**#258, SHOUTcast 4xx retries.** `RadioDirectoryError.isRetryable` is true for every HTTP
status because it answers "should the UI offer Try Again", and that meaning is kept: changing
it would change `PlaybackError` handling and the retry button for 4xx. The automatic retry
loop in `ShoutcastDirectoryClient` now makes its own cut
(`isWorthRetrying`): a 4xx is retried only for 408 and 429. `RadioBrowserDirectoryClient`
still retries everything, because each attempt goes to a different mirror.

**#259, filtered defaults.** The `RadioDirectoryProviding` defaults for filtered search and
filtered genre queries fetched `limit` stations and filtered afterwards, so active filters
could return a short or empty list. They now ask for four times the limit, capped at 500,
when a filter is active, then filter and take `limit`. An unfiltered call asks for exactly
`limit`, as before. Radio-Browser filters server-side and never used these defaults.

## 2026-11-16 (Dependabot's `swift` ecosystem off again until dependabot-core#16950)

The two entries below describe re-enabling it and the first run's crash. The updater can't move
`exact:` requirements in `Package.swift`: dependabot/dependabot-core#14495 fixed that only for
`.xcodeproj` manifests. The `exact` pins stay, for the 2026-08-15 reason. So every weekly run
would fail as `unknown_error`, which is the silent failure the 2026-09-22 entry exists to avoid.
The block is commented out again with a pointer to #16950, and Factory, AudioStreaming and
Pulse stay hand-bumps until that issue is fixed.

There's no watch workflow this time. #16950 notifies its author when it changes. The
re-enable condition is "#16950 is closed by a fix that handles exact pins", not a toolchain
version that can be polled.

## 2026-11-16 (Factory 3.5.2 → 3.5.3 by hand; the first Swift Dependabot run could not do it)

The first run after re-enabling the `swift` ecosystem (above) parsed every manifest and found
Factory 3.5.3, then failed. It ran `swift package update factory` repeatedly, which cannot move
an `exact:` requirement. While saving that failed attempt, its workspace ran
`git add --all --force .` and picked up SwiftPM's `.build/checkouts` (ignored by `.gitignore`,
but `--force` overrides that), then died on a `.build/repositories/…/maintenance.lock` race.
The run reported `unknown_error`, which hides the real reason. That crash is upstream's to fix:
filed as dependabot/dependabot-core#16950.

So this bump is by hand, the same way as the 2026-10-06 refresh:
- **Factory 3.5.3** (2026-11-07, `5f4ea2bf`), `exact`, in all nine manifests. Its changes are
  `FoundationEssentials` on Linux and Android, and locking for those platforms. Darwin builds
  are unaffected.
- **Package-level lockfiles** were regenerated with SwiftPM 6.4.2 (`swift:6.4` container),
  not edited. That also dropped stale swift-algorithms and swift-numerics pins from
  PlayerFeature and SettingsFeature: both packages left the graph in `cce2976`.
- **The two Xcode lockfiles** (workspace and nested project) had only the Factory pin edited,
  because Linux SwiftPM can't regenerate them. Their `originHash` updates the next time Xcode
  resolves.

The `exact` pins stay for now: the 2026-08-15 entry's reason (Factory `Container` extensions
are public API in four packages) still holds.

## 2026-11-16 (Dependabot's `swift` ecosystem is back; the watch workflow is deleted)

Closes out the 2026-09-22 entry. dependabot-core moved `swift/Dockerfile` to
`ARG SWIFT_VERSION=6.4.1` on 2026-11-05 (dependabot/dependabot-core#16817). A 6.4 toolchain
parses the `swift-tools-version: 6.4` manifests, so the reason for disabling the ecosystem is
gone and the commented block in `.github/dependabot.yml` is restored.

**The watch did see it, then failed to say so.** `dependabot-swift-watch.yml` detected 6.4.1
on 2026-11-09 and 2026-11-16. Both times it failed while filing the issue: its job never checks
out the repo, so `gh issue create` ran with no repository context ("not a git repository").
The red run got noticed, not the issue. The entry said to delete the workflow once the
ecosystem was back, so it is deleted instead of fixed.

**One change from the verbatim block.** `/Packages/LiveActivity` is dropped from
`directories`: since the 2026-11-14 deletion of `liveActivity` it declares no remote
packages. Every manifest that does (Factory `exact: "3.5.2"` in nine, AudioStreaming
`exact: "1.4.5"`, Pulse `exact: "5.2.3"`) is listed.

**How to confirm.** Editing `dependabot.yml` makes Dependabot re-scan straight away, so the
first Swift run follows this merge. Check it with
`gh run list --workflow 'Dependabot Updates' --limit 5` rather than assuming the hosted
updater has deployed the new image.

## 2026-11-14 (live streams open with one request: a source of our own through AudioStreaming's public API)

**The cause, found by profiling.** AudioStreaming 1.4.5's `RemoteAudioSource.performOpen`
always starts from offset 0, as live radio does, with `initialRequest`. That is a probe with
`Range: bytes=0-1`, sent only to learn whether the file is MP4. The source then cancels it
and requests the stream again. A live server ignores the range and starts streaming, so
cancelling throws that connection away. The second request pays again for TCP, TLS and
KEXP's ~0.8 s first-byte delay. Temporary timestamps inside a local copy of the library,
removed after, showed the probe's headers at ~1.8 s and the real stream's audio ~1.6 s
later. Everything after the bytes arrive (parsing, decoding, the buffer threshold, the first
rendered frame) took ~20 ms. So it was never decoding, and never the buffer: the entry
below this one first said "buffering" and was corrected.

**The fix: no fork, no upstream wait.** `AudioPlayer.play(source:entryId:format:)` and
`AudioPlayer.sourceQueue` are public, and so is the `CoreAudioStreamSource` protocol.
`SingleRequestStreamSource` (`PlaybackEngineAudioStreaming`) opens one request, with the
same headers `RemoteAudioSource.buildUrlRequest` sends, and feeds the unchanged
decode/render/EQ/spatial/tap pipeline. It answers the probe's question from the real
response. `Content-Type` gives the parser's file-type hint, which AudioStreaming reads
lazily at the first `dataAvailable`, so it is known in time. An MP4-family response hands
the stream back.

**Fallback.** The engine (`beginStreaming`) uses the source for http(s) URLs whose
extension isn't MP4-family, and `play(url:)` for everything else. The source hands the
stream back once, through a closure rather than an error, because AudioStreaming
wraps source errors in a generic `.networkError`. It does this on an MP4-family
`Content-Type`, an HTTP status ≥ 300, or any failure before the first audio byte. The
engine then replays that URL with `play(url:)`, but only if the player, URL and stream
generation are all unchanged, so a stale fallback can't restart a stream the listener has
left. Failures after audio has started go to the player as before; the controller's
reconnect owns them.

**The ICY code is copied, not referenced.** AudioStreaming's `MetadataStreamProcessor`,
`MetadataParser`, `IcycastHeadersProcessor`, `IcycastHeaderParser` and its MIME table are
`internal`. They can't be imported:
- `@testable import` needs `-enable-testing`, which Debug has and Release and archive
  builds don't.
- Internal symbols aren't exported, and `-Osize` whole-module optimization may inline or
  strip them.

So about 260 lines are copied into `Vendored/`, adapted to value types, with the upstream
MIT notice kept in each header and in `REUSE.toml`. Ogg needs one extra detail: AudioStreaming's
`kAudioFileOggType` is its own `internal` constant (`'ogg '`), not an AudioToolbox one, and
its Vorbis decoder switches on that exact value, so `AudioStreamFileType.ogg` copies it.

**Measured** on the iPhone 18 Pro simulator with `TapToAudioBaselineUITests`, using the app's own trace:

| | Before | After |
|---|---|---|
| KEXP 160k, tap to first audio (median) | 3.42–3.52 s | **1.77 s** (1.66–1.88, 6 taps) |

Spot checks, each with no fallback and with track titles shown:
- KEXP 64k AAC: 1.77 s.
- Classic Vinyl HD (Icecast MP3, HTTP/1.1): 1.74 s.
- SWR3 (two 302 redirects, HTTP/3 and HTTP/2): 1.66 s and 1.75 s.

One SWR3 run stopped about 22 s in, with nothing in the logs. A second 40 s run didn't
reproduce it, and KEXP played 30 s without a stop, so it's recorded as unexplained. A
plain-HTTP station wasn't checked: deep links accept only https stream URLs.

**What we now own.** The request, the ICY metadata parsing and the old `ICY 200 OK` body
headers. In exchange, every live tap is about 1.6 s faster. If AudioStreaming ever makes
the probe skippable, this source can go and `play(url:)` comes back.

## 2026-11-14 (tap-to-audio measured with and without `prewarmStations`: no measurable difference)

The last undecided flag in #146 was waiting on one number: does warming the network path to
the listener's top stations at launch make the first tap start faster?
`TapToAudioBaselineUITests` (Baselines plan) measures it. Each test plays KEXP once, so
it's in Recently Played with a saved stream URL, because prewarming only warms stations
from history and does nothing on a fresh install. Then, five times plus XCTest's warm-up:
relaunch with the flag forced off or on via `-featureFlags.prewarmStations.override`, wait
3 s so the launch warmup gets the same head start either way, tap, and wait for "Pause".

**The app's own trace is the number to read, not the UI clock.** The UI metric (tap until
the Pause button is found) sits about a second above the app's figure, because it includes
XCTest's polling for the button. `TapToAudioLatencyTrace` logs `resolveMs`,
`outputStartMs` and `firstPlayingMs` with `prewarmEnabled`, measured inside the app. iPhone
18 Pro simulator, Apple M5, second run, 6 taps each:

| | resolve (median) | first playing (median) | first playing (range) |
|---|---|---|---|
| prewarm off | 92 ms | 3.52 s | 3.42–3.63 s |
| prewarm on | 91 ms | 3.49 s | 3.33–4.32 s |

A first run gave 3.6 s against 3.4 s; the second didn't reproduce the gap.

**Why prewarming can't help, as built:** it warms a different connection. The prewarmer
opens a raw `NWConnection` (Network.framework); AudioStreaming streams through its own
`URLSession`, which can't reuse it. At most the system DNS cache is warmed, about 0.08 s on
this network. So the ~0.4 s of TCP and TLS setup is paid on every tap either way.

**Where the ~3.5 s goes**, from the app's trace, AudioStreaming's debug log, temporary
timestamps on the player's delegate callbacks (removed after), and `curl` against KEXP's
server (`kexp.streamguys1.com/kexp160.aac`), three runs each:

| Stage | Time from tap |
|---|---|
| Station resolved, engine asked to start | ~0.05–0.1 s |
| DNS + TCP + TLS to the stream server | ~0.3–0.4 s |
| Server's first byte | ~1.1–1.2 s (the server waits ~0.8 s after TLS) |
| 1 s of audio received (20 KB at 160 kbps) | ~1.6–1.8 s; the server bursts, 80 KB by ~2 s |
| Player reports playing (first frame rendered) | ~3.5 s |

AudioStreaming switches to `.playing` the first time its render callback copies real frames,
so "playing" is when sound starts, and the app forwards it to the main thread within a
millisecond. That leaves **~1.7 s inside AudioStreaming between audio arriving and the first
frame rendered**, which these tools couldn't split further.

**The start threshold is not the lever.** An earlier draft of this entry said the wait was
mostly the player filling its buffer. Measured with `secondsRequiredToStartPlaying` at 1 s
(AudioStreaming's default, which the app uses), 0.5 s and 0.25 s: medians 3.68, 3.52 and
3.47 s, within run-to-run noise. The server's burst fills a 1 s requirement almost at once.
The two levers that are real: the server's ~0.8 s first-byte delay, which is the station's,
not ours, and the unexplained ~1.7 s, which needs an Instruments trace or a look inside
AudioStreaming's decode path.

**Caveat:** this is the simulator on the Mac's network. On cellular, DNS and TLS cost more.
That would matter to a prewarmer that warmed the right connection, and this one doesn't.

**Only the without-prewarm half runs per build.** It's the ongoing time-to-audio baseline.
The with-prewarm test answered this one question and would add about 1.7 minutes of billed
runner time to every push to `main`, so it stays in the class, out of the Baselines plan, and
runs locally with `-only-testing:HolmdelUITests/TapToAudioBaselineUITests`.

This records the measurement. Whether `prewarmStations` is promoted or deleted is the
#146 decision, and is made separately.

## 2026-11-14 (a UI test target: a first-launch check in the main plan, baselines in their own)

#148 asked for per-build launch and memory figures, reported like coverage and never gated.
The issue offered two ways: `XCTApplicationLaunchMetric`, or parsing the app's own signposts.
The metric API won because it measures what a user waits for, the first responsive frame,
rather than the slice of launch the app chooses to instrument, and because Xcode already
stores its output in the result bundle, where `xcresulttool get test-results metrics` reads
it. That needs a UI test target, which the repo did not have.

**`HolmdelUITests` is the first `import XCTest`.** UI automation is XCTest-only. Swift
Testing's strict interop mode (2026-11-13) is unaffected: it forbids XCTest calls *inside
Swift Testing tests*, and these are ordinary `XCTestCase`s. The main plan, interop
variable included, ran the new target green.

**Two classes, two plans.**

- **`FirstLaunchUITests` runs in the main plan and can fail the build.** It launches a
  fresh install and fails if SpringBoard shows an alert over onboarding. It was checked
  both ways: with the pre-#244 engine files restored and the app's permissions reset, it
  failed with "Allow 'Holmdel' to access your motion and fitness activity?"; with the fix,
  it passed. It only proves anything on a fresh install, because there is no
  `XCUIProtectedResource` for motion to reset from inside a test. CI's simulator always
  installs fresh.
- **`BaselineUITests` runs only from `Baselines.xctestplan`, in a `continue-on-error` CI
  step.** It measures launch until responsive (5 runs), peak memory to a populated Listen
  Now (3), and peak memory over 10 seconds of KEXP playback (3). That last test plays a
  live stream, so it skips rather than fails when the stream won't start. A baseline must
  never be why a run is red, and a separate plan keeps it out of local Cmd+U runs too.
  - **It runs in its own CI job (`baselines`), not after the main tests.** As first
    merged (#248), it reused the "Test app" job's build, with an 8-minute step limit
    sized from a 2-minute local run. On the runner it hit that limit with nothing
    written, and the job reached 27 of its 30 minutes, leaving no room to raise it.
    The separate job builds for the Baselines plan alone, allows the run 15 minutes,
    streams each test's start, finish and measurement through a filter so a slow one
    is visible as it happens, and uploads the full log when the run doesn't finish
    cleanly.
  - **On pushes to `main` and manual runs only, never on PRs.** A second simulator build
    is real money on the billed `xcode-27` runner, and a baseline is a trend across
    builds of `main`, which a per-PR figure adds nothing to. That's the CI header's
    rule 3, the same trade-off `release-checks` makes. A PR expected to move launch or
    memory can run the job with `workflow_dispatch`.

**First numbers**, iPhone 18 Pro simulator (iOS 27.3) on an Apple M5 Mac, two runs:

| Measure | Run 1 | Run 2 |
|---|---|---|
| Launch until responsive, median | 3.49 s | 3.35 s |
| Peak memory after launch, median | 48.0 MB | 47.4 MB |
| Peak memory while playing, median | 69.2 MB | 69.4 MB |

Memory is stable to within a few percent. Launch varies more: its first run was 4.3 s
against 3.3 to 3.5 s for the rest. The summary therefore reports the median and the range,
not an average. The 2026-09-07 memgraph is a one-off on different hardware, so these
numbers are not comparable with it.

**CI boots the simulator early and waits for it before testing.** Nothing used to boot it;
`xcodebuild` did, lazily, when testing started. `FirstLaunchUITests` runs first, so it made
the first app launch on a simulator still settling. That took 80 s in run 43649336302 and
exceeded XCTest's launch timeout in run 43655413237, a red build the app didn't cause. Both
simulator jobs now boot and wait (`simctl bootstatus -b`) in one step just before testing,
and with that the first launch took 21.7 s (run 43658028911).

The boot is deliberately *not* overlapped with other steps. That was the first version
(#249): start the boot right after choosing the device, wait just before testing. On the
runner the boot starved everything beside it. Cache restores went from 9-25 s to
136-367 s, while the Release job, which doesn't boot, restored in 16 s. In run 43658796463
`hashFiles` on a single small file timed out after 120 s and failed the baselines job.
Booting before the build was no better: in run 43661147959 the build was still compiling
at the 30-minute job limit, against 6-8 minutes normally, with the boot itself taking 173 s.
So the test job now runs `build-for-testing`, then boots and waits, then
`test-without-building`, the order the baselines job already used. Nothing else runs during
the boot, and the simulator is up before the first launch.

**`check-simulator-test-targets.py` had to learn about UI tests.** It counted only
`Unit test bundle` nodes, and `xcresulttool` reports this target as `UI test bundle`, so
it would have reported a target that ran as missing.

**What this enables.** `prewarmStations` (#146) is waiting on exactly this: whether launch
warming shortens time-to-audio. That needs a tap-to-audio measure, which this target can
now host, rather than launch time, which prewarming only affects indirectly.

## 2026-11-14 (`liveActivity` is deleted; the package that held it stays for the widget)

The third of #146's five. The flag's own summary gave the reason it was off: the artwork
could lag the current track, and the feature "adds little over the system Now Playing
surface." The second half is the decisive one. Fixing the lag would leave a surface that
duplicates the lock screen, Control Center and Dynamic Island controls iOS already draws
from `MPNowPlayingInfoCenter`, maintained on a separate code path. The README advertised it
as shipped while no user outside a Debug or TestFlight build had ever seen it.

**Removed:** `NowPlayingLiveActivity.swift` (the ActivityKit widget), `NowPlayingActivityAttributes`,
`NowPlayingActivityCoordinator`, `LiveActivityArtworkStore` and its tests, the `liveActivity`
flag, the app's coordinator wiring, and `NSSupportsLiveActivities`. `ChangeFilter` stays: the
widget coordinator deduplicates its observations with it too.

**Kept, and why the package keeps its name.** `Packages/LiveActivity` also holds the shipped
Quick Play widget's code: `NowPlayingWidgetStore`, `QuickPlayFavoritesStore` and
`NowPlayingWidgetCoordinator`. Renaming the package and its two products would touch the
project file, every import and the license table for no behaviour change, so the manifest
says why the name no longer fits instead. The one helper the widget borrowed,
`LiveActivityArtworkStore.token(for:)`, moved to `NowPlayingWidgetStore.token(for:)`
unchanged, so staged files keep their names across the upgrade.

**Not handled, deliberately.** A Debug or TestFlight install that had the flag on may
still have a few PNGs in the App Group's `LiveActivityArtwork` directory, and possibly a
Live Activity on the lock screen. The system ends a Live Activity within hours whether or
not the app can still render it. The files are a few hundred kilobytes on internal builds
only, so a cleanup migration would outlive the problem.
## 2026-11-14 (Listen Now is region-first for everyone; precise location and the `geoStations` flag are gone)

The fourth of #146's five. The decision was to delete the opt-in precise-location path and
ship the rest. "The rest" turned out to need building, because two things believed about it
were false.

**What was believed, and what was true.**

- The 2026-08-13 audit and the roadmap said region identity "runs for every user today."
  Only the *cache key* did. With the flag off — everyone — `GeoStationLocationCoordinator` set
  the filter to `nil`, so no request ever carried a region.
- Even with the flag on, Listen Now was not regional. It loads from
  `/json/stations/topclick`, and **`topclick` ignores `countrycode`**: asking for FR, JP or
  nothing returned the identical list (checked against `de1.api.radio-browser.info`). The
  filter only ever narrowed search and genre results, where it made things worse. A US user
  searching "BBC" got US stations only, and the fallback query used Radio-Browser's
  `language` parameter, which matches language *names* by substring, so `en` matched
  "english", "french" and "slovene" alike. When that came back empty, the client returned
  nothing rather than the global results.

**What ships.** `topStations` asks the search endpoint for the region's stations ordered by
click count, the same ranking as `topclick`, which does honour `countrycode`. It puts those
first and fills the rest of the list from the global `topclick` list without repeats. Both
requests run concurrently. A failed regional request falls back to global; only a failed
global request is an error, as before. Filling from global is what keeps a small region from
leaving Listen Now thin (Antarctica returns nine stations).

- **Search and genres are global again.** A name search is a request for that name, wherever
  it broadcasts.
- **The region is the device's region setting, read through `Locale.autoupdatingCurrent`**
  by the new `LocaleGeoFilterProvider`. No permission, no prompt, and a region change applies
  on the next refresh. A locale with no region gets the global list.
- **`RadioBrowserGeoFilter` is country-only.** `languageCode`, `queryItemSets` and
  `countryCodeOverride` are removed from this MIT package's public API. Nothing outside the
  repository is known to use them, and keeping a substring language match as API invites the
  bug above. `snapshotIdentity` changed shape (`country=US`), so each install refetches once.

**Removed:** `GeoStationLocationCoordinator`, the `geoStations` flag and its debug status
line, `SettingsStore.isPreciseGeoStationLocationEnabled` (an old stored value is ignored),
the Settings toggle, and `NSLocationWhenInUseUsageDescription`. The app no longer links any
Core Location or MapKit API.

**The Privacy section was trimmed with it.** Its footer described the precise-location toggle
and the diagnostics store, neither of which a user could act on. The "Share diagnostics"
toggle itself is now shown only when the `diagnostics` flag is on. Collection was already
double-gated on that flag (2026-08-13), so for real users the switch did nothing.

## 2026-11-14 (the headphone motion manager is created lazily, so first launch asks for nothing)

A fresh install showed the Motion & Fitness prompt on first launch, over the onboarding
screen, with Spatial Audio off — its default. The usage string the prompt displays says
head-tracking data is used "only when you opt in to Spatial Audio," so the prompt
contradicted itself in front of every new user. Found on the iOS 27.3 simulator: tccd logged
`AUTHREQ_PROMPTING service=kTCCServiceMotion` for the app's pid at launch.

**Cause.** `AudioStreamingPlaybackEngine` allocated `CMHeadphoneMotionManager` as a stored
`let`, on the stated reasoning that allocation "does nothing until
`startDeviceMotionUpdates` is called." The startup path still reaches it:
`AppDependencies` calls `restoreSpatialAudioPreference(isEnabled: false)`, which runs
`detachSpatialAudioNode()`, which calls `stopDeviceMotionUpdates()` on that manager. Whether
the allocation or that call is what triggers the prompt was not isolated; the fix avoids both.

**Fix.** The manager is now an optional, created in `startHeadTracking(for:)` — the only path
that needs it, reached only from `setSpatialAudioEnabled(true)` or a media-services reset with
Spatial Audio already on. Stop and `deinit` use optional chaining, so with Spatial Audio off
the app never instantiates CoreMotion's manager. Verified on the simulator: after a privacy
reset and clean reinstall, tccd logged no Motion request and onboarding showed with no
prompt.

**Not covered by an automated check.** The prompt is a system TCC behaviour, and the package
tests run against fakes or on the Mac host, where it does not occur. A UI test asserting "no
system alert on first launch" would catch this class of regression. It is worth adding with
the UI-test target #148 needs anyway, not on its own.

## 2026-11-13 (first exit test and first attachment; what the WWDC26 sweep left out)

The rest of the WWDC26 / Swift 6.4 sweep whose first half is #242 (strict interop, `anyAppleOS`).

- **Exit tests start with `RecentlyPlayedTeaserState(capacity: 0)`.** Its `precondition` is a
  real contract that nothing could test until `#expect(processExitsWith:)` could. The other
  traps in the packages are poor candidates. `StationLink.url()` and the geo-filter
  `preconditionFailure` are unreachable by construction. FeatureFlags' ephemeral-suite
  failure is environmental. The new suite is `#if os(macOS) || os(Linux) || os(Windows)`,
  because exit tests need a child process and `PersistenceTests` also runs in the iOS
  simulator from the test plan. It runs on the host job only. Checked both ways in a
  scratch copy holding the real source: it passes on `capacity: 0` and fails on
  `capacity: 1` with `.exitCode(EXIT_SUCCESS)`. Exit tests could also guard the
  AudioStreaming timer-`deinit` abort (2026-09-07). That engine is iOS-only, though, so it
  can't host one.
- **Golden-vector drift attaches the recomputed file.** On any mismatch, `GoldenVectorTests`
  attaches `golden-vectors.computed.json`, exactly what `AUDIOLEVELS_WRITE_GOLDEN` would
  write. A CI failure then carries the vectors to diff, or to commit after an intentional
  spec change, and the Android client can be checked against the same file. `swift test`
  discards attachments unless given `--attachments-path`, so the AudioLevels step passes
  one, and a `failure()`-only step uploads it, kept for 7 days. While there, the band
  comparison now flags a stored-versus-computed band-count change, which `zip` used to
  truncate past silently. Checked in a scratch copy: all 21 tests pass on the real file,
  and nudging one stored band by 0.5 fails the test and writes the attachment.
- **Not done:**
  - **Moving the AudioLevels DSP to `Span` / `InlineArray`.** The analyzer runs about ten
    1024-point DFTs a second, with vDSP doing the work over preallocated arrays. No profile
    points at those loops, and churn without a measured problem is not this repo's habit.
  - **Replacing the `Task.sleep` waits in tests.** Of the roughly 30 in test code, most are
    fakes simulating latency, which is fine. The ones that matter wait out real debounce or
    timer windows (`SearchViewModelTests` 400 ms, `SleepTimerTests`,
    `PlaybackResumeRecoveryTests`). Fixing them means injecting a `Clock` into production
    view models and the playback controller. That is a design change, not a test cleanup,
    and these suites can't build without Xcode (string catalogs), so it waits for a
    machine that can run them.
  - **View Annotations (App Intents), lazy-stack prefetching, Music Understanding.** UI and
    on-device work that needs Xcode and a device to verify. Music Understanding was skipped
    on 2026-07-06. The live level meter is a reason to look again, not a decision to
    adopt it.

## 2026-11-13 (strict Swift Testing/XCTest interop, and `anyAppleOS` for the NowPlaying gates)

Two Swift 6.4 / Xcode 27 adoptions from a WWDC26 sweep. Most of the headline items were
already in the tree: Swift Testing everywhere, MediaSession, `AppSchema.audio`,
AppIntentsTesting, `isolated deinit`.

- **Both test paths run interop mode `strict`.** Xcode 27 adds a per-test-plan interop mode
  (`none` / `limited` / `complete` / `strict`, ST-0021). Test plans created before Xcode 27
  inherit `limited`, which only *warns* when an XCTest API is used inside a Swift Testing
  test. `swift-tools-version: 6.4` packages default to `complete`, which also only warns
  about that. `strict` turns it into a `fatalError`. The cost is zero, since there is no
  `import XCTest` anywhere. The benefit is that "every suite is Swift Testing" stops being
  a convention and becomes a check that can fail.
  - **Set through `SWIFT_TESTING_XCTEST_INTEROP_MODE`, not a test-plan key.** The key name
    Xcode 27's test-plan editor writes for this setting could not be verified. A guessed
    key that Xcode ignores would build green and enforce nothing, which is the failure
    mode this repo keeps writing checks against. The environment variable is the
    documented mechanism. `environmentVariableEntries` is a long-standing test-plan key.
    The `host-tests` job sets the same variable at job level. If Xcode's editor later
    writes its own key, prefer it and drop the variable from the plan.
  - **Not demonstrated failing locally.** The machine that made this change has only the
    Command Line Tools, which ship without XCTest, so a canary test could not be built.
    The behaviour rests on ST-0021, which is marked implemented in Swift 6.4. A permanent
    canary would be an exit test, `#expect(processExitsWith: .failure) { XCTFail() }`, in
    a host package. But it would be the first `import XCTest` in the repo. Left as a
    follow-up rather than done silently.
- **`@available(anyAppleOS 27, *)` / `#available(anyAppleOS 27, *)` replace the explicit
  platform lists** on `MediaSessionNowPlayingCenter`, its `+Artwork` extension, and the
  runtime selection in `PlaybackControllerPlatform`. The explicit lists existed only to
  stop any platform falling through to `*`, the deployment-target wildcard that broke the
  watch build at the watchOS 26 floor (2026-08-12). `anyAppleOS` names every Apple
  platform, so it closes that gap more completely. The old `#available` list left macOS
  to `*`, and both lists left visionOS to it. That was harmless only because neither is a
  shipping target for that code. Checked with `swiftc -typecheck` against the macOS 27.2
  SDK. An `anyAppleOS 27` guard satisfies NowPlaying's `macOS 27` symbols at a macOS 15
  deployment target, and the same reference with no guard is still rejected. The iOS,
  tvOS and watchOS slices could not be type-checked without Xcode's SDKs. The simulator,
  Release and watchOS CI builds are what verify those.

## 2026-11-12 (the marketing site's holiday promo, and the claims it stopped making)

`site/index.html` gets a holiday promotion for the 2026 season: a promo bar that hides itself
after `data-until="2027-01-07"`, a short "For the holidays" section, a holiday-flavoured
`<title>`, description and `og:`/`twitter:` titles, and two FAQ entries (holiday music, mobile
data). The copy is worldwide ("Christmas, New Year, winter or summer holidays") and names only
what the app really does: name search against Radio-Browser (a "christmas" name search returned
~200 working stations on 2026-11-12), the search filters' tag and country fields, background
playback, the sleep timer, and the AirPlay route picker in Now Playing. The social image stays
evergreen, so January only reverts text.

The same pass removed claims the shipping beta does not back:

- **CarPlay** was a feature tile, part of the meta description and the device FAQ. The
  entitlement was removed on 2026-09-06 and CarPlay does not launch. It is now mentioned only
  as built and waiting on Apple's grant.
- **Dynamic Island Live Activity** was listed with the Lock Screen controls. `liveActivity` is
  internal-only and off in Release.
- **Apple TV** was presented as part of the beta. The tvOS app is a separate submission, not in
  the iOS archive, so it is labelled "Build from source", like the Mac preview, and `tvOS` left
  the structured data's `operatingSystem`.

The JSON-LD is now `MobileApplication` with a zero-price `Offer`, and its `FAQPage` is generated
from the visible FAQ, so each question and answer matches the page word for word. Before, two
questions were worded differently from the page and two visible questions were missing.

## 2026-11-10 (live level meter: the MIT `AudioLevels` package and engine tap plug-ins)

Now Playing, the mini player and the tvOS banner show bars that move with the audio. A waveform
library (FDWaveformView was the one considered) does not fit live radio: it loads a whole local
`AVAsset`, draws its full duration, and is built around scrubbing and zoom. A stream has no
duration, no end and no position, and such a library would fetch the stream a second time
instead of reading the audio already playing.

- **A new leaf MIT package, `Packages/AudioLevels`, with two products.** `AudioLevels` holds the
  analyzer, the meter, `PeakHold`, and the `AudioTapPlugin` protocol with its `AudioTapPluginSet`.
  `AudioLevelsUI` holds the SwiftUI views. It depends only on Accelerate, AVFoundation and
  SwiftUI, and nothing in it is radio-specific, so any `AVAudioEngine` app can adopt it. The UI
  is a separate product so an app that draws its own meter doesn't link it. `Playback` depends on
  `AudioLevels` (MIT to MIT).
- **Engines take generic tap plug-ins, not a meter-specific stream.** `RadioPlaybackEngine` has
  `supportsAudioTaps` and `addAudioTap(_:)`/`removeAudioTap(_:)`, defaulting to "no taps" like
  the equalizer and spatial audio capabilities. A first version had
  `audioLevels() -> AsyncStream`, which would have meant one more protocol method for every
  future analyzer (loudness, silence detection). Now one engine tap fans out to any number of
  plug-ins, and Now Playing and the mini player each attach their own meter.
  `PlaybackController.audioLevels(bandCount:)` is the convenience that attaches a meter and
  detaches it when the stream ends.
- **The meter's stream is handed out once and isn't retained by the meter.** While the meter
  kept its own `levels` stream, a consumer that left the loop without being cancelled never
  ended it, so the engine kept the tap. A test now covers exactly that case.
- **The algorithm is a written spec with golden vectors**, in `docs/audio-levels-spec.md` and
  `Packages/AudioLevels/Tests/AudioLevelsTests/Resources/golden-vectors.json`. Inputs are
  defined by formula (sines plus a seeded LCG), so the Android client
  (`shoutkit-android`, `:libs:audio-levels`) rebuilds them exactly and checks the same expected
  bands. The pipeline: mono mixdown, the newest 1024 frames, a periodic Hann window (checked
  numerically against vDSP), a DFT, the peak in each of 24 log bands from 40 Hz to 16 kHz,
  +3 dB per octave around 1 kHz, a −60 dB floor mapped to `0...1`, and attack 0.7 / release 0.18.
  The tilt exists because without it the top third of the bands sat near zero on KEXP.
- **AudioStreaming's `frameFiltering` is the tap.** It taps the main mixer after the EQ and the
  volume ramp, and it works under AudioStreaming's manual-rendering engine. Measured on macOS
  with KEXP, buffers are 4410 frames (2-channel, deinterleaved, Float32, 44.1 kHz), about ten a
  second, although AudioStreaming asks for 1024. The views ease each change over about 120 ms so
  the steps read as motion. `replacePlayer()` reinstalls the filter because every switch, rejoin
  and reset builds a new player. The filter closure is made in a `nonisolated static` function:
  one formed in main-actor code traps in libdispatch's queue assertion on the tap thread, which a
  probe hit.
- **`AudioLevelMeter` is `@unchecked Sendable` over `OSAllocatedUnfairLock`, not a `Mutex`.**
  Region isolation rejects handing a non-`Sendable` `AVAudioPCMBuffer` to state inside a
  `Mutex`. The analyzer copies the samples out and keeps no reference.
- **When it runs:** while playing with the scene active. It eases to rest on pause, buffering,
  reconnect and stop. Reduce Motion hides it, and Settings has a "Show Visualizer" toggle,
  default on. **Low Power Mode does not stop it.** The first version did, copying the
  prewarmer, and on a Mac left in Low Power Mode the bars sat flat with no hint why, which looked
  broken. The cost is about ten 1024-point DFTs a second, and only while a meter is on screen.

## 2026-11-10 (Quick Play widget shows now-playing artwork)

Supersedes the 2026-07-18 "v1 renders a glyph + name/genre, no artwork". While a
station is playing or paused, the Quick Play widget shows its artwork, the station
and the live track. Otherwise it is the quick-play tile it was. When unconfigured
it follows whatever is playing; when configured, only that station.

- **Own App Group store, not the Live Activity's.** `NowPlayingWidgetStore`
  (`NowPlayingActivityCore`) holds one JSON snapshot plus the artwork PNGs it
  names. The Live Activity coordinator purges `LiveActivityArtworkStore` on its own
  schedule, and the Live Activity is off by default; sharing its directory would
  tie the widget to that flag and to those purges. Tokens still come from
  `LiveActivityArtworkStore.token(for:)`, so the same art has the same name.
- **`NowPlayingWidgetCoordinator` (`NowPlayingActivityKit`) is not flag-gated.**
  It observes `PlaybackController` the way the Live Activity coordinator does,
  makes the same artwork choice (album art, else station art, else the glyph),
  and fetches through `imageData(for:)`, so a maintenance page falls back to the glyph.
- **Reloads:** pause/stop reload immediately. Starting playback, switching stations
  and track changes wait 12 s (`settleInterval`) so the title and its album art,
  which lands a few seconds later, arrive in one reload. While playing there is no
  further rationing. WWDC21 "Principles of great widgets" says reloads from an app
  "participating in a user session like … Now Playing audio" are immediate and
  budget-free. A first version coalesced track changes to one per 10 minutes, and
  on-device testing showed station art sitting there for ten minutes with the
  cover already in hand. While paused there is no audio session, so content
  changes are coalesced to one per 10 minutes. The widget also re-checks every
  15 minutes, as a backstop for a declined request.
- **A stale snapshot expires.** The app rewrites `updatedAt` every 5 minutes while
  a station is loaded. A snapshot older than 20 minutes means the app died without
  writing `.stopped`, and the timeline carries a fallback entry at that time.
- **Artwork renders `.widgetAccentedRenderingMode(.fullColor)`.** In tinted and
  clear Home Screens and the macOS desktop's monochrome style, images default to
  a silhouette, and a square cover's silhouette is a blank tile. That was the
  "white box" in testing.

## 2026-11-10 (artwork that answers 200 with a web page is a failed fetch)

After a power outage in early November 2026, every path under kexp.org started serving
the same "Listen Live" HTML page with status 200, including the curated KEXP station's
`apple-touch-icon.png`. On macOS, a notch/media widget polls MediaRemote every five
seconds. Each poll reached the lazy `Artwork` provider (failed URLs keep one so the
system gets another chance), which downloaded the page and failed an ImageIO thumbnail
decode, so nothing was ever shown. That loop also bypassed `NowPlayingArtworkRetryPolicy`.

- **The fix is generic, not a KEXP special case.** `ImagePayload.isWebPage` (RadioDirectory, now shared by every artwork loader)
  rejects an explicit `text/html` / `application/xhtml+xml` type or a body that opens
  with `<!doctype html` / `<html`. It is deliberately narrow, because radio-browser
  favicons often arrive as `application/octet-stream`, `text/plain` or untyped. Non-2xx
  statuses are now failures here too, instead of relying on `data(for:)`.
- **The KEXP URL stays.** The outage is temporary, and the URL should start working again
  without a release.
- **A failure where the server answered (status, web page, undecodable bytes) gets no
  lazy provider.** The 2026-08 rule ("the lazy provider is still installed for a URL we
  don't hold") still applies to network failures, where the system's own retry can
  help. When the server itself returned something unusable, asking it again on every
  system request can't succeed.
- **Retries now run on a timer.** Before, they only happened when `apply` ran again, and
  for a station with no ICY titles (KEXP's stream sends an empty `StreamTitle`) that
  was effectively never. The same 5/15/45/120 s schedule and 5-attempt cap apply.
  `clear()` (a stop) still resets them. A recovery moves the content id (`#r`) as before.

## 2026-11-07 (`v0.4.0` moves to `9c3363e`; the size work waits for the next release)

The 2026-11-01 entry left two choices: move `v0.4.0` onto a commit the `[0.4.0]` notes
describe, or keep the August 30 tree. **The tag moved, to `9c3363e`** (2026-11-06), the
last commit before today's binary-size work. The `[0.4.0]` section was written for that
tree, and nothing between the notes PR and `9c3363e` touched the app beyond the
Factory/Collections/SwiftFormat bump (#232).

**HEAD was not tagged.** The size work also makes the Mac app Apple-silicon-only, and none
of it has been through a TestFlight build yet. Putting it in the first public release would
mean revising the notes and shipping a platform cut nobody had tested. It stays under
`[Unreleased]`.

The old draft (still titled ShoutKit 0.4.0, built from `32693e35`) was deleted and the
remote tag replaced. **The tag push did not run `release.yml`**, because `9c3363e`'s message
ends in `[skip ci]` and GitHub honours that on tag pushes. The draft was created by hand,
with the workflow's own extraction and `gh release create` command, and checked to end at
"Not yet enabled". `release.yml` now accepts a `workflow_dispatch` tag so the next such
tag does not need a hand-made draft.

`release.yml` also runs `.github/scripts/check-marketing-version.sh`. It **fails** when
the twelve `MARKETING_VERSION` entries disagree with each other (the embedded watch app
would fail validation) and only **warns** when they differ from the tag. A hard failure on
tag skew would have blocked this release, whose skew (0.4.0 against 0.5.1) is deliberate.
Turn the warning into a failure once the two are back in step.

## 2026-11-07 (binary size: two Apple packages go, Pulse leaves Release, `-Osize` per package, Mac is arm64-only)

TestFlight listed 13.2 MB. A local Release archive zipped to 12.21 MB with the same layout:
`Assets.car` 4.78 MB, the embedded watch app 3.86 MB, the phone binary 3.23 MB (8.06 MB
uncompressed), ogg/vorbis and widgets 0.3 MB. The link map put the binary's weight in GRDB
(2.1 MB), swift-async-algorithms (1.0 MB), Pulse (715 KB), and swift-algorithms (540 KB).
After this entry: **phone binary 4.73 MB, archive zip 10.20 MB** with `Shipping.xcconfig` applied (5.51 / 10.76 without it). That zip includes the
watch app and both icon idioms; an iPhone downloads neither.

- **swift-async-algorithms and swift-algorithms are gone.** Usage was one `debounce`
  (SearchViewModel), three `removeDuplicates()` (NowPlayingActivityCoordinator) and five
  `uniqued(on:)` (RadioDirectory). Each linked library cost more than 100 times the code
  that replaces it: a restartable sleep task, a 15-line `ChangeFilter`, and a 10-line
  `Sequence.uniqued(on:)`. swift-numerics leaves with swift-algorithms. swift-collections
  stays, because DesignSystem uses `OrderedDictionary` directly. The watch app shrinks too,
  since it linked swift-algorithms through RadioDirectory. The debounce keeps its
  semantics: every distinct edit restarts the 300 ms window, and clearing the field
  cancels a pending keystroke. That second case had no test until now.
- **Pulse no longer ships in Release. DebugSupport is now a dynamic framework that Release
  neither loads nor embeds.** Every Pulse reference was `#if DEBUG`, yet 715 KB of Pulse
  sat in the Release link map. Xcode links static package code as prelinked object files
  (`Pulse.o`), not archives, so nothing decides whether a member gets loaded. Pulse's ObjC
  classes are dead-strip roots and keep the rest alive. Two things did **not** work, and
  are recorded so nobody retries them:
  - `type: .static` on the product: Xcode still passes `Pulse.o`.
  - Taking DebugSupport out of Link Binary With Libraries: Xcode links every entry in a
    target's `packageProductDependencies`, phase or not.

  What works:
  1. The product is `.dynamic`.
  2. The app's import and both uses are `#if DEBUG`.
  3. `Config/Release.xcconfig` sets `-Wl,-dead_strip_dylibs`, which drops the unused load
     command, and `EXCLUDED_SOURCE_FILE_NAMES = DebugSupport.framework`, which keeps the
     app's new explicit "Embed Frameworks" phase from copying it.

  The explicit phase is required. Without it, Debug builds linked `@rpath/DebugSupport`
  but embedded nothing, which happens to work in the Simulator through an absolute
  `PackageFrameworks` rpath and would crash at launch on a device. A script phase that
  deleted the embedded copy was tried first. Declaring the framework as its output, which
  script sandboxing requires, collides with the embed step.

  DebugSupport no longer depends on RadioDirectory. A dynamic framework statically links
  its dependencies, so a second RadioDirectory would sit in the process, and installing a
  session into the framework's copy of `URLSessionHTTPTransport` would do nothing for the
  app's. `DebugNetworkInspection` therefore returns a session
  (`makeInspectedSession(configuration:)`) and the app installs it. CI's Release step is
  now a gate: no embedded framework, no load command, no Pulse symbols. The Debug step
  checks the framework instead of the app binary. Local check: the Release *archive* is
  fully stripped, so `nm` finds nothing there. Read a link map
  (`LD_GENERATE_MAP_FILE=YES`) or the unstripped simulator build CI uses.
- **`-Osize` reaches every package two ways: local manifests, and `Shipping.xcconfig`
  for the rest.** A project-level `SWIFT_OPTIMIZATION_LEVEL` reaches the app target only,
  which was 8 KB (247 → 239 KB).
  - *Local packages:* each manifest declares
    `optimizeForSize = .unsafeFlags(["-Osize"], .when(configuration: .release))`, about
    150 KB across our modules (Persistence −74, Playback −32, RadioDirectory −25, …).
    `unsafeFlags` is acceptable because these packages are only consumed by path. SwiftPM
    can't consume a package from a repo subdirectory anyway.
  - *Remote packages, GRDB above all:* no manifest of ours can set their flags. The
    `XCODE_XCCONFIG_FILE` environment variable can: `xcodebuild` applies that file to every
    target in the build at command-line precedence, package targets included (confirmed
    in the build log: GRDB, Persistence and FactoryKit all compile with `-Osize`).
    `HolmdelApp/Config/Shipping.xcconfig` sets `-Osize` for Release and Beta. Measured
    against the build without it: GRDB 2,144 → 1,570 KB, phone binary 5.51 → 4.73 MB,
    watch app −1.2 MB, archive zip 10.76 → 10.20 MB. It's an environment variable, not a
    project setting, so every build path has to opt in. Xcode Cloud sets it on the
    workflow (`docs/RELEASING.md`), and `ci_scripts/ci_post_xcodebuild.sh` warns on an
    archive built without it. Hand archives prefix `xcodebuild archive`
    (`docs/TESTFLIGHT.md`). GitHub CI's Release build sets it so the Pulse gate inspects
    what ships. Xcode's Product → Archive doesn't see it, and the manifest flags above
    are why that path still gets `-Osize` on our own code. The local-manifest flags are
    deliberately kept, even though the xcconfig covers them too.
  - *The cost* is speed in code that rarely matters for a radio app. AudioStreaming's
    parsing is now `-Osize` too, but decoding and DSP happen in AudioToolbox and
    libvorbis, which this doesn't touch. Listen on the iPhone SE floor device before
    reading anything into a playback complaint, and remember this entry if one comes.
- **Mac Catalyst ships Apple Silicon only** (`ARCHS[sdk=macosx*] = arm64` in
  Release.xcconfig). The Mac App Store doesn't thin, so a universal build carried all code
  twice. Mac binary: 5.45 MB, app zipped 3.47 MB.
- **The app icon stays as designed.** Xcode renders `Squan-AppIcon.icon` to 1024 px lzfse
  bitmaps: default, dark and tinted, each once for phone and once for pad (~4.8 MB).
  Per-device thinning drops one idiom. Measured with `actool` on variants: dropping the
  empty groups 0%, translucency off −6%, solid fill instead of the automatic gradient −2%,
  removing the shadow baked into the layer PNG −5%. Everything together, which loses the
  Liquid Glass look, saved −13% (4.89 → 4.27 MB). The size comes from the glass render,
  not from anything icon.json controls.

What's left: GRDB is load-bearing. App Store Connect's per-device "App File Sizes" is the
number users see; it needs a signed export, so it wasn't measured locally.

## 2026-11-01 (dependency refresh: Factory 3.5.2, Collections 1.7.5, SwiftFormat 0.64.5)

Swift dependency updates stay disabled. `dependabot/dependabot-core`'s `swift/Dockerfile`
still pins `ARG SWIFT_VERSION=6.3.1` (checked 2026-11-01), and every manifest is still
`swift-tools-version: 6.4`, so the commented-out `package-ecosystem: swift` block in
`.github/dependabot.yml` stays commented out. #228 had already corrected that comment from
the original Factory 3.3.2 / seven manifests wording to Factory 3.4.1 in nine manifests,
with AudioStreaming 1.4.5 called out as one of those nine. This refresh moves Factory to
3.5.2 and keeps that shape. The weekly watch workflow's re-enable issue body was still on
3.3.2, so it moved with the pin.

**What moved**

- **Factory 3.4.1 → 3.5.2**, `exact`, in all nine manifests, and every `Package.resolved`.
  3.5.0–3.5.1 add SwiftUI per-scene containers: `withContainer`, and `@InjectedObject` /
  `@InjectedObservable` / `@InjectedContainer` resolving from the container installed for
  the scene instead of always reading `Container.shared` at init. 3.5.2 is documentation
  for those caveats. This tree never uses those wrappers — registration is
  `Container.shared.…register` and `.scope(.singleton)` — and the `Container` type itself
  only changed whitespace around the existing `#if swift(>=5.5)` shared-container
  declaration. No call site changed.
- **swift-collections 1.7.2 → 1.7.5**, `from:` floor and every lockfile that pins it.
  1.7.3–1.7.5 are patch fixes (BitSet equality, deque prepend, span bookkeeping). The only
  type this tree uses is `OrderedDictionary` in the artwork cache, and that API did not
  change. The package is still `swift-tools-version: 6.4`, the same floor as our manifests.
- **SwiftFormat 0.63.1 → 0.64.5**, still the single pin in
  `.github/scripts/install-swiftformat.sh` shared by CI and the manual Reformat workflow.
  0.64 enables several rules by default (`repeatedGuard`, `nestedIf`, `extensionAttributes`,
  plus tighter `redundantParens` / `sortImports`). Those reformatted 27 files. The reformat
  is mechanical — guards and nested conditions with identical structure, attributes hoisted
  onto extensions whose members already carried them — and its commit is listed in
  `.git-blame-ignore-revs`.

**What was already current, and what was left behind on purpose**

- AudioStreaming **1.4.5** is the latest stable tag. It `exact`-pins
  `ogg-binary-xcframework` 0.1.2 and `vorbis-binary-xcframework` 0.1.2, so the newer ogg
  0.1.3 (libogg 1.3.6) cannot be taken without forking AudioStreaming or overriding a
  transitive exact pin the codec package does not declare a slice for. Vorbis 0.1.2 is
  itself the latest tag. Left at the AudioStreaming pin.
- Pulse 5.2.3, GRDB 7.11.1, swift-algorithms 1.2.1, swift-async-algorithms 1.1.7, and
  transitive swift-numerics 1.1.1 are the latest stable releases. SwiftLint 0.65.1 is too.
- GitHub Actions were already on the latest stable majors: `actions/checkout@v7` (v7.0.1),
  `actions/cache@v6` (v6.1.0), `actions/dependency-review-action@v5` (v5.0.0),
  `actions/configure-pages@v6`, `actions/upload-pages-artifact@v5`, `actions/deploy-pages@v5`
  (v5.0.1), and `github/codeql-action` at v4.39.1. The floating `v4` tag is an annotated tag
  on that same commit.

Lockfiles were updated in place to the tag commits (`Factory` `ab10ce27`,
`swift-collections` `f96b909e`). `originHash` is a hash of package identities and locations,
not versions, so it was left alone.

## 2026-11-01 (v0.4.0 notes describe current main; the binary stays 0.5.1)

The unpublished GitHub draft `v0.4.0` was opened on 2026-09-02 from the tag at `32693e35`
(2026-08-30). `main` has moved, and `MARKETING_VERSION` is `0.5.1` on all twelve target
configurations. TestFlight already has 0.5.1 (31).

**The marketing version is not rewound to 0.4.0.** TestFlight already has 0.5.1 (31). A
store version has to be higher than the last approved one, and an archive stamped 0.4.0
would disagree with the build testers already have. The 0.5.0 bump on 2026-09-06 was a new
build-number namespace for that upload, and the changelog was deliberately not cut to 0.5.0
then. 0.5.1 exists so the watch and tvOS targets did not drift from the phone app.
Info.plists already take both numbers from build settings, and the package manifests have
no app version to set. `CURRENT_PROJECT_VERSION` stays `2` in git because the uploaded build
is 31 and the next archive has to choose a number above that itself.

**The `[0.4.0]` changelog section is the release notes for the product as of this date,**
including everything merged after the draft, because nothing before it was ever published.
Features that are `internalOnly` and off — geo stations, prewarming, Live Activity,
diagnostics — are listed as not enabled. Recommendations were already deleted. CarPlay is
listed with them: the entitlement was removed on 2026-09-06 and the feature does not launch.

Publishing still means moving the tag onto the commit that contains these notes, or
accepting that the existing tag is the August 30 tree. This change does not move the tag
and does not publish the draft. `docs/RELEASING.md` has the checklist.

## 2026-11-01 (TestFlight uploads skip commits that do not change the app)

Every push to `main` was starting the Xcode Cloud workflow, and the successful
archive was going to TestFlight. That included Dependabot bumps of
`codeql-action`, documentation, and marketing-site edits. Testers were getting
a new build when the binary could not have changed.

The workflow that uploads is not in this repo. `release.yml` only drafts GitHub
release notes, and there are still no Apple signing secrets for Actions.
`HolmdelApp/Holmdel.xcodeproj/xcshareddata/xcodecloud/manifest.json` records
that the product is connected; the start condition, the archive action, and the
TestFlight post-action are stored in App Store Connect. Two different levers
follow from that:

- **In the repo**, `ci_scripts/ci_post_clone.sh` (and the identical copy beside
  the xcodeproj, because the workflow may be pointed at either the workspace or
  the project) runs `.github/scripts/testflight-changes.sh gate`. Xcode Cloud
  has no successful-exit way to cancel a run that has already started. Exiting
  1 from the post-clone script is what stops the archive, and therefore the
  upload. The log banner says the run was skipped. This fires for a branch
  `push` whose diff against the first parent is entirely non-shipping. Manual
  Start, Rebuild (`manual_rebuild`), a tag, a pull request, and a schedule are
  left alone, and a commit message containing `[testflight]` or `[ci build]`
  forces the archive through. Those are the ways to upload when the path rule
  would not.
- **In App Store Connect**, the Branch Changes condition on `main` should use
  Files and Folders → Custom Conditions → **Don't start a build if all changed
  files match** (`DO_NOT_START_IF_ALL_FILES_MATCH`) for `.github/`, `docs/`,
  `site/`, and `ci_scripts/`. That mode starts the build when any file falls
  outside the list, which is the same shape as the script. **Start a build if
  any file matches**, pointed at the same folders, would invert it and suppress
  app builds. A Manual Start condition is the force hatch that does not depend
  on the commit touching those paths; `[testflight]` only affects a run that
  has already started. The script keeps uploads from happening before that
  setting is changed, and afterwards it is the backstop if the condition drifts.

The predicate is a denylist, not an allowlist. `HolmdelApp/` (except the hook
directory), `Packages/` — sources, tests, DocC, `Package.swift`, and
`Package.resolved` — and `Holmdel.xcworkspace/` always build, because a
dependency lockfile changes what ships and a DocC article sits next to code.
Root markdown, the lint/format config, and `LICENSE` do not. Any other path
builds. An allowlist of today's shipping roots would have dropped a new root on
the floor; a denylist of the trees that have been producing empty betas fails
open. Test-only edits under `Packages/` still upload. Splitting them out is how
a shared scheme or resource change gets classified as "just tests."

The diff is `HEAD^`..`HEAD`, first parent, which is the whole change for the
squash and merge commits this repo actually pushes. A multi-commit push whose
tip is docs-only can be missed; Manual Start covers it. If the parent commit is
not in the clone, the script deepens once and otherwise builds. CI runs the
script's `--self-test` on Ubuntu (`testflight-paths` in `ci.yml`); Xcode Cloud
is not available from Actions, so that job is what locks the path list.

## 2026-10-25 (iPhone SE (2nd generation) becomes the low-end profiling floor)

The low-end device profiling runs on is an iPhone SE (2nd generation): A13, 3 GB, a 375 × 667 pt
screen with a home button, a 20 pt status-bar inset and no bottom inset, on iOS 27.

- **Deployment targets need nothing.** Every iOS target is 26.0 (pbxproj, `Debug`/`Release`
  xcconfigs, and every `Package.swift`), and both 26 and 27 run on A13. Nothing in the tree is
  chip-gated: no FoundationModels, Apple Intelligence, Image Playground or Writing Tools, and no
  `UIRequiredDeviceCapabilities` on the iOS app. The only post-26 API is the iOS 27 `AppSchema.audio`
  intents surface, already `@available(iOS 27, *)` and not hardware-dependent.
- **One shared preview canvas, `PreviewTrait.iPhoneSE`, in DesignSystem**, paired with
  `DynamicTypeSize.narrowScreenPreview` (AX3). A fixed 375 × 667 layout rather than a device,
  so it reproduces the width but not the safe area — the doc comment says so. The key screens
  (rows, cards, the shelf, mini player, Now Playing, the root tab view) each gained an SE preview.
- **What the SE simulator at AX3 actually showed**, and the fixes, all scoped to the accessibility
  sizes so the standard sizes render exactly as before:
  - Poster-tile captions truncated at one line however high their `lineLimit` went: in a grid
    cell the aspect-fit artwork is the flexible child and the caption is proposed the leftover
    height. `fixedSize(horizontal: false, vertical: true)` on the caption, then two lines at the
    accessibility sizes. `StationRow` and the Top Tracks rows get the same wrapping rule.
  - The Recently Played shelf tile's `@ScaledMetric` width was unbounded — ~350 pt at AX3, wider
    than the SE's content area, so the next tile stopped peeking in and artwork decoded at a size
    nobody sees. Capped at 1.6× the requested width.
  - The mini player's second line was clipped in half: the tab bar accessory is a fixed height the
    system owns. Capped at `.xxxLarge`, the tab bar's own treatment of its labels; Now Playing
    still scales without limit.
  - No hardcoded safe-area or notch insets exist anywhere in the views; Now Playing's vertical
    layout already lives in a `ScrollView`, so its transport row scrolls into view rather than
    overflowing at AX3.
- **Memory headroom and thermal state are logged into Pulse in Debug** (`DebugResourceMonitor`,
  in DebugSupport, so no reusable package gains anything): at launch, on
  `thermalStateDidChangeNotification`, on memory warnings, and every 30 s. This is logging, not
  the thermal throttling the 2026-08-03 power review declined — nothing reacts to the values. The
  `Pulse` call itself goes through a small `DebugConsoleLog` in `DebugNetworkInspection.swift` so
  that file stays the only one naming Pulse. `os_proc_available_memory()` returns 0 with no
  jetsam limit, which is every Simulator run, so 0 is logged as "unavailable" rather than as an
  empty tank; only the device produces a real headroom number.

## 2026-10-06 (dependency refresh and CI recovery)

Swift dependency updates remain disabled because dependabot-core still pins Swift 6.3.1.
This manual refresh moves every exact Factory requirement together to 3.4.1, taking the
3.4.0 concurrent first-resolution and parameter-cache collision fixes plus 3.4.1's scope
locking improvements. Async Algorithms moves to 1.1.7 and Collections to 1.7.2; the latter
requires Swift 6.4, matching our existing manifest floor. AudioStreaming stays at 1.4.5.
Lockfiles are regenerated by Xcode's bundled Swift 6.4 rather than edited by hand, removing
obsolete engine dependencies from graphs that no longer declare them and reconciling the
nested Xcode project with the workspace.

The host CI failure in `stall reconnects before parking` was a test timing assumption:
its 10 ms poll can resume after the 10 ms backoff has already changed buffering to loading.
The stale-generation assertion now compares the state immediately before and after the
callback, and also verifies rejection after the replacement stream starts. This preserves
the behavioral contract without relying on observing a brief intermediate state.
The restored simulator run also exposed SleepTimerTests' two-second polling deadline: parallel
suites occupied the main actor for about five seconds, and the test resumed before the timer
task could fire. Use a ten-second monotonic deadline for this completion assertion; production
scheduling stays unchanged, and the test still fails when the callback never arrives.

The October 5 CodeQL run failed launching package manifests with `Bad CPU type in executable`
on the arm64 runner. macOS 27's sandbox-exec contains only arm64e slices, which CodeQL's
tracer cannot inject into. Select Xcode and ensure Rosetta is available before initialization,
use an x86_64 shell for the traced build, and bypass only manifest and Swift macro subprocess
sandboxing in this isolated scan job. Swift's PluginRegistry applies the same sandbox wrapper
before launching macro servers, so its error names the server even when the wrapper cannot
launch. Normal CI retains both sandboxes; the scan still expands macros, compiles the app,
and extracts its sources. Log binary architectures for future runner changes.
<https://codeql.github.com/docs/codeql-overview/system-requirements/>
<https://github.com/github/codeql-action/issues/2347>
<https://github.com/swiftlang/swift/blob/main/lib/AST/PluginRegistry.cpp>

Restore only source and artifact downloads, key caches by architecture/compiler, resolve
before tracing, and keep build logs outside the checkout so they do not invalidate SwiftPM's
Git context. Compile only the native simulator architecture for security analysis to avoid
tracing every source twice; normal Release checks still build all default architectures.
Swift 6.4 is newer than CodeQL's documented 6.3 ceiling, so scan completion and extraction
diagnostics must be assessed separately from a successful app build.

The first local simulator result contained only HolmdelTests despite the plan listing five
package suites. The packages were only dependencies of the app, so Xcode did not expose their test products.
Add the five packages as workspace roots, resolve test-plan paths from HolmdelApp with
`../Packages/`, and check every non-skipped plan target appears as
a unit-test bundle in the xcresult tree. A green xcodebuild exit alone did not prove those
suites ran; the new CI guard makes that omission fail. Compiling the restored DesignSystem
suite exposed missing main-actor isolation in two suites and an ambiguous optional artwork
result, now explicit. Serialize the Live Activity artwork suite to honor the shared directory
override's existing requirement that tests never mutate it concurrently.

Running the restored artwork suite exposed two production bugs: a check and insertion under
separate locks allowed duplicate concurrent iTunes requests, and Foundation accepts malformed
artwork strings as relative URLs. Keep completed and pending lookups under one lock so checking
the cache and claiming a task is atomic; network work and awaiting still happen outside the
lock. Artwork URLs must have an HTTP(S) scheme and a nonempty host. Existing regression tests
caught both failures; malformed-URL coverage now also includes relative paths and file URLs.

SwiftLint moves to 0.65.1. SwiftFormat is now pinned to 0.63.1 through a shared download
script used by both CI and the manual Reformat workflow, so a Homebrew formula update cannot
silently change the formatting gate. This replaces the earlier unpinned Homebrew choice.

## 2026-09-22 (Dependabot's `swift` ecosystem comes out until its image ships 6.4)

Seven consecutive weekly Dependabot runs failed — 2026-08-10 through 2026-09-21 — and not one
of them was noticed, because a failed Dependabot run is not a failed check on anything. There
is no red X on a PR, no annotation, nothing in the merge queue. It is only visible if you go
looking at `gh run list` for a workflow nobody reads. That is the part worth recording: the
bug was not that the updater broke, it was that it broke in the one place in this repo where
breakage is silent.

**The cause is a toolchain floor we cannot lower.** Dependabot resolves Swift packages inside
its own container, and `dependabot/dependabot-core`'s `swift/Dockerfile` pins
`ARG SWIFT_VERSION=6.3.1`. Every manifest under `Packages/` is `swift-tools-version: 6.4`, so
resolution aborts before reading a single dependency:

```
error: 'browsefeaturecore': package 'browsefeaturecore' is using Swift tools version 6.4.0
but the installed version is 6.3.1
```

The obvious fix — drop the manifests to 6.3 — is not available, and not for a taste reason.
The manifests use `PackageDescription` API that does not exist before 6.4: `.iOS(.v26)` as a
platform (the 2026-07-13 entry's `.iOS(.v27)` reasoning is the same constraint one version up)
and `swiftSettings: [.defaultIsolation(MainActor.self)]` in BrowseFeatureCore and
SearchFeatureCore. A 6.3 toolchain would not parse them, so the downgrade trades a failing
updater for a tree that does not build. The floor is real.

**Disabled, not deleted.** The whole `package-ecosystem: swift` block stays in
`.github/dependabot.yml`, commented out verbatim, because the comments on it are load-bearing:
which directories exist only because Factory is `exact`-pinned and must move as a group, and
why `PlaybackEngineAudioStreaming` is listed separately since #122 moved the engine out of
Playback. Re-deriving that from scratch in six months is how the `factory` group silently
stops covering a directory.

**What this costs, stated plainly.** Factory is `exact: "3.3.2"` in seven manifests and
AudioStreaming `exact: "1.4.4"` in an eighth, and nothing watches any of them now. Trading a
silent failure for a silent gap would be no improvement on its own — so
`.github/workflows/dependabot-swift-watch.yml` polls that `ARG SWIFT_VERSION` line weekly and
opens an issue the week it reaches 6.4. Same shape as `runner-image-watch.yml` and for the same
reason: this is another fact that changes on someone else's schedule, in a file this repo does
not otherwise read. It errors rather than reporting no-change if the `ARG` line ever moves,
because a watch that quietly stops watching is the failure it exists to prevent.

Both watches are now waiting on the same thing from different directions — the free `macos-26`
image needs Xcode 27, and dependabot-core needs Swift 6.4. They will likely resolve in the same
quarter, and neither should be closed on the assumption that the other one landing settled it.

## 2026-09-21 (AudioStreaming 1.4.5 carries the timer fix, so the discarded-player grace period comes out)

Closes out the 2026-09-07 entry, which ended with the condition for removal: "if it lands and
a release carries it, pin the release … and this reduces back to a bare reassignment". Both
halves now hold, so `replacePlayer()` is a bare reassignment again and
`discardedPlayerTeardownGrace` is gone.

**Verified at the tag, not from the release notes.** `1.4.5` (14 Sep 2026, `e28a74b7`) contains
<https://github.com/dimitris-c/AudioStreaming/pull/138> — `DispatchTimerSource.deinit` now
computes `needsResume` under `UnfairLock` and resumes only a source it finds `.suspended`, and
`activate()`/`suspend()` do their check-and-change under the same lock. That is exactly the
shape the 2026-09-07 entry asked for, including the lock: `Retrier` builds its timer with
`underlyingQueue: nil`, so the torn suspend count was reachable and a conditional resume alone
would not have settled it.

**The pin moves by one patch and nothing else in the graph moves.** `git diff 1.4.4..1.4.5` is
two PRs, their tests, and a README line. The manifest is untouched: still
`swift-tools-version:5.10`, still `.iOS(.v15)/.macOS(.v13)/.tvOS(.v16)` with no watchOS, still
`exact: "0.1.2"` on both sbooth xcframeworks. So the load-bearing platform reasoning in
`Packages/PlaybackEngineAudioStreaming/Package.swift` — tvOS in because the slices are real,
watchOS out because they are not — survives the bump untouched, and no new binary artifact
enters the graph (the thing CI asserts about `Packages/Playback`).

**The second PR in that tag is the reason to say what we accepted.** 1.4.5 also carries
<https://github.com/dimitris-c/AudioStreaming/pull/136>, optional mTLS client certificates,
which touches `NetworkSessionDelegate`, `NetworkingClient`, and `AudioPlayer.init` — our
streaming path. It is additive and the provider defaults to `nil`, so our `AudioPlayer()` call
resolves to the same behaviour; taking the timer fix means taking it, and the alternative was a
fork, which the 2026-08-07 entry (#124) already ruled out for the `binaryTarget` shape it
re-opens. Noted so the next unexplained networking regression has a suspect.

**Still not verified against a real crash — in both directions.** The 2026-09-07 entry was
explicit that the abort was read out of the dependency's source rather than observed, and no
`MXCrashDiagnostic` with `_dispatch_source_dispose` was ever found, because
`DiagnosticsService`'s store lives in the on-device container and MetricKit does not deliver in
the simulator. Removing the mitigation inherits that: there is no signal that would tell us if
this regressed. The argument for removing it anyway is that the workaround was never free — it
held a dead player's buffers for a second after every media-services reset, and a one-second
sleep is a fixed guess at a queue hop.

**No test covers this, for the reason the 2026-08-20 volume-ramp entry gives.** `AudioPlayer` is
a concrete type from the dependency with no protocol seam, and `PlaybackEngineAudioStreaming`
has no test target on the mac host — it cannot build there at all. The check that this did not
break anything is the simulator test plan plus the Release and tvOS builds in CI.

**`Package.resolved` was hand-edited in all eight files** (the two workspace copies and six
package copies), because no Swift toolchain was available where the change was made. The pins
are correct — version `1.4.5`, revision `e28a74b7b863…` as `git rev-parse 1.4.5^{commit}`
reports it — but each file's `originHash` still reflects the old dependency declaration, so the
first `swift build`/`xcodebuild` on a real toolchain will rewrite that field. That is a
re-resolution, not a failure; commit the churn when it appears.

## 2026-09-13 (the marketing site heads to Manasquan after summer)

The Labor Day promotion had expired, and the page still described Holmdel as source-only even
after the iPhone and iPad build reached TestFlight and the shared app gained a Mac Catalyst
destination. The seasonal refresh replaces the generic sunset with a CSS-drawn September view
across Manasquan Inlet: Atlantic blue, dune sand, the north jetty and its red channel marker. It
keeps the existing plain-HTML, no-font, no-tracking approach while giving the project a more
specific sense of place.

The availability language is deliberately precise. TestFlight is stated for iPhone and iPad;
Mac Catalyst is called a preview available from source, not a distributed Mac release. The same
distinction appears in visible copy, social metadata, JSON-LD and the FAQ. The social card source
uses the same inlet palette and status language so shares do not preserve the retired Labor Day
campaign.

## 2026-09-12 (playback intent owns asynchronous engine observations)

The TestFlight playback audit exposed four related boundary failures: an output could start
while the controller still said `.loading`, a station switch abandoned the old output before
the new URL resolved, a late engine callback could reverse a listener's pause, and every
engine failure spent the reconnect budget even when its typed error was permanent. The same
review found that a media-services reset automatically rejoined paused audio, contrary to the
listener's intent and Apple's requirement to wait for a new user action.

**Every stream observation now carries the generation passed to `AudioOutput.start`.**
`AudioStatusUpdate` applies the metadata generation contract to buffering, playing, paused,
failure and end-of-stream too. Session-wide interruption, route and media-reset events remain
unscoped. The controller rejects a mismatched generation and also keeps an explicit
`playbackRequested` intent bit, so even an unattributed or unusually late callback cannot
produce audio after Pause. The AudioStreaming adapter captures the generation before its
main-actor hop, and the watch AVPlayer adapter attaches its active generation to observations.

**A new station stops the owned output before resolution begins.** This gives pause,
resolution failure and interruption a truthful ownership model: no previous station can keep
playing behind the next station's loading or failed UI. The loading-pause path also stops an
output whose `start` completed before the first asynchronous status arrived.

**Recovery respects the error and the listener.** Nonretryable stream errors now fail
immediately. A media-services reset rebuilds the engine but emits a dedicated reset event;
the controller parks on a one-tap Resume error and never reactivates audio itself. Stall
ceilings drop from 90 to 30 seconds per attempt, retain the existing three-retry budget, and
end in a named, retryable stall error instead of an unexplained pause. The UI distinguishes
Connecting from Reconnecting.

**The transport and layout describe their real behavior.** Loading controls show a cancel
glyph and announce “Cancel connection”; failures show and announce Retry. The full player is
scrollable, sizes artwork from available height, uses a side-by-side compact landscape layout,
and keeps a vertical scroll fallback for accessibility text sizes. This supersedes the
2026-07-10 decision that a stalled stream should park as `.paused`: making the failure visible
is necessary for a listener to understand the silence and recover it deliberately.

Regression coverage lives in `PlaybackIntentBoundaryTests`; the Playback host suite grew from
187 to 194 tests.

## 2026-09-07 (a media-services reset must stop the player it discards: AudioStreaming's timer `deinit` aborts the process)

`handleMediaServicesReset()` replaced `player` with a fresh `AudioPlayer` and let the old
one go. That is one reachable path to a libdispatch process abort, and it is now closed by
calling `stop()` on the discarded player and holding it alive for a second while
AudioStreaming's own teardown runs.

**The mechanism, read out of the pinned 1.4.4 checkout (`a729ee28`).**
`AudioPlayer.deinit` closes `playerContext.audioPlayingEntry` and nothing else — never
`audioReadingEntry`. A reading entry that goes unclosed takes its `RemoteAudioSource` with
it, and with that the `Retrier` that `handleFailedStreamEvent` arms on every stream error.
`Retrier.internalRetry()` leaves its `DispatchTimerSource` in `.activated` until somebody
calls `cancel()`, and `DispatchTimerSource.deinit` is:

```swift
deinit {
    timer.setEventHandler(handler: nil)
    timer.cancel()
    // balance called of cancel/resume to avoid crashes
    timer.resume()
}
```

That `resume()` is right for a *suspended* source, which is the state a timer that was never
activated is in. For an activated one it is an over-resume, and libdispatch aborts —
`_dispatch_source_dispose`, "BUG IN CLIENT OF LIBDISPATCH". Uncatchable, and invisible to
anything but a crash report.

**Why we are barely exposed, and why it was still worth fixing.** The engine is a
`.singleton` (`Container+Playback.swift`), and every ordinary path — station switch, stop,
`replayCurrentStream()` — goes through `AudioPlayer.play(url:)`/`stop()`, both of which
close the reading entry and cancel the retrier. So exactly one path in this app drops an
`AudioPlayer` outright, and it needs a media-services reset to land while a stream is
mid-retry (a dead station, a timeout) to bite. That is rare. It is also free to close, and
the failure it produces is a hard crash rather than a degraded stream, so the asymmetry
settles it.

**Why `stop()` alone is not enough.** `AudioPlayer.stop()` closes the reading entry on its
own `sourceQueue`, in a block that captures the player weakly. Reassign `player` on the
next line and the discarded one is gone before the block runs; the block finds `nil` and
does nothing — the same crash, one queue hop later. Hence the one-second
`discardedPlayerTeardownGrace` and the `withExtendedLifetime` that spends it. A queue hop
needs microseconds; the second is slack, and it costs one dead player's buffers for that
long, once, after an event that already tore down the audio stack.

Calling `stop()` into a post-reset player is safe: `stopEngine` only calls
`audioEngine.stop()` and `auAudioUnit.stopHardware()`, neither of which throws, and the
delegate callbacks it provokes are dropped by the identity check in
`executeOnMainActor(for:)` — the same check the pre-existing comment relied on.

**Upstream.** <https://github.com/dimitris-c/AudioStreaming/pull/138> makes the balancing
resume conditional on the source actually being suspended, and takes `UnfairLock` around
the check-and-change so `activate()`/`suspend()` from different queues cannot tear the
suspend count (`Retrier` builds its timer with `underlyingQueue: nil`, so that race is
real). If it lands and a release carries it, pin the release in
`Packages/PlaybackEngineAudioStreaming/Package.swift` and this reduces back to a bare
reassignment. **Not a reason to fork** — see the 2026-08-07 entry "evaluate self-hosted
static libogg/libvorbis xcframeworks, then park it" (#124), whose blocker was exactly the
fork-or-explicit-`binaryTarget` shape a fork here would re-open.

**Not verified against a real crash.** The claim here is read out of the dependency's
source, not observed. `DiagnosticsService` does persist `MXDiagnosticPayload` JSON
(`diagnostic_payloads`, `kind = 'diagnostic'`, 30-day retention), so the evidence would be
an `MXCrashDiagnostic` with `_dispatch_source_dispose` in its call stack — but that store
lives in the app container on device, and the simulator's copies are empty because
MetricKit does not deliver there. Worth a look next time the phone is attached.

## 2026-09-06 (the `leaks` report's AudioToolbox bindings are an AVFAudio artifact, not ours)

A simulator memory graph of 0.5.0 (1) reports leaks, and the next person to run
`leaks` will see them too, so here is what they are before someone spends an
afternoon on them.

```
Process 11727: 74 leaks for 4480 total leaked bytes.
```

All 74 are `ListenerBinding` (64 B) and `ParameterListenerBinding` (64 B) from
**AudioToolboxCore**, plus a handful of untyped 32-byte blocks. None are app
code. They are the parameter-tree observer bindings AVFAudio creates when it
bridges a v2 AudioUnit into `AVAudioEngine` via `AUAudioUnitV2Bridge`.

The reason to believe this is fixed setup cost rather than per-playback growth
is that the *total* does not move. Two graphs, two separate process launches —
one idle, one captured mid-stream after several minutes of playback:

| | idle (pid 11727) | streaming (pid 20339) |
|---|---|---|
| `ListenerBinding` total | 184 | 184 |
| `ParameterListenerBinding` total | 58 | 58 |
| of those, reported leaked | 65 | 240 |

Identical totals. What changes is only how many are *reachable*: once the engine
is torn down the owner goes away and the bindings become unreferenced, so the
leak count rises while nothing new is allocated. A leak count that climbs
without the total climbing is a teardown artifact, not an accumulation.

Corroborating that the engine is reused rather than rebuilt per station: the
whole graph holds exactly one `AVAudioEngine`, one `AVAudioUnitEQ`, one
`AVAudioUnitTimePitch`, one `AVAudioMixerNode`, one `AVAudioSession`, and three
`AUAudioUnitV2Bridge`. If `AudioStreamingPlaybackEngine` were leaking engines
per play, that is where it would show first.

The app-owned half of the graph is clean in both captures. Every singleton is
singular — `PlaybackController`, `AudioStreamingPlaybackEngine`, `AudioPlayer`,
`MediaSessionNowPlayingCenter`, `NowPlayingActivityCoordinator`,
`BrowseViewModel`, `SearchViewModel`, `CachingRadioDirectory`,
`StationLaunchRouter`, `SleepTimer`, `LibraryStore`, `SettingsStore`,
`Database`, `Container` — all at count 1. The Factory wiring and the
engine-reuse path are both doing what they claim.

Baseline footprint, so future reports have something to compare against:
**48.8 MB idle** (peak 49.2), **74.9 MB streaming** (peak 106.2). The delta is
live stream state — `AudioEntry`, `RemoteAudioSource`, `MetadataStreamProcessor`,
two `NetworkDataStream` — present in the streaming graph and absent from the
idle one, which is the expected shape. The one 3,456 KB `Malloc Large` region is
the AudioStreaming ring buffer, allocated once.

**One thread left hanging.** `NSKeyValueMethodGetter` counts 34 in the idle
graph and 2,767 in the streaming one, while the actual observer objects stay
flat (`NSKeyValueObservance` 23 in both). Only 221 KB, so not a footprint
problem, but an 81× spread wants an explanation. It is probably not ours: the
app has no dynamic KVC, and the only `NSKeyValueObservation` in the tree is in
`WatchRadioPlaybackEngine`, which is not in this graph. UIKit/SwiftUI animation
machinery is the likely source. This was **not** settled, because the two graphs
are different processes and therefore not a controlled comparison.

Settling it needs a same-process diff, which is what to run next:

```sh
leaks <pid> --outputGraph=A.memgraph     # idle, before playback
# switch stations ~15x, favorite, open/dismiss player, search, background/foreground
leaks <pid> --outputGraph=B.memgraph
leaks B.memgraph --diffFrom=A.memgraph
```

Pass criteria: the singletons above stay at 1, and `ListenerBinding` *total*
stays at 184. If `NSKeyValueMethodGetter` grows again across a controlled diff,
re-run with `MallocStackLogging=1` in the scheme — the graphs behind this entry
carry no backtraces, which is the only reason those untyped 32-byte blocks have
no name.

## 2026-09-06 (watch background audio is `UIBackgroundModes`, not `WKBackgroundModes`)

The archive built, signed, and reached App Store upload validation, which
rejected it:

```
Invalid Info.plist value. The value for the key 'WKBackgroundModes' in bundle
Holmdel.app/Watch/HolmdelWatchApp.app is invalid.
```

`WKBackgroundModes` accepts only watchOS **session** types —
`workout-processing`, `location`, `self-care`, `mindfulness`,
`physical-therapy`, `alarm`. Background audio is not among them. watchOS uses
the same `UIBackgroundModes` key as iOS for that, and the watch app had `audio`
under the wrong one.

The failure mode is the expensive kind: the wrong key builds, installs, and runs
on a device, and is caught only by upload validation. Nothing local disagrees
with it. `WatchRadioPlaybackEngine` would also simply stop on backgrounding with
neither key present, which is a quiet symptom rather than a loud one.

So the fix comes with a check. `ci.yml`'s existing "watch app is embedded"
step now also asserts, against the built bundle, that `WKBackgroundModes` is
absent and that `UIBackgroundModes` contains `audio`. That step already existed
for the same reason — a claim read off the project file turning out not to hold
in a real build — and this is the same shape of mistake one key over.

Reference for the next reader, since the two keys look interchangeable and are
not: `WKBackgroundModes` answers "what kind of extended runtime session does
this app run?", `UIBackgroundModes` answers "what does this app keep doing in
the background?" Audio is the second question on every platform.

## 2026-09-06 (local Xcode work synced forward; 0.5.0; CarPlay's plist surface goes too)

A working tree in the primary checkout had accumulated IDE-only changes on a base
15 commits behind `main`. Committing it as-is would have reverted #190 through
#197 — most concretely its `project.pbxproj` still carried `SKIP_INSTALL = NO`,
which would have reintroduced the Generic Archive bug fixed hours earlier.

So the changes were **ported forward file by file onto `main`** rather than
merged. What made that tractable: of the eight modified files, only
`project.pbxproj` had also changed on `main`. Everything else applied cleanly.

Taken verbatim, because these are generated inside the Xcode IDE and cannot be
reproduced from a command-line build (the `.xcstrings` sync trap in `CLAUDE.md`):

- six `Localizable.xcstrings` catalogs,
- `Packages/Features/SettingsFeature/Package.resolved`,
- `HolmdelApp/Holmdel.xcodeproj/xcshareddata/xcodecloud/manifest.json`.

Reconstructed by hand on top of `main` instead of copied, because the local copy
was 15 commits stale:

- `project.pbxproj` — only `MARKETING_VERSION` 0.4.0 → **0.5.0** and
  `CURRENT_PROJECT_VERSION` back to `1`. A new marketing version restarts build
  numbering, so the bump to `2` from #195 is spent and irrelevant. The local
  file's `../Packages/…` package-path normalization was **not** taken; it is
  cosmetic, and the risk of disturbing workspace resolution for no gain is real.

`Info.plist` was taken from the local copy, with one thing put back: Xcode
rewrites the file alphabetically and **strips XML comments**, which silently ate
the 17-line explanation of why `NSAllowsArbitraryLoads` is the global key rather
than the media-only one. The key itself survived; only the reasoning was lost.
Restored, because that comment is the entire defence against someone "tidying"
the relaxation into `NSAllowsArbitraryLoadsForMedia` and breaking every http
stream. **Anything a plist comment explains is one IDE save away from
disappearing** — worth knowing before relying on one.

The other `Info.plist` delta was kept as Xcode left it: toggling the CarPlay
capability off removed `UISupportsCarPlay` and
`UISupportedInterfaceOrientations~carplay`. That narrows what the entry below
claimed about restoring CarPlay in one key — the scene configuration and
`HolmdelCarPlaySceneDelegate.swift` still stand, so restoring is a small diff, no
longer a one-key one. That entry is annotated rather than rewritten.

Not committed: the two `Holmdel <date> <time>/` directories Organizer writes at
the repo root on export. `.gitignore` now covers them — the pattern is
`Holmdel */`, whose space is load-bearing, since `HolmdelApp/` must stay tracked.

Still open, deliberately: `CHANGELOG.md` has not been cut over to `## [0.5.0]`.
Per `docs/RELEASING.md` that is a release step and the tag comes last; the version
bump here exists to give TestFlight a fresh build-number namespace, not to cut
0.5.0.

## 2026-09-06 (`SKIP_INSTALL = NO` on the watch app made every archive Generic)

Organizer showed the first TestFlight archive as **Generic Xcode Archive** — no
"Distribute App", no upload path, no error explaining why.

`HolmdelWatchApp` had `SKIP_INSTALL = NO` in both configurations. It is also
embedded in the phone app through the `Embed Watch Content` copy phase
(`dstSubfolderSpec = 16`), which is the correct and only place it should land.
`SKIP_INSTALL = NO` *additionally* installs it into the archive's
`Products/Applications/`, so the archive contained two top-level `.app` bundles.
Xcode identifies an iOS App Archive by finding exactly one; with two it cannot
choose, falls back to the generic type, and says nothing about the cause.

Set to `YES` on both watch configurations. The tvOS target keeps `NO` — it is not
in the `Holmdel` scheme, archives standalone, and needs to install its own product.

The embed itself is already load-bearing and already asserted: `ci.yml` fails the
build if `Watch/HolmdelWatchApp.app` is missing from the built `.app` or if its
`WKCompanionAppBundleIdentifier` is wrong. That check is what makes this change
safe to state rather than hope for — if `SKIP_INSTALL = YES` had broken embedding,
CI would go red rather than the watch quietly vanishing from the payload.

Worth noting for the next reader: nothing about the symptom points at the watch
app. "Generic Xcode Archive" reads like a scheme or product-type problem, and the
setting at fault is on a target the archive is not even nominally about.

## 2026-09-06 (CarPlay entitlement removed: it was never granted to the team)

Automatic signing failed on the first TestFlight archive attempt:

```
Entitlement com.apple.developer.carplay-audio not found and could not be
included in profile.
```

`com.apple.developer.carplay-audio` is a **restricted** entitlement. It is not a
capability you enable on an identifier in the portal — Apple grants it per-team
through the CarPlay app request form, after review. Xcode's wording ("this likely
is not a valid entitlement") is misleading: the key is valid, this team simply
does not hold it.

The 2026-07 entry that shipped CarPlay recorded the entitlement as *declared*, and
`docs/ROADMAP.md` moved CarPlay from "blocked on the entitlement" to "shipped" on
that basis. Declaring it in `Holmdel.entitlements` was mistaken for holding it.
Nobody appears to have filed the request, so the gate that entry was waiting on
never actually opened — it was only removed from the roadmap.

Removed the key so the app can be signed and uploaded at all. Everything else
stays:

- `HolmdelCarPlaySceneDelegate.swift` remains in the target.
- The `CPTemplateApplicationSceneSessionRoleApplication` scene configuration
  remains in `Info.plist`.

Without the entitlement none of that is reachable — CarPlay will not offer the app
to a head unit — but leaving it in place means restoring CarPlay is a small diff
once the grant lands, rather than a re-implementation. The cost is dead code in the
binary, which is the cheaper side of the trade.

**Narrowed the same day** — see the 2026-09-06 entry on syncing local Xcode work.
Toggling the CarPlay capability off in the IDE also stripped `UISupportsCarPlay`
and `UISupportedInterfaceOrientations~carplay`, and that removal was kept. This
entry originally said those two keys stayed; they did not.

**This is a user-facing regression from what `README.md` claimed**, so both it and
the roadmap are corrected in the same change rather than left to drift.

## 2026-09-06 (the rest of the glass: a selection that travels, a banner that forms)

The follow-on to the entry below. That one made three menus grow out of their
controls; this applies the same idea to the two remaining places where glass was
being cross-faded rather than moved. Both were found by searching for the pattern
rather than by noticing them: `.contextMenu` turned out to exist in exactly two
places in the tree (both already fixed), so what was left was glass that
*animates*.

**The genre chips are one piece of glass, and the selection moves through it.**
`GenreChips` renders a dozen independent glass buttons, one `.glassProminent` and
the rest `.glass`. Tapping a genre faded the prominent one out and a different one
in. Inside a `GlassEffectContainer`, with a single `glassEffectID` carried by
whichever chip is selected, the same glass identity turns up at a new place in the
grid and the container moves it there instead of drawing a second one.

`spacing: 0` again, and for the reason the transport row established: a container
merges glass within `spacing`, and these chips sit 10 pt apart, so the grid's own
spacing would fuse a row of them into a bar.

The morph needs a curve of its own — `.animation(.smooth(duration: 0.3), value:
selected)`. Without it the glass is simply at the new chip on the next frame, which
is the same nothing the cross-fade was.

The ID is a bare string literal, not the named enum `TransportGlassID` got. It has
one call site: only the selected branch applies it. An identifier that appears once
cannot disagree with itself, and a one-case enum to protect a single literal is
machinery, not safety. It also sidesteps the isolation trap recorded below —
`String`'s `Hashable` conformance comes from the stdlib and is already nonisolated,
so nothing here needs the `nonisolated` keyword despite `SearchFeature` building
with `.defaultIsolation(MainActor.self)`.

**The undo banner materializes instead of sliding.** It entered on
`.move(edge: .bottom).combined(with: .opacity)` — a transition for an opaque panel,
which had a translucent capsule travelling up the screen before settling.
`.glassEffectTransition(.materialize)` inside a container is the glass-native
equivalent: it condenses into its capsule in place, the way the system's own
transient glass does.

Under Reduce Transparency `GlassControlSurface` renders an opaque material and the
transition is inert. That is the right outcome rather than a gap to close — the
setting exists to suppress exactly this pairing of motion and translucency.

**Deliberately not touched.** `StationRow`'s glass play indicator (one shape per
row; a container around a single shape is the wrapper that got `GlassActionCluster`
deleted), and the lone `.glassProminent` buttons in `DirectoryUnavailableView` and
`WelcomeOverlayView`, for the same reason.

**Unseen, again.** CI compiles this and runs the suites; the whole change is once
more an animation nobody has watched. The `spacing: 0` call is the one to check
first — it is the same judgement as the transport row's, made the same way, and
still unverified by eye at the time of writing.

## 2026-09-06 (menus that fly out of the control, not over it)

Three glass menus in the app opened as panels that cross-faded over the button that
summoned them, rather than growing out of it. None of it was a missing effect to
invent — iOS 26 does the morph itself — it was three separate cases of the system not
being told what shape to morph from.

**The transport row is now a `GlassEffectContainer`.** Favorite, play/pause and the
sleep timer each carried their own `.glass` button style and were, as far as the
system was concerned, three unrelated pieces of glass that happened to sit near one
another. Inside a container with `glassEffectID`s from a shared namespace they are one
cluster: they sample the backdrop together, and the sleep timer's duration menu grows
out of a registered shape instead of appearing on top of one.

`spacing: 0`, deliberately, not the row's own `ShoutKitSpacing.medium`. A container
merges glass shapes that fall within `spacing` of each other, and at 16 pt apart that
would fuse a circle, a wide capsule and a capsule into one pill. That is a redesign,
and this change is not one — zero buys the shared rendering context and the morph and
nothing else.

The namespace is declared on `NowPlayingView` but the sleep timer's glass is applied
in `NowPlayingView+SleepTimer.swift`, so `transportGlass` and `TransportGlassID` are
both internal rather than private. `TransportGlassID` is an enum and not three string
literals for the reason a typo in a `glassEffectID` deserves: it fails by silently
doing nothing, in a file that isn't the one you'd be reading.

The ID has to be stable across the `TimelineView` that ticks the running countdown
once a second. It is — it depends on neither the tick date nor whether the timer is
running — and the tick was left as it was rather than restructured around the new
identity.

**`StationCard` and `StationRow` now declare a `.contextMenuPreview` content shape.**
Left to the system the preview is the view's bounds, which is a square-cornered
rectangle. `StationRow`'s background is a 16 pt continuous rounded rectangle and
`StationCard`'s artwork is a 20 pt one, so both squared their corners off for the
duration of the long-press: the menu flew out of a shape that had not been on screen a
moment earlier. The row traces its own background exactly, same radius and same
`.continuous` style, because the preview *is* that background.

The card outsets its shape by `ShoutKitSpacing.small` instead of tracing its bounds.
The caption runs to the leading edge and sits inside the bottom 20 pt of the tile, so
a corner radius drawn on the bounds would have clipped the first glyph of the
subtitle. The outset also leaves the lifted platter a margin, which is what the system
players' poster previews look like.

**Deliberately not touched: the Now Playing overflow menu.** It is a single glass
circle in the title block with no neighbours to cluster with, and a
`GlassEffectContainer` around one shape is a wrapper that does nothing — the same
"public wrapper with no callers" that got `GlassActionCluster` deleted in the
2026-08-24 pass. Its menu already morphs from its own `.glass` button style.

**`TransportGlassID` is `nonisolated`, and has to be.** This package builds with
`.defaultIsolation(MainActor.self)`, which isolates a bare file-scope `enum` to the
main actor *and its `Hashable` conformance with it*. `glassEffectID` takes its ID as
`Hashable & Sendable`, and a main-actor-isolated conformance cannot satisfy a
`Sendable` requirement — all three call sites failed with `[#IsolatedConformances]`.
Worth knowing generally: any type in these six UI packages that exists to be handed
*to* a SwiftUI API as a generic parameter, rather than to be used from the main actor,
wants `nonisolated` on the declaration.

**The draft gate meant CI initially proved nothing about this change.** `ci.yml` skips
the simulator job on draft PRs, and the macOS host job cannot build `DesignSystem` or
anything depending on it — so the first run went green with seven successful checks
without a compiler having seen any of the four changed files. The isolation error above
surfaced only once the PR was marked ready for review. Nothing to fix in the workflow;
the draft gate is deliberate and documented in its own header comment. It is worth
knowing that on a change confined to `DesignSystem` and the feature packages, a green
draft is not evidence the change compiles.

**Still unseen.** CI compiles this and runs the suites; nobody has watched the
animation. Everything above about what the morph looks like is a claim about what the
API is documented to do, not an observation — and the 2026-09-03 entry above is about
two things only a real device showed.

## 2026-09-03 (two things only a real device showed: cropped wordmarks, and the genre strip's empty first frame)

Running the build on hardware, against the live directory, surfaced two things
the simulator's small sample never did.

**Non-square logos were being cropped in half.** `scaledToFill` on a square tile
keeps the middle and discards both ends. Station artwork is frequently a wide
wordmark, so "90,5 the night — Brookdale Public Radio" rendered as "0,5 the n".
The artwork exists on the tile to say which station it is, and filling was
throwing away exactly that. `StationArtworkView` now insets any image whose
aspect ratio is further than 1.35:1 from square, on the same blurred-self
backdrop the low-resolution path already used — the rule generalises from "too
small to fill" to "filling would damage it".

**The genre strip painted empty on every launch.** `SearchViewModel` started at
`[]` and filled in from `directory.genres()`. Every route to that is `async`,
because `CachingRadioDirectory` is an actor — so even an answer already in memory
or on disk arrives a frame late, and Search always flashed an empty strip first.
`Genre.paintTimeDefaults` seeds it with the tags at the top of Radio-Browser's
list by station count, capitalised to match what `RadioBrowserDirectoryClient`
produces so the swap to live data is not a visible reshuffle. They carry no
`stationCount`: they are a paint-time placeholder, not a claim about the
directory.

A failed genre load now *keeps* whatever is on screen rather than clearing to
empty. The old behavior traded a working browse affordance for an error message.
The seeded tags are real, so a genre is still selectable, and a query that cannot
reach the network reports it where the user asked for it. The error is still
recorded. Asserted by `genreStripIsPopulatedBeforeAnyLoad`, which fails if the
seed is ever removed.

## 2026-09-03 (the rename missed the URL scheme, and nothing failed to build)

`Info.plist` registers `holmdel` as the app's URL scheme; `StationLink.appScheme`
still said `shoutkit`. The rename updated the plist and `handoffActivityType` on
the line directly below `appScheme`, and missed the line between them.

Nothing caught it. It compiles either way — the two values never meet at a type
boundary, only at runtime, in the OS. `QuickPlayWidgetPublisher` went on writing
`shoutkit://station?...` into the widget's snapshot, and iOS routes that scheme
to whatever still claims it: nothing, or an old ShoutKit build if one is
installed. `StationLaunchRouter` would have rejected the `holmdel://` links the
system actually delivers. So Home Screen quick-play, Shortcuts, and promo links
were all broken by a rename, and the only way to notice was to tap a widget on a
device.

Found while looking for a way to seed a "recently played" station from the
command line during UX work — not by a test, which is the point.

`.github/scripts/check-url-scheme.sh` now compares the two and fails CI on a
mismatch. It parses the plist with `python3`/`plistlib` rather than PlistBuddy so
it can run on the cheap Linux runner alongside the license-boundary check. This
is the same habit as asserting Pulse links only into Debug and that
`Packages/Playback` resolves no binary artifacts: a check that can fail, for
something that was believed to be true and was not.

## 2026-09-03 (artwork, second pass: stop upscaling tiny logos, and only generate colour where there is none)

The grid from earlier today was the right shape and the wrong finish. Half the
tiles looked out of focus, and that turned out to be this repo's doing rather
than the directory's.

**`ImageIODownsampler` never upscales** — a 128 px station favicon decodes at
128 px. `StationArtworkView` then applied `.resizable().scaledToFill()` and
stretched it across a ~500 px tile. The blur was introduced at render time, one
line away from the careful decode-sizing that exists precisely to avoid this.
Images meaningfully smaller than their tile are now inset at a size they can
hold, over a blurred copy of themselves.

**The backdrop is the artwork, not a generated colour.** The first attempt put a
hue derived from the station name behind every tile, including tiles that had
real artwork. It gave the two KEXP entries — same logo, different bitrate —
clashing green and magenta mats, and put RTL's red on teal. It looked arbitrary
because it was: a colour with no relationship to the image in front of it. A
blurred copy of the image cannot clash with the image. The generated gradient and
monogram survive only for stations with *no* artwork at all, which is the one
case with nothing to harmonise against and a real problem to solve — a directory
of a few thousand community stations otherwise renders as the same grey glyph
repeated. `ArtworkPlaceholder` hashes with FNV-1a rather than `Hashable`, since
Swift seeds `Hasher` per process and a generated identity that changed colour
every launch would be worse than no identity.

**A layout trap worth recording.** Making the artwork `Image` the root of
`StationArtworkView` let it drive layout, and the tiles grew past the grid's
padding to the screen edges — because `scaledToFill` deliberately returns a size
larger than the one proposed to it. The base has to be something that accepts the
proposal exactly (`Color.clear`, or a `Shape`), with the image in an `.overlay`
that the base bounds. The original code had this right by accident of using
`shape.fill()` as its base; it broke the moment that was removed.

Also: bitrate left the poster caption. It only ever appeared when a station
reported no listeners, so the grid read "Eclectic / Indie · 160 kbps" — for
choosing what to play, the encoder setting is not the fact worth the one line a
poster caption has.

Now Playing gained a second `Spacer`, above the artwork as well as below it. With
one, everything piled against the top of the sheet and left a tall void in the
middle — most visible on a station with no track line, which is most live radio.

**"Popular Stations" only appears when there is something to separate it from.**
A section header exists to divide sections; when Recently Played is absent —
every fresh install, and anyone who has cleared it — it was the only one, so it
labelled the entire screen directly under a large title that had already named
it. Three bold lines before the first station. The large title stays: it matches
the tab, which is what Music, Podcasts and News all do, and it is both the
pane's accessibility heading and what drives the inline-title collapse and the
scroll-edge effect.

Not touched, deliberately: `HeroArtworkView`'s glass frame around the hero
artwork, which reads as a picture frame and is the next thing worth removing.
Another session was editing that file at the time.


## 2026-09-03 (UX pass: one poster grid on Listen Now, a wide play/pause, and the mini-player heart removed)

A deliberate look at the three main panes against the HIG, with no attachment to
what was there. Four changes, each with something it costs.

**Listen Now is one poster grid instead of a carousel plus a row list.** The
2026-08-13 entry deleted the Browse tab because it showed the same `topStations`
fetch twice; what replaced it still showed that fetch as two shapes — ten poster
cards in a horizontal carousel, then the remaining stations as 56 pt-thumbnail
rows underneath. Disjoint slices, so nothing appeared twice, and that is exactly
what made it hard to read: two presentations of one list, where the split point
was an implementation detail (`carouselLimit = 10`) that nothing on screen
explained. The grid gives every station the poster the top ten had to themselves.
What this gives up is the carousel's ability to imply ranking by position — a
grid reads as a set, not an order. That seems the right trade for a "popular
right now" list nobody treats as a leaderboard. `StationCarousel` stays in
`DesignSystem` as SDK surface; it is simply no longer used by this app.

**`StationCard` and `StationArtworkView` grew a flexible width.** A grid tile's
width belongs to the grid, not the tile. The wrinkle is decode size: artwork is
decoded to an explicit pixel size so the thumbnail cache has a stable key, and an
adaptive grid's cell width isn't known until layout. So flexible tiles decode at
a fixed `posterDecodeSize` (240 pt) sized to the *widest* cell layout produces —
downscaled at worst, never upscaled, and one cache key across every device.
`prefetchStationArtwork` had `listPixelSize` hard-coded and now takes the size,
because a prefetch at the wrong size is worse than none: it warms an entry
nothing reads and the tile decodes again anyway.

**The play/pause control is a wide capsule.** A circle sized for one glyph spends
its width on the gaps beside it. Letting the primary control take the row between
its two satellites roughly doubles the target on the most-pressed thing on the
screen while favorite and sleep timer keep their 44 pt. It also matches what the
current system players do, so it reads as primary without being the biggest
circle on screen.

**The mini-player lost its heart.** It put a 44 pt target for a rarely-urgent
action beside the one control people reach for constantly, in an accessory only
as tall as a row, and duplicated a heart that is one tap away in Now Playing.
Favoriting is now Now Playing plus each station's context menu — and the poster
tiles carry a favorited badge on the artwork, so the state is still visible where
the rows used to show it. The cost is real: favoriting from the mini-player was
one tap and is now two. Accepted, because it is not an action taken mid-song at
speed, and the bar it was crowding is.

**Favorites drops from four stacked lists to three and a drill-in.** Recently
Heard was an unbounded list of every track ever seen, sitting below three bounded
sections — so the pane's length grew with install age and buried what was above
it. Top Tracks is the summary of that same data; the raw history moved behind a
row into `RecentlyHeardListView`. Nothing was deleted.

`NowPlayingView` crossed `type_body_length` doing this and was split along the
sleep-timer seam (`NowPlayingView+SleepTimer.swift`) rather than given a
`swiftlint:disable`, per `CONTRIBUTING.md`. That forced `sleepTimer` and
`sleepTimerButton` to internal, since `private` doesn't cross files.

Verified by building and driving the app in the simulator — grid, mini-player,
Now Playing and Favorites each screenshotted — not by reading the diff.


## 2026-09-02 (Bluetooth artwork, twice more: `.background` is the wrong tier for it, and the station-switch carve-out was the last hole)

Reported from a Tesla again — neither per-track album art nor the station's own artwork resolving
over Bluetooth. Two causes: one a regression introduced since the 2026-08-06 fix, one the last
remaining case of the gap 2026-08-16 closed most of.

**#173 moved now-playing artwork onto `networkServiceType = .background`.** That entry (2026-08-13)
is right about the problem it set out to solve: nothing in this repo can raise the audio stream's
priority, because AudioStreaming owns that `URLSession`, so the only lever is to lower artwork's.
What it missed is that it swept four different kinds of artwork into one session. A row thumbnail
on `.background` arrives late and is re-requested the next time the row is looked at; that is the
case the reasoning was written for and it still holds. The now-playing image is not that case.
`.background` is documented as traffic the user is not actively waiting for, and it is the tier the
system defers first when something else is moving bytes — which in this app is always true, because
the stream never goes idle. Worse, `MediaSessionNowPlayingCenter` deliberately **refuses to
advertise artwork whose bytes it does not hold**, so on this path a deferred fetch is not a late
image, it is no image for the entire track. The 2026-08-06 fix's central invariant was routed
through the one session guaranteed to starve it.

`URLSessionHTTPTransport.nowPlayingArtwork` is a third tier, for the single image a *system*
surface is blocked on: `NowPlayingCenter`, `MediaSessionNowPlayingCenter`, and
`NowPlayingActivityCoordinator`. It sets `.default` — not `.responsiveData`, which is the pre-#173
setting and is not being restored. One ~60 KB image per track does not need to contend with the
stream for front-of-queue; it needs to not be in the deferrable tier. `.default` is the ordinary
priority in between. The DesignSystem loaders stay on `.artwork`/`.background`, where #173's
argument is untouched, and prefetch stays on `.speculative`. Both new-tier sessions are built from
`URLSessionConfiguration.default`, so they share `URLCache.shared` and art already fetched for an
in-app surface is served from cache rather than downloaded twice.

**The station switch no longer skips the residency check — reversing the carve-out 2026-08-16
deliberately preserved.** That entry fixed the same-station case and explicitly kept "a genuine
switch still presents immediately (unchanged, still tested)", inherited from 2026-08-06. The
trouble is which paths are a switch. `isSameStation` compares against `presentedStationID`, which
is `nil` until something has been presented — so a **cold start is a station switch**, and the very
first artwork of every session took the carve-out and was advertised unfetched. That is the "even
the station artwork is wrong" half of this report, and it is also the exact symptom 2026-08-06
opened with: the car still showing whatever had played in Apple Music before launch.

The carve-out's rationale was that a switch interrupts the surface anyway, so there is nothing to
gain by delaying the new identity behind a fetch. That reads as a cost-free simplification and
isn't: a switch is precisely where the car is *most* likely to be holding a foreign cover, so
spending its one request on an unready URL is where it hurts most. Against that, the cost of
holding is an extra identity change on an event that is rare and user-initiated — it does not touch
the one-change-per-track budget this policy exists to keep. `.resolving` was folded into the same
gate for the same reason; it had been presenting `held ?? stationArtworkURL` eagerly. `decide` is
now a single path: compute the target, present it if it is already advertised or servable without a
fetch, otherwise hold with whatever is worth holding — possibly nothing — and fetch.

**Verified on-device on 2026-09-02** — a Tesla, over Bluetooth, on a commute, with a debug build
of this branch. That is the first confirmation across three attempts at this bug: 2026-08-06 and
2026-08-16 both shipped marked "unverified", and both were wrong in ways no test here could
observe. Recording the confirmation is the point of this paragraph — a fix for an AVRCP bug is a
hypothesis until a car says otherwise, and this repo has now twice mistaken a green unit suite for
one. The suite pins `decide`'s shape exactly and was green through all three attempts, because
every actual failure was in what surrounded it: which session the fetch used, and which paths were
exempted from the residency check.

**A third fix went in on the same report, before that drive: a failed fetch was a life sentence.**
`unavailableArtwork` was a flat `Set<URL>`, and `clear()` — a full stop — was the only thing that
emptied it. So a single miss during a tunnel or a dead cell marked that URL unavailable for the
rest of the session: the policy kept treating it as advertisable (correctly — a URL we cannot
download must not pin the previous track's cover), but `fetchArtworkIfNeeded` refused to try it
again, so the bytes never arrived and a station whose art missed once showed nothing for the whole
drive. Replaced with `[URL: ArtworkFailure]` carrying an attempt count and a `ContinuousClock`
timestamp, and `NowPlayingArtworkRetryPolicy` — pure and host-testable, like
`NowPlayingArtworkPolicy`, for the same reason: `MediaSessionNowPlayingCenter` is behind
`canImport(NowPlaying)` and the host suite cannot reach it at all. Five attempts at 5s/15s/45s/120s
still retries after a several-minute dead zone while bounding a genuinely dead URL (a 404 on a
delisted favicon) to five fetches per session rather than one per track boundary forever.
`ContinuousClock` rather than a wall clock so device sleep and a time-zone change mid-drive don't
re-arm a retry.

Recovery needed one more thing. The framework latches whatever it resolved for a content id and
never re-pulls it, which is why `AppliedContent` deliberately excludes artwork residency — but that
reasoning assumed a *successful* resolution. What it latched for a failed URL is a failure, so
bytes arriving later under the same id would change nothing on screen. `recoveredArtwork` tracks
URLs that failed before they succeeded and appends `#r` to their content id, making the flip new
content. A URL recovers at most once, so the id is stable afterwards.

The artwork machinery moved to `MediaSessionNowPlayingCenter+Artwork.swift` on the way: the main
file was at 359 of `file_length`'s 400 and this pushed it over. Split along the seam the class
already had — the identity decision on one side, the bytes behind it on the other — per the house
remedy in `CLAUDE.md` rather than a `swiftlint:disable`.

## 2026-08-29 (returning the ingest `Task` instead of raising a poll timeout again)

`DiagnosticsServiceTests.collectionStartsWhenFlagAndOptInEnabled` reddened `main` — it polled
for `payloadStore` side effects with a 5s budget and needed 33.6s under CI contention. That was
the second time this test flaked on the same helper: #115 had already raised the budget from 1s
to 5s. Raising it a third time was the obvious move and is the one rejected here, because the
number was never the problem. The full `Persistence` suite takes 35-45s under an 8-way loaded
host, so any budget scaled to "how long CI feels like taking" is a guess that gets re-guessed
on the next slow runner.

**`ingest` now returns its persist `Task` (`@discardableResult`, so it stays fire-and-forget for
the two MetricKit call sites), and the test awaits `.value`.** The wait is now causal rather
than temporal: there is no timeout to tune and no scheduler race to lose. This is a deliberate
widening of an internal API for testability — `ingest` is not `public`, so the MIT surface is
unchanged.

**The two negative tests got stronger, not just faster.** They asserted the payload store was
empty *synchronously*, which would also have held if a task had been spawned and merely hadn't
run yet — a latent false pass that could never have caught a regression letting collection
through while the flag was off. They now assert `ingest` returns `nil`, i.e. that no work was
scheduled at all.

`waitUntil` survives for `refreshesSubscriptionWhenFeatureFlagChanges` only, and its timeout
dropped 60s → 10s. There is no way to await an `Observations` hop directly, and driving it by
calling `refreshSubscription()` by hand would assert nothing — that the observation is wired up
at all is the whole point of that test. Its wait is an in-process hop with no I/O, so 10s is
generous for what remains.

Verified rather than assumed: the full 83-test suite passed 3× under 8-way CPU load (the
original failure mode), `swiftlint --strict` is clean on both files, and `Persistence` builds
for `iOS Simulator` — the only configuration that compiles the `MXMetricManagerSubscriber`
extension where the returned task is discarded.

## 2026-08-24 (splitting the app name from the SDK name: Holmdel app, ShoutKit library)

Renamed the distributed app from ShoutKit to **Holmdel**, while `Packages/` — the SDK layer
(`RadioDirectory`, `Playback`, `PlaybackEngineAudioStreaming`, `Persistence`, `DesignSystem`,
`FeatureFlags`, `ImageIODownsample`, plus the GPL feature packages) — keeps the **ShoutKit**
name. Considered several app names (Aircheck, Skywave, Holmdel among them); Aircheck had a real
collision with NetScout's established "AirCheck" Wi-Fi tester product line, while "Holmdel" (a
nod to the Bell Labs Holmdel site and its Horn Antenna) had no App Store or trademark collision
found. Done pre-1.0/TestFlight-only, before any public App Store listing exists under the old
identity, which is the cheapest point to change a bundle ID.

**What changed**: `ShoutKit.xcworkspace` → `Holmdel.xcworkspace`, `ShoutKitApp/` →
`HolmdelApp/`, every app/widget/watch/tv target and scheme, `com.cascadiacollections.shoutkit` →
`com.cascadiacollections.holmdel` (bundle IDs, the shared app group, the Handoff activity type,
internal dispatch-queue labels), the `holmdel://` deep-link scheme, and the
`RadioBrowserDirectoryClient` User-Agent the app passes (`Holmdel/0.1`, overriding the SDK's own
generic `ShoutKit/0.1` default — see `RadioBrowserDirectoryClient.defaultUserAgent`). `TRADEMARK.md`
now reserves both names separately. See `docs/RELEASING.md` and `CONTRIBUTING.md` for the
updated paths.

**What deliberately did not change**: every package-level `ShoutKit`-prefixed symbol
(`ShoutKitTheme`, `shoutKitAccent`/`shoutKitSpotlight`/etc. in `DesignSystem`,
`ShoutKitModelContainer` in `Persistence`, `ShoutKitSpacing`/`ShoutKitRadius`/`ShoutKitLayout`) —
those are the SDK's own brand and are unrelated to the app's identity.

**Landmine for future agents editing `project.pbxproj` by hand**: a mechanical text substitution
(`ShoutKit` → `Holmdel`) across the project file is *not* safe on its own whenever a renamed
folder's new name diverges from what the substitution would produce. The app's main source
folder was renamed `ShoutKitApp` → `Holmdel` (dropping "App"), not the `HolmdelApp` a blind
substitution implies — so every `PBXGroup.path`, `CODE_SIGN_ENTITLEMENTS`, and `INFOPLIST_FILE`
build setting pointing into that folder silently carried the wrong (`HolmdelApp/…`) prefix after
substitution, and each surfaced only as a distinct build failure (missing entitlements file,
then a missing `Info.plist`) rather than all at once. A renamed `PBXFileReference.path` that no
longer matches its new filename is the same failure mode one level down. The fix each time was
mechanical once found — grep the pbxproj for the specific stale path and correct it — but finding
it needed an actual `xcodebuild` run per fix; `-list`-only or comment-text checks would have
missed it.

## 2026-08-20 (fading a rejoin in, instead of trying to buffer around it)

Reported as a Siri/TTS interruption "clipping forward" after it ends. Live radio has no
position to lose, so this was never a buffering gap in the sense the report implied — confirmed
by reading `PlaybackController+Interruptions.swift` and `+Recovery.swift`: every resume, from an
interruption or otherwise, is a fresh `startPlayback(of:isReconnect: true)` that rejoins the
stream at whatever the live edge currently is. `DECISIONS.md` had already declined tuning
`AVAudioSession.setPreferredIOBufferDuration` (left open, 2026-08-03 entry) and
`AVPlayerItem.preferredForwardBufferDuration` (declined outright) for unrelated reasons, and
neither would have changed this: a bigger client-side buffer only helps when replaying stored
audio across a gap, and a rejoin never does that — it always jumps to "now."

So the real defect wasn't a missing buffer, it was the audible discontinuity itself: a rejoin's
first decoded frames land at full volume, reading as a click or a jump-cut. Considered adding a
genuine DVR-style delay buffer to `Playback` so a listener could catch up across an
interruption — rejected as disproportionate: it adds latency for every listener, on every
station, to soften a comparatively rare event, and would need plumbing through both
`AudioStreamingPlaybackEngine` and any future `AudioOutput` conformer.

Fixed at the smaller, safer layer instead: `AudioStreamingPlaybackEngine` now zeroes
`AudioPlayer.volume` before every `start`/`resume`/`replayCurrentStream` (`silenceForUpcomingPlayback()`)
and ramps it back to full over 350ms once the engine actually reports `.playing`
(`fadeInVolume()`), in the new `AudioStreamingPlaybackEngine+VolumeRamp.swift` split (the
400-line `file_length` limit was already at its ceiling). The resume watchdog in
`+Recovery.swift` was left untouched — at `resumeWatchdogTimeout: .seconds(2)` it's already
about as tight as it can go without risking false-positive teardowns on a slower rejoin, so
there was nothing safe to tighten there.

Not verified on-device: this environment has no Mac host or simulator, so `swift test` and
`xcodebuild` could not run. `AudioPlayer` is a concrete type from the `AudioStreaming` package
with no test seam, matching the rest of this file having no dedicated
`PlaybackEngineAudioStreaming` test target — the ramp logic was checked by reading, not by a
suite. Revisit if the fade is audible as a fade rather than invisible, or if it doesn't fully
mask the artifact in practice.

## 2026-08-20 (Top Tracks: most-played local history, with cover art)

Added a "Top Tracks" report to the Library tab — most-played (title, artist) pairs over a
week/month/all-time window, with cover art where a lookup found any. This was scoped first as
a feasibility study (see the exploratory pass earlier the same day): the metadata parsing and
per-track artwork lookup already existed end-to-end; the gap was persistence.

**Aggregation is a pure function over `[RecentlyHeardTrack]`, not a new SwiftData query
method.** `LibraryView` already holds every recently-heard row via `@Query`; grouping that
array by `(title, artist)` in `TopTracksAggregator.aggregate(_:timeframe:limit:now:)` means the
report recomputes for free whenever the underlying table changes, with no separate fetch/cache
to keep in sync. `now:` is an injected parameter (not `.now` inline) purely so tests are
deterministic against a fixed clock — the existing `heardAt` fields already carry real
`Date`s.

**Matching requires both a title and an artist.** ICY metadata sometimes carries only one
(`logRecentlyHeardTrack` already accepts `title != nil || artist != nil`), but a one-sided
value can't be matched against a later play with any confidence, so those rows are counted in
Recently Heard but excluded from Top Tracks. Matching is case-insensitive (`"SONG"` and
`"Song"` collapse) since ICY sources aren't consistent about casing across pushes.

**`RecentlyHeardTrack` gained `artworkURLString`, alongside the existing `appleMusicURLString`
field — an additive, default-`nil` column, the same lightweight-migration shape as
`FavoriteStation.sortIndex` and `RecentStation.playCount`.** Getting it populated required
threading `artworkURL` through `HeardTrack` (`Playback`) — previously it carried only
`appleMusicURL`, because nothing downstream needed the art URL until now. The album-art lookup
itself needed no change: `AlbumArtLookup`/`trackResourcesProvider` already resolve it per
track, per the 2026-07-09 "album art discovery" decision; this only widens the pipe carrying
the result down to the persistence callback, and it stays in `AppDependencies+Callbacks.swift`
— `Playback` still has no DesignSystem/iTunes dependency.

**`recentlyHeardLimit` raised from 250 to 1000.** A global 250-row cap across every station was
too shallow to answer "most played this week/month" once a listener had more than a handful of
repeats — the window could roll off a real repeat before a second play ever landed inside it.
Rows are small (two strings, two optional URL strings, a date), so 4x the retention is cheap;
this is still a rolling cap, not unbounded history, matching the existing trim-on-write
behavior in `LibraryStore+RecentlyHeard.swift`.

**Historical artwork is never re-fetched at report time.** Some earlier designs for this
considered re-querying `AlbumArtLookup` live when rendering the report, to backfill art for
rows logged before this change (which have `artworkURLString == nil`). Rejected: it would
re-hit the iTunes API for old tracks whose in-memory lookup cache has long since reset, is pure
added latency on a report screen, and duplicates a job `AlbumArtLookup` already does at
listen-time. Old rows simply show the placeholder from `StationArtworkView`; only plays logged
after this change carry art.

## 2026-08-16 (the Tesla artwork race the 2026-08-06 fix left open)

Reported from a Tesla again: album art shows as a broken/undefined image specifically after
the first track's ICY metadata arrives, on a fresh stream start. The 2026-08-06 entry flagged
its own fix as "unverified on-device" and asked to revisit if that proved insufficient — this
is that signal, and it's a real gap in `NowPlayingArtworkPolicy.decide`, not a new class of bug.

The `.resolved` branch used `guard let held` to decide whether it was safe to skip the
"is `target` resident yet" check, on the theory that `held == nil` only happens on a genuine
station switch — where advertising immediately, unfetched, is the documented, tested trade-off
("a station switch has nothing worth holding on to"). But `held` is also `nil` whenever the
*same* station simply has no artwork of its own: nothing was ever advertised for it, so there
is nothing to hold, even though `isSameStation` is true. In that shape — no station favicon,
first track's own album art resolves before its bytes are fetched — the guard read "nothing
held" as "safe to skip the residency check" and advertised the still-unfetched track artwork
immediately. AVRCP then got a track-changed notification for an identity with nothing behind
it, which is exactly the failure mode the 2026-08-06 fix existed to prevent, just reached by a
different door.

Fixed by branching on `isSameStation` directly instead of inferring it from `held`'s
nullability: a genuine switch still presents immediately (unchanged, still tested), but a
same-station push with `held == nil` now holds — the interim state is "nothing", not the
unready target — until `target` lands in `readyArtworkURLs`. That required widening
`Decision.hold`'s `current` from `URL` to `URL?`; `MediaSessionNowPlayingCenter.apply(_:)`
needed no change, since it already assigns straight into a `URL?`.

Still unverified on a real Tesla — this repo has no way to test AVRCP directly — but the new
`resolvedFirstTrackArtOnAStationWithNoArtworkOfItsOwnHoldsUntilFetched` and
`…IsPresentedOnceItsBytesAreResident` cases in `NowPlayingArtworkPolicyTests` pin the exact
shape down at the unit level, and every pre-existing case in that file (including the
station-switch one) still holds.

## 2026-08-15 (closing three gaps left open by the MIT API-surface review)

Follow-ups to #177/#178, from a second pass over the reusable packages' public surface.

**`Persistence`'s Factory pin was `from: "3.3.2"`, not `exact:`, unlike every other manifest
that depends on it.** `Container` extensions are public API for four packages, so an adopter
resolving a newer Factory than the app expects is a build break at their end, not a routine
bump — the whole point of pinning `exact` elsewhere. Fixed to match; the dependabot `factory`
group already spans all of them, so this stops being the one manifest it can silently drift on.

**`PreferredStations` (KEXP, literal streamguys URLs) stays in `RadioDirectory`, deliberately.**
An audit read its presence there as an editorial choice leaking into a general-purpose
directory package's public API, and it is — but relocating it turned out not to be the quick
fix it looked like. `PreviewRadioDirectory.sampleStations` (a production DI default, not a
test fixture — see the 2026-08-15 entry above) references `PreferredStations.kexpHighBandwidth`
directly, and the three app targets that also use it (iOS, watchOS, tvOS, plus the shortcut
provider) share no SwiftPM module besides `Persistence`, `Playback`, and `RadioDirectory` — the
first two fit this data worse than `RadioDirectory` does. Moving it would mean either a new
package (app-target `project.pbxproj` surgery that CLAUDE.md warns can silently fail to link)
or threading it through one of the two above. Neither is a small change, so it stays, now with
a doc comment on the type itself explaining why an adopter has no reason to touch it — the
existing `PreferredRadioDirectory`/`BundledRadioDirectory` initializers already refuse to
default to it for the same reason.

**`RadioDirectoryProviding.station(id:)`'s default implementation silently returns `nil`.**
Same shape as the `AudioOutput.streamGeneration` trap documented in #177: a directory that
doesn't implement the optional lookup compiles cleanly, and the failure — a station saved by
an App Intent or widget failing to rehydrate — is indistinguishable from a legitimate "not
found," with nothing at the call site to signal which. The requirement itself already had a
doc comment; the default now has a `Warning:` telling an implementer to override rather than
inherit it.

Verified: `swift test --disable-xctest` in `RadioDirectory` (34/34, including
`preferredSearchFindsKEXP`, unaffected by the doc-only change) and in `Persistence`;
`swiftlint --strict` clean.

## 2026-08-15 (Spatial Audio is compiled out on tvOS rather than stubbed at runtime)

`ShoutKitTVApp` had not built since #175. `AudioStreamingPlaybackEngine+SpatialAudio.swift`
imports `CoreMotion`, which does not exist on tvOS, and
`PlaybackEngineAudioStreaming/Package.swift` declares `.tvOS(.v26)` — so the tvOS build failed
inside the package, before it ever reached the app target. The break survived four days on
`main` because `release-checks` runs only on pushes, so the tvOS job reports *after* a merge,
on the branch that ships. #177 applied the same fix to the docs job by adding a `pull_request`
trigger; the release jobs still need it.

Gated on `canImport(CoreMotion)`, not `!os(tvOS)`. The capability the feature actually needs is
`CMHeadphoneMotionManager`, and the import is what fails to resolve; naming the platform would
restate a consequence and quietly go wrong the next time a platform is added to the manifest.

Compiled out rather than stubbed, because `RadioPlaybackEngine` already defaults
`supportsSpatialAudio` to `false` and `setSpatialAudioEnabled(_:)` to a no-op
(`RadioPlaybackEngine.swift`). Omitting both overrides means the protocol default applies and
`SettingsFeature`, which keys its row off `supportsSpatialAudio`, hides the control instead of
offering one that does nothing — the degradation contract that file's own doc comment
describes. The one member that needed a cross-platform declaration is
`reattachSpatialAudioIfNeeded()`, called unconditionally from `handleMediaServicesReset()`; it
gets a no-op `#else` sibling so the reset path carries no `#if` of its own.

`spatialAudioNode` and `isSpatialAudioEnabled` stay ungated — `AVAudioEnvironmentNode` exists on
tvOS, and two unread stored properties are cheaper than two more conditionals.

Verified by building `ShoutKitTVApp` for `generic/platform=tvOS Simulator` (was failing, now
succeeds) and `ShoutKit` for iOS (unchanged), plus `swiftlint --strict`.

## 2026-08-15 (the MIT packages stop speaking as ShoutKit, and the "fixtures" turn out to be production)

Continuing the API-surface review. Three app-identity leaks in `RadioDirectory` were worth
fixing because they are wrong *for this app too*, not merely impolite to a hypothetical adopter.

`User-Agent` was hardcoded `"ShoutKit/0.1"` in both clients, three lines below a doc comment
citing Radio-Browser's etiquette rule about sending a descriptive agent. Radio-Browser is
volunteer-run and rate-limits by agent, so every adopter would have been sharing one budget
under our name. Now a `userAgent:` initializer parameter defaulting to
`RadioBrowserDirectoryClient.defaultUserAgent`, with the old value as that default so nothing
changes for the app.

`RadioDirectoryError.missingAPIKey` rendered, through `LocalizedError.errorDescription`, as
"Add SHOUTCAST_DEV_KEY to Secrets.xcconfig to fetch live stations." That is a build instruction
on an end user's screen — a defect in the shipping app, not a reusability concern. Now "Live
stations are unavailable right now."; the build-time cause moved to the case's doc comment. The
catalog key was swapped by hand, since command-line builds don't sync `.xcstrings`.

`PreferredStations.all` — KEXP 90.3, with literal streamguys URLs — was the *default argument*
of `PreferredRadioDirectory.init` and `BundledRadioDirectory.init`, so an editorial choice
arrived silently with the type. The defaults are gone; the four production call sites (iOS,
watch, tvOS, and the shortcut provider) now pass `PreferredStations.all` explicitly, which also
makes the curation greppable instead of implicit.

`RadioDirectoryError` moved to its own file. It was defined at line 208 of
`ShoutcastDirectoryClient.swift` — the package's entire error vocabulary, since all eight
`RadioDirectoryProviding` requirements are `throws(RadioDirectoryError)`, living inside one of
the two clients that raise it. That also took the file from 431 back to 355 lines.

**What was investigated and deliberately not done:** an audit recommended extracting
`PreviewRadioDirectory`, `BundledRadioDirectory`, `NoopDiagnosticsService`,
`InMemoryDiagnosticsPayloadStore`, and `UnavailableDirectoryDiscoveryCache` into `*TestSupport`
products, on the reading that they are fixtures inflating the public surface. They are not.
Every one is a production DI default or null object: `Container+RadioDirectory.swift` resolves
`PreviewRadioDirectory` for `.onPreview`/`.onTest` and `UnavailableDirectoryDiscoveryCache` as
the base `directoryDiscoveryCache`; `Container+Diagnostics.swift` defaults to
`NoopDiagnosticsService`; `AppDependencies+Factories.swift` uses
`InMemoryDiagnosticsPayloadStore` in production. Extracting them would break the zero-config
container defaults and make `RadioDirectory` depend on its own test-support product. Recorded
here so the suggestion isn't re-litigated from the same premise.

## 2026-08-15 (ImageIODownsample is MIT, and the MIT/GPL boundary is now a CI check)

An API-surface review of the six MIT packages turned up a licensing hole that had been reasoned
about and then not enforced. `Packages/ImageIODownsample` carried no per-package `LICENSE`, so by
the rule in README.md it inherited GPL-3.0 from the root — and `site/api/index.html` said so
explicitly, listing it among the GPL packages excluded from the documented SDK surface. But
`Packages/Playback` (`NowPlayingCenter.swift`, `MediaSessionNowPlayingCenter.swift`) and
`Packages/DesignSystem` (`ImageDownsampler.swift`) both link and import it, and
`PlaybackEngineAudioStreaming` inherits it through `Playback`. The root `LICENSE` is plain GPL-3.0
with no linking exception, so three of the six "MIT" packages were not actually distributable
under MIT.

Relicensed `ImageIODownsample` MIT rather than extracting the two call sites. It is 56 lines in one
file, an original wrapper over `CGImageSourceCreateThumbnailAtIndex` with no third-party lineage,
and it is a leaf module with no dependencies of its own — exactly the kind of thing the MIT tier
exists for. Extracting it would have meant duplicating the same ImageIO call in two packages to
preserve a boundary that had no reason to be GPL in the first place. The GPL consumer
(`Packages/LiveActivity`) is unaffected: GPL-3.0 code may link MIT code.

The more durable half is `.github/scripts/check-license-boundary.sh`, wired into CI as its own
`license-boundary` job. It walks every `Package.swift`, treats "has a per-package `LICENSE`" as the
definition of MIT (the same rule README.md states), and fails if an MIT package declares a
`.package(path:)` dependency on one without. Runs on `ubuntu-latest` — it is pure shell over the
manifests and needs no toolchain, so it doesn't consume an `xcode-27` slot.

Written to fail first: with `ImageIODownsample`'s `LICENSE` removed the script reports both real
violations and exits 1, and an earlier revision of it that silently passed the known-bad tree (a
greedy `sed` capture that dropped every extracted path) was caught precisely because that negative
case was run. Same instinct as the existing CI assertions that Pulse links only into Debug and that
`Packages/Playback` resolves no binary artifacts: prefer a check that can fail over a claim in a
comment.

## 2026-08-14 (Spatial Audio is a stereo virtualization effect, not object-based audio, and lives behind an opt-in toggle)

Asked to "support Apple hardware capabilities as a feature sell," specifically spatial audio. The
honest starting point: ShoutKit's binary input is a plain stereo/mono ICY radio stream with no
channel or object separation, so real object-based spatial audio (Dolby Atmos-style) has nothing
to render — there is no per-object metadata in the source to spatialize, and none can be
synthesized after the fact. What Apple itself does for non-Atmos stereo content elsewhere in the
OS is a virtualization effect instead: HRTF binaural rendering over headphones, with the
soundstage held fixed in space as the listener's head turns. That's the achievable, honest version
of this feature, and it's what shipped — presented to the user as exactly that (see the Settings
footer copy), not as "real" spatial audio.

Implementation follows the equalizer's precedent (2026-08-05) for inserting a custom node into
AudioStreaming's `AVAudioEngine` graph via `AudioPlayer.attach(node:)`: an `AVAudioEnvironmentNode`
with `outputType = .headphones`, driven by `CMHeadphoneMotionManager` head tracking
(`AudioStreamingPlaybackEngine+SpatialAudio.swift`). One wrinkle `attachEqualizer()` didn't have:
`attach(node:)` inserts the node into AudioStreaming's internal chain without exposing the
upstream node, so there's no reachable `AVAudioMixingDestination` to position the *source* at a
fixed offset the usual way. The environment node's own `listenerPosition` is moved instead — the
node's only property that's actually ours to set — giving head rotation something to pan around
without needing that reference. Reattachment after a media-services reset mirrors
`reattachEqualizerIfNeeded()` exactly, for the same reason: the reset kills the whole engine this
node lives in.

Gated behind `RadioPlaybackEngine.supportsSpatialAudio` (defaults `false`, same shape as
`supportsEqualizer`) rather than a `FeatureFlags`-catalog entry: this isn't a staged internal
rollout, it's a capability that's only real on an `AVAudioEngine`-backed engine with
`CMHeadphoneMotionManager` support (iOS; not the watch's `AVPlayer` engine, not
`StubRadioPlaybackEngine`), so the same "degrade automatically, don't expose a dead control"
contract applies. The persisted preference (`SettingsStore.isSpatialAudioEnabled`, opt-in, default
off) lives next to `equalizerPresetRawValue` for the same reason that one does: `Persistence`
doesn't depend on `Playback`, so the store never touches `RadioPlaybackEngine` itself, only a
plain `Bool`.

## 2026-08-13 (API docs are DocC, not Doxygen, and cover the MIT packages only)

Asked to deploy Doxygen pages for the SDK surface in preparation for opening it up to adopters.
Doxygen 1.9.8 was actually installed and pointed at real package sources (`EXTENSION_MAPPING =
swift=Objective-C`, the standard workaround for Swift-less Doxygen) before deciding anything —
and it extracts nothing. No class, struct, protocol, or actor from a from-scratch three-type test
file made it into the output; only the file listing and its own doc-comment prose survived. That
workaround dates from an era of Doxygen that tolerated Swift's syntax loosely; 1.9.8 does not.
Building a custom Swift-to-Objective-C source filter to keep "Doxygen" literal was the other
option on the table and was rejected as the wrong trade: a hand-rolled filter is exactly the kind
of fragile, high-maintenance shim the "reusable packages stay adoptable" principle in `CLAUDE.md`
exists to avoid, and it would need re-validating against every generic, property wrapper,
extension, and actor already in these packages.

`docc` — Swift's own toolchain doc compiler, already the implicit target of every `` ``Symbol`` ``
cross-reference in the existing `///` comments — parses actual Swift and ships with Xcode, so
generating through it needed nothing new: `xcodebuild docbuild -scheme <Package> -destination
'generic/platform=iOS Simulator'` per package, then `docc process-archive
transform-for-static-hosting` for a GitHub-Pages-ready static site. `.github/workflows/pages.yml`
gained a `xcode-27` job for this (docbuild needs a real Xcode, same as `ci.yml`'s simulator job)
that hands the six archives to the existing `ubuntu-latest` deploy job, which merges them under
`site/api/` alongside the marketing site — one Pages deployment, same as before.

**Superseded twice, same day and after.** The two-job split above never worked and was reverted in
`8696fba`: `actions/upload-artifact` rejects filenames containing `:`, and DocC encodes Swift
argument labels straight into filenames (`start(url:streamGeneration:).json`), so the handoff
failed outright. `pages.yml` was a single `xcode-27` build-and-deploy job from then until
2026-11-24, when the deploy step moved to its own job. That split still uploads with
`upload-pages-artifact` (one tar), so the colon-filename handoff does not return. See that
entry. See also 2026-08-15, which moved the build into `.github/scripts/build-docs.sh` and
replaced the six independent archives with one merged one.

Scope is the packages carrying a per-package `LICENSE` file per the Licensing table in
`README.md`: `DesignSystem`, `FeatureFlags`, `Persistence`, `Playback`,
`PlaybackEngineAudioStreaming`, `RadioDirectory`. `ImageIODownsample` looks MIT-adjacent (a small
leaf module, no app-specific dependencies) but is GPL-3.0 per that table, so it's excluded along
with the feature packages, `LiveActivity`, and the app target — this site documents the adoptable
surface, not the whole tree. (`ImageIODownsample` was relicensed MIT on 2026-08-15 — it was
*already* linked by `Playback` and `DesignSystem`, which made the exclusion here a symptom rather
than a boundary — and now ships as the seventh documented package.)

## 2026-08-13 (artwork traffic gets its own, lower-priority session — it was never actually deprioritized against the stream)

The 2026-08-03 power review (below) gave *speculative* artwork prefetch its own session
(`.background`, refuses constrained/expensive networks) so it would yield to "the directory and
to artwork a visible row actually needs." What it left unexamined: what a visible row, the Now
Playing hero, lock-screen art, and Live Activity art were yielding to. All four defaulted to
`URLSessionHTTPTransport.shared` — the same `.responsiveData` session as directory search — and
`.responsiveData` is a scheduling hint, not a label: on a weak link (LTE, 3G, a saturated Wi-Fi;
"5G or worse" covers the range this matters for) it tells the system this fetch is as
latency-sensitive as anything else marked the same way. The one thing on the device actually
marked that way and genuinely latency-sensitive is the audio stream itself — except it isn't
marked at all. `PlaybackEngineAudioStreaming` hands a URL to AudioStreaming's `AudioPlayer` and
never touches the `URLSession` underneath; that session is entirely internal to the library, so
nothing in this repo can raise the stream's own priority.

The only lever available, then, is to lower artwork's instead. `URLSessionHTTPTransport.artwork`
(`HTTPTransport.swift`) is a new session for exactly the traffic the August review didn't touch:
row thumbnails, hero art, `NowPlayingCenter`/`MediaSessionNowPlayingCenter` lock-screen art, and
`NowPlayingActivityCoordinator`'s Live Activity art. It sets `networkServiceType = .background`
like the speculative session, but — unlike speculative — leaves
`allowsConstrainedNetworkAccess`/`allowsExpensiveNetworkAccess` at their permissive defaults: this
is traffic a listener is actually waiting on (their lock screen, the row they're looking at), not
a look-ahead guess, so Low Data Mode and cellular must not suppress it outright the way they
suppress prefetch. `.background` only asks the scheduler to give it a lower queue position than
whatever else is moving bytes — which in this app is always the stream.

Directory JSON search (`ShoutcastDirectoryClient`, `RadioBrowserDirectoryClient`) stays on
`.shared`/`.responsiveData`: it's a few KB of metadata per keystroke, not a sustained transfer,
and it isn't the traffic this problem is about. `AlbumArtLookup`'s iTunes metadata query is the
same shape and is left alone for the same reason — only the artwork *bytes* it points at, fetched
through `ArtworkLoader`, move to `.artwork`.

## 2026-08-13 (nothing has ever been released: 0.1–0.3 are milestones, `v0.4.0` is the first real release)

The repo has **zero git tags**. `release.yml` is `on: push: tags: v*.*.*` and has never run.
Meanwhile `CHANGELOG.md` carried a dated `[0.1.0]`, a `[0.2.0] — in progress (first TestFlight
beta)`, and a 260-line `[Unreleased]`; `docs/releases/` held plans for 0.2.0 and 0.3.0, the
latter marked "Closed 2026-08-07. Every workstream below shipped"; `docs/ROADMAP.md` said
"0.3.0 is done"; and the project file read `MARKETING_VERSION = 0.2.0`. **There was no
`[0.3.0]` section in the changelog at all**, so pushing `v0.3.0` would have failed on
`release.yml`'s own guard — the pipeline was not merely unused, it could not have worked.

**The decision: 0.1.0–0.3.0 were internal milestones, not releases, and the changelog now says
so.** The alternative was to reconstruct a `[0.3.0]` section by splitting `[Unreleased]` at
the 2026-08-07 close date and retro-tagging it. That was rejected because it documents a
fiction: no build from any of those numbers reached a user, and "released" has to mean a user
could get it or the word stops carrying information. It is the same failure mode as a roadmap
listing shipped work as pending — a record that reads plausibly and is false. The milestone
numbers are kept rather than renumbered because the release-plan docs, `DECISIONS.md`, and
`git log` all reference them; rewriting history to start at 0.1.0 again would break more than
it fixed.

`v0.4.0` continues the sequence rather than claiming 1.0.0. The 1.0 bar — a professional icon,
signing secrets, an App Store listing — is not met, and a first release that overstates itself
is the same error in the other direction.

**A bug found while doing this, worth more than the bookkeeping: the targets disagreed with
each other.** `MARKETING_VERSION` appears twelve times in `project.pbxproj` (there is no
xcconfig for it) and split six/six — the app, widgets, and tests at `0.2.0`; the watch app,
watch widgets, and tvOS app at `0.3.0`. An embedded watch app whose
`CFBundleShortVersionString` differs from its host app's **fails App Store validation**, and
the watch app only became embedded at all in #166 — so this would have surfaced as a rejected
upload on the first real submission, with the embed as the obvious suspect and the version
skew as the actual cause. All twelve now read `0.4.0`.

**What a release currently is, stated plainly because it was not written down anywhere:**
`release.yml` extracts the matching `## [X.Y.Z]` section from `CHANGELOG.md` and opens a
*draft* GitHub Release. It does not sign, archive, upload to TestFlight, or submit. Every
binary that has ever reached a device was built by hand in Xcode. `docs/RELEASING.md` now
records that, along with the steps, the twelve-site version bump, and the gaps still open
(no signing secrets, no build-number increment, no check that the tag matches
`MARKETING_VERSION`).

**Sequencing note.** The changelog cut-over — renaming `[Unreleased]` to `[0.4.0]` — is
deliberately *not* in this change, and is the last step before the tag. Three PRs (#166, #167,
#168) were in flight writing to `[Unreleased]`, and renaming the heading underneath them
guarantees three conflicts for no benefit. `docs/RELEASING.md` documents it as step 1 of the
release itself.

## 2026-08-13 (a privacy manifest per bundle: the watch and tvOS apps had none)

`PrivacyInfo.xcprivacy` existed exactly once, in `ShoutKitApp/ShoutKitApp/`, registered to the
`ShoutKit` target alone. The watch app and the tvOS app — separate bundles, one of them now
embedded inside the iOS app — shipped without one. Both now have their own.

**Why it matters, and why it would not have shown up until the worst moment.** `UserDefaults`
is a required-reason API. Apple's submission check (ITMS-91053, "Missing API declaration")
inspects each bundle in the upload, so an embedded watch app or a separately-submitted tvOS app
needs its own declaration; the host app's does not cover them. Nothing in the build, the tests,
or `swiftlint` looks at this. It surfaces as a rejected or flagged upload on the **first real
submission** — which, since the repo has never released anything (see the entry below), is
still ahead. That makes it the same shape as the `MARKETING_VERSION` skew found the same day:
silent locally, fatal once, and pointing at the wrong culprit when it fires.

**The two targets are declared for different reasons, and the tvOS one is worth stating
plainly:**

- **watch app** — a direct call. `WatchAppDependencies` holds a `UserDefaults.standard` and
  stores the last-played station under `Keys.lastStation` so the "Play Last" complication can
  render and act without the phone.
- **tvOS app** — *no tvOS source touches `UserDefaults` at all.* `TVAppDependencies` goes
  through `Persistence`'s `LibraryStore`, which is SwiftData. But `Persistence` is statically
  linked into the tvOS binary and its `SettingsStore`/`DefaultsKey` do call `UserDefaults`, and
  Apple's check is **symbol-based rather than reachability-based**. Declaring it is therefore
  correct even though the path may never run. The alternative — omitting it and arguing
  reachability with App Review — is not a trade worth making for four lines of plist.

**Deliberately not added: manifests for the widget extensions.** `ShoutKitWidgets` and
`ShoutKitWatchWidgets` import only SwiftUI and WidgetKit, and reach app data through
`QuickPlayFavoritesStore`, which is file I/O in the App Group container — writing and reading
files is not a required-reason category, and neither extension touches `UserDefaults`. Adding
empty manifests there would be cargo-culting. If either extension later reads file timestamps
or disk space, that changes and the manifest becomes required.

**Verified against the built products, not the project file**, because a resource that fails to
register still builds green — the same trap as the source-file registration noted on 2026-08-12
and the watch embed itself. Both `ShoutKitWatchApp.app` and `ShoutKitTVApp.app` were built and
inspected for `PrivacyInfo.xcprivacy` in the bundle root.

Also checked and *not* a gap: the iOS app's existing manifest. It declares
`NSPrivacyAccessedAPICategoryUserDefaults` with reason `CA92.1` and nothing else, and a sweep
for file-timestamp and disk-space APIs across every package and app target found only
`setResourceValues(isExcludedFromBackup:)` in `DirectoryDiscoverySnapshot`, which is not a
required-reason category. The declaration is accurate as written.

## 2026-08-13 (`recommendations` is deleted — the only one of the five that was actually deletable)

`RecommendationService` is gone: 193 lines of source, 127 of tests, the `FeatureCatalog`
entry, the "More Like This" section in `ListenNowView`, and two localized strings. This
resolves the second of #146's five, and it is the *only* one the audit found could be removed
without touching a shipping feature.

**Why delete rather than promote.** It had been built, tested, and wired for months with a
live call site, and no user had ever seen it. Promoting it would mean deciding that
content-based station similarity is a feature ShoutKit wants to stand behind — its quality
tuned, its empty state designed, its results defensible — and nobody has made that case. The
carrying cost was real and ongoing: it kept `Accelerate` and a 40-line FNV-1a hashing utility
alive, and it added two parameters to a public `ListenNowView` initializer that no caller ever
passed. Deleting is reversible through git; carrying dead code is not free.

**What made this one clean, when three of its siblings are not.** Every reference resolved to
either the feature itself or its single call site — verified by tracing, not by counting
files, which is the discipline the entry below had to learn twice. `ListenNowView` was the
only consumer, and `RootView.swift:127` constructs it as `ListenNowView(viewModel:)` without
either injected dependency, so removing both parameters changed no call site.

**Two things removed that were not obviously part of the feature:**

- **`BrowseFeature` no longer depends on `FeatureFlags` at all** — target *and* package
  dependency. `ListenNowView` was the package's only `FeatureFlags` consumer, and it only
  used it to ask whether recommendations were on. A discovery surface that no longer asks any
  feature-flag question should not link the module that answers them.
- **`RecommendationHashing`** went with it. It was `public` and looked like general-purpose
  infrastructure, but the only caller outside `RecommendationService` was the recommendation
  cache key in `ListenNowView`. If a stable cross-process FNV-1a is wanted later it is four
  lines, and `git log` has this one.

**One thing deliberately kept.** `LibraryStore.hideFromListenNow` stays a *soft* hide even
though its stated reason was that "the play record stays intact so recommendations still learn
from it." The behaviour is still correct — dismissing a card from the Listen Now teaser is not
"forget I played this," and the record still feeds the Library's Recently Played list and
`rankedStations`, which drives CarPlay and the quick-play widget — so the comments were
rewritten to the reason that survives rather than deleted along with the feature. A comment
whose justification has been removed is worse than no comment: it is a live claim about why
the code is shaped this way, and it would have been false.

## 2026-08-13 (`diagnostics` stays internal-only, permanently, and that is the decision — not a deferral)

`docs/ROADMAP.md` lists five features sitting at `internalOnly` / `defaultEnabled: false` in
`FeatureCatalog` and asks each to be **promoted or deleted** (#146), on the correct principle
that unshipped inventory is not a backlog — it is code that must keep compiling, keep passing
tests, and keep being reasoned about during refactors. It also allows that `diagnostics` is
"arguably correct as internal-only forever, but say so." This says so, and closes that fourth
of #146. It is a third answer to promote-or-delete, and it is only legitimate *stated*: an
undecided flag and a permanently-internal one look identical in the catalog, which is how the
first becomes the second by neglect.

**Measured first, because the roadmap's framing understates this one.** `diagnostics` is
**1,087 lines** across `DiagnosticsMetricSummary` (422), `DiagnosticsService` (213),
`DiagnosticsPayloadStore` (146), `Container+Diagnostics` (18), and 288 lines of tests. The
whole dark inventory is roughly 2,050 lines, so this single feature is **over half of it** —
more than `recommendations` (320), `prewarmStations` (304), and the `geoStations` coordinator
(173) combined. Whatever is decided about the other four, this is the one that dominates the
carrying cost.

**Why it stays rather than ships.** It is a developer instrument, not a user feature. It
subscribes to MetricKit, persists `MXMetricPayload`/`MXDiagnosticPayload` blobs to a local
GRDB store with 30-day retention, and logs summaries. A user toggling it on gets no screen,
no number, and no benefit — the value accrues to whoever reads the log while debugging.
Promoting it would mean building the surface that makes it worth a user's attention, which is
a feature nobody has asked for; deleting it would throw away the instrument that makes a
launch-time or memory regression diagnosable, right as #148 proposes capturing exactly those
baselines per build.

**Why it stays rather than gets deleted, stated as a privacy question**, because that is the
form the objection takes for anything named "diagnostics": it is double-gated on
`featureFlags.isEnabled(diagnostics) && settings.isDiagnosticsSharingEnabled`
(`DiagnosticsService.swift:91`), both false by default, and **there is no network egress
anywhere in it** — no `URLSession`, no upload path, nothing. The data is on the device and
stays there. "Sharing" in the settings key is a misnomer worth correcting whenever that
string is next touched; nothing is shared with anyone.

**Two things this audit turned up that are not resolved here**, recorded so they are not
rediscovered:

1. **`DiagnosticsMetricSummary` (422 lines — 39% of the feature) has no consumer outside
   `Persistence`.** Nothing reads `metricPayloadSummaries(limit:)`; the summaries go to
   `OSLog` and stop. So the largest single file in the feature exists to format text nobody
   retrieves programmatically. That is a genuine deletion candidate *even though the feature
   stays*, and it is a separate decision from this one — it needs someone to confirm the
   OSLog output is actually what gets read during a debugging session, which is a claim about
   practice, not code.
2. **Three of the five are not cleanly deletable, contrary to the roadmap's framing of all
   five as equivalent** — and the general lesson is that **a line count next to a flag is not
   a deletion estimate**. What a flag gates is routinely smaller than the code it names,
   because the code gets reused by something that ships:

   - **`geoStations`** — region identity is threaded into the *shipping* caching layer
     (`CachingRadioDirectory.swift:195`, `DirectoryDiscoverySnapshot.swift:40`), stamping and
     invalidating snapshots by region for every user today. Only the 173-line
     `GeoStationLocationCoordinator` and the flag are dark. Scope it as "delete the opt-in
     precise-location path," not "delete geo."
   - **`prewarmStations`** — `StationConnectionPrewarmer` (133 lines) is called by
     `WarmupRadioAudioQueueIntent` (`ShoutKitAudioIntents.swift:82`), a shipping App Intent
     with **no flag gate**, so deleting the flag leaves the prewarmer in place and still used.
     `LibraryStore+Prewarm.swift` (123 lines) is mostly not prewarm either —
     `rankedStations(limit:)` drives CarPlay (`ShoutKitCarPlaySceneDelegate.swift:106`),
     alongside `favoriteStations()`, `mostRecentStation()`, and `refreshStreamURLSnapshot()`.
     The dark surface is the flag, the launch-warmup block, `prewarmStreamURLs(limit:)`, and
     the `tapToAudioPrewarmEnabledProvider` wiring, which only labels a log line in
     `TapToAudioLatencyTrace`.
   - **`liveActivity`** — `NowPlayingActivityCore` is linked by the shipped quick-play Home
     Screen widget (`QuickPlayWidget.swift:34` uses `QuickPlayFavoritesStore`), so deleting
     the feature removes `NowPlayingLiveActivity.swift` and the artwork store while the
     package stays.

   That leaves **`recommendations` as the only one of the five that is cleanly deletable**:
   one call site, self-contained in `RadioDirectory`.

## 2026-08-12 (the watch app ships: a companion key, an embed phase, and the warning becomes a check)

The watchOS companion recorded here on 2026-07-16, advertised in `README.md`, and compiled by
CI since PR #138 has **never installed on anyone's watch**. It built, it passed, and it was
not in the product. `ShoutKit.app` had no `Watch/` payload; `ShoutKitWatchApp` was a sibling
top-level target reachable only from its own scheme.

**The root cause was one missing Info.plist key, not the missing copy phase.**
`ShoutKitWatchApp/Info.plist` declared `WKApplication` and stopped there, which describes a
*standalone* watch app — one distributed on its own, with no phone app to attach to. The
bundle id was already `com.cascadiacollections.shoutkit.watch`, a correct suffix of the phone's
`com.cascadiacollections.shoutkit` (`Config/{Debug,Release}.xcconfig`), so the intent was
plainly a companion; nothing ever told the installer that. `WKCompanionAppBundleIdentifier` is
now set. It is hardcoded rather than derived because `PRODUCT_BUNDLE_IDENTIFIER` inside the
watch target's own plist would expand to the *watch's* id; `Beta.xcconfig` only adds
`OTHER_SWIFT_FLAGS`, so there is no configuration in which the phone id differs.

The embed itself is the ordinary five objects added to `project.pbxproj` by hand — a
`PBXBuildFile` for `ShoutKitWatchApp.app`, a `PBXContainerItemProxy` and `PBXTargetDependency`
so the watch target builds first, and a `PBXCopyFilesBuildPhase` with
`dstSubfolderSpec = 16` / `dstPath = "$(CONTENTS_FOLDER_PATH)/Watch"`, wired into `ShoutKit`'s
`buildPhases` and `dependencies`.

**Hand-editing the pbxproj is the thing `CLAUDE.md` warns about, so the edit was checked
against a real build rather than trusted.** `xcodebuild … -destination id=<iPhone 17>` now
produces `ShoutKit.app/Watch/ShoutKitWatchApp.app`, whose Mach-O reports
`platform WATCHOSSIMULATOR / minos 26.0`, whose `WKCompanionAppBundleIdentifier` reads back as
the phone id, and which carries `PlugIns/ShoutKitWatchWidgets.appex` (the "Play Last"
complication) with it. That last detail is the one worth noting: nothing separately embeds
the complication into the phone app, because it rides inside the watch app, which is why its
absence was invisible for a month.

**The CI step that found this stops being a diagnostic.** It was added deliberately
non-failing, because it was asserting something the tree did not yet satisfy — the honest
shape for a check written before its fix. It now fails the build, and it additionally asserts
the embedded bundle's `WKCompanionAppBundleIdentifier`. Checking for the copy phase in
`project.pbxproj` would have been the cheaper check and the wrong one: a phase with a wrong
`dstPath` copies the bundle somewhere the installer ignores, producing a green build and no
companion — the same failure with a different cause. The check inspects the built bundle for
the same reason it caught the bug in the first place.

**Not verified, and deliberately left open:** that the companion actually *installs* and pairs.
That needs a paired iPhone + Apple Watch simulator or real hardware, not a build product
inspection. The payload is present, correctly built for watchOS, and correctly keyed; whether
watchOS accepts it at install time is the next thing to confirm, and it belongs on the same
list as the on-device AVRCP verification (#147) — checks that need hardware, not a commit.
Reproduce the bundle-level check with:

```sh
xcodebuild -workspace ShoutKit.xcworkspace -scheme ShoutKit -configuration Debug \
  -destination 'id=<an iPhone simulator udid>' -derivedDataPath DerivedData build
ls DerivedData/Build/Products/Debug-iphonesimulator/ShoutKit.app/Watch
```

Note for anyone re-running it: `-destination 'platform=iOS Simulator,name=iPhone 17'` fails on
a machine with two simulators of that name. Use `id=`.

## 2026-08-12 (tvOS takes the iOS engine: `AudioStreamingPlaybackEngine` replaces AVPlayer, and the TV gets track titles)

The tvOS MVP shipped with `TVRadioPlaybackEngine`, an `AVPlayer` fork of the watch engine, and
the entry below records the known cost: **no ICY metadata**, so a 10-foot display showed the
station and its artwork but never the track. That entry also named the upgrade path and said the
fix would be switching engines rather than patching around it. This is that switch.
`ShoutKitTVApp` now links `PlaybackEngineAudioStreaming` and injects
`AudioStreamingPlaybackEngine` — the same engine the phone runs — and
`TVRadioPlaybackEngine.swift` is deleted rather than left as a fallback.

**What the deferral was protecting against, and why it no longer applies.** The MVP's argument
was not that tvOS was unsupported; it was that binary-artifact resolution on an unproven platform
was a risk not worth taking for v1. That risk is now measured rather than estimated. Re-checked at
the exact revisions pinned in `Package.resolved`, and in the downloaded artifacts rather than the
manifests that describe them:

- `ogg.xcframework` 0.1.2 and `vorbis.xcframework` 0.1.2 each carry a real `tvos-arm64` slice
  *and* a `tvos-arm64_x86_64-simulator` slice (`Info.plist`, `LibraryIdentifier`).
- AudioStreaming 1.4.4 declares `.tvOS(.v16)`.

That is the whole difference from watchOS, which has no slice at all and is why
`Packages/PlaybackEngineAudioStreaming/Package.swift` still omits `.watchOS` — the omission is
load-bearing, the `.tvOS(.v26)` addition is not a loosening of it. The watch keeps
`WatchRadioPlaybackEngine` and there is no version of this change that includes it.

**Verifying the slices, not the manifests, is the point.** A `binaryTarget`'s platform support is
a property of the zip, not of the `platforms:` list in the package that fetches it, and the two can
disagree — the failure mode is a link error naming a missing architecture, which reads as a
toolchain problem rather than a dependency one (#123 is the recorded instance of exactly that, in
the other direction). Reading `LibraryIdentifier` out of each `Info.plist` is a check that can
fail; a manifest's platform list is a claim.

**What the TV gains.** Live track titles, via the one ICY seam in
`audioPlayerDidReadMetadata` — `TVRootView`'s subtitle line and `TVNowPlayingCenter`'s
`MPMediaItemPropertyTitle`/`Artist` were already written to prefer `nowPlaying` and fall back to
the station, so they light up with no change beyond a corrected comment. It also inherits, for
free, everything that has accumulated in the shared engine and could never have been ported
twice: the session-activation retry backoff, media-services-reset recovery, the
`.endOfStream`/`.failed` classification with its 250 ms grace period (the entry directly below),
and the equalizer attach point. The last one is latent — `supportsEqualizer` is now `true` on
tvOS, but there is no Settings surface on this platform, so the preset stays `.normal` until one
exists. That is a seam waiting, not a feature claimed.

**Factory is still bypassed, and that part is not up for revision.** Sharing the engine is not the
same as sharing the wiring. `TVAppDependencies` keeps calling `PlaybackController`'s *designated*
initializer with every collaborator explicit and still does not call
`registerProductionPlaybackEngine()` — the engine is constructed and injected directly. The
`os(iOS)` gates recorded below exist precisely so a second UIKit platform cannot inherit an
initializer that resolves `StubRadioPlaybackEngine` and plays silence, and linking the engine
package is exactly the moment that inheritance would start looking convenient.

**The link is four hand-added `project.pbxproj` entries**, because the app targets are not SwiftPM
packages: an `XCSwiftPackageProductDependency` pointing at the existing
`XCLocalSwiftPackageReference` (the iOS app already declares it, so no new package reference), a
`PBXBuildFile` wrapping it, and one line each in the TV target's `packageProductDependencies` and
its `PBXFrameworksBuildPhase`. The deleted engine's four entries came out in the same pass. A
missing registration compiles green while silently not being in the binary, so the same
after-the-fact inspection the MVP used was run on the built `.app`, and it is worth recording what
it actually proves:

- The four remaining TV sources each produce a `.o` (`ShoutKitTVApp`, `TVAppDependencies`,
  `TVNowPlayingCenter`, `TVRootView`) and `TVRadioPlaybackEngine.o` is gone — the file was deleted,
  not merely orphaned from the target.
- `otool -L` on the app binary lists `@rpath/ogg.framework/ogg` and `@rpath/vorbis.framework/vorbis`,
  and `vtool -show-build` on the embedded `ogg` reports `platform TVOSSIMULATOR`. The codec chain
  did not merely resolve; a tvOS slice linked and embedded.
- `nm` finds both `AudioStreamingPlaybackEngine` and AudioStreaming's `AudioPlayer` in the binary.

The link check is the one that mattered: a `binaryTarget` whose zip lacked the slice would have
failed here, after resolution reported success.

**And a third thing that builds green while being broken, found by running it.** Every check above
passed and the app still died at launch, on the device and in the simulator alike:

```
Termination Reason: DYLD, Code 1, Library missing
Library not loaded: @rpath/ogg.framework/ogg
  tried: '…/ShoutKitTVApp.app/ogg.framework/ogg' (no such file)
```

The frameworks were embedded correctly at `.app/Frameworks/`. What was missing was the *runpath*:
the hand-written tvOS target had no `LD_RUNPATH_SEARCH_PATHS`, so its only rpath entries were
`@loader_path` and a build-directory path, and dyld looked for `ogg.framework` beside the
executable rather than in `Frameworks/`. Note what the failing path says — it is not "cannot find
the library" in the abstract, it is "looked in the wrong directory."

This is a latent defect the MVP could not have surfaced. Xcode adds
`@executable_path/Frameworks` when *it* creates an app target; this one was assembled by hand in
`project.pbxproj`, and every dependency it linked was a static SwiftPM library, so the missing
setting cost nothing. Linking this package introduced the target's first *dynamic* frameworks and
the omission became fatal immediately. Both the Debug and Release configurations now carry the
setting, matching `ShoutKitApp`'s.

**The lesson for the checklist is that the existing checks were all static.** `.o` files, `otool -L`,
`vtool`, `nm`, and a green compile together prove the binary was *built* right; not one of them
runs it, and dyld failures live entirely in the gap between linking and launching. The tvOS job in
`release-checks` compiles and would have stayed green. A launch check — install to a booted tvOS
simulator and confirm the process is still alive a few seconds later — is the cheap check that
would have caught this, and it is the one worth adding when this target next gets CI attention.

**The cost side, stated plainly.** The tvOS app is now heavier than the AVPlayer version — it pulls
the C codec stack and its own `AVAudioEngine` graph where before it used the system player — and it
picks up a dependency chain that can break on a tvOS-specific slice regression upstream. The tvOS
compile lives in `release-checks` (push-to-main and `workflow_dispatch`), not on every PR, so a
regression there surfaces on `main`. That trade was accepted for the MVP's own reasons and is
unchanged by this; it is worth restating because the blast radius of a tvOS build failure just grew
from "our five files" to "our five files plus a binary dependency chain".

## 2026-08-12 (a finished broadcast is not a dropped stream: `.endOfStream`, and looping as opt-in)

Stations that broadcast a **fixed-length programme** — NPR's hourly newscast is the reported
case — played through and then started over, up to four times, before the app gave up. The
stream itself was fine; the bug was in what "the stream stopped" was taken to mean.

`AudioStreamingPlaybackEngine` reported end-of-stream as `.failed(.streamFailed(…))`, which was
right for the case it was written for (2026-05-14: a live stream the server closes stops the
player with no error, and swallowing it left a dead stream showing as playing). The controller
does the sensible thing with a retryable failure and calls `attemptReconnect`, and a reconnect
for live radio is a fresh `startPlayback` — so a *finite* programme was rejoined from the top
once per attempt in the budget. The reconnect wasn't misbehaving; it was being handed the wrong
verdict.

**The fix is a third verdict, not a tuned reconnect.** `AudioStatus.endOfStream` sits alongside
`.failed`, and `PlaybackController.handleEndOfStream` parks the station as `.paused` with the
player torn down — the lock screen and mini-player stay put, and play replays the programme
through the existing `outputStarted == false` restart path. Same shape as the stall ceiling's
give-up (2026-05-27), and for the same reason: reaching the end of a broadcast is not a user
error, so a `.failed` screen would be a lie.

**Only the engine can tell the two endings apart, and only from one callback.** AudioStreaming's
`.stopped` transition carries nothing that distinguishes them; the pair that does is
`audioPlayerDidFinishPlaying`'s `progress`/`duration`. `duration` is `0` for live audio (it can
only be derived from a known content length), so an endless stream never qualifies however it
ends, and a finite one truncated mid-download doesn't either — its duration is the whole
programme's while its progress is where the bytes stopped, which is a genuine drop worth
reconnecting for. The tolerance around the comparison (3s or 2%, whichever is larger) is there
because both numbers come from an estimated bitrate and rarely agree exactly; a strict compare
would reinstate the bug on any file whose estimate ran long.

**The ordering that made this awkward, from reading AudioStreaming 1.4.4:** the `.stopped` state
change is dispatched to the main queue from inside `processSource()`, and `didFinishPlaying` is
dispatched *after* it, from the same source-queue block. So the stop always arrives first, with
no way to classify it yet. Rather than decide wrongly, `handleUnexpectedStop` leaves the stop
unattributed for a 250 ms grace period; `reportEndOfStream()` cancels that task if the finish
callback claims the ending, and otherwise it becomes the retryable failure it always was. The
cost is 250 ms of added latency before a reconnect for a genuinely dropped stream, which is
inside the backoff's own first delay. This is a grace period, not a poll — it only has to
outlast a main-queue hop, and both re-checks (`didRequestStop`, `player.state`) still run when
it fires.

**Looping is opt-in, and off by default.** `SettingsStore.isStreamLoopingEnabled` (Settings →
Playback → "Loop Finished Broadcasts") flips the ending from "stop" to "start over". Default off:
a broadcast with an end means to end, and repeating it is a listener's choice, not a player's
guess. The controller reads it through `isStreamLoopingEnabledProvider` at each ending rather
than capturing it at `play()`, so flipping the toggle applies to the programme already playing —
and `Playback` keeps knowing nothing about `Persistence`, same seam as
`tapToAudioPrewarmEnabledProvider` and `trackResourcesProvider`. The loop restart is an
*internal* restart (`isReconnect: true`): the resolved endpoint is reused and `onStationPlayed`
stays silent, so a loop can't log one listening session as many recents or many Radio-Browser
play reports.

**The AVPlayer engines get the same signal.** watchOS and tvOS reported a finished item as a
plain `.paused` (a stop with `currentItem` still set), which happened to look right and was
indistinguishable from a user pause — so it could never be looped. Both now observe
`AVPlayerItemDidPlayToEndTime` and report `.endOfStream`; a live stream on those engines drops
through `AVPlayerItemFailedToPlayToEndTime` instead, which stays a failure. Neither app has a
settings surface, so both take the default and stop, exactly as they did before.

## 2026-08-12 (tvOS MVP: the watch app is the blueprint, and AVPlayer is the engine)

ShoutKit gets a fourth platform. `ShoutKitTVApp` is a top-level target — five files, three
linked packages (`RadioDirectory`, `Playback`, `Persistence`), bundle id
`com.cascadiacollections.shoutkit.tv`, tvOS 26.0 floor.

**The blueprint is `ShoutKitWatchApp`, not `ShoutKitApp`.** The watch app is the working
precedent for a second platform reusing the shared packages with its own minimal service
graph: it calls `PlaybackController`'s *designated* initializer with every collaborator
explicit and bypasses Factory entirely, so it never touches
`registerProductionPlaybackEngine()`. `TVAppDependencies` copies that exactly. The phone app's
`Features/*` and `DesignSystem` are deliberately **not** linked — the focus engine changes the
whole layout model, so a touch-idiom view hierarchy would have to be fought rather than reused,
and the watch established that skipping them is viable. `LiveActivity` (ActivityKit, iOS-only)
and `DebugSupport` (Pulse) stay off for the reasons they are separate packages at all.

A new platform only has to implement `AudioOutput` — four methods and two callbacks —
because `PlaybackController` itself is portable (Foundation + Observation + RadioDirectory).
`RadioPlaybackEngine`'s equalizer members have defaults, so an AVPlayer engine inherits
"no EQ" for free.

**AVPlayer over AudioStreaming, and the ICY cost.** Checked at the exact tags in
`Package.resolved`, tvOS *is* supported by the whole streaming chain — AudioStreaming 1.4.4
declares `.tvOS(.v16)`, and both the ogg and vorbis xcframeworks declare `.tvOS(.v15)`. So
unlike watchOS, which genuinely has no slice, `PlaybackEngineAudioStreaming` **could** ship
here. It is deferred to v2 anyway: AVPlayer is the established doctrine (2026-07-16), it is
proven twice in this repo, and it keeps binary-artifact resolution off an unproven platform.

The price is paid knowingly and is worth restating because it is user-visible: **the AVPlayer
engine emits no ICY metadata**, so the TV shows station name, genre, and artwork but never the
current track. On a 10-foot display that absence is more noticeable than on a watch. If live
track titles turn out to be must-have, the fix is switching to AudioStreaming, not patching
around it — the dependency chain already supports it.

`TVNowPlayingCenter` is a *real* `NowPlayingPresenting`, unlike the watch's no-op: tvOS shows
artwork, so the station favicon is fetched and attached. It is a separate type from
`Playback`'s `NowPlayingCenter` (now `os(iOS)`-gated, see below) because that one carries the
lock-screen contract and a Bluetooth/AVRCP artwork-resizing path with no meaning on a TV.

**Two things that build green while being broken**, both now checked rather than trusted:

1. A source file missing its `project.pbxproj` registration compiles green and silently isn't
   in the binary. Verified by confirming all five `.o` files land in the build directory.
2. **actool reports a malformed layered app icon and still exits zero.** The first build of
   this target printed `** BUILD SUCCEEDED **` alongside `The image stack "App Icon" must have
   at least 2 layers with applicable content` — a green build with an icon that would fail at
   install or App Store validation. CI now greps the tvOS build log for asset-catalog errors
   and fails on them, because the compiler's exit code will not.

The tvOS build sits in `release-checks` (push-to-main and `workflow_dispatch` only), not on
every PR: `xcode-27` is a billed larger runner and that job was just restructured to cut spend
~70%. Same accepted trade as the Release and watchOS compiles it joins — tvOS breakage surfaces
on `main` rather than on the PR, in exchange for not paying for a third compile per push.

Signing note for anyone reproducing this: `generic/platform=tvOS` fails with "your team has no
devices from which to generate a provisioning profile". A tvOS profile requires a *registered*
Apple TV, so the first build must target a paired device by `id=` — that registers it and mints
the profile. CI therefore builds tvOS with `CODE_SIGNING_ALLOWED=NO`.

## 2026-08-12 (platform gates say what they mean: `os(iOS)`, not "UIKit and not watch")

Two `#if` gates in `Packages/Playback` were spelled `canImport(UIKit) && !os(watchOS)` and
meant `os(iOS)`. Both are now `os(iOS)`:

- `PlaybackControllerPlatform.swift:1` — the `PlaybackController.init(directory:)` convenience
  initializer plus `makeSystemNowPlayingCenter()`.
- `NowPlayingCenter.swift:38` — the `MPNowPlayingInfoCenter` bridge.

The UIKit spelling is true on **tvOS and visionOS as well as iOS**, and the difference is not
cosmetic. `init(directory:)` resolves the engine through `Container.shared.radioPlaybackEngine()`,
which is `StubRadioPlaybackEngine` until `registerProductionPlaybackEngine()` runs. Any future
UIKit platform target would therefore have silently inherited an initializer that compiles,
links, launches, and **plays silence** — the exact failure `CLAUDE.md` calls out for engine
registration ordering, arriving by inheritance rather than by a missed call. `NowPlayingCenter`
would likewise have come along with its `UIImage`/`UIGraphicsImageRenderer` artwork path onto a
platform wanting its own now-playing surface.

The seam that makes narrowing safe already existed: `NowPlayingPresenting` is ungated, and the
watch app is the working precedent for a second platform calling `PlaybackController`'s
*designated* initializer with explicit collaborators and bypassing Factory entirely
(`WatchAppDependencies.swift`). **A new platform should have to write its wiring, not inherit
iOS's.** These gates now enforce that rather than leaving it to whoever notices.

Availability wildcards were tightened in the same pass, for the reason recorded below on
2026-08-12: a bare `*` means "available from *this* platform's deployment target", so it is
correct only by coincidence and goes wrong the moment a platform exists at a floor beneath what
the symbols require. That already cost a broken watch build once. Both `NowPlaying` sites now
name tvOS explicitly — `MediaSessionNowPlayingCenter`'s `@available` (gated only on
`canImport(NowPlaying)`, so it compiles on any platform that has the framework) and the
`#available` check that selects it.

No behaviour changes on any shipping platform: iOS and Mac Catalyst are inside `os(iOS)`, and
watchOS was excluded before and after. Verified locally — `swiftlint --strict` clean, the
`Playback` host suite, the iOS Simulator build, and the watchOS compile check all green.

## 2026-08-12 (the marketing page gets a face, and an og-image that isn't a guess)

The `site/` one-pager was a competent dark/indigo template. It said the right things but looked
like every other developer landing page, and it was missing the parts that make a page findable:
no canonical URL, no `og:image`, no structured data, no `robots.txt`, no sitemap. A social share
rendered as a bare text link.

The rewrite is a warm, low-sun palette — sand ground, sunset gradient, teal for links — with the
boldness spent in exactly one place: a sunset panel that keeps its own colours in *both* themes,
so the accent never washes out on a light ground. Everything else reads from tokens defined three
times (bare `:root`, `prefers-color-scheme` guarded by `:not([data-theme="light"])`, and an
explicit `[data-theme="dark"]` stamp), which is what makes an unstamped "system" viewer resolve
correctly. The recurring structural device is a tuning-dial rule, because the subject is a radio.

**No webfont, deliberately.** The obvious move for a warmer page is a display face from a font
CDN. A page whose central claim is "this app tracks nothing" should not open a connection to
Google on load, so the type is built from `ui-rounded` / `ui-sans-serif` / `ui-mono` system
stacks. The page is still one file with zero subresources, which is also the fastest thing it
could possibly be.

**The social card is generated, not hand-drawn.** `site/og-image.html` renders to
`site/og-image.png` with a headless Chromium screenshot at 1200×630, so the card can be
regenerated after a copy change without a design tool. One trap worth recording: full Chrome
reserves part of `--window-size` for browser UI and letterboxes the shot — the bottom of the card
came out clipped and the difference is invisible until you look at the PNG. Chromium's
`headless_shell` sizes the viewport exactly. The command and the caveat are in a comment at the
top of the generator.

SEO additions are the ordinary set, and they are ordinary on purpose: canonical, `og:`/`twitter:`
tags pointing at the generated card, a JSON-LD `@graph` (`WebSite`, `SoftwareApplication`,
`FAQPage`), `robots.txt`, `sitemap.xml`, one `<h1>`, semantic landmarks, and a skip link. The
FAQ copy and the JSON-LD `FAQPage` are written from the same answers — if one changes, both have
to, which is the cost of having them at all.

Content moved toward the free-software story the project actually has: the two-licence split and
*why* it exists, a three-command build, where to contribute, and credit to Radio-Browser as the
upstream that makes keyless discovery possible. No App Store link, because there isn't one — the
primary CTA is the source.

## 2026-08-12 (the deployment floor drops to iOS 26)

Minimum iOS/iPadOS and watchOS go from 27.0 to **26.0**. iOS 27 is still in beta; requiring it
meant the shipping app could only be installed by people running a beta OS, which is not a
supportable position for a public release. iOS 26 is the current shipping release and becomes
N-1 when 27 goes GA.

Devices already on the iOS 27 beta are unaffected, and this is worth being explicit about
because it is the part people get backwards: a *lower* deployment target does not drop newer
systems. iOS 27 runs an iOS 26-targeted build exactly as before, and the iOS 27-only code path
still activates there at runtime. The floor is a minimum, not a target.

**The surprise: nothing had to be back-ported.** The expectation going in was that lowering the
floor would mean an availability-gating pass. It did not — the repository contains exactly two
availability annotations, and both already gate the only iOS 27-only API in the tree:

- `Packages/Playback/Sources/Playback/MediaSessionNowPlayingCenter.swift:28` —
  `@available(iOS 27, macOS 27, *)` on the type.
- `Packages/Playback/Sources/Playback/PlaybackControllerPlatform.swift:39` —
  `if #available(iOS 27, *)` selecting it, with `NowPlayingCenter` (the
  `MPNowPlayingInfoCenter`/`MPRemoteCommandCenter` bridge) as the unconditional fallback.

That selection was built in the 2026-07-13 pass *because* MediaSession was a first-beta
framework worth being able to back out of. The iOS 26 path was therefore written, wired, and
kept working the whole time — the floor was simply set higher than any code required. So this
change is version numbers, not behaviour: 17 `Package.swift` manifests, 8 build settings in
`project.pbxproj`, and the two `.xcconfig` files.

The `.xcconfig` pair is the trap worth recording. `ShoutKitApp/Config/Debug.xcconfig` and
`Release.xcconfig` each set `IPHONEOS_DEPLOYMENT_TARGET`, and they are the app target's
`baseConfigurationReference`, so they *override* the project-level value in `project.pbxproj`.
Editing only the pbxproj — which is where you would look — leaves the app itself on the old
floor while every package moves, and nothing fails to build to tell you.

What did **not** change: the toolchain. The manifests are still `swift-tools-version: 6.4` and
the MediaSession path still needs the iOS 27 SDK to compile, so Xcode 27 and the billed
`xcode-27` runner remain required. Deployment target and toolchain are independent, and
lowering one does not lower the other — see the 2026-08-11 CI entry for why that distinction
has money attached to it.

## 2026-08-12 (RadioBrowserDirectoryClient splits; `main` is lint-clean again)

`RadioBrowserDirectoryClient.swift` went 398 → 445 lines when the search filters landed in
#157, crossing SwiftLint's 400-line `file_length` limit that `--strict` promotes to an
error. `main` had been lint-red since that merge, and once `lint` became a gate (2026-08-11)
that one violation was skipping every test job in the repository — no host tests, no
simulator run, no `release-checks`, on any branch.

Split along three seams rather than suppressed, per the standing house rule:

- **`+Mapping`** — the five `static` DTO→`Station` translators. The cleanest of the three:
  no actor state, no I/O, already `static`, and it was the largest single block in the type.
- **`+Filters`** — `StationSearchFilters.radioBrowserQueryItems`, the query-parameter
  encoding added by #157. `private` became internal now that it no longer shares a file with
  its only caller.
- **`RadioBrowserWireTypes`** — the `Decodable` wire structs, which were never part of the
  client at all, only adjacent to it.

The client drops 445 → 306 lines. The load-bearing detail is that this also let the
`// swiftlint:disable type_body_length` at the top of the file go: the actor body was 288
effective lines, over the 250 warning threshold, and moving `+Mapping` out takes it to 231.
That matters in both directions — had the split landed while leaving the disable in place,
`superfluous_disable_command` would have failed `--strict` just as surely as the original
violation did. A suppression that stops being necessary is itself a lint error here, so
splitting and un-suppressing are one change, not two.

Worth noting for the next person who hits this: the limits are not on raw line count.
`file_length` counts every line, `type_body_length` counts only non-blank non-comment lines
inside the braces. This file is comment-dense, which is why it could be 445 raw lines with a
288-line body, and why "shorten the file" and "shorten the type" are different jobs.

## 2026-08-12 (CodeQL becomes a scheduled scan; the matrix `if` that broke it)

Two things, one of which was a self-inflicted outage.

**The bug.** The 2026-08-11 entry below describes excluding the Swift analysis from pull
requests with a job-level `if: matrix.language != 'swift' || …`. That expression is invalid:
`jobs.<job_id>.if` is evaluated *before* the matrix is expanded, so the `matrix` context is
not available to it — only `github`, `needs`, `vars`, and `inputs` are. A workflow that
references an unavailable context there does not skip the job, it fails to load: zero jobs,
an instant red X, and a run titled `.github/workflows/codeql.yml` instead of `CodeQL`,
because there is no parsed workflow to take a name from. CodeQL ran **not at all** —
neither language — from 21285a9 until this fix.

The reason it survived review is worth recording, because the tell was there. On the PR the
Swift check simply wasn't in the check-run list, which is exactly what a working exclusion
looks like; it was read as confirmation rather than checked. The run titled by file path,
one click away, said otherwise. **A check that is absent and a check that is skipped look
identical from the check list and mean opposite things** — `conclusion: skipped` in the
jobs API distinguishes them, and that is the thing to look at.

Note the neighbouring `timeout-minutes: ${{ matrix.language == 'swift' && 45 || 15 }}` was
fine and had worked for months: `matrix` *is* available there. Context availability is
per-key, not per-file, so "it works two lines up" proves nothing.

The fix drops the matrix entirely for two explicit jobs — `analyze-actions` and
`analyze-swift`. Each condition then sits in a context that can see it, and the workflow
reads as what it is: two unrelated analyses that never shared anything but a `steps:` block.

**The schedule.** With that corrected, the Swift analysis moved further than the original
change took it: from "every push and PR" to **scheduled runs only** (the existing Monday
cron, plus `workflow_dispatch`). One run per week is ~30 billed macOS minutes in total
rather than ~30 per push. A Swift finding now surfaces up to a week late instead of on the
PR — acceptable for an app with no server, no accounts, and no credential handling, where
the CodeQL Swift pack has never produced a finding. `analyze-actions` is unchanged and still
runs on every push and PR: it needs no build and runs free on ubuntu, so there is nothing to
save by moving it and real value in keeping workflow changes reviewed where they are made.

## 2026-08-11 (CI is rationed against one billed runner label)

Actions spend had become the largest cost of running this project, and measuring it before
changing anything located the whole of it in one place: the `xcode-27` label. ShoutKit is
public, so GitHub's standard hosted runners — `ubuntu-latest`, `macos-26` — are free.
`xcode-27` is a *larger runner*, and larger runners are billed on public repositories too.
Every mac job in the repo was on it.

Measured per push, from the API rather than from estimate (billing rounds each job up to
the minute):

| Job | Wall clock | Billed |
|---|---|---|
| CodeQL `Analyze (swift)` | 29m | 30 |
| CI `build` | 14m03s | 15 |
| CI `host-tests` | 3m28s | 4 |
| CI `lint` | 14s | 1 |
| | | **50 mac-minutes per push** |

The surprise was CodeQL, not CI. Its Swift analysis ran on every push *and* every pull
request, and CodeQL's build tracing turns the 4-minute Release build into a 27-minute one —
so the security scan cost more than the entire CI workflow beside it, on a UIKit radio app
where it has never produced a finding. It now runs on `main` and on the existing weekly
cron. That keeps the alert database current and gives up only per-PR alert annotations,
which is a fair trade at this merge rate. The `actions` analysis is untouched: it needs no
build, runs free on ubuntu, and stays on PRs.

The rest is three rules, applied in `ci.yml`:

- **Nothing expensive starts until `lint` passes.** Lint is ~15 seconds of work and it was
  running *beside* the mac jobs rather than in front of them. Run 31275068736 is the case
  that settled it: lint went red 7 seconds in, and `build` carried on for another 14 minutes
  on a tree that could not merge. `needs: lint` costs ~30s of added latency on green runs
  and stops that entirely.
- **Draft PRs get the cheap signal, not the expensive one.** `host-tests` (~4 min, eight
  packages) runs on drafts; the ~15-minute simulator job waits for `ready_for_review`. The
  branch names in the run history are almost all agent-authored, and those push many times
  per PR — which is where the minutes were actually going. `ready_for_review` had to be
  added to the trigger's `types` for this to work at all; without it, marking a draft ready
  fires no event and the skipped job never runs.
- **Compile-only checks move to `main`.** Release config and the watch app are ~5.5 of that
  job's 14 minutes and neither runs a test, so they split into `release-checks`, gated to
  push and `workflow_dispatch`.

That last one is a real regression in signal and is worth naming as such rather than
burying: a change that builds Debug-for-iOS but breaks Release or watchOS now goes red on
`main` instead of on the PR that caused it. Accepted because the failure mode is narrow
(Release-only breakage is nearly always `#if DEBUG` drift; watch breakage is nearly always a
shared-package API change), because it always surfaces as a compile error rather than as
something subtle, and because it is cheap to fix forward — whereas checking it on every push
was not cheap at all.

Net: a PR push goes from ~50 billed mac-minutes to ~5 (draft) or ~20 (ready), while `main`
keeps full coverage including CodeQL. Two smaller things landed with it — the CodeQL Swift
job had no SwiftPM cache at all and cold-resolved the workspace including the AudioStreaming
codec download every run, and `build`'s 75-minute timeout meant a wedged simulator could
bill 75 minutes for nothing (now 30, against an observed 8-9).

Explicitly *not* done: moving `lint` to a free ubuntu runner. SwiftLint has a Linux build,
but not full rule parity — the SourceKit-backed rules behave differently — and this job is
now the gate the other three trust. A gate that means something slightly different from what
contributors run locally is worse than a gate that costs one minute. Revisit if parity
closes.

None of this is the actual fix, which is to stop paying for the label: either the free
`macos-26` image gains a new enough Xcode, or the work moves to a self-hosted Mac mini.
`runner-image-watch.yml` is a weekly ubuntu job that watches for the former and files an
issue when it happens, because the alternative is nobody noticing for months while the meter
runs. `docs/ROADMAP.md` carries the sequencing for the latter, including the constraint that
matters most: a self-hosted runner on a public repo must not accept fork PRs.

## 2026-08-07 (`try?` audit: gate rechecked before deferring)

Issue #143 had been rolling forward behind "wait for Swift 6.4's unhandled-error
warning in `Task` closures", but every manifest was already at
`swift-tools-version: 6.4`, so repeating that gate was information-free.

- **Rechecked the gate explicitly.** A probe closure (`Task { try await … }`)
  typechecked on the current toolchains without an unhandled-error warning, so
  there is currently no warning to turn on in this tree.
- **Recorded a concrete arrival check instead of a vague wait.** The command
  `swiftc -typecheck -warnings-as-errors /tmp/task-unhandled-error-probe.swift`
  is the trigger: when that probe starts failing, the compiler has gained the
  diagnostic and the audit can switch from manual reasoning to compiler-driven
  enumeration.
- **Audited existing non-test `try?` call sites for intent.** The remaining
  sites are intentional best-effort paths (cache/file hygiene, advisory audio
  session tuning, non-blocking handoff/suggestions, cancellation-tolerant
  sleeps, optional artwork fetches) rather than user-facing hard failures.
- **Made ambiguous sites explicit in code.** The app/watch sync and shortcuts
  fallback paths, watch audio-session setup/teardown, defaults codable
  fallback, and media-session primary request now state their best-effort
  intent next to the `try?`, so an unexplained `try?` regains signal as a
  likely oversight.

## 2026-08-07 (extracting LibraryFeatureCore + SettingsFeatureCore for host-test coverage)

Two feature packages still had zero host-test reachability because both depend on
`DesignSystem`, which declares `.iOS(.v26)` alone and so does not build for the mac host. Any
logic in them is invisible to CI's fast `swift test` path — the exact gap already closed for
browse/search/player.

- **Added `LibraryFeatureCore` and moved list-editing decisions there.** `LibraryView` now adapts
  its live SwiftData queries to plain station-ID arrays and delegates offset resolution to
  `LibraryListEditing`. That keeps SwiftUI/SwiftData in the feature package while making the
  off-by-one-prone part testable by host — including the recents display limit, which the view
  and the deletion mapping now both take from `LibraryListEditing.recentDisplayLimit` rather than
  each spelling `15` and being free to drift apart.
- **Out-of-range delete offsets are now dropped rather than trapped.** The rendered rows and the
  live query can disagree for a frame; a stale offset should cost the deletion, not the process.
- **Added `SettingsFeatureCore` for the equalizer raw-value fallback.** The stored preset is a
  bare `Int`, so it can name a case that no longer exists; it resolves to `.normal` because that
  is flat, not because it is the first case. The core depends on `Playback` for `EqualizerPreset`
  itself — the enum is plain `Int`-backed with no platform audio dependency, and `Playback`
  already runs on the host — so the function returns a preset and the view has no `?? .normal`
  of its own left to drift.
- **Deliberately *not* extracted: the precise-location toggle's visibility.** It is
  `isGeoStationsEnabled` and nothing else. A wrapper around an identity function is a test that
  can only ever pass, and it puts a package boundary between the flag and its one reader.
- **Both new Core packages are wired into `host-tests` and the package coverage baseline list.**
  This keeps the extraction from becoming "tests that run only locally" and preserves the same
  CI contract the earlier core packages follow.
- **No default main-actor isolation in the new Core packages.** Like `PlayerFeatureCore`, both are
  pure helpers with no observable state and no UI work.

## 2026-08-07 (Search filters over Radio-Browser)

- Added a dedicated `StationSearchFilters` model (bitrate min/max, tag, country
  code) and threaded it through `RadioDirectoryProviding` as explicit filtered
  overloads for both name search and genre browsing. Existing call sites stay
  source-compatible through default protocol implementations, while
  `RadioBrowserDirectoryClient` overrides to send native API params
  (`bitrateMin`/`bitrateMax`/`tagList`/`countrycode`) on the same endpoints the
  app already uses.
- Filter state is transient UI state on `SearchViewModel` (not persisted) and
  composes with both free-text queries and genre chips, matching the search
  surface contract established in the 2026-08-04 UX pass.
- Empty-search results now surface active filter context and include an explicit
  "Clear Filters" action to recover quickly from over-constrained queries.
- Missing metadata is treated as "unknown", not an automatic failure: local
  filter evaluation only excludes stations that positively fail the selected
  bounds (e.g. known bitrate below the minimum), to avoid collapsing discovery
  on sparse community data.

## 2026-08-07 (evaluate self-hosted static libogg/libvorbis xcframeworks, then park it) (#124)

The proposal was to replace AudioStreaming's transitive sbooth ogg/vorbis binaries with
self-hosted **static** xcframeworks built directly from Xiph source, and to exclude
`libvorbisenc` from what we ship.

- **The finding is real:** the current `sbooth/ogg-binary-xcframework` and
  `sbooth/vorbis-binary-xcframework` 0.1.2 artifacts are dynamic frameworks. That means two
  extra embedded/signed dylibs in the app bundle, and it means dead-strip/LTO cannot discard
  unreferenced encoder code paths from inside those dylibs.
- **The upside of self-hosting would be meaningful** if/when this becomes painful: static
  linking would let the linker strip unused paths (including encoder-only sections), remove two
  embedded dylibs from the payload, close the stated provenance concession from 2026-07-13, and
  decouple us from third-party release-asset availability during resolves.
- **The blocker is integration shape, not C toolchain mechanics.** AudioStreaming pins
  `sbooth/{ogg,vorbis}-binary-xcframework` with `exact: "0.1.2"` in its own manifest, so
  consuming replacements requires either an AudioStreaming fork or an explicit SwiftPM
  substitution strategy. Until that path is scoped and acceptable, build-pipeline work is moot.

**Decision:** do not start the self-hosted xcframework work now. Keep it parked, revisit only if
app size pressure or the provenance/availability concession turns into an active problem.

## 2026-08-07 (the codec dependency leaves Playback; CI starts measuring itself)

Three gaps that were gaps because nothing reported them, closed together because
they share a shape: the tree was correct and nobody could tell.

- **`AudioStreamingPlaybackEngine` moves to `Packages/PlaybackEngineAudioStreaming`,
  an iOS-only package only the app target links (#122).** The 2026-08-05 entry
  established that `condition: .when(platforms: [.iOS])` gates linking, not
  resolution — every `swift test` in `Packages/Playback` downloaded the ogg and
  vorbis xcframeworks to run a suite that links neither, and any adopter of the
  MIT-licensed `Playback` inherited the whole C codec stack. Expressing the
  boundary as *who links the package* fixes both and is harder to undo by
  accident than a target-dependency condition. Same shape as `DebugSupport`,
  which keeps Pulse out of the reusable packages.
- **The coupling was already narrow enough to make this a move, not a rewrite.**
  Two files imported AudioStreaming; everything else went through the
  `RadioPlaybackEngine` seam. The one genuine tangle was
  `PlaybackFailure.classify`, which is `internal` — so `PlaybackError` grew a
  public `classifying(_:)` rather than `PlaybackFailure` becoming public. The
  classification table belongs beside the cases it produces, and exporting a
  second error type to adopters buys nothing.
- **`Container.radioPlaybackEngine` now defaults to `StubRadioPlaybackEngine`
  everywhere**, with `registerProductionPlaybackEngine()` — a free function, the
  `registerProductionRadioDirectory` pattern — called from `bootstrap()` before
  the first `PlaybackController(directory:)`. The failure mode if that ordering
  is ever broken is silence rather than a crash, so the contract is stated at
  both ends: in the registration function and on the convenience `init`.
- **The new package stays MIT, like the code it came from.** It implements a
  public MIT protocol and is reusable infrastructure; `DebugSupport` is GPL
  because it is app-side glue, which this is not. Relicensing already-published
  MIT code would also be a decision worth more than a file move.
- **A CI step now asserts `Packages/Playback` resolves no binary artifacts.**
  Re-declaring AudioStreaming in that graph would silently restore the download
  and nothing else would notice — the original problem was invisible for months
  for exactly that reason. Checks the workspace artifact tree, not the shared
  store, which is cache-restored and can hold artifacts another job fetched.
- **Coverage is collected and published, with no gate.** `ShoutKit.xctestplan`
  had empty `defaultOptions` and the host `swift test` runs passed no flag, so
  nothing anywhere measured coverage. Both now do, reported per package and per
  iOS target into the run summary. Deliberately no threshold: a gate on a tree
  that has never measured buys tests for whatever is cheapest to cover.
- **The watch app is compiled by CI for the first time.** `ShoutKitWatchApp` is
  a separate top-level target — not in `ShoutKit`'s dependencies, not in its
  Embed Foundation Extensions phase — and had no shared scheme, so ~670 lines
  could break with every check green. The widget extension *was* already
  covered; `ShoutKit` does depend on and embed `ShoutKitWidgets`.
- **Confirmed against a real build: the watch app does not ship with the phone
  app.** The suspicion came from `project.pbxproj` — no `Embed Watch Content`
  phase anywhere, and `ShoutKitWatchApp` absent from `ShoutKit`'s dependencies —
  and rather than act on a reading of the project file, CI was made to print
  what the built bundle contains. It reports no `Watch/` payload in
  `ShoutKit.app`. So the watchOS companion recorded on 2026-07-16 and advertised
  in `README.md` has never installed alongside the app, on any build anyone has
  made. Tracked as a P1 in `docs/ROADMAP.md`; the fix needs Xcode, because
  hand-editing an embed phase into a shipping app target is how you get a bundle
  that builds green and fails validation. The check stays a warning until the
  embed exists, then becomes a hard failure.

  Worth noting how long this hid: the watch app compiled fine locally, its code
  was reviewed and merged, and every check was green — because nothing built it
  and nothing looked inside the product. A target that no job builds and no
  assertion inspects is indistinguishable from one that works.

- **The same CI step found a second defect: the watch app did not compile under
  Swift 6 strict concurrency at all.** `WatchRadioPlaybackEngine`'s
  `.AVPlayerItemFailedToPlayToEndTime` observer captured the whole `Notification`
  into a `Task { @MainActor }` and dereferenced it there. Neither `Notification`
  nor the `AVPlayerItem` it carries is `Sendable`, so that capture sends
  non-`Sendable` state across an isolation boundary — `sending 'notification'
  risks causing data races`, an error under the `complete` setting every target
  here uses.
- **Fixed with `queue: .main` + `MainActor.assumeIsolated`**, the same remedy
  `AudioStreamingPlaybackEngine+Session` already uses, and safe for the same
  reason: `OperationQueue.main` runs its blocks on the main thread, so the
  closure body and the isolated block are one synchronous region and nothing is
  sent anywhere. This callback specifically needs the failed `AVPlayerItem` to
  compare against the current one, so the extract-Sendable-values-first approach
  the two audio-session observers in that file use — which is why *they* always
  compiled — wasn't available.
- **The KVO observers in the same function were deliberately left alone.** They
  hop with `Task { @MainActor }` too, but CI flagged only the notification site,
  and KVO callbacks carry no queue guarantee, so `assumeIsolated` would be
  unsound there — `Task` is the right tool. Changing them on the suspicion that
  they look similar would be replacing a compiler's answer with a guess.
- **SwiftFormat gets a path to enforcement, not enforcement.** The one-time
  reformat needs a real toolchain; a `workflow_dispatch` job runs it on the same
  macOS image that judges the result and can push. `continue-on-error` comes off
  with the reformat, not before it, and the resulting SHA goes in the new
  `.git-blame-ignore-revs`.

## 2026-08-06 (Bluetooth/AVRCP artwork on the iOS 27 NowPlaying path)

Reported from a Tesla: text metadata and transport controls correct, artwork either frozen or
still showing the cover of whatever had played in Apple Music before ShoutKit launched. The lock
screen and CarPlay were fine, which localizes it — the car is an AVRCP client, and AVRCP is the
one now-playing consumer that pays a real cost per artwork change. It is told the track changed
and *then* fetches the image over a separate, slow (OBEX/BIP) channel; if the image isn't
available when it asks, or a second track-changed lands mid-transfer, it keeps the last image it
managed to fetch. On a fresh launch that image belongs to the previous audio app.

Three changes in July each made sense for the lock screen and together broke that contract. None
is a bug in isolation, which is why nothing caught it:

- Adopting the iOS 27 `NowPlaying` framework (`MediaSessionNowPlayingCenter`) replaced eager
  download-and-decode with a lazy async `Artwork` provider. `NowPlayingCenter`, the path it
  replaced, downloaded and decoded artwork up front and handed `MPMediaItemArtwork` a
  fully-materialized `UIImage`; the provider only *starts* a download when the system asks.
- #105 set the artwork request to `.reloadRevalidatingCacheData`, putting a conditional GET in
  front of every one of those lazy resolutions.
- Folding the artwork URL into the `RadioContent` id (the fix for the lock screen never showing
  album art) made every artwork change a content-identity change — and the controller pushes the
  station's own artwork the instant a new ICY title lands, then album art a lookup later. Two
  identity changes per song, i.e. two track-changed notifications and two cover-art fetches.

Raising the deployment floor to iOS 27 (#109) meant `NowPlayingCenter` — the path that carries the
Tesla-specific artwork handling, added when this was first diagnosed — stopped running on device
entirely. It stays in the tree as a working reference and a one-line fallback, not as dead weight.

- **Artwork is materialized before the identity that carries it is advertised.**
  `MediaSessionNowPlayingCenter` keeps a bounded (4-entry) dictionary of `ArtworkRepresentation`
  keyed by source URL. `update(...)` advertises a new artwork URL only once its bytes are resident;
  until then it keeps advertising what's on screen and fetches in the background, then replays the
  last push so the identity flips exactly once — with the image already in hand. The `Artwork`
  provider becomes a memory hand-off in the steady state. The lazy provider is still installed for
  a URL we don't hold (first play, or a fetch that failed), so the lock screen never regresses.
- **A fetch that fails marks its URL advertisable anyway.** Otherwise a URL we can't download would
  pin the previous track's cover on screen for the whole next song — the exact staleness this is
  meant to remove. The set is cleared on `clear()` and capped at 64 so a long drive on a bad link
  can't accumulate; dropping it just re-arms the retries.
- **`NowPlayingPresenting.update()` takes `NowPlayingArtwork`, not `URL?`.** `.resolving` is the new
  information: the controller knows, at the track boundary, whether a lookup is about to answer.
  Surfaces that can flip images for free ignore the distinction; the ones that can't hold what they
  have instead of bouncing through the station favicon. `PlaybackController` sends `.resolving` only
  when `trackResourcesProvider` is non-nil (album art off → nothing would ever release the hold),
  and `resolveTrackResources` now pushes its verdict **including a miss**, which is what bounds it.
  The decision itself lives in `NowPlayingArtworkPolicy` — pure and framework-free, so the host test
  suite covers it without the NowPlaying framework or MediaPlayer being available.
- **`.returnCacheDataElseLoad` on this path, reverting #105's revalidation for now-playing artwork
  only.** Artwork URLs are content-addressed (iTunes serves one `…600x600bb.jpg` per album; station
  favicons are stable), so a forced revalidation buys freshness nobody can perceive while adding a
  round-trip in front of a cover-art request. `NowPlayingCenter` keeps `.reloadRevalidatingCacheData`
  — it fetches once per station switch, not once per surface request — as do the DesignSystem
  loaders, where #105's reasoning is untouched.
- **Payloads over 512 KB are re-encoded rather than passed through.** A 3 MB station favicon is a
  slow Bluetooth transfer for no visible gain. Normalization (also the existing fallback for bytes
  `ArtworkRepresentation(data:)` rejects) is now 600 px rather than 1024 — it matches what the
  iTunes lookup asks for and covers the lock-screen tile. Still PNG, not JPEG: favicons routinely
  carry transparency that JPEG would flatten to black, and typical album art never reaches the
  threshold anyway.
- **Not done**: honoring a requested artwork size on this path, the way `NowPlayingCenter` does for
  strict AVRCP clients. The `NowPlaying` framework owns rendering for downstream consumers and its
  provider's request parameter is unused here; adding size negotiation on a guess about what the
  framework does with it would be speculation. Revisit if the fixes above prove insufficient
  on-device.

**Unverified on-device.** The diagnosis is from the code and the AVRCP contract, not from a car;
the fix wants a Tesla (or any Bluetooth head unit) with a station that carries ICY metadata,
watching that artwork changes once per track and lands within a few seconds of the title.

## 2026-08-05 (AppDependencies split into four extension files)

- **`AppDependencies.swift` was one line under the limit, which is a tax on the next
  feature, not a fact about this one.** At 399 lines against the 400-line `file_length`
  limit (and a `bootstrap()` body near the 50-line `function_body_length` limit), the
  equalizer port failed `swiftlint --strict` for reasons that had nothing to do with the
  equalizer, and the fix — moving preset restore into `PlaybackController` — bought back
  exactly one line. Split preemptively instead: the file is now 121 lines and every seam
  has room to grow.
- **The seams are the ones `bootstrap()` already delegates along**, one file each:
  `+Networking.swift` (the process-wide URL cache / shared session install that must run
  before anything requests), `+Factories.swift` (the diagnostics and directory stacks —
  both pick between concrete implementations and register with Factory, so they read
  better beside each other than apart), `+Callbacks.swift` (the controller's app-layer
  closures, plus the `PhoneWatchLastStationSync` that one of them feeds), and
  `+Warmups.swift` (the fire-and-forget Spotlight indexing and connection prewarm).
  What's left in `AppDependencies.swift` is the shared graph and the one call that
  assembles it. Same remedy and same `+Extension.swift` convention as the
  `PlaybackController+Internals`/`+Recovery` and `AudioStreamingPlaybackEngine+Session`
  splits, no lint-disable.
- **The helpers became `internal` because Swift's `private` is file-scoped**, so an
  extension in another file can't reach them. Each new file's header says so, and the
  members that stay within one file (`makeDiagnosticsPayloadStore`, `shoutcastAPIKey`,
  `watchLastStationSync`) kept `private`. `DirectoryServices` moved to `+Factories.swift`
  for the same reason — `bootstrap()` reads its members.
- **The app target isn't a SwiftPM package**, so each file needed a `PBXFileReference`,
  a `PBXBuildFile`, a group child, and a Sources entry in `project.pbxproj`, using the
  fixed zero-padded object IDs that project uses (`…000100`–`…000103` for the file
  references, `…000110`–`…000113` for the build files). Verified by confirming all four
  `.o` files land in the target's build directory — a file that fails to register still
  builds green, it just silently isn't in the binary.

## 2026-08-05 (equalizer, ported from the Android client's curve math)

- **`AudioStreamingPlaybackEngine`'s July engine swap quietly unlocked an equalizer.** The prior
  `AVPlayer`-backed engine had no supported way to insert a filter into its render chain, so the only
  "equalizer" anywhere in the tree was `PlayingIndicator` (an animation). AudioStreaming's `AudioPlayer`
  is `AVAudioEngine`-backed and exposes `attach(node:)`/`detach(node:)` for exactly this; the sibling
  Android client (sir-android) already ships an equalizer built the same way, so this ports its band
  math rather than inventing new curve behavior.
- **Ported `EqualizerPreset`/`EqualizerCurves` verbatim** from `core/playback` in sir-android: each
  preset owns its own gain curve — a pure function from normalized band position to a normalized gain
  fraction — instead of a `switch` living in the engine, and `EqualizerCurves` maps a curve onto a
  given band count and gain range with **no dependency on any platform audio type**, so it's covered by
  plain Swift Testing unit tests exercised the same way the Kotlin side is by JUnit. One decision copied
  verbatim from the Android side: `.normal` has **no curve** (0 dB on every band), not the midpoint of
  the range — on an asymmetric range the midpoint is not flat, and "Normal" would quietly colour sound.
- **The attach point lives in `AudioStreamingPlaybackEngine+Equalizer.swift`**, a new file (mirroring the
  existing `+Session` split for the 400-line `file_length` limit). It creates an `AVAudioUnitEQ`,
  attaches it via `AudioPlayer.attach(node:)`, and applies `EqualizerCurves`-computed gains — with a
  conservative `-12...12` dB range rather than the unit's full `-96...24`, since this is a listening-color
  preset, not a mastering tool, layered on a live stream already at unity gain. Because
  `handleMediaServicesReset()` rebuilds the whole `AudioPlayer` (and therefore its `AVAudioEngine`) from
  scratch, the equalizer node is re-attached there too, or it would silently vanish on the next reset.
- **`RadioPlaybackEngine` grew `supportsEqualizer`/`setEqualizerPreset(_:)` with a default "no EQ"
  extension** rather than a required, always-implemented pair. `StubRadioPlaybackEngine` and the watch's
  `WatchRadioPlaybackEngine` (still `AVPlayer`-backed; watchOS has no reason to move off it) get "no EQ"
  for free instead of stub implementations, and `PlaybackController.supportsEqualizer` lets the settings
  UI hide the control entirely on those engines rather than show one that does nothing.
- **Preset choice persists through `SettingsStore`** as a raw `Int` (`EqualizerPreset.rawValue`) rather
  than the `Playback` package's enum type, keeping `Persistence` free of a `Playback` dependency the way
  every other stored setting there already is.

## 2026-08-05 (CI caches the SwiftPM store; the ogg/vorbis artifacts aren't pinned by Package.resolved)

- **Both resolving jobs (`host-tests`, `build`) now cache the SwiftPM store.** Neither had any cache,
  so every run re-fetched the whole dependency graph — including AudioStreaming's two transitive
  `binaryTarget` packages, the ogg and vorbis xcframeworks, at ~5.6 MB zipped and ~22 MB unpacked
  *per resolving job*.
- **The reason this is more than a speed fix**: the artifacts are fetched live from third-party
  GitHub *release assets* (`github.com/sbooth/{ogg,vorbis}-binary-xcframework/releases/download/...`)
  on every cold resolve. Integrity is covered, by the chain the 2026-07-13 entry already described:
  `Package.resolved` pins each package by revision, that revision's manifest carries the
  `binaryTarget` SHA-256, and the downloaded zip must match it. Note the checksum lives in the
  *pinned manifest*, not in `Package.resolved` — a v3 lockfile records only `revision` and
  `version`, and `grep -c checksum` over every `Package.resolved` in this repo returns zero. What
  the chain does *not* underwrite is *availability*: delete or re-cut either release and CI breaks
  with no local copy to fall back on. This sharpens the provenance concession recorded under
  2026-07-13 (AudioStreaming): we already accepted trusting sbooth's builds; we had also, without
  saying so, accepted depending on them staying downloadable. A warm cache is the cheap half of the
  answer; self-hosted static xcframeworks would be the real one.
- **Correction to the 2026-07-13 AudioStreaming entry**, in the same spirit as the `#if DEBUG`/Pulse
  correction above it. That entry claims the `condition: .when(platforms: [.iOS])` gate means the mac
  host job "never fetches or links" AudioStreaming. *Links* is right; *fetches* is not. A platform
  condition applies to a **target** dependency — `.package(url:)` takes no condition (SwiftPM has no
  such API), so the repo is cloned and its manifest read unconditionally. Binary artifacts are then
  enumerated with no platform or condition filtering whatsoever; from SwiftPM's
  `Workspace+BinaryArtifacts.swift`, `parseArtifacts` walks
  `for target in manifest.targets where target.type == .binary` over root *and* dependency manifests.
  So `swift test` in `Packages/Playback` downloads both xcframeworks before running a suite that
  links neither. Same class of mistake as the Pulse one: assuming a source- or platform-level gate
  implies dependency-graph absence.
- **Confirmed by observation, not left as inference.** The cold-cache `host-tests` run on PR #127
  (run 422, job log 04:09:07Z) logged `Downloading binary artifact
  https://github.com/sbooth/vorbis-binary-xcframework/releases/download/0.1.2/vorbis.xcframework.zip`
  and the ogg equivalent — inside the **second** `swift test` step, which is `Packages/Playback`,
  the suite that links neither. The very next run, with the cache warm, logged `Fetching binary
  artifact … from cache (0.33s)` and `Cache hit occurred on the primary key, not saving cache`
  instead. That pair settles both questions at once: the platform gate does not spare this job the
  fetch, and the cache does eliminate it.
- **Cache keys fold in a toolchain fingerprint** (`swift --version` / `xcodebuild -version`, hashed)
  alongside the resolved-file hash. `xcode-27` is a rotating beta image and SwiftPM's
  manifest-compile cache is toolchain specific; keying the whole store on the toolchain is cheaper
  than reasoning about which parts of it survive an image bump. `restore-keys` falls back on the
  toolchain prefix so a `Package.resolved` change reuses the unchanged majority instead of
  re-fetching everything.
- **The `build` job caches `DerivedData/SourcePackages`, not `DerivedData`.** Xcode splits the work:
  downloaded artifacts land in the shared `~/Library/Caches/org.swift.swiftpm` store, while the
  per-workspace checkouts and resolved artifact tree live under the derived-data path. Both are
  restored. Build *products* are deliberately excluded — the Pulse symbol checks in this job have to
  reflect this commit's actual link result, and a cached `Products/` directory would quietly hollow
  them out.

## 2026-08-04 (UX pass: one discovery surface, and controls that mean one thing each)

A simplification pass over the shell and the three screens people actually spend time in, taking
Apple's Human Interface Guidelines as the arbiter rather than "it works". The recurring finding was
duplication that had become invisible from the inside: the same content reachable two ways, the
same accessibility branch written twice, the same failure rendered three ways.

- **The Browse tab is gone; Listen Now is the only discovery surface.** Browse and Listen Now issued
  the *same* `topStations` fetch and drew it twice — and Browse drew it twice again on its own
  screen, as a carousel of the first ten stations directly above a grid that began with those same
  ten. Its genre strip duplicated Search's. HIG's "one place for one thing" reading of tab bars is
  hard to satisfy when two tabs answer the same question, so Listen Now absorbed the station list as
  a **More Stations** section fed by `stations.dropFirst(carouselLimit)` — disjoint from the
  carousel above it, so nothing appears twice — and genre browsing consolidated into Search. Three
  tabs: Listen Now · Search · Favorites. Nothing was dropped, only de-duplicated: every station,
  genre, and control that was reachable before still is.
- **A genre chip now browses the genre instead of searching its name.** Search's chips set
  `query = genre.name`, which ran `searchStations` — so tapping "Jazz" returned stations *called*
  Jazz. `RadioDirectoryProviding.stations(inGenre:limit:)` (the tag query Browse was already using)
  is now what a chip calls, tracked by `SearchViewModel.activeGenre`. The name still lands in the
  field so the result set is labeled and the field's Clear button gets you out, and typing over it
  drops back to a name search. Chips render selected while their genre is showing, and `retry()`
  re-issues the same *kind* of request rather than silently downgrading a failed genre browse.
- **Recently Played on Listen Now is no longer a `List` inside a `ScrollView`.** The nested list
  existed only to get `swipeActions`, and a nested list has no intrinsic height, so it was given
  one: `count * 76 + spacing`. 76 pt is a guess about a row whose height is set by Dynamic Type, so
  at the first size step up the section clipped its last row. Dismissal moved to the row's context
  menu (with a matching VoiceOver custom action, since a context menu is invisible to it) — where
  iOS puts "remove this suggestion" anyway. The undo banner moved from `overlay(alignment: .bottom)`
  to `safeAreaInset(edge: .bottom)`: as an overlay it rendered underneath the tab bar's mini-player
  accessory, which is exactly where the bottom of that screen is.
- **Now Playing's transport row is Favorite · Play/Pause · Sleep timer.** Stop sat beside play/pause
  — one 8 pt gap between the control people tap constantly and one that ends the stream *and*
  dismisses the screen, in a player where pause already does the audible half of stopping. It moved,
  with "View in Apple Music", into an overflow menu on the trailing edge of the title block, which
  is also where the title moved: leading-aligned, because centered text with no anchor drifts as
  soon as a long station name and a long track title disagree about line count. AirPlay is alone on
  the bottom row and genuinely centered now, instead of centered by a `Color.clear` spacer
  counterweighting the sleep timer. The artwork's long-press menu went away with the ellipsis menu
  arriving — one discoverable path beats one discoverable and one hidden.
- **`shoutKitBackground` is the system grouped background, not a hand-mixed near-white/near-black.**
  A fixed pair of RGB values can't track what the system shifts underneath it — sheets, popovers,
  and elevated presentations, Increase Contrast, and the inset-grouped `List` style Favorites uses.
  Paired with a new `shoutKitCardBackground` (`secondarySystemGroupedBackground`) for `StationRow`,
  which was filling with `.background`: on the old canvas that read as a card, and on any surface
  the system paints `systemBackground` it was white on white.
- **The accent has two appearances.** One fixed blue (0.04, 0.44, 0.72) has to be dark enough to
  read as text on white, which makes it too dark to read as tinted text or a glyph on near-black —
  and it was doing both. Dark mode gets a lifted variant at comparable contrast; same for the
  favorited heart's `shoutKitHighlight`.
- **`glassControlBackground(in:)` is the one glass-or-material decision.** `GlassControlSurface`
  owned that branch and had **zero call sites**, while `StationRow` carried a hand-copied version
  under a comment promising it matched — the kind of promise that quietly stops being true. Both now
  call one view modifier, and the Listen Now undo banner uses `GlassControlSurface` itself, so the
  banner degrades under Reduce Transparency like every other glass control (as a bare
  `.regularMaterial` background it didn't).
- **`DirectoryUnavailableView` replaces three hand-rolled copies.** Listen Now, Search, and the
  genre strip each had their own `ContentUnavailableView` with the same icon, the same retry
  gating, and different minimum heights — so one failure looked like three different failures
  depending on where you were standing.
- **Deleted: `SpotlightCard` and `BrowseConfiguration`.** The featured-station hero had been behind
  a compile-time `false` since beta 1 for a reason its own comment stated — it's the first directory
  result, not editorial content, so it wasn't earning a 220 pt hero. Dead UI kept alive by a flag
  nobody was going to flip; `BrowseContent.spotlight` stays on the view model (it's tested, and
  costs nothing) so bringing an *earned* hero back doesn't start from zero. `GlassActionCluster`
  went the same way — a public wrapper around `GlassEffectContainer` with no callers.
- **Deliberately not done: renaming the `BrowseFeature` package.** The module now holds Listen Now
  and nothing named Browse, which reads oddly, but the rename touches five manifests and every
  import for zero behavior change. Left as a name that's a little wrong rather than churn that's
  entirely cosmetic.
- **Deliberately not done: removing the first-run welcome screen.** HIG is unenthusiastic about
  anything between launch and content, and this is a single screen with a single button. It states
  the one thing worth stating (no account, tap to listen) and never returns. Not the friction worth
  spending a behavior change on.

## 2026-08-03 (power review: what the app spends when nobody asked it to)

A pass over hardware efficiency and the power signals the platform offers. The finding was
uniform: the app reads **none** of them. `isLowPowerModeEnabled`, `thermalState`,
`NSProcessInfoPowerStateDidChange`, `NWPath.isExpensive`/`isConstrained`,
`allowsConstrainedNetworkAccess` — zero occurrences across the tree. Accessibility signals are
handled well (`accessibilityReduceMotion` / `reduceTransparency` are respected in
`HeroArtworkView`, `PlayingIndicator`, `AmbientArtworkBackdrop`, `StationRow`), so the gap is
specifically power, not system-signal awareness in general.

- **Speculative traffic now travels on its own session.** Everything shared one
  `URLSessionHTTPTransport.shared`, configured `.responsiveData` with expensive and constrained
  network access at their permissive defaults. That is right for a stream endpoint the listener is
  waiting on and wrong for artwork six rows below the fold: on Low Data Mode or cellular the app
  was spending the user's allowance on work they never asked for, at foreground priority.
  `speculativeConfiguration()` refuses constrained and expensive paths and asks for `.background`
  scheduling; `ArtworkThumbnailLoader.prefetch` uses it. Deliberately *not* applied to the row's
  own load, the directory, or playback — a visible row still fetches over the interactive session.
  The two compose because failures are never cached: a prefetch the network refuses simply leaves
  the artwork to load normally when the row appears.
- **Low Power Mode disables the two purely speculative paths outright** — station connection
  prewarming and artwork prefetch. Both trade radio time now against latency the listener may never
  benefit from, which is a good trade normally and the wrong one at 20% battery. Skipped in full
  rather than trimmed: warming three hosts instead of five still spends the radio for the same
  speculative reason.
- **Sampled per call, not observed.** Both sites are re-entered constantly (prewarm at launch,
  prefetch on every row appearance), so reading `ProcessInfo` at the decision point tracks a mode
  the user can toggle mid-session without any of the bookkeeping a
  `NSProcessInfoPowerStateDidChange` observer would need. An observer buys nothing here and is the
  kind of state that goes stale.
- **Deliberately not done: `UIDevice.batteryLevel` / `batteryState`.** Reaching for the raw level
  to make our own conservation policy would duplicate — and disagree with — the system's, which
  already accounts for charging state, thermals, and user intent. Low Power Mode *is* that signal;
  polling battery percentage is the anti-pattern it exists to replace.
- **Deliberately not done: thermal throttling.** `thermalState` is the right lever for sustained
  GPU or compute load, and this app has neither: `AmbientArtworkBackdrop` renders once per artwork
  change (no `repeatForever`), `PlayingIndicator` runs at ~8 fps and pauses on
  `scenePhase != .active` or Reduce Motion, and the only 1 Hz `TimelineView` is gated on
  `sleepTimer.isActive`. Decode is already bounded by ImageIO downsampling. Adding a thermal
  observer would be ceremony without a workload to throttle.
- **Background refresh needs nothing.** `BGTaskScheduler` already defers discretionary work in Low
  Power Mode at the system level; duplicating that check would be redundant.
- **Left open:** `AVAudioSession.setPreferredIOBufferDuration` is unset, so playback runs at the
  default IO buffer. A longer buffer means proportionally fewer render wakeups across a long
  background listen, which is the single largest remaining battery lever for a radio app — but it
  trades against resume latency and interacts with AudioStreaming's own buffering, so it wants
  device measurement rather than a guessed constant.

## 2026-08-03 (external iOS review: ATS, root gestures, a stranded spinner, untested bundles)

Four findings from an outside review of the whole tree. Each was invisible from inside the
codebase for the same reason — the code reads correctly and the mistake is one level down, in a
plist key, a gesture modifier's semantics, a statement's position, or a CI action that was never
invoked.

- **The ATS exception was a typo, so ATS was fully enforced.** Both Info.plists carried
  `NSAllowsArbitraryLoadsInMedia`, which is not an App Transport Security key — the real one is
  `NSAllowsArbitraryLoadsForMedia`. iOS ignored it silently, so every cleartext station was
  blocked, and no build or lint step could have caught it. Fixing the spelling wasn't enough for
  iOS, either: `...ForMedia` only covers AVFoundation's own media loading, and iOS playback runs
  through AudioStreaming, which fetches the stream with `URLSession`. So the iOS app now sets
  `NSAllowsArbitraryLoads` (and *only* that key — iOS ignores it outright when any of the narrower
  `...ForMedia` / `...InWebContent` / `...InLocalNetworking` keys are also present, which would
  have reintroduced the bug in a subtler form). The watch app keeps the narrow
  `...ForMedia` key, correctly spelled: `WatchRadioPlaybackEngine` plays through `AVPlayer` and the
  watch issues no other requests. Everything the app itself talks to remains https; the relaxation
  is for third-party stream endpoints, which are frequently http-only with no TLS endpoint at all.
  Considered and rejected: upgrading stream URLs to https the way
  `RadioBrowserDirectoryClient.artworkURL(from:)` upgrades favicons. That's fine for artwork, where
  the failure mode is a placeholder, but a station that doesn't serve TLS would simply stop playing.
- **`simultaneousGesture` on the root meant every horizontal drag also switched tabs.** The
  swipe-between-tabs gesture on `RootView` fired *in addition to* whatever the child gesture did,
  so dragging a `StationCarousel`, swiping a row to delete in Favorites or the Listen Now teaser,
  or using a `NavigationStack`'s interactive back-swipe all changed tabs once the drag passed 70pt.
  Removed rather than constrained: the only filter that would separate a tab swipe from those is
  "starts near a screen edge", which is the back-swipe's own trigger. Apple Music and the system
  `TabView` don't page between tabs either, so the removal matches the pattern the rest of the app
  already follows.
- **One statement above a guard could strand Search on its spinner forever.**
  `SearchViewModel.query`'s `didSet` cancelled the in-flight search *before* checking whether the
  trimmed query had actually changed. Any edit that trims to the same string — a trailing space, an
  autocorrection, a paste with surrounding whitespace — therefore killed the running search, and
  the duplicate guard then returned without re-issuing it. `performSearch` bailed on its
  cancellation check without publishing, so `phase` stayed `.searching` with nothing left to
  complete it. The cancel moved below the guard. The existing whitespace test passed throughout
  because it waited for the search to *finish* before adding the space; the new one holds the fake
  directory open so the edit lands while the search is genuinely in flight.
- **Four test bundles were maintained but never executed.** CI ran `swift test` for seven packages
  and `xcodebuild build` twice — and no `test` action anywhere. `ShoutKitTests`, `DesignSystemTests`,
  and `NowPlayingActivityCoreTests` can't build for the mac host (app target; UIKit; iOS-only
  manifests), so none of them ran in any job, and `ShoutKit.xctestplan` was inert. The Debug half of
  the `build` job now runs `xcodebuild test` against a concrete simulator instead of a bare build,
  and the test plan gained the two package suites. Folded into the existing job rather than added as
  a new one so the Debug app is still built exactly once; the Pulse symbol check reads the same
  build product either way.
- **The first run of that job immediately found a crash, and three tests are quarantined for it.**
  Decoding a `StationEntity` traps in `EntityProperty` (see #116): the type is both
  `@AppEntity(schema:)` and `Codable`, and the schema macro's synthesized property storage doesn't
  survive the synthesized `Codable` round-trip. Two `IntentSupportTests` cases and one
  `AppIntentsPathwayTests` case are `.disabled(…)` against it so the other suites can start gating
  merges now, rather than holding CI enforcement hostage to a production fix in Siri/Shortcuts code.
  A disabled test is visible in every run and the reasons name the root cause, so this is a marker
  rather than a sweep — but the marker only pays off if #116 actually gets picked up. Worth noting
  what the quarantine does *not* cover: `IntentStationCache.load()` is on the launch path, so if the
  diagnosis holds, a populated cache crashes the app at launch in shipped builds. That is a device
  check, not a CI one.

## 2026-07-31 (OS disruptions: what happens to a stream when the system takes over)

An audit of the interruption path — everything that happens when iOS takes the
audio session away and gives it back (call, alarm, Siri, another app, a
notification, a route change, an audio-server restart). Six defects and one
missing piece of session configuration, all in the same seam: the app was faithful
about *losing* audio and unreliable about getting it back.

- **A notification should duck live radio, not pause it.** The session is now
  configured with `setPrefersNoInterruptionsFromSystemAlerts(true)`, so ordinary
  system alerts lower this stream for their sound instead of interrupting it. That
  removes the whole class at the source: an alert that never becomes an
  interruption cannot leave playback paused. Genuine interruptions (calls, alarms,
  Siri) are unaffected — they still arrive, and are still handled below.
- **A hintless `.ended` now resumes, under three guards.** The old rule was "resume
  only if `AVAudioSessionInterruptionOptions.shouldResume` is set", which is
  Apple's letter but leaves the listener's station silent whenever iOS omits the
  hint — in a pocket or a car, the loudest failure this app has. Ignoring the hint
  entirely is worse (it steals the session back from whatever the listener
  started), so the resume is gated on all three of: the stream was running when the
  interruption began, no other app holds audio now (`isOtherAudioPlaying`, carried
  to the controller on the status enum rather than queried behind its back), and
  the interruption ended within `hintlessResumeWindow` (90 s). The window is the
  line between "the OS borrowed the session" and "the listener moved on"; a long
  interruption with no hint stays paused, which is the old behavior. Tuning it is a
  one-line change, and `PlaybackInterruptionTests` pins every branch.
- **Arming is per-interruption.** `resumeAfterInterruption` was only ever cleared
  on the paths that consumed it, so an interruption iOS never ended — it does not
  guarantee an `.ended` for every `.began` — left the flag set indefinitely. The
  *next* interruption to end with a resume hint then started audio from a station
  the listener had left paused. `handleInterruptionBegan` now disarms before
  re-arming, and only the `.playing`/`.buffering`/`.loading` branches arm at all.
- **A refused session activation is no longer silent.** `activateSession()` was
  `try? setActive(true)`, and the failure was routine: the system commonly refuses
  activation for a moment either side of a disruption. The engine then started (or
  "resumed") the player into a session it did not have — no audio, no callback, and
  the app reporting playing. Activation now returns whether it succeeded, retries
  on a short backoff (~3.5 s across four tries), and starts the player only once
  it is real; if it never becomes real the engine reports a *retryable* failure so
  the controller's existing bounded reconnect owns the next attempt instead of a
  new parallel retry mechanism.
- **A media-services reset is recoverable.** `mediaServicesWereResetNotification`
  was unobserved. When the audio server restarts, every audio object in the
  process is dead — including the `AVAudioEngine` inside AudioStreaming's player —
  and the session configuration is gone, so no retry of the *existing* player ever
  worked: playback stayed silent until the app was relaunched. The engine now
  rebuilds the player and reconfigures the session, then reports a retryable
  failure to rejoin through the reconnect path. Delegate callbacks are matched
  against the current player by `ObjectIdentifier` (`Sendable`, unlike the player)
  so a discarded engine finishing its teardown can't drive playback state.
- **A route disconnect only pauses what was playing.** The `.oldDeviceUnavailable`
  handler called `pause()` unconditionally, which reported `.paused` from an idle
  or failed state — silently rewriting a `.failed` into a pause with a play button,
  and cancelling a pending reconnect. It now checks the player is actually
  playing or buffering first.
- **Volume is deliberately still untouched.** The audit looked for it: the app
  reads no volume, renders no volume control, and shouldn't — system volume is the
  listener's, and ducking during an alert is the system's. What *was* missing on
  iOS was the `.longFormAudio` route-sharing policy (the watch engine already asked
  for it), which is what makes this app the system's long-form audio app for
  AirPlay 2 routing and shared-route volume handling. Set now, with a fallback to
  the plain category so a throwing `setCategory` can never be the reason a stream
  plays silently.
- **`PlaybackController+Interruptions.swift` and
  `AudioStreamingPlaybackEngine+Session.swift`.** Both changes pushed their files
  past the 400-line `file_length` limit (`swiftlint --strict`), so the interruption
  policy and the engine's session ownership each moved to a sibling file — the same
  remedy as the earlier `+Internals`/`+Recovery` splits, no lint-disable. The
  interruption policy in particular earns a named home: the two halves are
  asymmetric (a beginning is a fact to mirror, an ending is a decision), and that
  decision is the thing a future reader will want to find.
- **Not adopted: resuming when the app returns to foreground.** An interruption the
  system never ends leaves the station paused with a working play button, and
  auto-playing on foreground would mean audio the listener didn't ask for at the
  moment they picked up the phone for something else. The lock-screen and
  mini-player play buttons already recover in one tap.
- **Not adopted: suppressing `.notifyOthersOnDeactivation` during a reconnect
  gap.** Tearing down for a rejoin deactivates the session, which invites other
  apps to resume in the backoff window; the reconnect then takes it back. Fixing it
  means teaching `AudioOutput.stop()` the difference between "the listener stopped"
  and "we are about to rejoin", and the churn is inaudible today. Noted rather
  than done.

## 2026-07-30 (stations on disk: launch without waiting for the directory)

Reported from real use: opening the app before a drive, or on a weak connection,
meant watching "Tuning in…" before any station could be tapped — and when the
list did arrive it had reshuffled, because Radio-Browser's top-click ranking
drifts continuously. `CachingRadioDirectory` already coalesced Listen Now's and
Browse's launch fetches, but its cache was in-memory with a 60-second TTL, so it
contributed nothing to a cold launch: every process start began with a network
round trip, and no connection meant an error page instead of a station list.
`BackgroundRefreshController` was warming that same in-memory cache every four
hours, which died with the process that warmed it.

- **The snapshot is a separate tier, not a longer TTL on the existing one.**
  Successful `topStations`/`genres` fetches are now written to a
  `DirectorySnapshotStoring` (a JSON file), but `topStations(limit:)` and
  `genres()` deliberately still mean "what the directory says now" — they never
  serve the file. The saved copy is reachable only through the new
  `DirectoryDiscoveryCaching` seam. That separation is what lets a surface know
  whether it is showing live or saved content; folding the file into the existing
  calls would have made every result ambiguous, and the "showing saved stations"
  note unimplementable without guessing.
- **The stability window (6 h) is a decision not to fetch, not a decision to
  hide staleness.** Inside it, `BrowseViewModel.refresh()` renders the snapshot
  and stops — no request at all — so repeat launches in a day show a byte-identical
  list. That directly answers the "it does not change frequently" half of the
  request, and cuts directory traffic (Radio-Browser etiquette) rather than just
  hiding latency. Outside the window the snapshot still paints first and live
  content swaps in behind it, so the wait is gone either way. Pull-to-refresh and
  the 4-hourly background wake both bypass the window; `invalidateMemoryCache()`
  exists because otherwise the 60-second in-memory window would answer a
  pull-to-refresh without going anywhere near the network.
- **A failed fetch no longer replaces a usable list with an error page.** Saved
  stations outlive it, with a one-line note explaining they aren't live. The
  error page is now reserved for a screen with nothing on it — which, after the
  first successful launch, means never. The same guard covers an
  answered-but-empty directory response: it can report "No Stations" only when
  there is nothing to fall back to.
- **Snapshots are scoped by source identity** (`radio-browser;country=US;language=en`,
  or `shoutcast`), evaluated per read and write rather than captured at
  construction, because `MutableRadioBrowserGeoFilterProvider`'s filter changes at
  runtime. Without it, travelling — or toggling the geo-stations flag — would serve
  another region's stations for up to the stability window. A mismatch reads as
  "no snapshot", so the content is simply refetched.
- **Application Support, not Caches**, even though the content is regenerable and
  Caches is the conventional home for it. The whole point of the file is to be
  there on the launch where the network isn't, and the system may evict a Caches
  directory at any time. It's excluded from backup instead (per-file, not on the
  shared `ShoutKit/` directory — the diagnostics database lives there too and its
  backup policy isn't this type's to decide). The file is a few KB.
- **Versioned in the file name** (`DiscoverySnapshot.v1.json`) rather than with a
  schema field: a future shape change simply finds no file and refetches, and
  decode failures already degrade to "no snapshot" on the same path as a first
  launch.
- **Not persisted: search results and per-genre station lists.** Both are
  user-driven, keyed by arbitrary strings, and neither is on the path being fixed
  (the wait at launch). Tapping a genre chip still needs the network, and still
  says so. Favorites and recents were already offline — they're SwiftData-backed —
  so the mini-player and Favorites tab were never part of this problem.

## 2026-07-24 (resume must never be a silent no-op)

Reported from real use: after pausing, tapping play did nothing at all — no
audio, no error, no state change — and the only way back was switching stations
and returning. `AudioPlayer.resume()` (AudioStreaming 1.4.4) returns immediately
unless the library's *own* internal state is exactly `.paused`, and it reports
nothing when it declines. `AudioStreamingPlaybackEngine` was reporting `.paused`
to the controller unconditionally, so any drift between the two states produced a
`.paused` the controller could never leave: `output.resume()` kept poking a
player that had already moved on. Two drift sources found — the system stops the
audio engine for an interruption (call, Siri, alarm) without informing
AudioStreaming, and the library's end-of-stream path (which a live stream reaches
whenever the server closes the connection) leaves it `.stopped`, a transition the
engine's `audioPlayerStateChanged` switch was discarding. `play(url:)` recreates
the audio entry from scratch, which is why picking another station cleared it.

- **Fixed at the source, then guarded at the layer above.** The engine now
  rejoins the stream itself when the player isn't resumable (`player.state !=
  .paused`), and surfaces an unrequested `.stopped` as a retryable
  `.streamFailed` so a dropped live stream reaches the existing bounded
  reconnect instead of showing a dead stream as playing. On top of that,
  `PlaybackController` arms a **resume watchdog**: if `state` hasn't left
  `.paused` within `resumeWatchdogTimeout` (default 2 s, injected like the other
  hygiene windows), it tears the player down and rejoins. Belt *and* braces
  deliberately — the same silent-refusal shape exists in
  `WatchRadioPlaybackEngine` (`AVPlayer.play()` does nothing for an ended or
  failed item), and the watchdog covers any future `AudioOutput` without each
  backend having to re-learn the lesson. Recovery is orchestration, so it belongs
  to the controller, consistent with the 2026-07-10 reconnect entry.
- **The controller now keeps the output's state in step rather than only its
  own.** `handleInterruptionBegan` calls `output.pause()` (and, in the `.loading`
  window where the stream has started but no status has landed, `output.stop()`
  instead of silently dropping the flag). A state machine that narrates a pause
  its player never heard about is the bug class, not an implementation detail.
- **Engine-side failure reports are deduped per stream.** One collapse can
  surface as both an `AudioPlayerError` and a `.stopped` transition, and each
  report the controller sees spends another reconnect attempt. A stop the player
  took *because of* an error still defers to `audioPlayerUnexpectedError`, which
  carries the classified reason.
- **`PlaybackController+Recovery.swift`.** The watchdog pushed
  `PlaybackController+Internals.swift` past the 400-line `file_length` limit
  (`swiftlint --strict`), so the timer-driven housekeeping and recovery (paused
  release, resume watchdog, stall ceiling, bounded reconnect) split into a
  sibling file — same remedy as the 2026-07-10 `+Internals` split, no
  lint-disable. New coverage lives in `PlaybackResumeRecoveryTests` for the same
  reason: folding it into the existing suites walked their bodies up toward the
  `type_body_length` limit.
- **Not adopted: making every resume a restart.** Live radio has no position to
  preserve, so unconditionally re-playing on resume would also be *correct* — but
  it spends a re-buffer on every pause/play, including the common case where the
  player is perfectly resumable. The watchdog pays that cost only when the fast
  path actually fails.

## 2026-07-18 (0.3.0 QA-checklist outcomes: streaming intents, artwork caching)

- **Streaming intent responses ("still working…") — not adopting.**
  `PlaybackController.play(_:)` is fire-and-forget: it kicks off endpoint
  resolution + buffering and returns synchronously, so `PlayStationIntent.perform()`
  returns "Playing …" immediately and never blocks on a resolve-then-buffer
  window. `WarmupRadioAudioQueueIntent` already prewarms the socket. A streaming
  response would only add value if `perform()` awaited first-audio — which is
  worse for headless Siri playback (Siri would wait on the buffer). Revisit only
  if the play intent ever becomes await-until-playing.
- **`AsyncImage` HTTP-caching free win — confirmed, no change.** Radio-Browser
  favicons ship `cache-control: max-age=31536000` + `etag`, so the shared
  `URLCache` caches them. Station artwork already routes through `URLCache`
  (`.returnCacheDataElseLoad`) in `ArtworkThumbnailLoader`/`ArtworkLoader` — the
  app uses those, not `AsyncImage`, for list rows. The `NSCache` tier holds
  *decoded* thumbnails (not raw bytes), so it's complementary to `URLCache`, not
  redundant caching to drop.

## 2026-07-18 (App Intents Testing + first app-hosted test target)

Adopted the iOS 27 **App Intents Testing** framework for the Siri intents, which
required standing up the project's **first app-hosted unit-test target**
(`ShoutKitTests`) — the intents live in the app target and App Intents testing
resolves the app's extracted metadata, so it can't be a SwiftPM package suite
like the rest of the tree.

- **Two files, two levels.** `IntentSupportTests` is fast, offline, unit-level
  coverage of the pure logic (`StationEntity` ↔ `Station` round-trip, the schema
  enums' `caseDisplayRepresentations`, `IntentStationCache` dedup/capacity) via
  `@testable import ShoutKit`. `AppIntentsPathwayTests` uses `AppIntentsTesting`'s
  `IntentDefinitions` to drive `StationEntityQuery.suggestedEntities()` through
  the real system pathway (curated seed → suggestions), the way Siri/Spotlight
  would.
- **Deliberately no `perform()` test of `PlayStationIntent`.** Its `perform()`
  starts real playback (audio session + network stream); asserting on the
  entity-query pathway exercises the framework without those side effects. The
  pathway test also avoids the live `entities(matching:)` directory search so it
  stays deterministic/offline.
- **Runs on a host, not `swift test`.** The target is added to
  `ShoutKit.xctestplan` alongside the package suites. It builds green
  (`xcodebuild build-for-testing`), but this sandbox and the current CI can't run
  app-hosted xctest (the xctest agent SIGSEGVs; see [[shoutkit-ci-xcode27]]), so
  the suite is validated by **Cmd+U in Xcode** for now — not wired into CI.
  Confirmed green via Cmd+U on 2026-07-18.
- **Caveat:** `IntentDefinitions` looks types up by string identifier (defaults
  to the Swift type name, e.g. `"StationEntity"`). Compiles regardless; if the
  pathway test traps at runtime, the identifier string is the thing to adjust.

## 2026-07-18 (iOS 27 MediaSession now-playing selection)

`PlaybackController`'s production convenience init now selects the system
now-playing surface by OS version instead of hardcoding the legacy path.

- **`makeSystemNowPlayingCenter()` returns `MediaSessionNowPlayingCenter` on
  iOS 27+ (typed `MediaSession` + `RadioContent`) and `NowPlayingCenter` on
  iOS 26** (the `MPNowPlayingInfoCenter`/`MPRemoteCommandCenter` bridge). The
  `MediaSessionNowPlayingCenter` implementation already existed; this wires it in.
- **Availability-based, not a feature flag.** The 0.3.0 plan calls for exactly a
  `#available(iOS 27, *)` switch with a "one-line revert" escape hatch, so the
  fallback is deleting the `#available` branch — not a runtime toggle. Both
  implementations sit behind `NowPlayingPresenting`, so the controller, its tests,
  and the fakes are untouched.
- **Guarded by `#if canImport(NowPlaying)`** so the package still builds on SDKs
  without the framework (it collapses to legacy). Verified `NowPlaying.framework`
  is present in the iphoneos 27 SDK, so the branch is live on device.
- **On-device parity verified** on an iPhone 17 Pro (iOS 27), 2026-07-18: lock
  screen, Control Center, Dynamic Island transport (incl. landscape), artwork,
  station switch, and ad-break suppression all behaved with no regressions vs.
  the legacy path. This completes the 0.3.0 MediaSession workstream.

## 2026-07-18 (list artwork prefetch)

Browse/Search station lists now prefetch upcoming rows' artwork so scrolling
doesn't stall on a cold decode as each row appears.

- **Warmed the existing custom pipeline, not a formal list-prefetch API.**
  Artwork loads through `ArtworkThumbnailLoader` (ImageIO downsample →
  `NSCache`), not `AsyncImage`, so the stall to remove is the per-row
  fetch+decode, and the fix is warming that cache ahead of time. A new
  fire-and-forget `ArtworkThumbnailLoader.prefetch(_:maxPixelSize:)` does exactly
  that; rows call `.prefetchStationArtwork(after:in:)` (DesignSystem) with a
  6-row look-ahead from each row's `onAppear`.
- **Added in-flight coalescing (a small actor) to the loader.** Without it, a
  prefetch and the row's own `.task` for the same artwork would race into two
  fetch+decodes. Callers now share one in-flight `Task` per cache key; the entry
  is dropped on completion so a later miss re-fetches rather than pinning a stale
  result (the decoded bitmap lives in the `NSCache`, not the coalescer).
- **Shared the decode size so prefetch and row hit the same cache key.**
  `StationArtworkView.listSize` (56 pt) is now the single source of truth for the
  row artwork size and the prefetch's `maxPixelSize` (× display scale), so a
  prefetch can't miss the row's later request over a size mismatch.

## 2026-07-18 (Home Screen quick-play widget)

A configurable Home Screen widget that plays a chosen favorite in one tap.

- **The widget opens a `shoutkit://station?...&autoPlay=1` deep link via
  `.widgetURL`, not a headless `AudioPlaybackIntent`.** The deep link already
  carries the full station snapshot and is the same path Shortcuts/notifications
  use, so playback needs no shared audio stack in the extension — it reuses
  `StationLink` + `StationLaunchRouter` + `RootView.handle(_:)` unchanged. This
  matches the watch complication's `widgetURL` pattern. A `Button(intent:)`
  headless play was rejected for v1 because it would drag `AppDependencies` (the
  whole app graph) into the widget process.
- **Configuration is `AppIntentConfiguration` with a `WidgetConfigurationIntent`
  (`SelectFavoriteStationIntent`) + a lightweight `FavoriteStationAppEntity`**,
  per the roadmap's "favorite station as an intent-configured parameter." The
  entity/query read *only* the App Group snapshot, so the picker resolves without
  the app's dependency graph. Unset selection falls back to the first favorite.
- **The app mirrors favorites to the widget through the existing App Group
  (`group.com.cascadiacollections.shoutkit`)**, via a new dependency-free
  `QuickPlayFavoritesStore` in `NowPlayingActivityCore` (already linked by both
  the app and the widget), mirroring `LiveActivityArtworkStore`'s
  container/override pattern. `RootView` republishes on any favorites change
  (`onChange` over a station-id signature, so add/remove/**reorder** all trigger)
  and reloads the timeline via `WidgetCenter`. The app target gained a direct
  `NowPlayingActivityCore` product dependency (it previously linked only
  `NowPlayingActivityKit`).
- **v1 renders a glyph + name/genre, no artwork.** Home Screen widgets can't
  fetch remote images, and staging per-favorite PNGs (as the Live Activity does
  for the single current track) isn't worth it for a station picker yet.

## 2026-07-16 (watchOS companion app)

- Chose **watch-native streaming** for the first Apple Watch companion instead of relaying audio from the phone. `PlaybackController` already only depends on the `AudioOutput` and `NowPlayingPresenting` seams, so a tiny watch-local `AVPlayer` engine reuses the same controller and `RecentStation` snapshots without adding a WatchConnectivity relay protocol or a paired-device availability state machine.
- Kept the watch surface intentionally narrow: a recent-stations list, a minimal now-playing controller, and a complication that deep-links straight into "play last station." That keeps the first implementation small while making the watch's audio-ownership model obvious in code.

## 2026-07-16 (Siri warmupAudioQueue prewarm hook)

The deferred `AppSchema.audio.warmupAudioQueue` hook from the 2026-07-15
latency pass is now implemented. A public iOS 27 beta doc mirror confirmed the
schema's shape: **`audioEntity` + `playbackAttributes` as inputs, returning
`WarmupAudioQueueResult` as the value** — notably *without* the
`queueLocation`/`warmupAudioQueueResult` parameters that belong to
`.audio.playAudio`.

- **`WarmupRadioAudioQueueIntent` resolves the target station through the
  app's existing `RadioDirectoryProviding.streamEndpoint(for:)` path before
  prewarming**, instead of trusting the snapshotted `preferredStreamURL`
  blindly. That keeps Siri warmup aligned with the same stream-endpoint logic
  playback already uses (preferred URL short-circuit where available, directory
  resolution where not).
- **The intent reuses `StationConnectionPrewarmer` directly** and returns a
  payload-free `WarmupAudioQueueResult`. The prewarm effect is OS-level DNS/TCP/TLS
  warmth, not queue state stored in-app, so `PlayRadioAudioIntent` still
  doesn't need to inspect the optional `warmupAudioQueueResult` it receives
  later.

## 2026-07-15 (network/playback latency pass)

A latency audit of the directory HTTP stack and the tap-to-audio path drove a set
of OS-level optimizations. Findings that shaped the work: favorites/recents
already skip the directory round-trip via snapshotted `preferredStreamURL`; the
biggest remaining costs were cold-start directory serialization + a 12s mirror
timeout, endpoint re-resolution on every reconnect, and no connection prewarming
of the user's own stations.

- **Interactive `RetryPolicy` (5s timeout) for Radio-Browser discovery**, vs. the
  12s `.default` kept for SHOUTcast/background. A dead first mirror now fails
  over ~2.4× sooner. Timeout is per-request (`URLRequest.timeoutInterval`), so
  this needed only a new policy constant, not session surgery.
- **Latency-tuned shared `URLSession`** (`URLSessionHTTPTransport.interactiveConfiguration()`):
  `waitsForConnectivity = false` (fail fast into our own mirror/retry logic
  instead of URLSession silently parking a request) + `networkServiceType =
  .responsiveData`. Installed as `shared` at bootstrap; Debug's Pulse session is
  built from the same config so behaviour matches Release.
- **Concurrent top-stations + genres** in `BrowseViewModel.refresh()` via
  `async let` (were serial). Genres stays non-fatal (folded into a returned
  optional error); top-stations stays fatal. Un-awaited genres auto-cancels on
  the empty/failure paths.
- **Reconnect reuses the resolved endpoint** (`PlaybackController.resolvedEndpoint`)
  instead of re-running resolution each backoff attempt — matters for SHOUTcast
  (`.pls` fetch+parse) and byuuid re-resolves. Cleared on a fresh `play(_:)` so a
  new choice always re-resolves.
- **`RecentStation.playCount`** (additive migration, like `isHiddenFromListenNow`)
  incremented in `logRecent`'s existing-match branch. `playedAt` is overwritten
  each play, so there was previously *no* frequency signal — only recency. This
  gives a real "well-trafficked" ranking.
- **Launch-time connection prewarming** (`StationConnectionPrewarmer`, in Playback):
  opens and immediately tears down an `NWConnection` to the top few
  most-played/favorited stations' hosts (`LibraryStore.prewarmStreamURLs`),
  priming the process-wide DNS cache + TCP/TLS path state so the first tap skips
  the cold handshake. Connection-level, not an HTTP GET — costs a handshake, not
  a download; the OS DNS warmth is shared with AudioStreaming's own socket. Gated
  behind a new internal `prewarmStations` flag, default off, fired as a detached
  utility task alongside the existing Spotlight-index task.
- **Deferred: the Siri `warmupAudioQueue` schema intent.** The platform-native
  "prewarm before playAudio" hook exists in `AppSchema.audio`, but its required
  shape is undocumented (would need the same build-error iteration playAudio
  took), and Siri routing itself isn't yet confirmed working on-device. The
  launch prewarmer delivers the same DNS/TLS warmth without that risk; revisit
  the Siri intent once routing is verified.

## 2026-07-15 (iOS 27 floor raised; real `AppSchema.audio` Siri domain adopted)

Reverses the 2026-07-06 entry below: the deployment floor is now **iOS 27**
(was 26) across every package (`Package.swift` platforms + `swift-tools-version:
6.4`, since `.iOS(.v27)` requires it) and the app target
(`IPHONEOS_DEPLOYMENT_TARGET`). Reason: a bare "Hey Siri, play ⟨station⟩
radio" (no "on ShoutKit") wasn't resolving — `StationEntity: IndexedEntity`
makes Siri able to look a station up once it knows to ask ShoutKit, but
doesn't register ShoutKit as a *radio* content provider, so an app-name-free
utterance had no reason to route here over Apple Music. That registration
requires the real `AppSchema.audio` domain schema, which is iOS-27-only.

Also worth noting: by the time of this change, `AssistantSchema`/`@AssistantEntity`/
`@AssistantIntent` (what the 2026-07-06 entry deferred to) are themselves
`@available(*, deprecated, renamed: "AppSchema")` in the iOS 27 SDK — superseded
by `@AppEntity(schema:)`/`@AppIntent(schema:)` before this project ever adopted
them. So this is a fresh implementation against the current API, not a
revival of the deferred one.

- **`StationEntity` adopts `@AppEntity(schema: .audio.liveRadioStation)`**,
  replacing the plain `AppEntity` conformance. The schema requires two
  additional properties beyond what `IndexedEntity` needed: `title: String`
  (computed from the existing `name`) and `providerName: String?` (`nil` —
  ShoutKit doesn't track a station's parent network separately from the
  station itself).
- **Two separate `PlayStationIntent`-shaped intents, not one**, because
  `AppShortcutPhrase` can only bind plain `AppEntity`/`AppEnum` parameters —
  confirmed by an explicit framework diagnostic ("'AppEntity' and 'AppEnum' are
  the only allowed types for 'audioEntity'"), not just a Swift type-inference
  gap. `PlayStationIntent` (unchanged in shape) keeps powering the existing
  "Play ⟨station⟩ on ShoutKit" `AppShortcut` phrase. The new
  `PlayRadioAudioIntent` adopts `@AppIntent(schema: .audio.playAudio)` and is
  deliberately absent from every `AppShortcut` phrase — its only job is
  passive registration, so the system's own "Play Audio" Siri domain can
  dispatch a bare, app-name-free utterance straight to it via
  `StationEntity`'s Spotlight index. Both intents call the same
  `PlaybackController.play(_:)`.
- **`audioEntity: AudioItem`, a `@UnionValue` enum with one case
  (`.liveRadioStation(StationEntity)`)**, not `StationEntity` directly — the
  schema's `audioEntity` parameter is a fixed union across every content kind
  the `.audio` domain supports (songs, albums, podcasts, live radio, …); a
  `@UnionValue` enum is how a single app opts into just the cases it plays.
  Confirmed by compiler diagnostic listing the full `Schema<SongEntity> |
  Schema<AlbumEntity> | … | Schema<LiveRadioStationEntity> | …` union — trying
  to pass `StationEntity` there directly fails to typecheck.
- **`queueLocation`, `warmupAudioQueueResult`, `playbackAttributes` all take
  the schema's "nothing to report" value** — required parameters for apps
  with a real play queue; ShoutKit has none (switching stations is immediate
  replacement, not enqueueing). Their exact required shape (which fields must
  be `Optional`, which must not; that `playbackAttributes` is `Set<Enum>` not
  a bare enum; the extra enum cases each schema enum requires, e.g.
  `PlaybackAttributes` needs `.shuffle`/`.repeat` even though ShoutKit only
  ever uses `.none`) came from iterating on real `xcodebuild` macro-expansion
  diagnostics against the on-disk iOS 27 SDK, not from documentation — this
  schema surface has no public reference material yet.

## 2026-07-13 (dependency-review follow-ups)

Follow-ups from an adversarial review of the three-dependency branch, applied
before merge:

- **Dependabot's swift entries collapsed into one multi-directory block**
  covering every manifest with a remote dependency (the old three-entry list
  predated Playback/BrowseFeature/SearchFeature/DebugSupport gaining remote
  deps and its "only three packages" comment had gone stale). A `groups`
  config bundles Factory bumps into one PR: Factory is `exact`-pinned in four
  manifests, and an ungrouped bump of a single one would leave SwiftPM with
  unresolvable conflicting exact pins.
- **swift-numerics attributed** in `THIRD_PARTY_LICENSES.md` and the in-app
  Licenses screen. It's transitive-only (swift-algorithms' `RealModule`), but
  the project's stated policy is to attribute what's in the shipped dependency
  graph, and every other transitive (ogg/vorbis) already was.

## 2026-07-13 (Pulse adopted for debug-only network inspection)

- Adopted **Pulse 5.2.3** (MIT, `kean/Pulse`) for debug network inspection —
  the `Pulse` product only (not `PulseProxy`'s method-swizzling auto-logger, nor
  `PulseUI`'s viewer — no in-app UI was added this pass, see below). Listed
  under `THIRD_PARTY_LICENSES.md`'s dev-tools section, not the runtime table,
  since by design it never ships in Release. Debug builds *do* carry it — and
  testers receive Debug builds, and MIT's notice requirement has no
  debug-builds exemption — so the in-app Licenses screen shows a
  `#if DEBUG`-gated Pulse entry.
- Pulse is declared only by **`Packages/DebugSupport`**, a small app-side
  package that only the app target links — never by RadioDirectory or any other
  reusable MIT package, so external consumers of those packages don't fetch or
  build inspection tooling just to use a directory client. Every Pulse
  reference lives in one file, `DebugSupport/DebugNetworkInspection.swift`,
  wrapped end to end in `#if DEBUG` (including the `import Pulse` itself) —
  auditing "is Pulse entirely gated" only requires reading that one file. The
  seam it uses: `URLSessionHTTPTransport.installSharedSession(_:)` (first
  install wins, and it must precede the first network call —
  `AppDependencies.bootstrap()` calls it first thing), which swaps the session
  behind `URLSessionHTTPTransport.shared` for one wired with
  `URLSessionProxyDelegate`. Since Radio-Browser, SHOUTcast, and artwork
  downloads (`ArtworkLoader`, `NowPlayingCenter`) all default to that one
  shared transport, the single seam covers all of them without touching any of
  those call sites. `AlbumArtLookup`'s separate, short-timeout iTunes-lookup
  session is intentionally left alone — out of scope for "Radio-Browser and
  artwork requests."
- No in-app viewer was added (`PulseUI`'s `ConsoleView` or a Settings debug
  entry): the task's acceptance bar was the logging proxy plus a Debug/Release
  presence check, and a viewer screen wasn't asked for — logs are still
  inspectable via Pulse's remote/Mac companion tooling. Revisit if a
  discoverable in-app console turns out to be worth the added surface.
- **Correction, found the hard way**: `#if DEBUG`-gating Pulse's Swift call
  sites does *not* keep Pulse's own compiled module out of the Release binary.
  SPM's dependency graph is configuration-independent —
  `PackageDescription.TargetDependencyCondition.when` only takes
  `platforms:`/`traits:`, never a build configuration (checked directly against
  swift-package-manager's source; there's no such API at any shipped tools
  version) — so a declared `.product(...)` dependency links into every
  configuration that consumes it, regardless of whether any surviving
  (post-preprocessor) source references it. CI's first Release build proved
  this empirically: `nm` found `NetworkLogger` in the Release binary even
  though the Release compile of `RadioDirectory` genuinely had no `-DDEBUG`
  flag. A follow-up commit tried `condition: .when(configuration: .debug)` —
  that parameter doesn't exist in `PackageDescription` and doesn't compile.
  What `#if DEBUG` *does* guarantee, and what actually matters: none of
  Pulse's logging/proxy code ever runs in Release — behaviorally, it's
  identical to Pulse not being there. Its compiled-but-unreferenced module may
  still be physically present in the Release binary; achieving true binary
  absence would need Xcode-project-level linking changes beyond what a local
  Package.swift can express, which is out of scope here.
- `ci.yml`'s `build` job builds both Debug and Release against a shared
  `-derivedDataPath` (Debug/Release each get their own
  `Products/<Config>-iphonesimulator` output, but package resolution and
  unchanged modules are reused across the pair) and `nm`-checks each binary
  for a Pulse-specific symbol (`NetworkLogger`): a hard failure if it's
  *missing* from Debug (that would mean the proxy isn't actually wired up),
  and a non-blocking, informational report either way for Release (per the
  correction above, present-but-unused there is expected, not a bug). Bumped
  the job's timeout accordingly (30 → 45 min) since building the app twice
  roughly doubles its wall time.

## 2026-07-13 (AudioStreaming adopted as the playback engine)

- Adopted **AudioStreaming 1.4.4** (MIT, `dimitris-c/AudioStreaming`) as the concrete
  `RadioPlaybackEngine` (see the 2026-07-13 Factory entry below), backed by its
  `AudioPlayer` (`AVAudioEngine`). `Container.radioPlaybackEngine`'s default now
  constructs `AudioStreamingPlaybackEngine` on iOS; `PlaybackControllerPlatform`'s
  production initializer resolves it via `Container.shared.radioPlaybackEngine()`
  instead of constructing `AVPlayerAudioOutput()` directly. `AVPlayerAudioOutput`
  itself was **deleted** rather than kept as an unwired shadow engine: two
  parallel engines with duplicated session/interruption handling is silent rot,
  tests and previews already run on `StubRadioPlaybackEngine`, and git history
  keeps it recoverable if an AVPlayer fallback is ever genuinely wanted.
- AudioStreaming transitively pulls `ogg-binary-xcframework` and
  `vorbis-binary-xcframework` (both BSD, Xiph.org) for its Ogg Vorbis codec
  support — unavoidable if adopting AudioStreaming at all, since that codec
  bridge is baked into the library rather than an optional add-on. Recorded in
  `THIRD_PARTY_LICENSES.md` and the in-app Licenses screen alongside
  AudioStreaming itself. One accepted tradeoff, noted for honesty: these are
  *prebuilt binaries*, so the integrity chain is closed (manifest revision →
  SHA-256 checksum → artifact, locked by `Package.resolved`) but provenance is
  trust-based — we trust sbooth's builds were produced from the Xiph sources
  they claim. A small reproducibility concession for a FOSS project; rebuild
  from Xiph source ourselves if it ever stops being acceptable.
- AudioStreaming doesn't touch `AVAudioSession` itself (by design, per its own
  source), so `AudioStreamingPlaybackEngine` owns session activation and
  interruption/route-change handling directly — mirroring `AVPlayerAudioOutput`
  line for line — rather than assuming the library does it. Both stay behind
  `#if canImport(UIKit)`, and the `Playback` package's SPM manifest mirrors that
  gate with `condition: .when(platforms: [.iOS])` on the AudioStreaming product
  dependency, so the mac host test job (`swift test`) never fetches or links it.
- Added a conservative `SongTitleFilter` (pure, in `Playback`) applied in
  `PlaybackController.handleTrackInfo` before a parsed ICY track reaches
  `nowPlaying`/`onTrackHeard` — shared by both playback engines, since both feed
  `ICYMetadataParser` output through the same call site. Rejects only on a
  positive junk signal (a URL, the station's own name, promotional copy, or a
  bare single-word ID token); everything else passes through. A rejected update
  is dropped, not blanked, so the previous good track stays on screen.
- Added `StationNameFormatter` (`RadioDirectory`) to clean up station names at
  ingestion — Radio-Browser and SHOUTcast names arrive with underscores standing
  in for spaces and bracketed/parenthesized clutter tags (`[HD]`, `(128k)`).
  Applied once, at `RadioBrowserDirectoryClient.station(from:)` and the
  SHOUTcast SAX mapping, so every consumer (search, browse, the song-title
  filter's station-name comparison) sees the same clean name.

## 2026-07-13 (Factory adopted for dependency injection)

- Adopted **Factory 3.3.1** (MIT, `hmlongco/Factory`) as a `Container`-based DI seam ahead of the
  playback-engine swap (AudioStreaming) and debug network logging (Pulse) landing in later phases —
  both need a registration point that can flip from a stub/AVPlayer default to a real implementation
  without touching call sites. Import is `FactoryKit` (the module was renamed from `Factory` in the
  3.x line); the package itself is still named `Factory`.
- Two registrations so far: `Container.radioDirectory` (`RadioDirectory` package, defaults to
  `RadioBrowserDirectoryClient()`) and `Container.radioPlaybackEngine` (`Playback` package, defaults
  to a new `StubRadioPlaybackEngine` — a placeholder for the `AudioStreaming`-backed engine landing
  next). Both use `.onPreview`/`.onTest` to force `PreviewRadioDirectory`/the stub in non-production
  contexts, and `.scope(.singleton)` so the app shares one instance.
  `AppDependencies.bootstrap()` overrides `radioDirectory` with the real decorated (preferred +
  caching) instance via a free function (`registerProductionRadioDirectory`) kept in the
  `RadioDirectory` package, so the app target itself never needs to import `FactoryKit` directly.
- `BrowseViewModel`/`SearchViewModel` now default their `directory` initializer parameter to
  `Container.shared.radioDirectory()` instead of direct instantiation (`PreviewRadioDirectory()` /
  a required parameter). `RootView` no longer threads a `directory` instance through three call
  sites — Factory resolves it instead.
- `RadioPlaybackEngine` (`Playback` package) is `AudioOutput` with no new requirements — a marker
  protocol so a future concrete engine can satisfy both the existing `PlaybackController` seam and
  the new Factory registration. `PlaybackControllerPlatform`'s production wiring still constructs
  `AVPlayerAudioOutput()` directly for now; the swap to a Factory-resolved engine happens once a
  real implementation exists.

## 2026-07-12 (App Intents entity schemas + typed playback failures)

Two 0.3.0 workstream items, picked up together since both mirror an existing pattern
(`RadioDirectoryError`) rather than introducing a new one:

- **`StationEntity: IndexedEntity`, not the `AssistantSchema` macros.** The 0.3.0 plan's
  Workstream B calls for "entity schemas so Siri discovers app content through Spotlight's
  semantic index." The iOS 27 SDK has two distinct mechanisms here: `IndexedEntity`
  (`attributeSet: CSSearchableItemAttributeSet`, available since iOS 18) and the new
  `@AssistantEntity`/`@AssistantIntent` macros, which generate conformances gated
  `@available(iOS 27, *)` and expose a purpose-built `LiveRadioStationEntity` schema under
  `AppSchema.audio`. The macro route is the more complete answer, but its generated extension
  is `@available(iOS 27, *)` on the type itself — attaching it to `StationEntity` would make the
  type (used as a plain `@Parameter` on `PlayStationIntent`, which must build for the iOS 26
  floor) unavailable below iOS 27. Raising the deployment target for this is explicitly out of
  scope per the 2026-07-06 iOS 27 adoption entry. So this change adopts only `IndexedEntity`
  (buildable at iOS 26) and pushes known stations into Spotlight's index via
  `CSSearchableIndex.indexAppEntities(_:)`, called once per launch from
  `AppDependencies.bootstrap()`. Revisit the `AssistantSchema` macros when the floor moves to
  iOS 27.
- **Indexed once per launch, not on every favorite/recent change.** `StationEntityQuery`
  already has `knownStations()` (favorites → curated → recents → the Shortcuts search cache);
  `indexKnownStationsForSpotlight()` reuses it verbatim. A favorite toggled mid-session doesn't
  re-index until the next launch — accepted for v1, same "best effort" category as the
  album-art lookup's next-track-only lock-screen catch-up (2026-07-09 entry).
- **`PlaybackError` mirrors `RadioDirectoryError`'s shape exactly**: `Error, Equatable,
  LocalizedError, Sendable`, an `errorDescription`, and an `isRetryable`. `PlaybackState.failed`
  and `AudioStatus.failed` moved from a raw `String` to this type (`.streamFailed(String)` for
  the one `AVPlayerItem` KVO failure site, `.directory(RadioDirectoryError)` for endpoint
  resolution failures). This closes the last stringly-typed error surface named in the 0.3.0
  plan (Workstream E) and lets `handleResolutionFailure` ask `playbackError.isRetryable`
  instead of inline-checking `(error as? RadioDirectoryError)?.isRetryable == false`. No call
  site destructures the associated value except `NowPlayingView`'s status badge (now reads
  `error.errorDescription`) and the Playback test suite (literal strings wrapped in
  `.streamFailed(...)`); every other consumer (`MiniPlayerView`, `StationRow`/`StationCard`/
  `StationCarousel`/`SpotlightCard`, the Live Activity coordinator) only pattern-matched the
  case, not the payload, so `Equatable` conformance was the only requirement carried forward.

## 2026-07-11 (iPadOS support)

The project has always *launched* on iPad — `TARGETED_DEVICE_FAMILY` was already `1,2`, the app's
Info.plist declares all four iPad orientations, and `UIRequiresFullScreen` was never set, so Split
View / Stage Manager resizing worked from day one — but every surface rendered as a stretched
phone layout. Closing that gap is UI adaptation, not project surgery:

- **`.tabViewStyle(.sidebarAdaptable)` on the root `TabView`, not a `NavigationSplitView`
  rewrite.** On iPhone the style resolves to the same bottom tab bar as before; on iPad it yields
  the Apple Music-style sidebar with the system's own toggle back to a top tab bar. A
  `NavigationSplitView` would have duplicated the tab structure behind a size-class branch and
  left `tabViewBottomAccessory` — the mini-player's home, and the reason the accessory must stay
  structurally attached (see RootView's comment) — without a host.
- **Station rows flow into an adaptive `LazyVGrid` (`ShoutKitLayout.stationColumns`, 288–640 pt
  columns) rather than branching on `horizontalSizeClass`.** `GridItem(.adaptive(...))` derives
  the column count from actual available width, so one code path covers iPhone (one column), iPad
  Split View (one–two), and full-screen iPad (two–three) — including Stage Manager's arbitrary
  window widths, which a two-case size-class branch mishandles by design. The 288 pt floor is the
  narrowest supported pane (a 320 pt Split View / Slide Over window minus the screens' 16 pt
  horizontal padding): an adaptive grid honors its minimum even when the container is narrower,
  overflowing instead of shrinking, so a larger minimum would clip rows there (Copilot caught
  this on the PR — the first draft used 330 pt). The 640 pt ceiling stops a lone row on a wide
  window from parking the play affordance arm's-length from the station name. The columns are a
  shared DesignSystem token so Listen Now, Browse, and Search can't drift apart.
- **Deliberately left alone**: `LibraryView` stays a `List` — its edit mode drives drag-to-reorder
  and swipe-to-delete (the reorderable-favorites feature), which `LazyVGrid` has no counterpart for,
  and inset-grouped lists are already at home at iPad widths. The Now Playing surface stays a
  sheet: `presentationDetents([.large])` is a no-op on iPad, where the system presents it as a
  centered page sheet, which the artwork-centered layout fits comfortably. The widget target
  already declared both device families, so widgets needed nothing.

## 2026-07-11 (background battery hygiene, follow-on)

A "runs hot while streaming" report against the app whose dominant mode is hours of *background*
audio (screen locked). A second audit — this time of the streaming/audio layer, not just resource
retention — plus the one UI change it surfaced:

- **The audio/network layer had no additional heat source.** `AVPlayerAudioOutput` uses the
  correct `.playback`/`.default` session, its `automaticallyWaitsToMinimizeStalling` is already
  bounded by the 90s stall ceiling, ICY metadata is push-delivered (not polled), and status is
  KVO/event-driven. `PlaybackController`'s timers are all one-shot, reconnect is bounded (3
  attempts, 2/4/8s backoff) with a budget guard, and `NowPlayingCenter` updates fire only on
  discrete transitions. Nothing here was changed — this bullet records that the layer was audited
  and cleared, so a future "battery" report doesn't re-tread it.
- **`PlayingIndicator` now rests when the scene isn't foreground-active.** The 3-bar equalizer is
  the app's only continuous UI render loop — a `TimelineView(.animation(minimumInterval: 0.12))`
  recomputing `sin()` bar heights ~8×/second. It already self-paused on `!isAnimating` and Reduce
  Motion but not on `scenePhase`, so it kept doing ~8 fps re-layout during backgrounded/locked
  playback where nothing is visible. Folding `scenePhase != .active` into a single `isPaused`
  gate (shared by the `TimelineView` `paused:` argument and the `barHeight` rest guard) drops that
  to zero off-screen work; SwiftUI re-evaluates `body` on the environment change, so the bars
  settle to their resting height instead of freezing mid-swing. Foreground behavior is unchanged.
  This is the first `scenePhase` use in the app — explicit hygiene in the same spirit as the
  2026-07-10 paused-player release, rather than trusting the OS to suspend the timeline implicitly.

## 2026-07-10 (CI/CD hardening ahead of a production release)

SwiftLint `--strict` was the only automated code-quality gate; the rest of CI just built and ran
tests. Rounding this out before a real release, using the GHE-hosted tooling that's already free
for this repo rather than reaching for a paid third-party service:

- **CodeQL (Swift): no custom workflow needed.** A first attempt added a `codeql.yml` with
  `build-mode: manual` mirroring the `build` job's `xcodebuild` invocation. Its first real run
  failed at upload: *"CodeQL analyses from advanced configurations cannot be processed when the
  default setup is enabled"* — this repo already has GitHub's zero-config **default setup** for
  code scanning turned on at the repo/org level, and GitHub refuses to run both an advanced
  (checked-in-workflow) configuration and default setup at once. Since default setup already covers
  Swift, the custom workflow was removed rather than filing a settings change to disable default
  setup for a marginal customization win.
- **Dependency Review action, not a standalone license-scanner dependency**: it reads the same
  policy already written down in `THIRD_PARTY_LICENSES.md` (GPL/LGPL/AGPL rejected) and runs only
  on the PR diff, so it costs nothing on an unshared runner and doesn't need a config file of its
  own to drift out of sync with the license table.
- **Dependabot `swift` ecosystem, scoped to the three packages with a remote dependency**
  (RadioDirectory, DesignSystem, LiveActivity): the rest of `Packages/*` resolve exclusively
  through local `.package(path:)` references, so a Dependabot entry for them would just poll for
  nothing every week.
- **`swiftformat --lint` via Homebrew, not a pinned portable binary like SwiftLint**: SwiftLint's
  release ships a portable zip; SwiftFormat's doesn't, and this repo has no existing local pin for
  it (`CONTRIBUTING.md` only pins SwiftLint). Homebrew is preinstalled on GitHub-hosted macOS
  runners and is nicklockwood/SwiftFormat's own documented install path — adding a version pin for
  a tool nobody pins locally would be gate-keeping without a matching local workflow to keep it
  honest.
- **`swiftformat --lint` is `continue-on-error: true` for now, unlike SwiftLint.** First CI run
  found 58/90 files don't conform (mostly `indent` and `wrapMultilineStatementBraces`) — the tree
  has never had it enforced, unlike SwiftLint (which was already clean when `--strict` landed, per
  the 2026-07-03 entry below). Fixing that needs a byte-exact `swiftformat` run from an actual
  toolchain to avoid hand-introducing subtly-wrong formatting across 58 files; this environment has
  neither Xcode nor a Linux Swift toolchain available (`download.swift.org` is blocked by egress
  policy). CI surfaces the drift without blocking merges until someone with a real toolchain runs
  `swiftformat ShoutKitApp Packages` as a one-time reformat commit — drop `continue-on-error` once
  that lands.
- **Release automation stops at drafting a GitHub Release from `CHANGELOG.md`.** A tag push
  extracts the matching `## [X.Y.Z]` section and fails loudly if it's missing (i.e., someone
  tagged before cutting the changelog over from `[Unreleased]`). It deliberately does **not**
  build, sign, or upload to TestFlight — this repo has no Apple signing credentials configured, and
  faking that pipeline with `CODE_SIGNING_ALLOWED=NO` (as the CI `build` job does) would produce an
  archive nobody can install. Wiring up notarized/signed builds is a follow-up once distribution
  certificates exist as repository secrets.
- **Branch protection, required status checks, and secret-scanning push protection are explicitly
  out of scope for this change.** They're repository/organization settings, not files this repo's
  git history can carry, and the GitHub tooling available to this session has no branch-protection
  or repository-settings endpoint exposed — only content/PR/issue operations. Recommended for an
  org admin to apply directly: require the `build`, `host-tests`, and `lint` checks (plus CodeQL
  once it has a green run) before merging to `main`, and enable secret-scanning push protection
  under repo Settings → Security.

## 2026-07-10 (Live Activity artwork via App Group hand-off)

The lock screen / Dynamic Island Live Activity shipped text-only (2026-07-03 entry below) on the
reasoning that Live Activity views can't fetch network images. That's true, but it isn't the whole
story: a view *can* render a local file, so the app can produce the bitmap and hand it over. The
Now Playing screen, mini-player, and system (`MPNowPlayingInfoCenter` / `MediaSession`) surface all
show artwork; the Live Activity was the one place that didn't. This reverses the scope-out.

- **The bytes travel through a shared App Group container, not the content state.** ActivityKit
  caps `ContentState` at ~4 KB, nowhere near a bitmap, and the state is serialized on every update.
  So `NowPlayingActivityCore.LiveActivityArtworkStore` owns a directory in
  `group.com.cascadiacollections.shoutkit` (entitled on both the app and the widget target); the
  app writes a downsampled PNG there and the content state carries only a short `artworkToken`. The
  widget resolves the token back to a file URL and renders it with `UIImage(contentsOfFile:)`.
- **Token = FNV-1a of the source URL, not `Hashable`.** `Hasher` is seeded per launch, so its
  output can't be a stable key shared across the app and widget processes. FNV-1a over the URL
  string is deterministic and filesystem-safe, and the single-item cache makes collision risk moot.
- **The coordinator observes `albumArtURL` too.** It already followed `state` and `nowPlaying`; a
  third `Observations` stream on the controller's resolved album art lets the widget's artwork catch
  up asynchronously exactly like the lock screen does — effective URL is album art when present,
  else the station's own art. The download/downsample/stage all run off the main actor (mirroring
  `NowPlayingCenter`'s ImageIO downsampler); only the tiny state mutation and re-push are on-main.
- **`.noFileProtection` on the staged file.** The Live Activity renders on the lock screen while the
  device is locked, and the default protection class would make the file unreadable exactly then.
  Cover art isn't sensitive. The store keeps only the current track's file (`purge(except:)`), so
  the container never grows.
- **Simulator/CI-safe.** App Group entitlements work on the simulator without a provisioning profile,
  so the `CODE_SIGNING_ALLOWED=NO` iOS-simulator build in CI is unaffected. On-device rendering still
  needs a real provisioning profile with the group enabled (device-only verification, as before).

## 2026-07-10 (bounded auto-reconnect for dropped streams)

Live radio drops for transient reasons — a tunnel, a cell handoff, a flaky AP — far more often
than permanent ones, but the two paths that ended playback (the 90 s stall ceiling and a
mid-play `AVPlayerItem` failure) both gave up immediately: park as `.paused` / surface `.failed`
and wait for a user tap. `PlaybackController` now attempts a bounded, backed-off reconnect
before either give-up. Prompted by an evaluation of FRadioPlayer (MIT), whose `NWPathMonitor` +
`StallRecovery` ladder was the one capability our stack lacked; the rest of FRadioPlayer would
have been a regression against our multi-dialect ICY parser and strict-concurrency model, so we
ported the idea, not the code.

- **Reconnect is orchestration, so it lives in `PlaybackController`, not `AVPlayerAudioOutput`.**
  A "reconnect" for live radio is just a fresh `startPlayback` — there's no position to resume —
  so the controller (which already owns restart) drives it and the output layer stays a dumb,
  fakeable AVPlayer wrapper. Both the attempt budget (`maxReconnectAttempts`, default 3) and the
  base delay (`reconnectBaseDelay`, default 2 s → 2/4/8 s exponential backoff) are injected like
  the existing hygiene timeouts, so tests use a small budget and millisecond delays; there is no
  user-facing setting.
- **The budget resets on a successful `.playing` and on a user `play()`, never inside the
  reconnect path.** `startPlayback` gained an `isReconnect` flag that guards *both* the
  attempt-counter reset and the `nowPlaying`/`albumArtURL` clear: resetting the counter on a
  retry would refill the budget every attempt and loop forever, and clearing metadata would drop
  the last-known track off the lock screen mid-reconnect. A reconnect holds `.buffering` so rows
  keep spinning and ICY repopulates the track on success.
- **A user pause/stop always beats a pending reconnect.** `pause()` and `stop()` cancel the
  reconnect timer up front — otherwise a stream the user just stopped would resurrect itself when
  the scheduled retry fired. Covered by `pauseCancelsPendingReconnect`.
- **Reachability-gated reconnect (fire immediately when the network returns, instead of waiting
  out the backoff) is deliberately deferred.** It's the other half of FRadioPlayer's edge and
  wants a small `NWPathMonitor` wrapper injected behind a closure so the fake output stays
  network-free; the bounded backoff is useful on its own and ships first.
- **`PlaybackController`'s internal wiring moved to `PlaybackController+Internals.swift`.** The
  reconnect code pushed the file past the 400-line `file_length` limit (CI runs
  `swiftlint --strict`, so warnings fail). Rather than a lint-disable, the private extension
  (stream start, status handling, album art, resource-hygiene timers) split into a sibling file,
  matching the existing `PlaybackControllerPlatform.swift` precedent. The cost: the controller's
  stored properties widened from `private` to module-`internal` (via `internal(set)` for the
  public-read state); no public API changed.

## 2026-07-10 (swift-async-algorithms adopted, revisiting the audit's rejection)

The FOSS audit below rejected swift-async-algorithms because it scored only the search
debounce, where the hand-rolled `Task.sleep` version genuinely holds its own. Re-scored
across the whole codebase, the package pays for itself — same ground rules as the audit
(Apple-maintained, Apache-2.0 with Runtime Library Exception, pinned semver `from: "1.1.5"`),
recorded in `THIRD_PARTY_LICENSES.md` and the in-app Licenses screen:

- **`removeDuplicates()` in NowPlayingActivityKit**: both observation loops in
  `NowPlayingActivityCoordinator` carried a mutable `previous` variable and a
  `where state != previous` clause — hand-rolled duplicate suppression, exactly the operator's
  job. The one behavioral wrinkle of the old code (a leading `nil` metadata value was skipped
  because `nil != nil` is false, while `removeDuplicates()` always emits the first element) is
  a no-op in practice: `nowPlayingChanged(nil)` clears already-nil state and returns before
  touching ActivityKit.
- **`debounce(for:)` in SearchFeature**: the view model now pushes trimmed queries into an
  `AsyncStream` consumed through `.debounce(for: .milliseconds(300))`, replacing the
  cancel-and-resleep task dance. Semantics preserved deliberately: clearing the query still
  resets to `.idle` synchronously in `didSet` (the empty value also flows through the stream,
  superseding any keystroke waiting in the debounce window); the spinner still appears only
  when the debounce fires, never per keystroke; and each keystroke still cancels an in-flight
  search immediately (in `didSet`, not just when the next debounced value lands) so a slow
  response for a stale query can't flash results before the new search starts.
- **Not applied to `SleepTimer`/`OneShotTimer`**: those are single one-shot delays, not
  streams of values — `Task.sleep` is the right primitive and there is nothing for an
  `AsyncSequence` operator to buy.

## 2026-07-10 (first third-party dependencies, after a FOSS audit)

The zero-dependency posture (see 2026-07-05) was revisited deliberately: audit every area a
common FOSS package could serve, adopt only where a dependency clearly beats the hand-rolled
code, and keep the count minimal. Ground rules, now written down in `THIRD_PARTY_LICENSES.md`:
GPL-3.0-compatible licenses only (MIT / Apache-2.0 / BSD — Apache-2.0 is one-way compatible
with GPL-3.0, and fine *inside* the MIT packages since the Apache code keeps its own license),
pinned stable semver (no branch refs), license recorded in that file and shipped in the in-app
Licenses screen alongside GPL/MIT.

**Adopted** (both Apple-maintained, Apache-2.0 with Runtime Library Exception, effectively
standard-library extensions — the lowest-risk dependency class that exists):

- **swift-algorithms 1.2.1** in RadioDirectory: `uniqued(on:)` replaced three private
  `deduplicated(_:)` helpers duplicated across `PreferredRadioDirectory` and
  `BundledRadioDirectory` (five call sites). Same semantics — first occurrence wins, keyed on
  lowercased name, order preserved — with the helper duplication gone.
- **swift-collections 1.6.0** in DesignSystem: `OrderedDictionary` replaced the artwork
  store's dictionary + parallel eviction-order array, deleting the two-collection invariant
  (the failure-removal path had to keep both in sync by hand). FIFO semantics unchanged.

**Evaluated and rejected** — the codebase's Apple-framework-first choices already cover these,
and each would add surface without deleting meaningful code:

- **Nuke** (MIT): the artwork pipeline is deliberately bespoke — actor-coalesced loads with
  3×3 palette extraction for the mesh backdrop, ImageIO downsample ceilings sized per surface,
  NSCache + URLCache tiers, memory-pressure purge (all documented in the two entries below).
  Nuke covers only the fetch/cache/downsample parts that already work, and none of the palette
  work; swapping it in would re-litigate the memory-bounding decisions for zero user-visible
  gain.
- **GRDB** (MIT): persistence is SwiftData behind a thin `LibraryStore` (a favorites set plus
  25 recents) with host tests. GRDB is the right call when you need SQL, migrations, or
  observation at scale — none of which this data shape has. A full data-layer migration to
  dodge a framework Apple ships is the opposite of minimal.
- **Defaults** (MIT): `SettingsStore` is ~38 lines, two keys, already type-safe and
  `@Observable`. A dependency cannot pay for itself against that.
- **swift-async-algorithms** (Apache-2.0): the only candidate site is Search's 300 ms
  debounce, which is eight idiomatic lines of `Task.sleep` + cancellation driven by an
  `@Observable` `didSet`; restructuring the view model around an `AsyncSequence` of queries
  would be more code, not less.
- **Alamofire** (MIT): URLSession already handles the entire network surface (Radio-Browser
  mirror walking, iTunes lookup, artwork); nothing here needs interceptors or multipart.
- **SwiftLint / SwiftFormat** (MIT): already adopted — configs at the root, SwiftLint pinned
  at 0.65.0 and `--strict` in CI. Dev-only tools, so they're listed in the dev section of
  `THIRD_PARTY_LICENSES.md`, not the runtime table.

Follow-up for a mac with Xcode: commit the workspace `Package.resolved`
(`ShoutKit.xcworkspace/xcshareddata/swiftpm/`) so the exact resolved versions are locked in
git, not just floored by `from:`.

## 2026-07-10 (runtime memory on older devices)

Companion to the battery audit below, same philosophy: bound resource *retention*, and lean on
platform behavior (ImageIO, NSCache, dispatch memory-pressure sources) instead of hand-rolled
bookkeeping. Bitmaps are the only meaningful runtime allocation in this app — directory models
are tiny value structs and audio buffers are ~16 KB/s — so every change targets the artwork
pipeline.

- **All artwork decodes are downsampled via ImageIO**
  (`CGImageSourceCreateThumbnailAtIndex` + `kCGImageSourceThumbnailMaxPixelSize`, with
  `kCGImageSourceShouldCacheImmediately` so the decode happens off-main at load time, not
  lazily at first render). `UIImage(data:)` decodes at the server's native resolution — a
  2000×2000 favicon is ~16 MB of bitmap behind a 56 pt cell. Decoded size now scales with the
  surface: 840 px ceiling for the Now Playing pipeline (280 pt hero at 3×; the ambient
  backdrop consumes the same bitmap through a 60 pt blur, so it needs no more), cell size ×
  `displayScale` for list thumbnails, 768 px for lock-screen art. `LoadedArtwork.pixelSize`
  consequently reports the *decoded* size; every consumer decision (the 2.5× upscale cap, the
  ≥512 px blur-wash gate) resolves below the ceiling, so behavior is unchanged except for
  extreme-aspect sources (e.g. 2000×600 now downsamples to 840×252 and gets the palette mesh
  instead of the blur wash — the designed fallback for low-detail art).
- **`AsyncImage` replaced with `ArtworkThumbnailLoader`** (station rows, cards, mini-player,
  Browse spotlight). `AsyncImage` re-decodes at native size on every cell reuse and caches
  nothing but URLCache bytes. The loader still fetches through the shared `URLCache`, but
  keeps decoded thumbs in an `NSCache` (16 MB cost ceiling, costs = bitmap bytes) — chosen
  precisely because NSCache sizes itself to the device and auto-evicts under system memory
  pressure, which is the whole point on older hardware.
- **`ArtworkLoader`'s coalescing store purges on memory pressure** via
  `DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical])`. The FIFO-of-6
  keeps steady-state behavior; the source guarantees the worst case (six hero-sized bitmaps,
  ~17 MB) is reclaimable instead of resident forever. A dispatch source rather than
  `UIApplication.didReceiveMemoryWarningNotification`: no UIKit plumbing into an actor, and
  it also fires for pressure while backgrounded — where a music app spends most of its life.
- **Lock-screen artwork (`NowPlayingCenter`) gets a private copy of the downsampler** rather
  than a new dependency: Playback deliberately doesn't import DesignSystem (see the
  `AlbumArtLookup` decision below). The decoded artwork is retained for the whole listening
  session, usually backgrounded — exactly when jetsam hunts — so it's the single most
  important decode to bound. The iOS 27 `MediaSession` path is untouched: it hands raw bytes
  to `ArtworkRepresentation` and the system manages decoding.
- **`URLCache.shared` explicitly sized: 2 MB memory / 64 MB disk**, set in
  `AppDependencies.bootstrap()` before the first request. On a RAM-constrained device byte
  caching belongs on disk (re-decoding from disk cache is cheap next to the network); the
  larger disk tier also means artwork survives relaunch.
- **Not done, deliberately**: capping `AVPlayerItem.preferredForwardBufferDuration`. A
  128 kbps live stream buffers ~1 MB/min, so the savings are negligible while the stall risk
  on flaky radio links is real; the 90 s stall ceiling (below) already bounds pathological
  buffering.

## 2026-07-10 (background battery hygiene)

Prompted by a real-world battery report: ShoutKit at 14% of a day's battery with 2h42m
background time. The audit found no polling or periodic work anywhere (metadata is push-based,
now-playing updates are event-driven), so the fixes target resource *retention*, not activity.

- **Paused playback releases the player and audio session after 10 minutes**
  (`PlaybackController.schedulePausedRelease`). `pause()` used to keep the AVPlayerItem, its
  observers, and the active audio session alive indefinitely — pause-and-pocket held the
  `audio` background assertion for hours. Live radio has no position to preserve, so teardown
  is invisible: `state`/`nowPlaying` and the lock-screen surface are left untouched, and the
  play button routes through `resume()`'s existing `outputStarted == false` restart path.
  10 minutes matches audio-app norms; it is an init parameter, not a user setting — this is
  invisible hygiene, not behavior a listener should have to configure.
- **Stalled buffering is bounded at 90 seconds** (`scheduleStallCeiling`). AVPlayer's
  `automaticallyWaitsToMinimizeStalling` retries a stalled live stream forever; backgrounded
  with signal loss that churns the network radio with no ceiling. On expiry the stream is torn
  down and parked as **`.paused`, not `.failed`** — a stall isn't a user error, and paused
  keeps the lock screen accurate with a working play button. The controller pushes that final
  now-playing update itself, because teardown invalidates the player's KVO before pausing.
- **Internal restarts don't refire `onStationPlayed`**: `play(_:)` split into the public
  intent (fires the hook) and `startPlayback(of:)` (does the work). Resume-after-release and
  retry-after-failure are not new listening choices, so they no longer double-log recents or
  double-report the play to Radio-Browser.
- **`AlbumArtLookup` now caches definitive misses too** (supersedes the 2026-07-09
  "negative results are not cached" bullet, and resolves its recorded iTunes-budget risk).
  The distinction that matters is *definitive* vs *transient*: an HTTP 200 whose decoded JSON
  has no artwork is a catalog answer and is cached; transport errors, non-200s, and malformed
  payloads still aren't, so a network blip can't permanently suppress art. Cache capped at 256
  entries with reset-on-overflow — LRU bookkeeping isn't worth it for ~100-byte values.
- **`ArtworkLoader` coalesces per-URL work through a small actor store**: backdrop, hero, and
  tint views all request the same artwork on every track change; URLCache already coalesced
  the network fetch but each caller re-decoded the bitmap and re-ran the palette box filter.
  In-flight and completed loads now share one task per URL (FIFO-bounded at 6; nil results are
  evicted immediately so failures stay retryable). Public API unchanged.

## 2026-07-09 (Album art discovery)

- **Album art source**: iTunes Search API (`itunes.apple.com/search?entity=song&limit=1`).
  Free, keyless, widely available. Chosen over MusicBrainz (slower, more complex JSON) and
  Discogs (requires an API key). The endpoint returns `artworkUrl100`; we up-size to `600x600bb`
  by string-replacing the suffix — a documented Apple pattern.
- **`AlbumArtLookup` in DesignSystem, not Playback**: Playback is deliberately thin (it compiles
  and tests on macOS without UIKit). DesignSystem already owns `ArtworkLoader` and the rest of
  the artwork pipeline, so the lookup naturally lives there.
- **`albumArtURLProvider` hook on `PlaybackController`**: the controller resolves album art via
  an injected async closure, keeping Playback free of any DesignSystem / iTunes dependency.
  `AppDependencies.bootstrap()` wires the closure to `AlbumArtLookup.artworkURL`. The pattern
  mirrors `onStationPlayed` (existing) and means the Playback test suite never touches the API.
- **Opt-out in `SettingsStore` (Persistence), gated at the source**: `isAlbumArtEnabled`
  defaults on. The composition root's provider closure checks the setting before any network
  request (mirroring the play-reporting hook) — the toggle lives under Privacy, so opting out
  must stop the iTunes call itself, not merely hide the result. The views additionally check it
  reactively via a shared `effectiveArtworkURL` helper, so toggling takes effect immediately
  in the UI without restarting playback; the lock screen follows on the next track change
  (acceptable "best effort").
- **`NowPlayingPresenting.update()` gains `artworkURL: URL?`**: every call site passes it
  explicitly. The `NowPlayingCenter` (legacy MediaPlayer) and `MediaSessionNowPlayingCenter`
  (NowPlaying framework) both prefer the supplied URL when non-nil, falling back to
  `station.artworkURL`.
- **Positive-result cache in `AlbumArtLookup`**: transient lookup failures don't permanently
  suppress art (negative results are not cached), but a second track with the same artist/title
  (common for repeating radio formats) reuses the cached URL without a second API hit. A plain
  locked dictionary, not `NSCache` — values are ~100-byte URLs, so memory-pressure eviction
  buys nothing, and `OSAllocatedUnfairLock` is `Sendable` by construction (no reliance on
  `NSCache`'s bridging annotations).
- **Staleness guard in the album art task**: after `await provider(track)` resolves, the task
  checks that `nowPlaying.artist` and `nowPlaying.title` still match before applying the
  result — otherwise a slow network response for a previous track would overwrite the
  current track's (potentially correct) artwork.
- **Duplicate ICY pushes are deduped in `PlaybackController.onTrackInfo`**: streams re-deliver
  identical `StreamTitle` metadata (the Live Activity coordinator dedupes for the same reason).
  Without the guard, every duplicate would flash the lock screen back to station art and refire
  the lookup — and since negative results are deliberately uncached, an unknown track on a
  cue-heavy stream could burn the iTunes API's ~20 req/min budget on a single station.

## 2026-07-09 (station deep links: trust model + launch routing)

- **Deep links route through a MainActor `@Observable` router, not an actor + NotificationCenter
  bridge.** `StationLaunchRouter` (app target, owned by `AppServices`) holds a latest-wins
  `pending: StationLink?`; `onOpenURL` writes it synchronously and `RootView` drains it with
  `.onChange(of:initial:true)` — the `initial` pass covers a link that arrives before the root
  view exists (cold launch), so there is no listener handshake at all. Every producer and
  consumer here is already MainActor, so the earlier actor-based coordinator only added
  suspension points, and with them delivery races (a post landing between listener activation
  and async-sequence subscription was silently dropped; an unserialized deactivate could kill
  delivery for the session; an undeleted pending request replayed on re-appear). The router
  makes those bug classes structurally impossible rather than patched.
- **`PlayStationIntent` stays headless: `AudioPlaybackIntent`, direct `PlaybackController.play`,
  no `openAppWhenRun`.** Reaffirms the 2026-07-03 decision that intents share the controller via
  `AppDependencies.bootstrap()` and never need the view hierarchy. Routing the intent through
  the deep-link surface had forced a foreground launch — which on a locked device demands unlock
  before "Hey Siri, play KEXP" can run, exactly the hands-free scenario the intent exists for.
  Opening the app is inherent to a *URL* launch, so only URL entry points use the router.
- **Deep-link URLs are parsed as untrusted input.** Any installed app or web page can open a
  custom-scheme URL, so `StationLink(url:)` accepts only the `shoutkit` scheme (the
  universal-link-style path fallback is gone until associated domains actually ship, at which
  point it needs a host allow-list), only the canonical query items `url()` emits (the
  id/stream/url alias fan-in was unowned API surface), and only https stream/artwork URLs — a
  crafted link must not point playback at cleartext or local-scheme resources. Residual accepted
  risk, recorded deliberately: a link can still name an arbitrary https stream with arbitrary
  display metadata; opening a link is a user action, and the same risk profile applies to any
  radio app with URL-openable stations. Revisit (resolve-by-id against the directory, or an
  autoplay confirmation) if links ever arrive from less user-mediated surfaces.
- **`StationLink` stays in RadioDirectory despite carrying the app scheme.** Layering-wise it is
  app routing policy and belongs in the app target, but CI's test jobs run package tests only —
  moving it would orphan its round-trip/rejection suite. Accepted tradeoff until an app-hosted
  unit-test target exists.

## 2026-07-06 (Now Playing artwork: ambient acrylic backdrop + Liquid Glass hero)

- **Now Playing's artwork treatment moved into DesignSystem as two composable components**
  instead of view-local styling in `NowPlayingView`: `AmbientArtworkBackdrop` (station artwork
  blurred/saturated under `.ultraThinMaterial` with a legibility scrim — the "acrylic" ambient
  layer, falling back to the brand spotlight gradient when artwork is absent and to a flat
  background under Reduce Transparency) and `HeroArtworkView` (artwork tile on a
  `.glassEffect(.clear)` ledge with a specular rim, spring-scaling with playback state;
  Reduce Motion drops the animation). `HeroArtworkView` composes the existing
  `StationArtworkView` as its tile core, so rows, cards, mini player, and the Live Activity
  are untouched.
- **No `#available(iOS 27)` guard needed**: a scan of the iOS 27 SDK's SwiftUI
  `.swiftinterface` shows no new glass/acrylic API in 27 — the Liquid Glass family
  (`Glass`, `glassEffect`, `GlassEffectContainer`) is unchanged from iOS 26 and available at
  the packages' iOS 26 floor. The "modern" treatment is compositional, not a new API.
- **Directory artwork is treated as a color source, not a bitmap to stretch.** Live
  measurement of Radio Browser's top-clicked stations put the median favicon at ~180px
  (60% ≤192px) with no dimension metadata or icon proxy in the API, and no free high-res
  CDN alternative (Google s2 caps at what sites publish; Clearbit's logo API is sunset). So
  both components consume a shared `ArtworkLoader` (plain `URLSession` + shared `URLCache`,
  replacing `AsyncImage`, which exposes neither pixel size nor the bitmap) that returns the
  decoded image, its pixel size, and a 3×3 box-filtered color grid. The backdrop blur-washes
  artwork ≥512px and otherwise renders the grid as a `MeshGradient` (resolution-independent
  "acrylic", never a smeared solid); the hero caps its tile at ~2.5× the bitmap's native
  points (floor 120pt) so tiny icons read as a crisp badge on the glass plate rather than an
  upscaled blur. Palette samples get a mild saturation boost and brightness clamp so flat
  favicon backgrounds can't wash the mesh out. The loader also elects an `accentColor` —
  the most vibrant sample (saturation weighted toward mid brightness), re-clamped to a band
  where white glyphs stay legible — which `NowPlayingView` applies as a local `.tint` over
  the root brand tint, so transport controls, the Live badge, sleep timer, AirPlay active
  state, and the favorited heart sit in the artwork's color world; monochrome artwork
  yields `nil` and the screen falls back to brand colors.

## 2026-07-06 (iOS 27 adoption strategy + NowPlaying framework)

- **Ship beta 1 on the iOS 26 deployment target; adopt iOS 27 APIs behind `#available`.** WWDC26
  (June 2026) landed while 0.2.0 was in flight. The active toolchain here is already Xcode 27
  beta / iOS 27 SDK, so adoption is a runtime-availability question, not a toolchain migration.
  Raising the minimum to 27 would shrink the beta pool for zero user benefit; staying 26-only
  with guarded 27 paths costs one `if #available` per seam. Revisit the floor when beta metrics
  show the iOS 26 share is negligible. (App Store SDK mandate cadence — iOS 26 SDK required
  since 2026-04-28 — implies the iOS 27 SDK becomes mandatory ~spring 2027; no pressure.)
- **Adopted iOS 27's NowPlaying framework via the existing `NowPlayingPresenting` seam.**
  `MediaSessionNowPlayingCenter` (Playback package) implements the protocol on the new typed
  `MediaSession` API — `RadioContent` is purpose-built for live radio (`stationName` /
  `programName` / `duration: .live`), commands are structured values instead of
  `MPRemoteCommandCenter` global mutation, and artwork is an async provider keyed by URL id
  (system-cached; station switches invalidate naturally, deleting our manual cache
  bookkeeping). Runtime selection lives in `PlaybackController`'s production convenience init:
  iOS 27 → MediaSession, iOS 26 → legacy `NowPlayingCenter`. The seam — added in 0.2.0 purely
  for testability — meant zero changes to the controller, its tests, or the fakes; this is the
  payoff for protocol-first service boundaries. The legacy path stays shippable as a one-line
  fallback while the framework is first-beta. API surface was verified by reading the SDK's
  `.swiftinterface` directly (the framework postdates public documentation coverage).
- **Skipped iOS 27's AI frameworks** (Foundation Models, Core AI, Music Understanding) — no
  credible ShoutKit feature earns their complexity today. Recorded in `docs/releases/0.3.0.md`
  with the rest of the 0.3.0 plan (App Intents entity schemas, quick-play widget, QA items).
- **Concurrency idiom convention: UI packages use default MainActor isolation; infra packages
  stay explicit.** The six UI packages (DesignSystem + five feature packages) now set
  `.defaultIsolation(MainActor.self)` (Swift 6.2's "approachable concurrency" default,
  recommended for UI modules) — unannotated code in them is main-actor by construction, so
  future helpers can't accidentally land nonisolated. `RadioDirectory`/`Playback`/`Persistence`
  deliberately do *not*: isolation there is load-bearing design (actors, protocol seams), and
  explicit annotations are the documentation. One fix surfaced: a `static let` default value
  still evaluates in a nonisolated context under default isolation, so
  `LinearGradient.shoutKitSpotlight` (reads isolated Color tokens) needed explicit `@MainActor`.
  Also adopted `isolated deinit` (Swift 6.4 toolchain) in `NowPlayingCenter` and
  `AVPlayerAudioOutput`, deleting the two `nonisolated(unsafe)` cleanup-state workarounds whose
  only reason to exist was that deinit used to be unavoidably nonisolated.

## 2026-07-05 (icon, first-run, String Catalog)

- **App icon**: a programmatic placeholder, not final design. Generated a 1024×1024 PNG with a
  small Swift/Core Graphics script (radio-wave arcs + center dot over the brand gradient,
  mirroring the in-app "dot.radiowaves.left.and.right" motif) and wired it as a modern
  single-size `AppIcon.appiconset` (`ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`; Xcode derives
  every smaller size from the one 1024 source — confirmed present in the built app bundle).
  Unblocks TestFlight submission today; swap for a real design before any public/non-beta release
  — this was an explicit scope tradeoff, not a "good enough forever" choice.
- **First-run overlay**: `WelcomeOverlayView` (app target, not a shared package — one-off app-shell
  chrome, same category as `RootView`), gated by `@AppStorage("hasCompletedFirstRun")` and
  presented as a `.fullScreenCover`. One screen, not a carousel, per the release plan. Verified
  both states: fresh install shows it, and setting the flag via `simctl ... defaults write` +
  relaunch confirms it does not reappear.
- **String Catalog adoption** — the mechanically interesting part. Most SwiftUI string literals
  (`Text`, `Button`, `Label`, `.accessibilityLabel`, etc.) take `LocalizedStringKey` and need zero
  code changes to become localizable; they auto-extract into any `.xcstrings` catalog present in
  their module at build time. The only call sites that needed manual `String(localized:bundle:)`
  wraps were genuinely plain-`String` APIs: `RadioDirectoryError.errorDescription` (8 strings) and
  `SectionHeaderView`'s 5 static call sites (its one dynamic, genre-interpolated call — "\(genre)
  Stations" — was deliberately left verbatim; network-sourced text isn't a translation unit, and
  `SectionHeaderView`'s parameter type was deliberately left as plain `String` rather than
  `LocalizedStringKey`, since that dynamic call site couldn't satisfy the latter anyway).
  Added a `Localizable.xcstrings` to every package/target with user-facing strings: the app,
  the widget extension, `DesignSystem`, `RadioDirectory`, and the four feature packages
  (`BrowseFeature`, `PlayerFeature`, `SearchFeature`, `LibraryFeature`) — 8 catalogs total, each
  package declaring `defaultLocalization: "en"` and `resources: [.process("Resources/
  Localizable.xcstrings")]` (SPM requires the former whenever a target has localized resources).
  `Playback`/`Persistence` were skipped — no user-facing strings live there.
  **Empirically falsified an assumption before shipping it**: a plain `xcodebuild build` does
  *not* sync newly-discovered `LocalizedStringKey` literals back into the checked-in `.xcstrings`
  source file — that turned out to be an Xcode-IDE-only behavior, not a CLI one, and no amount of
  rebuilding populated the catalogs. The real CLI-only mechanism, verified by direct inspection
  of the resulting JSON: `xcodebuild -exportLocalizations` (reads the compiler's
  `-emit-localized-strings` stringsdata output across every target/package, 99 trans-units found)
  piped into `xcodebuild -importLocalizations` on that same export — this round-trip genuinely
  writes the discovered keys into each package's source `.xcstrings` (92 keys landed across all
  8 catalogs, confirmed present by reading each file, including the interpolated
  `"The station directory returned HTTP %lld."` case). Since the app currently ships English only
  (`sourceLanguage: "en"`, no other language added), populated vs. empty catalogs have zero
  visible runtime effect today — this exercise is entirely groundwork: a contributor can now open
  any of these catalogs in Xcode, add a language, and start translating with real keys already
  in place, instead of starting from nothing.

## 2026-07-05 (Settings & About)

- Added `SettingsFeature` (GPL, one-package-per-surface convention) presented as a sheet from a
  gear on Listen Now — no fifth tab; four tabs + mini-player is already the full shell.
- `SettingsStore` lives in **Persistence**, not the feature package: the composition root consults
  it (`onStationPlayed` checks `isPlayReportingEnabled` before reporting to Radio-Browser), and
  Persistence is host-testable — the store takes an injected `UserDefaults` and has suite-isolated
  tests. Play reporting defaults **on** (anonymous, Radio-Browser etiquette) with the opt-out the
  README privacy story promised.
- License texts (GPL-3.0/MIT) ship **in the binary** as SettingsFeature bundle resources — copies
  of the repo LICENSE files. Deliberate duplication: license texts are immutable, and in-app
  display beats linking out. External links centralized in `ProjectLinks` — the GitHub URLs point at
  `github.com/cascadiacollections/shoutkit` (the published home); fix there if the repo moves.

## 2026-07-05 (0.2.0 beta kickoff)

- Started the 0.2.0 TestFlight-beta milestone (plan: `docs/releases/0.2.0.md`). Bundle ID is now
  `com.cascadiacollections.shoutkit` (widget: `.Widgets` suffix); `MARKETING_VERSION` 0.2.0;
  `ITSAppUsesNonExemptEncryption = NO` declared in both Info.plists (HTTPS only) so App Store
  Connect never asks the export-compliance question per build.
- Sleep timer chosen as the beta-1 feature headliner (quick-play widget deferred to beta 2).
  `SleepTimer` lives in Playback as a playback-agnostic `@Observable` with an `onFire` hook the
  app wires to `PlaybackController.pause()` at bootstrap — same inversion pattern as
  `onStationPlayed`. It **pauses** rather than stops so the mini-player survives overnight and
  morning resume is one tap. Views derive the countdown from `fireDate` via `TimelineView`
  (`.periodic`, 1s) instead of the model ticking; remaining-time math takes an injected clock for
  tests. The scheduled `Task.sleep` is reliable in the background because the audio background
  mode keeps the process alive whenever the timer matters (something is playing).
- Added `CHANGELOG.md` (Keep a Changelog); release notes for TestFlight should be derived from it.

## 2026-07-05 (Playback host-testability)

- Made the Playback package build and run its tests on the mac host: extracted ICY parsing into a
  platform-agnostic `ICYMetadataParser` (tests previously reached through the iOS-only
  `AVPlayerAudioOutput` to get at pure string logic), gated `AVPlayerAudioOutput` and
  `NowPlayingCenter` behind `#if canImport(UIKit)`, and declared `.macOS(.v15)` in the manifest.
  `PlaybackController` now has a fully-explicit designated initializer (what tests use) plus a
  UIKit-gated production convenience `init(directory:)`, so app call sites are unchanged.
- CI's Playback step was promoted from `build-for-testing` (compile-only) to a real host
  `swift test` — all three package suites now execute on every push; the gated iOS types still
  compile via the app build job.
- Immediate payoff: the first-ever execution of the suite caught a latent parser bug that
  compile-only verification had hidden — `parseTrack` trimmed whitespace *before* searching for
  the `" - "` separator, destroying the leading separator in empty-artist titles like
  `" - Orphan Title"`. The parser now searches the raw string and trims the halves.

## 2026-07-05 (FOSS foundations + monetization groundwork)

- Audited the code and full git history before licensing: sole author throughout (all commits by
  the repo owner, with Claude co-author trailers — outputs belong to the user), no secret ever
  committed (only the `your_key_here` placeholder in the template appears anywhere in history),
  zero remote package dependencies, zero bundled third-party assets (the asset catalog holds only
  `Contents.json`; KEXP artwork loads from KEXP's own public URL at runtime), and no foreign
  copyright headers. Clean single-owner copyright → free to license as chosen.
- **Hybrid licensing with monetization in mind**: GPL-3.0 for the app + feature packages +
  LiveActivity (distributed forks must stay open, deterring clone-and-sell), MIT for the reusable
  infrastructure packages (RadioDirectory, Playback, Persistence, DesignSystem) to maximize
  library adoption. Root `LICENSE` is the verbatim gnu.org GPL-3.0 text; MIT lives in per-package
  `LICENSE` files. `TRADEMARK.md` reserves the ShoutKit name/icon (Firefox/VLC pattern) — the
  strongest practical protection against misleading clones. SPDX headers per file were
  deliberately skipped; the LICENSE files + README table govern.
- **DCO over CLA** (`git commit -s`, documented in CONTRIBUTING.md): keeps contribution
  provenance clean enough to preserve future relicensing/dual-licensing options without
  CLA-signing friction.
- Donation posture: `.github/FUNDING.yml` (GitHub Sponsors) now; an in-app IAP tip jar is the
  review-safe path later — keep it a pure tip (any unlock changes the App Store category and the
  "free if you build it" story).
- CI (`.github/workflows/ci.yml`): host test suites (RadioDirectory, Persistence), app build +
  Playback `build-for-testing` against the simulator with `CODE_SIGNING_ALLOWED=NO`, and
  SwiftLint. Targets the `macos-26` runner image; unverifiable until the repo has a GitHub remote.
- Added `PrivacyInfo.xcprivacy` (no tracking, no collected data, UserDefaults reason CA92.1 for
  the Shortcuts station cache) wired into the app target, and a README privacy section listing
  the complete network surface — the transparency is part of the donation pitch, not just
  compliance.

## 2026-07-04 (architecture review round)

- Abstracted the system now-playing surface behind a `NowPlayingPresenting` protocol
  (`NowPlayingCenter` is the production conformance). `PlaybackController` unit tests previously
  constructed real `NowPlayingCenter`s, registering targets on `MPRemoteCommandCenter.shared()` —
  global system state mutated from unit tests — and the lock-screen contract was unassertable. A
  test spy now covers it: pause-during-loading pushes `isPlaying: false`, stop clears, remote
  commands drive the controller.
- Adopted Swift 6 typed throws across the directory layer: `RadioDirectoryProviding` methods are
  `throws(RadioDirectoryError)`, and Browse/Genre/Search phases carry the typed error instead of
  `.failed(String)`. `RadioDirectoryError.isRetryable` distinguishes try-again failures (network)
  from permanent ones (parse/config); Browse and Listen Now show a Retry button only when retrying
  can plausibly help. Error copy was generalized from "SHOUTcast directory" to "station directory"
  since Radio-Browser is the default source. Note: `async let` erases a child task's typed error to
  `any Error`, so `BrowseViewModel.refresh` needs an explicit `catch let error as
  RadioDirectoryError` clause. `PlaybackState.failed` stays `String` — its failures also come from
  AVPlayer, not just the directory.
- Added `CachingRadioDirectory`, an actor decorator with a 60s TTL and single-flight coalescing for
  `genres()`/`topStations(limit:)` (pass-through otherwise; failures never cached). Listen Now and
  Browse both refresh at launch and previously issued duplicate directory fetches — also a
  Radio-Browser etiquette concern. The clock is injected for TTL tests. Wrapped outermost in
  `AppDependencies.makeDirectory()` so preferred-merged results are what gets cached.
- Headless test execution: `swift test` fails at CodeSign because the build writes provenance
  xattrs onto the .xctest bundle ("resource fork … detritus not allowed"). Workaround that works:
  let the build fail at signing, then `xattr -cr` + `codesign --force --sign -` the bundle and
  `swift test --skip-build`. RadioDirectory (22 tests) and Persistence (4 tests, after declaring
  `.macOS(.v15)` in its manifest for host runs) pass this way. Playback tests compile
  (`build-for-testing`) but use iOS-only APIs (`UIImage`, `AVAudioSession`) — run those via Cmd+U.
  A `ShoutKit.xctestplan` was added and wired into the shared scheme; this Xcode beta's headless
  `xcodebuild test` could not resolve package testables through the project reference, but the
  plan should work from the Xcode GUI.

## 2026-07-03 (Live Activity)

- Added a `ShoutKitWidgets` WidgetKit extension target (hand-authored in `project.pbxproj`
  following the placeholder object-ID convention, IDs `...48`/`...58`–`...59`/`...68`–`...81`)
  hosting a lock screen + Dynamic Island now-playing Live Activity. No App Group: the activity is
  driven entirely from the app process via ActivityKit, and Live Activity views can't load network
  images anyway, so artwork was scoped out deliberately rather than half-shipped.
- The shared contract lives in a new `LiveActivity` package with two products:
  `NowPlayingActivityCore` (attributes only, dependency-free — the only thing the extension links,
  keeping it lean) and `NowPlayingActivityKit` (the app-side `NowPlayingActivityCoordinator`,
  which depends on Playback). Attributes are fixed per activity, so a station switch ends the old
  activity and requests a fresh one.
- `PlaybackController` gained `onStateChange`/`onNowPlayingChange` hooks (same pattern as
  `onStationPlayed`) via `didSet`, so Playback stays ignorant of ActivityKit; the app wires the
  coordinator in `AppDependencies.bootstrap()`.
- ActivityKit's `Activity` handle is thread-safe but not Sendable-annotated, and `update`/`end`
  are async — under strict concurrency the calls need a scoped `nonisolated(unsafe)` binding.
  This is the third framework-boundary concurrency workaround in the codebase (after
  `MPMediaItemArtwork` and `MPRemoteCommandCenter`).
- Live Activity rendering can only be fully verified on a device (simulator verification covered:
  extension embeds correctly, plists are right, app launches with the wiring active).

## 2026-07-03 (keyless discovery + App Intents)

- Adopted Radio-Browser (radio-browser.info) as the **default** discovery source so search, genres,
  and popular stations work with zero API key — it's a free, open-source, self-hostable community
  directory, a better FOSS fit than SHOUTcast's key-gated API. `SHOUTCAST_DEV_KEY` still opts into
  the SHOUTcast directory; `ShoutcastDirectoryClient` was deliberately kept, not deleted.
- `RadioBrowserDirectoryClient` walks the DNS-load-balanced mirror list
  (`all.api.radio-browser.info`, then named mirrors) with backoff between attempts, so one dead
  mirror doesn't take discovery down. API shapes (`url_resolved`, `stationuuid`, comma-separated
  `tags`, `bitrate` 0 = unknown, `hidebroken`/`order`/`limit` params) were verified against the
  live API before writing the Codable layer.
- Radio-Browser etiquette is wired in: descriptive User-Agent, and plays are reported via
  `/json/url/{stationuuid}` through a `StationPlayReporting` hook composed into
  `PlaybackController.onStationPlayed` alongside recents logging. Non-UUID station ids (bundled,
  SHOUTcast) are skipped rather than sending garbage requests.
- Favicons from Radio-Browser are frequently plain `http://`, which ATS blocks for image loads
  (the app's exception covers AV media only) — the mapper upgrades them to `https://` best-effort;
  hosts that don't support TLS fall back to the placeholder artwork.
- Did NOT map Radio-Browser's `clickcount` onto `Station.listenerCount` — clicks-over-time and
  live listeners are different semantics and the row UI renders "N listeners".
- Replaced the `OpenShoutKitIntent`-only stub with a real `PlayStationIntent`: `StationEntity`
  snapshots everything needed to play (mirroring how Persistence snapshots stations), resolved
  from favorites → curated → recents → a UserDefaults cache of previously surfaced search results
  (Shortcuts persists only entity ids, so saved shortcuts must re-resolve from local knowledge),
  with free-text matching hitting the live directory.
- Moved one-time service construction into `AppDependencies.bootstrap()` (idempotent, @MainActor):
  App Intents run in-process but outside the view hierarchy, so they can't reach the SwiftUI
  environment — bootstrap gives the scene and intents the same `PlaybackController` instead of an
  intent ever constructing a second `AVPlayer` that would fight for the audio session.

## 2026-07-03 (review fixes, part 2)

- `StationRow` was still a row-level `.onTapGesture` wrapping a separate inner `Button`, both
  wired to the same `onTap` — a button nested inside a tappable region, which is ambiguous for
  hit-testing and collapsed to one confusing VoiceOver element even after adding an accessibility
  action in part 1. Rebuilt the whole row as a single `Button`; the play/pause glyph is now a
  non-interactive visual indicator with its own Reduce Transparency/Increase Contrast fallback
  (mirroring `GlassControlSurface`, since swapping to a raw `.glassEffect` would otherwise have
  dropped the accessibility fallback the system `.glass` button style provided for free).
- Added `assertEnvironmentInjected` (DesignSystem) and wired it into `RootView.task`: a Debug-only,
  preview-safe tripwire (`XCODE_RUNNING_FOR_PREVIEWS` guarded) that fails loudly if the app root
  ever forgets to inject `PlaybackController`/`LibraryStore`, instead of every feature view
  silently no-op'ing on user taps.

## 2026-07-03 (review fixes)

- Keep `.tabViewBottomAccessory` attached at all times with a "Not Playing" placeholder (Apple
  Music's own pattern): conditionally applying the modifier changes the TabView's structural
  identity and resets every tab's navigation/scroll state whenever playback starts or stops.
- `pause()` during endpoint resolution now cancels the pending start — otherwise audio began
  playing after the user paused. `resume()` from that state re-plays since no player exists yet.
- Added `AVAudioSession` interruption + route-change handling in `AVPlayerAudioOutput` (new
  `AudioStatus.interruptionBegan/.interruptionEnded(shouldResume:)` cases); `PlaybackController`
  auto-resumes only when playback was active and the system hints `.shouldResume`. Headphone
  unplug (`oldDeviceUnavailable`) pauses explicitly.
- Async status hops from AVPlayer KVO are generation-guarded so a late delivery from a previous
  player can't be attributed to a newly started station.
- Station switches tear down the player without deactivating the audio session; only a true
  `stop()` releases audio focus (deactivating mid-switch let other apps' audio blip in).
- Removed the Playback→Persistence dependency: `PlaybackController` exposes `onStationPlayed`
  and the app layer wires it to `LibraryStore.logRecent`, keeping playback ignorant of storage.
- `NowPlayingCenter` now removes its `MPRemoteCommandCenter` targets on deinit, returns
  `.noActionableNowPlayingItem` when idle (via an `OSAllocatedUnfairLock` flag readable from
  MediaRemote's queue), and drops cached artwork on station change so the previous station's art
  never shows on the lock screen.
- HIG fixes: 44pt minimum touch targets on the mini-player controls, `minHeight` instead of a
  fixed height on the spotlight card (Dynamic Type), VoiceOver custom action for the favorite
  toggle on `StationRow` (context menus are invisible to combined accessibility elements), and
  search shows its spinner only after the debounce fires.

## 2026-07-03

- Redesigned the app around the Apple Music interaction model for the MVP: a persistent Liquid Glass
  mini-player docked via `.tabViewBottomAccessory` that expands to a full-screen `NowPlayingView`.
  Tabs are now Listen Now · Browse · Search (`.search` role) · Favorites.
- Promoted playback out of `BrowseViewModel` into an app-wide `@MainActor @Observable`
  `PlaybackController`, injected through the SwiftUI environment (`\.playbackController`) so the
  mini-player, Now Playing, and every station row read and drive the same state. Feature view models
  are now discovery-only.
- Placed `PlaybackController` in the `Playback` package (not a feature package) to keep the dependency
  graph acyclic: `DesignSystem` depends on `Playback` for the shared `StationPlaybackPhase`, and
  `Playback` never imports UI. Reusable station UI (`StationRow`/`StationCard`/`StationArtworkView`/
  `SectionHeaderView`/`PlayingIndicator`) lives in `DesignSystem` as pure presentational views.
- Abstracted audio behind an `AudioOutput` protocol (`AVPlayerAudioOutput` for production, a fake in
  tests) so `PlaybackController` state transitions are unit-testable without real media. Added ICY
  timed-metadata parsing, `timeControlStatus`-driven buffering/playing states, `MPNowPlayingInfoCenter`
  + `MPRemoteCommandCenter` lock-screen integration, and audio-session teardown on stop.
- Wired the scaffolded SwiftData layer: `ShoutKitModelContainer` factory + `@Observable` `LibraryStore`
  (favorites with instant `favoriteIDs`, de-duped recents capped at 25). Added `streamURLString` and
  `artworkURLString` to the models so favorited/recent stations remain playable and render artwork
  without a directory round-trip. Container + store injected at the app root.
- Added the mini-player accessory only when a station is active (conditional modifier, not just empty
  content) so no empty glass pill is drawn at idle, matching Apple Music.
- Kept the bundled/preferred/ShoutcastDirectoryClient seams unchanged; discovery is designed around the
  keyless bundled path and lights up automatically when `SHOUTCAST_DEV_KEY` is present.

## 2026-07-12

- Evaluated CarPlay as **architecturally viable but not this milestone's implementation work**.
  The hard part is already centralized: `PlaybackController` is the single app-wide playback owner,
  remote transport actions flow through the `NowPlayingPresenting` seam, and station snapshots
  (`Station`, favorites/recents persistence rows, and `StationEntity`) already carry the name,
  genre, artwork URL, and stream URL a minimal CarPlay browse list needs. That means a first pass
  can stay thin — a `CPTemplateApplicationSceneDelegate`, one station-list template sourced from
  favorites/recents/curated stations, row selection calling `PlaybackController.play(_:)`, and the
  system `CPNowPlayingTemplate` for transport controls — with no separate playback stack and no
  `MPPlayableContentManager` content tree.
- Deferred actual implementation anyway because the blockers are platform rollout risk, not model
  gaps. The checked-in app entitlements still do not include CarPlay audio, the app has no CarPlay
  scene manifest yet, and `PlaybackController`'s production initializer still pins iOS 27 to the
  legacy `NowPlayingCenter` while `MediaSession` parity is verified. Shipping a brand-new CarPlay
  surface in the same window as the now-playing runtime prove-out would stack two moving platform
  pieces at once, so the roadmap keeps CarPlay as a backlog item until the entitlement lands and
  the `MediaSession` path becomes the production default.

## 2026-06-24

- Created a real Xcode workspace plus local Swift packages instead of a single Swift package, because the MVP needs an iOS app target, assets, capabilities, and future extension targets.
- Kept milestone 1 focused on the app shell and module boundaries. The directory client, playback behavior, SwiftData store wiring, widgets, intents, and ActivityKit integrations are represented by clean package seams and will be implemented in later milestones.
- Used optional `#include?` for `Secrets.xcconfig` so the app can build in a fresh checkout while still keeping the SHOUTcast developer key outside source control.
- Added Reduce Transparency and Increase Contrast handling to the first reusable glass surface so custom glass starts from an accessible fallback rather than being retrofitted later.
- Kept `PreviewRadioDirectory` for previews, tests, and keyless development, but wired the app to use `ShoutcastDirectoryClient` automatically when `SHOUTCAST_DEV_KEY` is present.
- Declared macOS 13 support only for the pure Foundation `RadioDirectory` package so Swift Testing can run locally; the app product remains iOS 26-only.
- Added a minimal `OpenShoutKitIntent` shortcut scaffold during milestone 1 to establish the App Intents integration point and keep Xcode metadata extraction meaningful.
- Added `PreferredRadioDirectory` so user-loved stations can be guaranteed independently of SHOUTcast directory coverage. KEXP is seeded from its official AAC stream URLs and appears before directory Top stations.
- Replaced the no-key runtime fallback with `BundledRadioDirectory` so live direct streams like KEXP remain available without mixing in fake preview stations. SHOUTcast directory features remain gated by `SHOUTCAST_DEV_KEY`.
- Wired Browse station rows directly to `PlaybackControlling` for the MVP so preferred direct streams can play before the full Now Playing surface exists.
