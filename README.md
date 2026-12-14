<div align="center">

# 🏏 Hand Cricket

### One hand. Six numbers. Endless fun.

A classic schoolyard game, brought online. Create a private room, invite a friend, win the toss, and play ball by ball — right in your browser.

<p>
  <a href="https://hand-cricket-subhuai.vercel.app/">
    <img src="https://img.shields.io/badge/▶%20PLAY%20NOW-LIVE%20WEBSITE-16a085?style=for-the-badge" alt="Play Hand Cricket now">
  </a>
</p>

<p>
  <img src="https://img.shields.io/badge/BRANCH-hand--cricket-147d70?style=flat-square" alt="Dedicated Hand Cricket branch">
  <img src="https://img.shields.io/badge/FRONTEND-HTML%20%7C%20CSS%20%7C%20JavaScript-e5a33b?style=flat-square" alt="HTML CSS JavaScript">
  <img src="https://img.shields.io/badge/BACKEND-Supabase-3ecf8e?style=flat-square" alt="Supabase backend">
  <img src="https://img.shields.io/badge/HOSTED%20ON-Vercel-111111?style=flat-square" alt="Hosted on Vercel">
</p>

[**Play the game**](https://hand-cricket-subhuai.vercel.app/) · [Explore the source](hand-cricket/) · [Report an issue](https://github.com/subhadip2217/my-game/issues)

</div>

---

## ✨ The game, in a nutshell

Remember choosing numbers with your fingers during a school break? This is that game — now online. Challenge a friend in a private room, take turns batting and bowling, and see who handles the pressure.

- **Create a room** and share its invite link or room code.
- **Join the toss** when the second player arrives. The toss winner chooses to bat or bowl.
- **Pick a number from 1 to 6** at the same time as your opponent.
- **Choose the wicket limit** (1, 2, 3, 5 or 10 wickets per player) along with overs before creating a room.
- **Score runs** when the numbers do not match. A matching number costs the batter a wicket; the innings ends only at the selected wicket or overs limit.
- **Chase the target** and win the match. Then play a rematch in the same room!
- **Persistent invite links** — leaving the room does not invalidate the link or delete the room and match state. Temporary chat is cleared when both players leave.

## 🎬 Three little stories

The story button on the game opens three animated memories. Pick one and let it play.

<table>
  <tr>
    <td align="center" width="33%">
      <strong>01 · The Last Over</strong><br>
      <sub>A schoolyard rivalry, a close game, and a friendship that lasts.</sub><br><br>
      <img src="hand-cricket/assets/hand-cricket-story.gif" alt="The Last Over animated story" width="250">
    </td>
    <td align="center" width="33%">
      <strong>02 · Chemistry Lab Memories</strong><br>
      <sub>A second animated trip back to school and the moments worth remembering.</sub><br><br>
      <img src="hand-cricket/assets/hand-cricket-chemistry-lab-memories.gif" alt="Chemistry Lab Memories animated story" width="250">
    </td>
    <td align="center" width="33%">
      <strong>03 · Toss to Victory</strong><br>
      <sub>From the coin toss to the final win.</sub><br><br>
      <img src="hand-cricket/assets/hand-cricket-toss-to-victory.gif" alt="Toss to Victory animated story" width="250">
    </td>
  </tr>
</table>

## 🏆 What's inside

| Feature | What it does |
| --- | --- |
| 🔐 Private rooms | Create an invite-only room with a shareable link or room code |
| 🔗 Direct invites | Shared links open a join-only screen with the room code prefilled |
| 🪙 Fair toss | A server-side toss decides who gets to choose bat or bowl |
| ✋ Secret picks | Both players choose 1–6 simultaneously |
| 🏏 Classic rules | Matching numbers take the batter out; other picks score runs |
| ⏱️ Flexible overs | Choose 1, 2, 3, 5, 10, or 20 overs |
| 🎯 Wicket settings | Choose 1, 2, 3, 5, or 10 wickets per player |
| 📊 Live match view | Follow the score, target, and ball-by-ball history |
| 👀 Spectators | Let others watch the match |
| 💬 Room chat | Talk while the match is happening; messages are cleared when both players leave |
| 🔁 Rematches | Play again in the same room without losing the room or players |
| 🥇 Leaderboard | Keep track of completed-match wins |
| 🎉 Match effects | Match setup intro, wicket-by-wicket / last-wicket alerts, innings-change animation, and celebrations for fours and sixes |

## 🎮 Match rules

1. Two players enter the same room. The game runs a toss.
2. The toss winner chooses to bat or bowl.
3. On each ball, both players secretly pick a number from **1–6**.
4. If the numbers match, the batter loses one wicket. Otherwise, the batter adds their number to the score.
5. An innings ends when the selected wickets are used or the selected overs are completed.
6. After the innings, the other player chases the target. The higher score wins.

## 🧰 Built with

- **HTML, CSS and JavaScript** — responsive browser interface; no frontend framework or build step.
- **Supabase** — PostgreSQL-backed game state and restricted database functions.
- **Vercel** — static site hosting and production deployment.

## 🚀 Run it locally

You only need Python 3 (or another static HTTP server).

```bash
git clone -b hand-cricket https://github.com/subhadip2217/my-game.git
cd my-game/hand-cricket
python -m http.server 8000
```

Open **http://localhost:8000** in your browser.

> Use a local HTTP server rather than opening `index.html` directly with `file://`.

## 🗄️ Supabase setup

The SQL migrations are in [`hand-cricket/supabase/migrations/`](hand-cricket/supabase/migrations/). They are ordered by filename:

1. `20261208085346_hand_cricket_multiplayer.sql`
2. `20261208120000_hand_cricket_rematch.sql`
3. `20261208140000_hand_cricket_toss_and_animations.sql`
4. `20261208160000_hand_cricket_presence_and_wicket_status.sql`
5. `20261209061028_hand_cricket_wicket_limit.sql`
6. `20261209101500_hand_cricket_ephemeral_rooms.sql`
7. `20261210063637_restore_persistent_room_links.sql`
8. `20261210063739_keep_room_chat_temporary.sql`

They have already been applied to the Supabase project used by the live game. For a separate Supabase project, review and apply the migrations in order, then update the frontend's project URL and publishable key in `hand-cricket/index.html`.

**Security note:** the browser uses a public publishable key and restricted `hc_*` database functions. Never put a Supabase service-role key in frontend code.

## ☁️ Deploy with Vercel

1. Import this repository into Vercel.
2. Select the **`hand-cricket`** Git branch.
3. Set the **Root Directory** to `hand-cricket`.
4. Choose the **Other** framework preset and leave the build command empty.
5. Deploy.

The production game is available at:

**https://hand-cricket-subhuai.vercel.app/**

## 📁 Project layout

```text
my-game/
├── README.md
└── hand-cricket/
    ├── index.html
    ├── README.md
    ├── assets/
    │   ├── hand-cricket-story.gif
    │   ├── hand-cricket-chemistry-lab-memories.gif
    │   └── hand-cricket-toss-to-victory.gif
    └── supabase/
        └── migrations/
            ├── 20261208085346_hand_cricket_multiplayer.sql
            ├── 20261208120000_hand_cricket_rematch.sql
            ├── 20261208140000_hand_cricket_toss_and_animations.sql
            ├── 20261208160000_hand_cricket_presence_and_wicket_status.sql
            ├── 20261209061028_hand_cricket_wicket_limit.sql
            ├── 20261209101500_hand_cricket_ephemeral_rooms.sql
            ├── 20261210063637_restore_persistent_room_links.sql
            └── 20261210063739_keep_room_chat_temporary.sql
```

---

<div align="center">

**Made for the friends who still say, “One more over?”** 🏏

[▶ Play Hand Cricket](https://hand-cricket-subhuai.vercel.app/)

</div>
