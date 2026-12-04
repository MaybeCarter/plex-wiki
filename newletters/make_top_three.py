#!/usr/bin/env python3
"""
Draws the newsletter's top-three images: the three most-watched movies and
shows on Hyperdrive, each poster overlapping a big outlined ranking number.
Needs Pillow (pip3 install pillow) and SSH to Hyperdrive, like send_newsletter.py.

    python3 make_top_three.py                      # since the last newsletter
    python3 make_top_three.py --days 30            # the last 30 days
    python3 make_top_three.py --ytd                # the year so far
    python3 make_top_three.py --since 2026-11-03 --until 2026-12-01
    python3 make_top_three.py --by plays --skip 137971 --out "20261204 (back online)"
    python3 make_top_three.py --list               # the top ten of each, to pick from

The ranking comes from Tautulli's play history, so any window works, not just
"the last N days". --by picks what counts: viewers (different people who
watched it, the default), plays, or hours watched. --skip leaves an item out by
its Plex rating key (--list shows them) and the next one moves up.

Posters come from Kometa's asset folders on Hyperdrive, matched by TMDB or
TVDB ID, never from Plex: Plex's copies have Kometa's overlays drawn on them.
If something has no asset yet, TMDB's poster (also clean) stands in, using
Kometa's TMDB key; --poster KEY=FILE supplies one instead.

The images go into the newsletter folder dated today if there is one (else
--out), named like the earlier ones: top_three_movies_december_2026.png
(or top_three_movies_2026_so_far.png for --ytd).
"""
import argparse
import datetime
import hashlib
import json
import math
import re
import subprocess
import sys
import urllib.request
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

import send_newsletter

HERE = Path(__file__).resolve().parent
NUMBERS = HERE / 'top_three_numbers.svg'
CACHE = Path.home() / 'Library/Caches/HyperdriveNewsletter/posters'
KINDS = {'movies': 'Movies', 'shows': 'TV Shows'}

# The layout, in points at 1x (the image is drawn at 2x). It matches the
# Pixelmator Pro document these used to be made in.
CANVAS = (1200, 420)
POSTER = (212, 318)
NUMBER_HEIGHT = 294
NUMBER_COLOR = (102, 102, 102)
GAP = 9                      # from one poster to the next number
OVERLAP = {1: 8, 2: 40, 3: 52}  # how far each poster covers its number, as in the Pixelmator layout
DEFAULT_OVERLAP = 50
SHADOW = {'opacity': 0.5, 'blur': 7.5, 'offset': (-8.9, 1.6)}
SCALE = 2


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


def draw(posters, scale=SCALE, numbers=None):
    """The top-three image: posters[0] is number one."""
    numbers = numbers or load_numbers()
    s = scale
    canvas = Image.new('RGBA', (CANVAS[0] * s, CANVAS[1] * s), (0, 0, 0, 0))
    poster_size = (POSTER[0] * s, POSTER[1] * s)
    digits = [draw_number(numbers[rank], NUMBER_HEIGHT * s, NUMBER_COLOR)
              for rank in range(1, len(posters) + 1)]

    # Lay it out left to right from 0, then center the whole row.
    placed, x = [], 0.0
    for rank, digit in enumerate(digits, 1):
        poster_x = x + digit.width - OVERLAP.get(rank, DEFAULT_OVERLAP) * s
        placed.append((x, poster_x))
        x = poster_x + poster_size[0] + GAP * s
    row_width = x - GAP * s
    left = (canvas.width - row_width) / 2
    middle = canvas.height / 2

    for (number_x, _), digit in zip(placed, digits):
        canvas.alpha_composite(digit, (round(left + number_x), round(middle - digit.height / 2)))

    shadow = Image.new('L', canvas.size, 0)
    poster_top = round(middle - poster_size[1] / 2)
    for _, poster_x in placed:
        dx, dy = SHADOW['offset']
        x0, y0 = round(left + poster_x + dx * s), round(poster_top + dy * s)
        shadow.paste(round(255 * SHADOW['opacity']), (x0, y0, x0 + poster_size[0], y0 + poster_size[1]))
    shadow = shadow.filter(ImageFilter.GaussianBlur(SHADOW['blur'] * s))
    black = Image.new('RGBA', canvas.size, (0, 0, 0, 255))
    black.putalpha(shadow)
    canvas = Image.alpha_composite(canvas, black)

    for (_, poster_x), poster in zip(placed, posters):
        canvas.paste(cover(poster, poster_size), (round(left + poster_x), poster_top))
    return canvas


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
        sys.exit(f"Tautulli said no to {cmd}: {body.get('message')}")
    return body['data']

rows, start = [], 0
while True:
    params = dict(start=start, length=1000, after=args['since'])
    if args.get('until'):
        params['before'] = args['until']
    page = api('get_history', **params)['data']
    rows += page
    start += len(page)
    if len(page) < 1000:
        break

tally = {'movies': {}, 'shows': {}}
for row in rows:
    if row.get('user') in args['skip_users']:
        continue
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
                                   {'keys': {}, 'title': title, 'year': year, 'viewers': set(), 'plays': 0, 'seconds': 0})
    entry['keys'][str(item)] = max(entry['keys'].get(str(item), 0), int(row.get('date') or 0))
    entry['viewers'].add(row.get('user_id'))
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

order = {'viewers': lambda e: (len(e['viewers']), e['plays'], e['seconds']),
         'plays': lambda e: (e['plays'], len(e['viewers']), e['seconds']),
         'time': lambda e: (e['seconds'], len(e['viewers']), e['plays'])}[args['by']]
result = {'rows': len(rows)}
for kind, folder in (('movies', 'Movies'), ('shows', 'TV Shows')):
    index = asset_index(folder)
    ranked = sorted(tally[kind].values(), key=order, reverse=True)[:args['count']]
    items = []
    for entry in ranked:
        rating_key, meta = metadata(entry['keys'])
        guids = meta.get('guids') or []
        asset = next((index[g] for g in guids if g in index), None)
        poster = None
        if asset:
            poster = next((os.path.join(asset, f) for f in ('poster.png', 'poster.jpg', 'poster.jpeg', 'poster.webp')
                           if os.path.exists(os.path.join(asset, f))), None)
        title, year = meta.get('title') or entry['title'], meta.get('year') or entry['year']
        poster_url = None if poster else tmdb_poster(kind, guids, title, year)
        items.append({'key': rating_key, 'keys': sorted(entry['keys']), 'title': title, 'year': year,
                      'viewers': len(entry['viewers']), 'plays': entry['plays'],
                      'hours': round(entry['seconds'] / 3600, 1), 'guids': guids,
                      'poster': poster, 'poster_mtime': os.path.getmtime(poster) if poster else None,
                      'poster_url': poster_url})
    result[kind] = items
print(json.dumps(result))
'''

KOMETA_ASSETS = '~/Docker/kometa/config/assets'
KOMETA_CONFIG = '~/Docker/kometa/config/config.yml'   # for its TMDB key


def ssh(command, script=None, binary=False):
    """Runs on Hyperdrive, trying the local name then Tailscale."""
    problems = []
    for host in send_newsletter.SSH_HOSTS:
        result = subprocess.run(['ssh', '-o', 'ConnectTimeout=8', '-o', 'BatchMode=yes', host, command],
                                input=script.encode() if script else None, capture_output=True)
        if result.returncode == 0:
            return result.stdout if binary else result.stdout.decode()
        problems.append(f'{host}: {result.stderr.decode().strip() or "exit " + str(result.returncode)}')
        if result.returncode != 255:   # it connected; trying the other address won't help
            break
    sys.exit('Hyperdrive: ' + ' '.join(problems))


def rank(since, until, by, count, skip_users):
    args = {'since': since, 'until': until, 'by': by, 'count': count, 'skip_users': sorted(skip_users),
            'assets': KOMETA_ASSETS, 'kometa_config': KOMETA_CONFIG}
    payload = json.dumps(args).replace("'", "'\\''")
    return json.loads(ssh(f"python3 - '{payload}'", REMOTE_RANK))


def fetch_poster(item):
    """The item's Kometa poster, shrunk on Hyperdrive and cached here, or else TMDB's."""
    source = f"{item['poster']}|{item['poster_mtime']}" if item['poster'] else item['poster_url']
    stamp = hashlib.sha1(source.encode()).hexdigest()[:16]
    cached = CACHE / f'{stamp}.jpg'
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
    parser.add_argument('--skip', action='append', default=[], metavar='KEY', help="leave out a rating key")
    parser.add_argument('--poster', action='append', default=[], metavar='KEY=FILE', help='use FILE as KEY\'s poster')
    parser.add_argument('--only', choices=list(KINDS), help='just movies or just shows')
    parser.add_argument('--list', action='store_true', help='print the top ten of each and stop')
    parser.add_argument('--json', action='store_true', help='with --list, print JSON')
    parser.add_argument('--out', type=Path, help="folder for the images (default: today's newsletter)")
    args = parser.parse_args()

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
            sys.exit('No earlier newsletter to count from. Use --since or --days.')
        since = earlier[-1]
    # Tautulli's "after" and "before" leave the day itself out.
    after = (since - datetime.timedelta(days=1)).isoformat()
    before = (until + datetime.timedelta(days=1)).isoformat() if until else None

    ranking = rank(after, before, args.by, 10 + len(args.skip), send_newsletter.SKIP_USERNAMES)
    kinds = [args.only] if args.only else list(KINDS)
    for kind in kinds:
        ranking[kind] = [item for item in ranking[kind] if not set(item['keys']) & set(args.skip)]
    span = f"{since:%b %-d, %Y} to {(until or today):%b %-d, %Y}"

    if args.list:
        if args.json:
            print(json.dumps({'since': since.isoformat(), 'until': (until or today).isoformat(),
                              **{kind: ranking[kind] for kind in kinds}}, indent=2))
            return
        print(f"{span}, {ranking['rows']} plays, by {args.by}\n")
        for kind in kinds:
            print(KINDS[kind])
            for place, item in enumerate(ranking[kind], 1):
                missing = '' if item['poster'] else '   (TMDB poster)' if item['poster_url'] else '   (no poster)'
                title = item['title'] if str(item['year']) in item['title'] else f"{item['title']} ({item['year']})"
                print(f"  {place:>2}. {title}  {item['viewers']} viewers, "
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

    print(f'{span}, by {args.by}:\n')
    for kind in kinds:
        top = ranking[kind][:3]
        if len(top) < 3:
            sys.exit(f'Only {len(top)} {kind} were watched in that window.')
        posters = []
        for item in top:
            if item['key'] in supplied:
                posters.append(Image.open(Path(supplied[item['key']]).expanduser()))
            elif item['poster'] or item['poster_url']:
                posters.append(fetch_poster(item))
            else:
                sys.exit(f"{item['title']} has no poster in Kometa or on TMDB. Add one with --poster {item['key']}=FILE, "
                         f"or leave it out with --skip {item['key']}.")
        name = f'top_three_{kind}_{period}.png'
        draw(posters).save(out / name, optimize=True)
        when = f' so far in {since.year}' if args.ytd else ''
        alt = f"The most-watched {'movies' if kind == 'movies' else 'shows'}{when}: " + \
              ', '.join(f"{n}. {item['title']}" for n, item in enumerate(top, 1))
        print(f'[img] {name} | | {alt}\n\n{caption(kind, top)}\n')
    print(f'Saved to {out}')


if __name__ == '__main__':
    main()
