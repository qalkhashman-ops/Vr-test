"""Contact sheets of polyhaven.com assets (CC0), to choose places and plants for the rooms by eye."""
import json, urllib.request, io, os, sys, re
from concurrent.futures import ThreadPoolExecutor
from PIL import Image, ImageDraw
OUT = sys.argv[1]; os.makedirs(OUT, exist_ok=True)
def web(u): return urllib.request.urlopen(urllib.request.Request(u, headers={'User-Agent': 'D3X-rooms/1.0 (github.com/qalkhashman-ops/Vr-test)'}), timeout=60).read()
WANT = {
 'forest': ('hdris', r'forest|jungle|rainforest|fern|moss|bamboo|woods'), 'snow': ('hdris', r'snow|ice|glacier|winter|frozen|aurora'), 'beach': ('hdris', r'beach|coast|ocean|sea\b|shore|tropical|palm'),
 'lake': ('hdris', r'lake|fjord|pier|mist|fog|waterfall|river'), 'sky': ('hdris', r'puresky|night'),
 'plants': ('models', r'plant|tree|fern|palm|shrub|grass|flower|bush|leaf|moss|ivy'), 'things': ('models', r'rock|boulder|log|stump|driftwood|lantern|torch|boat|canoe|surf|blanket|fur|tent|firewood|campfire|shell|coconut|stone|stool|basket|parasol|umbrella|sled|barrel|crate|bench|hammock|pebble|branch|root'),
 'ground': ('textures', r'snow|ice|sand|beach|coast|mud|forest|leaves|moss|rock|cliff|thatch|bamboo|fur|bark|straw|gravel')}
data = {t: json.loads(web(f'https://api.polyhaven.com/assets?t={t}')) for t in ('hdris', 'models', 'textures')}
for name, (t, rx) in WANT.items():
    ids = [i for i, a in data[t].items() if re.search(rx, ' '.join([i.replace('_', ' ')] + a.get('tags', []) + a.get('categories', [])).lower())]; ids.sort(); print(name, len(ids), ' '.join(ids), flush=True)
    wide = t == 'hdris'; tw, th = (300, 150) if wide else (170, 170); per = 40 if wide else 80; cols = 5 if wide else 10
    def thumb(i):
        try: im = Image.open(io.BytesIO(web(f'https://cdn.polyhaven.com/asset_img/thumbs/{i}.png?width={tw}&height={th}'))).convert('RGBA'); bg = Image.new('RGBA', im.size, (90, 90, 90, 255)); bg.alpha_composite(im); return bg.convert('RGB')
        except Exception as e: return Image.new('RGB', (tw, th), (120, 0, 0))
    with ThreadPoolExecutor(12) as ex: pics = list(ex.map(thumb, ids))
    for p in range(0, len(ids), per):
        part = ids[p:p + per]; rows = -(-len(part) // cols); s = Image.new('RGB', (cols * (tw + 6), rows * (th + 18)), 'white'); d = ImageDraw.Draw(s)
        for k, i in enumerate(part): x, y = k % cols * (tw + 6), k // cols * (th + 18); s.paste(pics[p + k].resize((tw, th)) if pics[p + k].size[0] > tw else pics[p + k], (x, y)); d.text((x + 2, y + th + 2), i, fill='black')
        s.save(f'{OUT}/scout_{name}_{p // per}.jpg', quality=82)
