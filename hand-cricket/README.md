# Hand Cricket

A no-install, responsive browser game for classic hand cricket.

## Included

- Private invite rooms with a shareable URL or 12-character code.
- Invitation links open a focused join-only page with the room code filled in; the regular home page puts joining before room creation.
- Two player seats; additional guests can join as spectators.
- Simultaneous secret number picks (1–6) so the opponent cannot see a pick early.
- Classic batting rule: matching numbers are OUT; otherwise the batter scores their number.
- Configurable 1, 2, 3, 5, 10, or 20 overs per innings, plus 1, 2, 3, 5, or 10 wickets per player.
- Automatic innings switch, target chase, live score, ball history, room chat, and leaderboard.
- Same-room rematches, with each completed match counted on the leaderboard.
- One-time room links: once both players leave, the room and its live data are automatically deleted.
- Temporary room chat: messages exist only while the room is active and are cascade-deleted with the room.
- Server-side toss when the second player joins and before rematches; the toss winner chooses to bat or bowl.
- A match setup intro showing overs and wickets, wicket-by-wicket and last-wicket alerts, an innings-change animation, and celebrations for fours and sixes.
- Two animated stories: **The Last Over** and **Chemistry Lab Memories**.

## Backend

The game uses the existing `hand-drive` Supabase project. Game tables live in the non-exposed `private` schema. Browser clients call restricted `hc_*` database functions; the client contains only the public publishable key, never a service-role key. Player presence is tracked by heartbeats and leave signals. Supabase Cron checks every 20 seconds for abandoned rooms; room chat, members, events and turns are deleted with the room, while completed results stay available to the leaderboard.

## Deploy

This branch is dedicated to Hand Cricket. In Vercel, connect this repository and select the `hand-cricket` branch. Set the project Root Directory to `hand-cricket`, framework preset to **Other**, and leave the build command empty. Vercel serves `index.html` and the `assets/` folder from that directory.

The production site is:

`https://hand-cricket-subhuai.vercel.app/`

For local testing, run a static HTTP server from inside the `hand-cricket` directory. Do not open the HTML file directly with `file://`.

## Supabase migrations

The Hand Cricket migrations are kept in `hand-cricket/supabase/migrations/`:

1. `20261208085346_hand_cricket_multiplayer.sql` — core rooms, players, match state, scoring and restricted RPCs.
2. `20261208120000_hand_cricket_rematch.sql` — same-room rematches and completed-match leaderboard accounting.
3. `20261208140000_hand_cricket_toss_and_animations.sql` — server-selected toss winner and bat/bowl choice, including rematches.
4. `20261208160000_hand_cricket_presence_and_wicket_status.sql` — player presence and wicket status handling.
5. `20261209061028_hand_cricket_wicket_limit.sql` — configurable wickets per player and server-side innings-end rules.
6. `20261209101500_hand_cricket_ephemeral_rooms.sql` — one-time room cleanup, temporary chat deletion, leave tracking, and scheduled stale-room cleanup.

These migrations have already been applied to the connected Supabase project. Keep them in version control for reproducibility; do not reapply them to the live database unless intentionally resetting or migrating a new environment. The latest migration also enables a 20-second cleanup job; the room link becomes invalid after the room is deleted.
