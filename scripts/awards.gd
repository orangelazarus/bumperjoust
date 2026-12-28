class_name Awards
## What everybody is remembered for at the end of a match. JoustMatch counts
## things in Car.stats over all rounds; the host turns them into awards.

const EACH := 2              ## Awards per player at most.

## [title, stat, 1 for the most or -1 for the least, how much it takes, what to say].
## A stat "a/b" is one divided by the other. Nobody gets an award on a tie.
const LIST := [
	["MOST DEADLY", "knockouts", 1, 1.0, "%d knockouts"],
	["HEAVY HITTER", "best_hit", 1, 25.0, "one hit for %d"],
	["MARKSMAN", "clean/hits", 1, 0.3, "%d%% clean hits"],
	["DENTIST", "face", 1, 2.0, "%d in the face"],
	["MOST DISHONORABLE", "behind", 1, 2.0, "%d hits from behind"],
	["DEATH FROM ABOVE", "above", 1, 1.0, "%d from above"],
	["ROAD RAGE", "ram", 1, 25.0, "%d ramming damage"],
	["BEST PROTECTED", "blocked", 1, 2.0, "%d strikes blocked"],
	["UNBLOCKABLE", "cancels", 1, 1.0, "%d blocks cancelled"],
	["JUMPY", "wasted", 1, 3.0, "%d blocks at nothing"],
	["KANGAROO", "jumps", 1, 3.0, "%d jumps"],
	["PUNCHING BAG", "taken", 1, 100.0, "%d damage taken"],
	["UNTOUCHABLE", "taken", -1, 0.0, "only %d damage taken"],
	["MOST HARMLESS", "dealt", -1, 0.0, "only %d damage dealt"],
	["MOST COWARDLY", "fled/seated", 1, 0.12, "running away %d%% of the time"],
	["SPEED DEMON", "metres/seated", 1, 3.0, "%.1f m/s on average"],
	["SUNDAY DRIVER", "metres/seated", -1, 0.0, "%.1f m/s on average"],
	["LONGEST LIFE", "seated", 1, 20.0, "%d s in the seat"],
	["SHORTEST LIFE", "seated", -1, 0.0, "%d s in the seat"],
	["CRASH TEST DUMMY", "crashes", 1, 4.0, "%d walls hit"],
	["PINBALL", "bounces", 1, 3.0, "%d bumpers hit"],
	["MAGPIE", "pickups", 1, 3.0, "%d pickups"],
	["KING OF THE HILL", "hill", 1, 5.0, "%d s alone on top"],
]


static func value(car: Car, stat: String) -> float:
	var parts := stat.split("/")
	var v: float = car.stats.get(parts[0], 0.0)
	return v if parts.size() == 1 else v / maxf(1.0, car.stats.get(parts[1], 0.0))


## [[car number, title, detail], ...]. Those that somebody earned by the widest
## margin go first; everybody gets one before anybody gets a second.
static func give(cars: Array[Car]) -> Array:
	var earned: Array[Dictionary] = []
	for a: Array in LIST:
		var order := range(cars.size())
		var worth := cars.map(func(c: Car) -> float: return value(c, a[1]))
		order.sort_custom(func(x: int, y: int) -> bool: return worth[x] * a[2] > worth[y] * a[2])
		var first: float = worth[order[0]]
		var second: float = worth[order[1]] if order.size() > 1 else 0.0
		var gap := absf(first - second)
		var most := maxf(absf(first), absf(second))
		if first < a[3] or most <= 0.0 or gap < 0.01 * most:
			continue
		var shown := first * 100.0 if "%%" in a[4] else first
		var detail: String = a[4] % (shown if "%.1f" in a[4] else roundi(shown))
		if roundi(shown) == 1:
			detail = detail.replace("knockouts", "knockout").replace("blocks", "block")
		earned.append({"car": order[0], "title": a[0], "detail": detail, "margin": gap / most})
	earned.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x.margin > y.margin)
	var given := []
	var count := []
	count.resize(cars.size())
	count.fill(0)
	for turn in EACH:
		for e in earned:
			if count[e.car] == turn and not e.has("given"):
				e.given = true
				count[e.car] += 1
				given.append([e.car, e.title, e.detail])
	for i in cars.size():
		if count[i] == 0:
			given.append([i, "GOOD SPORT", "showed up, held on"])
	return given
