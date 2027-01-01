# Borderline

A daily country-finding game for phones, for any number of friends. One page, no accounts, no server.

- `index.html` is the whole game, with the maps built in. It works on any static web host.
- `icon-*.png`, `manifest.webmanifest` and `sw.js` are optional extras: a Home Screen icon and offline play.

## How multiplayer works

Everyone gets the same ten countries each day. The opening screen asks for a name (Ross and Julia have buttons), and a player is known by that name on every phone. If a name is already on the scoreboard, the game asks whether it is the same person.

Scores are stored on each phone. After a daily round, the Share button makes a link that holds every result the sender has for that day and continent, up to 20. Opening it adds those results to the scoreboard. The results sit after the `#` in the link, so they are never sent to the web host.

Links texted by the earlier two-player version still work.

Map shapes are from Natural Earth (public domain), 1:50m, via the world-atlas package.
