#!/usr/bin/env python3
"""Tunes RivalDriver's weights by playing matches. Its human limits stay put.

  tune.py --godot PATH --out DIR [--gens 30] [--persona charger] [--human measured.json]
  tune.py --godot PATH --out DIR --check weights.json     (fresh seeds, no tuning)

Each generation tries variations on the best weights so far, all on the same
matches, and moves towards the better half. With --human (from measure.gd), a
driver also loses points for playing unlike the people in the recordings.
"""
import argparse, json, math, os, random, statistics, subprocess
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
# Weight: (start, lowest, highest). Starts match RivalDriver.DEFAULTS.
SPACE = {
    "charge": (1.0, 0, 3), "flank": (0.5, 0, 3), "breathe": (1.2, 0, 3), "greed": (0.7, 0, 2), "space": (13, 4, 25), "crowd": (0.5, 0, 2),
    "hill": (1.5, 0, 4), "finish": (0.8, 0, 2.5), "caution": (0.7, 0, 2.5), "wary": (0.6, 0, 2.5),
    "punish": (0.4, 0, 2), "near": (0.6, 0, 2), "stick": (0.4, 0, 1.5), "commit": (0.8, 0.35, 1.8),
    "runup": (15, 6, 26), "lead": (0.6, 0, 1.2), "height": (1.45, 1.0, 1.9), "jump": (0.35, 0, 0.9),
    "block": (0.4, 0, 0.9), "feint": (0.15, 0, 0.7), "glance": (0.3, 0.1, 0.7), "brawl": (3.0, 0.5, 8),
}
# What makes each one itself: held fixed while the rest is tuned around it.
PERSONAS = {
    "allround": {},
    "charger": {"caution": 0.1, "wary": 0.1, "charge": 2.2, "block": 0.15, "feint": 0.0},
    "counter": {"caution": 1.4, "wary": 1.4, "block": 0.8, "feint": 0.4},
    "hog": {"hill": 3.6, "near": 1.4, "greed": 0.2, "brawl": 7.0, "crowd": 0.0},
}


def scenarios(weights, level, rounds, seed, tag, human=None):
    me = {"ai": "rival", "level": level, "weights": weights}
    old = {"ai": "old", "level": level}
    plain = {"ai": "rival", "level": level}
    jobs = []
    for arena in range(4):
        for goal in (0, 1):
            jobs.append((f"duel g{goal}", arena, goal, [me, old]))
        jobs.append(("melee g0", arena, 0, [me, old, plain, old]))
    jobs.append(("melee g1", 0, 1, [me, old, plain, old]))
    jobs += [("rival", a, 0, [me, plain]) for a in (0, 1)]
    jobs += [("camper", a, 1, [me, {"ai": "camper", "level": level}]) for a in (0, 1)]
    # The setups people were recorded in, to compare like with like.
    extra = [{"tag": [tag, key], "arena": a, "goal": g, "clutter": c, "seed": seed + 50 + i, "rounds": rounds, "traits": True,
              "cars": [{**me, "level": skill}] + [{"ai": "old", "level": skill}] * (n - 1)}
             for i, key in enumerate(human or {}) for n, g, a, c, skill in [map(int, key.split())]]
    return extra + [{"tag": [tag, name], "arena": a, "goal": g, "seed": seed + i, "rounds": rounds, "cars": cars, "traits": True}
            for i, (name, a, g, cars) in enumerate(jobs)]


def run(args, jobs):
    """Splits the jobs over the workers; a chunk that fails stops everything."""
    jobs = jobs[:]
    random.shuffle(jobs)
    chunks = [c for c in (jobs[i::args.workers * 2] for i in range(args.workers * 2)) if c]

    def one(i):
        src, dst = (os.path.join(args.out, f"{k}_{i}.json") for k in ("jobs", "results"))
        with open(src, "w") as f:
            json.dump(chunks[i], f)
        if os.path.exists(dst):
            os.remove(dst)
        p = subprocess.run(["nice", args.godot, "--headless", "--path", ROOT, "-s", "tools/ai/sim.gd", "--", src, dst],
                           capture_output=True, text=True, timeout=900)
        if "SCRIPT ERROR" in p.stderr or not os.path.exists(dst):
            raise RuntimeError(p.stderr[-2000:])
        with open(dst) as f:
            return json.load(f)

    with ThreadPoolExecutor(args.workers) as pool:
        return [r for part in pool.map(one, range(len(chunks))) for r in part]


def load_human(path):
    """setup -> trait -> (average, spread), where a setup is "cars goal arena clutter skill"."""
    with open(path) as f:
        rows = [r for r in json.load(f) if r["who"] == "human"]
    if len(rows) < 10:
        raise SystemExit(f"Only {len(rows)} usable human rounds in {path}; 10 or more are needed to compare with.")
    groups = {}
    for r in rows:
        groups.setdefault(f"{r['cars']} {r['goal']} {r['arena']} {r['clutter']} {r['skill']}", []).append(r["traits"])
    out = {}
    for k in rows[0]["traits"]:
        if k == "seconds":
            continue
        means = {key: statistics.mean(t[k] for t in g if k in t) for key, g in groups.items() if any(k in t for t in g)}
        # How much one round differs from the next in the same setup.
        rest = [t[k] - means[key] for key, g in groups.items() for t in g if k in t]
        sd = max(math.sqrt(sum(x * x for x in rest) / max(1, len(rest) - len(means))), 1e-3)
        for key, mean in means.items():
            out.setdefault(key, {})[k] = (mean, sd)
    return out


def judge(results, human, like=0.5):
    """tag -> {win, by, unlike, score}. A win is worth 1 whatever the number of
    cars, less what luck alone would give, so 0 is an even match."""
    by, traits = {}, {}
    for r in results:
        tag, name = r["tag"]
        n = len(r["wins"])
        draws = r["rounds"] - sum(r["wins"])
        rate = (r["wins"][0] + draws / n) / r["rounds"]
        even = 1 / n
        by.setdefault(tag, {}).setdefault(name, []).append((rate - even) / (1 - even) if rate > even else (rate - even) / even)
        traits.setdefault((tag, name), []).extend(r["traits"][0])
    out = {}
    for tag, names in by.items():
        means = {k: statistics.mean(v) for k, v in names.items()}
        d = {"by": means, "win": statistics.mean(means.values()), "unlike": 0.0}
        if human:
            gaps = []
            for key, wanted in human.items():
                for k, (mean, sd) in wanted.items():
                    v = [t[k] for t in traits[tag, key] if k in t]
                    if v:
                        gaps.append(min(abs(statistics.mean(v) - mean) / sd, 3))
            d["unlike"] = statistics.mean(gaps)
        # Better than even counts for little, or it buys wins by playing unlike people
        # and makes up for what it is bad at with what it is good at.
        enough = statistics.mean(v if v < 0 else 0.2 * v for v in means.values()) if human else d["win"]
        d["score"] = enough - like * d["unlike"]
        out[tag] = d
    return out


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("--godot", required=True)
    a.add_argument("--out", required=True)
    a.add_argument("--gens", type=int, default=30)
    a.add_argument("--tries", type=int, default=20)
    a.add_argument("--rounds", type=int, default=4, help="per scenario: 17, and one for each setup in --human")
    a.add_argument("--level", type=int, default=1)
    a.add_argument("--persona", choices=PERSONAS, default="allround")
    a.add_argument("--human")
    a.add_argument("--like", type=float, default=0.5, help="how much playing like --human counts, against winning")
    a.add_argument("--start", help="weights.json to start from")
    a.add_argument("--check")
    a.add_argument("--workers", type=int, default=max(1, (os.cpu_count() or 4) - 4))
    a.add_argument("--seed", type=int, default=1)
    args = a.parse_args()
    args.out = os.path.abspath(args.out)
    os.makedirs(args.out, exist_ok=True)
    human = load_human(args.human) if args.human else None
    rng = random.Random(args.seed)

    if args.check:
        with open(args.check) as f:
            tuned = json.load(f)
        jobs = []
        for tag, w in (("tuned", tuned), ("untuned", {})):
            # The same scenarios many times over, in small pieces that spread well.
            for part in range(8):
                jobs += scenarios(w, args.level, args.rounds, 900000 + args.seed * 10007 + part * 100, tag, human)
        for tag, d in judge(run(args, jobs), human).items():
            print(tag, f"win {d['win']:+.2f} unlike {d['unlike']:.2f}", {k: round(v, 2) for k, v in d["by"].items()})
        return

    pinned = PERSONAS[args.persona]
    keys = [k for k in SPACE if k not in pinned]
    unit = lambda k, v: (v - SPACE[k][1]) / (SPACE[k][2] - SPACE[k][1])
    real = lambda x: {**{k: SPACE[k][1] + min(max(v, 0), 1) * (SPACE[k][2] - SPACE[k][1]) for k, v in x.items()}, **pinned}
    start = {k: v[0] for k, v in SPACE.items()}
    if args.start:
        with open(args.start) as f:
            start.update(json.load(f))
    mean = {k: unit(k, start[k]) for k in keys}
    step = {k: 0.18 for k in keys}
    keep = args.tries // 2
    share = [math.log(keep + 1) - math.log(i + 1) for i in range(keep)]
    share = [s / sum(share) for s in share]
    for gen in range(args.gens):
        tries = []
        for _ in range(args.tries // 2):  # Mirrored pairs: less luck in the average.
            z = {k: rng.gauss(0, 1) for k in keys}
            tries += [{k: min(max(mean[k] + s * step[k] * z[k], 0), 1) for k in keys} for s in (1, -1)]
        jobs = [j for i, x in enumerate(tries) for j in scenarios(real(x), args.level, args.rounds, args.seed * 100000 + gen * 100, i, human)]
        marks = judge(run(args, jobs), human, args.like)
        order = sorted(range(len(tries)), key=lambda i: -marks[i]["score"])[:keep]
        new = {k: sum(s * tries[i][k] for s, i in zip(share, order)) for k in keys}
        for k in keys:
            spread = math.sqrt(sum(s * (tries[i][k] - mean[k]) ** 2 for s, i in zip(share, order)))
            step[k] = min(max(0.75 * step[k] + 0.25 * spread, 0.03), 0.25)
        mean = new
        avg = statistics.mean(m["win"] for m in marks.values())
        print(f"{args.persona} gen {gen + 1}: average win {avg:+.2f}, best {marks[order[0]]['win']:+.2f}, unlike {statistics.mean(m['unlike'] for m in marks.values()):.2f}, step {statistics.mean(step.values()):.3f}", flush=True)
        with open(os.path.join(args.out, "weights.json"), "w") as f:
            json.dump({k: round(v, 3) for k, v in real(mean).items()}, f, indent=1)


if __name__ == "__main__":
    main()
