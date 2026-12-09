#!/usr/bin/env python3
"""Evaluate the Windswept ontology axioms against KTD telemetry.

Loads the vendored ontology-core.jsonld, the binding.yaml symbol map, and
telemetry.json (from scripts/export_ontology_telemetry.jl). Verifies the
vendored ontology's version and ws:sources_sha256 provenance digest against
binding.yaml metadata (fails closed on drift), then substitutes the bound
telemetry into each axiom expression and evaluates it.

Violations of a FATAL axiom exit 1 (CI goes red); warnings print and exit 0.
An axiom whose symbols are not supplied is SKIPPED visibly, never passed.

Expression grammar (dependency-free apart from numpy):
  scalar/array literals, symbols, + - * / ^, parentheses,
  cos/sin/sqrt, pi, decorative function calls like Cp_glauert_max(gamma),
  min(x), max(x) — reduced over axis 1 when x is 2-D (per-section check on
  an (n_sections, n_lines) matrix), comparisons <=, <, >, >=, ==, !=.
"""
import json
import re
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
TESTS = HERE.parent / "tests" / "ontology"


def tokenize(expr):
    return re.findall(r"[A-Za-z_][A-Za-z_0-9]*|\d+\.\d+|\d+|<=|>=|==|!=|<|>|[-+*/^()\[\]]", expr)


def _max_angular_gap(mask):
    """Return max circular angular gap (rad) among True entries on a regular n-gon.

    Implements R61 positive_tension_constraint: max_gap(phi[T_section > 0]).
    For a 2-D boolean mask of shape (n_sections, n_lines), returns a 1-D array
    of per-section maximum angular gaps in radians. Fewer than 2 taut lines
    returns 2*pi (cannot balance axial force and torque).
    """
    arr = np.asarray(mask, dtype=bool)
    if arr.ndim == 1:
        rows = [arr]
        squeeze = True
    elif arr.ndim == 2:
        rows = [arr[i] for i in range(arr.shape[0])]
        squeeze = False
    else:
        raise ValueError(f"max_gap expects 1-D or 2-D boolean mask, got shape {arr.shape}")

    out = []
    for row in rows:
        n = row.size
        idx = np.flatnonzero(row)
        if idx.size < 2:
            out.append(2.0 * np.pi)
            continue
        angles = (2.0 * np.pi / n) * idx
        diffs = np.diff(angles)
        wrap = 2.0 * np.pi - angles[-1] + angles[0]
        out.append(float(max(float(np.max(diffs)) if diffs.size else 0.0, float(wrap))))
    return out[0] if squeeze else np.asarray(out, dtype=float)


def resolve(sym, bindings, telemetry, parameters):
    if sym in parameters:
        return float(parameters[sym])
    path = bindings.get(sym)
    if path is None or path == "null":
        raise KeyError(sym)
    if re.fullmatch(r"-?\d+(\.\d+)?", str(path)):
        return float(path)
    assert str(path).startswith("telemetry."), f"unsupported binding path: {path}"
    obj = telemetry
    for part in str(path).split(".")[1:]:
        obj = obj[part]
    if isinstance(obj, list):
        arr = np.asarray(obj, dtype=float)
        # Safety net: if a tension matrix ever arrives flattened 1-D (e.g. flat
        # Julia Matrix serialisation), reshape to (n_sections, n_lines) so the
        # per-section axis=1 reduction never silently degrades to a global check.
        if (
            sym in ("T_section", "T_peak")
            and arr.ndim == 1
            and "n_sections" in telemetry
            and "n_lines" in telemetry
            and arr.size == int(telemetry["n_sections"]) * int(telemetry["n_lines"])
        ):
            arr = arr.reshape((int(telemetry["n_sections"]), int(telemetry["n_lines"])), order="F")
        return arr
    return obj


class _PEnd(Exception):
    pass


def _parse(tokens, bindings, telemetry, parameters):
    pos = [0]

    def peek():
        return tokens[pos[0]] if pos[0] < len(tokens) else None

    def next_tok():
        t = tokens[pos[0]]
        pos[0] += 1
        return t

    def primary():
        t = next_tok()
        if t == "(":
            v = expr()
            if next_tok() != ")":
                raise _PEnd("expected )")
            return v
        if t in ("min", "max"):
            if next_tok() != "(":
                raise _PEnd("expected ( after func")
            v = expr()
            if next_tok() != ")":
                raise _PEnd("expected ) after func args")
            arr = np.asarray(v, dtype=float)
            if arr.ndim == 2:
                return getattr(np, t)(arr, axis=1)
            return getattr(np, t)(arr)
        if t == "max_gap":
            if next_tok() != "(":
                raise _PEnd("expected ( after max_gap")
            if next_tok() != "phi" or next_tok() != "[":
                raise _PEnd("expected phi[cond] inside max_gap")
            mask = compare()
            if next_tok() != "]" or next_tok() != ")":
                raise _PEnd("expected ]) closing max_gap(phi[...])")
            return _max_angular_gap(mask)
        if t in ("cos", "sin", "sqrt"):
            if next_tok() != "(":
                raise _PEnd("expected ( after func")
            v = expr()
            if next_tok() != ")":
                raise _PEnd("expected ) after func args")
            return {"cos": np.cos, "sin": np.sin, "sqrt": np.sqrt}[t](np.asarray(v, dtype=float))
        if t == "pi":
            return np.pi
        if re.fullmatch(r"\d+(\.\d+)?", t):
            return float(t)
        v = resolve(t, bindings, telemetry, parameters)
        if peek() == "(":
            # Decorative function-call form, e.g. Cp_glauert_max(gamma): the
            # bound scalar carries the pre-evaluated value and the argument
            # names its basis in the ontology expression.
            depth = 0
            while True:
                tok = next_tok()
                if tok == "(":
                    depth += 1
                elif tok == ")":
                    depth -= 1
                    if depth == 0:
                        break
        return v

    def power():
        v = primary()
        if peek() == "^":
            next_tok()
            return v ** power()
        return v

    def term():
        v = power()
        while peek() in ("*", "/"):
            op = next_tok()
            rhs = power()
            v = v * rhs if op == "*" else v / rhs
        return v

    def expr():
        v = term()
        while peek() in ("+", "-"):
            op = next_tok()
            rhs = term()
            v = v + rhs if op == "+" else v - rhs
        return v

    def compare():
        v = expr()
        op = peek()
        if op in ("<=", "<", ">", ">=", "==", "!="):
            next_tok()
            rhs = expr()
            ops = {
                "<=": np.less_equal, "<": np.less, ">": np.greater,
                ">=": np.greater_equal, "==": np.equal, "!=": np.not_equal,
            }
            return ops[op](v, rhs)
        return v

    v = compare()
    if pos[0] != len(tokens):
        raise _PEnd("trailing tokens")
    return v


def evaluate(expression, bindings, telemetry, parameters):
    tokens = tokenize(expression)
    out = _parse(tokens, bindings, telemetry, parameters)
    result = np.asarray(out, dtype=bool)
    return bool(result) if result.ndim == 0 else result


def check_provenance(ontology, metadata):
    errors = []
    ver = str(ontology.get("schema:version", ""))
    sha = str(ontology.get("ws:sources_sha256", ""))
    exp_ver = metadata.get("expected_ontology_version")
    exp_sha = metadata.get("expected_sources_sha256")
    if exp_ver and ver != str(exp_ver):
        errors.append(
            f"vendored ontology version {ver!r} != binding expected_ontology_version {exp_ver!r}"
        )
    if exp_sha and sha != str(exp_sha):
        errors.append(
            f"vendored ws:sources_sha256 {sha!r} != binding expected_sources_sha256 {exp_sha!r}"
        )
    return ver, sha, errors


def main():
    ontology_path = Path(sys.argv[3]) if len(sys.argv) > 3 else TESTS / "ontology-core.jsonld"
    telemetry_path = Path(sys.argv[1]) if len(sys.argv) > 1 else TESTS / "telemetry.json"
    binding_path = Path(sys.argv[2]) if len(sys.argv) > 2 else TESTS / "binding.yaml"

    with open(ontology_path) as fh:
        ontology = json.load(fh)
    with open(telemetry_path) as fh:
        telemetry = json.load(fh)

    bindings, parameters, metadata = load_binding(binding_path)
    ver, sha, prov_errors = check_provenance(ontology, metadata)
    raw_scope = str(metadata.get("scope", "all")).strip()
    allowed_scopes = {s.strip() for s in raw_scope.split(",") if s.strip()}
    print(f"ontology=v{ver}  sources_sha256={sha[:12]}  scope={raw_scope}")
    if prov_errors:
        for e in prov_errors:
            print(f"[FAIL-PROVENANCE] {e}")
        return 1

    all_axioms = [n for n in ontology["@graph"] if "rule_type" in n]
    if not all_axioms:
        print("NO AXIOMS FOUND in the vendored JSON-LD")
        return 1

    if "all" in allowed_scopes:
        axioms = all_axioms
    else:
        axioms = [
            ax for ax in all_axioms
            if ax.get("applies_to", "all") in ("all", "") or ax.get("applies_to") in allowed_scopes
        ]
    if not axioms:
        print(f"NO AXIOMS MATCHED scope={raw_scope!r}")
        return 1

    n_lines = int(telemetry.get("n_lines", 3))
    failed_fatal = []
    skipped = []
    for ax in axioms:
        ax_id = ax.get("id") or ax.get("@id", "").rsplit("/", 1)[-1]
        # Prefer expression_n3 for n = 3 machines (R61 exact form min(T_section) > 0).
        expr_text = ax["expression_n3"] if (n_lines == 3 and ax.get("expression_n3")) else ax["expression"]
        try:
            result = evaluate(expr_text, bindings, telemetry, parameters)
        except KeyError as e:
            skipped.append((ax_id, str(e)))
            continue
        ok = bool(result) if np.ndim(result) == 0 else bool(np.all(result))
        tag = "PASS" if ok else ("FAIL-WARN" if ax["severity"] == "warning" else "FAIL-FATAL")
        print(f"[{tag}] {ax_id}: {expr_text} -> {ok}")
        if not ok and ax["severity"] == "fatal":
            failed_fatal.append(ax_id)
        if not ok and ax["severity"] == "warning":
            print(f"        warning: {ax.get('message', '')}")
    for ax_id, why in skipped:
        print(f"[SKIP] {ax_id} — unbound symbol: {why} (supply it in binding.yaml to enable this check)")

    print(f"\nmachine={telemetry.get('machine')}  gate_ok={telemetry.get('gate_ok')}")
    cp_disc = telemetry.get("cp_disc")
    cp_gmax = telemetry.get("cp_glauert_max")
    gamma_rad = telemetry.get("gamma_rad")
    margin = telemetry.get("torque_margin_min")
    tw_op = telemetry.get("twist_op_rad")
    dpk = telemetry.get("delta_peak_rad")
    if cp_disc is not None and cp_gmax is not None and gamma_rad is not None:
        print(
            f"Cp_disc={cp_disc:.4f} (Glauert max={cp_gmax:.4f} at gamma={np.degrees(gamma_rad):.2f} deg)  "
            f"torque_margin_min={margin:.3f}  "
            f"twist_op={np.degrees(tw_op):.2f} deg vs delta_peak={np.degrees(dpk):.2f} deg  "
            f"slack_per_section={telemetry.get('slack_per_section')}"
        )
        if telemetry.get("ring_fos_min") is not None:
            t_max_arr = np.asarray(telemetry.get("tension_matrix_max", [[0.0]]), dtype=float)
            print(
                f"FoS_ring_min={telemetry.get('ring_fos_min'):.2f}  "
                f"T_peak_max={float(np.max(t_max_arr)):.1f} N "
                f"(SWL={telemetry.get('tether_swl_N'):.0f} N, break={telemetry.get('tether_breaking_load_N'):.0f} N)  "
                f"V_tip_max={telemetry.get('tip_speed_max_mps'):.2f} m/s"
            )
    else:
        print(
            f"Cp={telemetry.get('power_coefficient'):.4f}  max_twist_ratio="
            f"{telemetry.get('max_twist_ratio'):.4f}  slack_per_section="
            f"{telemetry.get('slack_per_section')}"
        )

    if failed_fatal:
        print(f"\nFATAL VIOLATIONS: {failed_fatal}")
        return 1
    print("\nontology invariants: no fatal violations")
    return 0


def load_binding(path):
    # Minimal YAML subset: flat key: value lines under metadata / bindings / parameters.
    bindings, parameters, metadata = {}, {}, {}
    sections = {"bindings": bindings, "parameters": parameters, "metadata": metadata}
    section = None
    for line in path.read_text().splitlines():
        line = line.split("#", 1)[0].rstrip()
        if not line.strip():
            continue
        m = re.match(r"^(bindings|parameters|metadata):\s*$", line)
        if m:
            section = m.group(1)
            continue
        m = re.match(r"^  ([A-Za-z_][A-Za-z_0-9]*):\s*(.*)$", line)
        if m and section:
            key, raw = m.group(1), m.group(2).strip()
            if raw in ("null", "~"):
                val = "null"
            elif re.fullmatch(r"-?\d+(\.\d+)?", raw):
                val = raw
            else:
                val = raw.strip("\"'")
            sections[section][key] = val
    return bindings, parameters, metadata


if __name__ == "__main__":
    sys.exit(main())
