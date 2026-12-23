"""The browser test page, in one file:
  dart run tool/web_test/bake.dart > film.json
  python3 tool/web_test/build.py film.json out.html
Puts in the app's own shaders, the film's data and engine.js."""
import json, pathlib, sys

here = pathlib.Path(__file__).parent
root = here.parent.parent
shaders = {p.stem: p.read_text() for p in sorted((root / "shaders/fe2").glob("*.frag")) if p.stem != "peek"}
film = json.loads(pathlib.Path(sys.argv[1]).read_text())
js = lambda v: json.dumps(v, separators=(",", ":")).replace("<", "\\u003c")
page = (here / "page.html").read_text()
for key, value in {
    "/*ENGINE*/": (here / "engine.js").read_text(),
    "/*FE2*/": js(shaders),
    "/*VIEW*/": js((root / "shaders/film.frag").read_text()),
    "/*FILM*/": js(film),
}.items():
    assert page.count(key) == 1, key
    page = page.replace(key, value)
pathlib.Path(sys.argv[2]).write_text(page)
print(f"{len(page) // 1024} KB")
