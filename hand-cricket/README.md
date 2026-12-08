# Hand Cricket

A no-install, responsive browser game for classic hand cricket.

## Included
- Private invite rooms with a shareable URL or 12-character code.
- Two player seats; additional guests can join as spectators.
- Simultaneous secret number picks (1–6) so the opponent cannot see a pick early.
- Classic batting rule: matching numbers are OUT; otherwise the batter scores their number.
- Configurable 1, 2, 3, 5, 10, or 20 overs per innings.
- Automatic innings switch, target chase, live score, ball history, room chat, and leaderboard.
- Play rematches in the same room; keep both players and chat, and count every completed match on the leaderboard.
- A server-side coin toss runs when the second player joins and before each rematch; the toss winner chooses to bat or bowl.
- Animated celebrations for fours and sixes, plus a wicket-out effect visible to everyone in the room.

## Backend
The game uses the existing `hand-drive` Supabase project. Game tables live in the non-exposed `private` schema. Browser clients call restricted `hc_*` database functions; the client contains only the public publishable key, never a service-role key.

## Deploy
Import `subhadip2217/my-game` into Vercel and choose the `hand-cricket` branch. Set the framework preset to **Other**, use no build command, and publish the repository root as static output. The game URL will be `https://YOUR-DEPLOYMENT/hand-cricket/`.

The project can also be served by any static web server. For local testing, serve the repository folder over HTTP rather than opening the file with `file://`.

## Migration
The migrations are `supabase/migrations/20261208085346_hand_cricket_multiplayer.sql` and `supabase/migrations/20261208120000_hand_cricket_rematch.sql`. Both have been applied to the connected Supabase project. Rematches keep the same room and players while each completed match remains counted in the leaderboard. The toss update is in `supabase/migrations/20261208140000_hand_cricket_toss_and_animations.sql`; it adds a server-selected toss winner and bat/bowl choice, including a fresh toss before each rematch.