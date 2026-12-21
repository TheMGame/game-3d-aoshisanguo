"""Build the playable, shared city/field records from the local map browser export."""
import base64
import json
import shutil
import struct
import zlib
from pathlib import Path

CLIENT = Path(__file__).resolve().parents[2] / 'client'
SOURCE = CLIENT / 'data/original'
TARGET = CLIENT / 'data/skirmish'
NAMES = '谁与争锋 千秋一战 争雄岁月 四海争霸 背水一战 谁之天下 长江争霸 重整河山 乾坤变色 成王败寇 群雄问鼎 碧血青天 江山一统 逐鹿中原 风云再起'.split()
CITIES = {0: '长沙', 3: '樊城', 5: '涪城', 7: '桂阳', 8: '合肥', 9: '葭萌', 13: '江陵',
          15: '居巢', 17: '阆中', 18: '零陵', 19: '雒城', 20: '麦城', 21: '绵竹', 22: '南郑',
          25: '濡须', 26: '潼关', 27: '宛城', 28: '皖城', 29: '武陵', 30: '襄阳', 31: '偃城',
          32: '夷道', 33: '夷陵'}


def read(path):
    return json.loads((SOURCE / path).read_text(encoding='utf-8'))


def save(name, data):
    (TARGET / (name + '.json')).write_text(
        json.dumps(data, ensure_ascii=False, separators=(',', ':')) + '\n', encoding='utf-8')


def mission(index, title):
    code = f'Multi{index:02}(4)' if index <= 12 else f'multisuper{index-12:02}_256(8)'
    source = read('missions/' + code + '.json')
    slots = [s['scene'] for s in source['slots'] if s['scene']]
    field = slots.pop()
    # MODEL-048 carries the city slot and shipyard permission in the field
    # record. The same interior scene can have different rights per mission.
    markers = read('scenes/' + field + '.json')['objects']
    shipyards = {}
    for obj in markers:
        if obj['model'] == 'MODEL-048':
            slot, enabled = struct.unpack('<II', bytes.fromhex(obj['tail']))
            assert slot == obj['words'][5] and slot not in shipyards and enabled in (0, 1)
            shipyards[slot] = bool(enabled)
    assert set(shipyards) == set(range(len(slots)))
    cities = []
    for slot, scene in enumerate(slots):
        start = {obj['model']: obj['origin'] for obj in source['objects'] if obj['slot'] == slot}
        cities.append(dict(scene=scene, label=CITIES[int(scene[5:7])],
                           office=start['MODEL-007'], arch=start['MODEL-037'], allows_shipyard=shipyards[slot]))
    return dict(title=title, field=field, cities=cities)


def pack(raw):
    return base64.b64encode(zlib.compress(raw, 9)).decode('ascii')


def region(scene, means, models):
    source = read('scenes/' + scene + '.json')
    size = source['width']
    assert size == source['height'] and size in (128, 256)
    flags, tiles, survey = [], bytearray(), bytearray()
    for base, cover, tag, _ in struct.iter_unpack('<4H', base64.b64decode(source['cells_b64'])):
        tiles.extend(struct.pack('<HH', base, cover))
        color = means[cover] if cover < len(means) else None
        color = color or (means[base] if base < len(means) else None)
        survey.extend(bytes.fromhex(color or '14171a'))
        flags.append('.' if not tag & 0x8000 and tag & 15 else '~' if tag == 48 else '#')
    assert len(flags) == size * size
    rows = [''.join(flags[i:i+size]) for i in range(0, len(flags), size)]
    objects, gates = [], []
    for item in source['objects']:
        code = item['model']
        models.add(code)
        # Keep sub-cell positions as well as the source anchor for wall joints.
        record = [item['i'], int(code[-3:]), *item['at'], *item['origin'], item.get('capacity') or 0]
        if code == 'MODEL-048':
            record.append(item['words'][5])
        if code == 'MODEL-051':
            gates.append(item['origin'])
        objects.append(record)
    assert len(gates) == int(scene.startswith('small'))
    save(scene, dict(ground=rows, tiles=pack(tiles), survey=pack(survey), gates=gates, objects=objects))


def main():
    TARGET.mkdir(exist_ok=True)
    catalog = read('catalog.json')
    missions = [mission(i, title) for i, title in enumerate(NAMES, start=1)]
    scenes = {m['field'] for m in missions} | {c['scene'] for m in missions for c in m['cities']}
    used = set()
    for name in sorted(scenes):
        region(name, catalog['ground_atlas']['means'], used)
    models = {m['id']: dict(label=m['name'], class_index=m['class_index'],
                            **{k: m['geometry'][k] for k in ('anchor', 'mask_origin', 'mask_rows')
                               if m['geometry']})
              for m in catalog['models'] if m['id'] in used}
    assert models.keys() == used
    save('missions', missions)
    save('models', models)
    shutil.copyfile(SOURCE / 'ground_atlas.png', CLIENT / 'assets/skirmish_ground.png')
    print(f'Built {len(missions)} scenarios, {len(scenes)} regions, {len(models)} object types.')


if __name__ == '__main__':
    main()
