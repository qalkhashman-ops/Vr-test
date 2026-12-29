"""Prints what is inside polyhaven.com models (CC0): parts, sizes in metres, number of points."""
import json, urllib.request, sys, os
def web(u): return urllib.request.urlopen(urllib.request.Request(u, headers={'User-Agent': 'D3X-rooms/1.0 (github.com/qalkhashman-ops/Vr-test)'}), timeout=60).read()
os.makedirs(sys.argv[1], exist_ok=True)
for i in 'anthurium_botany_01 calathea_orbifolia_01 fern_02 pachira_aquatica_01 nettle_plant periwinkle_plant celandine_01 grass_medium_01 grass_medium_02 moss_01 shrub_01 shrub_02 shrub_03 shrub_04 shrub_sorrel_01 weed_plant_02 didelta_spinosa searsia_burchellii searsia_lucida island_tree_01 island_tree_02 island_tree_03 jacaranda_tree tree_small_02 fir_tree_01 fir_sapling fir_sapling_medium pine_tree_01 pine_sapling_medium quiver_tree_02 rock_moss_set_01 rock_moss_set_02 dead_tree_trunk dead_tree_trunk_02 tree_stump_01 tree_stump_02 root_cluster_01 coast_rocks_01 coast_rocks_02 coast_rocks_03 coast_rocks_05 coast_land_rocks_02 sand_rocks_small_01 boulder_01 rock_07 rock_09 stone_fire_pit lambis_shell modular_wooden_pier wooden_barrels_01 wooden_crate_01 wicker_basket_02 folding_wooden_stool wooden_stool_01 brass_diya_lantern Lantern_01 wooden_lantern_01 mountainside namaqualand_boulder_02 namaqualand_boulder_05 dry_branches_medium_01'.split():
    try:
        g = json.loads(web(f'https://api.polyhaven.com/files/{i}'))['gltf']; q = g['1k']['gltf']; j = json.loads(web(q['url'])); acc = j['accessors']; out = []
        for n in j['nodes']:
            if 'mesh' not in n: continue
            lo = [9e9] * 3; hi = [-9e9] * 3; c = 0
            for p in j['meshes'][n['mesh']]['primitives']: a = acc[p['attributes']['POSITION']]; c += a['count']; lo = [min(x, y) for x, y in zip(lo, a['min'])]; hi = [max(x, y) for x, y in zip(hi, a['max'])]
            s = n.get('scale', [1, 1, 1]); out.append(f"{n.get('name')} {' x '.join('%.2f' % ((h - l) * k) for l, h, k in zip(lo, hi, s))} {c // 1000}k")
        print('R:', i, len(out), '|', '; '.join(out), flush=True)
    except Exception as e: print('R:', i, 'miss', e, flush=True)
