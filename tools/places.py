"""Packs GeoNames' towns and cities (over 1,000 people) into a small file the app can search offline.
Source: the geonamescache package, which carries GeoNames data (CC BY 4.0, geonames.org)."""
import json, math, os, struct, sys, geonamescache
d = os.path.join(os.path.dirname(geonamescache.__file__), "data", "cities1000.json")
c = json.load(open(d)); c = list(c.values()) if isinstance(c, dict) else c
rows = sorted(((round(float(x["latitude"]) * 1e4), round(float(x["longitude"]) * 1e4), x["name"].strip(), x["countrycode"], int(x.get("population") or 0)) for x in c if x["name"].strip()), key=lambda r: r[0])
codes = sorted({r[3] for r in rows}); at = {k: i for i, k in enumerate(codes)}; n = len(rows)
names = [r[2].encode() for r in rows]; off = [0]
for b in names: off.append(off[-1] + len(b))
with open(sys.argv[1], "wb") as f:
    f.write(b"PLC1" + struct.pack("<II", n, len(codes)) + "".join(codes).encode())
    f.write(struct.pack(f"<{n}i", *[r[0] for r in rows]) + struct.pack(f"<{n}i", *[r[1] for r in rows]) + struct.pack(f"<{n+1}I", *off))
    f.write(bytes(at[r[3]] for r in rows) + bytes(min(255, round(math.log10(max(r[4], 100)) * 30)) for r in rows) + b"".join(names))
print(n, "places", len(codes), "countries", os.path.getsize(sys.argv[1]), "bytes")
