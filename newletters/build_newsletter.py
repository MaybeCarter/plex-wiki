#!/usr/bin/env python3
"""
Hyperdrive newsletter compiler.

Write each month's content in a simple markdown-ish .txt file, in a folder of
its own next to this script along with its images, then run:

    python3 build_newsletter.py 20260617/20260617.txt

It writes a finished, fully-styled .html next to it (same name, .html), with
every style inlined onto the elements — so it renders correctly in Apple Mail,
Gmail, AND Outlook. You never touch the HTML by hand.

╔══════════════════════════════════════════════════════════════════════════╗
║  CHEAT SHEET — everything beyond normal markdown                          ║
╠══════════════════════════════════════════════════════════════════════════╣
║                                                                            ║
║  NORMAL MARKDOWN that works:                                               ║
║    **bold**        _italic_        [link text](https://url)                ║
║    ~~strikethrough~~                                                       ║
║    `code`               ← shown exactly as typed: no bold, links or HTML   ║
║    {{1,249}}            ← a placeholder: red in the app's preview, and the  ║
║                           newsletter can't go out until they're gone       ║
║    Blank line = new paragraph. Single line breaks are joined together.     ║
║    * bullet  (or - bullet)        1. numbered step  2. next step           ║
║    > A quote                      ← lines starting with > make a quote;    ║
║    > — Who said it, Movie            a last line starting with — is the    ║
║                                      attribution                           ║
║    [Read more](https://url)       ← a link alone in its paragraph is       ║
║                                      a button                              ║
║    Text with a footnote.[^1]      ← numbered automatically; put the        ║
║    [^1]: The footnote.               [^1]: line anywhere. Notes appear     ║
║                                      at the end of the newsletter.         ║
║                                                                            ║
║  FRONT MATTER — the block between the --- lines at the very top:           ║
║    date:       Jan 2026          (the dateline under the subtitle)         ║
║    subtitle:   ...               (the title under the header)              ║
║    preheader:  ...               (inbox preview text; hidden in the body)  ║
║    theme:      outage            (optional: outage = red, resolved =       ║
║                                   green; leave it out for the usual blue)  ║
║    closing:    Happy streaming!  (second-to-last line; empty leaves it out)║
║    signature:  Carter          (sign-off line; optional)                   ║
║                                                                            ║
║  SECTION HEADER:                                                           ║
║    ## Storage Update                                                       ║
║                                                                            ║
║  NESTED LISTS — indent a list line 2+ spaces (or a tab) under an item:     ║
║    1. **Hardware**                                                         ║
║       * New server                                                         ║
║       More about it.   ← an indented plain line continues the item; after   ║
║                          a blank line, it's a paragraph inside the item    ║
║                                                                            ║
║  P.S. — after the sign-off, wherever it's written in the source:           ║
║    [ps]                                                                    ║
║    **P.S.** We passed 20&nbsp;TB!   ← paragraphs, lists, links all work    ║
║    [/ps]                                                                   ║
║                                                                            ║
║  SECTION BREAK — the line above a section, without a new heading:          ║
║    ---                                                                     ║
║                                                                            ║
║  COMPONENT BLOCKS — open with [name], close with [/name].                  ║
║  Inside a block, " | " (pipe) separates the columns:                       ║
║                                                                            ║
║    [price] Same 20&nbsp;TB drive | ▲ +46% since Sept                       ║
║    April | $209          ← first line = the "before" (struck through)      ║
║    Today | $339          ← second line = the "after"                       ║
║    [/price]                                                                ║
║                                                                            ║
║    [pay]                                                                   ║
║    Apple Cash | **Preferred** — already have my number! | pref            ║
║    Venmo | [@Carter-Sanderson](https://venmo.com/u/Carter-Sanderson)       ║
║    [/pay]                ← add "| pref" to highlight a row                  ║
║                                                                            ║
║    [stats]               ← big numbers, side by side                       ║
║    10 | movies | per 30-day rolling window                                 ║
║    5 | TV seasons | per 30-day rolling window                              ║
║    [/stats]              ← number | label | sub-label                      ║
║                                                                            ║
║    [storage] Library storage | Adding about 2 TB a month                   ║
║    38.6 TB | 40 TB       ← used | capacity; the bar, the percent full and  ║
║    [/storage]               the space left are worked out from these       ║
║                                                                            ║
║    [data]                ← a strip of library numbers                      ║
║    2,285 | movies | +396 since January                                     ║
║    20,108 | TV episodes | +4,441 since January                             ║
║    [/data]               ← number | label | optional change-line (green)   ║
║                                                                            ║
║    [img] images/screenshot.png | Optional caption beneath it               ║
║    [img] chart.png | | What the chart shows, for screen readers            ║
║                          ← one line; the caption part is optional. Path is ║
║                            relative to the .html file (so ../images/x.png  ║
║                            points at plex-wiki/images), OR a full https URL.║
║                            If chart-light.png is next to chart.png, the    ║
║                            email shows it in light mode and chart.png in   ║
║                            dark mode. The line stays [img] chart.png.      ║
║                                                                            ║
║    [status]              ← what's working during an outage                 ║
║    Plex | down                                                             ║
║    Seerr | slow | Requests take a minute   ← optional note                 ║
║    Back online | Tomorrow, before noon                                     ║
║    [/status]             ← up/online, down/offline and slow/degraded       ║
║                            get a colored dot; anything else shows as-is    ║
║                                                                            ║
║    [awards]              ← one tinted row per award                        ║
║    🏃 | Marathon Runner | Charles Murphy | **1,249 hours** of content      ║
║    [/awards]             ← emoji | award | winner | why (any can be empty) ║
║                                                                            ║
║    [footer]              ← replaces the footer for this issue; anywhere    ║
║    Open Plex | https://app.plex.tv         ← text | url lines are links    ║
║    You're getting this because…            ← other lines are the note     ║
║    [/footer]             ← Insert Block › Footer starts from the default   ║
║                                                                            ║
║    [note]                ← quiet grey aside; just text inside              ║
║    Supporting Hyperdrive does not grant extra access.                      ║
║    [/note]                                                                 ║
║                                                                            ║
║  GOTCHAS (the non-markdown things to remember):                            ║
║    • " | " is reserved as the column separator inside [blocks]. To show a  ║
║      literal pipe in text, write &#124; instead.                           ║
║    • Use &nbsp; to keep words from splitting across lines, e.g. 20&nbsp;TB. ║
║    • Raw HTML is allowed, but there is NO stylesheet anymore — so any tag   ║
║      you drop in must carry its own style="..." (class="..." won't style   ║
║      anything). e.g.  <span style="color:#77706A;font-size:14px;">(aside)  ║
║      </span>                                                               ║
║    • Type real punctuation directly: – (en dash), — (em dash), ▲, →, ©.    ║
║    • Want to change a color or size everywhere? Edit PALETTES / STYLES      ║
║      below; they are the single source of truth for the look. Dark mode   ║
║      uses NEUTRALS_DARK / PALETTES_DARK, the same tokens in dark colors.  ║
╚══════════════════════════════════════════════════════════════════════════╝
"""

import html
import math
import os
import re
import shutil
import sys
from pathlib import Path

# ---------------------------------------------------------------------------
# THE LOOK. Quiet system type and lots of white under one bold header: the
# jump to lightspeed in deep navy with the wordmark across it (an image, see
# headers/). Blue is for things you can tap; cards are one flat color. SF Pro
# throughout; the wide SF Expanded cut is only in the header's wordmark.
#
# STYLES is the component library — every declaration that used to live in a
# <style> block. The compiler welds these onto elements as inline style="..."
# so they survive Gmail/Outlook (which strip <style> blocks). {accent}-style
# tokens are filled from the active theme in PALETTES.
# ---------------------------------------------------------------------------
FONT_BODY = "font-family:-apple-system, BlinkMacSystemFont, 'SF Pro Text', 'Helvetica Neue', Helvetica, Arial, sans-serif;"
FONT_DISP = "font-family:-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'Helvetica Neue', Helvetica, Arial, sans-serif;"

# Neutrals are shared by every theme; only the accent family changes.
NEUTRALS = {
    'page':      '#FFFFFF',   # background
    'ink':       '#0E1B3D',   # headlines, numbers: navy rather than black
    'text':      '#3A4560',   # body copy
    'muted':     '#5F6986',   # dateline, captions, secondary lines
    'hairline':  '#E3E7F0',   # rules
    'outline':   '#E3E7F0',   # [pay] outline
    'aside':     '#EEF2FB',   # [note] background
    'up':        '#1B7A45',   # "up" in [status]
    'warn':      '#B42318',   # price-increase badge, "down" in [status]
    'caution':   '#A35F00',   # "slow" in [status]
}

PALETTES = {
    # accent = button fill and other filled shapes (white text sits on it);
    # deep = text-safe accent for links; mid = unused since the header became
    # one image; light = the storage bar's track; tint = panel backgrounds.
    # Outage and resolved keep their red and green; the header is the same.
    'default':  {'accent': '#1F5FE0', 'deep': '#1A56D6', 'mid': '#4C86FF', 'light': '#D6E2FA', 'tint': '#EEF2FB'},
    'outage':   {'accent': '#D92D20', 'deep': '#B42318', 'mid': '#F1958C', 'light': '#F8C9C4', 'tint': '#FDEEEC'},
    'resolved': {'accent': '#1F8A4C', 'deep': '#1B7A45', 'mid': '#8ED3AC', 'light': '#C4E9D4', 'tint': '#EAF6EF'},
}

# The same tokens for dark mode: true black instead of white, and brighter
# links so they still read. Mail apps that support dark mode (Apple Mail) use
# these instead of inverting the light design. A color shared by two light
# tokens (warn is the outage deep red; up is the resolved deep green; aside is
# the default tint) needs the same dark color for both.
NEUTRALS_DARK = {
    'page':      '#000000',
    'ink':       '#F5F7FF',
    'text':      '#C3CADB',
    'muted':     '#8A93AB',
    'hairline':  '#1E2638',
    'outline':   '#1E2638',
    'aside':     '#0F1729',
    'up':        '#72D49E',
    'warn':      '#FF8F82',
    'caution':   '#F2B24E',
}

PALETTES_DARK = {
    'default':  {'accent': '#2560EE', 'deep': '#6E9BFF', 'mid': '#4C86FF', 'light': '#1E2A48', 'tint': '#0F1729'},
    'outage':   {'accent': '#D92D20', 'deep': '#FF8F82', 'mid': '#9E443D', 'light': '#4C2925', 'tint': '#2C1B19'},
    'resolved': {'accent': '#1F8A4C', 'deep': '#72D49E', 'mid': '#2E7A50', 'light': '#21432F', 'tint': '#16271D'},
}

# Friendlier names people might type in the front matter.
THEME_ALIASES = {
    'blue': 'default', 'yellow': 'default', 'amber': 'default',
    'red': 'outage', 'down': 'outage',
    'green': 'resolved', 'fixed': 'resolved', 'outage fixed': 'resolved', 'back': 'resolved',
}

# How the preview app's theme picker labels each palette.
THEME_LABELS = {'default': 'Newsletter', 'outage': 'Outage', 'resolved': 'Resolved'}

# The subject each kind of email goes out with, unless it's changed when sending.
# {date} is the front matter's date; without one, it's left off along with the
# punctuation before it.
THEME_SUBJECTS = {
    'default': 'Hyperdrive Newsletter: {date}',
    'outage': 'Hyperdrive Outage',
    'resolved': 'Hyperdrive Restored',
}

THEME = {**NEUTRALS, **PALETTES['default']}
DARK_THEME = {**NEUTRALS_DARK, **PALETTES_DARK['default']}
THEME_NAME = 'default'
# The folder the newsletter's HTML lives in, which image paths are relative to.
# None means this script's own folder.
FOLDER = None
# True for the finished email, which links header copies saved next to it.
LOCAL_HEADERS = False
HEADERS = Path(__file__).parent / 'headers'


def theme_key(name):
    """The palette a front matter `theme:` value picks, allowing aliases like "red"."""
    key = THEME_ALIASES.get(name.strip().lower(), name.strip().lower()) if name else 'default'
    return key if key in PALETTES else 'default'


def default_subject(theme, date=''):
    """The subject a newsletter of this theme starts with when it's sent."""
    template = THEME_SUBJECTS.get(theme_key(theme), THEME_SUBJECTS['default'])
    date = date.strip()
    if date:
        return template.replace('{date}', date)
    return re.sub(r'\W*\{date\}', '', template).strip()


def set_theme(name):
    global THEME, DARK_THEME, THEME_NAME
    key = theme_key(name)
    THEME = {**NEUTRALS, **PALETTES[key]}
    DARK_THEME = {**NEUTRALS_DARK, **PALETTES_DARK[key]}
    THEME_NAME = key


STYLES = {
    # text faces
    'px': FONT_BODY,
    'dp': FONT_DISP,
    # layout shell
    'wrap':      "background-color:{page};",
    'wrap-cell': "padding:0;",
    'card':      "width:100%;max-width:640px;background-color:{page};",
    # header
    'burst': "padding:24px 28px 0;",
    'burst-img': "display:block;width:100%;max-width:584px;height:auto;border:0;border-radius:22px;",
    'header':    "padding:28px 28px 30px;",
    # The wordmark is in the header image, so the subtitle is the issue's title.
    'subtitle':  "font-size:34px;line-height:1.15;font-weight:600;letter-spacing:-0.4px;color:{ink};",
    'dateline':  "font-size:15px;line-height:1.4;color:{muted};padding-top:8px;",
    'header-rule': "font-size:0;line-height:0;border-bottom:1px solid {hairline};",
    # body + paragraphs
    'body':    "padding:32px 28px 8px;",
    'para':    "margin:0 0 18px;font-size:17px;line-height:1.6;color:{text};",
    'closing': "margin:28px 0 2px;font-size:17px;line-height:1.6;color:{text};",
    'signoff': "margin:0 0 44px;font-size:17px;line-height:1.6;font-weight:600;color:{ink};",
    'link':    "color:{deep};text-decoration:underline;",
    # `code`. Sized to the text around it, with its own colors so it reads on
    # panels and buttons too. Short code stays on one line.
    'code':    "font-family:ui-monospace, 'SF Mono', Menlo, Consolas, monospace;font-size:0.88em;font-style:normal;letter-spacing:0;color:{text};background-color:{hairline};border-radius:5px;padding:2px 5px;",
    'code-short': "white-space:nowrap;",
    'list':    "margin:0 0 18px;padding-left:22px;font-size:17px;line-height:1.6;color:{text};",
    # A list inside a list item, and a paragraph after it in the same item.
    'list-nested': "margin:6px 0 0;padding-left:22px;font-size:17px;line-height:1.6;color:{text};",
    'list-more': "margin:10px 0 0;font-size:17px;line-height:1.6;color:{text};",
    # The [ps] after the sign-off; its last paragraph's margin plus this
    # matches the space under a sign-off with no P.S.
    'ps':      "padding-bottom:26px;",
    # a link on its own line
    'button':      "margin:4px 0 26px;",
    'button-cell': "border-radius:999px;background-color:{accent};",
    # White written as #fff, not a token, so dark mode keeps it white on the blue.
    'button-link': "display:inline-block;padding:12px 22px;font-size:17px;font-weight:600;line-height:1.2;color:#fff;text-decoration:none;border-radius:999px;",
    # > quote, with an optional — attribution
    'quote':      "margin:8px 0 26px;",
    'quote-bar':  "border-left:3px solid {accent};padding:2px 0 2px 20px;",
    'quote-text': "font-size:20px;line-height:1.45;font-style:italic;letter-spacing:-0.2px;color:{ink};",
    'quote-cite': "font-size:14px;line-height:1.4;color:{muted};padding-top:10px;",
    # footnotes, collected at the end of the body
    'footnotes':  "margin:34px 0 8px;border-top:1px solid {hairline};padding-top:18px;",
    'footnote':   "margin:0 0 6px;font-size:13px;line-height:1.5;color:{muted};",
    # section header
    'section':       "margin:40px 0 16px;",
    'section-cell':  "border-top:1px solid {hairline};padding-top:30px;",
    'section-title': "margin:0;font-size:24px;line-height:1.25;font-weight:600;letter-spacing:-0.3px;color:{ink};",
    # A section's line and spacing, without the heading.
    'break':         "margin:40px 0 30px;",
    'break-cell':    "border-top:1px solid {hairline};font-size:0;line-height:0;",
    # panels that hold numbers ([price], [stats], [data])
    'panel':        "margin:6px 0 26px;background-color:{tint};border-radius:18px;",
    'panel-pad':    "padding:22px 24px;",
    # One flat color, no rules between the columns.
    'panel-divide': "",
    # price callout
    'price-label': "font-size:15px;font-weight:600;color:{ink};",
    'price-badge': "font-size:14px;font-weight:600;color:{warn};",
    'price-when':  "font-size:13px;color:{muted};padding-bottom:4px;",
    'price-old':   "font-size:24px;font-weight:500;color:{muted};text-decoration:line-through;line-height:1;",
    'price-arrow': "font-size:20px;color:{muted};",
    'price-new':   "font-size:34px;font-weight:600;color:{ink};line-height:1;",
    # storage bar: how full the server is
    'storage-used':  "font-size:34px;font-weight:600;color:{ink};line-height:1;",
    'storage-of':    "font-size:20px;font-weight:500;color:{muted};line-height:1;",
    'storage-label': "font-size:15px;font-weight:600;color:{ink};white-space:nowrap;",
    'storage-note':  "font-size:14px;line-height:1.35;color:{muted};padding-left:16px;",
    'storage-fill':  "height:12px;background-color:{accent};font-size:0;line-height:0;",
    'storage-track': "height:12px;background-color:{light};font-size:0;line-height:0;",
    'storage-full':  "font-size:15px;font-weight:600;color:{ink};padding-top:10px;",
    'storage-free':  "font-size:14px;color:{muted};padding-top:10px;",
    # outlined row lists ([pay], [status])
    'rows':            "margin:6px 0 26px;border:1px solid {outline};border-radius:16px;overflow:hidden;",
    'rows-row':        "border-bottom:1px solid {outline};",
    'rows-row-pref':   "background-color:{tint};",
    'rows-label': "padding:16px 0 16px 20px;font-size:15px;font-weight:600;color:{ink};",
    'rows-detail':     "padding:16px 20px 16px 0;color:{text};font-size:15px;line-height:1.5;",
    'rows-link':       "color:{deep};font-weight:600;text-decoration:none;",
    'rows-strong':     "color:{deep};font-weight:600;",
    'rows-note':       "font-size:13px;line-height:1.45;color:{muted};padding-top:2px;",
    'status-up':       "color:{up};",
    'status-warn':     "color:{warn};",
    'status-caution':  "color:{caution};",
    # [awards]: one tinted row per award, the emoji in its own column
    'awards':       "margin:6px 0 26px;",
    'award':        "background-color:{tint};border-radius:16px;",
    'award-gap':    "height:8px;font-size:0;line-height:0;",
    'award-icon':   "padding:17px 0 17px 20px;vertical-align:middle;font-size:26px;line-height:1.2;",
    'award-text':   "padding:18px 22px 18px 14px;",
    'award-text-solo': "padding:18px 22px;",
    'award-name':   "font-size:17px;line-height:1.35;font-weight:600;color:{ink};",
    'award-winner': "font-size:15px;line-height:1.4;font-weight:500;color:{text};padding-top:1px;",
    'award-detail': "font-size:15px;line-height:1.5;color:{muted};padding-top:6px;",
    # note aside
    'note':      "margin:6px 0 22px;background-color:{aside};border-radius:12px;",
    'note-text': "padding:16px 20px;font-size:15px;line-height:1.55;color:{muted};",
    # stat columns
    'stat-num':       "font-size:44px;font-weight:600;letter-spacing:-0.8px;color:{ink};line-height:1;",
    'stat-label':     "font-size:15px;font-weight:600;color:{ink};padding-top:10px;",
    'stat-sub':       "font-size:13px;line-height:1.4;color:{muted};padding-top:2px;",
    # data strip
    'data-num':   "font-size:34px;font-weight:600;letter-spacing:-0.6px;color:{ink};line-height:1.1;",
    'data-label': "font-size:15px;line-height:1.4;color:{text};padding-top:6px;",
    # The change line ("up 56% from 2025") is plain gray, not a green badge.
    'data-delta': "font-size:15px;line-height:1.4;color:{muted};",
    # image (block figure + optional caption)
    'figure':  "margin:6px 0 26px;",
    'img':     "display:block;width:100%;max-width:584px;height:auto;border:0;border-radius:12px;",
    'dark-only': "display:none;max-height:0;overflow:hidden;mso-hide:all;",
    'caption': "font-size:14px;line-height:1.45;color:{muted};padding-top:10px;",
    # footer
    'footer':       "padding:0 28px 34px;",
    'footer-inner': "border-top:1px solid {hairline};",
    'footer-links': "font-size:14px;line-height:2;",
    'footer-link':  "color:{deep};font-weight:500;text-decoration:none;padding-right:18px;white-space:nowrap;",
    'footer-copy':  "font-size:13px;line-height:1.5;color:{muted};padding-top:8px;",
}

def S(*keys):
    """Concatenate the named style declarations into one inline style string."""
    return ''.join(STYLES[k] for k in keys).format_map(THEME)


def TBL(extra=''):
    """Opening <table> tag — email tables always need border-collapse inline."""
    return f'border-collapse:collapse;{extra}'


# ---------------------------------------------------------------------------
# Inline markdown: **bold**, _italic_/*italic*, `code`, [text](url). Raw HTML
# and entities (e.g. &nbsp;) pass through untouched, except that HTML inside
# `code` is shown as typed. Links and bold can take a context-specific style
# (body vs. payment row).
# ---------------------------------------------------------------------------
# Footnotes for the newsletter being built: name -> number, in the order the
# references appear, and name -> text from the [^name]: lines.
FOOTNOTE_NUMBERS = {}
FOOTNOTE_TEXTS = {}


def footnote_ref(match):
    number = FOOTNOTE_NUMBERS.setdefault(match.group(1), len(FOOTNOTE_NUMBERS) + 1)
    return f'<sup style="vertical-align:super;font-size:0.75em;line-height:0;">{number}</sup>'


# {{Placeholders}} are numbers and copy still to be filled in. The preview
# shows them in red at their finished size, without the braces; these
# private-use characters mark where each one starts and ends until the page is
# built. An exported newsletter keeps the braces, and send_newsletter.py won't
# send it to everyone while there are any.
PLACEHOLDER = re.compile(r'\{\{(?=[^{}|\n]*[^{}|\s])([^{}|\n]+)\}\}')
PLACEHOLDER_START, PLACEHOLDER_END = '\ue002', '\ue003'
# Preview only, so it can rely on WebKit for the light and dark colors.
PLACEHOLDER_STYLE = 'color:light-dark(#D70015, #FF5F57);'


def mark_placeholders(src):
    return PLACEHOLDER.sub(rf'{PLACEHOLDER_START}\1{PLACEHOLDER_END}', src)


def without_marks(text):
    return text.replace(PLACEHOLDER_START, '').replace(PLACEHOLDER_END, '')


def show_placeholders(page):
    # Inside a tag (an image's description), there's nothing to color.
    page = re.sub(r'<[^>]*>', lambda m: without_marks(m.group(0)), page)
    return (page.replace(PLACEHOLDER_START, f'<span style="{PLACEHOLDER_STYLE}">')
                .replace(PLACEHOLDER_END, '</span>'))


def find_placeholders(page):
    """The {{placeholders}} in a finished (not preview) newsletter, unfinished
    ones like {{12} included. Braces in `code` are meant to be there."""
    page = re.sub(r'<(style|code)\b.*?</\1>', '', page, flags=re.S)
    # An image's dark copy repeats its light copy's description; count it once.
    page = re.sub(r'<div class="dark-only".*?</div>', '', page, flags=re.S)
    return [html.unescape(re.sub(r'<[^>]+>', '', found))
            for found in re.findall(r'\{\{.*?\}\}|\{\{|\}\}', page)]


def code_span(code):
    code = code.replace(PLACEHOLDER_START, '{{').replace(PLACEHOLDER_END, '}}')
    # Entities still work, since &#124; is how a block's text gets a literal pipe.
    shown = re.sub(r'&(?!#?\w+;)', '&amp;', code).replace('<', '&lt;').replace('>', '&gt;')
    # Longer code has to be able to wrap on a phone.
    short = len(html.unescape(shown)) <= 24
    return f'<code style="{S("code", "code-short") if short else S("code")}">{shown}</code>'


def inline(text, link_style=None, strong_style="font-weight:600;"):
    ls = link_style if link_style is not None else S('link')
    # Code comes out first and goes back last, so nothing below changes it.
    # Private-use characters hold its place.
    codes = []

    def hold_code(match):
        codes.append(code_span(match.group(1)))
        return f'\ue000{len(codes) - 1}\ue001'

    text = re.sub(r'`([^`]+)`', hold_code, text)
    text = re.sub(r'\[\^([^\]\s]+)\]', footnote_ref, text)
    text = re.sub(r'\[([^\]]+)\]\(([^)]+)\)',
                  lambda m: f'<a href="{m.group(2)}" target="_blank" rel="noopener noreferrer" style="{ls}">{m.group(1)}</a>', text)
    text = re.sub(r'\*\*([^*]+)\*\*',
                  lambda m: f'<strong style="{strong_style}">{m.group(1)}</strong>', text)
    # Thin spaces inside the <s> carry the line a little past each end of the
    # word, so it reads as crossed out. Ordinary spaces there would collapse.
    text = re.sub(r'~~\s*([^~]+?)\s*~~',
                  r'<s style="text-decoration:line-through;">&thinsp;\1&thinsp;</s>', text)
    text = re.sub(r'(?<!\*)\*([^*]+)\*(?!\*)', r'<em>\1</em>', text)
    text = re.sub(r'(?<!\w)_([^_]+)_(?!\w)', r'<em>\1</em>', text)
    # Inline-style bare <sup>/<sub> so they render consistently and don't
    # expand the line height (keeps list/footnote spacing even).
    text = text.replace('<sup>', '<sup style="vertical-align:super;font-size:0.75em;line-height:0;">')
    text = text.replace('<sub>', '<sub style="vertical-align:sub;font-size:0.75em;line-height:0;">')
    return re.sub('\ue000(\\d+)\ue001', lambda m: codes[int(m.group(1))], text)


def nbsp(text):
    """Glue a short label so it never wraps (e.g. 'Apple Cash')."""
    return html.escape(text).replace(' ', '&nbsp;')


# ---------------------------------------------------------------------------
# Component renderers. Each returns finished, fully-inlined HTML.
# ---------------------------------------------------------------------------
def header_name(theme=None, dark=False):
    """The header image. One image serves every theme in light and dark mode
    (its field is dark either way); headers/render_header.sh draws it."""
    return 'hyperdrive-header.png'


def header_image(theme, dark=False, folder=None):
    """Where the header image is, relative to `folder` (this
    script's folder when None), so each newsletter in its own folder still finds it.
    The finished email links a copy next to it instead (see copy_headers): Safari
    only lets a local file read its own folder, and sending the email then needs
    nothing outside the newsletter's folder."""
    if LOCAL_HEADERS:
        return header_name(theme, dark)
    path = HEADERS / header_name(theme, dark)
    return Path(os.path.relpath(path, Path(folder or HEADERS.parent).resolve())).as_posix()


def copy_headers(folder):
    """Saves the header image in `folder`, for the finished email."""
    source, target = HEADERS / header_name(), Path(folder) / header_name()
    if source.exists() and (not target.exists() or target.read_bytes() != source.read_bytes()):
        shutil.copy2(source, target)


def render_burst():
    """The jump to lightspeed across the top, with the wordmark: an image, since
    no mail app can draw it in HTML. The same image works in light and dark mode;
    its corners are rounded here so the page color shows through either way."""
    return f'<img src="{header_image(THEME_NAME, folder=FOLDER)}" width="584" alt="Hyperdrive" style="{S('burst-img')}">'


def render_section(title):
    return f'''              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL(S('section'))}">
                <tbody><tr>
                  <td style="{S('section-cell')}">
                    <h2 style="{S('px','section-title')}">{inline(title)}</h2>
                  </td>
                </tr>
              </tbody></table>'''


def render_break():
    return f'''              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL(S('break'))}">
                <tbody><tr>
                  <td style="{S('break-cell')}">&nbsp;</td>
                </tr>
              </tbody></table>'''


def render_paragraph(text):
    return f'              <p style="{S("px","para")}">{inline(text)}</p>'


def render_price(args, lines):
    label, badge = [p.strip() for p in args.split('|', 1)]
    old_when, old_amt = [p.strip() for p in lines[0].split('|', 1)]
    new_when, new_amt = [p.strip() for p in lines[1].split('|', 1)]
    return f'''              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL(S('panel'))}">
                <tbody><tr>
                  <td style="{S('panel-pad')}">
                    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL()}">
                      <tbody><tr>
                        <td style="{S('px','price-label')}">{inline(label)}</td>
                        <td align="right" style="{S('px','price-badge')}">{inline(badge)}</td>
                      </tr>
                      <tr>
                        <td colspan="2" style="padding-top:18px;">
                          <table role="presentation" cellpadding="0" cellspacing="0" style="{TBL()}">
                            <tbody><tr>
                              <td valign="bottom" style="padding-right:4px;">
                                <div style="{S('px','price-when')}">{inline(old_when)}</div>
                                <div style="{S('dp','price-old')}">{inline(old_amt)}</div>
                              </td>
                              <td valign="bottom" style="padding:0 16px 2px;"><span style="{S('px','price-arrow')}">→</span></td>
                              <td valign="bottom">
                                <div style="{S('px','price-when')}">{inline(new_when)}</div>
                                <div style="{S('dp','price-new')}">{inline(new_amt)}</div>
                              </td>
                            </tr>
                          </tbody></table>
                        </td>
                      </tr>
                    </tbody></table>
                  </td>
                </tr>
              </tbody></table>'''


# Sizes the storage block understands, so used and capacity can be in different units.
STORAGE_UNITS = {'KB': 1e-9, 'MB': 1e-6, 'GB': 1e-3, 'TB': 1, 'PB': 1e3}


def storage_amount(text):
    """'38.6 TB' (or '38.6&nbsp;TB') as a number of TB and its unit."""
    amount = without_marks(text).replace('{{', '').replace('}}', '')
    match = re.fullmatch(r'([\d,.]+)(?:\s|&nbsp;)*([KMGTP]B)?', amount.strip(), re.I)
    if not match:
        raise ValueError(f'[storage] couldn\'t read "{text}". Write sizes like 38.6 TB.')
    unit = (match.group(2) or 'TB').upper()
    return float(match.group(1).replace(',', '')) * STORAGE_UNITS[unit], unit


def render_storage(args, lines):
    """A bar of how full the server is, from a used | capacity line."""
    label, note = ([p.strip() for p in args.split('|', 1)] + [''])[:2]
    parts = [p.strip() for p in (lines[0] if lines else '').split('|')]
    if len(parts) < 2:
        raise ValueError('[storage] needs a line with used | capacity, like 38.6 TB | 40 TB.')
    used, _ = storage_amount(parts[0])
    capacity, unit = storage_amount(parts[1])
    if capacity <= 0:
        raise ValueError('[storage] capacity has to be more than 0.')
    # Rounded down, so it never says 100% while there's still room.
    percent = max(0, min(100, math.floor(used / capacity * 100)))
    free = max(0.0, capacity - used) / STORAGE_UNITS[unit]
    # 50 GB left reads better than 0 TB left.
    units = list(STORAGE_UNITS)
    while 0 < free < 0.05 and units.index(unit) > 0:
        unit = units[units.index(unit) - 1]
        free *= 1000
    free_text = f'{free:,.1f}'.removesuffix('.0') + f'&nbsp;{unit} free'

    cells = []
    if percent > 0:
        radius = '6px' if percent == 100 else '6px 0 0 6px'
        cells.append(f'<td width="{percent}%" style="{S("storage-fill")}border-radius:{radius};">&nbsp;</td>')
    if percent < 100:
        radius = '6px' if percent == 0 else '0 6px 6px 0'
        cells.append(f'<td style="{S("storage-track")}border-radius:{radius};">&nbsp;</td>')
    bar = ''.join(cells)
    note_td = f'<td align="right" style="{S("px","storage-note")}">{inline(note)}</td>' if note else ''
    return f'''              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL(S('panel'))}">
                <tbody><tr>
                  <td style="{S('panel-pad')}">
                    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL()}">
                      <tbody><tr>
                        <td valign="top" style="{S('px','storage-label')}">{inline(label)}</td>{note_td}
                      </tr>
                      <tr>
                        <td colspan="2" style="padding-top:18px;">
                          <span style="{S('dp','storage-used')}">{inline(parts[0])}</span><span style="{S('dp','storage-of')}">&nbsp; of {inline(parts[1])}</span>
                        </td>
                      </tr>
                      <tr>
                        <td colspan="2" style="padding-top:16px;">
                          <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL()}">
                            <tbody><tr>{bar}</tr></tbody>
                          </table>
                        </td>
                      </tr>
                      <tr>
                        <td style="{S('px','storage-full')}">{percent}% full</td>
                        <td align="right" style="{S('px','storage-free')}">{free_text}</td>
                      </tr>
                    </tbody></table>
                  </td>
                </tr>
              </tbody></table>'''


def render_rows(rows, label_width=120):
    """An outlined list of label | detail rows; highlighted rows get the theme tint."""
    html_rows = []
    for i, (label, detail_html, highlight) in enumerate(rows):
        last = i == len(rows) - 1
        td_style = ('' if last else S('rows-row')) + (S('rows-row-pref') if highlight else '')
        td_attr = f' style="{td_style}"' if td_style else ''
        html_rows.append(f'''                <tr>
                  <td{td_attr}>
                    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL()}">
                      <tbody><tr>
                        <td width="{label_width}" valign="top" style="{S('px','rows-label')}">{nbsp(label)}</td>
                        <td valign="top" style="{S('px','rows-detail')}">{detail_html}</td>
                      </tr>
                    </tbody></table>
                  </td>
                </tr>''')
    inner = '\n'.join(html_rows)
    return f'''              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL(S('rows'))}">
                <tbody>{inner.lstrip()}
              </tbody></table>'''


def render_pay(args, lines):
    rows = []
    for line in lines:
        parts = [p.strip() for p in line.split('|')]
        pref = len(parts) > 2 and parts[2].lower() in ('pref', 'preferred')
        detail = inline(parts[1], link_style=S('rows-link'), strong_style=S('rows-strong'))
        rows.append((parts[0], detail, pref))
    return render_rows(rows)


# Words [status] recognizes, and the dot each gets. Anything else shows as written.
STATUS_STATES = {
    'up': 'up', 'online': 'up', 'working': 'up', 'back': 'up', 'fixed': 'up', 'restored': 'up', 'ok': 'up',
    'down': 'warn', 'offline': 'warn', 'out': 'warn', 'broken': 'warn',
    'slow': 'caution', 'degraded': 'caution', 'partial': 'caution', 'limited': 'caution', 'maintenance': 'caution',
}


def render_status(args, lines):
    """What's working during an outage: service | state | optional note. Uses
    [pay]'s row list, with a colored dot before states it recognizes."""
    rows = []
    for line in lines:
        parts = [p.strip() for p in line.split('|')]
        state = parts[1] if len(parts) > 1 else ''
        tone = STATUS_STATES.get(state.lower())
        dot = f'<span style="{S("status-" + tone)}">●</span>&nbsp;' if tone else ''
        shown = state[:1].upper() + state[1:] if tone else state
        detail = f'{dot}{inline(shown, link_style=S("rows-link"), strong_style=S("rows-strong"))}'
        if len(parts) > 2 and parts[2]:
            detail += f'<div style="{S("px","rows-note")}">{inline(parts[2])}</div>'
        rows.append((parts[0], detail, False))
    # Service names ("Remote streaming") run longer than payment methods.
    return render_rows(rows, label_width=160)


def render_note(args, lines):
    text = inline(' '.join(l.strip() for l in lines))
    return f'''              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL(S('note'))}">
                <tbody><tr><td style="{S('px','note-text')}">{text}</td></tr>
              </tbody></table>'''


def render_awards(args, lines):
    """Awards, each in its own tinted row: the emoji in a column of its own,
    then the award, who won it and why. Lines are emoji | award | winner |
    detail; any part can be left empty, and the detail can hold a | of its own."""
    rows = []
    for line in lines:
        emoji, award, winner, detail = ([part.strip() for part in line.split('|', 3)] + [''] * 4)[:4]
        # Bold in the detail (usually the number) is in the headline color.
        strong = f"font-weight:600;color:{THEME['ink']};"
        text = ''.join([
            f'<div style="{S("px","award-name")}">{inline(award)}</div>' if award else '',
            f'<div style="{S("px","award-winner")}">{inline(winner, strong_style=strong)}</div>' if winner else '',
            f'<div style="{S("px","award-detail")}">{inline(detail, strong_style=strong)}</div>' if detail else '',
        ])
        icon = f'<td width="46" valign="middle" style="{S("award-icon")}">{emoji}</td>' if emoji else ''
        pad = S('award-text') if emoji else S('award-text-solo')
        rows.append(f'''                <tr><td>
                  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL(S('award'))}">
                    <tbody><tr>{icon}<td valign="top" style="{pad}">{text}</td></tr></tbody>
                  </table>
                </td></tr>''')
    gap = f'\n                <tr><td style="{S("award-gap")}">&nbsp;</td></tr>\n'
    return f'''              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL(S('awards'))}">
                <tbody>
{gap.join(rows)}
              </tbody></table>'''


# Panels of big numbers ([stats], [data]) rearrange to fit the window: a row
# of four goes two by two when the row won't fit, and any row goes down to one
# column when it won't fit side by side. A number can't wrap, so where that
# happens depends on the numbers, and each panel gets its own breakpoints,
# worked out from an estimate of how wide its numbers and words are. These are
# the one set of rules that can't be inline: they need media queries. Mail apps
# that ignore <style> (desktop Outlook) are wide anyway and keep the row.
PANELS, PANEL_RULES = [], []   # this newsletter's panels and their media queries; render() empties both
CARD_WIDTH = 640   # the card's max-width
PAGE_GUTTER = 56   # the body's padding, left and right
CELL_PADDING = 48  # each column's panel-pad, left and right

# Character widths in ems: the wider of SF Pro and Helvetica (the fallback),
# measured in WebKit. Estimates err a little wide, so a panel rearranges a
# touch early rather than overflowing the window.
GLYPH_EMS = {'0': 0.64, '1': 0.56, '2': 0.59, '3': 0.62, '4': 0.63, '5': 0.61, '6': 0.64, '7': 0.56, '8': 0.63,
             '9': 0.64, ',': 0.28, '.': 0.28, ':': 0.28, "'": 0.24, '%': 0.89, '+': 0.63, '$': 0.63, '#': 0.63,
             '{': 0.39, '}': 0.39, '(': 0.36, ')': 0.36, '-': 0.44, '/': 0.29, ' ': 0.28,
             **dict.fromkeys('fijlrt', 0.32), **dict.fromkeys('mw', 0.84), **dict.fromkeys('IJ', 0.3),
             **dict.fromkeys('MW', 0.95)}


def glyph_em(ch):
    return GLYPH_EMS.get(ch, 0.68 if ch.isupper() else 0.54 if ch.islower() else 0.64)


def unbreakable_width(fragment, style):
    """About how wide, in px, the longest run of `fragment` that can't wrap is
    when set in STYLES[style]. A no-break space keeps words in one run."""
    size = int(re.search(r'font-size:(\d+)px', STYLES[style]).group(1))
    text = without_marks(html.unescape(re.sub(r'<[^>]+>', '', fragment)))
    return max((sum(map(glyph_em, word)) for word in text.split(' ')), default=0) * size * 1.04


def panel_rule(needs, css):
    """Applies `css` in windows narrower than `needs` px. A layout that needs
    more than the card's full width never fits, so then it applies at any width."""
    needs = round(needs)
    query = 'only screen' if needs > CARD_WIDTH else f'only screen and (max-width: {needs - 1}px)'
    PANEL_RULES.append(f'    @media {query} {{\n      {css}\n    }}')


def panel_styles():
    return '\n  <style>\n' + '\n'.join(PANEL_RULES) + '\n  </style>' if PANEL_RULES else ''


def render_columns(cells):
    """Side-by-side columns inside a tinted panel. `cells` are (html, width)
    pairs, width being the widest thing in the cell that can't wrap. Four or
    six columns are built as pairs, so they can go two by two."""
    PANELS.append(f'panel{len(PANELS) + 1}')
    name, n = PANELS[-1], len(cells)
    widths = [width + CELL_PADDING for _, width in cells]

    def td(content, percent, first):
        classes = f'{name}-col' if first else f'{name}-col {name}-col2'
        return f'''                  <td width="{percent}%" valign="top" class="{classes}" style="{S('panel-pad')}">
{content}
                  </td>'''

    if n >= 4 and n % 2 == 0:
        pairs = []
        for j in range(0, n, 2):
            classes = f'{name}-pair' if j == 0 else f'{name}-pair {name}-pair2'
            pairs.append(f'''                  <td width="{100 // (n // 2)}%" valign="top" class="{classes}" style="padding:0;">
                <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL()}">
                <tbody><tr>
{td(cells[j][0], 50, True)}
{td(cells[j + 1][0], 50, False)}
                </tr></tbody></table>
                  </td>''')
        inner = '\n'.join(pairs)
        panel_rule(PAGE_GUTTER + sum(widths),
                   f'td.{name}-pair {{ display: block !important; width: auto !important; }}\n'
                   f'      td.{name}-pair2 td.{name}-col {{ padding-top: 0 !important; }}')
        panel_rule(PAGE_GUTTER + max(widths[j] + widths[j + 1] for j in range(0, n, 2)),
                   f'td.{name}-col {{ display: block !important; width: auto !important; }}\n'
                   f'      td.{name}-col2 {{ padding-top: 0 !important; }}')
    else:
        inner = '\n'.join(td(content, 100 // n, i == 0) for i, (content, _) in enumerate(cells))
        if n > 1:
            panel_rule(PAGE_GUTTER + sum(widths),
                       f'td.{name}-col {{ display: block !important; width: auto !important; }}\n'
                       f'      td.{name}-col2 {{ padding-top: 0 !important; }}')
    return f'''              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL(S('panel'))}">
                <tbody><tr>
{inner}
                </tr>
              </tbody></table>'''


def render_stats(args, lines):
    cells = []
    for line in lines:
        num, label, sub = [p.strip() for p in line.split('|', 2)]
        num, label, sub = inline(num), inline(label), inline(sub)
        cells.append((f'''                    <div style="{S('dp','stat-num')}">{num}</div>
                    <div style="{S('px','stat-label')}">{label}</div>
                    <div style="{S('px','stat-sub')}">{sub}</div>''',
                      max(unbreakable_width(num, 'stat-num'), unbreakable_width(label, 'stat-label'),
                          unbreakable_width(sub, 'stat-sub'))))
    return render_columns(cells)


def render_data(args, lines):
    cells = []
    for line in lines:
        parts = [p.strip() for p in line.split('|')]
        num, label = parts[0], parts[1]
        delta = parts[2] if len(parts) > 2 and parts[2] else ''
        num, label, delta = inline(num), inline(label), inline(delta)
        delta_div = f'\n                    <div style="{S("px","data-delta")}">{delta}</div>' if delta else ''
        cells.append((f'''                    <div style="{S('dp','data-num')}">{num}</div>
                    <div style="{S('px','data-label')}">{label}</div>{delta_div}''',
                      max(unbreakable_width(num, 'data-num'), unbreakable_width(label, 'data-label'),
                          unbreakable_width(delta, 'data-delta'))))
    return render_columns(cells)


def light_version(src):
    """The light-mode copy of an image, if there's one beside it (chart.png has
    chart-light.png), else None. Hyperdrive's charts come in both."""
    if FOLDER is None or re.match(r'^[a-z]+:', src):
        return None
    path = Path(src)
    light = path.with_name(f'{path.stem}-light{path.suffix}')
    return light.as_posix() if (Path(FOLDER) / light).is_file() else None


def render_img(arg):
    parts = [p.strip() for p in arg.split('|')]
    src = parts[0]
    caption = parts[1] if len(parts) > 1 and parts[1] else ''
    # An optional third column describes the image for screen readers, for
    # pictures like charts whose caption doesn't say what's in them.
    alt = parts[2] if len(parts) > 2 and parts[2] else caption or 'image'
    caption_div = (f'\n                    <div style="{S("px","caption")}">{inline(caption)}</div>'
                   if caption else '')
    alt = html.escape(alt, quote=True)
    image = f'<img src="{src}" alt="{alt}" style="{S("img")}">'
    light = light_version(src)
    if light:
        # Light shows unless the mail app follows the dark-mode rules in the
        # head (see add_dark_mode), the same as the rest of the design. The dark
        # one is hidden on a wrapper because Outlook ignores that on an <img>,
        # and squeezed to nothing for Gmail's mobile site, which ignores
        # display:none.
        image = (f'<div class="light-only"><img src="{light}" alt="{alt}" style="{S("img")}"></div>\n'
                 f'                    <div class="dark-only" style="{S("dark-only")}">{image}</div>')
    return f'''              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL(S('figure'))}">
                <tbody><tr><td>
                    {image}{caption_div}
                </td></tr>
              </tbody></table>'''


def render_list(items, ordered=False, nested=False):
    """items are strings, or {'text', 'children', 'ordered', 'more'} for an item
    with a list inside it (children, numbered if ordered) and more paragraphs
    after that list."""
    tag = 'ol' if ordered else 'ul'
    pad = '    ' if nested else ''
    lis = []
    for it in items:
        if isinstance(it, str):
            it = {'text': it, 'children': [], 'ordered': False, 'more': []}
        inner = inline(it['text'])
        if it['children']:
            inner += '\n' + render_list(it['children'], it['ordered'], nested=True)
        inner += ''.join(f'<p style="{S("px","list-more")}">{inline(more)}</p>' for more in it['more'])
        lis.append(f'{pad}                <li style="margin:0 0 6px;">{inner}</li>')
    style = S('px', 'list-nested' if nested else 'list')
    return f'''{pad}              <{tag} style="{style}">
{chr(10).join(lis)}
{pad}              </{tag}>'''


def render_button(label, url):
    """A link on a line by itself: a pill-shaped button in the theme's color."""
    return f'''              <table role="presentation" cellpadding="0" cellspacing="0" style="{TBL(S('button'))}">
                <tbody><tr><td style="{S('button-cell')}"><a href="{url}" target="_blank" rel="noopener noreferrer" style="{S('px','button-link')}">{inline(label)}</a></td></tr>
              </tbody></table>'''


def render_quote(lines):
    """> lines: a pull quote; a last line starting with a dash is the attribution."""
    cite = ''
    if len(lines) > 1 and re.match(r'^(—|–|--?)\s*', lines[-1]):
        cite = re.sub(r'^(—|–|--?)\s*', '', lines[-1])
        lines = lines[:-1]
    text = inline(' '.join(lines).strip())
    cite_html = f'\n                    <div style="{S("px","quote-cite")}">— {inline(cite)}</div>' if cite else ''
    return f'''              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL(S('quote'))}">
                <tbody><tr><td style="{S('quote-bar')}">
                    <div style="{S('px','quote-text')}">{text}</div>{cite_html}
                </td></tr>
              </tbody></table>'''


def render_footnotes(numbers, texts):
    items = []
    for name, number in sorted(numbers.items(), key=lambda item: item[1]):
        items.append(f'''                <p style="{S('px','footnote')}"><sup style="vertical-align:super;font-size:0.75em;line-height:0;">{number}</sup>&nbsp;{inline(texts.get(name, ''))}</p>''')
    inner = '\n'.join(items)
    return f'''              <div style="{S('footnotes')}">
{inner}
              </div>'''


BLOCKS = {
    'price': render_price,
    'storage': render_storage,
    'pay': render_pay,
    'note': render_note,
    'stats': render_stats,
    'data': render_data,
    'status': render_status,
    'awards': render_awards,
}

# What the preview app's Insert Block menu offers for each block: a menu
# title, an SF Symbol, a filled-in example, and the part of it to change first.
BLOCK_EXAMPLES = {
    'note': ('Note', 'text.bubble', '[note]\nA quiet aside.\n[/note]', 'A quiet aside.'),
    'price': ('Price Change', 'tag',
              '[price] What changed | ▲ +0% since Month\nBefore | $0\nNow | $0\n[/price]', 'What changed'),
    'pay': ('Payment Options', 'creditcard',
            '[pay]\nApple Cash | **Preferred** | pref\nVenmo | [@handle](https://venmo.com/u/handle)\n[/pay]', 'Apple Cash'),
    'stats': ('Big Numbers', 'chart.bar',
              '[stats]\n10 | movies | per 30-day rolling window\n5 | TV seasons | per 30-day rolling window\n[/stats]', '10'),
    'storage': ('Storage', 'internaldrive',
                '[storage] Library storage | Adding about 2 TB a month\n38.6 TB | 40 TB\n[/storage]', '38.6 TB'),
    'data': ('Library Numbers', 'books.vertical',
             '[data]\n0 | movies | +0 since Month\n0 | episodes | +0 since Month\n[/data]', '0'),
    'status': ('Service Status', 'circle.dotted.circle',
               '[status]\nPlex | down\nSeerr | down\nBack online | When you expect it\n[/status]', 'When you expect it'),
    'awards': ('Awards', 'medal',
               '[awards]\n🏆 | Award name | Who won it | What they did, with the **number** in bold.\n[/awards]', 'Award name'),
}

# What a blank newsletter of each type starts with in the preview app: the
# parts every issue of that type has had, so none get forgotten. The app
# fills these in only while the body is empty (or still an untouched template).
TEMPLATES = {
    'default': {
        'subtitle': 'Recent updates to your favorite Plex server',
        'closing': 'Happy streaming!',
        'body': """Hi all!

What's new since last time.

## First update

## Popular on Hyperdrive

Here's what everyone watched most this month:

[img] top_three_movies.png

Movies: _First_, _Second_, and _Third_

[img] top_three_shows.png

TV Shows: _First_, _Second_, and _Third_
""",
    },
    'outage': {
        'subtitle': 'Hyperdrive is offline',
        'closing': 'Thanks for your patience!',
        'body': """Hi everyone,

What happened, and what it means for streaming.

[status]
Plex | down
Seerr | down
Back online | When you expect it
[/status]

I'll let you know as soon as everything is back.
""",
    },
    'resolved': {
        'subtitle': 'Hyperdrive is back online',
        'closing': 'Happy streaming!',
        'body': """Good news! Hyperdrive is back online.

> A Star Wars quote for the occasion.
> — Who said it, which movie

What was fixed, and anything to know now that it's back.

[status]
Plex | up
Seerr | up
[/status]

If anything still seems off, let me know.
""",
    },
}

# Not blocks, but offered in the same menu.
MORE_EXAMPLES = {
    'button': ('Button', 'capsule', '[Read more](https://)', 'Read more'),
    # Nothing to fill in; the cursor goes to the line after it.
    'break': ('Section Break', 'minus', '---', ''),
    # Collected from wherever it's written and put after the sign-off.
    'ps': ('P.S.', 'text.append', '[ps]\n**P.S.** Something to add after the sign-off.\n[/ps]',
           'Something to add after the sign-off.'),
}


# ---------------------------------------------------------------------------
# Parse the source file into front matter + a list of rendered body fragments.
# ---------------------------------------------------------------------------
def parse_meta(src):
    meta = {}
    body = src
    m = re.match(r'^---\s*\n(.*?)\n---\s*\n', src, re.S)
    if m:
        for line in m.group(1).splitlines():
            if ':' in line:
                k, v = line.split(':', 1)
                meta[k.strip()] = v.strip()
        body = src[m.end():]
    return meta, body


def parse_body(body, first_line=1, warnings=None):
    """Renders the body into [(source line, html fragment), ...]. first_line is
    where the body starts in the source file (after the front matter), so the
    line numbers match the editor; problems worth pointing out are appended to
    warnings as {"line": n, "message": text}."""
    fragments = []
    lines = body.splitlines()
    i = 0
    para = []
    # The list being built: its top-level items, and the open items with the
    # indent each started at, outermost first, for nesting by indentation.
    lst = []
    lst_ordered = False
    lst_open = []
    after_blank = False
    quote = []
    para_line = lst_line = quote_line = first_line

    def warn(index, message):
        if warnings is not None:
            warnings.append({'line': first_line + index, 'message': message})

    def flush_para():
        if para:
            text = ' '.join(para)
            # A link on a line (and paragraph) of its own is a button.
            button = re.fullmatch(r'\[([^\]]+)\]\(([^)\s]+)\)', text)
            fragments.append((para_line, render_button(*button.groups()) if button else render_paragraph(text)))
            para.clear()

    def flush_lst():
        if lst:
            fragments.append((lst_line, render_list(list(lst), lst_ordered)))
            lst.clear()
            lst_open.clear()

    def indent_of(line):
        return len(line.expandtabs(4)) - len(line.expandtabs(4).lstrip())

    def next_text_line(start):
        return next((line for line in lines[start:] if line.strip()), '')

    def flush_quote():
        if quote:
            fragments.append((quote_line, render_quote(list(quote))))
            quote.clear()

    def flush_all():
        flush_para()
        flush_lst()
        flush_quote()

    while i < len(lines):
        stripped = lines[i].strip()
        block = re.match(r'^\[(\w+)\](.*)$', stripped)
        closing = re.match(r'^\[/(\w+)\]$', stripped)
        section = re.match(r'^##\s+(.*)$', stripped)
        rule = re.fullmatch(r'-{3,}|\*{3,}|_{3,}', stripped)
        item = re.match(r'^[*-]\s+(.*)$', stripped)
        step = re.match(r'^\d+[.)]\s+(.*)$', stripped)
        quoted = re.match(r'^>\s?(.*)$', stripped)
        image = re.match(r'^\[img\]\s*(.*)$', stripped)

        if section:
            flush_all()
            fragments.append((first_line + i, render_section(section.group(1).strip())))
            i += 1
        elif rule:
            flush_all()
            fragments.append((first_line + i, render_break()))
            i += 1
        elif image:
            flush_all()
            fragments.append((first_line + i, render_img(image.group(1).strip())))
            i += 1
        elif block and block.group(1) in BLOCKS:
            flush_all()
            start = i
            name = block.group(1)
            args = block.group(2).strip()
            inner = []
            i += 1
            while i < len(lines) and lines[i].strip() != f'[/{name}]':
                if lines[i].strip():
                    inner.append(lines[i].strip())
                i += 1
            if i == len(lines):
                warn(start, f'[{name}] is never closed, so everything after it is inside the block. '
                            f'Add [/{name}] where the block should end.')
            i += 1  # skip closing tag
            fragments.append((first_line + start, BLOCKS[name](args, inner)))
        elif item or step:
            flush_para()
            flush_quote()
            indent = indent_of(lines[i])
            # An item belongs to the last open item it's indented further than.
            while lst_open and lst_open[-1][0] >= indent:
                lst_open.pop()
            new = {'text': (item or step).group(1).strip(), 'children': [], 'ordered': False, 'more': []}
            if lst_open:
                parent = lst_open[-1][1]
                if not parent['children']:
                    parent['ordered'] = bool(step)
                parent['children'].append(new)
            else:
                if lst and lst_ordered != bool(step):
                    flush_lst()
                if not lst:
                    lst_line = first_line + i
                    lst_ordered = bool(step)
                lst.append(new)
            lst_open.append((indent, new))
            after_blank = False
            i += 1
        elif lst_open and stripped and indent_of(lines[i]) > lst_open[0][0] and not (quoted or block or closing):
            # An indented line under a list item continues that item: joined
            # onto it, or after a blank line, a paragraph of its own.
            indent = indent_of(lines[i])
            owner = next(entry for entry in reversed(lst_open) if entry[0] < indent)[1]
            if after_blank or (owner['children'] and not owner['more']):
                owner['more'].append(stripped)
            elif owner['more']:
                owner['more'][-1] += ' ' + stripped
            else:
                owner['text'] += ' ' + stripped
            after_blank = False
            i += 1
        elif quoted:
            flush_para()
            flush_lst()
            if not quote:
                quote_line = first_line + i
            quote.append(quoted.group(1).strip())
            i += 1
        elif stripped == '':
            # A blank line ends a list, unless what follows is indented under it.
            if lst_open and indent_of(next_text_line(i)) > lst_open[0][0]:
                flush_para()
                flush_quote()
                after_blank = True
            else:
                flush_all()
            i += 1
        else:
            # Lines that look like a block but aren't one show up as plain text.
            # A leading [link](url) and a footnote like [1] are fine.
            if block and not block.group(2).startswith('(') and not block.group(1).isdigit():
                warn(i, f'[{block.group(1)}] isn\'t a block, so it shows as text. '
                        f'The blocks are {", ".join(f"[{name}]" for name in BLOCKS)} and [img].')
            elif closing:
                warn(i, f'[/{closing.group(1)}] doesn\'t close anything, so it shows as text.')
            flush_lst()
            flush_quote()
            if not para:
                para_line = first_line + i
            para.append(stripped)
            i += 1

    flush_all()
    return fragments


# ---------------------------------------------------------------------------
# Page scaffold (header + footer chrome), fully inlined.
# ---------------------------------------------------------------------------
def build_head(meta):
    # Squeezed to nothing rather than display:none: Safari's Share > Mail sends
    # the page as rendered and leaves out anything that isn't, preheader included.
    preheader = inline(meta.get('preheader', '')) + ('&nbsp;‌' * 10)
    date = meta.get('date', '')
    dateline = f'\n                <tr><td style="{S("px","dateline")}">{inline(date)}</td></tr>' if date else ''
    return f'''<!DOCTYPE html>
<html lang="en"><head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <meta name="color-scheme" content="light dark">
  <meta name="supported-color-schemes" content="light dark">
  <title>Hyperdrive</title>{panel_styles()}
</head>
<body style="margin:0;padding:0;background-color:{THEME['page']};-webkit-text-size-adjust:100%;{FONT_BODY}">

  <div style="max-height:0;max-width:0;overflow:hidden;opacity:0;color:transparent;font-size:1px;line-height:1px;mso-hide:all;">{preheader}</div>

  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL(S('wrap'))}">
    <tbody><tr>
      <td align="center" style="{S('wrap-cell')}">

        <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL(S('card'))}">

          <tr>
            <td style="{S('burst')}">
                {render_burst()}
            </td>
          </tr>
          <tr>
            <td style="{S('header')}">
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL()}">
                <tbody><tr><td style="{S('dp','subtitle')}">{inline(meta.get('subtitle', ''))}</td></tr>{dateline}
              </tbody></table>
            </td>
          </tr>
          <tr><td style="padding:0 28px;"><div style="{S('header-rule')}">&nbsp;</div></td></tr>

          <tr>
            <td style="{S('px','body')}">

'''


# The footer every issue gets unless it has a [footer] block of its own.
FOOTER_LINKS = [
    ('Open Plex', 'https://app.plex.tv'),
    ('Request a movie or show', 'https://seerr.cartersanderson.com'),
    ('Server status', 'https://status.cartersanderson.com'),
    ('Setup guide', 'https://github.com/MaybeCarter/plex-wiki'),
]
FOOTER_NOTE = "You're getting this because you stream from Hyperdrive, my Plex server. © 2026"


def default_footer_block():
    """The default footer written as a [footer] block, for Insert Block to start from."""
    lines = [f'{label} | {url}' for label, url in FOOTER_LINKS] + [FOOTER_NOTE]
    return '[footer]\n' + '\n'.join(lines) + '\n[/footer]'


def collect_footer(body, first_line, warnings):
    """Takes a [footer] block out of the body (leaving blank lines, so line
    numbers stay put) and returns the body and the footer as
    {'line', 'links', 'note'}, or None to use the default footer."""
    lines = body.splitlines()
    footer = None
    index = 0
    while index < len(lines):
        if lines[index].strip() != '[footer]':
            index += 1
            continue
        start = index
        end = next((n for n in range(start + 1, len(lines)) if lines[n].strip() == '[/footer]'), None)
        if end is None and warnings is not None:
            warnings.append({'line': first_line + start, 'message': '[footer] is never closed, so everything after it is '
                                                                    'in the footer. Add [/footer] where the footer should end.'})
        if footer is not None and warnings is not None:
            warnings.append({'line': first_line + start, 'message': 'There\'s more than one [footer], so only the last one '
                                                                    'is used. Remove the others.'})
        stop = len(lines) if end is None else end + 1
        links, note = [], []
        for line in lines[start + 1:stop if end is None else end]:
            parts = [p.strip() for p in line.split(' | ', 1)]
            if len(parts) == 2:
                links.append((parts[0], parts[1]))
            elif line.strip():
                note.append(line.strip())
        footer = {'line': first_line + start, 'links': links, 'note': ' '.join(note)}
        for n in range(start, stop):
            lines[n] = ''
        index = stop
    return '\n'.join(lines), footer


def collect_ps(body, first_line, warnings):
    """Takes a [ps] block out of the body (leaving blank lines, so line numbers
    stay put), wherever it's written, since it always goes after the sign-off.
    Returns the body and (the source line its contents start on, its contents),
    or None if there isn't one."""
    lines = body.splitlines()
    starts = [n for n, line in enumerate(lines) if line.strip() == '[ps]']
    if not starts:
        return body, None
    if len(starts) > 1 and warnings is not None:
        for start in starts[:-1]:
            warnings.append({'line': first_line + start, 'message': 'There\'s more than one [ps], so only the last one '
                                                                    'is used. Put everything in one.'})
    ps = None
    for start in starts:
        end = next((n for n in range(start + 1, len(lines)) if lines[n].strip() == '[/ps]'), None)
        if end is None and warnings is not None:
            warnings.append({'line': first_line + start, 'message': '[ps] is never closed, so everything after it is '
                                                                    'in the P.S. Add [/ps] where the P.S. should end.'})
        stop = len(lines) if end is None else end + 1
        ps = (first_line + start + 1, '\n'.join(lines[start + 1:stop if end is None else end]))
        for n in range(start, stop):
            lines[n] = ''
    return '\n'.join(lines), ps


def build_tail(meta, footer=None, preview=False, ps_html=''):
    closing = inline(meta.get('closing', 'Happy streaming!'))
    signature = inline(meta.get('signature', 'Carter'))
    links = footer['links'] if footer else FOOTER_LINKS
    note = inline(footer['note'] if footer else FOOTER_NOTE)
    # In the preview, editing the [footer] block scrolls to the footer.
    marker = f' data-line="{footer["line"]}"' if preview and footer else ''
    link_html = '\n                    '.join(
        f'<a href="{url}" target="_blank" rel="noopener noreferrer" style="{S("footer-link")}">{inline(label)}</a>'
        for label, url in links)
    links_row = f'''<tr>
                  <td style="{S('px','footer-links')}padding-top:22px;">
                    {link_html}
                  </td>
                </tr>
                ''' if links else ''
    note_row = f'''<tr>
                  <td style="{S('px','footer-copy')}{'' if links else 'padding-top:22px;'}">{note}</td>
                </tr>''' if note else ''
    # An empty `closing:` leaves the line out, for emails that end on the body.
    closing_p = f'''
              <p style="{S('px','closing')}">{closing}</p>''' if closing else ''
    # A P.S. goes under the sign-off, with the sign-off's space below it instead.
    signoff_style = S('dp', 'signoff') + ('margin-bottom:28px;' if ps_html else '')
    ps_block = f'''
              <div style="{S('ps')}">
{ps_html}
              </div>''' if ps_html else ''
    return f'''{closing_p}
              <p style="{signoff_style}">{signature}</p>{ps_block}

            </td>
          </tr>

          <tr>
            <td{marker} style="{S('px','footer')}">
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="{TBL(S('footer-inner'))}">
                <tbody>{links_row}{note_row}
              </tbody></table>
            </td>
          </tr>

        </table>

      </td>
    </tr>
  </tbody></table>

</body></html>
'''


def add_dark_mode(page):
    """Gives every element with a colored inline style a class whose dark-mode
    rule swaps each light token color for its dark counterpart, and puts those
    rules in one prefers-color-scheme block in the head. Inline styles stay the
    light design, so mail apps without dark-mode support are unaffected."""
    swaps = {}
    for key, light in THEME.items():
        dark = DARK_THEME[key]
        if swaps.setdefault(light.lower(), dark) != dark:
            raise ValueError(f'{light} has two different dark colors; give them one.')
    colors = re.compile('|'.join(re.escape(c) for c in swaps), re.I)

    classes = {}  # dark declarations -> class name

    def dark_class(style):
        changed = []
        for declaration in style.split(';'):
            if ':' in declaration and colors.search(declaration):
                prop, value = declaration.split(':', 1)
                changed.append(f'{prop.strip()}:{colors.sub(lambda m: swaps[m.group(0).lower()], value.strip())} !important')
        if not changed:
            return None
        rules = ';'.join(changed)
        return classes.setdefault(rules, f'dm{len(classes) + 1}')

    def tag(match):
        text = match.group(0)
        style = re.search(r'\sstyle="([^"]*)"', text)
        name = style and dark_class(style.group(1))
        if not name:
            return text
        if re.search(r'\sclass="', text):
            return re.sub(r'\sclass="([^"]*)"', lambda m: f' class="{m.group(1)} {name}"', text, count=1)
        return text[:style.start()] + f' class="{name}"' + text[style.start():]

    page = re.sub(r'<[a-zA-Z][^>]*\sstyle="[^"]*"[^>]*>', tag, page)
    rules = '\n'.join(f'      .{name} {{ {declarations}; }}' for declarations, name in classes.items())
    if 'class="dark-only"' in page:
        rules += ('\n      .light-only { display:none !important; }'
                  '\n      .dark-only { display:block !important;max-height:none !important;overflow:visible !important; }')
    css = f"""
  <style>
    :root {{ color-scheme: light dark; supported-color-schemes: light dark; }}
    @media (prefers-color-scheme: dark) {{
{rules}
    }}
  </style>"""
    return page.replace('</head>', css + '\n</head>', 1)


def collect_footnotes(body, first_line, warnings):
    """Takes the [^name]: text lines out of the body (leaving blank lines, so
    line numbers stay put) and returns the body and name -> (line, text)."""
    texts = {}
    lines = body.splitlines()
    for index, line in enumerate(lines):
        definition = re.match(r'^\[\^([^\]\s]+)\]:\s*(.*)$', line.strip())
        if definition:
            texts[definition.group(1)] = (first_line + index, definition.group(2))
            lines[index] = ''
    return '\n'.join(lines), texts


def render(src, preview=False, warnings=None, folder=None, local_headers=False):
    global FOLDER, LOCAL_HEADERS
    FOLDER, LOCAL_HEADERS = folder, local_headers
    if preview:
        src = mark_placeholders(src)
    meta, body = parse_meta(src)
    set_theme(meta.get('theme', ''))
    first_line = src[:len(src) - len(body)].count('\n') + 1
    body, footnotes = collect_footnotes(body, first_line, warnings)
    body, footer = collect_footer(body, first_line, warnings)
    body, ps = collect_ps(body, first_line, warnings)
    FOOTNOTE_NUMBERS.clear()
    PANELS.clear()
    PANEL_RULES.clear()
    fragments = parse_body(body, first_line, warnings)
    ps_fragments = parse_body(ps[1], ps[0], warnings) if ps else []
    if FOOTNOTE_NUMBERS:
        missing = [name for name in FOOTNOTE_NUMBERS if name not in footnotes]
        if missing and warnings is not None:
            for name in missing:
                line = next((first_line + n for n, text in enumerate(body.splitlines()) if f'[^{name}]' in text), first_line)
                warnings.append({'line': line, 'message': f'[^{name}] has no footnote. Add a line like "[^{name}]: The note." anywhere.'})
        last_line = max((line for line, _ in footnotes.values()), default=first_line)
        fragments.append((last_line, render_footnotes(FOOTNOTE_NUMBERS, {name: text for name, (_, text) in footnotes.items()})))
    if warnings is not None:
        for name, (line, _) in footnotes.items():
            if name not in FOOTNOTE_NUMBERS:
                warnings.append({'line': line, 'message': f'Footnote [^{name}] is never referenced, so it doesn\'t appear. Put [^{name}] in the text where it belongs.'})
    if preview:
        # Marks each fragment with the source line it came from, so the preview
        # app can scroll to whatever is being edited. Never in the real email.
        mark = lambda pieces: [(line, re.sub(r'^(\s*<\w+)', rf'\1 data-line="{line}"', html_, count=1))
                               for line, html_ in pieces]
        fragments, ps_fragments = mark(fragments), mark(ps_fragments)
    ps_html = '\n\n'.join(html_ for _, html_ in ps_fragments)
    page = add_dark_mode(build_head(meta) + '\n\n'.join(html_ for _, html_ in fragments)
                         + build_tail(meta, footer, preview, ps_html))
    return show_placeholders(page) if preview else page


def build(src, folder=None):
    """The finished email HTML, for saving in `folder`."""
    return render(src, folder=folder)


def build_preview(src, folder=None):
    """For the preview app: the HTML with source line markers, plus warnings."""
    warnings = []
    html_out = render(src, preview=True, warnings=warnings, folder=folder)
    return html_out, warnings


def placeholders(src, folder=None):
    """For the preview app: the {{placeholders}} that would go out in the email."""
    return find_placeholders(render(src, folder=folder))


def describe():
    """The syntax the preview app builds its theme picker and Insert Block menu from."""
    return {
        'themes': [{'name': name, 'label': THEME_LABELS.get(name, name.title()),
                    'aliases': sorted(alias for alias, target in THEME_ALIASES.items() if target == name),
                    'subject': THEME_SUBJECTS.get(name, THEME_SUBJECTS['default'])}
                   for name in PALETTES],
        'blocks': [{'name': name, 'title': title, 'symbol': symbol, 'example': example, 'placeholder': placeholder}
                   for name, (title, symbol, example, placeholder) in BLOCK_EXAMPLES.items() if name in BLOCKS]
                  + [{'name': name, 'title': title, 'symbol': symbol, 'example': example, 'placeholder': placeholder}
                     for name, (title, symbol, example, placeholder) in MORE_EXAMPLES.items()]
                  # Starts from the default footer, so there's something to edit.
                  + [{'name': 'footer', 'title': 'Footer', 'symbol': 'rectangle.bottomthird.inset.filled',
                      'example': default_footer_block(), 'placeholder': FOOTER_LINKS[0][0]}],
        'templates': [{'theme': name, **template} for name, template in TEMPLATES.items() if name in PALETTES],
    }


def main():
    args = sys.argv[1:]
    if not args:
        print('Usage: python3 build_newsletter.py <source.txt> [output.html]')
        sys.exit(1)
    src_path = Path(args[0])
    out_path = Path(args[1]) if len(args) > 1 else src_path.with_suffix('.html')
    warnings = []
    html_out = render(src_path.read_text(encoding='utf-8'), warnings=warnings, folder=out_path.resolve().parent,
                      local_headers=True)
    copy_headers(out_path.resolve().parent)
    for warning in warnings:
        print(f"{src_path.name}:{warning['line']}: {warning['message']}", file=sys.stderr)

    out_path.write_text(html_out, encoding='utf-8')
    print(f'Wrote {out_path}')


if __name__ == '__main__':
    main()
