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
# A project in its own order, a note, and a backup from another iPhone to add.
import datetime
when = lambda day: (datetime.datetime(2026, 12, int(day), 12) - datetime.datetime(2001, 1, 1)).total_seconds()
d["projects"] = [{"id": "garden", "name": "Garden", "dated": False, "entries": [{"cut": {"pick": first(x), **more}, "date": when(x)} for x, more in [("07", {}), ("02", {"star": True}), ("13", {"length": 2}), ("10", {}), ("01", {}), ("15", {}), ("16", {}), ("17", {})]]}]
c["2026-12-31"] = {"hidden": False, "checked": False, "note": "Last day of the year. Everyone round for biryani, and nobody made it to midnight."}
json.dump(d, open(f, "w"))
if len(sys.argv) > 2:
    b = {"blink": 2, "prints": {}, "projects": [{"id": "theirs", "name": "From the backup", "dated": True, "entries": []}], "choices": {"2026-12-31": {"hidden": True, "checked": True, "note": "Not this one"}, "2026-12-18": {"hidden": False, "checked": True, "note": "From the backup"}}}
    json.dump(b, open(sys.argv[2], "w"))
