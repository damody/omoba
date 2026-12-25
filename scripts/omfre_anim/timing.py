"""只改某位英雄出手時刻的覆寫：動作沿用原本的，impact 換成刀揮到前方的那一格，contact 不填（刀光飛出去才命中，不必趕播）。

  python -I scripts/omfre_anim/timing.py <沒有覆寫的 presentation.json> <覆寫檔> <英雄> attack=13 attack_2=11 …   （數字是 30 fps 的格號）
"""
import datetime
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def main():
    sys.stdout.reconfigure(encoding='utf-8')
    load = lambda p: json.load(open(p, encoding='utf-8'))
    tables, target, hero = sys.argv[1:4]
    unit = next(u for u in load(tables)['units'] if u['id'] == hero and u['kind'] == 'Hero')
    shipped = {a: e for e in load(os.path.join(ROOT, 'omfre/target/export/manifest.json'))['entries'] for a in e.get('aliases', [])}
    book = load(target)
    for slot, frame in (a.split('=') for a in sys.argv[4:]):
        old = unit['body']['animations'][slot]
        entry = shipped[old['asset']]
        seconds = load(os.path.join(ROOT, entry['sidecar']['file']))['seconds']
        book['clips'][old['asset']] = {'file': entry['file'], 'sha256': entry['sha256'], 'seconds': seconds}
        book['overrides'] = [r for r in book['overrides'] if (r['hero'], r['slot']) != (hero, slot)]
        book['overrides'].append({'hero': hero, 'slot': slot, 'by': 'W15', 'date': str(datetime.date.today()), 'replaces': {'asset': old['asset'], 'mixamo': '_Mx_' in old['asset']},
                                  'animation': {**old, 'impact_seconds': round(int(frame) / 30, 3), 'contact_seconds': None}})
        print(hero, slot, old['impact_seconds'], '→', round(int(frame) / 30, 3))
    book['clips'] = dict(sorted(book['clips'].items()))
    open(target, 'w', encoding='utf-8', newline='\n').write(json.dumps(book, ensure_ascii=False, indent=1) + '\n')


if __name__ == '__main__':
    main()
