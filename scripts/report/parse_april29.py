#!/usr/bin/env python3
# parse_april29.py — stdlib-only parser for the 2021 merged workbook and the
# raw Arduino log:
#   1. merged workbook: anemometer wind, SRM power, cadence, controller rpm,
#      tip speed -> scripts/results/april29_anchor.csv + wind-binned stats.
#   2. Arduino log ("29April all data.csv"): the PTO tension channel on the
#      ground station (Ten-g, grams-force from the load cell at the power
#      take-off — Rod, 2026-12-05: NOT the lifter line; the lifter-side
#      tension was fixed by the weight in the bucket hung over the pulley at
#      the top of the mast — a rough field measurement, still useful) with
#      tip speed, TSR, TSR set, generator current, TTR and TTR set
#      -> scripts/results/april29_pto.csv.
import csv, re, sys, zipfile

XLSX = "/home/rod/Documents/kites/Test Data/2020 April 29 Mast Mount 6 rotor test/29 April 2020 all data and analysis.xlsx"
OUT = "/home/rod/Documents/GitHub/KiteTurbineDynamics.jl/scripts/results/april29_anchor.csv"
ARDUINO_CSV = "/home/rod/Documents/kites/Test Data/2020 April 29 Mast Mount 6 rotor test/29April all data.csv"
OUT_PTO = "/home/rod/Documents/GitHub/KiteTurbineDynamics.jl/scripts/results/april29_pto.csv"
G_TO_N = 9.80665 / 1000.0

z = zipfile.ZipFile(XLSX)
# shared strings — concatenate rich-text runs within each <si> entry
try:
    ss = z.read("xl/sharedStrings.xml").decode("utf-8", "replace")
    shared = []
    for si in re.findall(r"<si>(.*?)</si>", ss, re.S):
        runs = re.findall(r"<t[^>]*>([^<]*)</t>", si)
        shared.append("".join(runs))
except KeyError:
    shared = []
print("shared strings:", len(shared), "| anem present:", "anem" in " ".join(shared))
# use the largest data sheet
sheets = [n for n in z.namelist() if re.match(r"xl/worksheets/sheet\d+\.xml", n)]
sizes = {s: z.getinfo(s).file_size for s in sheets}
target = max(sizes, key=sizes.get)
print("data sheet:", target)
body = z.read(target).decode("utf-8", "replace")

# decode: cells are <c r="A1" t="s"><v>idx</v></c> or <c r="A1"><v>num</v></c>
# — attribute order varies, so parse attrs separately
rows = {}
for m in re.finditer(r"<c([^>]*)>(?:<v>([^<]*)</v>)?</c>", body):
    attrs, v = m.group(1), m.group(2)
    r = re.search(r'r="([A-Z]+)(\d+)"', attrs)
    t = re.search(r't="(\w+)"', attrs)
    if not r or v is None:
        continue
    col, rn = r.group(1), int(r.group(2))
    val = shared[int(v)] if (t and t.group(1) == "s" and v.isdigit() and int(v) < len(shared)) else v
    rows.setdefault(rn, {})[col] = val

def colnum(c):
    n = 0
    for ch in c:
        n = n * 26 + ord(ch) - 64
    return n

maxcol = max((colnum(c) for row in rows.values() for c in row), default=0)
def rowvals(r):
    return [rows[r].get(chr(64 + i), "") for i in range(1, maxcol + 1)]

hdr = rowvals(min(rows))
print("header:", hdr)
idx = {h.strip().lower(): i for i, h in enumerate(hdr)}
def find(*keys):
    for k in keys:
        for h, i in idx.items():
            if k in h:
                return i
    return None
i_wind = find("anem")
i_pow = find("power")
i_cad = find("cadence")
i_rpm = find("rpm")
i_tip = find("tip")
i_ct = find("con time")
print("col idx:", i_wind, i_pow, i_cad, i_rpm, i_tip, i_ct)

out = []
for r in sorted(rows):
    if r == min(rows):
        continue
    vals = rowvals(r)
    try:
        wind = float(vals[i_wind]) if i_wind is not None else float("nan")
        p = float(vals[i_pow]) if i_pow is not None else float("nan")
        cad = float(vals[i_cad]) if i_cad is not None else float("nan")
        rpm = float(vals[i_rpm]) if i_rpm is not None else float("nan")
        tip = float(vals[i_tip]) if i_tip is not None else float("nan")
        ct = float(vals[i_ct]) if i_ct is not None else float("nan")
    except (ValueError, IndexError):
        continue
    if wind > 0 and p > 0:
        out.append((wind, p, cad, rpm, tip, ct))

with open(OUT, "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["wind_ms", "power_w", "cadence", "con_rpm", "tip_ms", "con_time_days"])
    w.writerows(out)
print("rows written:", len(out))

# wind-binned stats
bins = {}
for wind, p, cad, rpm, tip, ct in out:
    b = int(wind // 0.5) * 0.5 + 0.25
    bins.setdefault(b, []).append(p)
print("wind_bin | n | P_mean | P_std")
for b in sorted(bins):
    ps = bins[b]
    print(f"{b:7.2f} | {len(ps):4d} | {sum(ps)/len(ps):7.1f} | "
          f"{(sum((x - sum(ps)/len(ps))**2 for x in ps)/len(ps))**0.5:6.1f}")

# ── 2. The Arduino log — PTO tension channel (ground station) ──────────────
# Fixed column positions (the serial print format is label, value, label,
# value… — 0-based): 4 wind, 5 tip speed, 6 TSR, 7 TSR set, 9 Ten-g, 10 genA,
# 11 TTR, 12 TTR set, 14 Amax.
with open(ARDUINO_CSV, newline="") as f:
    ard = list(csv.reader(f))[1:]   # drop the label header row

pto = []
for r in ard:
    if len(r) < 15:
        continue
    try:
        wind = float(r[4])
        tip = float(r[5])
        tsr = float(r[6])
        tsr_set = float(r[7])
        ten_g = float(r[9])
        gen_a = float(r[10])
        ttr = float(r[11])
        ttr_set = float(r[12])
        amax = float(r[14])
    except (ValueError, IndexError):
        continue
    pto.append((wind, tip, tsr, tsr_set, ten_g, G_TO_N * ten_g, gen_a, ttr, ttr_set, amax))

with open(OUT_PTO, "w", newline="") as f:
    w = csv.writer(f)
    w.writerow([
        "wind_ms", "tip_ms", "tsr", "tsr_set", "pto_tension_g", "pto_tension_N",
        "gen_a", "ttr", "ttr_set", "amax",
    ])
    w.writerows(pto)
print("pto rows written:", len(pto))

# PTO-tension wind-binned stats
tbins = {}
for wind, tip, tsr, tsr_set, tg, tn, ga, ttr, ttr_set, amax in pto:
    b = int(wind // 0.5) * 0.5 + 0.25
    tbins.setdefault(b, []).append(tn)
print("pto wind_bin | n | T_N_mean | T_N_min | T_N_max")
for b in sorted(tbins):
    ts = tbins[b]
    print(f"{b:11.2f} | {len(ts):4d} | {sum(ts)/len(ts):8.1f} | {min(ts):8.1f} | {max(ts):8.1f}")
all_t = [tn for _, _, _, _, _, tn, _, _, _, _ in pto]
all_t.sort()
print(f"PTO tension overall: n={len(all_t)} min={all_t[0]:.1f} N "
      f"median={all_t[len(all_t)//2]:.1f} N mean={sum(all_t)/len(all_t):.1f} N "
      f"max={all_t[-1]:.1f} N")
