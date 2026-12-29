# Lists the free (CC0) models, materials and skies on polyhaven.com, with small pictures, to choose furniture for the rooms.
import json,urllib.request,io,concurrent.futures as cf,sys
from PIL import Image,ImageDraw
H={'User-Agent':'D3X-rooms/1.0 (github.com/qalkhashman-ops/Vr-test)'}
def get(u):
    for _ in range(3):
        try: return urllib.request.urlopen(urllib.request.Request(u,headers=H),timeout=40).read()
        except Exception as e: err=e
    print('miss',u,err); return None
for t in ('models','textures','hdris'):
    a=json.loads(get(f'https://api.polyhaven.com/assets?type={t}')); open(f'/tmp/out/{t}.txt','w').write('\n'.join(f"{k} | {','.join(v.get('categories',[]))}" for k,v in sorted(a.items())))
    if t=='models': ks=sorted(a)
    elif t=='textures': ks=sorted(k for k,v in a.items() if set(v['categories'])&{'fabric','wood','floor','plaster-concrete','rock','brick','roofing','bark','carpet'})
    else: ks=sorted(k for k,v in a.items() if set(v['categories'])&{'night','forest','nature'} or 'overcast' in v['categories'])
    with cf.ThreadPoolExecutor(12) as ex: im=list(ex.map(lambda k:get(f'https://cdn.polyhaven.com/asset_img/thumbs/{k}.png?height=130'),ks))
    n=12; page=108
    for p in range(0,len(ks),page):
        s=Image.new('RGB',(n*134,((min(page,len(ks)-p)+n-1)//n)*150),(40,40,40)); d=ImageDraw.Draw(s)
        for i,k in enumerate(ks[p:p+page]):
            x,y=i%n*134,i//n*150
            if im[p+i]:
                try:
                    q=Image.open(io.BytesIO(im[p+i])).convert('RGBA'); q.thumbnail((130,130)); s.paste(q,(x+2,y+2),q)
                except Exception: pass
            d.text((x+2,y+134),k[:22],fill=(255,255,255))
        s.save(f'/tmp/out/{t}_{p//page}.jpg',quality=80)
