# Bumper Joust

Bumper cars with lances. Made with Godot 4.8 (standard build, no C#). No external assets.

**Play:** download the Windows or Linux build from Releases, unpack it and run it.

**Play online:** Bumper Joust is a game on pooldooks.com, for up to 4 players, or alone against the computer. Someone starts it there; the others join in the browser, or choose "Join online game" in the downloaded game and type the share code. Keep the files that come with the download together: the game needs them to play online.

**Develop:** run `tools/get_webrtc.sh` once (without it the game works, but can't join online games), then open `project.godot` in Godot and press F5.

## Rules

- **Rider** health at zero: you are unseated and out. **Car** health at zero: you cannot drive, but you can still aim.
- Lance damage depends on closing speed *along the lance*, whoever is moving. The faster you charge a parked wreck's lance, the more it hurts you.
- A broken car goes haywire: it bolts, spins, reverses and hops on its own, with or without its rider, and rams whatever is in the way. The rider can only aim and block. If every car left is broken, the round has 15 seconds left.
- A wreck is the underdog: its lance swings about half as fast and does 75% damage. Circle around it and strike from the side.
- Lance line through the rider: a clean hit, mostly rider damage. Off-centre or low: a glance, mostly car damage.
- **In the face:** tilt the lance up a little and hit the helmet for 40% more. A little too much and it goes over their head.
- **Jump** over a lance, a tyre stack or a whole car. Each jump costs a point. You start a round with one and can hold three; green arrows give one each and come back after a few seconds. In the air you cannot accelerate or turn much.
- **Block** just before a lance lands. Each block costs a point, hit or miss: you start a round with one (the main menu can change that, and the same for jumps), can hold three, and blue shields out in the open give one each. The guard faces where your lance points: well off, it stops 15%; on target, 85%. On target *and* raised in the last 0.15 s is a **perfect block**, and the attacker takes all of it instead. A block that stops at least half also throws the attacker off like a pinball bumper. It is up for 0.3 s, a miss leaves you open for about a second, and your own lance cannot strike meanwhile. It only works against speed the *attacker* brings: drive into a lance that is standing still and it does nothing, and a perfect block never sends your own speed back. Rams and stomps go straight through. A wreck blocks half as much and never perfectly. You cannot tilt up far enough to fully stop a steep stab from above.
- **Cancel a block**: when your strike is blocked, the lances lock for 0.35 s. Block back in that moment, but not in the first 0.1 s (nobody reacts that fast, so an earlier press does nothing and costs nothing). It costs a block, and nothing comes back at you: the blocker loses their shield, is thrown off instead, and cannot strike for 0.8 s. A cancel cannot itself be cancelled.
- **From above:** drive or jump off a deck with the lance pointing down. Falling is speed like any other, so the further you fall, the harder it hits. Landing on a car stomps it, too.
- **Drag the lance along the ground** and it throws sparks and leaves a burning trail for 2.5 seconds. Every other car that touches it takes 5 damage (less with three or more cars), again every half second for as long as it stays on. It never hurts riders, wrecks, or whoever made it. Jump over it, or drive around.
- Rams damage cars, mainly the one being hit. Ramming a wreck partly hurts its rider.
- Who starts where is drawn at random for each match. After every round, everybody moves on one start clockwise; in a duel you swap ends.
- First to 3 rounds. The last one seated wins the round. If time runs out first, whoever is still seated with the most **points** wins: one for each point of damage you did, to riders and cars, and 50 for a knockout. If that is level, the healthier rider wins. The points are beside the names at the top, in gold for the leader (in King of the hill, the seconds held).
- When the match is over, everybody gets one or two awards for what they did most, or least, over all its rounds (`scripts/awards.gd`).

## King of the hill

Set "Goal" in the main menu. The raised middle of the arena is the hill (Grand gets one just for this), and it glows in its king's colour.

- Be the only working car on it and your time runs. With two or more up there, nobody's does. 20 seconds in all take the round, or 10 with three or more cars; first to 3 rounds.
- Being unseated costs you 3 seconds, a broken car 7. Then you are back with a new car, far from the others. You keep the time you have held.
- A broken car on the hill neither holds it nor contests it.
- If the clock runs out, the longest reign wins the round.

## Arenas

Classic (a hill in the middle), Grand (two decks), Colossal (two storeys) and Tiltyard (long and narrow, with a raised track along the centre). Ramps lead up, and every edge is a way down. The top deck always has a jump point on it, unless it is the hill. Obstacles can be off, a few or lots, and are placed at random each round:

- **Pillars** block lances.
- **Tyre stacks** soak up your speed. Lances pass over them.
- **Pinball bumpers** throw you back. Jump on top of one and it throws you nearly three times as high as a jump: come down on somebody for a much harder stomp, or point the lance down and stab them from above. Lances pass over them.

## Controls

| | Drive | Lance | Jump | Block |
|---|---|---|---|---|
| Solo / Player 1 | WASD | mouse turns the camera and the lance follows, up and down too; or Q / E and R / F | Space | right click or C |
| Player 2 | arrows | `,` / `.` and `;` / `/` | Enter | `'` |
| Gamepad | left stick | right stick turns the camera and the lance follows | A or RB | B or LB |
| Touch | left thumb | right thumb | tap the right side | BLOCK button |

With a mouse or gamepad, driving is relative to the camera: forward is where you look. With Q / E aiming, the camera follows the car and WASD steers it directly.

Mouse and stick look speed are set in the main and pause menus. They only affect the camera; the lance has a fixed top speed.

Esc or Start pauses. With two players, a single gamepad goes to Player 2.

## Code

- `scripts/rules.gd`: every tuning number and the damage formulas. Start here to change the feel.
- `scripts/joust_match.gd`: collisions, strikes, rounds. `scripts/car.gd`: driving and the car model.
- `scripts/arena_map.gd`: arena sizes and random obstacles. `scripts/arena.gd` draws them.
- `scripts/ai_driver.gd`, `scripts/player_driver.gd`: who controls a car.
- `scripts/rival_driver.gd`: a computer driver with human limits (it sees late, aims loosely, mistimes). The usual opponent; in the last 30 seconds it goes for the leader if it is behind on points, and takes care if it is ahead. It goes round or over a burning trail if it notices it and does not think the burn worth it, and sometimes leaves one itself for whoever is coming after it. `ai_driver.gd` is the previous one, which it builds on. To compare them: `-- --ai=old`, or `-- --ai=blind` for a random pick each match.
- `scripts/recorder.gd`: with `-- --record`, saves local matches to `user://recordings`. `tools/ai/measure.gd` describes how people played in them, and `tools/ai/tune.py` tunes the rival driver by simulation to win and to play like them.
- `scripts/player_view.gd`: camera and HUD. `scripts/main.gd`: menus.

## Online

One player hosts, normally in their browser: it runs the only real copy of the match and sends snapshots 30 times a second. The others send steering, aim, and jump and block presses, nothing else, so an altered client can't move faster, swing faster or claim hits. (The host could cheat, and has no delay.) Each client moves every car forward locally and corrects to the snapshots, so your own car responds at once. The host waits 80 ms before settling a hit on a remote player, in case their block is still on its way.

- `scripts/net/net_session.gd`: host and client. Raise `RULES` when a change means old and new versions cannot play together. `remote_driver.gd`: a remote player's input, checked.
- `scripts/net/webrtc_link.gd`: direct connections between players. There is no relay, so a strict firewall or mobile network can prevent a connection.
- `scripts/net/portal.gd`: messages to and from the page that embeds the game.
- `scripts/net/pooldooks.gd`: the same messages for the downloaded game, which signs in as a guest and asks the site itself. For testing: `BumperJoust -- --join=ABC123 --name=Alex --site=http://localhost:3000`.

Test the browser build locally by exporting the Web preset. Opened on its own it is the normal single-player game.

Tests: `godot --headless --path . -s tests/run_tests.gd`

Release: `git tag v0.4.0 && git push origin v0.4.0`. GitHub Actions tests, builds and publishes it.
