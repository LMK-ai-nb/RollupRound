"""Independent exact enumeration and optional SciPy mixed-integer comparison."""
from dataclasses import dataclass
from fractions import Fraction
from itertools import product
import argparse
import json
from pathlib import Path
from random import Random
import subprocess

ROOT = Path(__file__).resolve().parents[1]
SEED = 86431


def units_text(number):
    value = number * 10**9
    assert value.denominator == 1
    ticks = int(value)
    whole, tail = divmod(abs(ticks), 10**9)
    decimal = f".{tail:09d}".rstrip("0") if tail else ""
    return ("-" if ticks < 0 else "") + str(whole) + decimal


def bracket(value):
    return (value.__floor__(), value.__ceil__())


def grouped_axis(prefix, size):
    root = f"{prefix}_all"
    groups = [f"{prefix}_g{value}" for value in range(min(4, size))]
    leaves = [f"{prefix}{i}" for i in range(size)]
    nodes = [{"id": root}] + [{"id": group, "parent": root} for group in groups]
    nodes += [{"id": leaf, "parent": groups[i % len(groups)]} for i, leaf in enumerate(leaves)]
    return nodes, leaves


def random_case(rng, rows, columns, dense=False, pinned=True):
    row_tree, row_ids = grouped_axis("r", rows)
    column_tree, column_ids = grouped_axis("c", columns)
    step = rng.choice(["1", "0.25", "0.05", "0.1"])
    cells, previous = [], []
    for row, col in product(row_ids, column_ids):
        if not dense and rng.randrange(4) == 0:
            continue
        raw = Fraction(rng.randrange(-93, 138), 100)
        low, high = bracket(raw / Fraction(step))
        cell = {"row": row, "column": col, "value": units_text(raw)}
        if pinned and rng.randrange(8) == 0:
            cell["locked"] = units_text(rng.choice((low, high)) * Fraction(step))
        cells.append(cell)
        if rng.randrange(3) != 0:
            before = rng.choice((low, high, low - 1))
            previous.append({"row": row, "column": col, "rounded": units_text(before * Fraction(step))})
    request = {
        "version": 1, "step": step, "rows": row_tree, "columns": column_tree,
        "cells": cells, "previous": previous,
        "priority": rng.choice(["accuracy", "stability"]),
        "midpoint": rng.choice(["even", "away"]),
        "total_policy": rng.choice(["nearest", "nearest_feasible"]),
    }
    model = independent_model(request)
    if pinned:
        for axis_key in ("rows", "columns"):
            for node in request[axis_key][1:]:
                if rng.randrange(9) == 0:
                    low, high = model.margins[axis_key, node["id"]].bounds
                    node["target"] = units_text(rng.choice((low, high)) * model.step)
        if rng.randrange(7) == 0:
            low, high = bracket(sum(model.raw))
            request["total"] = units_text(rng.choice((low, high)) * model.step)
    return request


@dataclass
class Margin:
    indices: list
    bounds: tuple


@dataclass
class Model:
    keys: list
    raw: list
    values: list
    prior: dict
    margins: dict
    candidates: list
    step: Fraction
    priority: str

    def score(self, picked):
        error = sum(abs(v - raw) for v, raw in zip(picked, self.raw)) * self.step
        changes = sum(picked[i] != v for i, v in self.prior.items())
        return (changes, error) if self.priority == "stability" else (error, changes)

    def accepts(self, picked, target):
        if sum(picked) != target or any(v not in choices for v, choices in zip(picked, self.values)):
            return False
        for margin in self.margins.values():
            low, high = margin.bounds
            if not low <= sum(picked[i] for i in margin.indices) <= high:
                return False
        return True


def independent_model(request):
    step = Fraction(request["step"])
    keys, raw, values = [], [], []
    for cell in request["cells"]:
        keys.append((cell["row"], cell["column"]))
        raw.append(Fraction(cell["value"]) / step)
        low, high = bracket(raw[-1])
        if "locked" in cell:
            exact = int(Fraction(cell["locked"]) / step)
            low = high = exact
        values.append(tuple(range(low, high + 1)))
    prior = {(v["row"], v["column"]): Fraction(v["rounded"]) / step for v in request.get("previous", [])}
    compare_prior = {i: prior[key] for i, key in enumerate(keys) if key in prior}
    margins = {}
    for coordinate, axis_name in enumerate(("rows", "columns")):
        axis = request[axis_name]
        parents = {node["id"]: node.get("parent") for node in axis}
        children = {key: [] for key in parents}
        for i, key in enumerate(keys):
            current = key[coordinate]
            while current is not None:
                children[current].append(i)
                current = parents[current]
        for node in axis:
            indices = children[node["id"]]
            if "target" in node:
                fixed = int(Fraction(node["target"]) / step)
                bounds = (fixed, fixed)
            else:
                bounds = bracket(sum((raw[i] for i in indices), Fraction(0)))
            margins[axis_name, node["id"]] = Margin(indices, bounds)
    total = sum(raw, Fraction(0))
    if "total" in request:
        candidates = [int(Fraction(request["total"]) / step)]
    else:
        if request.get("midpoint", "even") == "away":
            target = (abs(total) + Fraction(1, 2)).__floor__() * (-1 if total < 0 else 1)
        else:
            target = round(total)
        candidates = [target]
        if request.get("total_policy") == "nearest_feasible":
            candidates.extend(v for v in sorted(set(bracket(total))) if v != target)
    return Model(keys, raw, values, compare_prior, margins, candidates, step, request.get("priority", "accuracy"))


def best_by_enumeration(model):
    for target in model.candidates:
        best = min((model.score(picked) for picked in product(*model.values) if model.accepts(picked, target)), default=None)
        if best is not None:
            return target, best
    return None


def best_by_milp(model):
    import numpy as np
    from scipy.optimize import milp, Bounds, LinearConstraint

    lower = [min(choices) for choices in model.values]
    upper = [max(choices) for choices in model.values]
    size = len(lower)
    base_constraints = list(model.margins.values())
    errors, changes = [], []
    for i, (lo, hi, value) in enumerate(zip(lower, upper, model.raw)):
        errors.append(int((abs(hi - value) - abs(lo - value)) * model.step * 1000))
        changes.append(int(hi != model.prior[i]) - int(lo != model.prior[i]) if i in model.prior else 0)
    objectives = (changes, errors) if model.priority == "stability" else (errors, changes)

    def stage(cost, groups, target, lock=None):
        matrix, low, high = [], [], []
        for margin in groups:
            row = np.zeros(size)
            row[margin.indices] = 1
            matrix.append(row)
            low.append(margin.bounds[0])
            high.append(margin.bounds[1])
        matrix.append(np.ones(size))
        low.append(target)
        high.append(target)
        if lock is not None:
            matrix.append(objectives[0])
            low.append(lock)
            high.append(lock)
        return milp(cost, integrality=np.ones(size), bounds=Bounds(lower, upper),
                    constraints=LinearConstraint(np.array(matrix), low, high), options={"mip_rel_gap": 0})

    for target in model.candidates:
        first = stage(objectives[0], base_constraints, target)
        if first.status == 2:
            continue
        assert first.success, first.message
        initial = [round(value) for value in first.x]
        assert model.accepts(initial, target)
        fixed = sum(cost * value for cost, value in zip(objectives[0], initial))
        second = stage(objectives[1], base_constraints, target, fixed)
        assert second.success, second.message
        chosen = [round(value) for value in second.x]
        assert model.accepts(chosen, target)
        assert sum(cost * value for cost, value in zip(objectives[0], chosen)) == fixed
        return target, model.score(chosen)
    return None


def batch(cases):
    payload = "\n".join(json.dumps(case, separators=(",", ":")) for case in cases) + "\n"
    run = subprocess.run(["node", "tests/batch.mjs"], cwd=ROOT, input=payload, capture_output=True,
                         encoding="utf-8", check=True, timeout=120)
    return [json.loads(line) for line in run.stdout.splitlines()]


def check_one(model, response, expected):
    report = response["report"]
    assert response["verdict"] == "verified", response
    if expected is None:
        assert report["status"] == "infeasible", report
        return False
    assert report["status"] == "rounded", report
    result = report["result"]
    value_units = {(item["row"], item["column"]): Fraction(item["rounded"]) / model.step for item in result["cells"]}
    assert len(value_units) == len(model.keys) == len(result["cells"])
    chosen = [value_units[key] for key in model.keys]
    assert all(value.denominator == 1 for value in chosen)
    chosen_target, best = expected
    assert model.accepts(chosen, chosen_target)
    assert Fraction(result["total"]) / model.step == chosen_target
    assert model.score(chosen) == best, (model.score(chosen), best)
    return True


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--scipy", action="store_true", help="Also compare medium instances with scipy.optimize.milp")
    args = parser.parse_args()
    rng = Random(SEED)
    small = [random_case(rng, rng.randrange(1, 4), rng.randrange(1, 4)) for _ in range(640)]
    fixtures = [json.loads(p.read_text(encoding="utf-8")) for p in sorted((ROOT / "examples").glob("*.json"))]
    small += fixtures
    medium = [random_case(rng, 7 + i % 4, 8 + i % 3, dense=True, pinned=(i % 3 == 0)) for i in range(18)] if args.scipy else []
    if args.scipy:
        for count in (9, 11):
            impossible = random_case(rng, count, 10, dense=True, pinned=False)
            impossible["step"] = "1"
            impossible["total_policy"] = "nearest_feasible"
            for cell in impossible["cells"]:
                if cell["column"] == "c0":
                    if cell["row"] in ("r0", "r1"):
                        cell.update(value="0.5", locked="1")
                    else:
                        cell["value"] = "0"
            medium.append(impossible)
    shuffled = []
    for request in fixtures:
        copied = json.loads(json.dumps(request))
        for field in ("rows", "columns", "cells", "previous"):
            rng.shuffle(copied.get(field, []))
        shuffled.append(copied)

    row_tree, row_ids = grouped_axis("r", 64)
    column_tree, col_ids = grouped_axis("c", 64)
    dense = {"version": 1, "step": "1", "rows": row_tree, "columns": column_tree,
             "cells": [{"row": r, "column": c, "value": "0.5"} for r, c in product(row_ids, col_ids)]}
    oversized = {**dense, "cells": dense["cells"] + [dense["cells"][0]]}
    scale_edge = {**dense, "cells": [{**cell, "value": "1000000"} for cell in dense["cells"]]}
    requests = [{"request": q} for q in small + medium + shuffled] + [
        {"request": dense, "summary": True}, {"request": oversized}, {"request": scale_edge, "summary": True},
    ]
    output = batch(requests)
    assert len(output) == len(requests)
    small_success = 0
    medium_success = 0
    for index, request in enumerate(small + medium):
        model = independent_model(request)
        expected = best_by_enumeration(model) if index < len(small) else best_by_milp(model)
        try:
            possible = check_one(model, output[index], expected)
        except AssertionError as error:
            raise AssertionError(f"reference case {index} disagreed: {json.dumps(request)}") from error
        if index < len(small):
            small_success += possible
        else:
            medium_success += possible

    for i in range(len(fixtures)):
        original = output[len(small) - len(fixtures) + i]
        permuted = output[len(small) + len(medium) + i]
        assert permuted["report"] == original["report"]
    full, rejected, precision = output[-3:]
    assert full["verdict"] == precision["verdict"] == "verified"
    assert full["report"] == {"status": "rounded", "result": {"total": "2048", "cells": 4096, "absolute_error": "2048"}}
    assert precision["report"]["result"] == {"total": "4096000000", "cells": 4096, "absolute_error": "0"}
    assert rejected["report"]["status"] == "invalid"
    report = {
        "seed": SEED, "enumerated": len(small), "enumerated_feasible": small_success,
        "enumerated_infeasible": len(small) - small_success,
        "scipy_instances": len(medium), "scipy_feasible": medium_success,
        "scipy_infeasible": len(medium) - medium_success,
        "permutation_cases": len(fixtures), "dense_cells": 4096, "dense_total": "2048",
        "large_decimal_total": "4096000000", "max_cell_bound_rejected": True,
        "dense_solve_ms": round(full["solveMs"], 2), "dense_verify_ms": round(full["verifyMs"], 2),
    }
    if args.scipy:
        from scipy import __version__
        report["scipy_version"] = __version__
    artifacts = ROOT / "artifacts"
    artifacts.mkdir(exist_ok=True)
    outfile = artifacts / ("reference-scipy.json" if args.scipy else "reference.json")
    outfile.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report))


if __name__ == "__main__":
    main()
