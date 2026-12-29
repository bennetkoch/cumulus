"""Exercise only the aggregate counts mode with fabricated amounts."""
from pathlib import Path
import json
import subprocess
import sys

binary = Path(sys.argv[1]).resolve(strict=True)
demo = {
    "expectedAccounts": 1, "expectedLinked": 1, "expectedRows": 1,
    "consents": 1, "version": 1, "warnings": 0,
    "observed": "2025-03-31", "stamp": "2025-04-01T05:06:07Z",
    "accounts": [{"alias": "Fiction", "unit": "EUR", "linked": True}],
    "rows": [{"account": "Fiction", "unit": "EUR", "date": "2025-03-07",
              "amount": -783, "kind": "purchase", "status": "booked",
              "key": "f" * 64, "category": "Coffee"}],
    "periods": [{"month": "2025-03", "unit": "EUR", "booked": 1,
                 "income": 0, "spending": 783, "categories": {"Coffee": 783}}],
}

def run(accepted):
    r = subprocess.run([str(binary), "--check-handoff"], capture_output=True,
                       input=json.dumps(demo).encode(), timeout=15)
    if r.returncode != (0 if accepted else 65) or r.stderr:
        raise ValueError("Unexpected result for the synthetic handoff")
    if accepted:
        expected = dict(accounts=1, linked=1, consents=1, withActivity=1, rows=1,
                        booked=1, pending=0, review=0, periods=1, currencies=1, warnings=0)
        if json.loads(r.stdout) != expected:
            raise ValueError("Unexpected summary schema")
    elif r.stdout:
        raise ValueError("Partial result escaped")

run(True)
demo["periods"][0]["spending"] += 1
run(False)
demo["periods"][0]["spending"] -= 1
demo["expectedRows"] += 1
demo["rows"].append(demo["rows"][0].copy())
run(False)
print("Packaged handoff passed. Rejects a one-cent change and repeated identifier.")
