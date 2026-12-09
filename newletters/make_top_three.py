#!/usr/bin/env python3
"""
Draws the newsletter's top-three images: the three most-watched movies and
shows on Hyperdrive, each poster overlapping a big outlined ranking number.
--count shows more (up to ten), in two columns read top to bottom.
Needs Pillow (pip3 install pillow) and SSH to Hyperdrive, like send_newsletter.py,
and compresses the images with pngquant if it's installed (brew install pngquant).

    python3 make_top_three.py                      # since the last newsletter
    python3 make_top_three.py --days 30            # the last 30 days
    python3 make_top_three.py --ytd                # the year so far
    python3 make_top_three.py --since 2026-11-03 --until 2026-12-01
    python3 make_top_three.py --by plays --skip 137971 --out "20261204 (back online)"
    python3 make_top_three.py --ytd --count 10     # the year's top ten
    python3 make_top_three.py --list               # the top ten of each, to pick from

The ranking comes from Tautulli's play history, so any window works, not just
"the last N days". --by picks what counts: viewers (the default), plays, or
hours watched. A viewer is someone who finished it, or for a show finished an
episode, as Tautulli counts watched (85% by default). Ties go to whichever
people watched more fully, counting each person once through at most, so
rewatching doesn't help and a start someone gave up on helps a little. --skip
leaves an item out by its Plex rating key (--list shows them) and the next
one moves up.

Posters come from Kometa's asset folders on Hyperdrive, matched by TMDB or
TVDB ID, never from Plex: Plex's copies have Kometa's overlays drawn on them.
If something has no asset yet, TMDB's poster (also clean) stands in, using
Kometa's TMDB key; --poster KEY=FILE supplies one instead.

The images go into the newsletter folder dated today if there is one (else
--out), named like the earlier ones: top_three_movies_december_2026.png
(or top_three_movies_2026_so_far.png for --ytd, top_ten_... for --count 10).
"""
import argparse
import base64
import datetime
import hashlib
import json
import math
import re
import shutil
import subprocess
import sys
import threading
import urllib.request
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

import send_newsletter

HERE = Path(__file__).resolve().parent
SHOW_PROGRESS = False   # --progress
NUMBERS = HERE / 'top_three_numbers.svg'
CACHE = Path.home() / 'Library/Caches/HyperdriveNewsletter/posters'
THUMBNAILS = CACHE.parent / 'thumbnails'
KINDS = {'movies': 'Movies', 'shows': 'TV Shows'}

# The layout, in pixels at SCALE 1. It matches the
# Pixelmator Pro document these used to be made in.
CANVAS = (1200, 420)
POSTER = (212, 318)
NUMBER_HEIGHT = 294
NUMBER_COLOR = (102, 102, 102)
GAP = 9                      # from one poster to the next number
ROW_GAP = 40                 # between rows, when more are shown than fit side by side
SIDE = 24                    # the least room at the left and right, when a wide grid is shrunk to fit
OVERLAP = {1: 8, 2: 40, 3: 52}  # how far each poster covers its number, as in the Pixelmator layout
DEFAULT_OVERLAP = 50
MOST = 10                    # the numbers go up to 10
COUNT_WORDS = ['zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten']
SHADOW = {'opacity': 0.5, 'blur': 7.5, 'offset': (-8.9, 1.6)}
SCALE = 1                    # 1200 px wide: twice the 584 px the newsletter shows it at


# MARK: Drawing

def parse_path(d):
    """Subpaths of ('M'|'L'|'C', points) from an absolute M/L/C/Z path."""
    subpaths, tokens = [], re.findall(r'[MLCZ]|-?[\d.]+', d)
    i = 0
    while i < len(tokens):
        command = tokens[i]
        count = {'M': 1, 'L': 1, 'C': 3, 'Z': 0}[command]
        values = list(map(float, tokens[i + 1:i + 1 + 2 * count]))
        points = list(zip(values[::2], values[1::2]))
        if command == 'M':
            subpaths.append([('M', *points)])
        elif command != 'Z':
            subpaths[-1].append((command, *points))
        i += 1 + 2 * count
    return subpaths


def load_numbers(path=NUMBERS):
    """Each number's frame size, its outer edge, and the edge of the space inside its outline."""
    numbers = {}
    for ident, width, height, body in re.findall(
            r'<symbol id="n(\d+)" viewBox="0 0 ([\d.]+) ([\d.]+)">(.*?)</symbol>', path.read_text(encoding='utf-8'), re.S):
        parts = {part: parse_path(d) for part, d in re.findall(r'<path class="(\w+)"[^>]* d="([^"]+)"', body)}
        numbers[int(ident)] = (float(width), float(height), parts)
    return numbers


def flatten(subpath, scale):
    """The subpath as a polygon, with curves cut into steps of about a pixel."""
    points = []
    for command, *pts in subpath:
        if command in 'ML':
            points.append((pts[0][0] * scale, pts[0][1] * scale))
            continue
        (x0, y0), (x1, y1), (x2, y2), (x3, y3) = points[-1], *[(x * scale, y * scale) for x, y in pts]
        length = math.dist((x0, y0), (x1, y1)) + math.dist((x1, y1), (x2, y2)) + math.dist((x2, y2), (x3, y3))
        steps = max(4, math.ceil(length))
        for k in range(1, steps + 1):
            t = k / steps
            u = 1 - t
            points.append((u ** 3 * x0 + 3 * u * u * t * x1 + 3 * u * t * t * x2 + t ** 3 * x3,
                           u ** 3 * y0 + 3 * u * u * t * y1 + 3 * u * t * t * y2 + t ** 3 * y3))
    return points


def draw_number(number, height, color, fill=None):
    """The number as an RGBA image `height` pixels tall: its outline in `color`,
    and the space inside the outline in `fill` (left clear if None)."""
    frame_width, frame_height, parts = number
    supersample = 4
    scale = height / frame_height
    final = (round(frame_width * scale) + 2, round(frame_height * scale) + 2)
    size = (final[0] * supersample, final[1] * supersample)

    def shape(subpaths):
        # Even-odd, so the holes in 4, 6, 8 and 9 stay open.
        mask = Image.new('1', size, 0)
        for subpath in subpaths:
            piece = Image.new('1', size, 0)
            ImageDraw.Draw(piece).polygon(flatten(subpath, scale * supersample), fill=1)
            mask = ImageChops.logical_xor(mask, piece)
        return mask

    edge, inside = shape(parts['edge']), shape(parts['fill'])
    ring = ImageChops.logical_xor(edge, inside)

    def layer(mask, rgb):
        image = Image.new('RGBA', final, (*rgb, 255))
        image.putalpha(mask.convert('L').resize(final, Image.BOX))
        return image

    image = Image.new('RGBA', final, (*color, 0))
    if fill:
        image = Image.alpha_composite(image, layer(inside, fill[:3]))
    return Image.alpha_composite(image, layer(ring, color))


def cover(image, size):
    """Scales and center-crops `image` to fill `size`."""
    image = image.convert('RGB')
    ratio = max(size[0] / image.width, size[1] / image.height)
    resized = image.resize((max(size[0], round(image.width * ratio)), max(size[1], round(image.height * ratio))),
                           Image.LANCZOS)
    left, top = (resized.width - size[0]) // 2, (resized.height - size[1]) // 2
    return resized.crop((left, top, left + size[0], top + size[1]))


def grid(count, columns):
    """Each place's (column, row), number one first. A tall grid fills each
    column top to bottom before the next, so it reads down and then across; a
    wide one fills each row left to right."""
    rows = math.ceil(count / columns)
    if rows > columns:
        return [(place // rows, place % rows) for place in range(count)]
    return [(place % columns, place // columns) for place in range(count)]


def draw(posters, columns=3, scale=SCALE, numbers=None):
    """The ranking image: posters[0] is number one, each over its big number.
    Up to `columns` sit side by side, as in the top three; more go in rows
    below, with the posters lined up in columns. A grid too wide for the
    canvas is shrunk to fit."""
    numbers = numbers or load_numbers()
    s = scale
    places = grid(len(posters), columns)
    column_count = max(column for column, _ in places) + 1
    row_count = max(row for _, row in places) + 1

    def leads(widths):
        """How far each column's posters sit from its left edge: room for its widest number."""
        return [max(widths[i] - OVERLAP.get(i + 1, DEFAULT_OVERLAP) * fit * s
                    for i, (column, _) in enumerate(places) if column == c) for c in range(column_count)]

    # The grid's width at full size, from the numbers' frames, decides how much it shrinks.
    fit = 1.0
    frame_widths = [numbers[rank][0] * NUMBER_HEIGHT / numbers[rank][1] * s for rank in range(1, len(posters) + 1)]
    full_width = sum(leads(frame_widths)) / s + column_count * POSTER[0] + (column_count - 1) * GAP
    fit = min(1.0, (CANVAS[0] - 2 * SIDE) / full_width)

    poster_size = (round(POSTER[0] * fit * s), round(POSTER[1] * fit * s))
    margin = (CANVAS[1] - POSTER[1]) / 2 * s   # above the first row and below the last
    row_gap, gap = ROW_GAP * fit * s, GAP * fit * s
    height = 2 * margin + row_count * poster_size[1] + (row_count - 1) * row_gap
    canvas = Image.new('RGBA', (CANVAS[0] * s, round(height)), (0, 0, 0, 0))
    digits = [draw_number(numbers[rank], NUMBER_HEIGHT * fit * s, NUMBER_COLOR) for rank in range(1, len(posters) + 1)]

    # Each column's posters share an x; each number ends where its poster covers it.
    lead = leads([digit.width for digit in digits])
    poster_xs, x = [], 0.0
    for c in range(column_count):
        poster_xs.append(x + lead[c])
        x = poster_xs[-1] + poster_size[0] + gap
    left = (canvas.width - (x - gap)) / 2
    placed = []   # (number x, poster x, row middle)
    for index, (column, row) in enumerate(places):
        poster_x = left + poster_xs[column]
        number_x = poster_x - (digits[index].width - OVERLAP.get(index + 1, DEFAULT_OVERLAP) * fit * s)
        placed.append((number_x, poster_x, margin + poster_size[1] / 2 + row * (poster_size[1] + row_gap)))

    for (number_x, _, middle), digit in zip(placed, digits):
        canvas.alpha_composite(digit, (round(number_x), round(middle - digit.height / 2)))

    shadow = Image.new('L', canvas.size, 0)
    dx, dy = SHADOW['offset']
    for _, poster_x, middle in placed:
        x0, y0 = round(poster_x + dx * fit * s), round(middle - poster_size[1] / 2 + dy * fit * s)
        shadow.paste(round(255 * SHADOW['opacity']), (x0, y0, x0 + poster_size[0], y0 + poster_size[1]))
    shadow = shadow.filter(ImageFilter.GaussianBlur(SHADOW['blur'] * fit * s))
    black = Image.new('RGBA', canvas.size, (0, 0, 0, 255))
    black.putalpha(shadow)
    canvas = Image.alpha_composite(canvas, black)

    for (_, poster_x, middle), poster in zip(placed, posters):
        canvas.paste(cover(poster, poster_size), (round(poster_x), round(middle - poster_size[1] / 2)))
    return canvas


def save(image, path):
    """Saves the PNG, then shrinks it with pngquant if it's installed, which
    keeps the shadows' soft edges and cuts the file to about a quarter."""
    image.save(path, optimize=True)
    if not shutil.which('pngquant'):
        print('pngquant isn\'t installed (brew install pngquant), so the images aren\'t compressed.', file=sys.stderr)
        return
    # 98 and 99 mean it couldn't do better without losing too much, so the plain PNG stays.
    result = subprocess.run(['pngquant', '--quality', '60-95', '--speed', '1', '--strip', '--skip-if-larger',
                             '--force', '--output', str(path), str(path)], capture_output=True, text=True)
    if result.returncode not in (0, 98, 99):
        print(f'pngquant couldn\'t compress {path.name}: {result.stderr.strip()}', file=sys.stderr)


# MARK: Ranking

# Runs on Hyperdrive (its Python 3.9): ranks the window's play history and
# finds each top item's Kometa asset. Prints JSON.
REMOTE_RANK = r'''
import configparser, json, os, re, sys, urllib.error, urllib.parse, urllib.request
args = json.loads(sys.argv[1])
config = configparser.ConfigParser(interpolation=None)
config.read(os.path.expanduser('~/Library/Application Support/Tautulli/config.ini'))
key = config.get('General', 'api_key', fallback='').strip('"')
port = config.get('General', 'http_port', fallback='8181').strip('"')

def api(cmd, **params):
    query = urllib.parse.urlencode(dict(params, apikey=key, cmd=cmd))
    with urllib.request.urlopen(f'http://127.0.0.1:{port}/api/v2?{query}', timeout=60) as response:
        body = json.load(response)['response']
    if body.get('result') != 'success':
        sys.exit(f"Tautulli couldn't run {cmd}: {body.get('message')}")
    return body['data']

def progress(fraction, message):
    """Tells the Mac how far along this is, as 0 to 1."""
    print(f'progress {fraction:.3f} {message}', file=sys.stderr, flush=True)

rows, start = [], 0
progress(0, 'Reading the play history…')
while True:
    params = dict(start=start, length=1000, after=args['since'])
    if args.get('until'):
        params['before'] = args['until']
    data = api('get_history', **params)
    page = data['data']
    rows += page
    start += len(page)
    total = data.get('recordsFiltered') or start
    progress(0.6 * min(1, start / max(total, 1)), f'Reading the play history ({start:,} of {total:,} plays)…')
    if len(page) < 1000:
        break

tally = {'movies': {}, 'shows': {}}
for row in rows:
    if row.get('media_type') == 'movie':
        kind, item, title = 'movies', row.get('rating_key'), row.get('full_title') or row.get('title')
    elif row.get('media_type') == 'episode':
        kind, item, title = 'shows', row.get('grandparent_rating_key'), row.get('grandparent_title')
    else:
        continue
    if not item:
        continue
    # By title, not rating key: Plex gives an item a new key when it's added again
    # (as everything was after the move), and plays under both should count together.
    year = row.get('year') if kind == 'movies' else None
    entry = tally[kind].setdefault((title or '').lower() + f' ({year})' * bool(year),
                                   {'keys': {}, 'title': title, 'year': year, 'progress': {}, 'plays': 0, 'seconds': 0})
    entry['keys'][str(item)] = max(entry['keys'].get(str(item), 0), int(row.get('date') or 0))
    # How far each person got, as a fraction: 1 once Tautulli counts it as watched
    # (85% by default, or whatever its settings say). For a show, their furthest
    # episode, so finishing any one episode makes them a viewer.
    done = 1.0 if row.get('watched_status') == 1 else min(float(row.get('percent_complete') or 0) / 100, 0.99)
    user = row.get('user_id')
    entry['progress'][user] = max(entry['progress'].get(user, 0.0), done)
    entry['plays'] += 1
    entry['seconds'] += int(row.get('play_duration') or row.get('duration') or 0)

def asset_index(folder):
    index = {}
    root = os.path.join(os.path.expanduser(args['assets']), folder)
    for name in os.listdir(root):
        for source, ident in re.findall(r'\{(tmdb|tvdb|imdb)-([^}]+)\}', name):
            index[f'{source}://{ident}'] = os.path.join(root, name)
    return index

def tmdb_key():
    try:
        with open(os.path.expanduser(args['kometa_config'])) as config:
            match = re.search(r'^tmdb:.*\n(?:[ \t]+.*\n)*?[ \t]+apikey:\s*(\S+)', config.read(), re.M)
        return match.group(1).strip('"\'') if match else None
    except OSError:
        return None

def metadata(keys):
    """Plex's details for the newest of an item's rating keys that it still knows."""
    for item in sorted(keys, key=keys.get, reverse=True):
        try:
            return item, api('get_metadata', rating_key=item)
        except (urllib.error.HTTPError, SystemExit):
            continue   # gone from Plex (removed, or added again under a new key)
    return max(keys, key=keys.get), {}

def tmdb(path, **params):
    key = tmdb_key()
    if not key:
        return {}
    query = urllib.parse.urlencode(dict(params, api_key=key))
    try:
        with urllib.request.urlopen(f'https://api.themoviedb.org/3/{path}?{query}', timeout=20) as response:
            return json.load(response)
    except Exception:
        return {}

def tmdb_poster(kind, guids, title, year):
    # No Kometa asset yet: TMDB's own poster is clean too. Plex's copy isn't.
    kind = 'movie' if kind == 'movies' else 'tv'
    ident = next((g.split('://')[1] for g in guids if g.startswith('tmdb://')), None)
    if ident:
        path = tmdb(f'{kind}/{ident}').get('poster_path')
    else:   # no longer in Plex: look it up by name
        found = tmdb(f'search/{kind}', query=title, **({'year': year} if year else {})).get('results') or [{}]
        path = found[0].get('poster_path')
    return f'https://image.tmdb.org/t/p/w780{path}' if path else None

def viewers(entry):
    """The people who watched it: got to the end of the movie, or of an episode."""
    return sum(1 for done in entry['progress'].values() if done >= 1)

def completion(entry):
    """How fully people watched it: each person counts up to once through, so
    rewatching adds nothing and giving up early adds a little."""
    return sum(entry['progress'].values())

order = {'viewers': lambda e: (viewers(e), completion(e), e['seconds']),
         'plays': lambda e: (e['plays'], viewers(e), completion(e)),
         'time': lambda e: (e['seconds'], viewers(e), completion(e))}[args['by']]
result = {'rows': len(rows)}
rankings = {kind: sorted(tally[kind].values(), key=order, reverse=True)[:args['count']] for kind in tally}
looked_up, to_look_up = 0, max(1, sum(len(ranked) for ranked in rankings.values()))
for kind, folder in (('movies', 'Movies'), ('shows', 'TV Shows')):
    index = asset_index(folder)
    items = []
    for entry in rankings[kind]:
        progress(0.6 + 0.4 * looked_up / to_look_up, f"Looking up {entry['title']}…")
        looked_up += 1
        rating_key, meta = metadata(entry['keys'])
        guids = meta.get('guids') or []
        asset = next((index[g] for g in guids if g in index), None)
        poster = None
        if asset:
            poster = next((os.path.join(asset, f) for f in ('poster.png', 'poster.jpg', 'poster.jpeg', 'poster.webp')
                           if os.path.exists(os.path.join(asset, f))), None)
        title, year = meta.get('title') or entry['title'], meta.get('year') or entry['year']
        year = int(year) if str(year or '').isdigit() else None   # Tautulli gives some as text
        poster_url = None if poster else tmdb_poster(kind, guids, title, year)
        items.append({'key': rating_key, 'keys': sorted(entry['keys']), 'title': title, 'year': year,
                      'viewers': viewers(entry), 'started': len(entry['progress']),
                      'completion': round(completion(entry), 2), 'plays': entry['plays'],
                      'hours': round(entry['seconds'] / 3600, 1), 'guids': guids,
                      'poster': poster, 'poster_mtime': os.path.getmtime(poster) if poster else None,
                      'poster_url': poster_url})
    result[kind] = items
print(json.dumps(result))
'''

KOMETA_ASSETS = '~/Docker/kometa/config/assets'
KOMETA_CONFIG = '~/Docker/kometa/config/config.yml'   # for its TMDB key


def progress(fraction, message):
    """With --progress, tells the app how far along this is: a line on stderr
    like "progress 0.420 Reading the play history…"."""
    if SHOW_PROGRESS:
        print(f'progress {min(max(fraction, 0), 1):.3f} {message}', file=sys.stderr, flush=True)


def ssh(command, script=None, binary=False, span=None):
    """Runs on Hyperdrive: at home if it answers there quickly, else over Tailscale.
    The remote script's own progress lines are passed on, fitted into `span`."""
    problems = []
    for host in send_newsletter.ssh_hosts():
        process = subprocess.Popen(['ssh', '-o', 'ConnectTimeout=8', '-o', 'BatchMode=yes', host, command],
                                   stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        errors = []

        def relay():
            for line in process.stderr:
                text = line.decode(errors='replace').rstrip('\n')
                word, _, rest = text.partition(' ')
                fraction, _, message = rest.partition(' ')
                if word == 'progress' and span and fraction.replace('.', '', 1).isdigit():
                    progress(span[0] + (span[1] - span[0]) * float(fraction), message)
                elif word != 'progress':
                    errors.append(text)

        reader = threading.Thread(target=relay, daemon=True)
        reader.start()
        # Python on the other end reads the whole script before running it, so
        # sending it all first can't leave both sides waiting.
        if script:
            process.stdin.write(script.encode())
        process.stdin.close()
        output = process.stdout.read()
        process.wait()
        reader.join()
        if process.returncode == 0:
            return output if binary else output.decode()
        problems.append(f'{host}: {" ".join(errors).strip() or "exit " + str(process.returncode)}')
        if process.returncode != 255:   # it connected; trying the other address won't help
            break
    sys.exit('Hyperdrive: ' + ' '.join(problems))


def rank(since, until, by, count, span=(0, 1)):
    """The most-watched movies and shows, from everyone's plays (whether or
    not they get the newsletter). Reports progress across `span`."""
    args = {'since': since, 'until': until, 'by': by, 'count': count,
            'assets': KOMETA_ASSETS, 'kometa_config': KOMETA_CONFIG}
    payload = json.dumps(args).replace("'", "'\\''")
    return json.loads(ssh(f"python3 - '{payload}'", REMOTE_RANK, span=span))


def fetch_poster(item):
    """The item's Kometa poster, shrunk on Hyperdrive and cached here, or else TMDB's."""
    cached = CACHE / f'{poster_stamp(item)}.jpg'
    if not cached.exists() and not item['poster']:
        with urllib.request.urlopen(item['poster_url'], timeout=30) as response:
            data = response.read()
        CACHE.mkdir(parents=True, exist_ok=True)
        cached.write_bytes(data)
    if not cached.exists():
        path = item['poster'].replace("'", "'\\''")
        data = ssh(f"t=$(mktemp -t poster).jpg && sips -s format jpeg -s formatOptions 92 -Z 1200 '{path}' "
                   f"--out \"$t\" >/dev/null && cat \"$t\"; rm -f \"$t\"", binary=True)
        if not data:
            sys.exit(f"Couldn't read the poster for {item['title']} on Hyperdrive.")
        CACHE.mkdir(parents=True, exist_ok=True)
        cached.write_bytes(data)
    return Image.open(cached)


REMOTE_THUMBNAILS = r'''
import base64, json, os, subprocess, sys, tempfile
out = {}
with tempfile.TemporaryDirectory() as folder:
    for index, path in enumerate(json.loads(sys.argv[1])):
        small = os.path.join(folder, f'{index}.jpg')
        made = subprocess.run(['sips', '-s', 'format', 'jpeg', '-s', 'formatOptions', '80', '-Z', '360', path,
                               '--out', small], capture_output=True)
        if made.returncode == 0:
            with open(small, 'rb') as image:
                out[path] = base64.b64encode(image.read()).decode()
print(json.dumps(out))
'''


def poster_stamp(item):
    source = f"{item['poster']}|{item['poster_mtime']}" if item['poster'] else item['poster_url']
    return hashlib.sha1(source.encode()).hexdigest()[:16] if source else None


def add_thumbnails(items):
    """Gives each item a small local copy of its poster ('thumbnail', or None),
    for the app's Top Three window. Kometa's come over in one SSH call; cached."""
    THUMBNAILS.mkdir(parents=True, exist_ok=True)
    wanted = {}
    for number, item in enumerate(items):
        progress(0.85 + 0.1 * number / max(len(items), 1), 'Getting the posters…')
        stamp = poster_stamp(item)
        item['thumbnail'] = str(THUMBNAILS / f'{stamp}.jpg') if stamp else None
        if not stamp or (THUMBNAILS / f'{stamp}.jpg').exists():
            continue
        if item['poster']:
            wanted[item['poster']] = THUMBNAILS / f'{stamp}.jpg'
        else:
            try:
                with urllib.request.urlopen(item['poster_url'].replace('/w780/', '/w342/'), timeout=30) as response:
                    (THUMBNAILS / f'{stamp}.jpg').write_bytes(response.read())
            except OSError:
                item['thumbnail'] = None
    if wanted:
        progress(0.95, 'Getting the posters…')
        payload = json.dumps(sorted(wanted)).replace("'", "'\\''")
        made = json.loads(ssh(f"python3 - '{payload}'", REMOTE_THUMBNAILS))
        for path, data in made.items():
            wanted[path].write_bytes(base64.b64decode(data))
    for item in items:
        if item['thumbnail'] and not Path(item['thumbnail']).exists():
            item['thumbnail'] = None


# MARK: Command line

def newsletter_folders():
    return sorted((p for p in HERE.iterdir() if p.is_dir() and re.match(r'\d{8}', p.name)), key=lambda p: p.name)


def folder_date(folder):
    return datetime.datetime.strptime(folder.name[:8], '%Y%m%d').date()


def caption(kind, items):
    titles = [f"*{item['title']}*" for item in items]
    listed = ', '.join(titles[:-1]) + f', and {titles[-1]}' if len(titles) > 2 else ' and '.join(titles)
    return f"{'Movies' if kind == 'movies' else 'TV Shows'}: {listed}"


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0].strip(),
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    window = parser.add_mutually_exclusive_group()
    window.add_argument('--since', help='first day counted, YYYY-MM-DD (default: the last newsletter)')
    window.add_argument('--days', type=int, help='count the last N days instead')
    window.add_argument('--ytd', action='store_true', help='count the year so far (from January 1)')
    parser.add_argument('--until', help='last day counted, YYYY-MM-DD (default: today)')
    parser.add_argument('--by', choices=['viewers', 'plays', 'time'], default='viewers')
    parser.add_argument('--count', type=int, choices=range(1, MOST + 1), default=3, metavar='N',
                        help='how many to show, 1 to 10 (default 3)')
    parser.add_argument('--columns', type=int, metavar='N',
                        help='how many sit side by side (default: all of them up to 3, else 2, read down each column)')
    parser.add_argument('--skip', action='append', default=[], metavar='KEY', help="leave out a rating key")
    parser.add_argument('--poster', action='append', default=[], metavar='KEY=FILE', help='use FILE as KEY\'s poster')
    parser.add_argument('--only', choices=list(KINDS), help='just movies or just shows')
    parser.add_argument('--list', action='store_true',
                        help='print the top ten of each (or --count plus five) and stop')
    parser.add_argument('--json', action='store_true', help='print JSON (with --list, including poster thumbnails)')
    parser.add_argument('--progress', action='store_true', help='report progress on stderr, for the app')
    parser.add_argument('--out', type=Path, help="folder for the images (default: today's newsletter)")
    args = parser.parse_args()
    global SHOW_PROGRESS
    SHOW_PROGRESS = args.progress

    today = datetime.date.today()
    folders = newsletter_folders()
    until = datetime.date.fromisoformat(args.until) if args.until else None
    if args.ytd:
        since = datetime.date((until or today).year, 1, 1)
    elif args.days:
        since = today - datetime.timedelta(days=args.days)
    elif args.since:
        since = datetime.date.fromisoformat(args.since)
    else:
        earlier = [folder_date(f) for f in folders if folder_date(f) < today]
        if not earlier:
            sys.exit('There\'s no earlier newsletter to count from. Choose another period, or use --since or --days.')
        since = earlier[-1]
    # Tautulli's "after" and "before" leave the day itself out.
    after = (since - datetime.timedelta(days=1)).isoformat()
    before = (until + datetime.timedelta(days=1)).isoformat() if until else None

    # Enough to pick from: five more than are shown, and at least ten.
    listed = max(10, args.count + 5)
    progress(0, 'Connecting to Hyperdrive…')
    ranking = rank(after, before, args.by, listed + len(args.skip), span=(0.02, 0.85 if args.list else 0.5))
    kinds = [args.only] if args.only else list(KINDS)
    for kind in kinds:
        ranking[kind] = [item for item in ranking[kind] if not set(item['keys']) & set(args.skip)]
    span = f"{since:%b %-d, %Y} to {(until or today):%b %-d, %Y}"

    if args.list:
        if args.json:
            for kind in kinds:
                ranking[kind] = ranking[kind][:listed]
            add_thumbnails([item for kind in kinds for item in ranking[kind]])
            progress(1, 'Done')
            print(json.dumps({'since': since.isoformat(), 'until': (until or today).isoformat(), 'plays': ranking['rows'],
                              **{kind: ranking[kind] for kind in kinds}}, indent=2))
            return
        print(f"{span}, {ranking['rows']} plays, by {args.by}\n")
        for kind in kinds:
            print(KINDS[kind])
            for place, item in enumerate(ranking[kind], 1):
                missing = '' if item['poster'] else '   (TMDB poster)' if item['poster_url'] else '   (no poster)'
                title = item['title'] if str(item['year']) in item['title'] else f"{item['title']} ({item['year']})"
                partway = item['started'] - item['viewers']
                print(f"  {place:>2}. {title}  {item['viewers']} viewers{f' (+{partway} partway)' if partway else ''}, "
                      f"{item['plays']} plays, {item['hours']} h  [key {item['key']}]{missing}")
            print()
        return

    supplied = dict(entry.split('=', 1) for entry in args.poster)
    out = args.out
    if out is None:
        todays = [f for f in folders if folder_date(f) == today]
        out = todays[-1] if todays else Path.cwd()
    out.mkdir(parents=True, exist_ok=True)
    # Named for the month they cover, or the year for --ytd.
    period = f"{since.year}_so_far" if args.ytd else f"{(until or today):%B_%Y}".lower()
    columns = args.columns or (args.count if args.count <= 3 else 2)

    if not args.json:
        print(f'{span}, by {args.by}:\n')
    made = []
    for kind in kinds:
        top = ranking[kind][:args.count]
        if len(top) < args.count:
            sys.exit(f'Only {len(top)} {kind} were watched in that period.')
        posters = []
        for number, item in enumerate(top):
            progress(0.5 + 0.45 * (kinds.index(kind) + number / len(top)) / len(kinds), f"Getting {item['title']}'s poster…")
            if item['key'] in supplied:
                posters.append(Image.open(Path(supplied[item['key']]).expanduser()))
            elif item['poster'] or item['poster_url']:
                posters.append(fetch_poster(item))
            else:
                sys.exit(f"{item['title']} has no poster in Kometa or on TMDB. Add one with --poster {item['key']}=FILE, "
                         f"or leave it out with --skip {item['key']}.")
        name = f'top_{COUNT_WORDS[args.count]}_{kind}_{period}.png'
        progress(0.5 + 0.45 * (kinds.index(kind) + 1) / len(kinds) - 0.05, f'Drawing the {KINDS[kind].lower()}…')
        save(draw(posters, columns=columns), out / name)
        when = f' so far in {since.year}' if args.ytd else ''
        alt = f"The most-watched {'movies' if kind == 'movies' else 'shows'}{when}: " + \
              ', '.join(f"{n}. {item['title']}" for n, item in enumerate(top, 1))
        made.append({'kind': kind, 'file': name, 'alt': alt, 'caption': caption(kind, top),
                     'titles': [item['title'] for item in top]})
        if not args.json:
            print(f'[img] {name} | | {alt}\n\n{caption(kind, top)}\n')
    progress(1, 'Done')
    if args.json:
        print(json.dumps({'folder': str(out.resolve()), 'images': made}, indent=2))
    else:
        print(f'Saved to {out}')


if __name__ == '__main__':
    main()
