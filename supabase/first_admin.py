"""Creates the first admin on the ONLINE database and prints their join code.
Usage: python3 supabase/first_admin.py you@example.com "Your Name"
Needs `supabase login` and `supabase link` done once."""
import json, pathlib, re, subprocess, sys

if len(sys.argv) != 3 or not re.fullmatch(r"[^@\s']+@[^@\s']+\.[^@\s']+", sys.argv[1]):
    sys.exit(__doc__)
here = pathlib.Path(__file__).parent
quote = lambda s: s.replace("'", "''")
sql = (here / "first_admin.sql").read_text().replace("CHANGE_ME@example.com", quote(sys.argv[1])).replace("CHANGE ME", quote(sys.argv[2]))
sql = "\n".join(l for l in sql.splitlines() if not l.startswith("--"))  # the CLI reads a leading -- as a flag
p = subprocess.run(["supabase", "db", "query", "--linked", "--output-format", "json", sql], capture_output=True, text=True, cwd=here.parent)
code = re.search(r'"code"\s*:\s*"([A-Z2-9]{8})"', p.stdout)
if not code:
    sys.exit("That did not work:\n" + (p.stdout + p.stderr)[:600])
print(f"Join code: {code[1][:4]}-{code[1][4:]}\nIn the app, tap \"I have a join code\" and use {sys.argv[1]}. It works once and lasts 14 days.")
