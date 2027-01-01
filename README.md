# Borderline

A daily country-finding game for phones. Everyone gets the same ten countries from around the world each day. Free, with no sign up.

- `index.html` is the whole game, with the maps built in. It works on any static web host.
- `supabase/schema.sql` is the live scoreboard's database.
- `icon-*.png`, `manifest.webmanifest` and `sw.js` are optional extras: a Home Screen icon and offline play.

## The daily

Each day has a number and ten countries: three in Africa, two each in Europe and Asia, one each in North America, South America and Oceania. The day turns over at midnight Central. A country rests at least a week before it comes up again. The first try is the one that counts.

Practice, full runs, the explore maps and the last seven puzzles are open to everyone and never change the daily score.

## Playing with friends

Results can travel by link. A shared link holds every result the sender has for that day, up to 20. The results sit after the `#`, so they are never sent to the web host. Links from earlier versions still work.

Players can also start private live groups, where results show up by themselves. A player is a random key kept on their phone; the database stores only its SHA-256.

## Moving to another phone or address

"Move my scores to another phone or address", at the foot of the home screen, makes a private link with the player's key, groups, daily results (the latest 150, their own first), streak and map. Opening it, or pasting it into the box on the home screen, merges all of that in. It is a snapshot, so make it right before moving. If the site moves to a new domain and the old address forwards there, a link made at the old address still works.

## The live scoreboard

It runs on the `borderline` project in Supabase. The address and public key sit in `const LIVE=...` in `index.html`; emptying both turns it off, and results go back to travelling by link.

To move it to another project, run all of `supabase/schema.sql` in that project's SQL editor (safe to run again), then put its URL and publishable key (`sb_publishable_...`) in `LIVE`. Never use the secret key. Supabase's security page warns that the nine `bl_` functions can be called without signing in. That is the design: they are the only way in, and each one checks the player's private key.

## The numbers

In the Supabase SQL editor:

- `select * from borderline.daily order by day desc limit 30;` shows players, new players, returning players and shares by day.
- `select * from borderline.cohorts order by week desc;` shows how many new players arrived by invite, and how many came back after 1, 7 and 30 days.

Results are reported by the player's phone. The server works out the score, keeps only the first result for a day and rejects old days, but it cannot prove a person found each country.

Map shapes are from Natural Earth (public domain), 1:50m, via the world-atlas package.
