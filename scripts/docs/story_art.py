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
then embed it as a light/dark <picture>. A used= entry 'site:<section>' (or 'site:home')
means the static browse site (scripts/lib/static_site.py) heads that page with the scene
instead (#424); --check holds both sides to it, so a scene may serve the site alone. Every scene must be complete at rest: with
animations off (prefers-reduced-motion) the whole picture still shows, and only the
travellers (class "go") disappear. Check each new scene in a browser in both themes.
"""
import math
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
    ('dev-tools', (('book', 'KeePassXC', True), ('board', 'Ventoy', False), ('disk', 'Rufus', False), ('play', 'balenaEtcher', False),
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
         '@keyframes stamp{0%,4%,12%,100%{transform:none}8%{transform:translateY(10px)}}'
         # the upper gate: shut while the water is low, open once it is level. At rest (no
         # animation) the shut gate is hidden and the open one shows: the finished picture.
         '.gs{opacity:0;animation:gs 10s linear infinite}@keyframes gs{0%,60%{opacity:1}64%,100%{opacity:0}}'
         '.gp{animation:gp 10s linear infinite}@keyframes gp{0%,60%{opacity:0}64%,100%{opacity:1}}</style>',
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
             f'<rect x="630" y="{hi - 30}" width="10" height="{420 - hi + 30}" fill="{c["gate"]}" stroke="{ink}" stroke-width="1.5" class="gs"/>'
             f'<g class="gp"><rect x="630" y="{hi - 30}" width="10" height="26" fill="{c["gate"]}" stroke="{ink}" stroke-width="1.5"/>'
             f'<path d="M635 {hi - 30}l24 -18" stroke="{ink}" stroke-width="3" stroke-linecap="round"/></g>')
    # the check house, on a stone slab carried by two piers down to the basin floor; its stamp
    # comes down on each set of papers
    p.append(''.join(f'<rect x="{x}" y="{hi}" width="10" height="{floor - hi}" fill="{c["stone2"]}" stroke="{c["mortar"]}" stroke-width="1.2"/>'
                     for x in (336, 392))
             + f'<rect x="328" y="{hi - 16}" width="76" height="16" fill="{c["stone2"]}" stroke="{c["mortar"]}" stroke-width="1.2"/>'
             f'<rect x="334" y="{hi - 72}" width="64" height="56" fill="{t["wall"]}" stroke="{line}" stroke-width="1.5"/>'
             f'<path d="M326 {hi - 72}L366 {hi - 98}L406 {hi - 72}Z" fill="{t["roof"]}"/>'
             f'<rect x="342" y="{hi - 60}" width="18" height="16" rx="2" fill="{t["lit"]}" class="tw"/>'
             f'<g class="stamp"><rect x="374" y="{hi - 62}" width="10" height="20" fill="{t["wood2"]}"/>'
             f'<rect x="366" y="{hi - 44}" width="26" height="9" rx="2" fill="{c["seal"]}" stroke="{ink}" stroke-width="1.2"/></g>')
    # the shelf: sealed bundles waiting low; one turned away to the side, with its reason
    for x, lab in ((140, 'owner/repo.bundle'), (276, 'owner/tool.bundle')):
        p.append(barge(x, lo, 100, t, c, 'sealed', lab))
    p.append(f'<g opacity=".85">{barge(44, lo, 64, t, c, "sealed", "")}</g>'
             f'<path d="M28 {lo - 50}l32 -26m0 26l-32 -26" stroke="{c["warn"]}" stroke-width="4" stroke-linecap="round"/>'
             f'<text x="44" y="{lo + 46}" class="xs m h" style="fill:{c["warn"]}">turned away</text>')
    # the harbour: repos moored open and padlocked (archived), and one boat that is not ours
    for x, lab in ((740, 'mirror/owner--repo'), (900, 'mirror/owner--tool')):
        p.append(barge(x, hi, 140, t, c, 'open', lab))
    p.append(barge(1070, hi, 110, t, c, 'foreign', 'not ours'))
    # captions: three panels on the sky, one per place
    cards = (
        (40, 100, 330, 'THE SHELF', ('Sealed git bundles, one per repo:', 'git_bundle_mirror.py wrote them.', 'Any without good papers stays:', 'no .source.json, a size or sha256', 'that differs, or one git cannot read.')),
        (390, 100, 380, 'THE LOCK', ('At most 20 per cycle, in turn:', '1 make the repo in the mirror organisation', '2 push its branches and tags', '3 archive it: read-only', 'A newer bundle comes back through.')),
        (790, 100, 370, 'THE HARBOUR: GITEA', ('Browse at /app/gitea/mirror. Open mode:', 'clone from any laptop on the LAN.', 'Passworded or Accounts: browse signed in,', 'clone on the box itself.', 'Repos it did not make: never touched.')),
    )
    for x, y, w, head, lines in cards:
        p.append(f'<rect x="{x}" y="{y}" width="{w}" height="118" rx="10" fill="{t["halo"]}" stroke="{line}" stroke-width="1.5" opacity=".94"/>'
                 f'<text x="{x + 14}" y="{y + 22}" class="ch">{esc(head)}</text>'
                 + ''.join(f'<text x="{x + 14}" y="{y + 42 + i * 17}" class="cp" style="fill:{ink}">{esc(s)}</text>' for i, s in enumerate(lines)))
    # the clone command, painted on the harbour wall
    p.append(f'<text x="926" y="{h - 70}" class="sm m h" style="font-family:ui-monospace,Menlo,Consolas,monospace">'
             f'git clone http://&lt;ark&gt;:3000/app/gitea/mirror/owner--repo.git</text>'
             f'<text x="926" y="{h - 48}" class="xs m h" style="fill:{ink}">Open mode, from a laptop: a read-only copy, so push your work somewhere else</text>'
             f'<text x="215" y="{h - 30}" class="xs m h" style="fill:{ink}">switched on with VALARK_GITEA_IMPORT=1</text>')
    p.append('</g>')
    return ''.join(p)


# ------------------------------------------------- the browse site's own sections (#424)
MONO = "font-family:ui-monospace,'SF Mono',Menlo,Consolas,monospace"

GLASS = {   # the glasshouse: pane tint, frame, bench, soil, leaves, and one pot colour per file format
    'dark': dict(pane='#9cc7e8', frame='#9fb3c8', bench='#6e4722', soil='#3b2a1c', leaf='#4ade80', leaf2='#22a35a',
                 pots=('#c2553a', '#2f8f88', '#7c6fd0'), tray='#4a3826', drop='#7dd3fc'),
    'light': dict(pane='#ffffff', frame='#5f7186', bench='#9a6a3a', soil='#6b4a2e', leaf='#2f9e55', leaf2='#1f7a3f',
                  pots=('#c2553a', '#2f7f79', '#6b5fb5'), tray='#b98a5a', drop='#3b82f6'),
}
GLASS_BEDS = (  # (format, how it runs, pots: (task, height))
    ('GGUF', 'runs in llama.cpp', (('text', 70), ('vision', 54), ('text', 86))),
    ('safetensors', 'transformers, vLLM', (('voice', 58), ('image gen', 76), ('speech', 64))),
    ('ONNX', 'runs in ONNX Runtime', (('voice', 66), ('speech', 52), ('embeddings', 60))),
)


def plant(x, y, hgt, c, delay):
    """A pot standing on (x, y) with a stem of hgt and paired leaves; it sways."""
    leaves = ''.join(f'<ellipse cx="{x + s * 11}" cy="{y - 30 - k * 16}" rx="12" ry="5" fill="{c["leaf"] if s > 0 else c["leaf2"]}" '
                     f'transform="rotate({s * -28} {x + s * 11} {y - 30 - k * 16})"/>'
                     for k in range(int((hgt - 20) / 16)) for s in (-1, 1))
    return (f'<g class="sway" style="transform-box:view-box;transform-origin:{x}px {y - 30}px;animation-delay:-{delay:.1f}s">'
            f'<path d="M{x} {y - 30}V{y - hgt - 20}" stroke="{c["leaf2"]}" stroke-width="3" stroke-linecap="round"/>{leaves}'
            f'<ellipse cx="{x}" cy="{y - hgt - 22}" rx="7" ry="10" fill="{c["leaf"]}"/></g>')


def pot(x, y, colour, c, ink):
    return (f'<path d="M{x - 22} {y - 34}H{x + 22}L{x + 16} {y}H{x - 16}Z" fill="{colour}" stroke="{ink}" stroke-width="2"/>'
            f'<rect x="{x - 25}" y="{y - 40}" width="50" height="9" rx="2" fill="{colour}" stroke="{ink}" stroke-width="2"/>'
            f'<ellipse cx="{x}" cy="{y - 40}" rx="21" ry="3" fill="{c["soil"]}"/>')


def glasshouse(t, theme, h):
    """AI models: a glasshouse in elevation. One pot per model repo, benched by file format
    (which says what runs it), a task tag on each; the weekly scout's seedlings outside."""
    c = GLASS[theme]
    ink, line = t['ink'], t['line']
    rnd = random.Random(31)
    x0, x1, top, apex, floor = 100, 900, 236, 128, 492
    mid = (x0 + x1) / 2
    roof = lambda x: top - (top - apex) * (1 - abs(x - mid) / (mid - x0))
    p = [sky(t, h, rnd, theme, (1104, 86, 24), stars=28, horizon=.4), '<g clip-path="url(#page)">',
         f'<path d="M0 {floor}H{W}V{h}H0Z" fill="{t["ground"]}"/>',
         f'<path d="M{x0} {floor}V{top}L{mid} {apex}L{x1} {top}V{floor}Z" fill="{c["pane"]}" fill-opacity=".16"/>']
    bars = ''.join(f'M{x} {roof(x):.0f}V{floor}' for x in range(x0, x1 + 1, 80))
    p.append(f'<path d="{bars}M{x0} 340H{x1}M{x0} {top}L{mid} {apex}L{x1} {top}" fill="none" stroke="{c["frame"]}" stroke-width="3"/>'
             f'<path d="M{x0} {floor}V{top}M{x1} {floor}V{top}" stroke="{c["frame"]}" stroke-width="6"/>'
             # a glint on the panes
             + ''.join(f'<path d="M{x + 14} {roof(x) + 30:.0f}l22 -22M{x + 14} {roof(x) + 46:.0f}l10 -10" stroke="#fff" stroke-width="2" opacity=".35"/>'
                       for x in range(x0, x1, 160)))
    # the sprinkler along the ridge bar, misting the benches
    p.append(f'<path d="M{x0 + 20} 262H{x1 - 20}" stroke="{c["frame"]}" stroke-width="4"/>')
    bw = (x1 - x0 - 40) / 3
    for i in range(8):   # the drops fall between the signs
        x = x0 + 20 + (i // 2) * bw + (i % 2) * 16 - 8
        p.append(f'<circle r="3" fill="{c["drop"]}" class="go" style="offset-path:path(\'M{x} 312V{floor - 60}\');'
                 f'animation-duration:2.6s;animation-delay:{(i * .37) % 2.6:.2f}s"/>')
    # the bench: one bed per file format
    p.append(f'<rect x="{x0 + 16}" y="440" width="{x1 - x0 - 32}" height="12" fill="{c["bench"]}" stroke="{ink}" stroke-width="2"/>'
             + ''.join(f'<path d="M{x} 452V{floor}" stroke="{c["bench"]}" stroke-width="7"/>' for x in (x0 + 34, mid, x1 - 34)))
    for b, (fmt, how, pots) in enumerate(GLASS_BEDS):
        bx = x0 + 20 + b * bw
        col = c['pots'][b]
        p.append(f'<rect x="{bx + bw / 2 - 86}" y="270" width="172" height="40" rx="6" fill="{t["cream"]}" stroke="{ink}" stroke-width="2"/>'
                 f'<path d="M{bx + bw / 2 - 60} 270V262M{bx + bw / 2 + 60} 270V262" stroke="{line}" stroke-width="1.5"/>'
                 f'<rect x="{bx + bw / 2 - 78}" y="276" width="12" height="12" rx="2" fill="{col}"/>'
                 f'<text x="{bx + bw / 2 - 60}" y="287" class="sm" style="{MONO};font-size:13px;fill:#1f2328">{esc(fmt)}</text>'
                 f'<text x="{bx + bw / 2 - 78}" y="303" class="xs" style="fill:#4b5563">{esc(how)}</text>')
        for k, (task, hg) in enumerate(pots):
            px = bx + 46 + k * (bw - 92) / 2
            p.append(plant(px, 440, hg, c, rnd.uniform(0, 5)) + pot(px, 440, col, c, ink)
                     + f'<rect x="{px - 38}" y="456" width="76" height="18" rx="9" fill="{t["halo"]}" stroke="{line}"/>'
                     + text(px, 469, 'xs m', task))
    p.append(text(mid, 514, 'lb h m', 'One pot per model: huggingface/<org>/<repo> is one card')
             + text(mid, 534, 'cp h m', 'Its model card gives the description, the licence and the task (the tag on the pot).'))
    # outside: the weekly scout's seedling tray on a potting table
    tx = 940
    p.append(f'<rect x="{tx}" y="388" width="226" height="12" fill="{c["bench"]}" stroke="{ink}" stroke-width="2"/>'
             f'<path d="M{tx + 18} 400V{floor}M{tx + 208} 400V{floor}" stroke="{c["bench"]}" stroke-width="7"/>'
             f'<rect x="{tx + 14}" y="362" width="198" height="26" rx="3" fill="{c["tray"]}" stroke="{ink}" stroke-width="2"/>')
    for k in range(5):
        sx = tx + 32 + k * 32
        p.append(f'<g class="pop" style="animation-delay:{k * .2:.1f}s"><path d="M{sx} 362v-16" stroke="{c["leaf2"]}" stroke-width="2.4"/>'
                 f'<ellipse cx="{sx - 6}" cy="346" rx="7" ry="3.5" fill="{c["leaf"]}" transform="rotate(-25 {sx - 6} 346)"/>'
                 f'<ellipse cx="{sx + 6}" cy="344" rx="7" ry="3.5" fill="{c["leaf"]}" transform="rotate(25 {sx + 6} 344)"/></g>')
    p.append(f'<circle cx="{tx + 196}" cy="350" r="11" fill="{t["tab"]}" stroke="{ink}" stroke-width="1.5"/>'
             f'<path d="M{tx + 190} 350l4 4l7 -8" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>'
             + text(tx + 113, 212, 'lb h m', 'The weekly scout')
             + ''.join(text(tx + 113, 232 + i * 17, 'cp h m', s) for i, s in enumerate((
                 'New models found on', 'Hugging Face each week', 'grow in models/scouted/', '<org>/<repo>. A stamp marks', 'a finished download.'))))
    p.append('</g>')
    return ''.join(p)


DRAWER = {   # the card catalogue: oak cabinet, brass label holders, cream cards
    'dark': dict(bg0='#141018', bg1='#221a16', oak='#7a5232', oak2='#5c3c22', brass='#d6a64a', card='#efe6d2',
                 card2='#d9ccb0', hole='#0d0a08', rule='#c2553a'),
    'light': dict(bg0='#f6efe2', bg1='#eadcc4', oak='#b07a45', oak2='#8a5a2e', brass='#c8962e', card='#fffdf6',
                  card2='#efe5cf', hole='#3b2a1a', rule='#c2553a'),
}
DRAWER_LABELS = ('Wikipedia', 'Medicine', 'Stack Exchange', 'Drinking water', 'Food', 'Knots',
                 'Survival', 'After a disaster', 'First aid', 'Lastbook', 'Maps', 'and more')


def drawer(t, theme, h):
    """Library: a card catalogue seen from the front, one drawer pulled out and drawn large.
    Each card is one ZIM file; its title, description and icon come from the file itself."""
    c = DRAWER[theme]
    ink, line = t['ink'], t['line']
    p = [f'<defs><linearGradient id="dbg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c["bg0"]}"/>'
         f'<stop offset="1" stop-color="{c["bg1"]}"/></linearGradient>'
         f'<clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath></defs>',
         '<style>.lift{animation:lift 6s ease-in-out infinite}@keyframes lift{0%,100%{transform:none}40%,70%{transform:translateY(-10px)}}</style>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="url(#dbg)"/>',
         f'<path d="M0 494H{W}" stroke="{line}" stroke-width="2"/>']
    # the cabinet: three columns of four drawers on short legs
    cx0, cy0, dw, dh = 70, 132, 150, 82
    p.append(f'<rect x="{cx0 - 14}" y="{cy0 - 18}" width="{3 * dw + 28}" height="{4 * dh + 32}" rx="6" fill="{c["oak2"]}" stroke="{ink}" stroke-width="3"/>'
             f'<path d="M{cx0} {cy0 + 4 * dh + 14}v20M{cx0 + 3 * dw} {cy0 + 4 * dh + 14}v20" stroke="{c["oak2"]}" stroke-width="10"/>')
    for i, lab in enumerate(DRAWER_LABELS):
        x, y = cx0 + (i % 3) * dw, cy0 + (i // 3) * dh
        if i == 0:   # the open drawer leaves a dark slot
            p.append(f'<rect x="{x + 5}" y="{y + 5}" width="{dw - 10}" height="{dh - 10}" rx="4" fill="{c["hole"]}"/>')
            continue
        p.append(f'<rect x="{x + 5}" y="{y + 5}" width="{dw - 10}" height="{dh - 10}" rx="4" fill="{c["oak"]}" stroke="{ink}" stroke-width="1.5"/>'
                 f'<rect x="{x + 22}" y="{y + 16}" width="{dw - 44}" height="24" rx="2" fill="{c["card"]}" stroke="{c["brass"]}" stroke-width="3"/>'
                 f'<text x="{x + dw / 2}" y="{y + 32}" class="m" style="font:600 11px system-ui,sans-serif;fill:#1f2328">{esc(lab)}</text>'
                 f'<circle cx="{x + dw / 2}" cy="{y + 58}" r="7" fill="{c["brass"]}" stroke="{ink}" stroke-width="1.5"/>')
    p.append(text(cx0 + 1.5 * dw, 524, 'cp h m', 'The drawers: what the Librarian picks (ZIMs, Lastbook)'))
    # the drawer, pulled out and drawn large: an open box seen from above the front, cards on edge
    lead = f'M{cx0 + dw / 2} {cy0 + 6}C{cx0 + dw / 2} {cy0 - 40} {cx0 + 2 * dw} {cy0 - 34} 470 {cy0 - 34}S600 {cy0 - 20} 636 {cy0 + 30}'
    p.append(f'<path d="{lead}" class="ld" style="stroke-width:2"/>')
    bx, by, bw, bd = 600, 214, 520, 216
    p.append(f'<path d="M{bx} {by + bd}L{bx + 60} {by}H{bx + bw - 60}L{bx + bw} {by + bd}Z" fill="{c["oak2"]}" stroke="{ink}" stroke-width="3"/>'
             f'<path d="M{bx + 18} {by + bd}L{bx + 70} {by + 14}H{bx + bw - 70}L{bx + bw - 18} {by + bd}Z" fill="{c["hole"]}" opacity=".55"/>')
    for k in range(7):   # cards standing on edge, back to front
        f = k / 6
        x, y, w = bx + 70 - 40 * f, by + 18 + 150 * f, bw - 140 + 80 * f
        tab = x + 20 + ((k * 97) % int(w - 80))
        p.append(f'<path d="M{x} {y + 34}V{y + 4}H{tab}v-12h52v12H{x + w}V{y + 34}Z" fill="{c["card"] if k % 2 else c["card2"]}" stroke="{line}" stroke-width="1.5"/>')
    # the front card, lifted out: one ZIM file
    p.append(f'<rect x="{bx - 4}" y="{by + bd - 4}" width="{bw + 8}" height="40" rx="4" fill="{c["oak"]}" stroke="{ink}" stroke-width="2.5"/>'
             f'<rect x="{bx + bw / 2 - 64}" y="{by + bd + 4}" width="128" height="24" rx="2" fill="{c["card"]}" stroke="{c["brass"]}" stroke-width="3"/>'
             f'<text x="{bx + bw / 2}" y="{by + bd + 20}" class="m" style="font:600 12px system-ui,sans-serif;fill:#1f2328">Wikipedia</text>'
             f'<circle cx="{bx + bw / 2 + 110}" cy="{by + bd + 16}" r="7" fill="{c["brass"]}" stroke="{ink}" stroke-width="1.5"/>')
    fx, fy, fw, fh = bx + 40, 112, bw - 80, 188
    p.append(f'<g class="lift"><rect x="{fx}" y="{fy}" width="{fw}" height="{fh}" rx="6" fill="{c["card"]}" stroke="{ink}" stroke-width="2.5"/>'
             f'<path d="M{fx + 16} {fy + 48}H{fx + fw - 16}" stroke="{c["rule"]}" stroke-width="1.5"/>'
             + ''.join(f'<path d="M{fx + 16} {fy + 48 + 26 * j}H{fx + fw - 16}" stroke="#93c5fd" stroke-width="1"/>' for j in range(1, 6))
             + f'<rect x="{fx + 16}" y="{fy + 12}" width="28" height="28" rx="6" fill="{ACCENTS[2]}"/>'
             f'<text x="{fx + 30}" y="{fy + 32}" class="m" style="font:700 16px Georgia,serif;fill:#fff">W</text>'
             f'<text x="{fx + 54}" y="{fy + 32}" style="{MONO};font-size:13px;font-weight:700;fill:#1f2328">wikipedia_en_all_maxi.zim</text>'
             + ''.join(f'<text x="{fx + 18}" y="{fy + 68 + 26 * j}" style="font:13px system-ui,sans-serif;fill:#1f2328">{esc(s)}</text>'
                       for j, s in enumerate(('One file holds a whole website, pictures and all.',
                                              'Title, description and icon: read from the file itself.',
                                              'Article and media counts: from the Kiwix catalog.',
                                              'Open it in Kiwix (desktop or Android) or kiwix-serve.',
                                              'No internet needed to read it.'))) + '</g>')
    p.append(text(bx + bw / 2, 520, 'lb h m', 'Each card is one ZIM file, and one card on the page')
             + text(bx + bw / 2, 540, 'cp h m', "Lastbook's library (packs, maps, app installers) in content/lastbook/ is one card too."))
    p.append('</g>')
    return ''.join(p)


PEG = {   # the pegboard: board, holes, the painted shadows and the tags
    'dark': dict(wall0='#161b22', wall1='#1f2630', board='#6b5338', hole='#2a2118', shadow='#e8d9b5', metal='#b8c2cc',
                 handle=('#c2553a', '#2f8f88', '#d6a64a', '#7c6fd0'), bin='#2f4a63', bin2='#263d52'),
    'light': dict(wall0='#eef2f5', wall1='#dde4ea', board='#d2b48a', hole='#8a6a44', shadow='#fff7e6', metal='#7d8a96',
                  handle=('#c2553a', '#2f7f79', '#c8962e', '#6b5fb5'), bin='#9fc1de', bin2='#86add0'),
}
PEG_TOOLS = ('llama.cpp', 'ffmpeg', 'Blender', 'Kiwix', 'VLC', 'Syncthing', 'KiCad', 'Godot')
PEG_BINS = ('linux-x86_64', 'linux-arm64', 'macos-arm64', 'windows-x64')


def hand_tool(kind, c, col, ink):
    """A hand tool hanging from (0, 0), about 120 tall."""
    if kind == 0:   # spanner
        return (f'<path d="M-7 18H7V108H-7Z" fill="{c["metal"]}" stroke="{ink}" stroke-width="2"/>'
                f'<path d="M-16 0a16 16 0 1 0 32 0a16 16 0 1 0-32 0M-6-6h12v16h-12Z" fill="{c["metal"]}" stroke="{ink}" stroke-width="2" fill-rule="evenodd"/>'
                f'<path d="M-15 104a15 15 0 1 0 30 0l-6 0v-10h-18v10Z" fill="{c["metal"]}" stroke="{ink}" stroke-width="2"/>')
    if kind == 1:   # hammer
        return (f'<rect x="-6" y="0" width="12" height="96" rx="5" fill="{col}" stroke="{ink}" stroke-width="2"/>'
                f'<path d="M-34 96H30L36 104V122H-34Z" fill="{c["metal"]}" stroke="{ink}" stroke-width="2"/>')
    if kind == 2:   # screwdriver
        return (f'<rect x="-11" y="0" width="22" height="50" rx="9" fill="{col}" stroke="{ink}" stroke-width="2"/>'
                f'<path d="M-3 50H3V112L0 120L-3 112Z" fill="{c["metal"]}" stroke="{ink}" stroke-width="2"/>')
    if kind == 4:   # handsaw: a closed grip at the top, the toothed blade below
        teeth = ''.join('l-5 -4l5 -4' for _ in range(10))
        return (f'<path d="M-18 0H18V36H-18Z M-9 8H9V26H-9Z" fill="{col}" stroke="{ink}" stroke-width="2" fill-rule="evenodd"/>'
                f'<path d="M-14 36H14L8 120H-6{teeth}V40Z" fill="{c["metal"]}" stroke="{ink}" stroke-width="2" stroke-linejoin="round"/>')
    if kind == 5:   # chisel: a wooden handle, a wide flat blade with a bevel
        return (f'<rect x="-10" y="0" width="20" height="54" rx="7" fill="{col}" stroke="{ink}" stroke-width="2"/>'
                f'<rect x="-8" y="54" width="16" height="8" fill="{c["metal"]}" stroke="{ink}" stroke-width="2"/>'
                f'<path d="M-6 62H6L11 112L0 120L-11 112Z" fill="{c["metal"]}" stroke="{ink}" stroke-width="2" stroke-linejoin="round"/>')
    if kind == 6:   # tape measure: the case on its belt clip, the tape hanging out with marks
        marks = ''.join(f'M-4 {60 + k * 10}h5' for k in range(6))
        return (f'<path d="M-6 0V14" stroke="{c["metal"]}" stroke-width="5"/>'
                f'<rect x="-26" y="12" width="52" height="50" rx="12" fill="{col}" stroke="{ink}" stroke-width="2"/>'
                f'<circle cy="37" r="11" fill="{c["metal"]}" stroke="{ink}" stroke-width="2"/>'
                f'<path d="M-6 58H6V118H-6Z" fill="{c.get('tape', '#facc15')}" stroke="{ink}" stroke-width="1.5"/>'
                f'<path d="{marks}" stroke="{ink}" stroke-width="1.2"/><path d="M-8 118H8" stroke="{ink}" stroke-width="3"/>')
    if kind == 7:   # paintbrush: a long handle with a hanging hole, a ferrule and the bristles
        return (f'<path d="M-6 0H6V70H-6Z M-2 6h4v6h-4Z" fill="{col}" stroke="{ink}" stroke-width="2" fill-rule="evenodd"/>'
                f'<path d="M-10 70H10V88H-10Z" fill="{c["metal"]}" stroke="{ink}" stroke-width="2"/>'
                f'<path d="M-12 88H12L14 116Q0 124 -14 116Z" fill="{c.get('bristle', '#7a4a1c')}" stroke="{ink}" stroke-width="2"/>')
    return (f'<path d="M-6 0L-1 40M6 0L1 40" stroke="{ink}" stroke-width="10" stroke-linecap="round"/>'   # pliers
            f'<path d="M-6 0L-1 40M6 0L1 40" stroke="{c["metal"]}" stroke-width="6" stroke-linecap="round"/>'
            f'<path d="M0 44L-16 118M0 44L16 118" stroke="{ink}" stroke-width="13" stroke-linecap="round"/>'
            f'<path d="M0 44L-16 118M0 44L16 118" stroke="{col}" stroke-width="9" stroke-linecap="round"/>'
            f'<circle cy="42" r="7" fill="{c["metal"]}" stroke="{ink}" stroke-width="2"/>')


def pegboard(t, theme, h):
    """Tools & apps: a pegboard shadow board on the workshop wall. Every tool hangs over its
    painted outline with a name tag; one outline is empty (not downloaded yet). Beside it, one bin per
    platform folder: a card covers the tool in all of them."""
    c = PEG[theme]
    ink, line = t['ink'], t['line']
    p = [f'<defs><linearGradient id="pw" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c["wall0"]}"/>'
         f'<stop offset="1" stop-color="{c["wall1"]}"/></linearGradient>'
         f'<pattern id="ph" width="22" height="22" patternUnits="userSpaceOnUse"><circle cx="11" cy="11" r="2.6" fill="{c["hole"]}"/></pattern>'
         f'<clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath></defs>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="url(#pw)"/>']
    bx, by, bw, bh = 50, 108, 724, 414
    p.append(f'<rect x="{bx}" y="{by}" width="{bw}" height="{bh}" rx="8" fill="{c["board"]}" stroke="{ink}" stroke-width="3"/>'
             f'<rect x="{bx + 6}" y="{by + 6}" width="{bw - 12}" height="{bh - 12}" fill="url(#ph)"/>')
    sw = (bw - 20) / 4
    for i, name in enumerate(PEG_TOOLS):
        x, y = bx + 10 + sw * (i % 4) + sw / 2, by + 26 + (i // 4) * 196
        kind, col, empty = i, c['handle'][(i * 3) % 4], i == len(PEG_TOOLS) - 1
        shadow = hand_tool(kind, {**c, 'metal': c['shadow'], 'bristle': c['shadow'], 'tape': c['shadow']}, c['shadow'], c['shadow'])
        p.append(f'<g transform="translate({x:.0f} {y + 6})" opacity=".85">{shadow}</g>'
                 f'<path d="M{x - 7:.0f} {y - 4}h14" stroke="{c["metal"]}" stroke-width="5" stroke-linecap="round"/>')
        if not empty:
            p.append(f'<g class="sway" style="transform-box:view-box;transform-origin:{x:.0f}px {y}px;animation-delay:-{i * .7:.1f}s">'
                     f'<g transform="translate({x:.0f} {y})">{hand_tool(kind, c, col, ink)}</g></g>')
        p.append(f'<rect x="{x - 56:.0f}" y="{y + 132}" width="112" height="24" rx="4" fill="{t["halo"]}" stroke="{ink if not empty else c["hole"]}" stroke-width="1.5"'
                 + ('' if not empty else ' stroke-dasharray="4 3"') + '/>'
                 f'<text x="{x:.0f}" y="{y + 149}" class="m" style="{MONO};font-size:12px;font-weight:700;fill:{ink}">{esc(name)}</text>')
        if empty:
            p.append(text(x, y + 172, 'xs h m', 'not downloaded yet'))
    # the bins: one per platform folder, and the card that covers them all
    rx = 820
    p.append(text(rx, 132, 'lb h', 'One card per tool, every platform')
             + ''.join(text(rx, 152 + i * 17, 'cp h', s) for i, s in enumerate((
                 'Each card links the copy in each platform', 'folder the tool was mirrored for:'))))
    for i, plat in enumerate(PEG_BINS):
        y = 196 + i * 62
        p.append(f'<path d="M{rx} {y}H{rx + 330}L{rx + 318} {y + 52}H{rx + 12}Z" fill="{c["bin"]}" stroke="{ink}" stroke-width="2"/>'
                 f'<path d="M{rx} {y}H{rx + 330}" stroke="{c["bin2"]}" stroke-width="6"/>'
                 f'<rect x="{rx + 70}" y="{y + 16}" width="190" height="24" rx="3" fill="{t["halo"]}" stroke="{line}"/>'
                 f'<text x="{rx + 165}" y="{y + 33}" class="m" style="{MONO};font-size:12px;fill:{ink}">tools/{esc(plat)}/</text>')
        p.append(f'<path d="M{rx - 8} {y + 26}H{rx - 34}V{y + 26}" stroke="{line}" stroke-width="1.5"/>')
    p.append(f'<path d="M{rx - 34} 222V{196 + 3 * 62 + 26}" stroke="{line}" stroke-width="1.5"/>'
             + ''.join(text(rx, 466 + i * 18, 'cp h', s) for i, s in enumerate((
                 'Portable builds: copy the folder and run it,', 'no installer, no internet. No build for your',
                 'platform? INSTALL.txt says how to build it.'))))
    p.append('</g>')
    return ''.join(p)


CRATES = {   # the loading dock: crate faces (top, left, right), stamps, pallet
    'dark': dict(bg0='#0f1720', bg1='#1b2733', floor='#26323e', floor2='#1d2832', top='#c99a62', left='#a8783f', right='#86592b',
                 ctop='#a9c7e8', cleft='#7fa5cf', cright='#5f86b3', stamp='#3b1d0a', pallet='#7a5a3a'),
    'light': dict(bg0='#f3efe6', bg1='#e6dccb', floor='#d8cfbf', floor2='#cbc0ad', top='#e8c48f', left='#cf9e5c', right='#b07c3c',
                  ctop='#dbe9f7', cleft='#b6d0ec', cright='#8fb3da', stamp='#5b2a0c', pallet='#9a7148'),
}


def crates(t, theme, h):
    """Software releases: an isometric stack of shipping crates on a loading dock. Big crates
    are upstream release assets (one per repo, every platform inside); a pallet of small
    cartons is an offline APT package set."""
    c = CRATES[theme]
    ink = t['ink']
    ox, oy = 700, 236

    def P(x, y, z):
        return ox + (x - y) * .866, oy + (x + y) * .5 - z

    def poly(pts, fill, extra=''):
        return (f'<path d="M' + 'L'.join(f'{a:.1f} {b:.1f}' for a, b in pts) + f'Z" fill="{fill}" stroke="{ink}" '
                f'stroke-width="2" stroke-linejoin="round"{extra}/>')

    def box(x, y, z, s, sz, tone, front='', side='', cls=''):
        t_, l_, r_ = (c['top'], c['left'], c['right']) if tone == 'wood' else (c['ctop'], c['cleft'], c['cright'])
        out = [poly([P(x, y, z + sz), P(x + s, y, z + sz), P(x + s, y + s, z + sz), P(x, y + s, z + sz)], t_),
               poly([P(x, y + s, z), P(x + s, y + s, z), P(x + s, y + s, z + sz), P(x, y + s, z + sz)], l_),
               poly([P(x + s, y, z), P(x + s, y + s, z), P(x + s, y + s, z + sz), P(x + s, y, z + sz)], r_)]
        if tone == 'wood':   # planks and a cross brace on both faces
            for k in (1, 2):
                a, b = P(x, y + s, z + sz * k / 3), P(x + s, y + s, z + sz * k / 3)
                d, e = P(x + s, y + s, z + sz * k / 3), P(x + s, y, z + sz * k / 3)
                out.append(f'<path d="M{a[0]:.1f} {a[1]:.1f}L{b[0]:.1f} {b[1]:.1f}M{d[0]:.1f} {d[1]:.1f}L{e[0]:.1f} {e[1]:.1f}" stroke="{ink}" stroke-width="1" opacity=".35"/>')
        if front:   # stamped along the left (x) face
            a = P(x, y + s, z + sz)
            out.append(f'<g transform="matrix(.866 .5 0 1 {a[0]:.1f} {a[1]:.1f})">{front}</g>')
        if side:    # and along the right (y) face
            a = P(x + s, y + s, z + sz)
            out.append(f'<g transform="matrix(.866 -.5 0 1 {a[0]:.1f} {a[1]:.1f})">{side}</g>')
        return f'<g class="{cls}">' + ''.join(out) + '</g>' if cls else ''.join(out)

    stamp = lambda y, s, size=13, w=700: (f'<text x="12" y="{y}" style="{MONO};font-size:{size}px;font-weight:{w};'
                                          f'fill:{c["stamp"]}">{esc(s)}</text>')
    p = [f'<defs><linearGradient id="cbg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c["bg0"]}"/>'
         f'<stop offset="1" stop-color="{c["bg1"]}"/></linearGradient>'
         f'<clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath></defs>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="url(#cbg)"/>']
    # the dock floor, a diamond of boards
    p.append(poly([P(-40, -40, 0), P(470, -40, 0), P(470, 300, 0), P(-40, 300, 0)], c['floor'], ' stroke-opacity=".4"'))
    for k in range(0, 470, 46):
        a, b = P(k, -40, 0), P(k, 300, 0)
        p.append(f'<path d="M{a[0]:.1f} {a[1]:.1f}L{b[0]:.1f} {b[1]:.1f}" stroke="{c["floor2"]}" stroke-width="2"/>')
    rel = lambda v: stamp(30, 'owner/repo', 12) + stamp(52, v, 12, 600) + stamp(80, 'THIS SIDE UP', 9, 700)
    plats = stamp(30, 'linux', 11, 600) + stamp(46, 'macOS', 11, 600) + stamp(62, 'windows', 11, 600) + stamp(78, 'source', 11, 600)
    # back to front: the release crates
    p.append(box(0, 0, 0, 110, 100, 'wood', rel('release v2.1'), plats))
    p.append(box(0, 0, 100, 110, 90, 'wood', rel('release v0.9'), plats, 'pop'))
    p.append(box(130, 0, 0, 110, 100, 'wood', rel('release v1.4'), plats))
    p.append(box(0, 130, 0, 110, 100, 'wood', rel('release v3.0'), plats))
    # the pallet with an APT set: small cartons, each a .deb
    px, py = 280, 20
    p.append(box(px - 10, py - 10, 0, 150, 12, 'wood'))
    for z in (12, 50):
        for i in range(3):
            for j in range(3):
                if z == 50 and i + j > 2:
                    continue
                p.append(box(px + i * 44, py + j * 44, z, 40, 38, 'card',
                             f'<text x="6" y="24" style="{MONO};font-size:11px;font-weight:700;fill:#1f2328">.deb</text>' if j == 2 or (z == 50 and i + j == 2) else '',
                             cls='pop' if z == 50 else ''))
    # the labels
    p.append(text(56, 150, 'lb h', 'software/releases/<owner>/<repo>')
             + ''.join(text(56, 170 + i * 18, 'cp h', s) for i, s in enumerate((
                 'Upstream release assets, as the project', 'publishes them: the installers and archives',
                 'for each platform. One crate per repo,', 'one card per crate.')))
             + text(56, 330, 'lb h', 'software/linux/<set>')
             + ''.join(text(56, 350 + i * 18, 'cp h', s) for i, s in enumerate((
                 'An offline APT package set: a pallet of .deb', 'files with every dependency. Point apt at the',
                 'folder and install with no internet:')))
             + f'<text x="56" y="418" style="{MONO};font-size:13px;fill:{ink}" class="h">deb [trusted=yes] file:&lt;dir&gt; ./</text>')
    p.append('</g>')
    return ''.join(p)


JARS = {   # the specimen shelf: wall, shelf, glass, lids, paper labels
    'dark': dict(wall0='#121820', wall1='#1c2530', shelf='#7a5232', shelf2='#5c3c22', glass='#bcd7ee', lid='#9aa6b2',
                 paper='#efe6d2', water='#3b82f6', cloud='#e2e8f0', soil='#6b4a2e', wheat='#eab308', sea='#1e5a8a',
                 field=('#4d7c3a', '#8a9a3a', '#b4893a', '#2f6f4a'), arm='#f97316'),
    'light': dict(wall0='#f4f1ea', wall1='#e7e0d2', shelf='#b07a45', shelf2='#8a5a2e', glass='#dbeaf7', lid='#7d8a96',
                  paper='#fffdf6', water='#2563eb', cloud='#ffffff', soil='#7a5232', wheat='#ca8a04', sea='#3b82c4',
                  field=('#65a30d', '#a3a635', '#d4a24c', '#3f8f5a'), arm='#ea580c'),
}
JAR_TOPICS = ('Weather', 'Climate', 'Earth observation', 'Agriculture', 'Robotics')


def jars(t, theme, h):
    """Datasets: a shelf of specimen jars, one per kind of data the archive keeps. Each jar
    holds a small picture of its data; the paper label names the topic."""
    c = JARS[theme]
    ink, line = t['ink'], t['line']
    p = [f'<defs><linearGradient id="jw" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c["wall0"]}"/>'
         f'<stop offset="1" stop-color="{c["wall1"]}"/></linearGradient>'
         f'<clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath></defs>',
         '<style>.jb{animation:jb 7s ease-in-out infinite alternate}@keyframes jb{from{transform:translateX(-8px)}to{transform:translateX(8px)}}'
         '.draw{stroke-dasharray:160;animation:draw 6s ease-out infinite}@keyframes draw{0%{stroke-dashoffset:160}55%,100%{stroke-dashoffset:0}}'
         '.glint{opacity:.3;animation:glint 9s ease-in-out infinite}@keyframes glint{0%,70%,100%{opacity:0}80%{opacity:.5}}</style>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="url(#jw)"/>']
    sy, jw, jh = 396, 150, 286    # shelf top, jar size
    p.append(f'<rect x="40" y="{sy}" width="1120" height="16" rx="3" fill="{c["shelf"]}" stroke="{ink}" stroke-width="2"/>'
             f'<path d="M110 {sy + 16}l26 34M1090 {sy + 16}l-26 34" stroke="{c["shelf2"]}" stroke-width="8" stroke-linecap="round"/>')
    for i, topic in enumerate(JAR_TOPICS):
        cx = 150 + i * 225
        x0, y0 = cx - jw / 2, sy - 250 + 6   # the contents sit just above the label
        yl = sy - jh                          # the lid
        inner = []
        if i == 0:   # weather: a cloud raining
            inner.append(f'<g fill="{c["cloud"]}" stroke="{line}" stroke-width="1.5" class="jb"><ellipse cx="{cx - 22}" cy="{y0 + 92}" rx="26" ry="18"/>'
                         f'<ellipse cx="{cx + 20}" cy="{y0 + 90}" rx="30" ry="20"/><ellipse cx="{cx}" cy="{y0 + 76}" rx="26" ry="22"/></g>')
            inner += [f'<path d="M{cx + dx} {y0 + 118}l-4 12" stroke="{c["water"]}" stroke-width="3" stroke-linecap="round"/>' for dx in (-30, -10, 10, 30)]
            inner += [f'<circle r="2.6" fill="{c["water"]}" class="go" style="offset-path:path(\'M{cx + dx} {y0 + 136}l-8 {64}\');'
                      f'animation-duration:1.6s;animation-delay:{k * .4:.1f}s"/>' for k, dx in enumerate((-24, -4, 16, 34))]
        elif i == 1:   # climate: a long temperature record, a thermometer beside it
            pts = ' '.join(f'{x0 + 22 + k * 8:.0f},{y0 + 160 - k * 3.2 - (k * 37 % 11):.0f}' for k in range(12))
            inner.append(f'<path d="M{x0 + 18} {y0 + 70}V{y0 + 172}H{x0 + 120}" fill="none" stroke="{line}" stroke-width="1.5"/>'
                         f'<polyline points="{pts}" fill="none" stroke="{ACCENTS[4]}" stroke-width="2.6" stroke-linejoin="round" class="draw"/>'
                         f'<rect x="{x0 + 122}" y="{y0 + 70}" width="10" height="84" rx="5" fill="{t["halo"]}" stroke="{ink}" stroke-width="1.5"/>'
                         f'<rect x="{x0 + 124}" y="{y0 + 100}" width="6" height="56" rx="3" fill="{ACCENTS[4]}" class="rise"/>'
                         f'<circle cx="{x0 + 127}" cy="{y0 + 164}" r="9" fill="{ACCENTS[4]}" stroke="{ink}" stroke-width="1.5"/>')
        elif i == 2:   # earth observation: a satellite over tiles of fields and sea
            tiles = ''.join(f'<rect x="{x0 + 25 + (k % 4) * 25}" y="{y0 + 102 + (k // 4) * 25}" width="25" height="25" '
                            f'fill="{c["sea"] if (k in (3, 6, 7, 11)) else c["field"][(k * 5) % 4]}"/>' for k in range(12))
            inner.append(f'<g stroke="{line}" stroke-width=".8">{tiles}</g>'
                         f'<g class="drift"><rect x="{cx - 9}" y="{y0 + 58}" width="18" height="14" rx="2" fill="{c["lid"]}" stroke="{ink}" stroke-width="1.5"/>'
                         f'<rect x="{cx - 39}" y="{y0 + 60}" width="26" height="10" fill="{ACCENTS[2]}" stroke="{ink}" stroke-width="1"/>'
                         f'<rect x="{cx + 13}" y="{y0 + 60}" width="26" height="10" fill="{ACCENTS[2]}" stroke="{ink}" stroke-width="1"/>'
                         f'<path d="M{cx} {y0 + 72}L{cx - 20} {y0 + 100}M{cx} {y0 + 72}L{cx + 20} {y0 + 100}" stroke="{t["lit"]}" stroke-width="1.5" stroke-dasharray="3 3"/></g>')
        elif i == 3:   # agriculture: soil and wheat
            inner.append(f'<rect x="{x0 + 8}" y="{y0 + 150}" width="{jw - 16}" height="40" fill="{c["soil"]}"/>')
            for k in range(6):
                wx = x0 + 28 + k * 19
                inner.append(f'<g class="sway" style="transform-box:view-box;transform-origin:{wx}px {y0 + 150}px;animation-delay:-{k * .6:.1f}s">'
                             f'<path d="M{wx} {y0 + 150}V{y0 + 84}" stroke="{c["wheat"]}" stroke-width="2.4"/>'
                             + ''.join(f'<ellipse cx="{wx + s * 5}" cy="{y0 + 90 + j * 9}" rx="5" ry="3" fill="{c["wheat"]}" '
                                       f'transform="rotate({s * 35} {wx + s * 5} {y0 + 90 + j * 9})"/>' for j in range(3) for s in (-1, 1))
                             + '</g>')
        else:   # robotics: a little arm and the block it picks up
            inner.append(f'<rect x="{cx - 30}" y="{y0 + 172}" width="60" height="16" rx="3" fill="{c["lid"]}" stroke="{ink}" stroke-width="1.5"/>'
                         f'<g class="sway" style="transform-box:view-box;transform-origin:{cx}px {y0 + 172}px">'
                         f'<path d="M{cx} {y0 + 172}L{cx - 14} {y0 + 112}L{cx + 30} {y0 + 92}" fill="none" stroke="{c["arm"]}" stroke-width="10" stroke-linecap="round" stroke-linejoin="round"/>'
                         f'<circle cx="{cx - 14}" cy="{y0 + 112}" r="6" fill="{t["halo"]}" stroke="{ink}" stroke-width="1.5"/>'
                         f'<path d="M{cx + 30} {y0 + 92}v18m-8 -14v14m16 -14v14" stroke="{ink}" stroke-width="2.4" stroke-linecap="round"/></g>'
                         f'<rect x="{cx + 20}" y="{y0 + 150}" width="20" height="20" fill="{ACCENTS[1]}" stroke="{ink}" stroke-width="1.5"/>')
        # bubbles rising in the glass
        bub = ''.join(f'<circle r="2.4" fill="none" stroke="{c["glass"]}" stroke-width="1.2" class="go" '
                      f'style="offset-path:path(\'M{cx - 50 + k * 50} {sy - 50}V{y0 + 50}\');animation-duration:5s;animation-delay:{i * .9 + k * 1.7:.1f}s"/>'
                      for k in range(3))
        p.append(f'<rect x="{x0}" y="{yl + 34}" width="{jw}" height="{jh - 34}" rx="22" fill="{c["glass"]}" fill-opacity=".22" stroke="{ink}" stroke-width="2.5"/>'
                 + ''.join(inner) + bub
                 + f'<path d="M{x0 + 14} {yl + 60}V{sy - 60}" stroke="#fff" stroke-width="5" stroke-linecap="round" opacity=".35"/>'
                 f'<rect x="{x0 + 12}" y="{yl + 10}" width="{jw - 24}" height="28" rx="5" fill="{c["lid"]}" stroke="{ink}" stroke-width="2.5"/>'
                 + ''.join(f'<path d="M{x0 + 22 + k * 12} {yl + 14}v20" stroke="{ink}" stroke-width="1" opacity=".3"/>' for k in range(9))
                 + f'<path d="M{x0 + 24} {yl + 34}l14 -20" stroke="#fff" stroke-width="5" stroke-linecap="round" class="glint" style="animation-delay:{i * 1.4:.1f}s"/>'
                 f'<rect x="{x0 + 16}" y="{sy - 44}" width="{jw - 32}" height="30" rx="3" fill="{c["paper"]}" stroke="{ink}" stroke-width="1.5"/>'
                 f'<text x="{cx}" y="{sy - 24}" class="m" style="font:italic 700 {13 if len(topic) > 12 else 15}px Georgia,serif;fill:#1f2328">{esc(topic)}</text>')
    p.append(text(600, 474, 'lb h m', 'One jar per kind of data, one card per dataset')
             + text(600, 494, 'cp h m', 'Training and reference data, as each source publishes it: datasets/open-data/<topic>/<source>/<set>,')
             + text(600, 512, 'cp h m', 'or …/huggingface/<org>/<repo>, whose dataset card gives the description and the licence.'))
    p.append('</g>')
    return ''.join(p)


RINGS = {   # the log: bark, two ring tones, the heartwood, the parcel
    'dark': dict(bg0='#10161d', bg1='#1b232c', bark='#4a3322', bark2='#33231a', ring0='#c99a62', ring1='#b0814b',
                 heart='#8a5a2e', paper='#c9a77a', string='#efe6d2'),
    'light': dict(bg0='#eef3ea', bg1='#dfe8d6', bark='#6b4a2e', bark2='#4e341f', ring0='#f0d4a8', ring1='#dfbb85',
                  heart='#b07a45', paper='#d8b88a', string='#7a4a1c'),
}


def rings(t, theme, h):
    """Source code: the cut end of a log. Its rings are a repository's history, from the first
    commit at the heart to the newest under the bark, kept whole in one git bundle."""
    c = RINGS[theme]
    ink, line = t['ink'], t['line']
    rnd = random.Random(47)
    cx, cy, R = 380, 296, 172

    def ring(r, wob):
        pts = []
        for k in range(36):
            a = k / 36 * 6.2832
            rr = r * (1 + wob[k])
            pts.append((round(cx + rr * math.cos(a), 1), round(cy + rr * .94 * math.sin(a), 1)))
        return smooth(pts + pts[:1]) + 'Z'

    wob = [rnd.uniform(-.012, .012) for _ in range(36)]
    p = [f'<defs><linearGradient id="rbg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c["bg0"]}"/>'
         f'<stop offset="1" stop-color="{c["bg1"]}"/></linearGradient>'
         f'<clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath></defs>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="url(#rbg)"/>',
         f'<ellipse cx="{cx + 10}" cy="{cy + R * .94 + 14}" rx="{R + 30}" ry="20" fill="{ink}" opacity=".12"/>']
    p.append(f'<path d="{ring(R + 16, wob)}" fill="{c["bark"]}" stroke="{ink}" stroke-width="3"/>'
             + ''.join(f'<path d="M{cx + (R + 4) * math.cos(a):.1f} {cy + (R + 4) * .94 * math.sin(a):.1f}l'
                       f'{9 * math.cos(a):.1f} {9 * math.sin(a):.1f}" stroke="{c["bark2"]}" stroke-width="3"/>'
                       for a in [k / 40 * 6.2832 for k in range(40)]))
    n = 13
    for k in range(n, 0, -1):
        r = R * k / n
        p.append(f'<path d="{ring(r, [w * k / n for w in wob])}" fill="{c["ring0"] if k % 2 else c["ring1"]}" stroke="{c["heart"]}" stroke-width="1.2"'
                 + (' class="ring"' if k == n else '') + '/>')
    p.append(f'<circle cx="{cx}" cy="{cy}" r="9" fill="{c["heart"]}"/>'
             f'<path d="M{cx + 6} {cy + 4}L{cx + 60} {cy + 130}" stroke="{c["heart"]}" stroke-width="2" opacity=".6"/>')
    # tags: little flags on the rings along one radius
    for k, tag in ((3, 'v0.1'), (7, 'v1.0'), (10, 'v2.0'), (12, 'v2.3')):
        r = R * k / n
        x, y = cx - r * .62, cy - r * .74
        p.append(f'<path d="M{x:.1f} {y:.1f}v-22" stroke="{ink}" stroke-width="1.6"/>'
                 f'<path d="M{x:.1f} {y - 22:.1f}h30l-6 6l6 6h-30Z" fill="{t["tab"]}" stroke="{ink}" stroke-width="1.2"/>'
                 f'<text x="{x + 3:.1f}" y="{y - 12:.1f}" style="font:700 9px system-ui,sans-serif;fill:#1f2328">{tag}</text>')
    # call-outs
    p.append(f'<path d="M{cx} {cy + 10}V{cy + R + 34}" class="ld"/>'
             + text(cx, cy + R + 52, 'lb h m', 'The first commit, at the heart; every ring')
             + text(cx, cy + R + 71, 'cp h m', 'after it is more history, branches and tags kept')
             + f'<path d="M{cx + R * .7:.0f} {cy - R * .62:.0f}C{cx + 230} {cy - 170} {cx + 230} 150 {cx + 250} 150" class="ld"/>'
             + text(cx + 256, 146, 'lb h', 'The newest commits, under the bark')
             + text(cx + 256, 165, 'cp h', 'A refresh fetches only what is new: one more ring.')
             + text(cx - R * 12 / 13 * .62 - 8, cy - R * 12 / 13 * .74 - 26, 'it h e', 'tags'))
    # the parcel: one bundle file, and the clone that unpacks it with no internet
    bx, by = 860, 212
    p.append(f'<path d="M{cx + R + 20} {cy}C{cx + R + 120} {cy} {bx - 90} {by + 60} {bx - 4} {by + 60}" class="ld" style="stroke-width:2"/>')
    for k in range(3):
        p.append(f'<circle r="5" fill="{t["tab"]}" class="go" style="offset-path:path(\'M{cx + R + 20} {cy}C{cx + R + 120} {cy} {bx - 90} {by + 60} {bx - 4} {by + 60}\');'
                 f'animation-duration:4s;animation-delay:{k * 1.3:.1f}s"/>')
    p.append(f'<rect x="{bx}" y="{by}" width="200" height="120" rx="6" fill="{c["paper"]}" stroke="{ink}" stroke-width="2.5"/>'
             f'<path d="M{bx + 100} {by}V{by + 120}M{bx} {by + 60}H{bx + 200}" stroke="{c["string"]}" stroke-width="4"/>'
             f'<path d="M{bx + 100} {by}c-20-24-44-8-20 0c24 8 44-24 20 0" fill="none" stroke="{c["string"]}" stroke-width="3"/>'
             f'<rect x="{bx + 112}" y="{by + 70}" width="80" height="22" rx="3" fill="{t["halo"]}" stroke="{ink}" stroke-width="1.2"/>'
             f'<text x="{bx + 152}" y="{by + 85}" class="m" style="{MONO};font-size:11px;font-weight:700;fill:{ink}">.bundle</text>')
    p.append(f'<rect x="{bx - 60}" y="{by + 150}" width="320" height="64" rx="8" fill="#0b1220" stroke="{ink}" stroke-width="2"/>'
             f'<text x="{bx - 46}" y="{by + 174}" style="{MONO};font-size:12px;fill:#e6edf3">$ git clone repo.bundle</text>'
             f'<text x="{bx - 46}" y="{by + 196}" style="{MONO};font-size:12px;fill:#4ade80">Cloning into \'repo\'... done.</text>')
    p.append(''.join(text(bx - 60, by + 244 + i * 18, 'cp h', s) for i, s in enumerate((
        'sources/github/<owner>/<repo>.bundle: a repo\'s', 'whole history in one file, checked with git bundle',
        'verify. The Ark\'s own source waits in sources/val-ark/', '(a bundle and a tarball) to set up another Ark.'))))
    p.append('</g>')
    return ''.join(p)


METRO = {   # the line map: paper, river, station fill
    'dark': dict(bg='#111922', grid='#1a2531', river='#1c3b5a', river2='#24496e', stop='#0f1720', hub='#eef2f6', hubink='#0f1720'),
    'light': dict(bg='#fbf8f1', grid='#efe9dc', river='#cfe4f3', river2='#b9d7ee', stop='#ffffff', hub='#1f2328', hubink='#ffffff'),
}
# (category in data/installers.tsv, line name, accent, path from the hub, stations: (label, text the
# category's names must contain)). Counts are read from the TSV when the scene is drawn.
METRO_LINES = (
    ('os-install', 'OS installers', 0, ((560, 300), (680, 180), (1030, 180)),
     (('Ubuntu', 'Ubuntu'), ('Debian', 'Debian'), ('Fedora', 'Fedora'), ('Alpine', 'Alpine'), ('Arch Linux', 'Arch Linux'),
      ('Raspberry Pi OS', 'Raspberry Pi OS'))),
    ('jetson-bsp', 'Board support', 1, ((560, 300), (1030, 300)),
     (('Jetson Orin', 'Orin'), ('Jetson Thor', 'Thor'), ('IGX', 'IGX'), ('L4T', 'L4T'), ('root filesystems', 'Root'))),
    ('server-source', 'Server sources', 2, ((560, 300), (680, 420), (1030, 420)),
     (('nginx', 'nginx'), ('PostgreSQL', 'PostgreSQL'), ('OpenSSH', 'OpenSSH'), ('Samba', 'Samba'), ('Gitea', 'Gitea'),
      ('WordPress', 'WordPress'))),
    ('router-firmware', 'Router firmware', 3, ((560, 300), (440, 180), (170, 180)),
     (('OpenWRT x86/64', 'x86/64'), ('Archer C7', 'Archer C7'), ('GL-MT6000', 'MT6000'), ('Raspberry Pi 4', 'RPi4'))),
    ('netboot', 'Netboot', 5, ((560, 300), (170, 300)),
     (('netboot.xyz ISO', 'iPXE ISO'), ('EFI, x86_64', 'iPXE EFI'), ('EFI, arm64', 'EFI arm64'))),
    ('rescue', 'Rescue', 4, ((560, 300), (440, 420), (170, 420)),
     (('SystemRescue', 'SystemRescue'), ('Clonezilla', 'Clonezilla'), ('Memtest86+', 'Memtest86+'))),
)


def installer_rows():
    """{category: [names]} from data/installers.tsv (value|id|name|category|...)."""
    rows = {}
    for ln in (ROOT / 'data' / 'installers.tsv').read_text().splitlines():
        f = ln.split('|')
        if ln.strip() and not ln.lstrip().startswith('#') and len(f) > 3:
            rows.setdefault(f[3], []).append(f[2])
    for cat, _, _, _, stops in METRO_LINES:   # every station must be a real row of its line
        for label, needle in stops:
            if not any(needle in n for n in rows.get(cat, [])):
                raise SystemExit(f'story_art: metro: no {cat} row in data/installers.tsv matches {needle!r} ({label})')
    if set(rows) != {x[0] for x in METRO_LINES}:
        raise SystemExit(f'story_art: metro: installers.tsv categories {sorted(rows)} differ from the lines drawn')
    return rows


def metro(t, theme, h):
    """OS installers: a schematic line map seen from above. One coloured line per category of
    data/installers.tsv, out of one interchange (installers/), with real rows as stations."""
    c = METRO[theme]
    ink = t['ink']
    rows = installer_rows()
    total = sum(len(v) for v in rows.values())
    p = [f'<defs><pattern id="mg" width="40" height="40" patternUnits="userSpaceOnUse"><path d="M40 0H0V40" fill="none" stroke="{c["grid"]}"/></pattern>'
         f'<clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath></defs>',
         '<style>.hp{animation:hp 3s ease-in-out infinite}@keyframes hp{50%{opacity:.2}}</style>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="{c["bg"]}"/><rect width="{W}" height="{h}" fill="url(#mg)"/>',
         # a river under the map, as on any city line map
         f'<path d="M820 -10C760 120 900 220 820 330S700 470 760 {h + 10}" fill="none" stroke="{c["river"]}" stroke-width="44"/>'
         f'<path d="M820 -10C760 120 900 220 820 330S700 470 760 {h + 10}" fill="none" stroke="{c["river2"]}" stroke-width="2" stroke-dasharray="10 14" class="wave"/>']
    for cat, name, a, pts, stops in METRO_LINES:
        col = ACCENTS[a]
        d = 'M' + 'L'.join(f'{x} {y}' for x, y in pts)
        p.append(f'<path d="{d}" fill="none" stroke="{col}" stroke-width="10" stroke-linecap="round" stroke-linejoin="round"/>')
    for cat, name, a, pts, stops in METRO_LINES:
        col = ACCENTS[a]
        (x0, y), (x1, _) = pts[-2], pts[-1]
        if len(pts) == 2:   # straight out of the hub: start clear of the interchange
            x0 += 140 if x1 > x0 else -140
        n = len(stops)
        x1 += -56 if x1 > x0 else 56   # the last stop stays clear of the line's name board
        for k, (label, _) in enumerate(stops):
            x = x0 + (x1 - x0) * (k + (1 if len(pts) > 2 else 0)) / (n - (0 if len(pts) > 2 else 1))
            p.append(f'<circle cx="{x:.0f}" cy="{y}" r="7" fill="{c["stop"]}" stroke="{col}" stroke-width="3.5"/>'
                     + text(x, y - 15 if k % 2 == 0 else y + 26, 'sm h m', label))
        bx = pts[-1][0] + 16 if pts[-1][0] > 560 else pts[-1][0] - 156
        p.append(f'<rect x="{bx}" y="{y - 22}" width="140" height="44" rx="10" fill="{col}" stroke="{ink}" stroke-width="1.5"/>'
                 f'<text x="{bx + 70}" y="{y - 3}" class="m" style="font:700 13px system-ui,sans-serif;fill:#fff">{esc(name)}</text>'
                 f'<text x="{bx + 70}" y="{y + 13}" class="m" style="font:11px system-ui,sans-serif;fill:#fff">{len(rows[cat])} · {esc(cat)}/</text>')
    # the interchange, with a slow pulse around it
    p.append(f'<rect x="482" y="266" width="156" height="68" rx="20" fill="none" stroke="{t["tab"]}" stroke-width="3" class="hp"/>'
             f'<rect x="490" y="274" width="140" height="52" rx="14" fill="{c["hub"]}" stroke="{ink}" stroke-width="2"/>'
             f'<text x="560" y="297" class="m" style="{MONO};font-size:14px;font-weight:700;fill:{c["hubink"]}">installers/</text>'
             f'<text x="560" y="314" class="m" style="font:11px system-ui,sans-serif;fill:{c["hubink"]}">&lt;category&gt;/&lt;file&gt;</text>')
    p.append(text(600, 500, 'lb h m', f'Every line of data/installers.tsv: {total} images and archives in {len(rows)} lines')
             + text(600, 520, 'cp h m', 'Each image or archive is one card. The Librarian fetches what fits; a file lands in installers/<category>/, the folder on its line.'))
    p.append('</g>')
    return ''.join(p)


TUBES = {   # a post room in cutaway: plaster walls, brass tubes, a junction cabinet
    'dark': dict(wall0='#171d26', wall1='#1f2733', floor='#2a2420', brass='#c9a24a', brass2='#8f6f2a', glass='#9fd3f0',
                 cab='#3b2f26', cab2='#2c231c', capsule='#e5e7eb', band='#ef4444', paper='#f1e6cc', desk='#6e4722'),
    'light': dict(wall0='#f6efe2', wall1='#ece2cf', floor='#c9b79a', brass='#b8862b', brass2='#8a6420', glass='#cde9f7',
                  cab='#7a5a3a', cab2='#5e4329', capsule='#ffffff', band='#dc2626', paper='#fffaf0', desk='#a0703f'),
}
TUBE_PORTS = ('9009', '9010', '9011', '9012', '9013')


def tubes(t, theme, h):
    """The croc relay: a pneumatic-tube post room in cutaway. A sender's desk on the left, a
    receiver's on the right, and between them the Ark's junction cabinet, five numbered ports,
    behind a password lock. Sealed capsules travel through the glass tubes; the code phrase goes
    across the room by word of mouth, never through the tubes. The internet is crossed out."""
    c = TUBES[theme]
    ink, line = t['ink'], t['line']
    fy = h - 96   # the floor
    p = [f'<defs><linearGradient id="tw" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c["wall0"]}"/>'
         f'<stop offset="1" stop-color="{c["wall1"]}"/></linearGradient>'
         f'<clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath></defs>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="url(#tw)"/>',
         f'<rect y="{fy}" width="{W}" height="{h - fy}" fill="{c["floor"]}"/><path d="M0 {fy}H{W}" stroke="{ink}" stroke-width="2"/>']
    # the internet, crossed out, up in the corner
    p.append(f'<g transform="translate(882 262)" opacity=".8"><g fill="{t["cloud"]}" stroke="{t["cloudline"]}" stroke-width="2">'
             f'<ellipse cx="-30" cy="8" rx="34" ry="22"/><ellipse cx="22" cy="6" rx="40" ry="26"/><ellipse cx="-2" cy="-12" rx="32" ry="24"/></g>'
             f'<path d="M-62 -34L62 40M-62 40L62 -34" stroke="{c["band"]}" stroke-width="5" stroke-linecap="round"/>'
             f'<text x="0" y="66" class="xs m h">the public relay: not needed</text></g>')
    # the two desks and their computers
    def desk(x, who, note):
        return (f'<rect x="{x}" y="{fy - 92}" width="210" height="14" rx="3" fill="{c["desk"]}" stroke="{ink}" stroke-width="2"/>'
                f'<path d="M{x + 14} {fy - 78}V{fy}M{x + 196} {fy - 78}V{fy}" stroke="{ink}" stroke-width="5"/>'
                + laptop(x + 50, fy - 168, 110, t)
                + text(x + 70, fy - 190, 'lb h m', who) + text(x + 105, fy - 52, 'xs h m', note))
    p.append(desk(60, 'Sender', 'croc --relay <ark>:9009 send'))
    p.append(desk(930, 'Receiver', 'same relay + password, the code'))
    # the junction cabinet: the Ark's relay
    cx, cy, cw, ch = 470, 170, 260, 300
    p.append(f'<rect x="{cx}" y="{cy}" width="{cw}" height="{ch}" rx="10" fill="{c["cab"]}" stroke="{ink}" stroke-width="2.5"/>'
             f'<rect x="{cx + 12}" y="{cy + 12}" width="{cw - 24}" height="44" rx="6" fill="{c["cab2"]}" stroke="{ink}" stroke-width="1.5"/>'
             f'<text x="{cx + cw / 2}" y="{cy + 41}" class="m" style="font:italic 700 20px Georgia,serif;fill:{c["brass"]}">The Ark: croc relay</text>')
    for k, port in enumerate(TUBE_PORTS):
        px = cx + 34 + k * 48
        p.append(f'<circle cx="{px}" cy="{cy + 104}" r="17" fill="{c["brass"]}" stroke="{ink}" stroke-width="2"/>'
                 f'<circle cx="{px}" cy="{cy + 104}" r="9" fill="{c["cab2"]}"/>'
                 f'<text x="{px}" y="{cy + 140}" class="m" style="font:600 11px ui-monospace,monospace;fill:{c["paper"]}">{port}</text>')
    # the password lock on the cabinet door
    lx, ly = cx + cw / 2, cy + 210
    p.append(f'<path d="M{lx - 16} {ly}v-14a16 16 0 0 1 32 0v14" fill="none" stroke="{c["brass"]}" stroke-width="5"/>'
             f'<rect x="{lx - 26}" y="{ly}" width="52" height="40" rx="6" fill="{c["brass"]}" stroke="{ink}" stroke-width="2"/>'
             f'<circle cx="{lx}" cy="{ly + 16}" r="5" fill="{c["cab2"]}"/><path d="M{lx} {ly + 18}v10" stroke="{c["cab2"]}" stroke-width="4"/>'
             f'<text x="{lx}" y="{ly + 66}" class="m" style="font:12px system-ui,sans-serif;fill:{c["paper"]}">--pass: only your LAN\'s people</text>')
    # the tubes: sender up, across into port 9009; out of port 9010 and down to the receiver
    send = f'M198 {fy - 168}V140H{cx + 34}V{cy + 87}'
    recv = f'M{cx + 82} {cy + 87}V120H1068V{fy - 168}'
    for d in (send, recv):
        p.append(f'<path d="{d}" fill="none" stroke="{ink}" stroke-width="22" stroke-linejoin="round" opacity=".55"/>'
                 f'<path d="{d}" fill="none" stroke="{c["glass"]}" stroke-width="16" stroke-linejoin="round" opacity=".55"/>'
                 f'<path d="{d}" fill="none" stroke="#fff" stroke-width="3" stroke-linejoin="round" opacity=".35" transform="translate(-4 -4)"/>')
    for x in (198, 1068):
        p.append(f'<rect x="{x - 20}" y="{fy - 176}" width="40" height="14" rx="3" fill="{c["brass"]}" stroke="{ink}" stroke-width="1.5"/>')
    # a sealed capsule at rest beside each desk, and travelling ones (encrypted: banded and locked)
    def capsule(extra=''):
        return (f'<g{extra}><rect x="-20" y="-9" width="40" height="18" rx="9" fill="{c["capsule"]}" stroke="{ink}" stroke-width="1.5"/>'
                f'<rect x="-4" y="-9" width="8" height="18" fill="{c["band"]}"/>'
                f'<path d="M-12 -2v-3a3 3 0 0 1 6 0v3" fill="none" stroke="{ink}" stroke-width="1.2"/>'
                f'<rect x="-13.5" y="-2" width="9" height="7" rx="1.5" fill="{ink}"/></g>')
    p.append(f'<g transform="translate(244 {fy - 104})">{capsule()}</g>')
    for k in range(2):
        p.append(f'<g class="go" style="offset-path:path(\'{send}\');animation-duration:6s;animation-delay:{k * 3}s">{capsule()}</g>'
                 f'<g class="go" style="offset-path:path(\'{recv}\');animation-duration:6s;animation-delay:{1.5 + k * 3}s">{capsule()}</g>')
    # the code phrase, said across the room, not sent through the tubes
    p.append(f'<path d="M270 {fy - 40}Q600 {fy + 10} 930 {fy - 40}" class="ld"/>'
             f'<g transform="translate(600 {fy - 62})"><rect x="-140" y="-20" width="280" height="40" rx="20" fill="{c["paper"]}" stroke="{ink}" stroke-width="1.5"/>'
             f'<text x="0" y="6" class="m" style="font:italic 15px Georgia,serif;fill:#1f2328">"7788 amber otter lantern"</text></g>'
             + text(600, fy - 28, 'xs h m', 'the code phrase goes by word of mouth, never through the tubes'))
    p.append(text(600, h - 50, 'lb h m', 'Files cross the LAN through the Ark, sealed end to end: no accounts, no internet')
             + text(600, h - 28, 'cp h m', 'Enable it with VALARK_SERVICES="... croc"; scripts/services/croc.sh creds prints the address and password'))
    p.append('</g>')
    return ''.join(p)


RECIPE = {   # a kitchen wall: tiles, a pinned index card, a stove
    'dark': dict(tile='#1b2430', tile2='#16202a', grout='#26323f', card='#f1e6cc', cardline='#b9c9de', pin='#ef4444',
                 jar='#9cc7e8', lid='#8a6a3f', oven='#3a4654', oven2='#2b3541', glow='#fb923c', loaf='#d6a25a', crust='#a8702e'),
    'light': dict(tile='#f3efe6', tile2='#ebe5d8', grout='#d9d1bf', card='#fffaf0', cardline='#a9c3e0', pin='#dc2626',
                  jar='#bfe0f5', lid='#b08850', oven='#cfd6dd', oven2='#b6c0ca', glow='#f97316', loaf='#e3b06a', crust='#b7792f'),
}
RECIPE_STEPS = (
    ('Gather', 'CMake + Ninja from Library > Developer stack (or the dev-toolchain APT set)', ''),
    ('Mix', 'cmake -S . -B build -G Ninja -DGGML_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=<arch>',
     '<arch>: 87 Jetson Orin, 110 Jetson Thor, 121 GB10'),
    ('Bake', 'cmake --build build -j$(nproc)', ''),
)
RECIPE_LOAVES = ('llama-cli', 'whisper-cli', 'sd-cli')


def recipe(t, theme, h):
    """Building from source: a recipe card pinned to a kitchen wall. Ingredients in jars (the
    source clone, CMake, Ninja, all from the Ark), three numbered steps, and a stove whose oven
    turns the dough into the programs. No shop (internet) in the picture: everything is in the
    pantry already."""
    c = RECIPE[theme]
    ink, line = t['ink'], t['line']
    p = [f'<defs><pattern id="tiles" width="60" height="60" patternUnits="userSpaceOnUse">'
         f'<rect width="60" height="60" fill="{c["tile"]}"/><rect x="2" y="2" width="56" height="56" fill="{c["tile2"]}"/>'
         f'<path d="M0 0H60V60" fill="none" stroke="{c["grout"]}" stroke-width="2"/></pattern>'
         f'<clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath>'
         f'<radialGradient id="ovn"><stop offset="0" stop-color="{c["glow"]}" stop-opacity=".95"/>'
         f'<stop offset="1" stop-color="{c["glow"]}" stop-opacity=".15"/></radialGradient></defs>',
         '<style>.heat{animation:heat 2.6s ease-in-out infinite alternate}@keyframes heat{from{opacity:.55}to{opacity:1}}'
         '.steam{animation:steam 4s ease-out infinite}@keyframes steam{0%{opacity:0;transform:translateY(8px)}40%{opacity:.7}100%{opacity:0;transform:translateY(-26px)}}</style>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="url(#tiles)"/>',
         f'<rect x="0" y="{h - 70}" width="{W}" height="70" fill="{t["wood2"]}"/><rect x="0" y="{h - 74}" width="{W}" height="8" fill="{t["wood"]}"/>']
    # the card, pinned, slightly turned
    cx0, cy0, cw, chh = 56, 112, 690, 330
    lines = ''.join(f'<path d="M{cx0 + 20} {cy0 + 70 + k * 26}H{cx0 + cw - 20}" stroke="{c["cardline"]}" stroke-width="1"/>' for k in range(10))
    card = [f'<rect x="{cx0 + 6}" y="{cy0 + 8}" width="{cw}" height="{chh}" rx="4" fill="#000" opacity=".18"/>',
            f'<rect x="{cx0}" y="{cy0}" width="{cw}" height="{chh}" rx="4" fill="{c["card"]}" stroke="{ink}" stroke-width="1.5"/>',
            f'<path d="M{cx0 + 20} {cy0 + 48}H{cx0 + cw - 20}" stroke="{c["pin"]}" stroke-width="1.5"/>', lines,
            f'<text x="{cx0 + 24}" y="{cy0 + 36}" style="font:italic 700 22px Georgia,serif;fill:#1f2328">GPU llama.cpp, whisper.cpp, sd.cpp</text>',
            f'<text x="{cx0 + cw - 22}" y="{cy0 + 36}" class="e" style="font:italic 13px Georgia,serif;fill:#4b5563">serves any arm64 box, no internet</text>']
    for i, (verb, what, note) in enumerate(RECIPE_STEPS):
        y = cy0 + 92 + i * 78
        card.append(f'<circle cx="{cx0 + 40}" cy="{y}" r="17" fill="none" stroke="{ACCENTS[i]}" stroke-width="2.5"/>'
                    f'<text x="{cx0 + 40}" y="{y + 6}" class="m" style="font:700 17px Georgia,serif;fill:#1f2328">{i + 1}</text>'
                    f'<text x="{cx0 + 70}" y="{y + 6}" style="font:italic 700 19px Georgia,serif;fill:#1f2328">{esc(verb)}</text>'
                    f'<text x="{cx0 + 70}" y="{y + 32}" style="font:12px ui-monospace,Menlo,monospace;fill:#374151">{esc(what)}</text>'
                    + (f'<text x="{cx0 + 70}" y="{y + 50}" style="font:italic 12px Georgia,serif;fill:#4b5563">{esc(note)}</text>' if note else ''))
    card.append(f'<text x="{cx0 + 24}" y="{cy0 + chh - 18}" style="font:italic 13px Georgia,serif;fill:#4b5563">'
                f'Full recipe: the INSTALL.txt beside each arm64 source folder. sd.cpp says -DSD_CUDA=ON.</text>')
    p.append(f'<g transform="rotate(-1.5 {cx0 + cw / 2} {cy0})">{"".join(card)}'
             f'<circle cx="{cx0 + cw / 2}" cy="{cy0 + 6}" r="8" fill="{c["pin"]}" stroke="{ink}" stroke-width="1.5"/></g>')
    # the pantry shelf: three jars of ingredients, all already on the Ark
    sy = h - 96
    p.append(f'<rect x="60" y="{sy}" width="660" height="12" rx="3" fill="{t["wood"]}" stroke="{ink}" stroke-width="1.5"/>')
    for i, (lab, sub) in enumerate((('source', 'tools/linux-arm64/'), ('CMake', 'dev-stack/'), ('Ninja', 'dev-stack/'))):
        jx = 140 + i * 220
        fill = (f'<g stroke="{ink}" stroke-width="1"><rect x="{jx - 30}" y="{sy - 56}" width="22" height="14" fill="{ACCENTS[3]}"/>'
                f'<rect x="{jx - 4}" y="{sy - 60}" width="22" height="18" fill="{ACCENTS[1]}"/><rect x="{jx + 20}" y="{sy - 52}" width="14" height="10" fill="{ACCENTS[5]}"/></g>'
                if i == 0 else
                f'<path d="M{jx - 26} {sy - 40}l14 -26l14 26z" fill="{ACCENTS[4]}" stroke="{ink}" stroke-width="1"/>'
                f'<path d="M{jx + 2} {sy - 40}l14 -26l14 26z" fill="{ACCENTS[0]}" stroke="{ink}" stroke-width="1"/>'
                if i == 1 else
                ''.join(f'<path d="M{jx - 24 + k * 16} {sy - 42}l8 -18l8 18" fill="none" stroke="{ACCENTS[2]}" stroke-width="3"/>' for k in range(3)))
        p.append(f'<rect x="{jx - 58}" y="{sy - 112}" width="116" height="112" rx="14" fill="{c["jar"]}" fill-opacity=".35" stroke="{ink}" stroke-width="2"/>'
                 f'{fill}<rect x="{jx - 48}" y="{sy - 124}" width="96" height="16" rx="4" fill="{c["lid"]}" stroke="{ink}" stroke-width="1.5"/>'
                 f'<rect x="{jx - 52}" y="{sy - 100}" width="104" height="34" rx="3" fill="{c["card"]}" stroke="{ink}" stroke-width="1"/>'
                 f'<text x="{jx}" y="{sy - 86}" class="m" style="font:italic 700 13px Georgia,serif;fill:#1f2328">{lab}</text>'
                 f'<text x="{jx}" y="{sy - 72}" class="m" style="font:9.5px ui-monospace,monospace;fill:#4b5563">{sub}</text>')
    # the stove: an oven whose window glows, and the finished programs cooling on a rack
    ox, oy = 800, 196
    p.append(f'<rect x="{ox}" y="{oy}" width="330" height="290" rx="10" fill="{c["oven"]}" stroke="{ink}" stroke-width="2.5"/>'
             f'<rect x="{ox}" y="{oy}" width="330" height="46" rx="10" fill="{c["oven2"]}" stroke="{ink}" stroke-width="2.5"/>'
             + ''.join(f'<g transform="translate({ox + 50 + k * 56} {oy + 23})"><circle r="12" fill="{t["halo"]}" stroke="{ink}" stroke-width="2"/>'
                       f'<path d="M0 0V-9" stroke="{ink}" stroke-width="2.5" stroke-linecap="round" transform="rotate({40 + k * 50})"/></g>' for k in range(4))
             + f'<rect x="{ox + 30}" y="{oy + 74}" width="270" height="150" rx="12" fill="{c["oven2"]}" stroke="{ink}" stroke-width="2.5"/>'
             f'<rect x="{ox + 48}" y="{oy + 92}" width="234" height="114" rx="8" fill="url(#ovn)" class="heat"/>'
             f'<path d="M{ox + 48} {oy + 92}h234v114h-234z" fill="none" stroke="{ink}" stroke-width="1.5"/>'
             f'<path d="M{ox + 80} {oy + 64}h170" stroke="{ink}" stroke-width="6" stroke-linecap="round"/>'
             f'<ellipse cx="{ox + 165}" cy="{oy + 180}" rx="58" ry="20" fill="{c["loaf"]}" stroke="{c["crust"]}" stroke-width="3"/>'
             f'<text x="{ox + 165}" y="{oy + 128}" class="m" style="font:12px ui-monospace,monospace;fill:#1f2328">build/</text>'
             + ''.join(f'<path d="M{ox + 120 + k * 45} {oy - 6}q-8 -14 0 -28q8 -14 0 -28" fill="none" stroke="{t["muted"]}" stroke-width="2.5" '
                       f'stroke-linecap="round" class="steam" style="animation-delay:{k * 1.3:.1f}s"/>' for k in range(3)))
    # the rack: build/bin/, the loaves out of the oven
    ry = h - 112
    p.append(f'<path d="M{ox + 20} {ry}H{ox + 310}" stroke="{ink}" stroke-width="3"/>'
             + ''.join(f'<path d="M{ox + 30 + k * 28} {ry}v8" stroke="{ink}" stroke-width="2"/>' for k in range(11))
             + f'<text x="{ox + 165}" y="{ry + 24}" class="xs m h">build/bin/: the programs, ready to run</text>')
    for k, name in enumerate(RECIPE_LOAVES):
        lx = ox + 70 + k * 95
        p.append(f'<g class="pop" style="animation-delay:{.6 + k * .5:.1f}s"><ellipse cx="{lx}" cy="{ry - 16}" rx="40" ry="16" fill="{c["loaf"]}" stroke="{c["crust"]}" stroke-width="2.5"/>'
                 + ''.join(f'<path d="M{lx - 18 + j * 14} {ry - 26}l8 8" stroke="{c["crust"]}" stroke-width="2"/>' for j in range(3))
                 + f'<text x="{lx}" y="{ry - 40}" class="sm m h">{name}</text></g>')
    # a dough ball travelling from the shelf into the oven
    p.append(f'<circle r="12" fill="{c["loaf"]}" stroke="{c["crust"]}" stroke-width="2" class="go" '
             f'style="offset-path:path(\'M580 {sy - 130}C690 {sy - 200} 760 {oy + 330} {ox + 165} {oy + 180}\');animation-duration:7s"/>')
    p.append(text(600, h - 30, 'lb h m', 'No upstream CUDA build for arm64: the Ark carries the source, the compiler kit and the recipe'))
    p.append('</g>')
    return ''.join(p)


SWITCH = {   # a telephone exchange: panelled wall, a walnut switchboard, brass jacks, cords
    'dark': dict(wall='#1a2230', panel='#232d3d', board='#3a2a1e', board2='#2b1f16', face='#1d1712', brass='#c9a24a',
                 cord0='#ef4444', cord1='#38bdf8', cord2='#a3e635', lamp='#fcd34d', lampoff='#4b3a24', card='#f1e6cc'),
    'light': dict(wall='#efe6d4', panel='#e4d8bf', board='#8a5a34', board2='#6b4426', face='#3b2a1d', brass='#b8862b',
                  cord0='#dc2626', cord1='#0284c7', cord2='#65a30d', lamp='#f59e0b', lampoff='#7a5c3c', card='#fffaf0'),
}
SWITCH_JACKS = (('laptop', '100.64.0.1'), ('phone', '100.64.0.2'), ('desktop', '100.64.0.3'), ('the Ark', '100.64.0.4'))


def switchboard(t, theme, h):
    """Headscale: a telephone exchange switchboard seen face on. The operator (Headscale) knows
    every machine's line and introduces them, with patch cords; once introduced, two machines talk
    directly (WireGuard, peer to peer), and the built-in DERP relay is the party line they fall back
    on when no direct path works. The internet's control plane is crossed out."""
    c = SWITCH[theme]
    ink = t['ink']
    p = [f'<defs><clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath>'
         f'<pattern id="pnl" width="120" height="160" patternUnits="userSpaceOnUse"><rect width="120" height="160" fill="{c["wall"]}"/>'
         f'<rect x="8" y="8" width="104" height="144" rx="4" fill="{c["panel"]}"/></pattern></defs>',
         '<style>.lamp{animation:lamp 1.8s ease-in-out infinite alternate}@keyframes lamp{from{opacity:.45}to{opacity:1}}'
         '.plug{animation:plug 6s ease-in-out infinite}@keyframes plug{0%,15%{opacity:0}30%,100%{opacity:1}}</style>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="url(#pnl)"/>',
         f'<rect y="{h - 80}" width="{W}" height="80" fill="{t["wood2"]}"/><rect y="{h - 84}" width="{W}" height="8" fill="{t["wood"]}"/>']
    # the internet's control server, crossed out, top right
    p.append(f'<g transform="translate(1040 150)" opacity=".85"><g fill="{t["cloud"]}" stroke="{t["cloudline"]}" stroke-width="2">'
             f'<ellipse cx="-30" cy="8" rx="34" ry="22"/><ellipse cx="22" cy="6" rx="40" ry="26"/><ellipse cx="-2" cy="-12" rx="32" ry="24"/></g>'
             f'<path d="M-62 -34L62 40M-62 40L62 -34" stroke="{c["cord0"]}" stroke-width="5" stroke-linecap="round"/>'
             f'<text x="0" y="66" class="xs m h">the internet control server:</text><text x="0" y="81" class="xs m h">not needed</text></g>')
    # the switchboard
    bx, by, bw, bh = 300, 104, 600, 420
    p.append(f'<rect x="{bx}" y="{by}" width="{bw}" height="{bh}" rx="12" fill="{c["board"]}" stroke="{ink}" stroke-width="2.5"/>'
             f'<rect x="{bx + 18}" y="{by + 16}" width="{bw - 36}" height="48" rx="6" fill="{c["board2"]}" stroke="{c["brass"]}" stroke-width="1.5"/>'
             f'<text x="{bx + bw / 2}" y="{by + 48}" class="m" style="font:italic 700 22px Georgia,serif;fill:{c["brass"]}">The Ark: Headscale exchange</text>'
             f'<rect x="{bx + 18}" y="{by + 80}" width="{bw - 36}" height="250" rx="6" fill="{c["face"]}"/>')
    # one jack per machine: a lamp, a brass socket, a name card with its tailnet address
    jx = [bx + 90 + k * 140 for k in range(len(SWITCH_JACKS))]
    jy = by + 230
    for k, (name, ip) in enumerate(SWITCH_JACKS):
        x = jx[k]
        p.append(f'<circle cx="{x}" cy="{by + 112}" r="11" fill="{c["lamp"]}" class="lamp" style="animation-delay:{k * .4:.1f}s"/>'
                 f'<text x="{x}" y="{by + 142}" class="m" style="font:10px system-ui,sans-serif;fill:{c["card"]}">online</text>'
                 f'<circle cx="{x}" cy="{jy}" r="15" fill="{c["brass"]}" stroke="{ink}" stroke-width="2"/><circle cx="{x}" cy="{jy}" r="6" fill="{c["face"]}"/>'
                 f'<rect x="{x - 56}" y="{jy + 34}" width="112" height="44" rx="3" fill="{c["card"]}" stroke="{c["brass"]}" stroke-width="1.5"/>'
                 f'<text x="{x}" y="{jy + 53}" class="m" style="font:italic 700 14px Georgia,serif;fill:#1f2328">{esc(name)}</text>'
                 f'<text x="{x}" y="{jy + 70}" class="m" style="font:11px ui-monospace,monospace;fill:#374151">{ip}</text>')
    # patch cords: the operator connects laptop-desktop and phone-the Ark
    for (a, b), col, d in (((0, 2), c['cord0'], 0), ((1, 3), c['cord1'], 2.5)):
        x1, x2 = jx[a], jx[b]
        p.append(f'<path d="M{x1} {jy}C{x1} {jy - 76} {x2} {jy - 76} {x2} {jy}" fill="none" stroke="{col}" stroke-width="5" '
                 f'stroke-linecap="round" class="plug" style="animation-delay:{d}s"/>')
    # the DERP party line: a jack on the side, labelled
    p.append(f'<g transform="translate({bx + bw - 70} {by + 372})"><rect x="-58" y="-24" width="116" height="48" rx="6" fill="{c["board2"]}" stroke="{c["brass"]}" stroke-width="1.5"/>'
             f'<text x="0" y="-4" class="m" style="font:700 12px system-ui,sans-serif;fill:{c["brass"]}">DERP relay</text>'
             f'<text x="0" y="13" class="m" style="font:10px system-ui,sans-serif;fill:{c["card"]}">the party line</text></g>')
    # the key hook: a reusable join key
    p.append(f'<g transform="translate({bx + 70} {by + 372})"><path d="M0 -22v10" stroke="{c["brass"]}" stroke-width="3"/>'
             f'<circle cx="0" cy="0" r="12" fill="none" stroke="{c["brass"]}" stroke-width="4"/>'
             f'<path d="M12 0h34M36 0v10M44 0v8" stroke="{c["brass"]}" stroke-width="4" stroke-linecap="round"/>'
             f'<text x="90" y="-2" class="m" style="font:10px system-ui,sans-serif;fill:{c["card"]}">authkey: a reusable</text>'
             f'<text x="90" y="12" class="m" style="font:10px system-ui,sans-serif;fill:{c["card"]}">key, valid 24h</text></g>')
    # below: two machines, once introduced, talking directly
    fy = h - 84
    for lx, who in ((70, 'laptop'), (1010, 'desktop')):
        p.append(f'<rect x="{lx - 30}" y="{fy - 34}" width="180" height="12" rx="3" fill="{t["wood"]}" stroke="{ink}" stroke-width="2"/>'
                 f'<path d="M{lx - 18} {fy - 22}V{fy}M{lx + 138} {fy - 22}V{fy}" stroke="{ink}" stroke-width="4"/>'
                 + laptop(lx, fy - 125, 120, t) + text(lx + 60, fy - 141, 'lb h m', who))
    direct = f'M196 {fy - 75}C420 {fy - 20} 780 {fy - 20} 1004 {fy - 75}'
    p.append(f'<path d="{direct}" fill="none" stroke="{c["cord0"]}" stroke-width="2.5" stroke-dasharray="8 6"/>'
             + text(600, fy - 62, 'sm h m', 'then they talk directly: WireGuard, peer to peer, encrypted end to end'))
    for k in range(2):
        p.append(f'<circle r="6" fill="{c["lamp"]}" class="go" style="offset-path:path(\'{direct}\');animation-duration:5s;animation-delay:{k * 2.5}s"/>')
    p.append(text(600, h - 50, 'lb h m', 'The Tailscale apps the Ark mirrors log in here instead: a private mesh VPN with no internet')
             + text(600, h - 28, 'cp h m', 'Enable it with VALARK_SERVICES="... headscale"; scripts/services/headscale.sh authkey prints the tailscale up command'))
    p.append('</g>')
    return ''.join(p)


BENTO = {   # a lacquered lunch box seen from straight above, on a wooden table
    'dark': dict(table='#3a2a1e', table2='#33251a', box='#7f1d1d', box2='#5b1515', rim='#c9a24a', cell='#1c2330',
                 rice='#e9e4d4', nori='#1f2a1f', egg='#f2c14e', salmon='#f08a5d', green='#7cb342', card='#f1e6cc'),
    'light': dict(table='#d9b98f', table2='#cfad80', box='#b91c1c', box2='#991b1b', rim='#b8862b', cell='#fff8ec',
                  rice='#fffdf6', nori='#2e3b2e', egg='#f6c445', salmon='#f4895f', green='#7cb342', card='#fffaf0'),
}
BENTO_CELLS = (   # (title, file or source, how, x, y, w, h, filling)
    ('Windows', 'PortableGit-<v>-64-bit.7z.exe', 'run it, pick a folder: git, Git Bash, GUI', 0, 0, 2, 1, 'salmon'),
    ('Windows, scripts', 'MinGit-<v>-64-bit.zip', 'just git.exe: unzip, add cmd\\ to PATH', 2, 0, 1, 1, 'egg'),
    ('Any compiler', 'git-<v>.tar.xz (kernel.org)', 'a minimal make needs only zlib', 0, 1, 1, 1, 'rice'),
    ('Linux', 'the dev-toolchain .deb set', 'apt-get install git, offline', 1, 1, 1, 1, 'green'),
    ('macOS', 'the source, with Apple\'s', 'Command Line Tools (online or sign-in)', 2, 1, 1, 1, 'nori'),
)


def bento(t, theme, h):
    """Git for every machine: a bento box seen from straight above. Each compartment is one way
    to get git with no internet: PortableGit and MinGit for Windows, the upstream source for any
    box with a compiler, the dev-toolchain .deb set for Linux, and the source again for a Mac that
    has Apple's Command Line Tools. Every file was checked against upstream's sha256."""
    c = BENTO[theme]
    ink = t['ink']
    p = [f'<defs><clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath>'
         f'<pattern id="grain" width="240" height="40" patternUnits="userSpaceOnUse"><rect width="240" height="40" fill="{c["table"]}"/>'
         f'<path d="M0 12C60 6 120 18 240 10M0 30C80 24 160 36 240 28" fill="none" stroke="{c["table2"]}" stroke-width="3"/></pattern></defs>',
         '<style>.steam{animation:steam 4s ease-out infinite}@keyframes steam{0%{opacity:0;transform:translateY(6px)}40%{opacity:.7}100%{opacity:0;transform:translateY(-22px)}}</style>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="url(#grain)"/>']
    bx, by, bw, bh = 150, 120, 900, 470
    p.append(f'<rect x="{bx + 10}" y="{by + 14}" width="{bw}" height="{bh}" rx="26" fill="#000" opacity=".25"/>'
             f'<rect x="{bx}" y="{by}" width="{bw}" height="{bh}" rx="26" fill="{c["box"]}" stroke="{ink}" stroke-width="2.5"/>'
             f'<rect x="{bx + 10}" y="{by + 10}" width="{bw - 20}" height="{bh - 20}" rx="20" fill="none" stroke="{c["rim"]}" stroke-width="2"/>')
    cw, ch, pad = (bw - 40) / 3, (bh - 40) / 2, 10
    for k, (title, f, how, gx, gy, gw, gh, fill) in enumerate(BENTO_CELLS):
        x, y = bx + 20 + gx * cw + pad / 2, by + 20 + gy * ch + pad / 2
        w, hh = gw * cw - pad, gh * ch - pad
        p.append(f'<rect x="{x:.0f}" y="{y:.0f}" width="{w:.0f}" height="{hh:.0f}" rx="12" fill="{c["cell"]}" stroke="{c["box2"]}" stroke-width="4"/>')
        # the food: a few pieces in the compartment's colour, top left
        for j in range(3):
            fx, fy = x + 34 + j * 30, y + 38 + (j % 2) * 8
            if fill == 'rice':
                p.append(f'<ellipse cx="{fx:.0f}" cy="{fy:.0f}" rx="14" ry="10" fill="{c["rice"]}" stroke="{ink}" stroke-width="1"/>')
            elif fill == 'nori':
                p.append(f'<rect x="{fx - 12:.0f}" y="{fy - 10:.0f}" width="24" height="20" rx="3" fill="{c["nori"]}" stroke="{ink}" stroke-width="1"/>'
                         f'<ellipse cx="{fx:.0f}" cy="{fy:.0f}" rx="7" ry="6" fill="{c["rice"]}"/>')
            elif fill == 'green':
                p.append(f'<path d="M{fx - 12:.0f} {fy + 8:.0f}Q{fx:.0f} {fy - 18:.0f} {fx + 12:.0f} {fy + 8:.0f}Z" fill="{c["green"]}" stroke="{ink}" stroke-width="1"/>')
            else:
                p.append(f'<rect x="{fx - 13:.0f}" y="{fy - 9:.0f}" width="26" height="18" rx="6" fill="{c[fill]}" stroke="{ink}" stroke-width="1"/>')
        # the label card tucked in the compartment
        lx, ly = x + 16, y + hh - 112
        p.append(f'<rect x="{lx:.0f}" y="{ly:.0f}" width="{w - 32:.0f}" height="96" rx="6" fill="{c["card"]}" stroke="{c["rim"]}" stroke-width="1.5"/>'
                 f'<text x="{lx + 14:.0f}" y="{ly + 28:.0f}" style="font:italic 700 18px Georgia,serif;fill:#1f2328">{esc(title)}</text>'
                 f'<text x="{lx + 14:.0f}" y="{ly + 52:.0f}" style="font:12px ui-monospace,Menlo,monospace;fill:#374151">{esc(f)}</text>'
                 f'<text x="{lx + 14:.0f}" y="{ly + 76:.0f}" style="font:italic 12.5px Georgia,serif;fill:#4b5563">{esc(how)}</text>')
    # steam over the box (animated; the scene is complete without it), and chopsticks
    p.append(''.join(f'<path d="M{430 + k * 170} {by - 8}q-8 -14 0 -28q8 -14 0 -28" fill="none" stroke="{t["muted"]}" stroke-width="2.5" '
                     f'stroke-linecap="round" class="steam" style="animation-delay:{k * 1.1:.1f}s"/>' for k in range(3)))
    p.append(f'<g transform="rotate(-8 1110 360)"><rect x="1090" y="140" width="10" height="420" rx="4" fill="{t["wood"]}" stroke="{ink}" stroke-width="1.5"/>'
             f'<rect x="1112" y="150" width="10" height="410" rx="4" fill="{t["wood"]}" stroke="{ink}" stroke-width="1.5"/></g>')
    p.append(text(600, h - 58, 'lb h m', 'One git for every machine, no internet: every mirrored file checked against upstream\'s sha256')
             + text(600, h - 34, 'cp h m', 'scripts/tools/git.sh mirrors it; the INSTALL.txt in each tools/<platform>/git/ says which to use'))
    p.append('</g>')
    return ''.join(p)


GALLERY = {   # a gallery wall with three frames under spotlights
    'dark': dict(wall0='#191d26', wall1='#232937', floor='#2b2219', floor2='#241c15', frame='#c9a24a', frame2='#8f6f2a',
                 canvas='#e9e1cf', canvasink='#3a3a3a', empty='#11151c', beam='#fde68a', label='#f1e6cc', labelink='#1f2328',
                 rope='#b91c1c', tape='#f59e0b'),
    'light': dict(wall0='#f7f2e8', wall1='#ece3d2', floor='#b58a5c', floor2='#a27a4f', frame='#a87b25', frame2='#7d5a19',
                  canvas='#fffdf6', canvasink='#4b5563', empty='#ddd4c2', beam='#fbbf24', label='#fffaf0', labelink='#1f2328',
                  rope='#b91c1c', tape='#d97706'),
}


def gallery(t, theme, h):
    """What the Wikipedia banner promises: a gallery wall with three frames, one per English
    Wikipedia build. The frame "with images" (maxi) hangs empty behind a rope and tape:
    its ZIM is still a .part file, so it is not on the box and nothing claims it. The frame
    "without images" (nopic) is lit and hung: the banner names that build, and its Open
    button walks straight into that book in the Kiwix reader. The "short version" (mini)
    hangs too, the next best. Only a complete file is ever counted as mirrored."""
    c = GALLERY[theme]
    ink = t['ink']
    fy = h - 110
    p = [f'<defs><linearGradient id="gw" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c["wall0"]}"/>'
         f'<stop offset="1" stop-color="{c["wall1"]}"/></linearGradient>'
         f'<linearGradient id="gb" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c["beam"]}" stop-opacity=".55"/>'
         f'<stop offset="1" stop-color="{c["beam"]}" stop-opacity="0"/></linearGradient>'
         f'<clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath></defs>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="url(#gw)"/>',
         f'<rect y="{fy}" width="{W}" height="{h - fy}" fill="{c["floor"]}"/>'
         + ''.join(f'<path d="M{x} {fy}V{h}" stroke="{c["floor2"]}" stroke-width="3"/>' for x in range(60, W, 120))]
    frames = (
        (250, 'maxi', 'With images', 'wikipedia_en_all_maxi...zim.part', False),
        (600, 'nopic', 'Without images', 'all 6.8 million articles', True),
        (950, 'mini', 'Short version', 'the opening of each article', True),
    )
    for k, (x, flav, name, sub, hung) in enumerate(frames):
        top, fw, fh = 150, 230, 190
        if hung:
            p.append(f'<path d="M{x - 30} 0L{x - 150} {fy}H{x + 150}L{x + 30} 0Z" fill="url(#gb)" class="tw" '
                     f'style="animation-delay:-{k * 1.3:.1f}s"/>')
            p.append(f'<rect x="{x - fw / 2 - 14}" y="{top - 14}" width="{fw + 28}" height="{fh + 28}" fill="{c["frame"]}" stroke="{c["frame2"]}" stroke-width="3"/>'
                     f'<rect x="{x - fw / 2}" y="{top}" width="{fw}" height="{fh}" fill="{c["canvas"]}"/>')
            # a page of an encyclopedia: a big W, lines of text, a picture only on maxi
            p.append(f'<text x="{x - fw / 2 + 22}" y="{top + 52}" style="font:700 42px Georgia,serif;fill:{c["canvasink"]}">W</text>')
            for i in range(6):
                lw = fw - 70 - (i % 3) * 22 if flav == 'nopic' else (fw - 120 if i < 2 else 0)
                if lw > 0:
                    p.append(f'<path d="M{x - fw / 2 + 66 if i < 2 else x - fw / 2 + 22} {top + 32 + i * 24}h{lw}" '
                             f'stroke="{c["canvasink"]}" stroke-width="5" stroke-linecap="round" opacity=".55"/>')
        else:
            # the empty hook, the outline where the frame will go, the rope and tape
            p.append(f'<rect x="{x - fw / 2 - 14}" y="{top - 14}" width="{fw + 28}" height="{fh + 28}" fill="{c["empty"]}" '
                     f'stroke="{t["line"]}" stroke-width="2.5" stroke-dasharray="10 8"/>'
                     f'<circle cx="{x}" cy="{top - 30}" r="5" fill="{t["line"]}"/>')
            p.append(f'<path d="M{x - fw / 2 - 30} {top + 70}L{x + fw / 2 + 30} {top + 130}M{x - fw / 2 - 30} {top + 130}L{x + fw / 2 + 30} {top + 70}" '
                     f'stroke="{c["tape"]}" stroke-width="12" opacity=".85"/>')
            p.append(f'<path d="M{x - 150} {fy - 70}Q{x} {fy - 20} {x + 150} {fy - 70}" fill="none" stroke="{c["rope"]}" stroke-width="7" class="sway"/>'
                     f'<path d="M{x - 150} {fy - 80}V{fy}M{x + 150} {fy - 80}V{fy}" stroke="{c["frame2"]}" stroke-width="8" stroke-linecap="round"/>')
            p.append(text(x, top + 104, 'lb h m', 'still downloading'))
        # the museum label under each frame
        ly = top + fh + 30
        p.append(f'<rect x="{x - 110}" y="{ly}" width="220" height="56" rx="4" fill="{c["label"]}" stroke="{ink}" stroke-width="1.5"/>'
                 f'<text x="{x}" y="{ly + 22}" class="m" style="font:700 13px system-ui,sans-serif;fill:{c["labelink"]}">{name}</text>'
                 f'<text x="{x}" y="{ly + 42}" class="m" style="font:12px system-ui,sans-serif;fill:{c["labelink"]}">{esc(sub)}</text>')
    # a visitor walking to the lit frame (traveller), and where the door leads
    p.append(f'<g class="go" style="offset-path:path(\'M80 {fy - 40}H600\')"><circle cy="-46" r="12" fill="{ink}"/>'
             f'<path d="M0 -34v36M0 -24l-14 16M0 -24l14 16M0 2l-10 30M0 2l10 30" stroke="{ink}" stroke-width="5" stroke-linecap="round"/></g>')
    p.append(text(600, 120, 'it h m', 'Open Wikipedia → this book, in the Kiwix reader'))
    p.append(text(600, h - 60, 'cp h m', 'The banner names the build that is really here: "All 6.8 million articles, without images, are here"')
             + text(600, h - 38, 'cp h m', 'A .part or aria2 download in progress never counts as Mirrored, and kiwix-serve is not given it'))
    p.append('</g>')
    return ''.join(p)


STAMPS = {   # a sheet of postage stamps on an album page
    'dark': dict(page='#1f2430', page2='#262c3a', paper='#f1e6cc', perf='#1f2430', ink='#1f2328', post='#c2410c',
                 c0='#1d63ed', c1='#0f766e', c2='#7c3aed', c3='#b45309', c4='#be123c'),
    'light': dict(page='#f4ecdc', page2='#ebe0c9', paper='#fffaf0', perf='#f4ecdc', ink='#1f2328', post='#c2410c',
                  c0='#1d63ed', c1='#0f766e', c2='#7c3aed', c3='#b45309', c4='#be123c'),
}
STAMP_SET = (   # (platform, what it carries, how)
    ('Linux x86_64', 'engine + CLI', 'unpack to /usr/local/bin'),
    ('Linux arm64', 'engine + CLI', 'Jetson and GB10 too'),
    ('macOS', 'the CLI', 'DOCKER_HOST=ssh://<linux box>'),
    ('Windows', 'the CLI', 'DOCKER_HOST=ssh://<linux box>'),
)


def stamps(t, theme, h):
    """Docker, offline: a sheet of postage stamps on an album page. One big stamp per platform,
    each saying what it carries (Linux: the engine + CLI; macOS, Windows: the CLI that drives a
    Linux engine over ssh), a strip of small stamps for the compose and buildx plugins, and a
    postmark across them all: sha256 checked."""
    c = STAMPS[theme]
    ink = t['ink']
    p = [f'<defs><clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath>'
         f'<pattern id="album" width="40" height="40" patternUnits="userSpaceOnUse"><rect width="40" height="40" fill="{c["page"]}"/>'
         f'<path d="M0 40H40" stroke="{c["page2"]}" stroke-width="2"/></pattern></defs>',
         '<style>.stampin{animation:stampin 7s ease-in-out infinite}@keyframes stampin{0%,10%{opacity:0;transform:translate(0,-30px) rotate(-14deg)}25%,100%{opacity:.85;transform:none}}</style>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="url(#album)"/>']

    def stamp(x, y, w, hh, col, big, title, sub, note, k):
        r = 7   # perforation holes
        holes = ''.join(f'<circle cx="{x + i}" cy="{y}" r="{r}" fill="{c["perf"]}"/><circle cx="{x + i}" cy="{y + hh}" r="{r}" fill="{c["perf"]}"/>'
                        for i in range(0, w + 1, 18))
        holes += ''.join(f'<circle cx="{x}" cy="{y + j}" r="{r}" fill="{c["perf"]}"/><circle cx="{x + w}" cy="{y + j}" r="{r}" fill="{c["perf"]}"/>'
                         for j in range(0, hh + 1, 18))
        art = ''
        if big:   # a container stack, in the stamp's colour
            cx, cy = x + w / 2, y + 112
            art = ''.join(f'<rect x="{cx - 66 + i * 46 + (23 if row else 0):.0f}" y="{cy - row * 34:.0f}" width="40" height="28" rx="3" fill="{col}" opacity="{.95 - row * .25}"/>'
                          for row in (0, 1) for i in range(3 - row))
            art += f'<path d="M{x + 24} {cy + 40}H{x + w - 24}" stroke="{col}" stroke-width="3"/>'
        return (f'<g transform="rotate({(-2, 1.5, -1, 2, -1.5, 1)[k % 6]} {x + w / 2} {y + hh / 2})">'
                f'<rect x="{x + 5}" y="{y + 7}" width="{w}" height="{hh}" fill="#000" opacity=".18"/>'
                f'<rect x="{x}" y="{y}" width="{w}" height="{hh}" fill="{c["paper"]}"/>{holes}'
                f'<rect x="{x + 14}" y="{y + 14}" width="{w - 28}" height="{hh - 28}" fill="none" stroke="{col}" stroke-width="3"/>'
                f'{art}'
                f'<text x="{x + w / 2}" y="{y + hh - (78 if big else 40)}" class="m" style="font:italic 700 {19 if big else 14}px Georgia,serif;fill:{c["ink"]}">{esc(title)}</text>'
                f'<text x="{x + w / 2}" y="{y + hh - (54 if big else 22)}" class="m" style="font:700 {13 if big else 11}px system-ui,sans-serif;fill:{col}">{esc(sub)}</text>'
                + (f'<text x="{x + w / 2}" y="{y + hh - 32}" class="m" style="font:11px ui-monospace,Menlo,monospace;fill:#4b5563">{esc(note)}</text>' if note else '')
                + '</g>')
    cols = (c['c0'], c['c1'], c['c2'], c['c3'])
    for k, (title, sub, note) in enumerate(STAMP_SET):
        p.append(stamp(70 + k * 270, 120, 240, 300, cols[k], True, title, sub, note, k))
    # the plugin strip: small stamps
    for k, (title, sub) in enumerate((('compose', 'plugin, all four'), ('buildx', 'plugin, all four'))):
        p.append(stamp(330 + k * 230, 470, 190, 100, c['c4'] if k == 0 else c['c1'], False, title, sub, '', k + 4))
    # the postmark across them: circle + wavy cancel lines
    p.append(f'<g class="stampin" style="transform-origin:930px 470px"><g transform="rotate(-12 930 470)" opacity=".85">'
             f'<circle cx="930" cy="470" r="70" fill="none" stroke="{c["post"]}" stroke-width="4"/>'
             f'<circle cx="930" cy="470" r="58" fill="none" stroke="{c["post"]}" stroke-width="1.5"/>'
             f'<text x="930" y="462" class="m" style="font:700 15px system-ui,sans-serif;fill:{c["post"]};letter-spacing:.08em">SHA256</text>'
             f'<text x="930" y="484" class="m" style="font:700 15px system-ui,sans-serif;fill:{c["post"]};letter-spacing:.08em">CHECKED</text>'
             + ''.join(f'<path d="M1000 {446 + i * 16}q20 -10 40 0t40 0t40 0" fill="none" stroke="{c["post"]}" stroke-width="3"/>' for i in range(4))
             + '</g></g>')
    p.append(text(600, h - 58, 'lb h m', 'docker run with no internet: the static engine for Linux, the CLI everywhere, compose + buildx')
             + text(600, h - 34, 'cp h m', 'scripts/tools/docker.sh mirrors them; tools/<platform>/docker/INSTALL.txt has the steps, the systemd unit included'))
    p.append('</g>')
    return ''.join(p)


VEND = {   # a vending machine in a hallway, seen face on
    'dark': dict(wall='#1b2230', floor='#2a2420', body='#1d4ed8', body2='#1e3a8a', glass='#0b1220', shelf='#64748b',
                 coil='#cbd5e1', panel='#111827', led='#4ade80', sign='#fde68a', card='#f1e6cc'),
    'light': dict(wall='#eef2f7', floor='#cbbfa8', body='#2563eb', body2='#1e40af', glass='#e0f2fe', shelf='#94a3b8',
                  coil='#475569', panel='#1f2937', led='#16a34a', sign='#fef3c7', card='#fffaf0'),
}
VEND_ITEMS = (('postgres', '#0ea5e9'), ('redis', '#ef4444'), ('nginx', '#22c55e'), ('n8n', '#f97316'),
              ('open-webui', '#a855f7'), ('ollama', '#e5e7eb'), ('gitea', '#16a34a'), ('milvus', '#06b6d4'), ('python', '#facc15'))


def vending(t, theme, h):
    """The LAN registry: a vending machine seen face on. Each slot holds an image named
    <ark>:5000/<name>; `docker pull` is the coin slot, and a pulled image drops into the tray.
    The front is locked (read-only); it is restocked from the back: container-images.sh pull, then
    registry.sh seed, which is writable on 127.0.0.1 only while it runs.
    The key on the hook is the Ark's CA certificate, which each client puts in
    /etc/docker/certs.d/<ark>:5000/. The internet's Docker Hub is crossed out."""
    c = VEND[theme]
    ink = t['ink']
    fy = h - 90
    p = [f'<defs><clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath></defs>',
         '<style>.drop{animation:drop 6s ease-in infinite}@keyframes drop{0%,30%{transform:translateY(0);opacity:1}60%{transform:translateY(250px);opacity:1}61%,100%{transform:translateY(250px);opacity:0}}'
         '.blink{animation:blink 1.4s steps(2) infinite}@keyframes blink{to{opacity:.25}}</style>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="{c["wall"]}"/>',
         f'<rect y="{fy}" width="{W}" height="{h - fy}" fill="{c["floor"]}"/><path d="M0 {fy}H{W}" stroke="{ink}" stroke-width="2"/>']
    # Docker Hub on the internet, crossed out
    p.append(f'<g transform="translate(1040 160)" opacity=".85"><g fill="{t["cloud"]}" stroke="{t["cloudline"]}" stroke-width="2">'
             f'<ellipse cx="-30" cy="8" rx="34" ry="22"/><ellipse cx="22" cy="6" rx="40" ry="26"/><ellipse cx="-2" cy="-12" rx="32" ry="24"/></g>'
             f'<path d="M-62 -34L62 40M-62 40L62 -34" stroke="#dc2626" stroke-width="5" stroke-linecap="round"/>'
             f'<text x="0" y="66" class="xs m h">Docker Hub: not needed</text></g>')
    # the machine
    mx, my, mw, mh = 330, 92, 470, fy - 92
    p.append(f'<rect x="{mx + 8}" y="{my + 10}" width="{mw}" height="{mh}" rx="16" fill="#000" opacity=".2"/>'
             f'<rect x="{mx}" y="{my}" width="{mw}" height="{mh}" rx="16" fill="{c["body"]}" stroke="{ink}" stroke-width="2.5"/>'
             f'<rect x="{mx + 16}" y="{my + 14}" width="{mw - 32}" height="40" rx="8" fill="{c["body2"]}"/>'
             f'<text x="{mx + mw / 2}" y="{my + 41}" class="m" style="font:italic 700 20px Georgia,serif;fill:#fff">The Ark: registry :5000</text>')
    gx, gy, gw, gh = mx + 22, my + 68, 300, 330
    p.append(f'<rect x="{gx}" y="{gy}" width="{gw}" height="{gh}" rx="8" fill="{c["glass"]}" stroke="{ink}" stroke-width="2"/>')
    for i, (name, col) in enumerate(VEND_ITEMS):
        r_, k = divmod(i, 3)
        x, y = gx + 18 + k * 94, gy + 18 + r_ * 104
        coil = ''.join(f'<ellipse cx="{x + 38}" cy="{y + 66 + j * 0}" rx="{30 - j * 4}" ry="5" fill="none" stroke="{c["coil"]}" stroke-width="1.5"/>' for j in range(2))
        box = (f'<g{" class=\"drop\"" if i == 4 else ""}><rect x="{x + 14}" y="{y + 10}" width="48" height="52" rx="5" fill="{col}" stroke="{ink}" stroke-width="1.5"/>'
               f'<rect x="{x + 20}" y="{y + 18}" width="36" height="12" rx="2" fill="#fff" opacity=".75"/></g>')
        p.append(f'{coil}{box}<path d="M{x} {y + 74}H{x + 80}" stroke="{c["shelf"]}" stroke-width="3"/>'
                 f'<text x="{x + 38}" y="{y + 90}" class="m" style="font:10px ui-monospace,monospace;fill:{ink}">{esc(name)}</text>')
    # the panel: display, the coin slot (docker pull), the lock (read-only front)
    px, pw = gx + gw + 14, mw - gw - 58
    p.append(f'<rect x="{px}" y="{gy}" width="{pw}" height="{gh}" rx="8" fill="{c["panel"]}" stroke="{ink}" stroke-width="2"/>'
             f'<rect x="{px + 10}" y="{gy + 12}" width="{pw - 20}" height="40" rx="4" fill="#022c22"/>'
             f'<text x="{px + pw / 2}" y="{gy + 37}" class="m blink" style="font:700 12px ui-monospace,monospace;fill:{c["led"]}">READ-ONLY</text>'
             f'<rect x="{px + pw / 2 - 26}" y="{gy + 74}" width="52" height="10" rx="5" fill="#000" stroke="{c["coil"]}" stroke-width="2"/>'
             f'<text x="{px + pw / 2}" y="{gy + 104}" class="m" style="font:10px ui-monospace,monospace;fill:#e5e7eb">docker pull</text>'
             f'<text x="{px + pw / 2}" y="{gy + 118}" class="m" style="font:9px ui-monospace,monospace;fill:#9ca3af">&lt;ark&gt;:5000/&lt;name&gt;</text>'
             f'<g transform="translate({px + pw / 2} {gy + 190})"><path d="M-12 0v-12a12 12 0 0 1 24 0v12" fill="none" stroke="{c["sign"]}" stroke-width="4"/>'
             f'<rect x="-18" y="0" width="36" height="28" rx="4" fill="{c["sign"]}"/></g>'
             f'<text x="{px + pw / 2}" y="{gy + 250}" class="m" style="font:9.5px system-ui,sans-serif;fill:#e5e7eb">front locked:</text>'
             f'<text x="{px + pw / 2}" y="{gy + 264}" class="m" style="font:9.5px system-ui,sans-serif;fill:#e5e7eb">no pushes</text>')
    # the tray at the bottom
    ty = gy + gh + 24
    p.append(f'<rect x="{gx}" y="{ty}" width="{gw}" height="54" rx="6" fill="{c["panel"]}" stroke="{ink}" stroke-width="2"/>'
             f'<text x="{gx + gw / 2}" y="{ty + 33}" class="m" style="font:11px system-ui,sans-serif;fill:#9ca3af">pull here: every layer\'s digest checked</text>')
    # the key on its hook: the CA certificate
    p.append(f'<g transform="translate(170 300)"><path d="M0 -50v26" stroke="{ink}" stroke-width="3"/>'
             f'<circle cx="0" cy="0" r="22" fill="none" stroke="{t["lit"]}" stroke-width="7"/>'
             f'<path d="M0 22v62M0 62h16M0 76h12" stroke="{t["lit"]}" stroke-width="7" stroke-linecap="round"/>'
             + text(0, 120, 'sm h m', 'the key: the Ark\'s CA')
             + text(0, 138, 'xs h m', '/etc/docker/certs.d/<ark>:5000/ca.crt') + '</g>')
    # the restocking door at the back, labelled
    p.append(f'<g transform="translate(940 380)"><rect x="-90" y="-60" width="180" height="120" rx="8" fill="{c["card"]}" stroke="{ink}" stroke-width="1.5"/>'
             f'<text x="0" y="-30" class="m" style="font:italic 700 15px Georgia,serif;fill:#1f2328">Restock from the back</text>'
             f'<text x="0" y="-6" class="m" style="font:10px ui-monospace,monospace;fill:#374151">container-images.sh pull</text>'
             f'<text x="0" y="10" class="m" style="font:10px ui-monospace,monospace;fill:#374151">registry.sh seed</text>'
             f'<text x="0" y="34" class="m" style="font:italic 11px Georgia,serif;fill:#4b5563">writable on 127.0.0.1 only</text>'
             f'<text x="0" y="48" class="m" style="font:italic 11px Georgia,serif;fill:#4b5563">while it runs, then locked</text></g>')
    p.append(text(600, h - 50, 'lb h m', 'docker pull with no internet: the Ark serves images to the LAN, read-only, over its own TLS')
             + text(600, h - 28, 'cp h m', 'Enable it with VALARK_SERVICES="... registry"; scripts/services/registry.sh status prints each machine\'s setup'))
    p.append('</g>')
    return ''.join(p)


THEATRE = {   # a small theatre in cross-section: stage, wings, seats
    'dark': dict(bg0='#120f17', bg1='#1f1826', curtain='#9f1239', curtain2='#7f0f2e', stage='#5c3c22', stage2='#46301c',
                 wing='#1b2230', seat='#3b2f4a', seat2='#2c2338', lamp='#fde68a', prop='#93c5fd', prop2='#86efac',
                 lever='#cbd5e1', knob='#f59e0b', sign='#f1e6cc', signink='#1f2328', person='#e2e8f0'),
    'light': dict(bg0='#fbf3e6', bg1='#efe1cb', curtain='#be123c', curtain2='#9f1239', stage='#b07a45', stage2='#8a5a2e',
                  wing='#dfe5ec', seat='#7c6a92', seat2='#5f4f74', lamp='#f59e0b', prop='#2563eb', prop2='#16a34a',
                  lever='#475569', knob='#d97706', sign='#fffaf0', signink='#1f2328', person='#334155'),
}


def theatre(t, theme, h):
    """What an anonymous visitor sees when only the admin starts downloads: a small theatre
    in cross-section. The stage holds what is on the box (Wikipedia, apps, models) and the
    audience can walk up and take a copy. The levers (Mirror, Mirror all platforms, the
    Add more catalog, Run self-heal, the .env how-to for a service) stand in the wings
    behind a Staff only door: the admin sees them, a visitor does not. A platform with no
    files is not set on the stage at all, and a service that is not running says Not
    offered on this box yet."""
    c = THEATRE[theme]
    ink = t['ink']
    sy = h - 190
    p = [f'<defs><linearGradient id="th" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c["bg0"]}"/>'
         f'<stop offset="1" stop-color="{c["bg1"]}"/></linearGradient>'
         f'<clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath></defs>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="url(#th)"/>']
    # the wings (right): a lit room behind a door
    wx = 860
    p.append(f'<rect x="{wx}" y="110" width="{W - wx}" height="{sy - 110}" fill="{c["wing"]}"/>'
             f'<path d="M{wx} 110V{sy}" stroke="{ink}" stroke-width="3"/>')
    for k, (lab, y) in enumerate((('Mirror all platforms', 160), ('Add more to the library', 205),
                                  ('Run self-heal', 250), ('Enable in .env', 295))):
        p.append(f'<path d="M{wx + 40} {y}h40" stroke="{c["lever"]}" stroke-width="6" stroke-linecap="round"/>'
                 f'<g class="sway" style="animation-delay:-{k * .7:.1f}s"><path d="M{wx + 80} {y}l14 -22" stroke="{c["lever"]}" stroke-width="5" stroke-linecap="round"/>'
                 f'<circle cx="{wx + 94}" cy="{y - 22}" r="7" fill="{c["knob"]}"/></g>'
                 + text(wx + 116, y + 4, 'sm', lab))
    p.append(text(wx + 170, sy - 30, 'cp m', 'the admin works these'))
    # the staff-only door on the boundary
    p.append(f'<rect x="{wx - 18}" y="{sy - 120}" width="36" height="120" fill="{c["stage2"]}" stroke="{ink}" stroke-width="2"/>'
             f'<rect x="{wx - 70}" y="{sy - 160}" width="140" height="30" rx="4" fill="{c["sign"]}" stroke="{ink}" stroke-width="1.5"/>'
             f'<text x="{wx}" y="{sy - 140}" class="m" style="font:700 12px system-ui,sans-serif;fill:{c["signink"]}">STAFF ONLY</text>')
    # the stage: curtains, floor, props (what is on the box)
    p.append(f'<rect x="40" y="{sy}" width="{wx - 40}" height="26" fill="{c["stage"]}"/>'
             f'<rect x="40" y="{sy + 26}" width="{wx - 40}" height="14" fill="{c["stage2"]}"/>'
             f'<path d="M40 100H{wx}V130Q{wx - 60} 150 {wx - 90} {sy}H{wx - 120}Q{wx - 110} 170 {wx - 160} 130H200Q150 170 160 {sy}H130Q100 150 40 130Z" fill="{c["curtain"]}"/>'
             f'<path d="M40 100H{wx}V118H40Z" fill="{c["curtain2"]}"/>')
    for k, x in enumerate((260, 450, 640)):
        p.append(f'<path d="M{x} 118L{x - 60} {sy}H{x + 60}Z" fill="{c["lamp"]}" opacity=".16" class="tw" style="animation-delay:-{k}s"/>')
    props = ((260, 'Wikipedia', 'without images', c['prop']), (450, 'Apps', 'your platform', c['prop2']), (640, 'Models', 'files that are here', c['prop']))
    for x, a, b, col in props:
        p.append(f'<rect x="{x - 44}" y="{sy - 70}" width="88" height="70" rx="6" fill="{col}" stroke="{ink}" stroke-width="2"/>'
                 f'<text x="{x}" y="{sy - 38}" class="m" style="font:700 13px system-ui,sans-serif;fill:#fff">{a}</text>'
                 + text(x, sy + 60, 'cp h m', b))
    p.append(text(450, 160, 'lb h m', 'On stage: what is already on the box'))
    p.append(text(450, 180, 'cp h m', 'read it, download it, no sign-in'))
    # the seats and the audience; one visitor walks up to the stage and back (traveller)
    for r in range(2):
        y = h - 110 + r * 46
        p.append(f'<rect x="{90 + r * 20}" y="{y}" width="{700 - r * 40}" height="30" rx="8" fill="{c["seat"] if r == 0 else c["seat2"]}"/>')
        for k in range(7):
            x = 150 + r * 20 + k * 90
            p.append(f'<circle cx="{x}" cy="{y - 8}" r="11" fill="{c["person"]}" opacity="{.9 - r * .25:.2f}"/>')
    p.append(f'<g class="go" style="offset-path:path(\'M80 {h - 60}C120 {sy + 80} 200 {sy + 60} 260 {sy + 20}\')"><circle r="9" fill="{c["knob"]}"/></g>')
    p.append(text(1030, h - 90, 'lb h m', 'Not offered on this box yet') + text(1030, h - 70, 'cp h m', 'a service that is off, said plainly'))
    p.append(text(1030, h - 40, 'cp h m', 'a platform with no files: not on stage'))
    p.append('</g>')
    return ''.join(p)


SORTER = {   # a child's wooden shape-sorter box, seen from the front
    'dark': dict(bg0='#121822', bg1='#1d2633', table='#3a2a1e', table2='#2d2017', box='#b4533a', box2='#8f3f2b',
                 hole='#120d0a', round='#3b82f6', tri='#a855f7', sq='#22c55e', star='#f59e0b', tag='#f1e6cc',
                 tagink='#1f2328', ok='#4ade80', no='#f87171'),
    'light': dict(bg0='#f6efe2', bg1='#eadcc4', table='#b07a45', table2='#8a5a2e', box='#d9623f', box2='#b44c2f',
                  hole='#2b1d14', round='#2563eb', tri='#9333ea', sq='#16a34a', star='#d97706', tag='#fffaf0',
                  tagink='#1f2328', ok='#15803d', no='#b91c1c'),
}


def _shape(kind, x, y, r, fill, extra=''):
    if kind == 'round':
        return f'<circle cx="{x}" cy="{y}" r="{r}" fill="{fill}"{extra}/>'
    if kind == 'tri':
        return (f'<path d="M{x} {y - r}L{x + r * .95:.1f} {y + r * .7:.1f}H{x - r * .95:.1f}Z" fill="{fill}"{extra}/>')
    return f'<rect x="{x - r * .85:.1f}" y="{y - r * .85:.1f}" width="{r * 1.7:.1f}" height="{r * 1.7:.1f}" rx="4" fill="{fill}"{extra}/>'


def sorter(t, theme, h):
    """Which model Ask runs: a wooden shape-sorter. Each hole in the lid is a runtime the box
    has: the round hole is the stock llama.cpp build for this platform; the triangle hole is a
    BitNet build, drawn as a pencil outline because the box usually has none (bitnet.sh
    mirrors source only). Blocks are model files: round ones are mainstream instruct GGUFs in
    a normal quant (Qwen, Llama, Gemma, Phi), and drop in; the triangle is a BitNet i2_s file,
    which no round hole takes, so Ask skips it. With no hole for this platform at all, the
    lid says not ready, in words, and /api/ask says the same instead of an empty answer."""
    c = SORTER[theme]
    ink = t['ink']
    ty = h - 150
    p = [f'<defs><linearGradient id="sg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c["bg0"]}"/>'
         f'<stop offset="1" stop-color="{c["bg1"]}"/></linearGradient>'
         f'<clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath></defs>',
         '<style>.drop{animation:drop 6s cubic-bezier(.5,0,.7,.4) infinite}'
         '@keyframes drop{0%,25%{transform:translateY(0);opacity:1}60%{transform:translateY(96px);opacity:1}'
         '61%,100%{transform:translateY(96px);opacity:0}}'
         '.nudge{animation:nudge 6s ease-in-out infinite}'
         '@keyframes nudge{0%,30%{transform:translateX(0)}40%{transform:translateX(-10px)}50%{transform:translateX(10px)}60%,100%{transform:translateX(0)}}'
         '@media (prefers-reduced-motion:reduce){.drop{opacity:1!important;transform:none!important}}</style>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="url(#sg)"/>',
         f'<rect y="{ty}" width="{W}" height="{h - ty}" fill="{c["table"]}"/>'
         f'<path d="M0 {ty + 34}H{W}M0 {ty + 78}H{W}" stroke="{c["table2"]}" stroke-width="3"/>']
    # the box: front face and lid (a parallelogram), holes in the lid
    bx, bw, by, bh = 380, 440, ty - 190, 190
    p.append(f'<path d="M{bx} {by}L{bx + 50} {by - 70}H{bx + bw + 50}L{bx + bw} {by}Z" fill="{c["box2"]}"/>'
             f'<path d="M{bx + bw} {by}L{bx + bw + 50} {by - 70}V{by + bh - 70}L{bx + bw} {by + bh}Z" fill="{c["box2"]}" opacity=".8"/>'
             f'<rect x="{bx}" y="{by}" width="{bw}" height="{bh}" fill="{c["box"]}" stroke="{ink}" stroke-width="2"/>')
    hy = by - 35
    p.append(f'<ellipse cx="{bx + 150}" cy="{hy}" rx="44" ry="18" fill="{c["hole"]}"/>'
             f'<path d="M{bx + 330} {hy - 20}L{bx + 372} {hy + 14}H{bx + 288}Z" fill="none" stroke="{c["hole"]}" '
             f'stroke-width="2.5" stroke-dasharray="6 5"/>')
    p.append(text(bx + 150, by + 44, 'lb h m', 'llama.cpp') + text(bx + 150, by + 64, 'cp h m', 'built for this platform'))
    p.append(text(bx + 330, by + 44, 'lb h m', 'BitNet build') + text(bx + 330, by + 64, 'cp h m', 'usually absent (source only)'))
    p.append(text(bx + bw / 2, by + 120, 'it h m', 'Ask only runs a block that fits a hole')
             + text(bx + bw / 2, by + 146, 'cp h m', 'GET /api/status/ask names the pair, or says why there is none'))
    # the round block drops in (traveller-free: the block is drawn at rest above the hole)
    p.append(f'<g class="drop">{_shape("round", bx + 150, hy - 100, 34, c["round"], f" stroke=\"{ink}\" stroke-width=\"2\"")}'
             + f'<text x="{bx + 150}" y="{hy - 96}" class="m" style="font:700 13px system-ui,sans-serif;fill:#fff">Qwen</text></g>')
    p.append(text(bx + 150, hy - 150, 'sm h m', 'instruct, Q4_K_M'))
    # waiting blocks on the table, left: the mainstream ones
    for k, (lab, x) in enumerate((('Llama', 120), ('Gemma', 210), ('Phi', 300))):
        p.append(_shape('round', x, ty + 2 - 30, 28, c['round'], f' stroke="{ink}" stroke-width="2" opacity=".9"')
                 + f'<text x="{x}" y="{ty - 24}" class="m" style="font:700 12px system-ui,sans-serif;fill:#fff">{lab}</text>')
    p.append(text(210, ty + 30, 'cp h m', 'mainstream instruct models: picked first'))
    # the triangle block, right, refused: it nudges at the round hole and stays out
    tx = 980
    p.append(f'<g class="nudge">{_shape("tri", tx, ty - 40, 44, c["tri"], f" stroke=\"{ink}\" stroke-width=\"2\"")}</g>'
             + f'<text x="{tx}" y="{ty - 28}" class="m" style="font:700 13px system-ui,sans-serif;fill:#fff">i2_s</text>')
    p.append(text(tx, ty - 110, 'lb h m', 'BitNet 1-bit model') + text(tx, ty - 90, 'cp h m', 'stock llama.cpp prints nothing'))
    p.append(text(tx, ty + 30, 'cp h m', 'skipped unless a BitNet build is there'))
    # the tag on the box: what a visitor reads when nothing fits
    gx, gy = 70, 120
    p.append(f'<path d="M{gx + 250} {gy + 40}C{gx + 300} {gy + 60} {bx - 20} {by - 20} {bx + 20} {by + 10}" class="ld"/>'
             f'<rect x="{gx}" y="{gy}" width="270" height="92" rx="10" fill="{c["tag"]}" stroke="{ink}" stroke-width="2"/>'
             f'<circle cx="{gx + 18}" cy="{gy + 18}" r="5" fill="{c["hole"]}"/>'
             f'<text x="{gx + 34}" y="{gy + 24}" style="font:700 13px system-ui,sans-serif;fill:{c["tagink"]}">No block fits?</text>'
             f'<text x="{gx + 16}" y="{gy + 48}" style="font:12px system-ui,sans-serif;fill:{c["tagink"]}">Ask is greyed out with the reason:</text>'
             f'<text x="{gx + 16}" y="{gy + 66}" style="font:12px system-ui,sans-serif;fill:{c["tagink"]}">no runtime for this platform, or</text>'
             f'<text x="{gx + 16}" y="{gy + 84}" style="font:12px system-ui,sans-serif;fill:{c["tagink"]}">only models it cannot run</text>')
    p.append(f'<circle cx="{bx + 150}" cy="{hy}" r="54" fill="none" stroke="{c["ok"]}" stroke-width="2" class="ring"/>')
    p.append(text(600, h - 40, 'cp h m', 'A run that ends without a word streams a plain error, never a bare "done"'))
    p.append('</g>')
    return ''.join(p)


TOWER = {   # a village water tower seen from the side, in elevation
    'dark': dict(bg0='#0d1726', bg1='#1a2a40', ground='#1c2a22', river='#1d4a72', tank='#5b6b7d', tank2='#46566a',
                 water='#3b8fd6', leg='#8a9aab', pipe='#9aa7b4', wheel='#f59e0b', lock='#fbbf24', tap='#cbd5e1',
                 drain='#7c5a3a', person='#e2e8f0', bucket='#94a3b8', sign='#f1e6cc', signink='#1f2328'),
    'light': dict(bg0='#d8ecfa', bg1='#fbf4e4', ground='#b8d39c', river='#7fb8de', tank='#9fb0c2', tank2='#8597ab',
                  water='#3b82c4', leg='#5f6f80', pipe='#6b7785', wheel='#d97706', lock='#b45309', tap='#475569',
                  drain='#8a5a2e', person='#334155', bucket='#64748b', sign='#fffaf0', signink='#1f2328'),
}


def tower(t, theme, h):
    """Who can start downloads: a village water tower seen from the side. The tank is the
    library already on the Ark; taps at its foot let anyone the Use Mode lets in fill a bucket
    (read and download what is here). The pipe from the river (the internet) has a valve
    wheel: starting a download or a request turns it. A padlock on the wheel is the admin
    setting: Settings > Who can start downloads? > Only the admin, or VALARK_REQUESTS=admin.
    A drain near the top is the eviction a request may cause to make room."""
    c = TOWER[theme]
    ink = t['ink']
    gy = h - 120
    p = [f'<defs><linearGradient id="tb" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c["bg0"]}"/>'
         f'<stop offset="1" stop-color="{c["bg1"]}"/></linearGradient>'
         f'<clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath>'
         f'<clipPath id="tankin"><rect x="470" y="150" width="260" height="170" rx="22"/></clipPath></defs>',
         '<style>.lvl{animation:lvl 8s ease-in-out infinite alternate}@keyframes lvl{to{transform:translateY(8px)}}'
         '.turn{transform-box:fill-box;transform-origin:50% 50%;animation:turn 9s ease-in-out infinite}'
         '@keyframes turn{0%,40%{transform:rotate(0)}55%,100%{transform:rotate(90deg)}}</style>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="url(#tb)"/>',
         cloud(115, 150, .9, t),
         f'<text x="150" y="236" class="xs m h">the internet, while it lasts</text>',
         f'<rect y="{gy}" width="{W}" height="{h - gy}" fill="{c["ground"]}"/>']
    # the river from the cloud, then the inlet pipe up to the tank, through the valve
    p.append(f'<path d="M150 246C140 290 190 330 172 370" fill="none" stroke="{c["river"]}" stroke-width="14" stroke-linecap="round"/>'
             f'<path d="M172 370H330V250H470" fill="none" stroke="{c["pipe"]}" stroke-width="12" stroke-linejoin="round"/>')
    wx, wy = 330, 305
    spokes = ''.join(f'<path d="M{wx} {wy}l{math.cos(a) * 30:.1f} {math.sin(a) * 30:.1f}" stroke="{c["wheel"]}" stroke-width="5" stroke-linecap="round"/>'
                     for a in (0, math.pi / 2, math.pi, 3 * math.pi / 2))
    p.append(f'<g class="turn"><circle cx="{wx}" cy="{wy}" r="32" fill="none" stroke="{c["wheel"]}" stroke-width="7"/>{spokes}'
             f'<circle cx="{wx}" cy="{wy}" r="6" fill="{c["wheel"]}"/></g>')
    # padlock on the wheel + the admin's key
    p.append(f'<g transform="translate({wx + 26} {wy + 18})"><path d="M-10 0v-10a10 10 0 0 1 20 0v10" fill="none" stroke="{c["lock"]}" stroke-width="4"/>'
             f'<rect x="-15" y="0" width="30" height="24" rx="4" fill="{c["lock"]}"/><circle cx="0" cy="11" r="3.5" fill="{t["halo"]}"/></g>')
    p.append(text(250, 398, 'lb h m', 'The valve: new downloads') + text(250, 416, 'cp h m', 'Request, Mirror, Get the helper'))
    p.append(text(250, 434, 'cp h m', 'locked: only the admin turns it'))
    # water travelling up the pipe (traveller)
    p.append(f'<circle r="6" fill="{c["water"]}" class="go" style="offset-path:path(\'M172 370H330V250H470\')"/>')
    # the tower: legs, tank, water inside
    p.append(f'<path d="M500 320L470 {gy}M700 320L730 {gy}M560 320L550 {gy}M640 320L650 {gy}M480 {gy - 80}H720M490 {gy - 160}H710" '
             f'stroke="{c["leg"]}" stroke-width="6" stroke-linecap="round"/>'
             f'<path d="M470 150L600 104L730 150Z" fill="{c["tank2"]}"/>'
             f'<rect x="470" y="150" width="260" height="170" rx="22" fill="{c["tank"]}"/>'
             f'<g clip-path="url(#tankin)"><g class="lvl"><path d="M460 200q35 -10 70 0t70 0t70 0t70 0V330H460Z" fill="{c["water"]}" opacity=".9"/></g></g>'
             f'<rect x="470" y="150" width="260" height="170" rx="22" fill="none" stroke="{ink}" stroke-width="2.5"/>')
    p.append(text(600, 254, 'lb h m', 'The library') + text(600, 274, 'cp h m', 'everything already on the Ark'))
    # the drain near the top: eviction to make room
    p.append(f'<path d="M730 182H800V236" fill="none" stroke="{c["drain"]}" stroke-width="9" stroke-linejoin="round"/>'
             f'<circle r="5" fill="{c["water"]}" class="go" style="offset-path:path(\'M730 182H800V250\');animation-delay:-3s"/>')
    p.append(text(812, 210, 'sm h', 'A request may make room:') + text(812, 228, 'xs h', 'the least valuable unpinned item drains out'))
    # the taps at the foot and the neighbours with buckets
    for k, x in enumerate((840, 960, 1080)):
        p.append(f'<path d="M690 320V{gy - 90}H{x}V{gy - 34}" fill="none" stroke="{c["tap"]}" stroke-width="7" stroke-linejoin="round"/>'
                 f'<circle r="4" fill="{c["water"]}" class="go" style="offset-path:path(\'M{x} {gy - 34}V{gy - 6}\');animation-delay:-{k * 2}s"/>'
                 f'<path d="M{x - 16} {gy - 22}h32l-4 22h-24Z" fill="{c["bucket"]}"/>'
                 f'<circle cx="{x + 40}" cy="{gy - 64}" r="11" fill="{c["person"]}"/>'
                 f'<path d="M{x + 40} {gy - 52}v32M{x + 40} {gy - 42}l-18 14M{x + 40} {gy - 20}l-8 20M{x + 40} {gy - 20}l8 20" '
                 f'stroke="{c["person"]}" stroke-width="5" stroke-linecap="round"/>')
    p.append(text(970, gy - 140, 'lb h m', 'The taps: always open') + text(970, gy - 122, 'cp h m', 'neighbours read and download what is here'))
    # the sign: the setting
    sx, sy = 70, gy + 18
    p.append(f'<rect x="{sx}" y="{sy}" width="560" height="74" rx="8" fill="{c["sign"]}" stroke="{ink}" stroke-width="2"/>'
             f'<text x="{sx + 16}" y="{sy + 24}" style="font:700 13px system-ui,sans-serif;fill:{c["signink"]}">Settings &gt; Who can start downloads?</text>'
             f'<text x="{sx + 16}" y="{sy + 44}" style="font:13px system-ui,sans-serif;fill:{c["signink"]}">Anyone who can use the box (the default) or Only the admin</text>'
             f'<text x="{sx + 16}" y="{sy + 63}" style="font:12px ui-monospace,Menlo,monospace;fill:{c["signink"]}">VALARK_REQUESTS=admin in .env fixes it on the box</text>')
    p.append(text(660, gy + 44, 'cp h', 'Admin-only: POST /api/request and /api/download/*')
             + text(660, gy + 64, 'cp h', 'Reading and downloading stay open in Open mode'))
    p.append('</g>')
    return ''.join(p)


NEXTDOOR = {   # a street of two houses, in elevation
    'dark': dict(bg0='#0b1424', bg1='#1b2b44', street='#1d2733', kerb='#3a4a5c', va='#2b3f58', va2='#22344b',
                 lib='#3d3550', lib2='#322b44', roof='#b4533a', door='#7c4a24', plate='#f1e6cc', plateink='#1f2328',
                 glass='#fcd34d', desk='#8a5a2e', spine=('#60a5fa', '#f472b6', '#34d399', '#fbbf24', '#a78bfa', '#f87171'),
                 stamp='#f87171', mail='#e2e8f0', person='#e2e8f0', sign='#f1e6cc', signink='#1f2328'),
    'light': dict(bg0='#d8ecfa', bg1='#fbf4e4', street='#cfc8b8', kerb='#9c9484', va='#e9dcc3', va2='#dccdb0',
                  lib='#e4d6ea', lib2='#d3c1dc', roof='#c2553a', door='#8a5626', plate='#fffaf0', plateink='#1f2328',
                  glass='#fde68a', desk='#8a5a2e', spine=('#2563eb', '#db2777', '#059669', '#d97706', '#7c3aed', '#dc2626'),
                  stamp='#dc2626', mail='#475569', person='#334155', sign='#fffaf0', signink='#1f2328'),
}


def nextdoor(t, theme, h):
    """The library's own address (#327): a street of two houses in elevation. No. 3000 is
    Val Ark, with the office (settings, accounts, the API) behind its window and a porter at
    its door. No. 3090 next door is the library: shelves of other people's books (ZIM pages
    and their scripts). Val Ark's picture window looks into the library (the Library page
    frames the reader; frame-ancestors lets only Val Ark do that). A sign at Val Ark's door
    sends old /kiwix/ links next door (302); a letter from the library to Val Ark's office is
    stamped 403 at the porter (/api/* refuses another origin)."""
    c = NEXTDOOR[theme]
    ink = t['ink']
    gy = 440
    p = [f'<defs><linearGradient id="nd" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{c["bg0"]}"/>'
         f'<stop offset="1" stop-color="{c["bg1"]}"/></linearGradient>'
         f'<clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath></defs>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="url(#nd)"/>',
         cloud(1040, 70, .55, t),
         f'<rect y="{gy}" width="{W}" height="{h - gy}" fill="{c["street"]}"/>',
         f'<path d="M0 {gy}H{W}" stroke="{c["kerb"]}" stroke-width="6"/>']

    def building(x0, x1, top, wall, wall2):
        return (f'<rect x="{x0}" y="{top}" width="{x1 - x0}" height="{gy - top}" fill="{wall}" stroke="{t["line"]}" stroke-width="2"/>'
                f'<path d="M{x0 - 14} {top}L{(x0 + x1) / 2:.0f} {top - 62}L{x1 + 14} {top}Z" fill="{t["roof"]}"/>'
                f'<rect x="{x0}" y="{gy - 16}" width="{x1 - x0}" height="16" fill="{wall2}"/>')

    def door(x, num, tls):
        return (f'<rect x="{x - 30}" y="{gy - 100}" width="60" height="100" rx="4" fill="{c["door"]}" stroke="{ink}" stroke-width="2"/>'
                f'<circle cx="{x + 18}" cy="{gy - 50}" r="4" fill="{c["glass"]}"/>'
                f'<rect x="{x - 42}" y="{gy - 146}" width="84" height="38" rx="6" fill="{c["plate"]}" stroke="{ink}" stroke-width="1.5"/>'
                f'<text x="{x}" y="{gy - 124}" class="m" style="font:700 17px Georgia,serif;fill:{c["plateink"]}">No. {num}</text>'
                f'<text x="{x}" y="{gy - 112}" class="m" style="font:10px system-ui,sans-serif;fill:{c["plateink"]}">HTTPS {tls}</text>')

    # Val Ark's house: the office window, the picture window, the porter
    p.append(building(70, 520, 170, c['va'], c['va2']))
    p.append(f'<rect x="96" y="200" width="150" height="104" rx="4" fill="{c["glass"]}" opacity=".85" stroke="{ink}" stroke-width="2"/>'
             f'<rect x="114" y="262" width="112" height="12" fill="{c["desk"]}"/><path d="M124 274v30M216 274v30" stroke="{c["desk"]}" stroke-width="5"/>'
             f'<path d="M150 254a10 10 0 1 1 1 0l22 0m-6 0v-6m-8 6v-6" fill="none" stroke="{ink}" stroke-width="3" stroke-linecap="round"/>'
             f'<rect x="186" y="238" width="26" height="22" rx="2" fill="{t["halo"]}" stroke="{ink}" stroke-width="1.5"/>')
    p.append(text(295, 156, 'lb h m', 'Val Ark'))
    p.append(text(171, 324, 'sm h m', 'The office') + text(171, 340, 'xs h m', 'settings, accounts, the API'))
    # picture window: the library seen through glass (the framed reader)
    p.append(f'<rect x="352" y="200" width="150" height="104" rx="4" fill="{c["lib2"]}" stroke="{ink}" stroke-width="2"/>')
    for i in range(9):
        p.append(f'<rect x="{362 + i * 15}" y="{222 + (i % 3) * 4}" width="11" height="{56 - (i % 3) * 4}" fill="{c["spine"][i % 6]}" opacity=".8"/>')
    p.append(f'<path d="M352 252H502" stroke="{ink}" stroke-width="1.5" opacity=".5"/>')
    p.append(text(427, 324, 'sm h m', 'The Library page') + text(427, 340, 'xs h m', 'looks in through glass'))
    p.append(door(300, 3000, 8443))
    # the porter at Val Ark's door
    p.append(f'<circle cx="352" cy="{gy - 74}" r="11" fill="{c["person"]}"/>'
             f'<path d="M352 {gy - 62}v36M352 {gy - 52}l14 12M352 {gy - 26}l-8 26M352 {gy - 26}l8 26" stroke="{c["person"]}" stroke-width="5" stroke-linecap="round"/>')

    # the library's house: shelves of other people's books, a reader
    p.append(building(680, 1130, 170, c['lib'], c['lib2']))
    for wx in (706, 970):
        p.append(f'<rect x="{wx}" y="200" width="134" height="150" rx="4" fill="{c["lib2"]}" stroke="{ink}" stroke-width="2"/>')
        for row in range(3):
            y = 212 + row * 46
            p.append(f'<path d="M{wx + 6} {y + 40}H{wx + 128}" stroke="{c["desk"]}" stroke-width="4"/>')
            for i in range(8):
                hh = 28 + ((i * 7 + row * 3) % 4) * 3
                p.append(f'<rect x="{wx + 10 + i * 15}" y="{y + 40 - hh}" width="11" height="{hh}" fill="{c["spine"][(i + row) % 6]}"/>')
    p.append(text(905, 156, 'lb h m', 'The library'))
    p.append(text(773, 368, 'xs h m', 'Wikipedia, StackExchange') + text(1037, 368, 'xs h m', 'other ZIMs, scripts and all'))
    p.append(door(905, 3090, 8493))

    # old links: the signpost at Val Ark's door points next door (302); a walker follows it
    p.append(f'<path d="M560 {gy}V{gy - 92}" stroke="{c["desk"]}" stroke-width="6"/>'
             f'<path d="M520 {gy - 112}H640l16 14-16 14H520Z" fill="{c["sign"]}" stroke="{ink}" stroke-width="1.5"/>'
             f'<text x="584" y="{gy - 94}" class="m" style="font:600 12px ui-monospace,Menlo,monospace;fill:{c["signink"]}">/kiwix/ → 302</text>')
    p.append(text(600, gy - 128, 'sm h m', 'Old links go next door'))
    walk = f'M300 {gy + 24}H905'
    p.append(f'<path d="{walk}" class="ld"/>'
             f'<g class="go" style="offset-path:path(\'{walk}\')"><circle r="7" fill="{t["tab"]}"/></g>')
    # a letter from the library to the office: refused at the porter, 403
    post = f'M870 {gy - 60}C800 {gy - 200} 560 {gy - 200} 420 {gy - 64}'
    p.append(f'<path d="{post}" class="ld"/>'
             f'<g class="go" style="offset-path:path(\'{post}\');animation-delay:-4s"><rect x="-11" y="-8" width="22" height="16" rx="2" fill="{c["mail"]}"/>'
             f'<path d="M-11 -8L0 2L11 -8" fill="none" stroke="{t["halo"]}" stroke-width="1.5"/></g>')
    p.append(f'<g transform="translate(404 {gy - 58}) rotate(-12)"><circle r="24" fill="none" stroke="{c["stamp"]}" stroke-width="4"/>'
             f'<text y="6" class="m" style="font:800 16px system-ui,sans-serif;fill:{c["stamp"]}">403</text></g>')
    p.append(text(600, gy - 244, 'sm h m', 'Post from next door') + text(600, gy - 228, 'sm h m', 'is refused: 403'))

    # the plaque along the pavement: the facts
    sy = gy + 42
    p.append(f'<rect x="56" y="{sy}" width="1088" height="66" rx="8" fill="{c["sign"]}" stroke="{ink}" stroke-width="2"/>'
             f'<text x="74" y="{sy + 24}" style="font:12px ui-monospace,Menlo,monospace;fill:{c["signink"]}">Val Ark: VALARK_WEB_PORT 3000, VALARK_HTTPS_PORT 8443</text>'
             f'<text x="630" y="{sy + 24}" style="font:12px ui-monospace,Menlo,monospace;fill:{c["signink"]}">The library: VALARK_KIWIX_WEB_PORT 3090, VALARK_KIWIX_HTTPS_PORT 8493</text>'
             f'<text x="74" y="{sy + 46}" style="font:13px system-ui,sans-serif;fill:{c["signink"]}">The library\'s listeners serve only /kiwix/ (no /api, no UI, no apps). frame-ancestors lets only Val Ark frame it; /api/* refuses other origins with 403.</text>')
    p.append('</g>')
    return ''.join(p)


ATTIC = {   # an attic in the dark (dark theme) or at first light (light theme), lit by one torch
    'dark': dict(roof='#1a1410', wall='#0f0c0b', floor='#241a13', beam='#3b2a1c', edge='#6e4722', lightc='#fde68a', lo='.34',
                 junk='#1f1915', junkline='#4a382a', case='#2b3542', bay='#0f1720', led='#4ade80', tag='#f1e6cc', web='#5d5145'),
    'light': dict(roof='#c7b08c', wall='#e6d8bd', floor='#a98456', beam='#8a5a34', edge='#5c3c22', lightc='#fff7d1', lo='.85',
                  junk='#c9b28d', junkline='#8a6f4c', case='#475569', bay='#1f2937', led='#22c55e', tag='#fffaf0', web='#a08c6c'),
}
ATTIC_TAGS = (('1', 'Look inside', ('Open START-HERE.txt', 'or index.html, in any', 'web browser.')),
              ('2', 'Pick a book', ('Water, first aid, food,', 'repair, an encyclopedia:', 'the ones on this disk.')),
              ('3', 'Read it', ('The reader program is', 'on the disk too, with the', 'line to type for yours.')))


def attic(t, theme, h):
    """Found in an attic: someone who knows nothing about the box finds it, with no internet. A torch
    lights the box; three luggage tags hang from the rafters, the steps START-HERE.txt gives."""
    c = ATTIC[theme]
    ink = t['ink']
    p = [f'<defs><clipPath id="page"><rect width="{W}" height="{h}" rx="18"/></clipPath>'
         f'<linearGradient id="torch" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="{c["lightc"]}" stop-opacity="{c["lo"]}"/>'
         f'<stop offset="1" stop-color="{c["lightc"]}" stop-opacity="0"/></linearGradient></defs>',
         '<style>.scan{transform-origin:150px 470px;animation:scan 9s ease-in-out infinite}@keyframes scan{0%,100%{transform:rotate(3deg)}50%{transform:rotate(-3deg)}}</style>',
         '<g clip-path="url(#page)">', f'<rect width="{W}" height="{h}" fill="{c["roof"]}"/>',
         f'<path d="M600 -60L1290 {h - 90}H-90Z" fill="{c["wall"]}"/>',
         f'<rect y="{h - 90}" width="{W}" height="90" fill="{c["floor"]}"/>']
    p += [f'<path d="M0 {h - 90 + d}H{W}" stroke="{c["edge"]}" stroke-width="{2 if d else 3}" opacity="{.5 if d else 1}"/>' for d in (0, 30, 60)]
    # rafters and the tie beam the tags hang from
    p.append(f'<path d="M600 -60L-90 {h - 90}M600 -60L1290 {h - 90}" stroke="{c["beam"]}" stroke-width="30"/>'
             f'<rect x="130" y="118" width="940" height="22" fill="{c["beam"]}" stroke="{c["edge"]}" stroke-width="2"/>')
    p.append(f'<g fill="none" stroke="{c["web"]}" stroke-width="1.2"><path d="M1040 140L1098 226M1040 140L1050 236M1040 140L1000 210"/>'
             f'<path d="M1012 190Q1030 196 1046 190Q1062 192 1074 188M1004 206Q1028 218 1048 214Q1072 218 1088 210"/></g>')
    # forgotten things
    p.append(f'<g fill="{c["junk"]}" stroke="{c["junkline"]}" stroke-width="2"><rect x="905" y="{h - 170}" width="150" height="80" rx="6"/>'
             f'<path d="M905 {h - 148}H1055M970 {h - 170}v80"/><rect x="930" y="{h - 226}" width="96" height="56" rx="3"/>'
             f'<path d="M930 {h - 200}H1026"/><circle cx="1100" cy="{h - 124}" r="34"/><path d="M1100 {h - 158}V{h - 90}M1066 {h - 124}H1134"/></g>')
    # the torch and its beam, then the box in the light
    p.append(f'<g class="scan"><path d="M168 462L800 {h - 300}V{h - 64}L168 482Z" fill="url(#torch)"/></g>')
    bx, by = 430, h - 232
    p.append(f'<rect x="{bx}" y="{by}" width="330" height="142" rx="10" fill="{c["case"]}" stroke="{ink}" stroke-width="2.5"/>')
    for k in range(8):
        x = bx + 16 + k * 31
        p.append(f'<rect x="{x}" y="{by + 18}" width="26" height="92" rx="3" fill="{c["bay"]}"/><path d="M{x + 6} {by + 30}h14" stroke="{c["junkline"]}" stroke-width="3"/>')
    p.append(f'<circle cx="{bx + 292}" cy="{by + 34}" r="7" fill="{c["led"]}" class="tw"/>'
             f'<text x="{bx + 165}" y="{by + 131}" class="m" style="font:700 12px system-ui,sans-serif;letter-spacing:.2em;fill:#e6edf3">VAL ARK</text>')
    p.append(f'<g transform="rotate(-24 120 480)"><rect x="60" y="462" width="80" height="26" rx="6" fill="{ACCENTS[0]}" stroke="{ink}" stroke-width="2"/>'
             f'<path d="M140 458L170 448V502L140 492Z" fill="{ACCENTS[0]}" stroke="{ink}" stroke-width="2"/><rect x="92" y="457" width="18" height="7" rx="3" fill="{ink}"/></g>')
    # three luggage tags
    for k, (n, title, lines) in enumerate(ATTIC_TAGS):
        x, y = 300 + k * 262, 168
        p.append(f'<g class="sway" style="animation-delay:-{k * 1.7}s"><path d="M{x + 105} 130V{y + 18}" stroke="{c["edge"]}" stroke-width="2.5"/>'
                 f'<path d="M{x} {y + 34}L{x + 34} {y}H{x + 176}L{x + 210} {y + 34}V{y + 152}H{x}Z" fill="{c["tag"]}" stroke="{c["edge"]}" stroke-width="2.5"/>'
                 f'<circle cx="{x + 105}" cy="{y + 18}" r="7" fill="{c["wall"]}" stroke="{c["edge"]}" stroke-width="2"/>'
                 f'<text x="{x + 16}" y="{y + 66}" style="font:700 30px Georgia,serif;fill:#b45309">{n}</text>'
                 f'<text x="{x + 44}" y="{y + 63}" style="font:italic 700 20px Georgia,serif;fill:#1f2328">{esc(title)}</text>'
                 + ''.join(f'<text x="{x + 16}" y="{y + 92 + 20 * j}" style="font:14px system-ui,sans-serif;fill:#374151">{esc(s)}</text>' for j, s in enumerate(lines)) + '</g>')
    p.append(text(600, h - 50, 'lb h m', 'Found in an attic, years later, with no internet and nobody to ask')
             + text(600, h - 26, 'cp h m', 'The guide is rebuilt with the browse pages, so it only names books and readers that are on the disk.') + '</g>')
    return ''.join(p)


SCENES = {
    'voyage': dict(
        chapter='Chapter 1', title='One Ark, end to end', h=560, draw=voyage, site_chapter='The whole Ark',
        desc='A landscape. On the left a cloud, the internet while it lasts, rains books (Wikipedia and more), AI models, '
             'and apps and installers into an ark on a hill. On the Ark the Librarian picks what fits, one disk holds it '
             'all, and the loop mends it every 30 minutes. A road leads down to a village, your network, which gets the '
             'web UI in any browser and plain pages on a file share, with no internet needed.',
        used=['docs/HOW-IT-WORKS.md', 'site:home']),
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
    'attic': dict(
        chapter='Chapter 11', title='Found in an attic', h=600, draw=attic,
        desc='A dark attic. A torch beam finds a dusty box with eight drives, the Val Ark. Three luggage tags hang from the '
             'rafters. 1, look inside: open START-HERE.txt or index.html in any web browser. 2, pick a book: water, first '
             'aid, food, repair, an encyclopedia, the ones on this disk. 3, read it: the reader program is on the disk too, '
             'with the line to type for your computer. The guide is rebuilt with the browse pages, so it only names books '
             'and readers that are on the disk.',
        used=['docs/HOW-IT-WORKS.md']),
    'blueprint': dict(
        chapter='The developer stack', title='The parts sheet', h=866, draw=blueprint,
        desc='A blueprint: a blue drafting sheet with a fine grid. Every developer-stack project that has an offline '
             'guide is drawn as a part in outline (white on blue in the dark theme, blue on a pale cyanotype in the light one), '
             'under the group name the page filters by: '
             + '; '.join(f'{group} ({", ".join(name for _, name, _ in tools)})' for group, tools in SHEET)
             + '. A dimension line under each group counts its guides. A lit lamp beside a part means it has a run '
               'check; a dashed ring means guide only (Temurin JDK, Git for Windows, Ventoy, Rufus and balenaEtcher: a window app, '
               'another system, or too big to try). Detail A is the test bench, "does it run?": the newest copy for '
               'this box is unpacked on the bench, run with a time limit, then thrown away; nothing is installed; a pass '
               'is remembered for a week and a failure shows on the Health page. The title block in the corner names the '
               'sheet, data/dev-stack.tsv, one line per project: add a line and its card appears; none is hand-made.',
        used=['docs/LIBRARIAN.md', 'site:dev-stack']),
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
    'tubes': dict(
        chapter='Community', title='The tube post', h=690, draw=tubes,
        desc='A pneumatic-tube post room in cutaway. On the left the sender\'s desk and laptop (croc --relay <ark>:9009 send), '
             'on the right the receiver\'s (the same relay and password, plus the code phrase). Between them stands the Ark\'s junction cabinet, '
             'the croc relay, with five numbered brass ports, ' + ', '.join(TUBE_PORTS) + ', and a padlock on its door: '
             'the relay password (--pass), so only your LAN\'s people use it. Sealed capsules, banded and locked because '
             'the data is encrypted end to end, travel through glass tubes from the sender into the cabinet and out to the '
             'receiver. The code phrase crosses the room by word of mouth, never through the tubes. Up in the corner the '
             'internet\'s public relay is crossed out: not needed. Enable it with VALARK_SERVICES="... croc"; '
             'scripts/services/croc.sh creds prints the address and password.',
        used=['docs/COMMUNITY.md']),
    'switchboard': dict(
        chapter='Community', title='The exchange', h=700, draw=switchboard,
        desc='A telephone exchange switchboard seen face on: the Ark running Headscale, the control server Tailscale '
             'clients log in to. Each machine has a lit "online" lamp, a brass jack and a name card with its tailnet address ('
             + ', '.join(f'{n} {ip}' for n, ip in SWITCH_JACKS) + '). The operator connects them with patch cords; '
             'a reusable join key (authkey, valid 24h) hangs on a hook, and a side jack is the built-in DERP relay, the '
             'party line machines fall back on when no direct path works. Below, a laptop and a desktop, once introduced, '
             'talk directly: WireGuard, peer to peer, encrypted end to end. Up in the corner the internet control server '
             'is crossed out: not needed. Enable it with VALARK_SERVICES="... headscale"; scripts/services/headscale.sh '
             'authkey prints the tailscale up command.',
        used=['docs/COMMUNITY.md']),
    'bento': dict(
        chapter='Software', title='The lunch box', h=700, draw=bento,
        desc='A lacquered bento box seen from straight above on a wooden table, one compartment for each way to get git '
             'with no internet: ' + '; '.join(f'{t}: {f}, {how}' for t, f, how, *_ in BENTO_CELLS) + '. Every file '
             'is checked against the sha256 upstream publishes (GitHub release digests, kernel.org sha256sums.asc). '
             'scripts/tools/git.sh mirrors it; the INSTALL.txt in each tools/<platform>/git/ says which to use.',
        used=['docs/TOOLS.md']),
    'gallery': dict(
        chapter='English Wikipedia', title='The gallery wall', h=560, draw=gallery,
        desc='A gallery wall with three frames, one per English Wikipedia build. The frame for the build with images '
             'hangs empty behind a rope and tape, still downloading: its ZIM is only a .part file, so the box never '
             'calls it Mirrored and the banner never promises it. The frame for the build without images is lit and '
             'hung, and its label says all 6.8 million articles; the short version, the opening of each article, '
             'hangs beside it. The banner names the build that is really here, says when the image build is still '
             'downloading, and Open Wikipedia walks straight into that book in the Kiwix reader. A .part or aria2 '
             'download in progress never counts as Mirrored, and kiwix-serve is not given it.',
        used=['docs/SERVING.md']),
    'stamps': dict(
        chapter='Software', title='The stamp sheet', h=660, draw=stamps,
        desc='A sheet of postage stamps on an album page, one big stamp per platform: '
             + '; '.join(f'{t}: {s}, {n}' for t, s, n in STAMP_SET) + '. A strip of small stamps holds the '
             'compose and buildx plugins, for all four platforms. A postmark across the sheet reads SHA256 '
             'CHECKED: every file is checked against the sha256 upstream publishes. scripts/tools/docker.sh '
             'mirrors them; tools/<platform>/docker/INSTALL.txt has the steps, the systemd unit included.',
        used=['docs/TOOLS.md']),
    'vending': dict(
        chapter='Community', title='The vending machine', h=700, draw=vending,
        desc='A vending machine in a hallway, seen face on: the Ark\'s container registry on port 5000. Behind its '
             'glass, rows of slots hold images such as ' + ', '.join(n for n, _ in VEND_ITEMS) + ' (the curated '
             'set in data/container-images.tsv, once seeded), each pulled as '
             '<ark>:5000/<name>; the coin slot is docker pull, and a pulled image drops into the tray, every layer\'s '
             'digest checked. The front is locked and the display reads READ-ONLY: no pushes. A card says it is '
             'restocked from the back: scripts/container-images.sh pull fetches the curated images, and '
             'registry.sh seed pushes them, writable on 127.0.0.1 only while it runs, then locked again. On a '
             'hook hangs the key, the Ark\'s CA certificate, which each client puts in /etc/docker/certs.d/<ark>:5000/. '
             'Docker Hub on the internet is crossed out. Enable it with VALARK_SERVICES="... registry"; '
             'scripts/services/registry.sh status prints each machine\'s setup.',
        used=['docs/COMMUNITY.md']),
    'recipe': dict(
        chapter='Build from source', title='The recipe card', h=700, draw=recipe,
        desc='A recipe card pinned to a kitchen wall, with a pantry shelf and a stove. The card is titled GPU llama.cpp, '
             'whisper.cpp, sd.cpp, for any arm64 box with no internet. Three jars on the shelf hold the ingredients, all on the Ark: '
             'the source (tools/linux-arm64/), CMake and Ninja (dev-stack/toolchains). The steps: '
             + '; '.join(f'{i + 1}. {verb}: {what}' + (f' ({note})' if note else '') for i, (verb, what, note) in enumerate(RECIPE_STEPS))
             + '. The full recipe is the INSTALL.txt beside each arm64 source folder; stable-diffusion.cpp spells its switch '
               '-DSD_CUDA=ON. Dough travels from the shelf into the oven, whose window glows; out on the rack, build/bin/, '
               'cool the programs: ' + ', '.join(RECIPE_LOAVES) + '.',
        used=['docs/TOOLS.md']),
    'metro': dict(
        chapter='OS installers', title='The line map', h=560, draw=metro,
        desc='A city line map seen from above: one coloured line per category of data/installers.tsv, all running out of '
             'one interchange, installers/, with real rows as stops, and a count and folder on each line: '
             + '; '.join(f'{name} ({len(installer_rows()[cat])}, installers/{cat}/: {", ".join(l for l, _ in stops)})'
                         for cat, name, _, _, stops in METRO_LINES)
             + '. Each image or archive is one card on the page; the Librarian fetches what fits.',
        used=['site:installers']),
    'glasshouse': dict(
        chapter='AI models', title='The glasshouse', h=560, draw=glasshouse,
        desc='A glasshouse seen from the side, with one potted plant per model. The bench is split into three beds by '
             'file format, and each bed\'s sign says what runs it: GGUF runs in llama.cpp; safetensors loads in '
             'transformers, vLLM or a similar runtime; ONNX runs in ONNX Runtime. A tag on each pot names the model\'s task '
             '(text, vision, speech, voice, image generation, embeddings). One pot is one card: huggingface/<org>/<repo>, '
             'with the description, licence and task from its model card. Outside, on a potting table, a tray of '
             'seedlings: new models the weekly scout found on Hugging Face, in models/scouted/<org>/<repo>; a stamp '
             'marks a finished download.',
        used=['site:models']),
    'drawer': dict(
        chapter='The library', title='The card catalogue', h=560, draw=drawer,
        desc='A library card catalogue seen from the front: drawers for what the Librarian picks (Wikipedia, medicine, '
             'Stack Exchange, drinking water, food, knots, survival, after a disaster, first aid, Lastbook, maps and more). '
             'One drawer is pulled out and drawn large, its cards standing on edge, and the front card lifted out: one ZIM '
             'file, a whole website, pictures and all, in one file. Its title, description and icon are read from the file '
             'itself, and the article and media counts come from the Kiwix catalog. Open it in Kiwix (desktop or Android) '
             'or kiwix-serve, with no internet. Each ZIM is one card on the page; Lastbook\'s library (packs, maps and app '
             'installers, in content/lastbook/) is one card too.',
        used=['site:content']),
    'pegboard': dict(
        chapter='Tools and apps', title='The pegboard', h=560, draw=pegboard,
        desc='A pegboard shadow board on a workshop wall. Each tool hangs over its painted outline with a name tag ('
             + ', '.join(PEG_TOOLS[:-1]) + '); the last outline, ' + PEG_TOOLS[-1] + ', is empty: a tool not downloaded '
             'yet, as its card says. Beside the board, one bin per platform folder (' + ', '.join(f'tools/{b}/' for b in PEG_BINS)
             + '): one card covers a tool in every platform folder it was mirrored for, and links each copy. They are '
             'portable builds: copy the folder and run it, with no installer and no internet. Where there is no build for '
             'a platform, an INSTALL.txt says how to build it from source.',
        used=['site:tools']),
    'crates': dict(
        chapter='Software releases', title='The loading dock', h=560, draw=crates,
        desc='An isometric stack of shipping crates on a loading dock. Each big crate is one repository\'s upstream '
             'release, in software/releases/<owner>/<repo>: the installers and archives for each platform, as the '
             'project publishes them, and one card per repository. On a pallet beside them, small cartons each '
             'stamped .deb: an offline APT package set in software/linux/<set>, with every dependency, so apt installs '
             'from the folder with no internet (deb [trusted=yes] file:<dir> ./).',
        used=['site:software']),
    'jars': dict(
        chapter='Datasets', title='The specimen shelf', h=560, draw=jars,
        desc='A shelf of specimen jars, one per kind of data: weather (a cloud raining), climate (a long temperature '
             'record beside a thermometer), earth observation (a satellite over tiles of fields and sea), agriculture '
             '(wheat in soil) and robotics (a small arm and a block). Each dataset is one card, kept as its source '
             'publishes it: datasets/open-data/<topic>/<source>/<set>, or .../huggingface/<org>/<repo>, whose dataset '
             'card gives the description and the licence.',
        used=['site:datasets']),
    'rings': dict(
        chapter='Source code', title='The rings of a log', h=560, draw=rings,
        desc='The cut end of a log. Its rings are a repository\'s history: the first commit at the heart, the newest '
             'commits under the bark, and flags on the rings for its tags. A git bundle keeps the whole history, '
             'branches and tags, in one file, sources/github/<owner>/<repo>.bundle, checked with git bundle verify; a '
             'refresh fetches only what is new, one more ring. A parcel tied with string is the bundle, and a terminal '
             'clones it with no internet: git clone repo.bundle. The Ark\'s own source waits in sources/val-ark/ (a '
             'bundle and a tarball), to set up another Ark.',
        used=['site:sources']),
    'lock': dict(
        chapter='Source bundles in Gitea', title='The lock to the harbour', h=600, draw=lock,
        desc='A canal lock seen from the side. On the left, low water: the shelf, where sealed barges wait, one per '
             'git bundle that git_bundle_mirror.py wrote. A check house beside the lock, on stone piers, stamps each one; a barge with no '
             'valid .source.json, a size or sha256 that differs from it, or a bundle git cannot read in full or that fails git fsck is turned '
             'away and stays on the shelf. In the lock the water rises and lifts the next barge: at most 20 per cycle, '
             'each repo is made in the mirror organisation, its branches and tags are pushed, and it is archived, so it '
             'is read-only. On the right, high water: the harbour, Gitea, where each repo is moored open with a padlock. '
             'Browse it at /app/gitea/mirror. In Open mode a laptop on the LAN clones it with git clone '
             'http://<ark>:3000/app/gitea/mirror/owner--repo.git; in Passworded or Accounts mode you browse it signed '
             'in to the Ark and clone it on the box itself. A boat the importer did not make is never touched; '
             'a newer bundle comes back through the lock; an unchanged one costs one look and no changes. A bundle '
             'that would leave less than twice its size plus the reserve free waits. It is switched on with '
             'VALARK_GITEA_IMPORT=1.',
        used=['docs/COMMUNITY.md']),
    'theatre': dict(
        chapter='Visitors and the admin', title='Front of house', h=560, draw=theatre,
        desc='A small theatre in cross-section. The stage holds what is already on the box (Wikipedia as it is here, '
             'apps for your platform, model files that are here) and the audience, anonymous neighbours, can walk up and '
             'take a copy without signing in. Behind a Staff only door in the wings stand the levers: Mirror all '
             'platforms, Add more to the library, Run self-heal and the .env how-to for a service. When only the admin '
             'starts downloads, a visitor never sees those levers; a platform with no files is not on the stage at all, '
             'and a service that is off says Not offered on this box yet. The admin, signed in or at the box, sees '
             'everything.',
        used=['docs/design/access-identity.md']),
    'sorter': dict(
        chapter='Ask Val Ark', title='The shape sorter', h=560, draw=sorter,
        desc='A wooden shape-sorter box. Each hole in the lid is an AI runtime the box has: a round hole for the '
             'stock llama.cpp build for this platform, and a dashed triangle for a BitNet build, which a box usually '
             'lacks because only its source is mirrored. Blocks are model files. Round blocks, mainstream instruct '
             'models in a normal quant such as Qwen, Llama, Gemma and Phi, drop into the round hole, and Ask picks '
             'them first. The triangle, a BitNet i2_s file, fits no hole, so Ask skips it. When no block fits, Ask is '
             'greyed out with the reason in words (no runtime for this platform, or only models it cannot run), '
             'GET /api/status/ask says the same, and a run that ends without a word streams a plain error.',
        used=['docs/knowledge/gotchas.md']),
    'tower': dict(
        chapter='Who can start downloads', title='The water tower', h=560, draw=tower,
        desc='A village water tower seen from the side. The tank is the library already on the Ark; taps at its foot '
             'stay open, so anyone the Use Mode lets in reads and downloads what is here. A pipe brings new water from '
             'the river, the internet, through a valve wheel: Request, Mirror and Get the helper turn it, and a request '
             'may make room by draining the least valuable unpinned item. A padlock on the wheel is the admin setting: '
             'Settings > Who can start downloads? > Anyone who can use the box (the default) or Only the admin; '
             'VALARK_REQUESTS=admin in .env fixes it on the box. Locked, POST /api/request and /api/download/* need '
             'the admin, and the web UI hides those buttons for everyone else.',
        used=['docs/design/access-identity.md']),
    'nextdoor': dict(
        chapter='The library next door', title='Two houses, one street', h=560, draw=nextdoor,
        desc='A street of two houses. No. 3000 (HTTPS 8443) is Val Ark: the office behind its window holds the '
             'settings, the accounts and the API, and a porter stands at its door. No. 3090 (HTTPS 8493) next door is '
             'the library: shelves of other people\'s books, Wikipedia, StackExchange and other ZIM pages with their '
             'scripts. Val Ark\'s picture window looks into the library: the Library page frames the reader, and '
             'frame-ancestors lets only Val Ark do that. A signpost at Val Ark\'s door sends old /kiwix/ links next door '
             '(302). A letter from the library to Val Ark\'s office is stamped 403: /api/* refuses requests from any '
             'other origin. The library\'s listeners (VALARK_KIWIX_WEB_PORT, VALARK_KIWIX_HTTPS_PORT) serve only /kiwix/.',
        used=['docs/SERVING.md']),
}


def render(sid, spec, theme, chapter=None):
    t = THEMES[theme]
    h = spec['h']
    title = f"Val Ark: {spec['title']}"
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {h}" width="{W}" height="{h}" role="img" '
            f'aria-label="{esc(title)}"><title>{esc(title)}</title><desc>{esc(spec["desc"])}</desc>'
            f'<style>{css(t)}</style>{spec["draw"](t, theme, h)}'
            f'<text x="56" y="46" class="ch h">{esc(chapter or spec["chapter"])}</text>'
            f'<text x="56" y="82" class="tt h">{esc(spec["title"])}</text></svg>\n')


def site_art():
    """{section name or 'home': art name} from the static browse site (scripts/lib/static_site.py)."""
    import importlib.util
    spec = importlib.util.spec_from_file_location('static_site', ROOT / 'scripts' / 'lib' / 'static_site.py')
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return {'home': mod.HOME_ART, **{sec[0]: sec[4] for sec in mod.SECTIONS}}


def site_id(sid, spec):
    """The file the browse site uses: a scene that is also a docs chapter gets its own label there
    (site_chapter), written as <id>-site-{light,dark}.svg, so the docs keep theirs."""
    return f'{sid}-site' if spec.get('site_chapter') else sid


def build():
    out = {f'{s}-{th}.svg': render(s, spec, th) for s, spec in SCENES.items() for th in THEMES}
    out.update({f'{site_id(s, spec)}-{th}.svg': render(s, spec, th, spec['site_chapter'])
                for s, spec in SCENES.items() if spec.get('site_chapter') for th in THEMES})
    return out


def main(argv):
    files = build()
    if '--list' in argv:
        for s, spec in SCENES.items():
            print(f"{s}\t{', '.join(spec['used'])}")
            if spec.get('site_chapter'):
                print(f"{site_id(s, spec)}\t{', '.join(u for u in spec['used'] if u.startswith('site:'))}")
        return 0
    if '--check' in argv:
        bad = [n for n, body in files.items() if not (OUT / n).is_file() or (OUT / n).read_bytes() != body.encode()]
        extra = sorted(p.name for p in OUT.glob('*.svg') if p.name not in files) if OUT.is_dir() else []
        for n in bad:
            print(f'stale or missing: docs/img/story/{n}')
        for n in extra:
            print(f'not produced by the generator: docs/img/story/{n}')
        unused = [(s, md) for s, spec in SCENES.items() for md in spec['used'] if not md.startswith('site:')
                  if f'story/{s}-light.svg' not in ((ROOT / md).read_text(errors='replace') if (ROOT / md).is_file() else '')]
        for s, md in unused:
            print(f'{md} is listed in used= for {s} but does not embed it')
        site = site_art()
        for s, spec in SCENES.items():
            for u in spec['used']:
                if u.startswith('site:') and site.get(u[5:]) != f'story/{site_id(s, spec)}':
                    print(f'{u} is listed in used= for {s} but static_site.py gives it {site.get(u[5:]) or "nothing"}')
                    unused.append((s, u))
        by_file = {f'story/{site_id(s, spec)}': spec for s, spec in SCENES.items()}
        for name, art in site.items():
            if art.startswith('story/') and f'site:{name}' not in by_file.get(art, {}).get('used', ()):
                print(f'static_site.py gives {name} the scene {art}, which does not list site:{name} in used=')
                unused.append((art, name))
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
