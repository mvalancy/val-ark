#!/usr/bin/env python3
"""Storybook illustrations for the Val Ark docs: one hand-composed animated scene per idea.

popup_art.py draws the pop-up header of each guide and flow_art.py the precise
boxes-and-arrows diagrams. This draws the picture book itself (docs/HOW-IT-WORKS.md): each
chapter gets its own scene in a form that fits the idea (a landscape, a cutaway, a frieze),
so no two look alike. Output: docs/img/story/<id>-{light,dark}.svg, deterministic, stdlib
only, no scripts or external references.

  python3 scripts/docs/story_art.py           # rewrite the SVGs
  python3 scripts/docs/story_art.py --check   # exit 1 if any SVG is stale (tests/test-doc-art.sh)
  python3 scripts/docs/story_art.py --list    # which docs embed each scene

Adding a scene: write a draw function that returns the SVG body for a theme, add it to
SCENES with its title, description (the facts it shows, in words), height and used= docs,
then embed it as a light/dark <picture>. Every scene must be complete at rest: with
animations off (prefers-reduced-motion) the whole picture still shows, and only the
travellers (class "go") disappear. Check each new scene in a browser in both themes.
"""
import pathlib
import random
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))   # share the icons and accents with the other doc art
from popup_art import ACCENTS, ICONS, esc  # noqa: E402

ROOT = HERE.parents[1]
OUT = ROOT / 'docs' / 'img' / 'story'
W = 1200

THEMES = {
    'dark': dict(sky0='#0a1322', sky1='#1c2d49', far='#15263a', near='#1b3246', ground='#13212d',
                 wood='#9a6a3a', wood2='#6e4722', cream='#eadfc6', water='#143150', water2='#1c4268',
                 glow='#fde68a', ink='#e6edf3', muted='#a3b1bf', halo='#0f1b2b', cloud='#263850',
                 cloudline='#40587a', wall='#2a3d55', wall2='#22334a', roof='#b4533a', lit='#fcd34d',
                 orb='#f4f1de', tab='#f59e0b', line='#5d7391'),
    'light': dict(sky0='#cfe6f5', sky1='#fdf3dc', far='#d3e3c2', near='#b9d49f', ground='#a3c68a',
                  wood='#b97c42', wood2='#8a5626', cream='#fff8e7', water='#a6d3ea', water2='#86bfdc',
                  glow='#f59e0b', ink='#1f2328', muted='#4b5563', halo='#fdf6e6', cloud='#ffffff',
                  cloudline='#b4c4d4', wall='#e9dcc3', wall2='#dccdb0', roof='#c2553a', lit='#f59e0b',
                  orb='#fbbf24', tab='#d97706', line='#8a7a5c'),
}


def css(t):
    return f"""
.s{{fill:none;stroke:var(--a);stroke-width:2.6;stroke-linecap:round;stroke-linejoin:round}}
.t{{stroke-width:2}}.w{{stroke-width:6}}.f{{fill:var(--a)}}
.ch{{font:700 12px system-ui,-apple-system,'Segoe UI',sans-serif;letter-spacing:.22em;fill:{t['tab']};text-transform:uppercase}}
.tt{{font:italic 600 30px Georgia,'Times New Roman',serif;fill:{t['ink']}}}
.lb{{font:600 15px system-ui,-apple-system,'Segoe UI',sans-serif;fill:{t['ink']}}}
.cp{{font:13px system-ui,sans-serif;fill:{t['muted']}}}
.sm{{font:600 12px system-ui,sans-serif;fill:{t['ink']}}}
.xs{{font:11px system-ui,sans-serif;fill:{t['muted']}}}
.it{{font:italic 14px Georgia,'Times New Roman',serif;fill:{t['ink']}}}
.h{{paint-order:stroke;stroke:{t['halo']};stroke-width:4px;stroke-linejoin:round}}
.m{{text-anchor:middle}}.e{{text-anchor:end}}
.ld{{fill:none;stroke:{t['line']};stroke-width:1.5;stroke-dasharray:2 4;stroke-linecap:round}}
.go{{offset-rotate:0deg;animation:go 9s linear infinite both}}
.drift{{animation:drift 26s ease-in-out infinite alternate}}
.tw{{animation:tw 4s ease-in-out infinite}}
.pulse{{transform-box:fill-box;transform-origin:50% 50%;animation:pulse 3s ease-in-out infinite}}
.spin{{transform-box:fill-box;transform-origin:50% 50%;animation:spin 14s linear infinite}}
.rise{{transform-box:fill-box;transform-origin:50% 100%;animation:rise 1.1s cubic-bezier(.2,.9,.3,1) both}}
.bob{{animation:bob 6s ease-in-out infinite}}
.wave{{animation:wave 7s linear infinite}}
.win{{animation:win 24s linear infinite both}}
.pop{{transform-box:fill-box;transform-origin:50% 50%;animation:pop .6s cubic-bezier(.3,1.4,.5,1) both}}
.bar{{transform-box:fill-box;transform-origin:0 50%;animation:bar 5s ease-in-out infinite}}
.ring{{animation:ring 2.4s ease-out infinite}}
.sway{{transform-box:fill-box;transform-origin:50% 0;animation:sway 5s ease-in-out infinite alternate}}
@keyframes go{{0%{{offset-distance:0%;opacity:0}}8%,90%{{opacity:1}}100%{{offset-distance:100%;opacity:0}}}}
@keyframes drift{{to{{transform:translateX(26px)}}}}
@keyframes tw{{50%{{opacity:.25}}}}
@keyframes pulse{{50%{{transform:scale(1.35);opacity:.35}}}}
@keyframes spin{{to{{transform:rotate(360deg)}}}}
@keyframes rise{{from{{transform:scaleY(0)}}}}
@keyframes bob{{50%{{transform:translateY(46px)}}}}
@keyframes wave{{to{{transform:translateX(-80px)}}}}
@keyframes pop{{from{{transform:scale(.8)}}}}
@keyframes bar{{0%{{transform:scaleX(.04)}}70%,100%{{transform:none}}}}
@keyframes ring{{0%{{opacity:0}}30%{{opacity:1}}100%{{opacity:.15}}}}
@keyframes sway{{from{{transform:rotate(-4deg)}}to{{transform:rotate(4deg)}}}}
@keyframes win{{0%,30%,100%{{opacity:.28}}3%,14%{{opacity:1}}}}
@media (prefers-reduced-motion:reduce){{*{{animation:none!important}}.go{{display:none}}}}
@supports not (offset-path:path('M0 0')){{.go{{display:none}}}}
"""


def icon(name, x, y, scale, colour, extra=''):
    return f'<g transform="translate({x:.1f} {y:.1f}) scale({scale})" style="--a:{colour}"{extra}>{ICONS[name]}</g>'


def text(x, y, cls, s, extra=''):
    return f'<text x="{x:.1f}" y="{y:.1f}" class="{cls}"{extra}>{esc(s)}</text>'


def sky(t, h, rnd, theme, orb, stars=46, horizon=.55):
    """Sky gradient, stars (dark) and a moon or sun at orb=(x, y, r)."""
    p = [f'<defs><linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{t["sky0"]}"/>'
         f'<stop offset="1" stop-color="{t["sky1"]}"/></linearGradient>'
         f'<clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath></defs>',
         f'<rect width="{W}" height="{h}" rx="18" fill="url(#sky)"/>']
    if theme == 'dark':
        for _ in range(stars):
            x, y, r = rnd.uniform(20, W - 20), rnd.uniform(14, h * horizon), rnd.choice((1, 1, 1.4, 1.9))
            p.append(f'<circle cx="{x:.0f}" cy="{y:.0f}" r="{r}" fill="{t["glow"]}" class="tw" '
                     f'style="animation-delay:-{rnd.uniform(0, 4):.1f}s"/>')
    if not orb:
        return ''.join(p)
    ox, oy, r = orb
    p.append(f'<circle cx="{ox}" cy="{oy}" r="{r * 1.7:.0f}" fill="{t["orb"]}" opacity=".16" class="pulse"/>'
             f'<circle cx="{ox}" cy="{oy}" r="{r}" fill="{t["orb"]}"/>')
    if theme == 'dark':   # a crescent: the sky colour bites the moon
        p.append(f'<circle cx="{ox + r * .42:.0f}" cy="{oy - r * .22:.0f}" r="{r * .86:.0f}" fill="{t["sky0"]}"/>')
    return ''.join(p)


def cloud(x, y, k, t, cls='drift'):
    return (f'<g class="{cls}"><g transform="translate({x} {y}) scale({k})" fill="{t["cloud"]}" stroke="{t["cloudline"]}" '
            f'stroke-width="2"><ellipse cx="-58" cy="14" rx="46" ry="30"/><ellipse cx="56" cy="16" rx="52" ry="30"/>'
            f'<ellipse cx="-8" cy="-12" rx="56" ry="42"/><rect x="-96" y="16" width="196" height="30" rx="15" stroke="none"/>'
            f'<path d="M-90 46H96" /></g></g>')


def house(x, y, w, hgt, t, delay):
    """A cottage standing on (x, y): walls, roof and one window that glows."""
    return (f'<rect x="{x - w / 2}" y="{y - hgt}" width="{w}" height="{hgt}" fill="{t["wall"]}" stroke="{t["line"]}"/>'
            f'<path d="M{x - w / 2 - 7} {y - hgt}L{x} {y - hgt - w * .5:.0f}L{x + w / 2 + 7} {y - hgt}Z" fill="{t["roof"]}"/>'
            f'<rect x="{x - 8}" y="{y - hgt + 12}" width="16" height="16" rx="2" fill="{t["lit"]}" class="tw" '
            f'style="animation-delay:-{delay}s"/>')


# ------------------------------------------------------------------- scenes
def voyage(t, theme, h):
    """Chapter 1: the whole system as a landscape. Cloud -> Ark on its hill -> the village."""
    rnd = random.Random(11)
    p = [sky(t, h, rnd, theme, (1068, 96, 30)),
         f'<g clip-path="url(#page)">',
         f'<path d="M0 372C150 322 300 346 430 366S700 300 860 346S1100 330 1200 356V{h}H0Z" fill="{t["far"]}"/>',
         f'<path d="M250 {h}C380 400 500 352 600 352S820 400 950 {h}Z" fill="{t["near"]}"/>',
         f'<path d="M0 470C220 440 420 478 640 462S1010 430 1200 452V{h}H0Z" fill="{t["ground"]}"/>']
    # the road from the Ark down to the village, with lights travelling along it
    road = 'M700 372C790 400 820 452 930 452'
    p.append(f'<path d="{road}" fill="none" stroke="{t["cream"]}" stroke-width="9" stroke-linecap="round" opacity=".5"/>'
             f'<path d="{road}" class="ld"/>')
    for k in range(3):
        p.append(f'<circle r="5" fill="{t["lit"]}" class="go" style="offset-path:path(\'{road}\');'
                 f'animation-duration:5s;animation-delay:{k * 1.6:.1f}s"/>')
    # the village
    for i, (x, w, hg) in enumerate(((952, 54, 44), (1024, 64, 58), (1102, 52, 40))):
        p.append(house(x, 462, w, hg, t, i * 1.3))
    p.append(f'<path d="M1160 470V428M1140 430H1182l8 7-8 7h-42Z" fill="{t["cream"]}" stroke="{t["line"]}" stroke-width="1.5"/>')
    p.append(text(1026, 348, 'ch h m', 'Your network') + text(1026, 500, 'lb h m', 'The web UI, in any browser')
             + text(1026, 522, 'cp h m', 'and plain pages on a file share'))
    p.append(text(812, 388, 'it h', 'no internet needed', ' transform="rotate(24 812 388)"'))
    # the Ark on the hill
    p.append(f'<path d="M462 300H738C730 334 700 356 660 356H540C500 356 470 334 462 300Z" fill="{t["wood"]}" '
             f'stroke="{t["wood2"]}" stroke-width="3"/>'
             f'<path d="M474 316H726M492 334H708" stroke="{t["wood2"]}" stroke-width="2" fill="none" opacity=".7"/>'
             f'<rect x="540" y="246" width="120" height="54" fill="{t["cream"]}" stroke="{t["wood2"]}" stroke-width="2.5"/>'
             f'<path d="M526 248L600 208L674 248Z" fill="{t["roof"]}" stroke="{t["wood2"]}" stroke-width="2.5"/>'
             f'<rect x="556" y="262" width="22" height="22" rx="3" fill="{t["lit"]}" class="tw"/>'
             f'<rect x="622" y="262" width="22" height="22" rx="3" fill="{t["lit"]}" class="tw" style="animation-delay:-2s"/>'
             f'<path d="M592 300v-30a8 8 0 0 1 16 0v30Z" fill="{t["wood2"]}"/>')
    p.append(f'<circle cx="600" cy="327" r="17" fill="{t["halo"]}" stroke="{t["wood2"]}" stroke-width="3"/>'
             + icon('disk', 600, 327, .5, t['lit'], ' class="spin"'))
    p.append(f'<path d="M704 300V214" stroke="{t["wood2"]}" stroke-width="4" stroke-linecap="round"/>'
             f'<circle cx="704" cy="204" r="24" fill="{t["glow"]}" opacity=".3" class="pulse"/>'
             f'<circle cx="704" cy="204" r="8" fill="{t["glow"]}" stroke="{t["wood2"]}" stroke-width="2"/>')
    p.append(f'<path d="M446 290L536 278" class="ld"/><path d="M716 198L762 184" class="ld"/>')
    p.append(text(440, 290, 'lb h e', 'The Librarian') + text(440, 309, 'cp h e', 'picks what fits')
             + text(768, 180, 'lb h', 'The loop') + text(768, 199, 'cp h', 'mends it every 30 minutes')
             + text(600, 384, 'lb h m', 'One disk holds it all'))
    # the internet: a cloud that rains books, models and apps into the Ark
    arcs = ('M286 158C380 56 520 88 596 204', 'M292 176C400 108 500 128 572 222', 'M282 194C380 168 480 178 548 240')
    for d in arcs:
        p.append(f'<path d="{d}" class="ld" opacity=".8"/>')
    for i, (d, ic) in enumerate(zip(arcs, ('book', 'brain', 'cube'))):
        for k in range(2):
            p.append(f'<g class="go" style="offset-path:path(\'{d}\');animation-delay:{i * 1.1 + k * 4.5:.1f}s">'
                     f'<circle r="13" fill="{t["halo"]}" stroke="{ACCENTS[i]}" stroke-width="2"/>'
                     + icon(ic, 0, 0, .42, ACCENTS[i]) + '</g>')
    p.append(cloud(196, 160, 1.0, t))
    p.append(f'<g class="drift">' + text(190, 162, 'lb m', 'The internet') + text(190, 182, 'cp m', 'while it lasts') + '</g>')
    for i, (ic, s) in enumerate((('book', 'Wikipedia and more'), ('brain', 'AI models'), ('cube', 'Apps and installers'))):
        y = 292 + i * 27
        p.append(icon(ic, 64, y - 5, .42, ACCENTS[i]) + text(84, y, 'cp h', s))
    for x in (40, 150, 300, 420, 560, 760, 880, 1150):
        p.append(f'<path d="M{x} {h - 22}q4-14 0-22M{x + 7} {h - 22}q7-10 9-18M{x - 7} {h - 22}q-7-10-9-18" '
                 f'stroke="{t["near"]}" stroke-width="2.5" fill="none" stroke-linecap="round"/>')
    p.append('</g>')
    return ''.join(p)


HOLD = (  # bottom-up: (top y, bottom y, accent index, icons, label, caption)
    (466, 524, 4, ('leaf', 'flask', 'book'), '1  Grid-down essentials', 'water, medicine, pocket Wikipedia, tiny assistant'),
    (396, 466, 0, ('cube', 'wrench', 'terminal', 'cube'), '2  Apps and tools', 'mirrored next, each within a share of the space'),
    (290, 396, 2, ('book', 'map', 'globe', 'book', 'tree'), '3  The library', "Wikipedia, Lastbook's books and maps, installers"),
    (226, 290, 3, ('brain', 'chip', 'brain', 'spark', 'brain'), '4  AI models', 'after the whole library is planned'),
)


def hold(t, theme, h):
    """Chapter 2: the disk as a ship's hold seen in cutaway, filling in strata from the keel up."""
    rnd = random.Random(23)
    hull = 'M360 168H840C840 384 760 524 600 524C440 524 360 384 360 168Z'
    p = [sky(t, h, rnd, theme, (1112, 84, 26), stars=30, horizon=.45),
         f'<defs><clipPath id="hull"><path d="{hull}"/></clipPath></defs><g clip-path="url(#page)">']
    # the sea behind the ship, and the quay the crane stands on
    wave = ''.join(f'q20-12 40 0t40 0' for _ in range(17))
    p.append(f'<rect y="330" width="{W}" height="{h - 330}" fill="{t["water"]}"/>'
             f'<path d="M-80 330{wave}V352H-80Z" fill="{t["water"]}" class="wave"/>'
             f'<path d="M-80 380{wave}" fill="none" stroke="{t["water2"]}" stroke-width="3" class="wave" style="animation-duration:11s"/>'
             f'<path d="M-80 452{wave}" fill="none" stroke="{t["water2"]}" stroke-width="3" class="wave" style="animation-duration:9s"/>')
    p.append(f'<rect x="900" y="316" width="320" height="{h - 316}" fill="{t["wall"]}" stroke="{t["line"]}" stroke-width="2"/>'
             f'<path d="M900 350H1200M900 392H1200M960 316V350M1060 350V392M1140 316V350" stroke="{t["wall2"]}" stroke-width="2"/>')
    # the hold
    p.append(f'<path d="{hull}" fill="{t["halo"]}"/><g clip-path="url(#hull)">')
    for i, (y0, y1, ai, icons, _, _) in enumerate(HOLD):
        a = ACCENTS[ai]
        g = [f'<rect x="360" y="{y0}" width="480" height="{y1 - y0}" fill="{a}" opacity=".3"/>'
             f'<path d="M360 {y0}H840" stroke="{a}" stroke-width="2.5"/>']
        span = (70, 150, 195, 210)[i]
        for k, ic in enumerate(icons):
            x = 600 - span + (2 * span) * (k + .5) / len(icons)
            g.append(icon(ic, x, (y0 + y1) / 2 + 2, .58, a))
        p.append(f'<g class="rise" style="animation-delay:{.3 + i * .9:.1f}s">{"".join(g)}</g>')
    p.append(f'<path d="M360 226H840" stroke="{t["ink"]}" stroke-width="2" stroke-dasharray="7 6" opacity=".7"/></g>')
    p.append(f'<path d="{hull}" fill="none" stroke="{t["wood2"]}" stroke-width="7"/>'
             f'<path d="M344 168H856" stroke="{t["wood"]}" stroke-width="12" stroke-linecap="round"/>')
    p.append(text(600, 204, 'it m', 'kept free, always'))
    # the labels, with leaders into each layer
    for (y0, y1, ai, _, label, cap), tx in zip(HOLD, (468, 410, 380, 372)):
        yc = (y0 + y1) / 2
        p.append(f'<path d="M332 {yc}H{tx}" class="ld"/><circle cx="{tx}" cy="{yc}" r="4" fill="{ACCENTS[ai]}"/>')
        p.append(text(324, yc - 2, 'lb h e', label) + text(324, yc + 16, 'xs h e', cap))
    p.append(f'<path d="M332 198H372" class="ld"/>' + text(324, 196, 'lb h e', 'The reserve')
             + text(324, 214, 'xs h e', 'by default 2% of the disk or 50 GB, whichever is larger'))
    # the crane lowers the next crate in
    p.append(f'<path d="M940 316V96M940 104H690M940 150L870 104M920 316h40" fill="none" stroke="{t["wood2"]}" '
             f'stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/>')
    p.append(f'<defs><clipPath id="rope"><rect x="680" y="104" width="80" height="140"/></clipPath></defs>'
             f'<g clip-path="url(#rope)"><g class="bob"><path d="M720 50V118" stroke="{t["ink"]}" stroke-width="2"/>'
             f'<rect x="699" y="118" width="42" height="34" rx="3" fill="{t["wood"]}" stroke="{t["wood2"]}" stroke-width="2.5"/>'
             f'<path d="M699 118l42 34M741 118l-42 34" stroke="{t["wood2"]}" stroke-width="2"/></g></g>')
    p.append(text(966, 190, 'lb h', 'The Librarian lowers in') + text(966, 211, 'cp h', 'one of each kind first, then')
             + text(966, 229, 'cp h', 'the most value per byte'))
    p.append(text(1050, 440, 'sm m', 'Ask for something specific') + text(1050, 459, 'xs m', 'and, if it needs room, the least')
             + text(1050, 475, 'xs m', 'valuable unpinned item is put ashore'))
    p.append(icon('cube', 1050, 500, .5, t['muted']))
    p.append('</g>')
    return ''.join(p)


WATCH = (   # (icon, label, caption): the loop's round, in order
    ('disk', 'Disk check', 'mounted, writable'), ('wrench', 'Repair layout', 'folders, symlinks'),
    ('globe', 'Keep it up', 'server, apps, network'), ('ark', 'Copy itself', 'for new nodes'),
    ('map', 'Refresh', 'live catalogs'), ('magnifier', 'Fix dead links', 'tool, installer URLs'),
    ('check', 'Check files', 'sizes, re-fetch short'), ('cube', 'Update apps', 'tools, dev stack'),
    ('play', 'Top up', 'essentials, library, models'), ('flask', 'Does it run?', 'tools, LLM, API, UI'),
    ('shield', 'Safety sweep', 'new uploads'), ('eye', 'Report', 'Health page, events'),
)


def watch(t, theme, h):
    """Chapter 3: the loop as a night watch walking the wall, lighting each tower as it checks it."""
    rnd = random.Random(37)
    top, x0, step = 322, 97, 91.5
    p = [sky(t, h, rnd, theme, (1090, 92, 28), stars=60, horizon=.5), f'<g clip-path="url(#page)">',
         f'<path d="M0 330C200 300 420 318 640 306S1010 292 1200 312V{h}H0Z" fill="{t["far"]}"/>',
         f'<rect y="392" width="{W}" height="{h - 392}" fill="{t["ground"]}"/>']
    p.append(text(1028, 90, 'lb h e', 'Every 30 minutes,') + text(1028, 109, 'cp h e', 'and after every reboot'))
    teeth = ''.join(f'M{x} {top}v-12h20v12' for x in range(46, 1150, 40))
    p.append(f'<rect x="36" y="{top}" width="1128" height="72" fill="{t["wall"]}" stroke="{t["line"]}" stroke-width="2"/>'
             f'<path d="{teeth}" fill="{t["wall"]}" stroke="{t["line"]}" stroke-width="2"/>'
             f'<path d="M36 346H1164M36 370H1164" stroke="{t["wall2"]}" stroke-width="2"/>')
    walk = f'M40 {top - 14}H1160'
    for i, (ic, label, cap) in enumerate(WATCH):
        x = x0 + i * step
        hgt = (64, 92, 76)[i % 3]
        a = ACCENTS[i % len(ACCENTS)]
        y = top - hgt
        cap_shape = (f'<path d="M{x - 33} {y}L{x} {y - 34}L{x + 33} {y}Z" fill="{t["roof"]}"/>' if i % 2 == 0 else
                     f'<path d="M{x - 30} {y}v-12h14v12h9v-12h14v12h9v-12h14v12Z" fill="{t["wall2"]}" stroke="{t["line"]}" stroke-width="1.5"/>')
        delay = (x - 40) / 1120 * 24 - .8
        p.append(f'<rect x="{x - 27}" y="{y}" width="54" height="{hgt + 72}" fill="{t["wall2"]}" stroke="{t["line"]}" stroke-width="2"/>'
                 + cap_shape +
                 f'<path d="M{x - 9} {y + 38}v-16a9 9 0 0 1 18 0v16Z" fill="{t["lit"]}" class="win" style="animation-delay:{delay:.2f}s"/>'
                 + icon(ic, x, top + 40, .52, a))
        ly = 424 if i % 2 == 0 else 474
        p.append(f'<path d="M{x} 396V{ly - 14}" class="ld"/>' + text(x, ly, 'sm m', label) + text(x, ly + 15, 'xs m', cap))
    # the watch: a cloaked figure with a lantern, walking the wall
    p.append(f'<g class="go" style="offset-path:path(\'{walk}\');animation-duration:24s"><g transform="scale(1.45)">'
             f'<circle cx="13" cy="-12" r="26" fill="{t["glow"]}" opacity=".28"/>'
             f'<path d="M-9 14L0-12L9 14Z" fill="{t["roof"]}"/><circle cy="-17" r="6" fill="{t["cream"]}"/>'
             f'<path d="M4-6L13-12M13-28V8" stroke="{t["ink"]}" stroke-width="2" stroke-linecap="round"/>'
             f'<circle cx="13" cy="-12" r="5" fill="{t["glow"]}" stroke="{t["ink"]}" stroke-width="1"/></g></g>')
    p.append('</g>')
    return ''.join(p)


def laptop(x, y, w, t, screen=''):
    """A laptop whose screen's top-left is (x, y); screen content is drawn in screen coordinates."""
    hgt = w * .62
    return (f'<rect x="{x - 5}" y="{y - 5}" width="{w + 10}" height="{hgt + 10}" rx="7" fill="{t["ink"]}"/>'
            f'<rect x="{x}" y="{y}" width="{w}" height="{hgt:.0f}" rx="3" fill="{t["halo"]}"/>'
            f'<g transform="translate({x} {y})">{screen}</g>'
            f'<path d="M{x - 22} {y + hgt + 5:.0f}h{w + 44}l-8 11h-{w + 28}Z" fill="{t["ink"]}"/>')


def book(t, theme, h):
    """Chapter 4: two ways in, as the two facing pages of an open book."""
    rnd = random.Random(41)
    p = [sky(t, h, rnd, theme, None, stars=0), '<g clip-path="url(#page)">']
    # the book: cover, two pages, the gutter and a ribbon
    p.append(f'<rect x="52" y="112" width="1096" height="424" rx="14" fill="{t["wood2"]}"/>'
             f'<path d="M70 124C240 108 470 112 600 134V522C470 500 240 496 70 512Z" fill="{t["wall"]}" stroke="{t["line"]}" stroke-width="1.5"/>'
             f'<path d="M1130 124C960 108 730 112 600 134V522C730 500 960 496 1130 512Z" fill="{t["wall"]}" stroke="{t["line"]}" stroke-width="1.5"/>'
             f'<path d="M600 134V522" stroke="{t["line"]}" stroke-width="3" opacity=".6"/>'
             f'<path d="M560 130C580 132 590 134 600 138V522C590 512 580 508 560 506Z" fill="{t["wall2"]}" opacity=".7"/>'
             f'<path d="M640 130C620 132 610 134 600 138V522C610 512 620 508 640 506Z" fill="{t["wall2"]}" opacity=".7"/>'
             f'<path d="M593 132v414l7-9 7 9V132Z" fill="{t["roof"]}"/>')
    # left page: plain pages on a file share
    p.append(text(112, 176, 'ch', 'The side door') + text(112, 204, 'it', 'Plain pages, on any file share', ' style="font-size:21px"'))
    arc = 'M186 300C240 224 330 224 392 270'
    p.append(icon('disk', 160, 306, 1.5, ACCENTS[5]) + f'<path d="{arc}" class="ld"/>')
    for k in range(3):
        p.append(f'<g class="go" style="offset-path:path(\'{arc}\');animation-duration:6s;animation-delay:{k * 2:.0f}s">'
                 f'<path d="M-9-12h13l5 5v19h-18Z" fill="{t["cream"]}" stroke="{t["line"]}" stroke-width="1.5"/>'
                 f'<path d="M-5-3h10M-5 2h10M-5 7h6" stroke="{t["line"]}" stroke-width="1.5"/></g>')
    rows = ''.join(f'<rect x="12" y="{14 + i * 19}" width="12" height="12" rx="2" fill="{ACCENTS[i]}"/>'
                   f'<rect x="32" y="{17 + i * 19}" width="{(86, 64, 96, 52)[i]}" height="6" rx="3" fill="{t["muted"]}"/>' for i in range(4))
    p.append(laptop(372, 244, 150, t, rows))
    p.append(f'<path d="M334 330h30v14h-30Z" fill="{t["muted"]}"/><path d="M318 326h18v22h-18Z" fill="{t["roof"]}"/>')
    p.append(text(160, 362, 'sm m', 'The data disk') + text(440, 386, 'sm m', 'Any device: a share or a USB stick'))
    for i, s in enumerate(('The Librarian writes plain HTML pages onto the disk.',
                           'Open them from SMB, NFS or USB. No server needed.',
                           'Read-only: browse the catalog and copy what you need.')):
        p.append(text(112, 428 + i * 22, 'cp', s))
    # right page: the live web server
    p.append(text(650, 176, 'ch', 'The front door') + text(650, 204, 'it', 'The live web UI, on your network', ' style="font-size:21px"'))
    p.append(icon('ark', 716, 300, 1.7, ACCENTS[0]))
    for k in range(3):
        r = 40 + k * 16
        p.append(f'<path d="M{716 + r * .707:.0f} {296 - r * .707:.0f}A{r} {r} 0 0 1 {716 + r * .707:.0f} {296 + r * .707:.0f}" fill="none" '
                 f'stroke="{ACCENTS[0]}" stroke-width="3" stroke-linecap="round" class="ring" style="animation-delay:{k * .4:.1f}s"/>')
    ui = (''.join(f'<circle cx="{16 + i * 14}" cy="12" r="4" fill="{t["muted"]}"/>' for i in range(4))
          + f'<rect x="10" y="24" width="52" height="42" rx="4" fill="{ACCENTS[2]}" opacity=".5"/>'
            f'<rect x="68" y="24" width="52" height="42" rx="4" fill="{ACCENTS[3]}" opacity=".5"/>'
            f'<rect x="74" y="52" width="40" height="9" rx="4" fill="{t["lit"]}" class="tw"/>')
    p.append(f'<rect x="866" y="244" width="50" height="92" rx="8" fill="{t["ink"]}"/><rect x="871" y="252" width="40" height="72" rx="3" fill="{t["halo"]}"/>'
             f'<rect x="877" y="260" width="28" height="22" rx="3" fill="{ACCENTS[1]}" opacity=".5"/>'
             f'<rect x="877" y="290" width="28" height="9" rx="4" fill="{t["lit"]}" class="tw" style="animation-delay:-2s"/>')
    p.append(laptop(950, 250, 130, t, ui))
    p.append(text(716, 386, 'sm m', 'The Ark, switched on') + text(970, 386, 'sm m', 'Phones and laptops nearby'))
    for i, s in enumerate(('The web server shows the whole library in a browser.',
                           'Request more, ask the assistant; chat and mail if switched on.',
                           'Open to your LAN and tailnet, never to the internet.')):
        p.append(text(650, 428 + i * 22, 'cp', s))
    p.append('</g>')
    p.append(text(1144, 82, 'it h e', 'Both work with no internet at all.'))
    return ''.join(p)


STRIP = (  # (narration, title, lines, accent)
    ('On any device nearby', 'You tap Request', ('one tap, on something', 'the Ark does not have yet'), 2),
    ('The web server checks first', 'Three questions', ('on the LAN or tailnet?', 'within the rate limit?', 'allowed by the Use Mode?'), 1),
    ('The Librarian takes the job', 'Pinned, then fitted', ('pinned: never evicted', "room is made only if it won't fit"), 0),
    ('Watch it on the Activity page', 'It lands', ('resumable, size-checked', 'the loop keeps it there'), 5),
)


def strip(t, theme, h):
    """Chapter 5: one request, told as a four-panel comic strip."""
    rnd = random.Random(53)
    p = [sky(t, h, rnd, theme, None, stars=0), '<g clip-path="url(#page)">']
    pw, ph, top = 262, 392, 124
    for i, (nar, title, lines, ai) in enumerate(STRIP):
        x = 44 + i * (pw + 21.3)
        a = ACCENTS[ai]
        cx = x + pw / 2
        g = [f'<rect x="{x:.0f}" y="{top}" width="{pw}" height="{ph}" rx="6" fill="{t["wall"]}" stroke="{t["ink"]}" stroke-width="3.5"/>',
             f'<rect x="{x + 12:.0f}" y="{top - 12}" width="{pw - 60}" height="30" rx="3" fill="{t["cream"]}" stroke="{t["ink"]}" stroke-width="2"/>',
             f'<text x="{x + 22:.0f}" y="{top + 8}" class="sm" style="fill:#2a1a04">{esc(nar)}</text>',
             f'<circle cx="{x + pw - 22:.0f}" cy="{top + 4}" r="17" fill="{a}" stroke="{t["ink"]}" stroke-width="2.5"/>',
             f'<text x="{x + pw - 22:.0f}" y="{top + 10}" class="lb m" style="fill:#fff">{i + 1}</text>']
        py = top + 150
        if i == 0:    # a phone with a Request button, and the tap
            g.append(f'<rect x="{cx - 48:.0f}" y="{py - 96}" width="96" height="176" rx="14" fill="{t["ink"]}"/>'
                     f'<rect x="{cx - 40:.0f}" y="{py - 82}" width="80" height="148" rx="5" fill="{t["halo"]}"/>'
                     + icon('book', cx, py - 44, .9, a) +
                     f'<rect x="{cx - 30:.0f}" y="{py - 12}" width="60" height="7" rx="3" fill="{t["muted"]}"/>'
                     f'<rect x="{cx - 30:.0f}" y="{py + 2}" width="42" height="7" rx="3" fill="{t["muted"]}"/>'
                     f'<rect x="{cx - 32:.0f}" y="{py + 26}" width="64" height="24" rx="12" fill="{t["lit"]}"/>'
                     f'<text x="{cx:.0f}" y="{py + 43}" class="sm m" style="fill:#2a1a04">Request</text>'
                     f'<circle cx="{cx + 22:.0f}" cy="{py + 44}" r="15" fill="none" stroke="{a}" stroke-width="3" class="pulse"/>')
        elif i == 1:  # the gate: a shield and three ticks
            g.append(icon('shield', cx, py - 40, 2.3, a))
            for k in range(3):
                g.append(f'<g class="tw" style="animation-delay:-{k * 1.3:.1f}s">' + icon('check', cx - 44 + k * 44, py + 52, .7, a) + '</g>')
        elif i == 2:  # a crate with a pin through its tag, on a shelf with a gap closing
            g.append(f'<path d="M{x + 30:.0f} {py + 62}H{x + pw - 30:.0f}" stroke="{t["ink"]}" stroke-width="5" stroke-linecap="round"/>'
                     f'<rect x="{cx - 96:.0f}" y="{py + 6}" width="44" height="54" rx="3" fill="{t["wall2"]}" stroke="{t["line"]}" stroke-width="2"/>'
                     f'<rect x="{cx + 52:.0f}" y="{py - 4}" width="44" height="64" rx="3" fill="{t["wall2"]}" stroke="{t["line"]}" stroke-width="2"/>'
                     f'<rect x="{cx - 40:.0f}" y="{py - 20}" width="80" height="80" rx="4" fill="{t["wood"]}" stroke="{t["wood2"]}" stroke-width="3"/>'
                     f'<path d="M{cx - 40:.0f} {py - 20}l80 80M{cx + 40:.0f} {py - 20}l-80 80" stroke="{t["wood2"]}" stroke-width="2.5"/>'
                     f'<g class="sway"><path d="M{cx:.0f} {py - 78}v52" stroke="{t["ink"]}" stroke-width="3" stroke-linecap="round"/>'
                     f'<circle cx="{cx:.0f}" cy="{py - 84}" r="13" fill="{t["roof"]}" stroke="{t["ink"]}" stroke-width="2.5"/></g>')
        else:         # the download bar, then the book on its shelf
            g.append(icon('book', cx, py - 44, 1.9, a) +
                     f'<rect x="{cx - 92:.0f}" y="{py + 26}" width="184" height="20" rx="10" fill="{t["halo"]}" stroke="{t["ink"]}" stroke-width="2.5"/>'
                     f'<rect x="{cx - 88:.0f}" y="{py + 30}" width="176" height="12" rx="6" fill="{a}" class="bar"/>')
        g.append(text(cx, top + 266, 'it m', title, ' style="font-size:20px"'))
        for k, s in enumerate(lines):
            g.append(text(cx, top + 296 + k * 21, 'cp m', s))
        tilt = (-1.2, .9, -.7, 1.1)[i]
        p.append(f'<g transform="rotate({tilt} {cx:.0f} {top + ph / 2})"><g class="pop" style="animation-delay:{.2 + i * .5:.1f}s">{"".join(g)}</g></g>')
    p.append('</g>')
    return ''.join(p)


def island(t, theme, h):
    """Chapter 6: who can do what, as a map. The keep, the walled land, and the sea outside."""
    rnd = random.Random(67)
    cx, cy = 600, 326
    wave = ''.join('q20-10 40 0t40 0' for _ in range(17))
    p = [sky(t, h, rnd, theme, None, stars=0), '<g clip-path="url(#page)">',
         f'<rect width="{W}" height="{h}" fill="{t["water"]}"/>']
    for y, d in ((150, 9), (250, 12), (372, 8), (470, 11), (556, 10)):
        p.append(f'<path d="M-80 {y}{wave}" fill="none" stroke="{t["water2"]}" stroke-width="3" class="wave" style="animation-duration:{d}s"/>')
    # ships from the internet come near, find no way in, and sail off
    for k, d in enumerate(('M-20 190C200 190 250 250 230 330S120 470 -30 500', 'M1220 170C1010 190 950 250 968 330S1080 470 1230 520')):
        for j in range(2):
            p.append(f'<g class="go" style="offset-path:path(\'{d}\');animation-duration:16s;animation-delay:{k * 3 + j * 8}s">'
                     f'<path d="M-15 6h30l-6 9h-18Z" fill="{t["wood2"]}"/><path d="M0 4V-18l13 18Z" fill="{t["cream"]}" stroke="{t["line"]}"/></g>')
    # the land inside the wall, and the keep
    p.append(f'<ellipse cx="{cx}" cy="{cy}" rx="344" ry="226" fill="{t["cream"]}" opacity=".5"/>'
             f'<ellipse cx="{cx}" cy="{cy}" rx="330" ry="214" fill="{t["near"]}" stroke="{t["wall2"]}" stroke-width="12"/>'
             f'<ellipse cx="{cx}" cy="{cy}" rx="330" ry="214" fill="none" stroke="{t["line"]}" stroke-width="2" stroke-dasharray="14 8"/>')
    p.append(f'<ellipse cx="{cx}" cy="{cy}" rx="128" ry="92" fill="{t["wall"]}" stroke="{t["line"]}" stroke-width="3"/>'
             f'<ellipse cx="{cx}" cy="{cy}" rx="150" ry="110" fill="none" stroke="{t["lit"]}" stroke-width="2.5" opacity=".7" class="pulse"/>'
             + icon('ark', cx, cy - 34, 1.25, ACCENTS[0])
             + text(cx, cy + 14, 'lb m', 'The box itself') + text(cx, cy + 33, 'cp m', 'always the Admin'))
    # the keep's gate, where a passcode lets the network in as Admin
    p.append(f'<path d="M{cx - 16} {cy + 100}v-18a16 16 0 0 1 32 0v18Z" fill="{t["wood2"]}" stroke="{t["line"]}" stroke-width="2"/>'
             + icon('key', cx, cy + 128, .6, ACCENTS[6]) + text(cx, cy + 158, 'sm h m', 'In with the admin passcode')
             + text(cx, cy + 174, 'xs h m', 'settings, repair, moderation'))
    p.append(text(cx, cy - 150, 'ch h m', 'Your network') + text(cx, cy - 130, 'cp h m', 'the LAN and your tailnet'))
    for x, ic, a, l1, l2 in ((372, 'book', 2, 'Browse and read', 'the library, if the mode allows'), (836, 'play', 1, 'Request more', 'one tap, if the mode allows')):
        p.append(icon(ic, x, cy - 30, 1.0, ACCENTS[a]) + text(x, cy + 8, 'sm h m', l1) + text(x, cy + 25, 'xs h m', l2))
    for i, (x, y, dl) in enumerate(((318, cy + 104, 0), (452, cy + 150, 1.5), (760, cy + 152, .7), (884, cy + 104, 2.2))):
        p.append(house(x, y, 40, 32, t, dl))
    # the sea, and the rule of the house
    p.append(text(120, 290, 'ch h m', 'The internet') + text(120, 311, 'lb h m', 'Refused') + text(120, 330, 'cp h m', 'no library, no changes'))
    p.append(f'<rect x="968" y="90" width="196" height="92" rx="8" fill="{t["wall"]}" stroke="{t["line"]}" stroke-width="2"/>'
             + text(1066, 114, 'ch m', 'Use Mode') + text(1066, 138, 'sm m', 'Open · Passworded · Accounts')
             + text(1066, 157, 'xs m', 'the Admin chooses who gets in;') + text(1066, 172, 'xs m', 'a new box starts Open'))
    p.append('</g>')
    return ''.join(p)


def smooth(pts):
    """A smooth path through the points (Catmull-Rom, as cubic Béziers)."""
    d = [f'M{pts[0][0]} {pts[0][1]}']
    for i in range(len(pts) - 1):
        p0, p1, p2, p3 = pts[max(i - 1, 0)], pts[i], pts[i + 1], pts[min(i + 2, len(pts) - 1)]
        d.append(f'C{p1[0] + (p2[0] - p0[0]) / 6:.0f} {p1[1] + (p2[1] - p0[1]) / 6:.0f} '
                 f'{p2[0] - (p3[0] - p1[0]) / 6:.0f} {p2[1] - (p3[1] - p1[1]) / 6:.0f} {p2[0]} {p2[1]}')
    return ''.join(d)


TRAIL = (  # (x, y, icon, label, caption): the setup screens, in order (_setupSteps in web-ui/index.html)
    (110, 440, 'house', 'Welcome', 'in any browser'), (252, 352, 'key', 'Setup code', 'shown on the box'),
    (392, 250, 'board', 'Name it', 'a name for the box'), (540, 304, 'lock', 'Admin passcode', 'you can skip it'),
    (672, 420, 'wifi', 'Who can use it', 'open, or signed in'), (822, 396, 'leaf', 'Focus', 'survival, AI, tools…'),
    (944, 286, 'check', 'Ready to go', 'review, then Set up'), (1086, 212, 'paste', 'All set', 'save the recovery card'),
)


def trail(t, theme, h):
    """Chapter 7: setting up a new box, as a trail of stepping stones across the hills."""
    rnd = random.Random(71)
    p = [sky(t, h, rnd, theme, (160, 150, 24), stars=36, horizon=.3), '<g clip-path="url(#page)">',
         f'<path d="M0 300C180 210 330 170 520 230S860 120 1200 150V{h}H0Z" fill="{t["far"]}"/>',
         f'<path d="M0 420C240 330 420 470 660 400S1000 300 1200 330V{h}H0Z" fill="{t["near"]}"/>',
         f'<path d="M0 520C300 480 560 540 820 500S1080 470 1200 480V{h}H0Z" fill="{t["ground"]}"/>']
    for x, y, k in ((60, 300, .9), (330, 420, 1.1), (470, 170, .8), (760, 250, 1), (890, 480, 1.2), (1150, 330, .9), (610, 500, 1)):
        p.append(icon('tree', x, y, k, t['ground'] if y < 320 else t['far']))
    d = smooth([(x, y) for x, y, *_ in TRAIL])
    p.append(f'<path d="{d}" fill="none" stroke="{t["cream"]}" stroke-width="16" stroke-linecap="round" opacity=".75"/>'
             f'<path d="{d}" fill="none" stroke="{t["line"]}" stroke-width="2.5" stroke-dasharray="3 9" stroke-linecap="round"/>')
    for i, (x, y, ic, label, cap) in enumerate(TRAIL):
        a = ACCENTS[i % len(ACCENTS)]
        p.append(f'<g class="pop" style="animation-delay:{.2 + i * .25:.2f}s"><ellipse cx="{x}" cy="{y + 6}" rx="34" ry="12" fill="#000" opacity=".18"/>'
                 f'<circle cx="{x}" cy="{y}" r="30" fill="{t["wall"]}" stroke="{a}" stroke-width="4"/>' + icon(ic, x, y, .78, a) +
                 f'<circle cx="{x - 26}" cy="{y - 24}" r="11" fill="{a}"/><text x="{x - 26}" y="{y - 20}" class="sm m" style="fill:#fff">{i + 1}</text></g>')
        ly = y + 54 if i != 2 else y - 58
        p.append(text(x, ly, 'lb h m', label) + text(x, ly + 18, 'cp h m', cap))
    fx, fy = TRAIL[-1][0], TRAIL[-1][1]
    p.append(f'<path d="M{fx + 34} {fy + 4}V{fy - 62}" stroke="{t["ink"]}" stroke-width="3" stroke-linecap="round"/>'
             f'<path d="M{fx + 35} {fy - 62}l34 11-34 11Z" fill="{t["roof"]}" class="sway"/>')
    p.append(f'<g class="go" style="offset-path:path(\'{d}\');animation-duration:18s">'
             f'<circle r="11" fill="{t["lit"]}" stroke="{t["ink"]}" stroke-width="2.5"/><circle r="22" fill="{t["glow"]}" opacity=".3"/></g>')
    p.append(text(1144, 520, 'it h e', 'The first fill starts at the flag. Install the loop to keep it filling.'))
    p.append('</g>')
    return ''.join(p)


NOTES = (  # (icon, title, line 1, line 2, accent, tilt)
    ('chat', 'Chat', 'rooms in the browser', 'IRC underneath', 2, -3), ('mail', 'Mail', 'webmail on the box', 'the Admin adds logins', 0, 2),
    ('board', 'Boards', 'a forum for the', 'whole network', 3, -1.5), ('paste', 'File drop', 'share a note or', 'a file by link', 5, 2.5),
    ('terminal', 'Git forge', 'host your code', 'with Gitea', 1, -2),
)


def cork(t, theme, h):
    """Chapter 8: the community services, as notes pinned to the village noticeboard."""
    rnd = random.Random(83)
    ink = '#2a1a04'
    p = [sky(t, h, rnd, theme, None, stars=0), '<g clip-path="url(#page)">',
         f'<rect x="52" y="108" width="1096" height="428" rx="10" fill="{t["wood2"]}"/>',
         f'<rect x="68" y="124" width="1064" height="396" rx="4" fill="{t["wood"]}"/>']
    for _ in range(90):   # cork speckle
        p.append(f'<circle cx="{rnd.uniform(76, 1124):.0f}" cy="{rnd.uniform(132, 512):.0f}" r="{rnd.choice((1.5, 2, 3))}" fill="{t["wood2"]}" opacity=".45"/>')
    for i, (ic, title, l1, l2, ai, tilt) in enumerate(NOTES):
        x, y, a = 96 + i * 206, 150 + (i % 2) * 10, ACCENTS[ai]
        cx = x + 90
        p.append(f'<g transform="rotate({tilt} {cx} {y})"><g class="sway" style="animation-delay:-{i * 1.1:.1f}s;animation-duration:{6 + i}s">'
                 f'<rect x="{x + 4}" y="{y + 5}" width="180" height="176" fill="#000" opacity=".2"/>'
                 f'<rect x="{x}" y="{y}" width="180" height="176" fill="{t["cream"]}"/><rect x="{x}" y="{y}" width="180" height="8" fill="{a}"/>'
                 + icon(ic, cx, y + 58, 1.15, a) +
                 f'<text x="{cx}" y="{y + 112}" class="it m" style="font-size:22px;fill:{ink}">{esc(title)}</text>'
                 f'<text x="{cx}" y="{y + 137}" class="cp m" style="fill:{ink}">{esc(l1)}</text>'
                 f'<text x="{cx}" y="{y + 155}" class="cp m" style="fill:{ink}">{esc(l2)}</text>'
                 f'<circle cx="{cx}" cy="{y + 4}" r="8" fill="{t["roof"]}" stroke="{ink}" stroke-width="1.5"/></g></g>')
    p.append(f'<g transform="rotate(-.6 600 440)"><rect x="234" y="375" width="740" height="118" fill="#000" opacity=".2"/>'
             f'<rect x="230" y="370" width="740" height="118" fill="{t["cream"]}"/>'
             f'<text x="600" y="402" class="ch m" style="fill:#b45309">How they switch on</text>'
             f'<text x="600" y="430" class="lb m" style="fill:{ink}">Name the ones you want in .env (VALARK_SERVICES).</text>'
             f'<text x="600" y="453" class="cp m" style="fill:{ink}">The loop starts them and keeps them running; Start on the Community page starts one now.</text>'
             f'<text x="600" y="473" class="cp m" style="fill:{ink}">Each one runs on the box and opens inside the web UI, for your network only.</text>'
             f'<circle cx="250" cy="382" r="7" fill="{ACCENTS[2]}" stroke="{ink}" stroke-width="1.5"/>'
             f'<circle cx="950" cy="382" r="7" fill="{ACCENTS[1]}" stroke="{ink}" stroke-width="1.5"/></g>')
    p.append('</g>')
    return ''.join(p)


def belt(t, theme, h):
    """Chapter 9: moderation as a sorting machine. A belt, a scanner, and two ways out."""
    rnd = random.Random(97)
    good, bad = ACCENTS[1], ACCENTS[4]
    p = [sky(t, h, rnd, theme, None, stars=0), '<g clip-path="url(#page)">',
         f'<rect y="470" width="{W}" height="{h - 470}" fill="{t["ground"]}"/>']
    # the belt, its rollers and its legs
    p.append(f'<path d="M150 356V470M430 356V470" stroke="{t["line"]}" stroke-width="8"/>'
             f'<rect x="70" y="318" width="470" height="38" rx="19" fill="{t["wall2"]}" stroke="{t["ink"]}" stroke-width="3"/>')
    for x in range(92, 530, 44):
        p.append(f'<g transform="translate({x} 337)"><g class="spin" style="animation-duration:3s"><circle r="11" fill="{t["wall"]}" stroke="{t["ink"]}" stroke-width="2"/>'
                 f'<path d="M-11 0H11" stroke="{t["ink"]}" stroke-width="2"/></g></g>')
    run = 'M60 296H560'
    for k in range(4):
        p.append(f'<g class="go" style="offset-path:path(\'{run}\');animation-duration:8s;animation-delay:{k * 2}s">'
                 f'<path d="M-13-18h18l8 8v28h-26Z" fill="{t["cream"]}" stroke="{t["line"]}" stroke-width="2"/>'
                 f'<path d="M-7-4h14M-7 3h14M-7 10h8" stroke="{t["line"]}" stroke-width="2"/></g>')
    p.append(text(150, 222, 'lb h m', 'The uploads folder') + text(150, 241, 'cp h m', 'a folder you choose; new files only'))
    p.append(f'<path d="M150 250V282" class="ld"/>')
    p.append(text(290, 404, 'xs h m', 'The file drop and mail keep their own') + text(290, 419, 'xs h m', 'stores, which this does not sweep.'))
    # the scanner: an arch the belt runs through, with a lamp
    p.append(f'<path d="M520 470V250a90 90 0 0 1 180 0V470Z" fill="{t["wall"]}" stroke="{t["ink"]}" stroke-width="3.5"/>'
             f'<path d="M548 356V280a62 62 0 0 1 124 0v76Z" fill="{t["halo"]}" stroke="{t["line"]}" stroke-width="2"/>'
             + icon('chip', 610, 296, 1.2, ACCENTS[3]) +
             f'<circle cx="610" cy="190" r="9" fill="{t["lit"]}" class="tw" style="animation-duration:1.6s"/>'
             f'<rect x="548" y="386" width="124" height="56" rx="6" fill="{t["wall2"]}"/>'
             + text(610, 409, 'sm m', 'A local model') + text(610, 427, 'xs m', 'text and images'))
    p.append(text(610, 136, 'it h m', 'Checked on the box.') + text(610, 156, 'it h m', 'Nothing is sent anywhere.'))
    # two ways out
    up, down = 'M700 290C780 290 800 214 880 214', 'M700 330C780 330 800 420 880 420'
    p.append(f'<path d="{up}" fill="none" stroke="{good}" stroke-width="5" stroke-linecap="round" opacity=".55"/>'
             f'<path d="{down}" fill="none" stroke="{bad}" stroke-width="5" stroke-linecap="round" opacity=".55"/>')
    for k in range(2):
        p.append(f'<circle r="7" fill="{good}" class="go" style="offset-path:path(\'{up}\');animation-duration:4s;animation-delay:{k * 2}s"/>'
                 f'<circle r="7" fill="{bad}" class="go" style="offset-path:path(\'{down}\');animation-duration:4s;animation-delay:{1 + k * 2}s"/>')
    p.append(text(790, 236, 'xs h m', 'clean') + text(784, 398, 'xs h m', 'flagged, unsure') + text(784, 412, 'xs h m', 'or an error'))
    p.append(f'<path d="M884 242H1010" stroke="{t["ink"]}" stroke-width="5" stroke-linecap="round"/>'
             + ''.join(f'<path d="M{x}-14h12l6 6v20h-18Z" transform="translate(0 222)" fill="{t["cream"]}" stroke="{good}" stroke-width="2"/>' for x in (896, 926, 956))
             + icon('check', 1040, 216, .8, good) + text(950, 268, 'lb h m', 'Stays shared') + text(950, 287, 'cp h m', 'nothing found'))
    p.append(f'<rect x="892" y="386" width="92" height="70" rx="6" fill="{t["wall2"]}" stroke="{bad}" stroke-width="3"/>'
             + icon('lock', 938, 420, .95, bad) + text(938, 480, 'lb h m', 'Quarantine') + text(938, 499, 'cp h m', 'set aside, not deleted'))
    p.append(f'<path d="M990 420H1082" class="ld"/>' + icon('eye', 1118, 420, 1.1, ACCENTS[6])
             + text(1118, 480, 'lb h m', 'The Admin') + text(1118, 499, 'cp h m', 'removes or dismisses'))
    p.append('</g>')
    return ''.join(p)


STARS = dict(  # id -> (x, y, size, label, caption, label side)
    ark=(250, 300, 26, 'The Ark', 'one data disk', 'w'), src=(250, 480, 13, 'Its own source', 'a bundle and bootstrap.sh', 'w'),
    peer=(600, 170, 15, 'A syncing peer', 'Syncthing copies models, content', 'e'),
    gpu=(700, 300, 15, 'A GPU machine', 'runs the models over NFS', 'e'),
    laptop=(590, 430, 15, 'Any laptop', 'static pages from a share', 'e'),
    new=(820, 520, 15, 'A new machine', 'installs from the Ark, offline', 'e'),
    ark2=(1050, 400, 22, 'Another Ark', 'fills up when it is online', 's'),
)
LINKS = (('ark', 'src', 'copies itself'), ('ark', 'peer', 'P2P sync'), ('ark', 'gpu', 'NFS export'),
         ('ark', 'laptop', 'file share'), ('src', 'new', 'curl bootstrap.sh'), ('new', 'ark2', ''))


def stars(t, theme, h):
    """Chapter 10: one Ark and the machines around it, as a constellation on a star chart."""
    rnd = random.Random(101)
    p = [sky(t, h, rnd, theme, None, stars=120, horizon=1), '<g clip-path="url(#page)">']
    if theme == 'light':   # a paper chart: faint grid and ink dots instead of a night sky
        p.append(''.join(f'<path d="M{x} 0V{h}" stroke="{t["line"]}" stroke-width="1" opacity=".18"/>' for x in range(100, W, 100))
                 + ''.join(f'<path d="M0 {y}H{W}" stroke="{t["line"]}" stroke-width="1" opacity=".18"/>' for y in range(100, h, 100)))
        for _ in range(70):
            p.append(f'<circle cx="{rnd.uniform(20, W - 20):.0f}" cy="{rnd.uniform(14, h - 14):.0f}" r="1.5" fill="{t["line"]}" opacity=".5"/>')
    p.append(f'<ellipse cx="640" cy="330" rx="520" ry="230" fill="none" stroke="{t["line"]}" stroke-width="1.5" stroke-dasharray="2 10" opacity=".7"/>')
    for a, b, label in LINKS:
        (x1, y1, *_), (x2, y2, *_) = STARS[a], STARS[b]
        d = f'M{x1} {y1}L{x2} {y2}'
        p.append(f'<path d="{d}" stroke="{t["lit"]}" stroke-width="2" opacity=".65" fill="none"/>')
        for k in range(2):
            p.append(f'<circle r="4" fill="{t["glow"]}" class="go" style="offset-path:path(\'{d}\');animation-duration:6s;animation-delay:{k * 3 + len(label) * .1:.1f}s"/>')
        if label:
            p.append(text((x1 + x2) / 2 + 8, (y1 + y2) / 2 - 8, 'xs h', label, ' style="font-style:italic"'))
    for i, (sid, (x, y, r, label, cap, side)) in enumerate(STARS.items()):
        a = ACCENTS[0] if sid.startswith('ark') else t['lit']
        q = r * .22
        p.append(f'<circle cx="{x}" cy="{y}" r="{r * 1.5:.0f}" fill="{a}" opacity=".2" class="pulse" style="animation-delay:-{i * .6:.1f}s"/>'
                 f'<path d="M{x} {y - r}Q{x + q} {y - q} {x + r} {y}Q{x + q} {y + q} {x} {y + r}Q{x - q} {y + q} {x - r} {y}Q{x - q} {y - q} {x} {y - r}Z" '
                 f'fill="{a}" stroke="{t["ink"]}" stroke-width="1.2"/>')
        if side == 'w':
            p.append(text(x - r - 14, y - 2, 'lb h e', label) + text(x - r - 14, y + 16, 'cp h e', cap))
        elif side == 'e':
            p.append(text(x + r + 14, y - 2, 'lb h', label) + text(x + r + 14, y + 16, 'cp h', cap))
        else:
            p.append(text(x, y + r + 26, 'lb h m', label) + text(x, y + r + 44, 'cp h m', cap))
    p.append(text(1144, 82, 'it h e', 'No internet between them.'))
    p.append('</g>')
    return ''.join(p)


# The developer stack's projects that have an offline guide, under the group names the page
# filters by (data/dev-stack.tsv): (group, ((icon, name, has a run check), ...)).
SHEET = (
    ('containers', (('cube', 'Docker Engine', True), ('gear', 'Compose', True), ('wrench', 'Buildx', True), ('server', 'Registry', True))),
    ('cloud', (('globe', 'Caddy', True), ('wifi', 'Headscale', True), ('terminal', 'Gitea', True), ('lock', 'age', True),
               ('eye', 'Prometheus', True), ('spark', 'node_exporter', True), ('mail', 'Alertmanager', True))),
    ('toolchains', (('map', 'CMake', True), ('play', 'Ninja', True), ('key', 'Git for Windows', False), ('chip', 'Go', True),
                    ('flask', 'Temurin JDK', False), ('board', 'arduino-cli', True), ('spark', 'esptool', True))),
    ('storage', (('disk', 'rclone', True), ('shield', 'restic', True), ('paste', 'croc', True))),
    ('databases', (('magnifier', 'DuckDB', True),)),
    ('dev-tools', (('book', 'KeePassXC', False), ('board', 'Ventoy', False), ('disk', 'Rufus', False), ('play', 'balenaEtcher', False),
                   ('chat', 'pandoc', True), ('leaf', 'typst', True))),
)
BAY = 91   # the width of one part's bay on the sheet
BLUE = {   # the sheet's own palette: a blueprint by night, a pale cyanotype by day
    'dark': dict(paper='#123a6b', paper2='#0e2f58', grid='#2a5590', grid2='#3a6aa8', ink='#eef5ff', soft='#b9d2f2',
                 note='#fde68a', lamp='#4ade80', lampink='#052e14'),
    'light': dict(paper='#e2eef9', paper2='#d3e4f4', grid='#c3d8ec', grid2='#a9c6e2', ink='#123f73', soft='#3c648f',
                  note='#9a3412', lamp='#15803d', lampink='#ffffff'),
}


def blueprint(t, theme, h):
    """The developer stack as a blueprint: every guided project drawn as a part, group by group."""
    c = BLUE[theme]
    ink, soft = c['ink'], c['soft']
    mono = "font-family:ui-monospace,'SF Mono',Menlo,Consolas,monospace"
    p = [f'<defs><clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath>'
         f'<pattern id="g1" width="20" height="20" patternUnits="userSpaceOnUse"><path d="M20 0H0V20" fill="none" stroke="{c["grid"]}" stroke-width="1"/></pattern>'
         f'<pattern id="g5" width="100" height="100" patternUnits="userSpaceOnUse"><path d="M100 0H0V100" fill="none" stroke="{c["grid2"]}" stroke-width="1.4"/></pattern></defs>'
         f'<style>.dr{{stroke-dasharray:1;animation:dr 2.6s ease-out both}}@keyframes dr{{from{{stroke-dashoffset:1}}}}'
         f'.bl{{fill:none;stroke:{ink};stroke-width:1.6;stroke-linecap:round;stroke-linejoin:round}}'
         f'.bt{{font:600 12px system-ui,sans-serif;fill:{ink}}}.bs{{font:11px system-ui,sans-serif;fill:{soft}}}'
         f'.bg{{font:700 13px ui-monospace,Menlo,Consolas,monospace;fill:{ink};letter-spacing:.06em}}'
         f'.bn{{font:italic 13px Georgia,serif;fill:{c["note"]}}}</style>',
         '<g clip-path="url(#page)">',
         f'<rect width="{W}" height="{h}" fill="{c["paper"]}"/><rect width="{W}" height="{h}" fill="url(#g1)"/>'
         f'<rect width="{W}" height="{h}" fill="url(#g5)"/>',
         # the title strip behind the chapter heading, and the drafting border
         f'<rect x="0" y="0" width="{W}" height="100" fill="{c["paper2"]}" opacity=".9"/>',
         f'<rect x="22" y="104" width="1156" height="{h - 126}" class="bl dr" pathLength="1" style="stroke-width:2.4"/>'
         f'<rect x="30" y="112" width="1140" height="{h - 142}" class="bl" style="stroke-width:.8"/>']

    def part(cx, y, ic, name, runs, k):
        """One part: its outline, a centre line, its name and its run-check lamp."""
        lamp = (f'<circle cx="{cx + 30}" cy="{y - 24}" r="9" fill="{c["lamp"]}" opacity=".3" class="pulse" style="animation-delay:-{k * .37:.1f}s"/>'
                f'<circle cx="{cx + 30}" cy="{y - 24}" r="5" fill="{c["lamp"]}" stroke="{ink}" stroke-width="1.2"/>' if runs else
                f'<circle cx="{cx + 30}" cy="{y - 24}" r="5" fill="none" stroke="{ink}" stroke-width="1.2" stroke-dasharray="2 2"/>')
        return (f'<path d="M{cx - 34} {y}H{cx + 34}M{cx} {y - 34}V{y + 34}" stroke="{soft}" stroke-width=".8" stroke-dasharray="7 3 1 3" fill="none"/>'
                f'<circle cx="{cx}" cy="{y}" r="28" class="bl dr" pathLength="1" style="animation-delay:{k * .06:.2f}s"/>'
                + icon(ic, cx, y, .8, ink) + lamp +
                f'<text x="{cx}" y="{y + 50}" class="bt m" style="font-size:10.5px">{esc(name)}</text>')

    def group(x0, x1, y0, name, tools, k0):
        """A group's frame, its name as the page's filter shows it, its parts and a dimension line."""
        n, y1 = len(tools), y0 + 176
        out = [f'<path d="M{x0 + 4} {y0 + 12}V{y1}H{x1 - 4}V{y0 + 12}" class="bl dr" pathLength="1" style="stroke-dasharray:1;opacity:.75"/>'
               f'<rect x="{x0 + 4}" y="{y0}" width="{len(name) * 8.4 + 14:.0f}" height="24" fill="{c["paper2"]}" stroke="{ink}" stroke-width="1.4"/>'
               f'<text x="{x0 + 11}" y="{y0 + 17}" class="bg" style="letter-spacing:0">{esc(name)}</text>']
        for i, (ic, nm, runs) in enumerate(tools):
            out.append(part(x0 + BAY / 2 + i * BAY, y0 + 76, ic, nm, runs, k0 + i))
        dy, a, b2 = y0 + 152, x0 + 22, x1 - 22
        label = f'{n} guide' + ('' if n == 1 else 's')
        half = len(label) * 3.4 + 8
        mid = (a + b2) / 2
        arrows = f'M{a} {dy}H{mid - half:.0f}M{mid + half:.0f} {dy}H{b2}M{a + 7} {dy - 4}l-7 4l7 4M{b2 - 7} {dy - 4}l7 4l-7 4' if n > 1 else ''
        out.append(f'<path d="M{a} {dy - 6}v12M{b2} {dy - 6}v12{arrows}" class="bl" style="stroke-width:1.1"/>'
                   f'<text x="{mid:.0f}" y="{dy + 4}" class="bs m" style="fill:{ink}">{label}</text>')
        return ''.join(out)

    # three rows, at most twelve bays each: 4 + 7 + 1 (databases, whose name tab is wider than
    # its bay, ends the row), then 7 + 3, then 6, with detail A under them beside the title block
    by_name = dict(SHEET)
    rows, k = ((126, ('containers', 'cloud', 'databases')), (322, ('toolchains', 'storage')), (518, ('dev-tools',))), 0
    assert all(sum(len(by_name[n]) for n in names) <= 12 for _, names in rows)
    assert sorted(n for _, names in rows for n in names) == sorted(by_name)
    for y0, names in rows:
        x = 50
        for name in names:
            tools = by_name[name]
            p.append(group(x, x + len(tools) * BAY, y0, name, tools, k))
            x += len(tools) * BAY
            k += len(tools)
    # callouts on the first part: what the lamp and the dimension line stand for
    p.append(f'<path d="M129 175l49 -33h150" class="bl dr" pathLength="1" style="stroke:{c["note"]};stroke-width:1.2"/>'
             f'<text x="184" y="137" class="bn">run check: the lamp is lit</text>'
             f'<path d="M963 474l22 -60h105" class="bl dr" pathLength="1" style="stroke:{c["note"]};stroke-width:1.2"/>'
             f'<text x="990" y="409" class="bn">one guide per part</text>')
    # detail A: the test bench, drawn under the last row
    by = 520
    p.append(f'<g transform="translate(0 192)"><text x="50" y="{by + 14}" class="bg">DETAIL A: the test bench, "does it run?"</text>'
             f'<rect x="50" y="{by + 26}" width="120" height="56" class="bl dr" pathLength="1"/>'
             f'<text x="110" y="{by + 50}" class="bt m">newest copy</text><text x="110" y="{by + 66}" class="bs m">for this box</text>'
             f'<path d="M170 {by + 54}H214M206 {by + 49}l8 5l-8 5" class="bl"/>'
             f'<rect x="216" y="{by + 26}" width="150" height="56" class="bl dr" pathLength="1" style="stroke-dasharray:1"/>'
             f'<text x="291" y="{by + 50}" class="bt m">unpacked on the bench</text><text x="291" y="{by + 66}" class="bs m">run with a time limit</text>'
             f'<path d="M366 {by + 54}H410M402 {by + 49}l8 5l-8 5" class="bl"/>'
             f'<circle cx="438" cy="{by + 54}" r="24" fill="{c["lamp"]}" opacity=".28" class="pulse"/>'
             f'<circle cx="438" cy="{by + 54}" r="14" fill="{c["lamp"]}" stroke="{ink}" stroke-width="1.6"/>'
             f'<path d="M431 {by + 54}l5 5l9 -10" fill="none" stroke="{c["lampink"]}" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>'
             f'<text x="476" y="{by + 44}" class="bt">then thrown away.</text>'
             f'<text x="476" y="{by + 61}" class="bs">Nothing is installed. A pass is kept</text>'
             f'<text x="476" y="{by + 76}" class="bs">a week; a failure shows on Health.</text></g>')
    # the key, and the title block in the corner
    by = h - 160
    p.append(f'<circle cx="60" cy="{by + 104}" r="5" fill="{c["lamp"]}" stroke="{ink}" stroke-width="1.2"/>'
             f'<text x="72" y="{by + 108}" class="bs" style="fill:{ink}">has a run check</text>'
             f'<circle cx="190" cy="{by + 104}" r="5" fill="none" stroke="{ink}" stroke-width="1.2" stroke-dasharray="2 2"/>'
             f'<text x="202" y="{by + 108}" class="bs" style="fill:{ink}">guide only: a window app, another system, or too big to try</text>')
    tx, ty = 716, by + 8
    p.append(f'<rect x="{tx}" y="{ty}" width="440" height="104" fill="{c["paper2"]}" class="bl" style="fill:{c["paper2"]};stroke-width:2"/>'
             f'<path d="M{tx} {ty + 30}H{tx + 440}M{tx} {ty + 56}H{tx + 440}M{tx + 96} {ty + 30}V{ty + 104}M{tx} {ty + 80}H{tx + 440}" class="bl" style="stroke-width:1"/>'
             f'<text x="{tx + 220}" y="{ty + 20}" class="bg m">VAL ARK: DEVELOPER STACK</text>'
             f'<text x="{tx + 10}" y="{ty + 47}" class="bs">SHEET</text><text x="{tx + 106}" y="{ty + 47}" class="bt" style="{mono}">data/dev-stack.tsv</text>'
             f'<text x="{tx + 10}" y="{ty + 72}" class="bs">SCALE</text><text x="{tx + 106}" y="{ty + 72}" class="bt">one line per project</text>'
             f'<text x="{tx + 10}" y="{ty + 96}" class="bs">NOTE</text><text x="{tx + 106}" y="{ty + 96}" class="bt">add a line: its card appears. None is hand-made.</text>')
    p.append('</g>')
    return ''.join(p)


PRESS_OUT = (  # (x, format, accent index): the pages on the drying line
    (650, 'DOCX', 2), (790, 'HTML', 0), (930, 'EPUB', 5), (1070, 'PDF', 4))
PRESS_SIGN = (  # (heading?, good?, line): the sign in the print shop
    (True, True, 'Works with no internet'), (False, True, 'Each is a single program.'),
    (False, True, 'typst carries its own fonts.'),
    (True, False, 'Not mirrored yet'), (False, False, 'typst @preview packages and'),
    (False, False, 'templates. Carry them over'), (False, False, 'by hand, or do without them.'))
ROOM = {   # the shop's own walls and floor: lamplight by night, plaster by day
    'dark': dict(wall='#1a2434', panel='#151e2c', rail='#31425a', floor='#3b2a1c', board='#291c12', cut='#0b111a',
                 pane='#0a1322', glow='#fde68a'),
    'light': dict(wall='#f4ead4', panel='#eadcc0', rail='#cdb991', floor='#c99f6b', board='#a67c4c', cut='#7a6a55',
                  pane='#cfe6f5', glow='#f59e0b'),
}


def press(t, theme, h):
    """The document toolchain as a print shop, seen in cutaway: one room, indoors, with its
    walls cut through at the sides and the floor slab below the boards."""
    c = ROOM[theme]
    ink, line, cream, paper = t['ink'], t['line'], t['cream'], '#1f2328'
    mono = "font-family:ui-monospace,'SF Mono',Menlo,Consolas,monospace"
    sheet = (f'<path d="M-13-18h18l8 8v28h-26Z" fill="{cream}" stroke="{line}" stroke-width="2"/>'
             f'<path d="M-7-4h14M-7 3h14M-7 10h8" stroke="{line}" stroke-width="2"/>')
    p = [f'<defs><clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath>'
         f'<pattern id="cut" width="10" height="10" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">'
         f'<rect width="10" height="10" fill="{c["cut"]}"/><path d="M0 0V10" stroke="{c["rail"]}" stroke-width="2"/></pattern></defs>',
         '<g clip-path="url(#page)">',
         '<style>.pr{animation:pr 3.2s ease-in-out infinite}@keyframes pr{45%,55%{transform:translateY(24px)}}</style>',
         # the back wall, its lower panelling and rail, the skirting, the floorboards
         f'<rect width="{W}" height="{h}" fill="{c["wall"]}"/><rect y="322" width="{W}" height="142" fill="{c["panel"]}"/>'
         f'<path d="M0 322H{W}" stroke="{c["rail"]}" stroke-width="4"/>'
         + ''.join(f'<path d="M{x} 330V458" stroke="{c["rail"]}" stroke-width="1.5" opacity=".6"/>' for x in range(60, W, 96))
         + f'<rect y="460" width="{W}" height="10" fill="{c["rail"]}"/>'
         f'<rect y="470" width="{W}" height="{h - 470}" fill="{c["floor"]}"/>'
         f'<path d="M0 470H{W}" stroke="{c["board"]}" stroke-width="2"/>'
         + ''.join(f'<path d="M{600 + (x - 600) * .82:.0f} 470L{600 + (x - 600) * 1.5:.0f} 546" stroke="{c["board"]}" stroke-width="1.5" opacity=".55"/>'
                   for x in range(-200, W + 201, 80)),
         # the cut: both side walls and the slab under the boards, hatched
         f'<rect width="16" height="{h}" fill="url(#cut)"/><rect x="{W - 16}" width="16" height="{h}" fill="url(#cut)"/>'
         f'<rect y="546" width="{W}" height="14" fill="url(#cut)"/>'
         f'<path d="M16 0V546H{W - 16}V0" fill="none" stroke="{ink}" stroke-width="2.5"/>',
         # a window in the back wall and a lamp on its cord
         f'<rect x="286" y="112" width="124" height="118" rx="4" fill="{c["pane"]}" stroke="{t["wood2"]}" stroke-width="6"/>'
         f'<circle cx="378" cy="146" r="13" fill="{t["orb"]}"/>'
         + (f'<circle cx="384" cy="142" r="11" fill="{c["pane"]}"/><circle cx="312" cy="140" r="1.4" fill="{c["glow"]}" class="tw"/>'
            f'<circle cx="336" cy="196" r="1.8" fill="{c["glow"]}" class="tw" style="animation-delay:-2s"/>' if theme == 'dark' else '')
         + f'<path d="M348 112V230M286 171H410" stroke="{t["wood2"]}" stroke-width="4"/>'
         f'<rect x="276" y="228" width="144" height="9" rx="3" fill="{t["wood"]}" stroke="{t["wood2"]}" stroke-width="1.5"/>'
         f'<path d="M468 0V150" stroke="{line}" stroke-width="2"/>'
         f'<circle cx="468" cy="186" r="46" fill="{c["glow"]}" opacity=".16" class="pulse"/>'
         f'<circle cx="468" cy="178" r="9" fill="{c["glow"]}"/>'
         f'<path d="M442 178L456 150H480L494 178Z" fill="{t["roof"]}" stroke="{t["wood2"]}" stroke-width="2" stroke-linejoin="round"/>']
    # the drying line and the finished pages pegged to it
    p.append(f'<path d="M520 112Q840 156 1160 112" fill="none" stroke="{line}" stroke-width="2.5"/>'
             f'<circle cx="520" cy="112" r="5" fill="{t["wood2"]}" stroke="{ink}"/><circle cx="1160" cy="112" r="5" fill="{t["wood2"]}" stroke="{ink}"/>')
    for i, (x, fmt, a) in enumerate(PRESS_OUT):
        u = (x - 520) / 640
        y = 112 + 88 * u * (1 - u)
        p.append(f'<g class="sway" style="animation-delay:-{i * 1.3:.1f}s;animation-duration:{4 + i * .6:.1f}s">'
                 f'<rect x="{x - 4}" y="{y - 7:.0f}" width="8" height="16" rx="2" fill="{t["wood"]}" stroke="{t["wood2"]}"/>'
                 f'<rect x="{x - 32}" y="{y + 5:.0f}" width="64" height="84" rx="3" fill="{cream}" stroke="{line}" stroke-width="2"/>'
                 f'<rect x="{x - 32}" y="{y + 5:.0f}" width="64" height="22" rx="3" fill="{ACCENTS[a]}"/>'
                 f'<text x="{x}" y="{y + 21:.0f}" class="sm m" style="fill:#0b1220">{fmt}</text>'
                 f'<path d="M{x - 22} {y + 41:.0f}h44M{x - 22} {y + 52:.0f}h44M{x - 22} {y + 63:.0f}h44M{x - 22} {y + 74:.0f}h26" '
                 f'stroke="{line}" stroke-width="2" stroke-linecap="round"/></g>')
    p.append(text(790, 96, 'cp h m', 'DOCX, HTML, EPUB: straight from pandoc') + text(1070, 96, 'cp h m', 'PDF: through typst'))
    # the writing desk and the notes on it
    p.append(f'<path d="M66 404V470M214 404V470" stroke="{t["wood2"]}" stroke-width="8"/>'
             f'<rect x="46" y="392" width="188" height="13" rx="3" fill="{t["wood"]}" stroke="{t["wood2"]}" stroke-width="2"/>')
    for dx, rot in ((-10, -5), (9, 4), (0, 0)):
        p.append(f'<g transform="translate({140 + dx} 349) rotate({rot})"><rect x="-36" y="-43" width="72" height="86" rx="3" '
                 f'fill="{cream}" stroke="{line}" stroke-width="2"/></g>')
    p.append(f'<text x="112" y="328" style="font:700 12px ui-monospace,Menlo,Consolas,monospace;fill:{paper}"># notes</text>'
             f'<path d="M112 340h56M112 351h56M112 362h40M112 373h50" stroke="{line}" stroke-width="2" stroke-linecap="round"/>'
             f'<path d="M196 392l14 -46l8 2l-14 46l-9 6z" fill="{ACCENTS[6]}" stroke="{t["wood2"]}" stroke-width="1.5"/>')
    p.append(text(140, 496, 'lb h m', 'Your notes') + text(140, 514, 'cp h m', 'plain text, written')
             + text(140, 530, 'cp h m', 'in any editor'))
    # pandoc: a cabinet with a hopper, two turning gears and an out chute
    p.append(f'<path d="M352 332L332 288H478L458 332Z" fill="{t["wall2"]}" stroke="{ink}" stroke-width="3" stroke-linejoin="round"/>'
             f'<rect x="320" y="330" width="170" height="140" rx="8" fill="{t["wall"]}" stroke="{ink}" stroke-width="3"/>'
             f'<rect x="350" y="344" width="110" height="26" rx="4" fill="{t["halo"]}" stroke="{line}" stroke-width="1.5"/>'
             f'<text x="405" y="362" class="sm m" style="{mono};font-size:13px">pandoc</text>'
             f'<rect x="488" y="388" width="22" height="16" fill="{t["wall2"]}" stroke="{ink}" stroke-width="2"/>')
    for gx, rev in ((376, ''), (434, ';animation-direction:reverse')):
        p.append(f'<g transform="translate({gx} 420)"><g class="spin" style="animation-duration:9s{rev}" >'
                 + icon('gear', 0, 0, 1.25, t['tab']) + '</g></g>')
    p.append(text(405, 496, 'lb h m', 'pandoc converts') + text(405, 514, 'cp h m', 'Markdown, HTML, Word and')
             + text(405, 530, 'cp h m', 'dozens more, in or out'))
    # the rail from pandoc to the press
    p.append(f'<path d="M510 404H672" stroke="{line}" stroke-width="4" stroke-linecap="round"/>'
             + text(590, 426, 'xs h m', 'as typst markup'))
    # typst: a screw press with a flywheel; the platen comes down on the sheet
    p.append(f'<path d="M836 398H898" stroke="{line}" stroke-width="5"/>'
             f'<g transform="translate(898 398)"><g class="spin" style="animation-duration:6s"><circle r="38" fill="none" stroke="{ink}" stroke-width="5"/>'
             f'<path d="M-38 0H38M0-38V38M-27-27L27 27M-27 27L27-27" stroke="{ink}" stroke-width="2.5"/><circle r="7" fill="{t["tab"]}"/></g></g>'
             f'<rect x="646" y="440" width="208" height="30" rx="4" fill="{t["wood"]}" stroke="{t["wood2"]}" stroke-width="2"/>'
             f'<rect x="664" y="304" width="16" height="136" fill="{t["wall"]}" stroke="{ink}" stroke-width="2.5"/>'
             f'<rect x="820" y="304" width="16" height="136" fill="{t["wall"]}" stroke="{ink}" stroke-width="2.5"/>'
             f'<rect x="646" y="284" width="208" height="24" rx="4" fill="{t["wall2"]}" stroke="{ink}" stroke-width="3"/>'
             f'<text x="750" y="301" class="sm m" style="{mono};font-size:13px">typst</text>'
             f'<rect x="680" y="412" width="140" height="28" fill="{t["wall2"]}" stroke="{ink}" stroke-width="2.5"/>'
             f'<rect x="696" y="405" width="108" height="7" fill="{cream}" stroke="{line}" stroke-width="1.5"/>'
             f'<g class="pr"><rect x="744" y="308" width="12" height="52" fill="{line}"/>'
             f'<rect x="690" y="358" width="120" height="16" rx="3" fill="{ink}"/></g>')
    p.append(text(760, 496, 'lb h m', 'typst typesets') + text(760, 514, 'cp h m', 'lays out the pages')
             + text(760, 530, 'cp h m', 'and writes the PDF'))
    # the ways through the shop, with a sheet travelling each
    ways = (('M178 300C220 236 340 232 400 284', 0, 1), ('M512 384H690', 2.2, .7),
            ('M444 280C474 232 590 262 642 226', 4.4, .8), ('M800 278C840 236 1040 268 1066 226', 4.4, .8))
    for d, delay, k in ways:
        if 'H' not in d:
            p.append(f'<path d="{d}" class="ld"/>')
        p.append(f'<g class="go" style="offset-path:path(\'{d}\');animation-duration:6.6s;animation-delay:{delay}s">'
                 f'<g transform="scale({k})">{sheet}</g></g>')
    # the sign: what works with no internet today, and what does not yet
    good, bad = ('#166534', '#9a3412')
    p.append(f'<path d="M986 436L972 470M1134 436L1148 470M1060 436V470" stroke="{t["wood2"]}" stroke-width="6" stroke-linecap="round"/>'
             f'<rect x="954" y="292" width="212" height="146" rx="6" fill="{cream}" stroke="{t["wood2"]}" stroke-width="4"/>'
             f'<path d="M968 355H1152" stroke="{t["wood2"]}" stroke-width="1" stroke-dasharray="3 3"/>')
    y = 300
    for head, ok, s in PRESS_SIGN:
        y += 26 if head and y > 300 else 16 if not head else 14
        if head:
            mark = 'm-9 -5l3 4l6 -8' if ok else 'm-8 -9l7 8m0 -8l-7 8'
            p.append(f'<path d="M980 {y}{mark}" fill="none" stroke="{good if ok else bad}" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>'
                     f'<text x="986" y="{y}" class="sm" style="fill:{good if ok else bad}">{esc(s)}</text>')
        else:
            p.append(f'<text x="970" y="{y}" class="xs" style="fill:{paper}">{esc(s)}</text>')
    p.append('</g>')
    return ''.join(p)

BENCH = {   # the bench top, the mat and the circuit board: seen from straight above
    'dark': dict(desk='#1b222c', plank='#252e3a', mat='#101821', matline='#3b4c61', pcb='#14532d', pcbline='#4ade80',
                 metal='#aab4c0', tray='#222c38', lamp='#4ade80', warn='#fdba74'),
    'light': dict(desk='#ecdcc1', plank='#dcc8a4', mat='#cfdccd', matline='#93ab90', pcb='#1f7a44', pcbline='#bbf7d0',
                  metal='#c9d1da', tray='#fbf3e2', lamp='#15803d', warn='#9a3412'),
}
BENCH_TRAY = (  # (icon, held?, name, lines): the parts tray, what the Ark holds for this job
    ('spark', True, 'esptool', ('mirrored for all four platforms', 'writes a ready .bin to the chip')),
    ('board', True, 'arduino-cli', ('mirrored for all four platforms', 'compiles a sketch, uploads it')),
    (None, False, 'board cores', ('not mirrored yet: arduino-cli', 'needs one to compile. Copy the', 'Arduino15 folder from a machine', 'that has them.')),
)


def bench(t, theme, h):
    """Flashing a board with no internet: a workbench seen from straight above. A laptop, a
    USB cable and one development board drawn large, with the Ark's parts tray beside it."""
    c = BENCH[theme]
    ink, line, gold, screen = t['ink'], t['line'], '#fbbf24', '#0b1220'
    mono = "font-family:ui-monospace,'SF Mono',Menlo,Consolas,monospace"
    cable = 'M332 330C420 330 404 420 478 398S512 275 570 275'
    p = [f'<defs><clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath></defs>',
         '<style>.pin{animation:pin 3.2s linear infinite both}@keyframes pin{0%,40%,100%{opacity:.3}8%,22%{opacity:1}}'
         '.blink{animation:blink 1.4s steps(1) infinite}@keyframes blink{50%{opacity:.12}}'
         f'.sk{{font:700 9px ui-monospace,Menlo,Consolas,monospace;fill:#f0fdf4}}</style>',
         '<g clip-path="url(#page)">',
         # the bench top: planks running across, seen from above
         f'<rect width="{W}" height="{h}" fill="{c["desk"]}"/>'
         + ''.join(f'<path d="M0 {y}H{W}" stroke="{c["plank"]}" stroke-width="2"/>' for y in range(104, h, 76))
         + ''.join(f'<path d="M{x} {y}v76" stroke="{c["plank"]}" stroke-width="2"/>'
                   for x, y in ((210, 28), (760, 28), (460, 104), (1010, 104), (130, 180), (700, 180), (420, 256), (980, 256),
                                (250, 332), (800, 332), (520, 408), (1080, 408), (160, 484), (690, 484))),
         # loose screws left on the bench
         ''.join(f'<g transform="translate({x} {y}) rotate({r})"><circle r="6" fill="{c["metal"]}" stroke="{line}" stroke-width="1.5"/>'
                 f'<path d="M-4 0H4M0-4V4" stroke="{line}" stroke-width="1.5"/></g>' for x, y, r in ((428, 168, 20), (452, 190, 65), (512, 470, 40)))]
    # the laptop: lid laid flat at the top, keyboard below, a USB socket on its right edge
    keys = ''.join(f'<rect x="{72 + i * 20}" y="{298 + j * 17}" width="16" height="12" rx="2"/>' for j in range(4) for i in range(12))
    p.append(f'<rect x="56" y="124" width="270" height="156" rx="10" fill="{t["wall"]}" stroke="{ink}" stroke-width="3"/>'
             f'<rect x="68" y="136" width="246" height="132" rx="4" fill="{screen}"/>'
             f'<text x="78" y="156" style="{mono};font-size:10px;fill:#e6edf3">$ esptool write-flash \\</text>'
             f'<text x="102" y="170" style="{mono};font-size:10px;fill:#e6edf3">&lt;address&gt; firmware.bin</text>'
             f'<text x="78" y="190" style="{mono};font-size:10px;fill:#93a4b8">Connecting...</text>'
             f'<rect x="78" y="200" width="226" height="12" rx="3" fill="none" stroke="#93a4b8"/>'
             f'<rect x="80" y="202" width="222" height="8" rx="2" fill="{gold}" class="bar"/>'
             f'<text x="78" y="232" style="{mono};font-size:10px;fill:#4ade80">Hash of data verified.</text>'
             f'<text x="78" y="252" style="{mono};font-size:10px;fill:#93a4b8">Hard resetting via RTS pin...</text>'
             f'<rect x="56" y="284" width="270" height="162" rx="10" fill="{t["wall2"]}" stroke="{ink}" stroke-width="3"/>'
             f'<g fill="{t["wall"]}" stroke="{line}">{keys}<rect x="132" y="366" width="116" height="12" rx="2"/>'
             f'<rect x="146" y="388" width="88" height="48" rx="5"/></g>'
             f'<rect x="322" y="320" width="10" height="20" fill="{c["metal"]}" stroke="{ink}" stroke-width="1.5"/>')
    p.append(text(191, 478, 'lb h m', 'Your laptop') + text(191, 496, 'cp h m', 'esptool and a firmware .bin file:')
             + text(191, 512, 'cp h m', 'no compiler, no core, no internet.')
             + text(191, 528, 'cp h m', 'The address comes with the firmware.'))
    # the mat and the board on it, drawn large
    p.append(f'<rect x="552" y="134" width="396" height="282" rx="12" fill="{c["mat"]}" stroke="{c["matline"]}" stroke-width="2"/>'
             f'<rect x="590" y="150" width="340" height="250" rx="14" fill="{c["pcb"]}" stroke="{ink}" stroke-width="3"/>'
             + ''.join(f'<circle cx="{x}" cy="{y}" r="6" fill="{c["mat"]}" stroke="{ink}" stroke-width="1.5"/>'
                       for x in (604, 916) for y in (164, 386)))
    pins = [630 + i * 18.6 for i in range(15)]
    # copper traces: socket to bridge chip to module, and the module out to its pins
    p.append(f'<path d="M612 275H650M684 275H716'
             + ''.join(f'M{x:.1f} 171V190M{x:.1f} 360V379' for x in pins[5:13])
             + f'M872 275H890" fill="none" stroke="{c["pcbline"]}" stroke-width="2" opacity=".7"/>')
    for row, y in enumerate((166, 384)):
        p.append(''.join(f'<circle cx="{x:.1f}" cy="{y}" r="5.5" fill="{gold}" stroke="#78350f" class="pin" '
                         f'style="animation-delay:{(i if row == 0 else 14 - i) * .1 + row * 1.6:.1f}s"/>' for i, x in enumerate(pins)))
    p.append(  # the USB socket, the USB-to-serial chip, the two buttons
             f'<rect x="570" y="255" width="44" height="40" rx="3" fill="{c["metal"]}" stroke="{ink}" stroke-width="2.5"/>'
             f'<path d="M650 264h-6M650 275h-6M650 286h-6M684 264h6M684 275h6M684 286h6" stroke="{c["metal"]}" stroke-width="2.5"/>'
             f'<rect x="650" y="258" width="34" height="34" rx="2" fill="#111827" stroke="{c["metal"]}"/>'
             + ''.join(f'<rect x="604" y="{y}" width="28" height="20" rx="3" fill="{c["metal"]}" stroke="{ink}" stroke-width="1.5"/>'
                       f'<circle cx="618" cy="{y + 10}" r="6" fill="#111827"/><text x="638" y="{y + 14}" class="sk">{nm}</text>'
                       for y, nm in ((200, 'EN'), (330, 'BOOT')))
             # the module: antenna at the top, the chip under its metal can
             + f'<rect x="716" y="190" width="156" height="170" rx="4" fill="#0b1220" stroke="{ink}" stroke-width="2"/>'
             f'<path d="M730 216V200H750V216H770V200H790V216H810V200H830V216H858" fill="none" stroke="{gold}" stroke-width="3"/>'
             f'<rect x="726" y="228" width="136" height="122" rx="5" fill="{c["metal"]}" stroke="{ink}" stroke-width="2"/>'
             f'<text x="794" y="286" class="m" style="font:700 17px ui-monospace,Menlo,Consolas,monospace;fill:#111827">ESP32</text>'
             f'<text x="794" y="306" class="m" style="font:11px system-ui,sans-serif;fill:#111827">or ESP8266</text>'
             # the LED: lit and blinking once the new firmware runs
             f'<circle cx="902" cy="275" r="17" fill="{gold}" opacity=".3" class="pulse"/>'
             f'<circle cx="902" cy="275" r="8" fill="{gold}" stroke="#78350f" stroke-width="1.5" class="blink"/>'
             f'<text x="902" y="304" class="sk m">LED</text>')
    p.append(f'<path d="M798 130V186" class="ld"/>' + text(798, 122, 'it h m', 'the chip esptool writes to')
             + f'<path d="M618 352V432" class="ld"/>'
             + text(600, 446, 'it h', 'Will not connect? Hold BOOT, tap EN, let go.')
             + text(760, 478, 'lb h m', 'The board') + text(760, 496, 'cp h m', 'esptool writes the firmware to the chip,')
             + text(760, 512, 'cp h m', 'restarts the board, and the firmware runs'))
    # the USB cable, a plug at each end, and the firmware travelling down it
    p.append(f'<path d="{cable}" fill="none" stroke="{ink}" stroke-width="9" stroke-linecap="round"/>'
             f'<path d="{cable}" fill="none" stroke="{c["desk"]}" stroke-width="2" stroke-dasharray="1 9" stroke-linecap="round" opacity=".6"/>'
             f'<rect x="330" y="319" width="24" height="22" rx="3" fill="{ink}"/><rect x="548" y="264" width="24" height="22" rx="3" fill="{ink}"/>'
             + text(446, 262, 'cp h m', 'the firmware goes') + text(446, 278, 'cp h m', 'down the USB cable'))
    for i in range(4):
        p.append(f'<g class="go" style="offset-path:path(\'{cable}\');animation-duration:3.2s;animation-delay:{i * .8:.1f}s">'
                 f'<rect x="-6" y="-6" width="12" height="12" rx="3" fill="{gold}" stroke="#78350f" stroke-width="1.5"/></g>')
    # the parts tray: what the Ark holds for this job, and the one compartment still empty
    tx, ty, tw = 966, 128, 208
    p.append(text(tx + tw / 2, ty - 12, 'lb h m', 'What the Ark holds')
             + f'<rect x="{tx}" y="{ty}" width="{tw}" height="334" rx="10" fill="{c["tray"]}" stroke="{ink}" stroke-width="3"/>')
    y = ty + 8
    for ic, held, name, lines in BENCH_TRAY:
        hgt = 92 if held else 118
        p.append(f'<rect x="{tx + 8}" y="{y}" width="{tw - 16}" height="{hgt}" rx="6" fill="none" stroke="{line}" stroke-width="1.5"'
                 + ('' if held else ' stroke-dasharray="5 4"') + '/>')
        if held:
            p.append(icon(ic, tx + 34, y + 30, .7, t['tab'])
                     + f'<circle cx="{tx + tw - 26}" cy="{y + 22}" r="9" fill="{c["lamp"]}"/>'
                     f'<path d="M{tx + tw - 31} {y + 22}l4 4l6 -8" fill="none" stroke="{c["tray"]}" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>'
                     f'<text x="{tx + 58}" y="{y + 35}" class="sm" style="{mono};font-size:13px">{esc(name)}</text>')
        else:
            p.append(f'<path d="M{tx + tw - 32} {y + 15}l12 12m0 -12l-12 12" fill="none" stroke="{c["warn"]}" stroke-width="2.6" stroke-linecap="round"/>'
                     f'<text x="{tx + 20}" y="{y + 27}" class="sm" style="fill:{c["warn"]};font-size:13px">{esc(name)}</text>')
        for j, s in enumerate(lines):
            p.append(f'<text x="{tx + 20}" y="{y + (58 if held else 48) + j * 16}" class="xs" style="fill:{ink}">{esc(s)}</text>')
        y += hgt + 8
    p.append('</g>')
    return ''.join(p)


KIT = {   # the pocket case: canvas outside, a pale lining inside
    'dark': dict(bg0='#0d141c', bg1='#151f2b', canvas='#3f5a45', canvas2='#2f4635', lining='#18222c', pocket='#1f2c38',
                 stitch='#9fb8a3', strap='#b4533a', metal='#aab4c0', glass='#22303d', ok='#4ade80', warn='#fdba74'),
    'light': dict(bg0='#f4efe4', bg1='#e9e1d1', canvas='#6f9a78', canvas2='#5b8364', lining='#fbf6ea', pocket='#f1e9d6',
                  stitch='#2f4635', strap='#c2553a', metal='#c9d1da', glass='#ffffff', ok='#15803d', warn='#9a3412'),
}
KIT_WRITERS = (  # (name, lines): the USB writers under the strap; all but dd are data/dev-stack.tsv rows
    ('Ventoy', ('Linux, Windows.', 'Many ISOs on', 'one stick.')),
    ('Rufus', ('Windows only.', 'One .exe.')),
    ('balenaEtcher', ('Windows, macOS,', 'Linux x86_64.')),
    ('Pi Imager', ('All four', 'platforms.')),
    ('dd', ('Part of Linux', 'and macOS:', 'not mirrored.')),
)
KIT_VIALS = (  # (name, file, lines, accent index): the rescue images, data/installers.tsv category rescue
    ('SystemRescue', '1.4 GB ISO', ('Repair a disk or a', 'system: ddrescue,', 'testdisk, gparted,', 'smartctl.'), 0),
    ('Clonezilla live', '523 MB ISO', ('Copy a whole disk to', 'an image file, and', 'back. Or disk to disk.'), 2),
    ('Memtest86+', '6 MB ISO, in a zip', ('Test the memory (RAM).', 'It runs until you', 'stop it.'), 4),
)


def kit(t, theme, h):
    """A rescue USB stick: a first-aid pocket case opened flat. The lid holds the patient (a PC
    that will not start, as a monitor trace) and the writers under a strap; the tray holds the
    stick and one vial per rescue image."""
    c = KIT[theme]
    ink, line = t['ink'], t['line']
    mono = "font-family:ui-monospace,'SF Mono',Menlo,Consolas,monospace"
    lead = 'M650 194C616 194 612 236 576 236'
    beat = 'M338 230h40l8-10l8 10h14l8-44l10 78l8-34h20l8-10l8 10h14l8-44l10 78l8-34h28'
    p = [f'<defs><linearGradient id="kbg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c["bg0"]}"/>'
         f'<stop offset="1" stop-color="{c["bg1"]}"/></linearGradient>'
         f'<clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath></defs>',
         # the monitor's two states: flat until the stick is in, a heartbeat after. At rest (no
         # animation) the flat trace is hidden and the heartbeat shows: the finished picture.
         '<style>.fl{opacity:0;animation:fl 8s linear infinite}@keyframes fl{0%,30%{opacity:1}36%,100%{opacity:0}}'
         '.al{animation:al 8s linear infinite}@keyframes al{0%,30%{opacity:0}36%,100%{opacity:1}}'
         '.plug{animation:plug 8s linear infinite both}@keyframes plug{0%{offset-distance:0%;opacity:0}6%{opacity:1}'
         '28%{offset-distance:100%;opacity:1}32%,100%{offset-distance:100%;opacity:0}}'
         f'.st{{fill:none;stroke:{c["stitch"]};stroke-width:1.6;stroke-dasharray:7 5;stroke-linecap:round}}</style>',
         '<g clip-path="url(#page)">',
         f'<rect width="{W}" height="{h}" fill="url(#kbg)"/>',
         # the case, opened flat: canvas, a stitched edge, the fold down the middle, two linings
         f'<rect x="30" y="100" width="1140" height="444" rx="26" fill="{c["canvas"]}" stroke="{ink}" stroke-width="3"/>'
         f'<rect x="38" y="108" width="1124" height="428" rx="20" class="st"/>'
         f'<rect x="590" y="100" width="20" height="444" fill="{c["canvas2"]}"/>'
         f'<path d="M600 112V532" class="st"/>'
         f'<rect x="48" y="118" width="534" height="408" rx="12" fill="{c["lining"]}" stroke="{line}" stroke-width="1.5"/>'
         f'<rect x="618" y="118" width="534" height="408" rx="12" fill="{c["lining"]}" stroke="{line}" stroke-width="1.5"/>',
         # the zip pull, hanging off the right edge
         f'<rect x="1164" y="300" width="14" height="44" rx="5" fill="{c["metal"]}" stroke="{ink}" stroke-width="2"/>']
    # the lid: a sewn cross patch, the words, and the patient's monitor
    p.append(f'<rect x="64" y="134" width="40" height="40" rx="8" fill="{c["strap"]}" stroke="{ink}" stroke-width="2"/>'
             f'<path d="M84 142v24M72 154h24" stroke="#fff" stroke-width="7" stroke-linecap="round"/>'
             + text(116, 151, 'lb', 'A PC that will not start') + text(116, 169, 'xs', 'the patient')
             + ''.join(text(64, 202 + i * 18, 'cp', s) for i, s in enumerate((
                 'Plug the stick in and boot from it:', 'the boot menu key is often F12,', 'F10 or Esc. The rescue system',
                 'runs from the stick, so the PC\'s', 'own disk does not have to work.'))))
    p.append(f'<rect x="316" y="134" width="250" height="186" rx="12" fill="{t["wall"]}" stroke="{ink}" stroke-width="3"/>'
             f'<rect x="328" y="146" width="226" height="138" rx="5" fill="#0b1220"/>'
             f'<path d="M338 184H544M338 230H544M338 264H544" stroke="#1f2d40" stroke-width="1"/>'
             f'<g class="fl"><text x="338" y="166" style="{mono};font-size:10px;fill:#f87171">No boot device</text>'
             f'<path d="M338 230H544" fill="none" stroke="#f87171" stroke-width="2.4"/></g>'
             f'<g class="al"><text x="338" y="166" style="{mono};font-size:10px;fill:#4ade80">Booted from the USB stick</text>'
             f'<path d="{beat}" fill="none" stroke="#4ade80" stroke-width="2.4" stroke-linejoin="round" stroke-linecap="round"/>'
             f'<path d="M530 160c-4-7-14-3-10 5l10 10l10-10c4-8-6-12-10-5z" fill="#f87171" class="pulse"/></g>'
             f'<circle cx="340" cy="302" r="5" fill="{c["ok"]}"/>'
             + ''.join(f'<rect x="{x}" y="296" width="26" height="12" rx="3" fill="{t["wall2"]}" stroke="{line}"/>' for x in (460, 492, 524))
             + f'<rect x="562" y="226" width="12" height="20" fill="{c["metal"]}" stroke="{ink}" stroke-width="1.5"/>')
    # the writers, held under one elastic strap
    p.append(text(64, 358, 'lb', 'The USB writers') + text(190, 358, 'cp', 'put a rescue system on the stick'))
    for i, (name, lines) in enumerate(KIT_WRITERS):
        x, held = 58 + i * 104, name != 'dd'
        p.append(f'<rect x="{x}" y="372" width="98" height="140" rx="8" fill="{c["pocket"]}" stroke="{line}" stroke-width="1.5"'
                 + ('' if held else ' stroke-dasharray="5 4"') + '/>'
                 + (f'<circle cx="{x + 82}" cy="496" r="8" fill="{c["ok"]}"/>'
                    f'<path d="M{x + 78} 496l3 3l5 -7" fill="none" stroke="{c["pocket"]}" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>'
                    if held else '')
                 + f'<text x="{x + 9}" y="429" class="sm" style="{mono};font-size:{11 if len(name) > 10 else 12.5}px">{esc(name)}</text>'
                 + ''.join(f'<text x="{x + 9}" y="{452 + j * 16}" class="xs" style="fill:{ink if held else c["warn"]}">{esc(s)}</text>'
                           for j, s in enumerate(lines)))
    p.append(f'<rect x="50" y="384" width="530" height="16" rx="3" fill="{c["strap"]}" stroke="{ink}" stroke-width="1.5"/>'
             f'<path d="M56 392H574" stroke="#fff" stroke-width="1" stroke-dasharray="3 5" opacity=".6"/>')
    # the tray: the stick in its own pocket
    p.append(f'<rect x="630" y="130" width="510" height="118" rx="8" fill="{c["pocket"]}" stroke="{line}" stroke-width="1.5"/>'
             f'<rect x="650" y="180" width="28" height="28" fill="{c["metal"]}" stroke="{ink}" stroke-width="2"/>'
             f'<path d="M658 188h5v5h-5zM658 196h5v5h-5z" fill="{ink}" opacity=".55"/>'
             f'<rect x="678" y="168" width="112" height="52" rx="9" fill="{t["tab"]}" stroke="{ink}" stroke-width="3"/>'
             f'<text x="734" y="199" class="m" style="font:700 14px system-ui,sans-serif;fill:#1f2328">USB</text>'
             + text(812, 154, 'lb', 'The stick')
             + ''.join(text(812, 174 + i * 17, 'cp', s) for i, s in enumerate((
                 'A writer puts a rescue system on it. Writing', 'erases the stick: check which drive it is first',
                 '(lsblk on Linux). With Ventoy, copy several', 'ISO files on and pick one when the PC starts.'))))
    # one vial per rescue image
    for i, (name, size, lines, a) in enumerate(KIT_VIALS):
        x = 630 + i * 173
        cx, acc = x + 82, ACCENTS[a % len(ACCENTS)]
        p.append(f'<rect x="{x}" y="258" width="164" height="234" rx="8" fill="{c["pocket"]}" stroke="{line}" stroke-width="1.5"/>'
                 f'<rect x="{cx - 20}" y="290" width="40" height="76" rx="8" fill="{c["glass"]}" stroke="{ink}" stroke-width="2.4"/>'
                 f'<rect x="{cx - 17}" y="318" width="34" height="45" rx="6" fill="{acc}" class="rise" style="animation-delay:{i * .25:.2f}s"/>'
                 f'<rect x="{cx - 20}" y="330" width="40" height="18" fill="{c["glass"]}" stroke="{ink}" stroke-width="1.2"/>'
                 f'<text x="{cx}" y="343" class="m" style="font:700 9px system-ui,sans-serif;fill:{ink}">ISO</text>'
                 f'<rect x="{cx - 14}" y="270" width="28" height="20" rx="4" fill="{c["metal"]}" stroke="{ink}" stroke-width="2"/>'
                 + text(cx, 390, 'lb m', name) + text(cx, 406, 'xs m', size)
                 + ''.join(text(cx, 428 + j * 16, 'cp m', s) for j, s in enumerate(lines)))
    p.append(f'<text x="885" y="514" class="xs m">On the Ark: the <tspan style="{mono}">installers/rescue/</tspan> folder (OS installers)</text>')
    # the stick goes into the PC: a dotted lead across the fold, and the traveller
    p.append(f'<path d="{lead}" class="ld" style="stroke:{ink};stroke-width:2"/>'
             f'<g class="go plug" style="offset-path:path(\'{lead}\')"><rect x="-16" y="-7" width="10" height="14" fill="{c["metal"]}" stroke="{ink}" stroke-width="1.5"/>'
             f'<rect x="-6" y="-10" width="26" height="20" rx="4" fill="{t["tab"]}" stroke="{ink}" stroke-width="2"/></g>')
    p.append('</g>')
    return ''.join(p)


LOCK = {   # stone, water and the two kinds of barge
    'dark': dict(stone='#5b6472', stone2='#434b57', mortar='#2c333d', bed='#1a2633', gate='#6e4722',
                 seal='#e05a4f', sealed='#8b6b3e', open='#2f5d46', page='#eadfc6', foreign='#3d4f7a', warn='#fdba74'),
    'light': dict(stone='#b8b0a2', stone2='#9d9483', mortar='#7d7566', bed='#8a9b6e', gate='#8a5626',
                  seal='#b42318', sealed='#c89a5a', open='#2f7d55', page='#fff8e7', foreign='#5b6fa6', warn='#9a3412'),
}


def barge(x, wl, w, t, c, kind, label):
    """A barge floating with its waterline at wl, centred on x. kind: sealed (a crate with a wax
    seal), open (the crate opened into a shelf of pages, with a padlock: archived) or foreign."""
    ink = t['ink']
    hull = c['foreign'] if kind == 'foreign' else t['wood2']
    p = [f'<path d="M{x - w / 2} {wl - 14}h{w}l-14 24h{-(w - 28)}Z" fill="{hull}" stroke="{ink}" stroke-width="2"/>']
    top = wl - 14
    if kind == 'sealed':
        p.append(f'<rect x="{x - w / 2 + 12}" y="{top - 40}" width="{w - 24}" height="40" rx="3" fill="{c["sealed"]}" stroke="{ink}" stroke-width="2"/>'
                 f'<path d="M{x - w / 2 + 12} {top - 20}h{w - 24}" stroke="{ink}" stroke-width="1.2" opacity=".5"/>'
                 f'<circle cx="{x}" cy="{top - 20}" r="9" fill="{c["seal"]}" stroke="{ink}" stroke-width="1.5"/>')
    elif kind == 'open':
        p.append(f'<rect x="{x - w / 2 + 12}" y="{top - 44}" width="{w - 24}" height="44" rx="3" fill="{c["open"]}" stroke="{ink}" stroke-width="2"/>'
                 + ''.join(f'<rect x="{x - w / 2 + 18 + i * 11}" y="{top - 38 + (i % 3) * 2}" width="8" height="{32 - (i % 3) * 2}" fill="{c["page"]}"/>'
                           for i in range(int((w - 40) / 11)))
                 + f'<g transform="translate({x + w / 2 - 22} {top - 52})"><path d="M-5 0v-5a5 5 0 0 1 10 0v5" fill="none" stroke="{ink}" stroke-width="2"/>'
                   f'<rect x="-8" y="0" width="16" height="12" rx="2" fill="{t["tab"]}" stroke="{ink}" stroke-width="1.5"/></g>')
    else:
        p.append(f'<rect x="{x - w / 2 + 12}" y="{top - 34}" width="{w - 24}" height="34" rx="3" fill="{c["foreign"]}" stroke="{ink}" stroke-width="2"/>'
                 f'<path d="M{x} {top - 34}v-34" stroke="{ink}" stroke-width="2"/><path d="M{x} {top - 68}h24l-6 7l6 7h-24Z" fill="{t["roof"]}" stroke="{ink}" stroke-width="1.5"/>')
    if label:
        p.append(f'<text x="{x}" y="{wl + 28}" class="xs m h" style="fill:{ink};font-family:ui-monospace,Menlo,Consolas,monospace">{esc(label)}</text>')
    return ''.join(p)


def lock(t, theme, h):
    """The source bundles go into Gitea: a canal lock in side elevation. Sealed barges (the
    bundles) wait in the low basin; the check house stops any without good papers; the lock
    raises the rest to the harbour (Gitea), where each is moored open and padlocked."""
    c = LOCK[theme]
    ink, line = t['ink'], t['line']
    rnd = random.Random(387)
    lo, hi, floor = 470, 330, 540           # lower water, upper water, the chamber floor
    rise = lo - hi
    p = [sky(t, h, rnd, theme, (1000, 48, 24), stars=30, horizon=.4),
         '<style>.lw{transform-box:fill-box;transform-origin:50% 100%;animation:lw 10s ease-in-out infinite}'
         f'@keyframes lw{{0%,18%{{transform:scaleY({(floor - lo) / (floor - hi):.3f})}}62%,100%{{transform:none}}}}'
         f'.lift{{animation:lift 10s ease-in-out infinite}}@keyframes lift{{0%,18%{{transform:translateY({rise}px)}}62%,100%{{transform:none}}}}'
         '.stamp{transform-box:fill-box;transform-origin:50% 0;animation:stamp 10s ease-in-out infinite}'
         '@keyframes stamp{0%,4%,12%,100%{transform:none}8%{transform:translateY(10px)}}</style>',
         '<g clip-path="url(#page)">']
    # the ground: low on the left, a raised bank on the right; stone lock walls between
    p.append(f'<path d="M0 {floor}H430V{h}H0Z" fill="{t["ground"]}"/>'
             f'<path d="M640 420H{W}V{h}H640Z" fill="{t["ground"]}"/>'
             f'<rect x="0" y="{lo}" width="418" height="{floor - lo}" fill="{t["water"]}"/>'
             f'<rect x="652" y="{hi}" width="{W - 652}" height="{420 - hi}" fill="{t["water"]}"/>'
             f'<rect x="430" y="{floor}" width="210" height="{h - floor}" fill="{c["bed"]}"/>')
    for x0 in (404, 640):   # the two lock walls, coursed stone
        p.append(f'<rect x="{x0}" y="{hi - 16}" width="26" height="{floor - hi + 16}" fill="{c["stone"]}" stroke="{c["mortar"]}" stroke-width="1.5"/>'
                 + ''.join(f'<path d="M{x0} {y}h26" stroke="{c["mortar"]}" stroke-width="1"/>' for y in range(hi + 4, floor, 20)))
    # the chamber's water rises (at rest: full), and the barge in it with it
    p.append(f'<rect x="430" y="{hi}" width="210" height="{floor - hi}" fill="{t["water2"]}" class="lw"/>'
             f'<g class="lift">{barge(535, hi, 150, t, c, "sealed", "")}</g>')
    # gates: the lower one shut behind the barge, the upper one open (swung back, drawn thin)
    p.append(f'<rect x="424" y="{hi - 30}" width="10" height="{floor - hi + 30}" fill="{c["gate"]}" stroke="{ink}" stroke-width="1.5"/>'
             f'<path d="M429 {hi - 30}l-24 -18" stroke="{ink}" stroke-width="3" stroke-linecap="round"/>'
             f'<rect x="636" y="{hi - 30}" width="10" height="{420 - hi + 30}" fill="{c["gate"]}" stroke="{ink}" stroke-width="1.5" opacity=".55"/>')
    # the check house on the lock wall, its stamp coming down on each set of papers
    p.append(f'<rect x="300" y="{hi - 76}" width="96" height="60" fill="{t["wall"]}" stroke="{line}" stroke-width="1.5"/>'
             f'<path d="M292 {hi - 76}L348 {hi - 104}L404 {hi - 76}Z" fill="{t["roof"]}"/>'
             f'<rect x="312" y="{hi - 62}" width="22" height="18" rx="2" fill="{t["lit"]}" class="tw"/>'
             f'<g class="stamp"><rect x="354" y="{hi - 64}" width="14" height="22" fill="{t["wood2"]}"/>'
             f'<rect x="346" y="{hi - 44}" width="30" height="10" rx="2" fill="{c["seal"]}" stroke="{ink}" stroke-width="1.2"/></g>'
             f'<rect x="300" y="{hi - 16}" width="104" height="16" fill="{c["stone2"]}"/>')
    # the shelf: sealed bundles waiting low; one turned away to the side, with its reason
    for x, lab in ((180, 'owner/repo.bundle'), (325, 'owner/tool.bundle')):
        p.append(barge(x, lo, 130, t, c, 'sealed', lab))
    p.append(f'<g opacity=".85">{barge(56, lo, 76, t, c, "sealed", "")}</g>'
             f'<path d="M40 {lo - 50}l32 -26m0 26l-32 -26" stroke="{c["warn"]}" stroke-width="4" stroke-linecap="round"/>'
             f'<text x="56" y="{lo + 28}" class="xs m h" style="fill:{c["warn"]}">turned away</text>')
    # the harbour: repos moored open and padlocked (archived), and one boat that is not ours
    for x, lab in ((740, 'mirror/owner--repo'), (900, 'mirror/owner--tool')):
        p.append(barge(x, hi, 140, t, c, 'open', lab))
    p.append(barge(1070, hi, 110, t, c, 'foreign', 'not ours'))
    # captions: three panels on the sky, one per place
    cards = (
        (40, 100, 330, 'THE SHELF', ('Sealed git bundles, one per repo:', 'git_bundle_mirror.py wrote them.', 'Any without good papers stays:', 'no .source.json, a size or sha256', 'that differs, or one git cannot read.')),
        (390, 100, 380, 'THE LOCK', ('At most 20 per cycle, in turn:', '1 make the repo in the mirror organisation', '2 push its branches and tags', '3 archive it: read-only', 'A newer bundle comes back through.')),
        (790, 100, 370, 'THE HARBOUR: GITEA', ('Browse at /app/gitea/mirror.', 'Clone from any laptop on the LAN.', 'A repo the importer did not make', 'is never touched. Unchanged bundles', 'cost one look and no changes.')),
    )
    for x, y, w, head, lines in cards:
        p.append(f'<rect x="{x}" y="{y}" width="{w}" height="118" rx="10" fill="{t["halo"]}" stroke="{line}" stroke-width="1.5" opacity=".94"/>'
                 f'<text x="{x + 14}" y="{y + 22}" class="ch">{esc(head)}</text>'
                 + ''.join(f'<text x="{x + 14}" y="{y + 42 + i * 17}" class="cp" style="fill:{ink}">{esc(s)}</text>' for i, s in enumerate(lines)))
    # the clone command, painted on the harbour wall
    p.append(f'<text x="926" y="{h - 70}" class="sm m h" style="font-family:ui-monospace,Menlo,Consolas,monospace">'
             f'git clone http://&lt;ark&gt;:3000/app/gitea/mirror/owner--repo.git</text>'
             f'<text x="926" y="{h - 48}" class="xs m h" style="fill:{ink}">a read-only copy: clone it, then push your work somewhere else</text>'
             f'<text x="215" y="{h - 30}" class="xs m h" style="fill:{ink}">switched on with VALARK_GITEA_IMPORT=1</text>')
    p.append('</g>')
    return ''.join(p)


SCENES = {
    'voyage': dict(
        chapter='Chapter 1', title='One Ark, end to end', h=560, draw=voyage,
        desc='A landscape. On the left a cloud, the internet while it lasts, rains books (Wikipedia and more), AI models, '
             'and apps and installers into an ark on a hill. On the Ark the Librarian picks what fits, one disk holds it '
             'all, and the loop mends it every 30 minutes. A road leads down to a village, your network, which gets the '
             'web UI in any browser and plain pages on a file share, with no internet needed.',
        used=['docs/HOW-IT-WORKS.md']),
    'hold': dict(
        chapter='Chapter 2', title='Filling the hold', h=560, draw=hold,
        desc="A ship's hold in cutaway, filling from the keel up. 1: grid-down essentials (water, medicine, a pocket "
             'Wikipedia, a tiny assistant). 2: apps and tools, mirrored next, each within a share of the space. 3: the '
             'library (Wikipedia and other ZIMs, Lastbook\'s books and maps, installers). 4: AI models, after the whole library is planned. '
             'The top stays empty: the reserve, by default 2% of the disk or 50 GB, whichever is larger. A crane lowers crates in: '
             'one of each kind first, then the most value per byte. Ask for something specific and, if it needs room, the '
             'least valuable unpinned item is removed.',
        used=['docs/HOW-IT-WORKS.md']),
    'watch': dict(
        chapter='Chapter 3', title='The night watch', h=520, draw=watch,
        desc='A watchman with a lantern walks a wall of twelve towers every 30 minutes and after every reboot, lighting '
             'each as it is checked: ' + '; '.join(f'{label} ({cap})' for _, label, cap in WATCH) + '.',
        used=['docs/HOW-IT-WORKS.md']),
    'book': dict(
        chapter='Chapter 4', title='Two ways in', h=560, draw=book,
        desc='An open book. Left page, the side door: the Librarian writes plain HTML pages onto the data disk; open them '
             'on any device from an SMB or NFS share or a USB stick, with no server needed; read-only, to browse the '
             'catalog and copy what you need. Right page, the front door: with the Ark switched on, its web server shows '
             'the whole library in a browser to phones and laptops nearby; request more and ask the assistant, plus '
             'chat and mail if those services are switched on; open to your LAN and tailnet, never to the internet. Both work with no internet at all.',
        used=['docs/HOW-IT-WORKS.md']),
    'strip': dict(
        chapter='Chapter 5', title='One tap, four panels', h=560, draw=strip,
        desc='A four-panel comic strip. ' + ' '.join(
            f'{i + 1}: {title} ({nar.lower()}): {", ".join(lines)}.' for i, (nar, title, lines, _) in enumerate(STRIP)),
        used=['docs/HOW-IT-WORKS.md']),
    'island': dict(
        chapter='Chapter 6', title='The island and the sea', h=600, draw=island,
        desc='A map of an island. In the middle a keep: the box itself, always the Admin. Around it, inside a wall, your '
             'network (the LAN and your tailnet): people browse and read the library and request more with one tap, '
             'both if the Use Mode allows; the admin passcode opens the keep for settings, repair and moderation. Outside the '
             'wall is the sea, the internet: ships come near and are refused: no library and no changes. A sign gives '
             'the Use Mode: Open, Passworded or Accounts; the Admin chooses who gets in, and a new box starts Open.',
        used=['docs/HOW-IT-WORKS.md']),
    'trail': dict(
        chapter='Chapter 7', title='The trail to a working Ark', h=560, draw=trail,
        desc='A trail of eight stepping stones across the hills, the setup screens in order: '
             + '; '.join(f'{i + 1} {label} ({cap})' for i, (_, _, _, label, cap) in enumerate(TRAIL))
             + '. The setup code step is skipped on the box itself. At the flag the first fill starts; install the loop to '
               'keep it filling and healthy around the clock.',
        used=['docs/HOW-IT-WORKS.md']),
    'cork': dict(
        chapter='Chapter 8', title='The village noticeboard', h=560, draw=cork,
        desc='A cork noticeboard with a note pinned for each community service: '
             + '; '.join(f'{title} ({l1} {l2})' for _, title, l1, l2, _, _ in NOTES)
             + '. A wider note says how they switch on: name the ones you want in .env (VALARK_SERVICES); the '
               'loop starts them and keeps them running, and Start on the Community page starts one now; each runs on the box and opens inside the web UI, for '
               'your network only.',
        used=['docs/HOW-IT-WORKS.md']),
    'belt': dict(
        chapter='Chapter 9', title='The sorting machine', h=560, draw=belt,
        desc='A conveyor belt carries new files from the uploads folder (a folder you choose) through a scanner: a local model that checks text '
             'and images on the box, with nothing sent anywhere. Clean files leave by the upper chute and stay shared. '
             'Files that are flagged, that the model is unsure about, or that hit an error leave by the lower chute into '
             'quarantine: set aside, not deleted, until the Admin reviews them and removes or dismisses each. '
             'The file drop and mail keep their own stores, which this does not sweep.',
        used=['docs/HOW-IT-WORKS.md']),
    'stars': dict(
        chapter='Chapter 10', title='The constellation', h=600, draw=stars,
        desc='A star chart. The brightest star is the Ark, with one data disk. Lines join it to the machines around it: '
             'a syncing peer (Syncthing copies models and content, P2P), a GPU machine (runs the models over an NFS '
             'export), any laptop (static pages from a file share), and its own source (a bundle and bootstrap.sh, which it '
             'copies itself). From that source a new machine installs with curl bootstrap.sh, offline, and becomes another '
             'Ark, which fills up when it is online. No internet between them.',
        used=['docs/HOW-IT-WORKS.md']),
    'blueprint': dict(
        chapter='The developer stack', title='The parts sheet', h=866, draw=blueprint,
        desc='A blueprint: a blue drafting sheet with a fine grid. Every developer-stack project that has an offline '
             'guide is drawn as a part in outline (white on blue in the dark theme, blue on a pale cyanotype in the light one), '
             'under the group name the page filters by: '
             + '; '.join(f'{group} ({", ".join(name for _, name, _ in tools)})' for group, tools in SHEET)
             + '. A dimension line under each group counts its guides. A lit lamp beside a part means it has a run '
               'check; a dashed ring means guide only (Temurin JDK, Git for Windows, KeePassXC, Ventoy, Rufus and balenaEtcher: a window app, '
               'another system, or too big to try). Detail A is the test bench, "does it run?": the newest copy for '
               'this box is unpacked on the bench, run with a time limit, then thrown away; nothing is installed; a pass '
               'is remembered for a week and a failure shows on the Health page. The title block in the corner names the '
               'sheet, data/dev-stack.tsv, one line per project: add a line and its card appears; none is hand-made.',
        used=['docs/LIBRARIAN.md']),
    'press': dict(
        chapter='The document toolchain', title='The print shop', h=560, draw=press,
        desc='The inside of a print shop, cut open like a doll\'s house: one room with a panelled back wall, a window, '
             'a hanging lamp and a board floor. On a desk at the left lie your notes: plain text, written in any editor. A sheet goes into '
             'pandoc, a cabinet with turning gears, which converts Markdown, HTML, Word and dozens more formats, in or out. '
             'Finished pages hang on a drying line: DOCX, HTML and EPUB come straight from pandoc. For a PDF, pandoc passes '
             'the sheet along a rail as typst markup to typst, a screw press, which lays out the pages and writes the PDF. '
             'A sign in the shop says what works with no internet (each is a single program, and typst carries its own '
             'fonts) and what is not mirrored yet: typst @preview packages and templates, which you carry over by hand, or do '
             'without.',
        used=['docs/TOOLS.md']),
    'bench': dict(
        chapter='Flashing a board', title='The bench, from above', h=560, draw=bench,
        desc='A workbench seen from straight above. On the left lies a laptop; its screen shows the command '
             'esptool write-flash <address> firmware.bin (the address comes with the firmware; it is not always 0x0), '
             'a progress bar and "Hash of data verified". A USB cable crosses the '
             'bench to a development board drawn large on a mat, and small squares, the firmware, travel down the cable. '
             'On the board: the USB socket, the chip esptool writes to (an ESP32 or ESP8266), two rows of pins that light in '
             'turn, the EN and BOOT buttons (if it will not connect: hold BOOT, tap EN, let go) and an LED that blinks: '
             'esptool restarts the board and the firmware runs. With a ready firmware .bin file this needs no compiler, '
             'no board core and no internet. A parts tray on the right is what the Ark holds: '
             + '; '.join(f'{name} ({"; ".join(lines) if held else " ".join(lines).rstrip(".")})' for _, held, name, lines in BENCH_TRAY) + '.',
        used=['docs/TOOLS.md']),
    'kit': dict(
        chapter='A rescue USB stick', title='The rescue kit', h=560, draw=kit,
        desc='A first-aid pocket case, unzipped and opened flat: the lid on the left, the tray on the right. In the lid, '
             'the patient: a PC that will not start, drawn as a small monitor whose flat red line ("No boot device") '
             'becomes a green heartbeat ("Booted from the USB stick") once the stick is plugged in. Plug the stick in and '
             'boot from it (the boot menu key is often F12, F10 or Esc); the rescue system runs from the stick, so the '
             'PC\'s own disk does not have to work. Under an elastic strap sit the USB writers: '
             + ' '.join(f'{name}: {" ".join(lines)}' for name, lines in KIT_WRITERS)
             + ' The first four are mirrored in the developer stack. In the tray, the stick in its own pocket: a writer '
               'puts a rescue system on it; writing erases the stick, so check which drive it is first (lsblk on Linux); '
               'with Ventoy, copy several ISO files on and pick one when the PC starts. Below it, one vial per rescue '
               'image: ' + ' '.join(f'{name} ({size}): {" ".join(lines)}' for name, size, lines, _ in KIT_VIALS)
             + ' On the Ark they are in the installers/rescue/ folder, with the other OS installers.',
        used=['docs/TOOLS.md']),
    'lock': dict(
        chapter='Source bundles in Gitea', title='The lock to the harbour', h=600, draw=lock,
        desc='A canal lock seen from the side. On the left, low water: the shelf, where sealed barges wait, one per '
             'git bundle that git_bundle_mirror.py wrote. A check house on the lock wall stamps each one; a barge with no '
             'valid .source.json, a size or sha256 that differs from it, or a bundle git cannot read in full is turned '
             'away and stays on the shelf. In the lock the water rises and lifts the next barge: at most 20 per cycle, '
             'each repo is made in the mirror organisation, its branches and tags are pushed, and it is archived, so it '
             'is read-only. On the right, high water: the harbour, Gitea, where each repo is moored open with a padlock. '
             'Browse it at /app/gitea/mirror and clone it from a laptop on the LAN with git clone '
             'http://<ark>:3000/app/gitea/mirror/owner--repo.git. A boat the importer did not make is never touched; '
             'a newer bundle comes back through the lock; an unchanged one costs one look and no changes. It is '
             'switched on with VALARK_GITEA_IMPORT=1.',
        used=['docs/COMMUNITY.md']),
}


def render(sid, spec, theme):
    t = THEMES[theme]
    h = spec['h']
    title = f"Val Ark: {spec['title']}"
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {h}" width="{W}" height="{h}" role="img" '
            f'aria-label="{esc(title)}"><title>{esc(title)}</title><desc>{esc(spec["desc"])}</desc>'
            f'<style>{css(t)}</style>{spec["draw"](t, theme, h)}'
            f'<text x="56" y="46" class="ch h">{esc(spec["chapter"])}</text>'
            f'<text x="56" y="82" class="tt h">{esc(spec["title"])}</text></svg>\n')


def build():
    return {f'{s}-{th}.svg': render(s, spec, th) for s, spec in SCENES.items() for th in THEMES}


def main(argv):
    files = build()
    if '--list' in argv:
        for s, spec in SCENES.items():
            print(f"{s}\t{', '.join(spec['used'])}")
        return 0
    if '--check' in argv:
        bad = [n for n, body in files.items() if not (OUT / n).is_file() or (OUT / n).read_bytes() != body.encode()]
        extra = sorted(p.name for p in OUT.glob('*.svg') if p.name not in files) if OUT.is_dir() else []
        for n in bad:
            print(f'stale or missing: docs/img/story/{n}')
        for n in extra:
            print(f'not produced by the generator: docs/img/story/{n}')
        unused = [(s, md) for s, spec in SCENES.items() for md in spec['used']
                  if f'story/{s}-light.svg' not in ((ROOT / md).read_text(errors='replace') if (ROOT / md).is_file() else '')]
        for s, md in unused:
            print(f'{md} is listed in used= for {s} but does not embed it')
        if bad or extra:
            print('run: python3 scripts/docs/story_art.py')
        if bad or extra or unused:
            return 1
        print(f'ok: {len(files)} story SVGs match the generator')
        return 0
    OUT.mkdir(parents=True, exist_ok=True)
    for n, body in files.items():
        (OUT / n).write_bytes(body.encode())
    print(f'wrote {len(files)} SVGs to docs/img/story/')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
