#!/usr/bin/env python3
"""Liest tools/songs/*.txt, prüft jeden Takt und schreibt songs.json für die App.

Aufruf:  python3 tools/build_songs.py
Format:  Tonname (englisch, B = deutsches H) + Oktave + Länge (w h q e s), '.' = punktiert,
         't' = Triole, '~' = Haltebogen, (n) = Finger, [..] = Akkord, r = Pause, '-' = ganze Pause.
         Die Länge gilt weiter, bis eine neue kommt. {NAME} setzt einen oben definierten Baustein ein.
Pedal:   'pedal: akkord' wechselt mit jedem Akkord, 'pedal: takt' mit jedem Takt, 'pedal: bass' mit jedem Ton links,
         'pedal: links' hält je Takt, solange links etwas klingt. 'P: x . . - | ...' schreibt es aus: x treten, . halten, - oben.
"""
import json, re, sys, glob, os
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', 'Klavierzeit', 'Resources', 'songs.json')
Q = 480
LEN = dict(w=(1, 4 * Q), h=(2, 2 * Q), q=(4, Q), e=(8, Q // 2), s=(16, Q // 4))
STEP = dict(C=0, D=2, E=4, F=5, G=7, A=9, B=11)
MAJ = dict(Cb=-7, Gb=-6, Db=-5, Ab=-4, Eb=-3, Bb=-2, F=-1, C=0, G=1, D=2, A=3, E=4, B=5)
MAJ['F#'] = 6
MIN = {'Am': 0, 'Em': 1, 'Bm': 2, 'F#m': 3, 'C#m': 4, 'Dm': -1, 'Gm': -2, 'Cm': -3, 'Fm': -4}
CHORD = {'': (0, 4, 7), 'm': (0, 3, 7), '7': (0, 4, 7, 10), 'm7': (0, 3, 7, 10), 'maj7': (0, 4, 7, 11), 'dim7': (0, 3, 6, 9)}
NOTE = re.compile(r'^([A-G])([#b]?)(\d)$')
TOK = re.compile(r'^(\[[^\]]*\]|[A-G][#b]?\d|r)([whqes]?)(\.?)(t?)(~?)((?:\(\d\))?)$')
errors = []


def pitch(txt):
    m = NOTE.match(txt)
    s, a, o = m.group(1), {'#': 1, 'b': -1, '': 0}[m.group(2)], int(m.group(3))
    return dict(p=12 * (o + 1) + STEP[s] + a, s=s, a=a, o=o)


def split_tokens(bar):
    return re.findall(r'\[[^\]]*\]\S*|\S+', bar)


def parse_line(txt, name, bars_len):
    """Gibt Takte als Liste von Ereignislisten zurück."""
    out, last = [], None
    for i, bar in enumerate(b.strip() for b in txt.strip().rstrip('|').split('|')):
        pos, evs = 0, []
        if bar == '-':
            out.append(('full', []))
            continue
        for tok in split_tokens(bar):
            tie = '~' in tok
            m = TOK.match(tok.replace('~', '') if tok.count('~') and not tok.endswith('~') else tok)
            if not m:
                errors.append(f'{name} Takt {i}: "{tok}" nicht lesbar'); continue
            head, ln, dot, tri, _, fing = m.groups()
            if ln: last = (ln, dot, tri)
            if last is None: errors.append(f'{name} Takt {i}: Länge fehlt'); continue
            base, d = LEN[last[0]]
            if last[1]: d = d * 3 // 2
            if last[2]: d = d * 2 // 3
            notes = []
            if head != 'r':
                for n in (head[1:-1].split() if head[0] == '[' else [head]):
                    f = re.search(r'\((\d)\)', n)
                    x = pitch(re.sub(r'\(\d\)', '', n))
                    if f: x['f'] = int(f.group(1))
                    elif fing: x['f'] = int(fing[1])
                    if tie: x['x'] = 1
                    notes.append(x)
                notes.sort(key=lambda n: n['p'])
            ev = dict(t=pos, d=d, b=base, n=notes)
            if last[1]: ev['o'] = 1
            if last[2]: ev['y'] = 1
            evs.append(ev); pos += d
        out.append((pos, evs))
    return out


def chord(sym):
    m = re.match(r'^([A-G][#b]?)(maj7|dim7|m7|m|7)?$', sym)
    r = STEP[m.group(1)[0]] + {'#': 1, 'b': -1}.get(m.group(1)[1:], 0)
    return r % 12, CHORD[m.group(2) or '']


def build(song):
    name = song['id']
    num, den = map(int, song['takt'].split('/'))
    full = num * 4 * Q // den
    pick = int(float(song.get('auftakt', 0)) * Q)
    key = song['tonart']
    fifths = MIN[key] if key in MIN else MAJ[key]
    macros = song['macros']

    def expand(s):
        for _ in range(4):
            s = re.sub(r'\{(\w+)\}', lambda m: ' ' + macros[m.group(1)] + ' ', s)
        return s
    if 'bach' in song:
        R = []; L = []
        for fig in song['bach'].split(';'):
            a, b, c, d, e = fig.split()
            L.append(f'{a}e {b} rq rh'); R.append(f'rq {c}e {d} {e} {c} {d} {e}')
        R.append('[C4 E4]w'); L.append('[C3 G3]w')
        song['R'], song['L'] = '|'.join(R), '|'.join(L)
    parts = {h: parse_line(expand(song[h]), f'{name} {h}', full) for h in 'RL' if h in song}
    n = max(len(p) for p in parts.values())
    for h, p in parts.items():
        if len(p) != n: errors.append(f'{name}: Hand {h} hat {len(p)} statt {n} Takte')
    bars, t = [], 0
    for i in range(n):
        lens = {p[i][0] for p in parts.values() if i < len(p) and p[i][0] != 'full'}
        want = pick if (i == 0 and pick) else full
        if i == n - 1 and lens and max(lens) < full: want = max(lens)
        for h, p in parts.items():
            if i < len(p) and p[i][0] not in ('full', want):
                errors.append(f'{name} {h} Takt {i}: Länge {p[i][0]/Q} statt {want/Q}')
        bars.append([t, want]); t += want
    ev = []
    for h, p in parts.items():
        for i, (ln, es) in enumerate(p):
            if ln == 'full':
                ev.append(dict(h=h, t=bars[i][0], d=bars[i][1], b=1, n=[], full=1))
            for e in es:
                e['h'] = h; e['t'] += bars[i][0]; ev.append(e)
        # Haltebögen: Zielnote gilt als gehalten, nicht neu angeschlagen
        seq = sorted((e for e in ev if e['h'] == h), key=lambda e: e['t'])
        for a, b in zip(seq, seq[1:]):
            for x in a['n']:
                if x.get('x', 0) & 1:
                    hit = [y for y in b['n'] if y['p'] == x['p']]
                    if hit: hit[0]['x'] = hit[0].get('x', 0) | 2
                    else: errors.append(f'{name} {h}: Haltebogen ohne Ziel bei {a["t"]/Q}')
        # Spannweite
        for e in ev:
            if e['h'] == h and e['n'] and e['n'][-1]['p'] - e['n'][0]['p'] > 12:
                errors.append(f'{name} {h}: Griff zu weit bei {e["t"]/Q}')
    # beide Hände auf derselben Taste?
    on = {}
    for e in ev:
        for x in e['n']: on.setdefault((e['t'], x['p']), set()).add(e['h'])
    for k, v in on.items():
        if len(v) > 1: errors.append(f'{name}: beide Hände auf Taste {k[1]} bei {k[0]/Q}')
    chords = []
    if 'C' in song:
        cb = [c.split() for c in song['C'].strip().rstrip('|').split('|')]
        if len(cb) != n: errors.append(f'{name}: {len(cb)} Akkordtakte statt {n}')
        for (bt, bl), syms in zip(bars, cb):
            beats = max(1, round(bl / Q)) if den == 4 else bl // (Q * 3 // 2) or 1
            unit = bl // beats
            cnt = len(syms); share = [beats // cnt] * cnt
            for k in range(beats - sum(share)): share[k] += 1
            p = bt
            for s, k in zip(syms, share):
                if s != '.':
                    r, iv = chord(s)
                    chords.append(dict(t=p, d=k * unit, s=s, r=r, i=list(iv)))
                p += k * unit
    ev.sort(key=lambda e: (e['t'], e['h'] == 'L'))
    ped = pedal(song, bars, ev, chords, name)
    # Melodie gegen Akkord: grober Plausibilitätstest für lange Töne
    for e in ev:
        if e['h'] == 'R' and e['n'] and e['d'] >= 2 * Q:
            for c in chords:
                if c['t'] == e['t']:
                    top = e['n'][-1]['p'] % 12
                    tones = {(c['r'] + i) % 12 for i in c['i']}
                    if top not in tones: print(f'  Hinweis {name}: langer Ton {e["n"][-1]["s"]} über {c["s"]} bei Takt {next(i for i,b in enumerate(bars) if b[0]<=e["t"]<b[0]+b[1])}')
    out = dict(id=name, title=song['titel'], composer=song['komponist'], category=song['kategorie'],
                level=int(song['stufe']), num=num, den=den, tempo=float(song['tempo']), fifths=fifths,
                minor=key in MIN, pickup=pick, style=song['stil'], tip=song.get('tipp', ''),
                bars=bars, events=ev, chords=chords)
    if ped: out['pedal'] = ped
    if 'klang' in song: out['klang'] = song['klang']
    return out


def pedal(song, bars, ev, chords, name):
    """Abschnitte [treten, loslassen] in Ticks."""
    art, ende = song.get('pedal'), bars[-1][0] + bars[-1][1]
    links = [e for e in ev if e['h'] == 'L' and e['n'] and not all(n.get('x', 0) & 2 for n in e['n'])]
    if 'P' in song:
        pb = [b.split() for b in song['P'].strip().rstrip('|').split('|')]
        if len(pb) != len(bars): errors.append(f'{name}: {len(pb)} Pedaltakte statt {len(bars)}')
        out = []
        for (t, d), zeichen in zip(bars, pb):
            for i, z in enumerate(zeichen):
                a, e = t + d * i // len(zeichen), t + d * (i + 1) // len(zeichen)
                if z == 'x': out.append([a, e])
                elif z == '.' and out and out[-1][1] == a: out[-1][1] = e
        return out
    if art is None: return None
    if art == 'links':
        im = [[e for e in links if t <= e['t'] < t + d] for t, d in bars]
        return [[g[0]['t'], max(e['t'] + e['d'] for e in g)] for g in im if g]
    start = dict(akkord=[c['t'] for c in chords], takt=[b[0] for b in bars], bass=[e['t'] for e in links])[art]
    return [[a, b] for a, b in zip(start, start[1:] + [ende])]


def read(path):
    songs, cur = [], None
    for raw in open(path, encoding='utf8'):
        line = raw.strip()
        if not line or line.startswith('#'): continue
        m = re.match(r'^@(\w+):\s*(.*)$', line)
        if m: cur[m.group(1)] = m.group(2); continue
        m = re.match(r'^(\w+)\s*=\s*(.*)$', line)
        if m and cur is not None and m.group(1) not in cur: cur['macros'][m.group(1)] = m.group(2); continue
        k, v = line.split(':', 1); k, v = k.strip(), v.strip()
        if k == 'id': cur = dict(id=v, macros={}); songs.append(cur)
        elif k in 'RLCP' and k in cur: cur[k] += ' ' + v
        else: cur[k] = v
    return songs


if __name__ == '__main__':
    res = []
    for f in sorted(glob.glob(os.path.join(HERE, 'songs', '*.txt'))):
        for s in read(f): res.append(build(s))
    ids = [r['id'] for r in res]
    assert len(ids) == len(set(ids)), 'doppelte id'
    for r in res:
        pr = [x['p'] for e in r['events'] for x in e['n']]
        secs = sum(b[1] for b in r['bars']) / Q / r['tempo'] * 60
        print(f"{r['id']:18} Stufe {r['level']}  {len(r['bars']):3} Takte  {secs:5.0f} s  Töne {min(pr)}-{max(pr)}")
    if errors:
        print('\n'.join('FEHLER ' + e for e in errors)); sys.exit(1)
    json.dump(res, open(OUT, 'w', encoding='utf8'), ensure_ascii=False, separators=(',', ':'))
    print(len(res), 'Stücke geschrieben')
