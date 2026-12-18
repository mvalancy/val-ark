#!/usr/bin/env python3
"""Val Ark - cinematic CI results renderer (issue #487). Python 3 stdlib only.

Turns the common-schema suite results (tests/results/*.json, see tests/lib/results.sh)
into pictures people actually look at, in the repo's storybook art style (cream paper,
amber chapter label, italic serif title; docs/img/story + docs/img/flow):

  scoreboard.svg  hero card: pass-rate ring, counts, duration, proportional strip, trend
  suites.svg      per-suite heat strip: case split + duration bar (failures first)
  trend.svg       pass rate across recent runs (only with >= 2 runs of history)
  failures.svg    failure spotlight (only when something failed)
  summary.md      job-summary markdown: mermaid pie / bar / trend (render natively on
                  GitHub) + a text scoreboard table + the failures
  comment.md      the sticky PR comment body (marker line first)
  stats.json      compact machine-readable run stats (consumed by `comment`, `release-notes`)

Subcommands:
  render         results dir -> the files above (+ optional rolling history file)
  comment        stats.json (UNTRUSTED, validated hard) -> sticky comment markdown
  release-notes  stats.json (validated)                  -> release-notes markdown block

Every SVG is self-contained: no script, no external href/url(), no event handlers, one
<title> + <desc>, role="img", and a prefers-reduced-motion off switch. Output is
deterministic for a given input (no wall clock), so a sample can be committed and checked.
"""
import argparse
import json
import math
import os
import re
import sys
from xml.sax.saxutils import escape

MARKER = '<!-- valark-ci-visuals -->'
HISTORY_MAX = 40
TREND_MAX = 30
MERMAID_TREND_MAX = 15
MAX_SUITE_ROWS = 14
MAX_FAILURES = 8

OK, BAD, SKIP, AMBER = '#2da44e', '#cf222e', '#8c959f', '#f59e0b'

_XML_BAD = re.compile('[^\u0009\u000a\u000d -퟿-�]')
_WS = re.compile(r'\s+')


# ----------------------------------------------------------------------------- helpers
def clean(value, limit=200):
    """Untrusted text -> one safe line: valid XML chars only, collapsed, truncated."""
    s = _XML_BAD.sub('', str(value if value is not None else ''))
    s = _WS.sub(' ', s).strip()
    return s if len(s) <= limit else s[: max(0, limit - 1)].rstrip() + '…'


def esc(value, limit=200):
    return escape(clean(value, limit), {'"': '&quot;'})


def num(value, default=0, hi=10 ** 9):
    try:
        n = int(value)
    except (TypeError, ValueError):
        return default
    return max(0, min(hi, n))


def fmt_n(n):
    return f'{n:,}'


def fmt_dur(ms):
    if ms <= 0:
        return '0s'
    if ms < 1000:
        return f'{ms}ms'
    s = ms / 1000
    if s < 60:
        return f'{s:.1f}s'
    m, sec = divmod(int(round(s)), 60)
    if m < 60:
        return f'{m}m{sec:02d}s'
    h, m = divmod(m, 60)
    return f'{h}h{m:02d}m'


def pass_rate(passed, failed):
    """Percent over decided cases. Never rounds a failing run up to 100.0."""
    done = passed + failed
    if done == 0:
        return None
    r = 100.0 * passed / done
    if failed and r > 99.9:
        r = 99.9
    return r


def mm_label(s, n=14):
    """Mermaid-safe short label (quoted strings cannot hold quotes, brackets, commas)."""
    s = re.sub(r'^playwright-', 'pw-', clean(s, 80))
    s = re.sub(r'[^A-Za-z0-9 ._-]', '', s).strip() or 'suite'
    return s[:n]


# ------------------------------------------------------------------------ load + stats
def load_results(results_dir):
    suites = []
    try:
        names = sorted(os.listdir(results_dir))
    except OSError:
        names = []
    for name in names:
        if not name.endswith('.json'):
            continue
        try:
            with open(os.path.join(results_dir, name), encoding='utf-8') as fh:
                j = json.load(fh)
        except (OSError, ValueError):
            continue
        if not (isinstance(j, dict) and j.get('suite') and isinstance(j.get('summary'), dict)
                and isinstance(j.get('cases'), list)):
            continue
        sm = j['summary']
        cases = [c for c in j['cases'] if isinstance(c, dict)]
        passed, failed, skipped = (num(sm.get(k)) for k in ('passed', 'failed', 'skipped'))
        if not (passed or failed or skipped):
            st = [c.get('status') for c in cases]
            passed, failed, skipped = st.count('passed'), st.count('failed'), st.count('skipped')
        ms = num(sm.get('durationMs'), hi=86_400_000)
        fails = []
        for c in cases:
            if c.get('status') == 'failed':
                detail = next((ln for ln in str(c.get('detail') or '').splitlines() if ln.strip()), '')
                fails.append({'name': clean(c.get('name'), 160), 'detail': clean(detail, 220)})
        suites.append({'id': clean(j['suite'], 60), 'title': clean(j.get('title') or j['suite'], 120),
                       'passed': passed, 'failed': failed, 'skipped': skipped,
                       'durationMs': ms, 'failures': fails})
    return suites


def build_stats(suites, meta):
    totals = {k: sum(s[k] for s in suites) for k in ('passed', 'failed', 'skipped', 'durationMs')}
    failures = []
    for s in suites:
        for f in s['failures']:
            failures.append({'suite': s['title'], 'name': f['name'], 'detail': f['detail']})
    rows = sorted(suites, key=lambda s: (-s['failed'], -s['durationMs'], s['title']))
    return {
        'schema': 1,
        'label': clean(meta.get('label'), 80), 'sha': re.sub(r'[^0-9a-fA-F]', '', str(meta.get('sha') or ''))[:40],
        'ref': clean(meta.get('ref'), 80), 'run': re.sub(r'[^0-9]', '', str(meta.get('run') or ''))[:20],
        'passed': totals['passed'], 'failed': totals['failed'], 'skipped': totals['skipped'],
        'durationMs': totals['durationMs'],
        'passRate': pass_rate(totals['passed'], totals['failed']),
        'suites': [{k: s[k] for k in ('id', 'title', 'passed', 'failed', 'skipped', 'durationMs')} for s in rows],
        'failures': failures[:30],
    }


def validate_stats(raw):
    """stats.json from an artifact is untrusted (a PR can write anything). Rebuild from
    scratch with bounded numbers and cleaned bounded strings; anything else is dropped."""
    if not isinstance(raw, dict):
        raise ValueError('stats must be an object')
    suites = []
    for s in (raw.get('suites') if isinstance(raw.get('suites'), list) else [])[:60]:
        if isinstance(s, dict):
            suites.append({'id': clean(s.get('id'), 60), 'title': clean(s.get('title') or s.get('id'), 120),
                           'passed': num(s.get('passed')), 'failed': num(s.get('failed')),
                           'skipped': num(s.get('skipped')), 'durationMs': num(s.get('durationMs'), hi=86_400_000)})
    failures = []
    for f in (raw.get('failures') if isinstance(raw.get('failures'), list) else [])[:30]:
        if isinstance(f, dict):
            failures.append({'suite': clean(f.get('suite'), 120), 'name': clean(f.get('name'), 160),
                             'detail': clean(f.get('detail'), 220)})
    passed, failed, skipped = (num(raw.get(k)) for k in ('passed', 'failed', 'skipped'))
    return {'schema': 1, 'label': clean(raw.get('label'), 80),
            'sha': re.sub(r'[^0-9a-fA-F]', '', str(raw.get('sha') or ''))[:40],
            'ref': clean(raw.get('ref'), 80), 'run': re.sub(r'[^0-9]', '', str(raw.get('run') or ''))[:20],
            'passed': passed, 'failed': failed, 'skipped': skipped,
            'durationMs': num(raw.get('durationMs'), hi=86_400_000 * 7),
            'passRate': pass_rate(passed, failed), 'suites': suites, 'failures': failures}


# ---------------------------------------------------------------------------- history
def load_history(path):
    out = []
    try:
        with open(path, encoding='utf-8') as fh:
            raw = json.load(fh)
    except (OSError, ValueError):
        return out
    for e in (raw if isinstance(raw, list) else [])[-HISTORY_MAX:]:
        if isinstance(e, dict):
            out.append({'run': re.sub(r'[^0-9]', '', str(e.get('run') or ''))[:20],
                        'sha': re.sub(r'[^0-9a-fA-F]', '', str(e.get('sha') or ''))[:12],
                        'ts': re.sub(r'[^0-9-]', '', str(e.get('ts') or ''))[:10],
                        'passed': num(e.get('passed')), 'failed': num(e.get('failed')),
                        'skipped': num(e.get('skipped')),
                        'durationMs': num(e.get('durationMs'), hi=86_400_000 * 7)})
    return out


def series_with_current(history, stats, ts):
    cur = {'run': stats['run'], 'sha': stats['sha'][:12], 'ts': re.sub(r'[^0-9-]', '', ts)[:10],
           'passed': stats['passed'], 'failed': stats['failed'], 'skipped': stats['skipped'],
           'durationMs': stats['durationMs']}
    base = [h for h in history if not (cur['run'] and h['run'] == cur['run'])]
    return (base + [cur])[-HISTORY_MAX:]


def rates(series):
    out = []
    for e in series:
        r = pass_rate(e['passed'], e['failed'])
        if r is not None:
            out.append((e, r))
    return out


# ------------------------------------------------------------------------------ SVG kit
STYLE = f'''
svg{{--bg1:#fdf8ef;--bg2:#f5ecdb;--card:#fffdf8;--line:#dccdb4;--ink:#1f2328;--mut:#59636e;--ok:{OK};--bad:{BAD};--skip:{SKIP};--amb:{AMBER}}}
@media (prefers-color-scheme:dark){{svg{{--bg1:#1b2028;--bg2:#12161c;--card:#232a34;--line:#3a4552;--ink:#e6edf3;--mut:#9aa7b4}}}}
.card{{fill:var(--card);stroke:var(--line);stroke-width:1.5}}
.ch{{font:700 12px system-ui,-apple-system,'Segoe UI',sans-serif;letter-spacing:.22em;fill:var(--amb);text-transform:uppercase}}
.tt{{font:italic 600 34px Georgia,'Times New Roman',serif;fill:var(--ink)}}
.st{{font:15px system-ui,sans-serif;fill:var(--mut)}}
.lb{{font:600 14px system-ui,sans-serif;fill:var(--ink)}}
.sm{{font:12px system-ui,sans-serif;fill:var(--mut)}}
.big{{font:700 44px system-ui,sans-serif;fill:var(--ink)}}
.mid{{font:700 30px system-ui,sans-serif;fill:var(--ink)}}
.ok{{fill:var(--ok)}}.bad{{fill:var(--bad)}}.skip{{fill:var(--skip)}}
.okl{{stroke:var(--ok)}}.badl{{stroke:var(--bad)}}.trk{{stroke:var(--line)}}
.mono{{font:12.5px ui-monospace,SFMono-Regular,Menlo,monospace;fill:var(--mut)}}
.ring{{animation:ring 1.4s cubic-bezier(.3,1,.5,1) backwards}}
.pulse{{transform-box:fill-box;transform-origin:50% 50%;animation:pulse 1.8s ease-in-out infinite}}
.rise{{transform-box:fill-box;transform-origin:0 50%;animation:rise 1s cubic-bezier(.3,1.2,.5,1) backwards}}
@keyframes ring{{from{{stroke-dasharray:0 600}}}}
@keyframes pulse{{0%,100%{{opacity:.45;transform:scale(.85)}}50%{{opacity:1;transform:scale(1.15)}}}}
@keyframes rise{{from{{transform:scaleX(.02);opacity:0}}}}
@media (prefers-reduced-motion:reduce){{*{{animation:none!important}}}}
'''


def svg_open(w, h, title, desc):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" '
            f'role="img" aria-label="{esc(title, 120)}"><title>{esc(title, 120)}</title>'
            f'<desc>{esc(desc, 400)}</desc><defs><linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">'
            f'<stop offset="0" style="stop-color:var(--bg1)"/><stop offset="1" style="stop-color:var(--bg2)"/>'
            f'</linearGradient></defs><style>{STYLE}</style>'
            f'<rect width="{w}" height="{h}" rx="18" fill="url(#bg)"/>')


def header(chapter, title, sub, w):
    return (f'<text x="64" y="44" class="ch">{esc(chapter, 60)}</text>'
            f'<text x="64" y="84" class="tt">{esc(title, 60)}</text>'
            f'<text x="{w - 64}" y="44" class="st" text-anchor="end">{esc(sub, 90)}</text>')


def verdict(st):
    if st['failed']:
        return f"{fmt_n(st['failed'])} failing", 'bad'
    if st['passed'] + st['skipped'] == 0:
        return 'No results', 'skip'
    return 'All green', 'ok'


def spark_points(vals, x0, y0, w, h, lo, hi):
    n = len(vals)
    span = (hi - lo) or 1.0
    pts = []
    for i, v in enumerate(vals):
        x = x0 + (w * i / (n - 1) if n > 1 else w / 2)
        y = y0 + h - h * (v - lo) / span
        pts.append((round(x, 1), round(y, 1)))
    return pts


def render_scoreboard(st, series):
    w, h = 1200, 360
    vt, _ = verdict(st)
    n_suites = len(st['suites'])
    cases = st['passed'] + st['failed'] + st['skipped']
    desc = (f"CI scoreboard: {st['passed']} passed, {st['failed']} failed, {st['skipped']} skipped "
            f"across {n_suites} suites in {fmt_dur(st['durationMs'])}.")
    o = [svg_open(w, h, f'Val Ark CI: {vt}', desc),
         header('CI scoreboard', vt, st['label'] or 'latest run', w),
         f'<text x="64" y="112" class="st">{fmt_n(cases)} cases across {fmt_n(n_suites)} suites in {fmt_dur(st["durationMs"])}</text>']
    # ring: the track turns red when anything failed, so the unfilled part is the damage
    cx, cy, r = 160, 232, 78
    circ = 2 * math.pi * r
    rate = st['passRate']
    o.append(f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke-width="16" class="{"badl" if st["failed"] else "trk"}"/>')
    if rate is not None and rate > 0:
        o.append(f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke-width="16" stroke-linecap="round" '
                 f'class="okl ring" stroke-dasharray="{circ * rate / 100:.1f} {circ:.1f}" '
                 f'transform="rotate(-90 {cx} {cy})"/>')
    txt = 'n/a' if rate is None else f'{rate:.1f}%'
    o.append(f'<text x="{cx}" y="{cy + 8}" text-anchor="middle" class="mid">{txt}</text>'
             f'<text x="{cx}" y="{cy + 30}" text-anchor="middle" class="sm">pass rate</text>')
    tiles = [('Passed', fmt_n(st['passed']), 'ok'), ('Failed', fmt_n(st['failed']), 'bad' if st['failed'] else 'skip'),
             ('Skipped', fmt_n(st['skipped']), 'skip'), ('Time', fmt_dur(st['durationMs']), 'ok')]
    x = 300
    for label, value, c in tiles:
        o.append(f'<rect x="{x}" y="132" width="196" height="104" rx="14" class="card"/>'
                 f'<rect x="{x}" y="132" width="6" height="104" rx="3" class="{c}"/>'
                 f'<text x="{x + 24}" y="166" class="sm">{label.upper()}</text>'
                 f'<text x="{x + 24}" y="216" class="big">{esc(value, 12)}</text>')
        x += 212
    sx, sw, sy = 300, 400, 290
    tot = max(1, cases)
    o.append(f'<text x="{sx}" y="{sy - 12}" class="sm">EVERY CASE, ONE STRIP</text>')
    cur = sx
    for key, c in (('passed', 'ok'), ('failed', 'bad'), ('skipped', 'skip')):
        wd = sw * st[key] / tot
        if wd > 0:
            o.append(f'<rect x="{cur:.1f}" y="{sy}" width="{max(wd, 2):.1f}" height="22" rx="4" class="{c} rise"/>')
            cur += wd
    o.append(f'<text x="{sx}" y="{sy + 44}" class="sm">{fmt_n(st["passed"])} pass · {fmt_n(st["failed"])} fail · {fmt_n(st["skipped"])} skip</text>')
    rs = rates(series[-TREND_MAX:])
    px, pw = 760, 376
    if len(rs) >= 2:
        vals = [v for _, v in rs]
        lo = max(0.0, min(vals) - 2)
        pts = spark_points(vals, px, sy - 4, pw, 30, lo, 100.0)
        o.append(f'<text x="{px}" y="{sy - 12}" class="sm">PASS RATE · LAST {len(rs)} RUNS</text>'
                 f'<polyline points="{" ".join(f"{a},{b}" for a, b in pts)}" fill="none" class="okl" '
                 f'stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>')
        for (e, _v), (a, b) in zip(rs, pts):
            bad = e['failed'] > 0
            o.append(f'<circle cx="{a}" cy="{b}" r="{4 if bad else 3}" class="{"bad" if bad else "ok"}"/>')
        o.append(f'<text x="{px}" y="{sy + 44}" class="sm">latest {vals[-1]:.1f}% · best {max(vals):.1f}% · worst {min(vals):.1f}%</text>')
    else:
        o.append(f'<text x="{px}" y="{sy + 14}" class="sm">Trend appears after two recorded runs.</text>')
    o.append('</svg>')
    return ''.join(o)


def render_suites(st):
    rows = st['suites'][:MAX_SUITE_ROWS]
    more = len(st['suites']) - len(rows)
    rh, top = 34, 140
    w = 1200
    h = top + len(rows) * rh + (40 if more > 0 else 20)
    maxd = max([s['durationMs'] for s in st['suites']] + [1])
    desc = f"Per-suite heat strip: {len(st['suites'])} suites, failing first, then slowest."
    o = [svg_open(w, h, 'Val Ark CI: suites', desc),
         header('Suite heat strip', 'Where the time went', 'failing suites first, then slowest', w),
         f'<text x="84" y="{top - 14}" class="sm">SUITE</text><text x="440" y="{top - 14}" class="sm">CASES · PASS/FAIL/SKIP</text>'
         f'<text x="780" y="{top - 14}" class="sm">TIME</text>']
    for i, s in enumerate(rows):
        y = top + i * rh
        bad = s['failed'] > 0
        o.append(f'<rect x="48" y="{y - 6}" width="{w - 96}" height="{rh - 4}" rx="8" class="card" opacity="{.55 if i % 2 else .3}"/>')
        o.append(f'<circle cx="68" cy="{y + 11}" r="5" class="{"bad pulse" if bad else "ok"}"/>')
        o.append(f'<text x="84" y="{y + 16}" class="lb">{esc(s["title"], 36)}</text>')
        total = max(1, s['passed'] + s['failed'] + s['skipped'])
        cur, sw = 440.0, 180.0
        for key, c in (('passed', 'ok'), ('failed', 'bad'), ('skipped', 'skip')):
            wd = sw * s[key] / total
            if wd > 0:
                o.append(f'<rect x="{cur:.1f}" y="{y + 3}" width="{max(wd, 2):.1f}" height="16" rx="3" class="{c}"/>')
                cur += wd
        o.append(f'<text x="634" y="{y + 16}" class="mono">{s["passed"]}/{s["failed"]}/{s["skipped"]}</text>')
        bw = max(3.0, 280.0 * s['durationMs'] / maxd)
        op = 0.35 + 0.65 * s['durationMs'] / maxd
        o.append(f'<rect x="780" y="{y + 3}" width="{bw:.1f}" height="16" rx="3" class="{"bad" if bad else "ok"} rise" opacity="{op:.2f}"/>')
        o.append(f'<text x="{780 + bw + 8:.1f}" y="{y + 16}" class="mono">{fmt_dur(s["durationMs"])}</text>')
    if more > 0:
        o.append(f'<text x="64" y="{top + len(rows) * rh + 14}" class="st">+{more} more suites, all passing and faster than these.</text>')
    o.append('</svg>')
    return ''.join(o)


def render_trend(series):
    rs = rates(series[-TREND_MAX:])
    w, h = 1200, 330
    vals = [v for _, v in rs]
    lo = max(0.0, math.floor(min(vals) - 2))
    desc = f'Pass rate across the last {len(rs)} recorded runs; latest {vals[-1]:.1f}%.'
    o = [svg_open(w, h, 'Val Ark CI: pass-rate trend', desc),
         header('Trend', 'Pass rate over time', f'last {len(rs)} runs', w)]
    gx, gy, gw, gh = 110, 118, 1000, 150
    for frac in (0, .5, 1):
        yy = gy + gh * (1 - frac)
        o.append(f'<line x1="{gx}" y1="{yy:.1f}" x2="{gx + gw}" y2="{yy:.1f}" class="trk" stroke-width="1" stroke-dasharray="3 5"/>'
                 f'<text x="{gx - 12}" y="{yy + 4:.1f}" text-anchor="end" class="sm">{lo + (100 - lo) * frac:.0f}%</text>')
    pts = spark_points(vals, gx + 10, gy, gw - 20, gh, lo, 100.0)
    area = f'{pts[0][0]},{gy + gh} ' + ' '.join(f'{a},{b}' for a, b in pts) + f' {pts[-1][0]},{gy + gh}'
    o.append(f'<polygon points="{area}" class="ok" opacity=".12"/>'
             f'<polyline points="{" ".join(f"{a},{b}" for a, b in pts)}" fill="none" class="okl" stroke-width="3" '
             f'stroke-linecap="round" stroke-linejoin="round"/>')
    step = max(1, len(rs) // 10)
    for i, ((e, _v), (a, b)) in enumerate(zip(rs, pts)):
        bad = e['failed'] > 0
        o.append(f'<circle cx="{a}" cy="{b}" r="{5 if bad else 3.5}" class="{"bad" if bad else "ok"}"/>')
        if i % step == 0 or i == len(rs) - 1:
            lab = e['sha'][:7] or (f'#{e["run"]}' if e['run'] else e['ts'])
            o.append(f'<text x="{a}" y="{gy + gh + 22}" text-anchor="middle" class="mono">{esc(lab, 10)}</text>')
    o.append(f'<text x="{gx}" y="{h - 22}" class="st">Red dots mark runs with failures. Latest {vals[-1]:.1f}%, best {max(vals):.1f}%, worst {min(vals):.1f}%.</text></svg>')
    return ''.join(o)


def render_failures(st):
    fl = st['failures'][:MAX_FAILURES]
    extra = max(0, st['failed'] - len(fl))
    rh, top = 68, 128
    w = 1200
    h = top + len(fl) * rh + (40 if extra else 14)
    desc = f"Failure spotlight: {st['failed']} failing cases."
    o = [svg_open(w, h, 'Val Ark CI: failure spotlight', desc),
         header('Failure spotlight', f"{fmt_n(st['failed'])} to fix", 'what broke, where', w)]
    for i, f in enumerate(fl):
        y = top + i * rh
        o.append(f'<rect x="48" y="{y - 8}" width="{w - 96}" height="{rh - 6}" rx="10" class="card"/>'
                 f'<rect x="48" y="{y - 8}" width="6" height="{rh - 6}" rx="3" class="bad"/>'
                 f'<circle cx="82" cy="{y + 22}" r="8" class="bad pulse"/>'
                 f'<text x="104" y="{y + 10}" class="lb">{esc(f["name"], 96)}</text>'
                 f'<text x="104" y="{y + 28}" class="sm">{esc(f["suite"], 60)}</text>'
                 f'<text x="104" y="{y + 44}" class="mono">{esc(f["detail"], 130)}</text>')
    if extra:
        o.append(f'<text x="64" y="{top + len(fl) * rh + 14}" class="st">+{fmt_n(extra)} more failing cases. See the full report artifact.</text>')
    o.append('</svg>')
    return ''.join(o)


# ----------------------------------------------------------------------------- markdown
def md_cell(s, n=110):
    s = clean(s, n).replace('|', '\\|').replace('`', "'")
    return re.sub(r'([\[\]<>*_~])', r'\\\1', s)


def block_bar(p, f, s, width=16):
    tot = max(1, p + f + s)
    g = round(width * p / tot)
    r = round(width * f / tot) if f else 0
    if f and r == 0:
        r = 1
    g = min(g, width - r)
    return '▰' * g + '■' * r + '▱' * (width - g - r)


def mermaid_blocks(st, series, with_bar=True):
    out = []
    pieces = [(k.capitalize(), st[k]) for k in ('passed', 'failed', 'skipped') if st[k] > 0]
    if pieces:
        colors = {'Passed': OK, 'Failed': BAD, 'Skipped': SKIP}
        theme = ', '.join(f'"pie{i + 1}":"{colors[n]}"' for i, (n, _) in enumerate(pieces))
        body = '\n'.join(f'    "{n}" : {v}' for n, v in pieces)
        out.append('```mermaid\n%%{init: {"theme":"base","themeVariables":{' + theme + '}}}%%\n'
                   'pie showData title Test cases by outcome\n' + body + '\n```')
    slow = sorted(st['suites'], key=lambda s: -s['durationMs'])[:10]
    if with_bar and slow and slow[0]['durationMs'] > 0:
        labels = ', '.join(f'"{mm_label(s["id"])}"' for s in slow)
        vals = ', '.join(f'{s["durationMs"] / 1000:.1f}' for s in slow)
        top = max(1, math.ceil(slow[0]['durationMs'] / 1000))
        out.append('```mermaid\nxychart-beta\n    title "Slowest suites (seconds)"\n'
                   f'    x-axis [{labels}]\n    y-axis "seconds" 0 --> {top}\n    bar [{vals}]\n```')
    rs = rates(series[-MERMAID_TREND_MAX:])
    if len(rs) >= 2:
        vals = [v for _, v in rs]
        lo = max(0, int(math.floor(min(vals) - 2)))
        labs = ', '.join(f'"{(e["sha"][:7] or e["run"] or "run")}"' for e, _ in rs)
        out.append('```mermaid\nxychart-beta\n    title "Pass rate, recent runs (%)"\n'
                   f'    x-axis [{labs}]\n    y-axis "percent" {lo} --> 100\n    line [{", ".join(f"{v:.1f}" for v in vals)}]\n```')
    return out


def headline(st):
    vt, _ = verdict(st)
    cases = st['passed'] + st['failed'] + st['skipped']
    rate = 'n/a' if st['passRate'] is None else f"{st['passRate']:.1f}%"
    return (f"**{vt}** — {fmt_n(st['passed'])} passed, {fmt_n(st['failed'])} failed, {fmt_n(st['skipped'])} skipped "
            f"({fmt_n(cases)} cases, {len(st['suites'])} suites, {fmt_dur(st['durationMs'])}, pass rate {rate})")


def failure_table(st):
    if not st['failures']:
        return []
    rows = ['| Suite | Case | What it said |', '|---|---|---|']
    for f in st['failures'][:MAX_FAILURES]:
        rows.append(f"| {md_cell(f['suite'], 50)} | {md_cell(f['name'], 90)} | {md_cell(f['detail'], 110)} |")
    hidden = st['failed'] - min(len(st['failures']), MAX_FAILURES)
    if hidden > 0:
        rows.append(f"\n_{fmt_n(hidden)} more failing cases are in the report artifact._")
    return ['### Failure spotlight', '\n'.join(rows)]


def suite_table(st, limit=12):
    rows = ['| Suite | Pass | Fail | Skip | Time | |', '|---|--:|--:|--:|--:|---|']
    for s in st['suites'][:limit]:
        rows.append(f"| {md_cell(s['title'], 60)} | {s['passed']} | {s['failed'] or ''} | {s['skipped'] or ''} | "
                    f"{fmt_dur(s['durationMs'])} | `{block_bar(s['passed'], s['failed'], s['skipped'])}` |")
    more = len(st['suites']) - limit
    return '\n'.join(rows) + (f'\n\n_+{more} more suites._' if more > 0 else '')


def render_summary(st, series, links=''):
    parts = ['## Val Ark CI — test results', headline(st)]
    parts += mermaid_blocks(st, series)
    parts += failure_table(st)
    parts += ['### Suites', suite_table(st)]
    if links:
        parts.append(links)
    parts.append('_Storybook-style SVG/PNG renders (scoreboard, heat strip, trend, failure spotlight) are in the '
                 '`valark-ci-visuals` artifact._')
    return '\n\n'.join(parts) + '\n'


def render_comment(st, series, run_url=''):
    parts = [MARKER, '## Val Ark CI — test results', headline(st)]
    parts += mermaid_blocks(st, series, with_bar=False)
    parts += failure_table(st)
    parts += ['<details><summary>Suites</summary>\n\n' + suite_table(st) + '\n\n</details>']
    ref = f" for `{st['sha'][:7]}`" if st['sha'] else ''
    if run_url:
        parts.append(f'[Full run, job summary and image artifacts]({run_url}){ref}')
    parts.append('<sub>Updated in place on every CI run. Built from artifact data only; the commenting '
                 'workflow never checks out or runs PR code.</sub>')
    return '\n\n'.join(parts) + '\n'


def render_release_notes(st, image_url='', run_url=''):
    vt, _ = verdict(st)
    lines = ['### Test results', '']
    if image_url:
        lines += [f'![Val Ark CI scoreboard: {vt}]({image_url})', '']
    ref = f" at `{st['sha'][:7]}`" if st['sha'] else ''
    src = f'[CI run {st["run"]}]({run_url})' if run_url and st['run'] else 'CI run'
    lines.append(f"**{vt}**: {fmt_n(st['passed'])} passed, {fmt_n(st['failed'])} failed, "
                 f"{fmt_n(st['skipped'])} skipped across {len(st['suites'])} suites in {fmt_dur(st['durationMs'])}. "
                 f"From the latest green {src}{ref}; the visual report and the offline HTML report are attached.")
    return '\n'.join(lines) + '\n'


# -------------------------------------------------------------------------- commands
def write(path, text):
    with open(path, 'w', encoding='utf-8', newline='\n') as fh:
        fh.write(text)


def render_all(results_dir, out_dir, meta, history_path=None, history_out=None, links='', ts=''):
    suites = load_results(results_dir)
    st = build_stats(suites, meta)
    history = load_history(history_path) if history_path else []
    series = series_with_current(history, st, ts)
    files = {
        'scoreboard.svg': render_scoreboard(st, series),
        'suites.svg': render_suites(st),
        'summary.md': render_summary(st, series, links),
        'comment.md': render_comment(st, series, meta.get('run_url', '')),
        'stats.json': json.dumps(st, indent=1, sort_keys=True) + '\n',
    }
    if len(rates(series)) >= 2:
        files['trend.svg'] = render_trend(series)
    if st['failed']:
        files['failures.svg'] = render_failures(st)
    os.makedirs(out_dir, exist_ok=True)
    for name, text in files.items():
        write(os.path.join(out_dir, name), text)
    if history_out:
        os.makedirs(os.path.dirname(os.path.abspath(history_out)), exist_ok=True)
        write(history_out, json.dumps(series, indent=1) + '\n')
    return st, sorted(files)


def cmd_render(a):
    meta = {'label': a.label, 'sha': a.sha, 'ref': a.ref, 'run': a.run, 'run_url': a.run_url}
    st, names = render_all(a.results, a.out, meta, a.history, a.history_out, a.links, a.date)
    print(f"visuals: {st['passed']} passed, {st['failed']} failed, {st['skipped']} skipped "
          f"-> {a.out} ({', '.join(names)})")
    return 0


def _load_stats(path):
    with open(path, encoding='utf-8') as fh:
        return validate_stats(json.load(fh))


def cmd_comment(a):
    st = _load_stats(a.stats)
    series = series_with_current(load_history(a.history) if a.history else [], st, '')
    write(a.out, render_comment(st, series, a.run_url))
    return 0


def cmd_release_notes(a):
    write(a.out, render_release_notes(_load_stats(a.stats), a.image_url, a.run_url))
    return 0


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    sub = p.add_subparsers(dest='cmd', required=True)
    r = sub.add_parser('render')
    r.add_argument('--results', required=True)
    r.add_argument('--out', required=True)
    r.add_argument('--history')
    r.add_argument('--history-out')
    r.add_argument('--label', default='')
    r.add_argument('--sha', default='')
    r.add_argument('--ref', default='')
    r.add_argument('--run', default='')
    r.add_argument('--run-url', default='')
    r.add_argument('--date', default='', help='YYYY-MM-DD stamped on the history entry')
    r.add_argument('--links', default='', help='markdown appended to summary.md (artifact links)')
    r.set_defaults(fn=cmd_render)
    c = sub.add_parser('comment')
    c.add_argument('--stats', required=True)
    c.add_argument('--out', required=True)
    c.add_argument('--run-url', default='')
    c.add_argument('--history')
    c.set_defaults(fn=cmd_comment)
    n = sub.add_parser('release-notes')
    n.add_argument('--stats', required=True)
    n.add_argument('--out', required=True)
    n.add_argument('--image-url', default='')
    n.add_argument('--run-url', default='')
    n.set_defaults(fn=cmd_release_notes)
    a = p.parse_args(argv)
    try:
        return a.fn(a)
    except (OSError, ValueError) as e:
        print(f'visuals: {e}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
