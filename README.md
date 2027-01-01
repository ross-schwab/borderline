# Borderline

A daily country-finding game for phones. Everyone gets the same ten countries from around the world each day. Free, with no sign up.

- `index.html` is the whole game, with the maps built in. It works on any static web host.
- `supabase/schema.sql` is the optional live scoreboard.
- `icon-*.png`, `manifest.webmanifest` and `sw.js` are optional extras: a Home Screen icon and offline play.

## The daily

Each day has a number and ten countries: three in Africa, two each in Europe and Asia, one each in North America, South America and Oceania. The day turns over at midnight Central. A country rests at least a week before it comes up again. The first try is the one that counts.

Practice, full runs, the explore maps and the last seven puzzles are open to everyone and never change the daily score.

## Playing with friends

Without the live scoreboard, results travel by link. A shared link holds every result the sender has for that day, up to 20. The results sit after the `#`, so they are never sent to the web host. Links from earlier versions still work.

With it, players start private groups and results show up by themselves. A player is a random key kept on their phone; the database stores only its SHA-256.

## Turning on the live scoreboard

1. Create a project at supabase.com. The free tier is enough to start.
2. Open the SQL editor, paste in all of `supabase/schema.sql`, and run it. It is safe to run again.
3. In the project's API settings, copy the project URL and the publishable key (`sb_publishable_...`). Never use the secret key.
4. In `index.html`, find `const LIVE={url:"",key:""}` and fill in both.

## The numbers

In the Supabase SQL editor:

- `select * from borderline.daily order by day desc limit 30;` shows players, new players, returning players and shares by day.
- `select * from borderline.cohorts order by week desc;` shows how many new players arrived by invite, and how many came back after 1, 7 and 30 days.

Results are reported by the player's phone. The server works out the score, keeps only the first result for a day and rejects old days, but it cannot prove a person found each country.

Map shapes are from Natural Earth (public domain), 1:50m, via the world-atlas package.
