"""Changes some December days the way a person would, so the checks can see it all come out in a film. edits.py <diary.json>"""
import json, sys
f = sys.argv[1]; d = json.load(open(f)); found, c = d["found"], d["choices"]
first = lambda day: found["2026-12-" + day]["picks"][0]
def put(day, *cuts, **more): c["2026-12-" + day] = {"cuts": list(cuts), "hidden": False, "checked": False, **more}
put("01", {"pick": first("01"), "turn": 1})
put("02", {"pick": first("02"), "caption": "Up into space, a very long way from home", "star": True, "light": 0.5})
put("04", {"pick": first("04"), "length": 2}, {"pick": {**first("08"), "start": 25}, "flip": True, "star": True})
put("05", {"pick": first("05"), "apart": True})
put("06", {"pick": {**first("06"), "focus": [0.2, 0.2]}, "zoom": 2.5})
put("07", {"pick": {**first("07"), "start": 0}, "length": 3, "volume": 0})
# Exactly what version 1.0 wrote: one pick, and nothing else.
c["2026-12-10"] = {"pick": first("10"), "hidden": False, "checked": True}
json.dump(d, open(f, "w"))
