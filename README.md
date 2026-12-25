# Bumper Joust

Bumper cars with lances. Made with Godot 4.8 (standard build, no C#). No external assets.

**Play:** download the Windows or Linux build from Releases, unpack it and run it.

**Play online:** Bumper Joust is a game on pooldooks.com, for 2 to 4 players. Someone starts it there; the others join in the browser, or choose "Join online game" in the downloaded game and type the share code. Keep the files that come with the download together: the game needs them to play online.

**Develop:** run `tools/get_webrtc.sh` once (without it the game works, but can't join online games), then open `project.godot` in Godot and press F5.

## Rules

- **Rider** health at zero: you are unseated and out. **Car** health at zero: you cannot drive, but you can still aim.
- Lance damage depends on closing speed *along the lance*, whoever is moving. The faster you charge a parked wreck's lance, the more it hurts you.
- A wreck is the underdog: its lance swings about half as fast and does 75% damage. Circle around it and strike from the side.
- Lance line through the rider: a clean hit, mostly rider damage. Off-centre: a glance, mostly car damage.
- Rams damage cars, mainly the one being hit. Ramming a wreck partly hurts its rider.
- First to 3 rounds. If everyone is wrecked, or time runs out, the healthiest rider wins.

## Arenas

Classic, Grand, Colossal and Tiltyard (long and narrow). Obstacles can be off, a few or lots, and are placed at random each round:

- **Pillars** block lances.
- **Tyre stacks** soak up your speed. Lances pass over them.
- **Pinball bumpers** throw you back. Lances pass over them.

## Controls

| | Drive | Lance |
|---|---|---|
| Solo / Player 1 | WASD | mouse turns the camera and the lance follows, or Q / E |
| Player 2 | arrows | `,` / `.` |
| Gamepad | left stick | right stick turns the camera and the lance follows |

With a mouse or gamepad, driving is relative to the camera: forward is where you look. With Q / E aiming, the camera follows the car and WASD steers it directly.

Mouse and stick look speed are set in the main and pause menus. They only affect the camera; the lance has a fixed top speed.

Esc or Start pauses. With two players, a single gamepad goes to Player 2.

## Code

- `scripts/rules.gd`: every tuning number and the damage formulas. Start here to change the feel.
- `scripts/joust_match.gd`: collisions, strikes, rounds. `scripts/car.gd`: driving and the car model.
- `scripts/arena_map.gd`: arena sizes and random obstacles. `scripts/arena.gd` draws them.
- `scripts/ai_driver.gd`, `scripts/player_driver.gd`: who controls a car.
- `scripts/player_view.gd`: camera and HUD. `scripts/main.gd`: menus.

## Online

One player hosts, normally in their browser: it runs the only real copy of the match and sends snapshots 30 times a second. The others send steering and aim, nothing else, so an altered client can't move faster, swing faster or claim hits. (The host could cheat, and has no delay.) Each client moves every car forward locally and corrects to the snapshots, so your own car responds at once.

- `scripts/net/net_session.gd`: host and client. `remote_driver.gd`: a remote player's input, checked.
- `scripts/net/webrtc_link.gd`: direct connections between players. There is no relay, so a strict firewall or mobile network can prevent a connection.
- `scripts/net/portal.gd`: messages to and from the page that embeds the game.
- `scripts/net/pooldooks.gd`: the same messages for the downloaded game, which signs in as a guest and asks the site itself. For testing: `BumperJoust -- --join=ABC123 --name=Alex --site=http://localhost:3000`.

Test the browser build locally by exporting the Web preset. Opened on its own it is the normal single-player game.

Tests: `godot --headless --path . -s tests/run_tests.gd`

Release: `git tag v0.4.0 && git push origin v0.4.0`. GitHub Actions tests, builds and publishes it.
