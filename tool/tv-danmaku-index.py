"""Build the offline TV lookup table from bangumi-data's dist/data.json.

Source https://github.com/bangumi-data/bangumi-data (CC BY 4.0).
Use python tool/tv-danmaku-index.py path/to/dist/data.json
Only series links, year and title aliases are carried into the app.
"""

import json
from pathlib import Path
import sys

items = json.loads(Path(sys.argv[1]).read_text(encoding='utf8'))['items']
rows = []
for item in items:
    ids = {s['site']: str(s['id']) for s in item['sites'] if s.get('id')}
    media = ids.get('bilibili', '')
    gamer = ids.get('gamer', '')
    if not media.isdigit() and not gamer.isdigit():
        continue
    titles = item.get('titleTranslate') or {}
    aliases = [*titles.get('zh-Hans', []), item['title'],
               *titles.get('zh-Hant', []), *titles.get('en', [])]
    rows.append([int(ids.get('bangumi') or 0), int(media or 0), int(gamer or 0),
                 (item.get('begin') or '')[:4], *dict.fromkeys(aliases)])
if not rows:
    raise ValueError("No series found")
dest = Path(__file__).resolve().parents[1] / "assets/danmaku/catalog.json"
dest.parent.mkdir(exist_ok=True)
dest.write_text('[\n' + ',\n'.join(json.dumps(r, ensure_ascii=False, separators=(',', ':'))
                                 for r in rows) + '\n]\n', encoding='utf8', newline='\n')
print(len(rows), "series")
