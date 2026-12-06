# Rankmatic for Aigo Eros Q

Rankmatic ranks your all of your albums against all of your other albums using
binary insertion. This allows you to establish your albums place in your
library without comparing to every other album.

## Install
Copy Rankmatic.lua and the accompanying Rankmatic folder to the same folder on
the player's SD card (the card root works). Eject the player. In Rockbox, open
Files and select Rankmatic.lua. If you cannot see it, set Show Files to All.

## How to use
View/edit ranking lists every album. Rated albums appear in order with their
position and rating, followed by unranked albums. Press PLAY on an album to
set aside its old position and re-rank it against the other rated albums.
Confirm the new position to update that album's tracks. If no other album
has a rating, choose 1-5 directly. The ranking-order file records exact order
after an apply. For earlier ratings without a saved order, albums with the
same rating are ordered by album artist and title.
Rank all albums builds a fresh ordering and updates every album's track ratings.
Rank unranked albums compares albums with no rated tracks against rated albums
and one another. It leaves every already rated album untouched. If an album
has mixed track ratings, its highest rating is used as its comparison reference.
New ratings in the selective modes are interpolated between existing ratings.

During a comparison, RW picks the left album and FF picks the right. BACK
undoes the previous pick and restores that matchup, including on the final
screen. MENU saves and exits to the main menu. Each mode has a saved session.
If the selection or library has changed, choose Start over for that mode.

Turn the jog wheel back to audition the left album, or forward to audition
the right album. Each turn after a short pause picks a random available track
and starts at a random position within it.

The plugin groups tracks by album artist and album title, using track artist
when album artist is missing and folder name when album title is missing.
It ranks every live database entry, including entries for folders the scanner
may have indexed before they were moved. Update the database before starting
if you want the comparison set to reflect recent changes.

In Rank all albums, best and worst receive 5 and 1. Intermediate ranks are spaced evenly between
those values and rounded to the nearest integer, with ties rounded up. A single
album gets 5. Values are literal Rockbox database ratings. The plugin stages
a complete index and saves the pre-apply index as Rankmatic/before-ratings.tcd.
The backup is replaced on each successful preparation. To undo immediately,
connect over USB and copy that backup over .rockbox/database_idx.tcd before
changing or rebuilding the database. Restoring the index also restores other
database statistics to their values at backup time.

The comparison screen displays album titles and artists.
