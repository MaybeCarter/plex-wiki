"""Sends a newsletter as the real HTML, through iCloud Mail.

Safari's Share > Mail sends a copy of the page as it looked in the window:
widths locked to the window's size, and the dark-mode and phone styles left
out. This sends the exported .html itself, with its images attached in the
message, so mail apps get the whole design.

  python3 send_newsletter.py "20261103 (move)/20261103 (move).txt" --test
  python3 send_newsletter.py "20261103 (move)/20261103 (move).txt" --list
  python3 send_newsletter.py "20261103 (move)/20261103 (move).txt" --everyone
  python3 send_newsletter.py "20261103 (move)/20261103 (move).txt" --save out.eml

Given a .txt, it exports the .html first, as the app's Export button does.

--test     sends only to you (the iCloud account below).
--everyone BCCs you and every checked Tautulli user, after you confirm. Who is
           checked, and any replacement emails, are set in the app's Send window.
           The To line is left empty ("undisclosed-recipients"), so nobody
           sees anyone else's address, yours included. Won't send while the
           newsletter still has {{placeholders}}; --test will, showing them in
           red without the braces, like the app's preview.
--list     prints who --everyone would send to, and sends nothing.
--save     writes the message to a .eml file instead of sending it.

One-time setup: make an app-specific password at account.apple.com (Sign-In
and Security > App-Specific Passwords), then save it in your keychain along
with your Apple Account email. It asks for the password, so it never lands in
your shell history:

  security add-generic-password -s hyperdrive-newsletter -a YOUR_APPLE_ACCOUNT_EMAIL -w
"""
import argparse
import email.utils
import functools
import imaplib
import json
import mimetypes
import re
import smtplib
import socket
import subprocess
import sys
import threading
import time
from email.message import EmailMessage
from html.parser import HTMLParser
from pathlib import Path

import build_newsletter as nl

FROM = 'Hyperdrive <hyperdrive@cartersanderson.com>'
# What the To line says when everyone is BCC'd: an empty group, the standard
# way to show there are recipients without naming any.
UNDISCLOSED = 'undisclosed-recipients:;'
SMTP_HOST, SMTP_PORT = 'smtp.mail.me.com', 587
# Where the sent copy goes, since SMTP only delivers.
IMAP_HOST = 'imap.mail.me.com'
KEYCHAIN_SERVICE = 'hyperdrive-newsletter'
# Tautulli runs on Hyperdrive; its API is asked from there, so the key stays on the server.
# On the home network first, then over Tailscale (away from home, or when the
# home network isn't reachable).
SSH_HOSTS = ['hyperdrive', 'hyperdrive-ts']   # at home, then over Tailscale
# Accounts that aren't real readers start unchecked. The admin (you) is always left out.
SKIP_USERNAMES = {'HolocronTest'}
# Who's checked and any replacement emails, by Tautulli user ID. The app's Send
# window writes it; --list and --everyone read it. Outside the repo, since the
# repo is public and these are people's addresses.
SETTINGS = Path.home() / 'Library/Application Support/NewsletterPreview/recipients.json'


def export(txt):
    """Builds the .html next to the .txt, exactly like running build_newsletter.py on it."""
    html_path = txt.with_suffix('.html')
    warnings = []
    html = nl.render(txt.read_text(encoding='utf-8'), warnings=warnings,
                     folder=html_path.resolve().parent, local_headers=True)
    nl.copy_headers(html_path.resolve().parent)
    for warning in warnings:
        print(f"{txt.name}:{warning['line']}: {warning['message']}", file=sys.stderr)
    html_path.write_text(html, encoding='utf-8')
    print(f'Exported {html_path}')
    return html_path


def default_subject(txt):
    meta, _ = nl.parse_meta(txt.read_text(encoding='utf-8')) if txt else ({}, '')
    date = re.sub(r'<[^>]+>', '', nl.inline(meta.get('date', ''))).strip()
    return nl.default_subject(meta.get('theme', ''), date)


class TextVersion(HTMLParser):
    """A plain-text copy for mail apps that don't show HTML. Leaves out
    anything hidden, like the preheader and the dark-mode header."""
    BLOCKS = {'p', 'div', 'tr', 'li', 'h1', 'h2', 'h3', 'table', 'br'}
    VOID = {'br', 'img', 'meta', 'link', 'hr', 'input'}

    def __init__(self):
        super().__init__()
        self.parts, self.hidden, self.depth, self.links = [], [], 0, []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag in ('style', 'title', 'head'):
            self.hidden.append(self.depth)
        style = (attrs.get('style') or '').replace(' ', '')
        if tag not in self.VOID and not self.hidden and ('display:none' in style or 'max-height:0' in style):
            self.hidden.append(self.depth)
        if tag not in self.VOID:
            self.depth += 1
        if tag in self.BLOCKS or tag == 'img':
            self.parts.append('\n')
        if tag == 'li':
            self.parts.append('• ')
        if tag == 's' and not self.hidden:
            self.parts.append('\x01')
        if tag == 'a' and attrs.get('href', '').startswith('http'):
            self.links.append(attrs['href'])

    def handle_endtag(self, tag):
        if tag in self.VOID:
            return
        self.depth -= 1
        if self.hidden and self.hidden[-1] == self.depth:
            self.hidden.pop()
        if tag in self.BLOCKS:
            self.parts.append('\n')
        if tag == 's' and not self.hidden:
            self.parts.append('\x02')
        if tag == 'a' and self.links:
            link = self.links.pop()
            if not self.hidden and not self.parts[-1].strip().endswith(link):
                self.parts.append(f' ({link})')

    def handle_data(self, data):
        if not self.hidden:
            self.parts.append(re.sub(r'\s+', ' ', data))

    def text(self):
        text = re.sub(r'\x01\s*|\s*\x02', '~', ''.join(self.parts))
        lines = [line.strip() for line in text.replace('\xa0', ' ').splitlines()]
        return re.sub(r'\n{3,}', '\n\n', '\n'.join(lines)).strip() + '\n'


def check_finished(html_path, subject):
    """Stops if there are {{placeholders}} left in what's about to go to everyone."""
    left = nl.find_placeholders(html_path.read_text(encoding='utf-8')) + nl.find_placeholders(subject)
    if left:
        some = ', '.join(left[:5]) + (f' and {len(left) - 5} more' if len(left) > 5 else '')
        sys.exit(f'Not sent. {len(left)} placeholder{"" if len(left) == 1 else "s"} still to fill in: {some}')


def redden_placeholders(html):
    """For a test: {{placeholders}} in red without the braces, like the app's
    preview. Only the emailed copy changes. The exported .html keeps its braces,
    which is what check_finished looks for."""
    # Mail apps don't all know light-dark(), which the preview uses.
    html = html.replace('</head>', '<style>@media (prefers-color-scheme: dark) '
                        '{ .todo { color: #FF5F57 !important; } }</style>\n</head>', 1)

    def redden(match):
        piece = match.group(0)
        if re.match(r'<(style|code|title)\b', piece):
            return piece
        if piece.startswith('<'):   # an image's description: nothing to color
            return re.sub(r'\{\{([^{}]+)\}\}', r'\1', piece)
        return f'<span class="todo" style="color:#D70015;">{piece[2:-2]}</span>'

    return re.sub(r'<(style|code|title)\b.*?</\1>|<[^>]*>|\{\{[^{}]*[^{}\s][^{}]*\}\}', redden, html, flags=re.S)


def plain_text(html):
    parser = TextVersion()
    parser.feed(html)
    return parser.text()


def build_message(html_path, subject, to=(), bcc=(), test=False):
    """With no `to`, the To line names nobody, and only the Bcc list gets it."""
    html = html_path.read_text(encoding='utf-8')
    if test:
        html = redden_placeholders(html)
    folder = html_path.resolve().parent
    images = {}

    def attach(match):
        src = match.group(2)
        if re.match(r'^(https?:|cid:|data:|mailto:)', src):
            return match.group(0)
        path = (folder / src).resolve()
        if not path.is_file():
            sys.exit(f'Missing image: {src} (looked for {path})')
        if path not in images:
            images[path] = email.utils.make_msgid(domain='hyperdrive')
        return f'{match.group(1)}cid:{images[path][1:-1]}{match.group(3)}'

    html = re.sub(r'(<img\b[^>]*?\bsrc=")([^"]+)(")', attach, html)

    message = EmailMessage()
    message['Subject'] = subject
    message['From'] = FROM
    message['To'] = ', '.join(to) if to else UNDISCLOSED
    if bcc:
        message['Bcc'] = ', '.join(bcc)
    message['Date'] = email.utils.formatdate(localtime=True)
    message['Message-ID'] = email.utils.make_msgid(domain=FROM.split('@')[1].rstrip('>'))
    message.set_content(plain_text(html))
    message.add_alternative(html, subtype='html')
    html_part = message.get_payload()[1]
    for path, cid in images.items():
        kind, _ = mimetypes.guess_type(path.name)
        maintype, subtype = (kind or 'application/octet-stream').split('/')
        html_part.add_related(path.read_bytes(), maintype, subtype, cid=cid, filename=path.name)
    return message


def keychain_login():
    """Your Apple Account email and app-specific password, from the keychain."""
    try:
        info = subprocess.run(['security', 'find-generic-password', '-s', KEYCHAIN_SERVICE],
                              capture_output=True, text=True, check=True).stdout
        password = subprocess.run(['security', 'find-generic-password', '-s', KEYCHAIN_SERVICE, '-w'],
                                  capture_output=True, text=True, check=True).stdout.strip()
    except subprocess.CalledProcessError:
        sys.exit('No iCloud password saved yet. See the setup steps at the top of send_newsletter.py.')
    account = re.search(r'"acct"<blob>="([^"]*)"', info)
    if not account or not account.group(1):
        sys.exit('The saved keychain item has no account. Save it again with -a YOUR_APPLE_ACCOUNT_EMAIL.')
    return account.group(1), password


# Runs on Hyperdrive: asks Tautulli's API for its users and prints them as JSON.
REMOTE_USERS = r'''
D="$HOME/Library/Application Support/Tautulli"
KEY=$(grep -m1 "^api_key" "$D/config.ini" | sed 's/.*= *//; s/"//g')
PORT=$(grep -m1 "^http_port" "$D/config.ini" | sed 's/.*= *//; s/"//g')
curl -s -m 20 "http://127.0.0.1:${PORT:-8181}/api/v2?apikey=$KEY&cmd=get_users"
'''


@functools.cache
def ssh_hosts():
    """SSH_HOSTS in the order to try them, decided once per run like plexprog:
    the home address first if it answers within 2 seconds, else Tailscale first."""
    home, *others = SSH_HOSTS
    answered = threading.Event()

    def check():
        config = subprocess.run(['ssh', '-G', home], capture_output=True, text=True).stdout
        settings = dict(line.split(' ', 1) for line in config.splitlines() if ' ' in line)
        try:
            # A .local name that doesn't resolve can take 5 seconds to fail, hence the thread.
            with socket.create_connection((settings.get('hostname', home), int(settings.get('port', 22))), timeout=2):
                answered.set()
        except OSError:
            pass

    threading.Thread(target=check, daemon=True).start()
    return [home, *others] if answered.wait(2.5) else [*others, home]


def tautulli_users():
    """Every active Tautulli user except the admin, as Tautulli has them."""
    problems = []
    for host in ssh_hosts():
        result = subprocess.run(['ssh', '-o', 'ConnectTimeout=8', '-o', 'BatchMode=yes', host, 'sh', '-s'],
                                input=REMOTE_USERS, capture_output=True, text=True)
        try:
            response = json.loads(result.stdout)['response']
            assert response['result'] == 'success'
            break
        except (ValueError, KeyError, AssertionError):
            problems.append(f'{host}: {result.stderr.strip() or "no answer from Tautulli"}')
    else:
        sys.exit(f"Couldn't get the user list from Tautulli. {' '.join(problems)}")
    return [user for user in response['data'] if user.get('is_active') and not user.get('is_admin')]


def load_settings():
    try:
        return json.loads(SETTINGS.read_text(encoding='utf-8')).get('users', {})
    except (OSError, ValueError):
        return {}


def users():
    """Each user with their newsletter email: a replacement from the settings
    if there is one, else their Plex email. Checked unless unchecked in the
    settings, skipped by default, or without an email."""
    settings = load_settings()
    people = []
    for user in tautulli_users():
        saved = settings.get(str(user['user_id']), {})
        plex_email = (user.get('email') or '').strip()
        override = (saved.get('email') or '').strip()
        address = override or plex_email
        include = saved.get('include', user.get('username') not in SKIP_USERNAMES)
        people.append({'id': user['user_id'], 'name': user.get('friendly_name') or user.get('username') or '',
                       'username': user.get('username') or '', 'plex_email': plex_email, 'override': override,
                       'email': address, 'include': bool(include and address)})
    return sorted(people, key=lambda person: person['name'].lower())


def addresses(people):
    """"Name <email>" for each, once per address."""
    unique = {}
    for person in people:
        unique.setdefault(person['email'].lower(), email.utils.formataddr((person['name'], person['email'])))
    return list(unique.values())


def tautulli_recipients():
    return addresses(person for person in users() if person['include'])


def recipients(message):
    """Every address in the To and Bcc lines, without repeats."""
    fields = message.get_all('To', []) + message.get_all('Bcc', [])
    unique = {}
    for _, address in email.utils.getaddresses(fields):
        if address:
            unique.setdefault(address.lower(), address)
    return list(unique.values())


def send(message, account, password):
    with smtplib.SMTP(SMTP_HOST, SMTP_PORT, timeout=60) as smtp:
        smtp.starttls()
        smtp.login(account, password)
        # Hands the Bcc list to the server without putting it in the message.
        # The empty To group isn't an address, so the recipients are given here.
        smtp.send_message(message, to_addrs=recipients(message))
    save_to_sent(message, account, password)


def sent_mailbox(imap):
    """The mailbox the server marks as Sent ("Sent Messages" on iCloud)."""
    status, folders = imap.list()
    for folder in folders if status == 'OK' else []:
        line = folder.decode(errors='replace') if isinstance(folder, bytes) else str(folder)
        if '\\Sent' in line:
            name = re.search(r'"([^"]*)"\s*$', line) or re.search(r'(\S+)\s*$', line)
            if name:
                return name.group(1)
    return 'Sent Messages'


def save_to_sent(message, account, password):
    """Files a copy in Sent, like Mail does after sending. The copy keeps
    the Bcc list, so you can see later who got it. The email has already
    gone out by now, so a problem here is a warning, not a failure."""
    try:
        with imaplib.IMAP4_SSL(IMAP_HOST, timeout=60) as imap:
            imap.login(account, password)
            mailbox = sent_mailbox(imap)
            status, detail = imap.append(f'"{mailbox}"', '\\Seen', imaplib.Time2Internaldate(time.time()),
                                         bytes(message))
            if status != 'OK':
                raise imaplib.IMAP4.error(b' '.join(detail or []).decode(errors='replace'))
    except (OSError, imaplib.IMAP4.error) as error:
        print(f"Sent, but couldn't save a copy in Sent Messages: {error}", file=sys.stderr)


def main():
    parser = argparse.ArgumentParser(description='Send a newsletter as the real HTML, through iCloud Mail.')
    parser.add_argument('newsletter', type=Path, nargs='?', help='the .txt (exported first) or an exported .html')
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--test', action='store_true', help='send only to you')
    mode.add_argument('--everyone', action='store_true', help='BCC every checked Tautulli user')
    mode.add_argument('--list', action='store_true', help='show who --everyone would reach, and stop')
    mode.add_argument('--save', type=Path, metavar='FILE.eml', help='write the message to a file instead')
    mode.add_argument('--users', action='store_true', help='print every user and their settings as JSON (for the app)')
    mode.add_argument('--recipients', type=Path, metavar='FILE.json',
                      help='BCC the people in this file without asking (for the app, which asks first)')
    parser.add_argument('--subject', help='defaults to "Hyperdrive Newsletter: <date>"')
    args = parser.parse_args()

    if args.users:
        print(json.dumps(users()))
        return
    if args.list:
        people = tautulli_recipients()
        print('\n'.join(people))
        print(f'\n{len(people)} people')
        return

    source = args.newsletter
    if source is None:
        parser.error('which newsletter? Give its .txt or .html.')
    if not source.exists():
        sys.exit(f'No such file: {source}')
    txt = source if source.suffix == '.txt' else (source.with_suffix('.txt') if source.with_suffix('.txt').exists() else None)
    subject = args.subject or default_subject(txt)

    html_path = export(source) if source.suffix == '.txt' else source

    if args.save:
        message = build_message(html_path, subject)
        args.save.write_bytes(bytes(message))
        print(f'Saved {args.save}')
        return

    if not args.test:
        check_finished(html_path, subject)

    account, password = keychain_login()
    if args.test:
        message = build_message(html_path, f'Test: {subject}', to=[account], test=True)
        send(message, account, password)
        print(f'Sent "Test: {subject}" to {account}')
        return

    if args.recipients:
        people = addresses(json.loads(args.recipients.read_text(encoding='utf-8')))
        if not people:
            sys.exit('Nobody to send to.')
    else:
        people = tautulli_recipients()
        print(f'"{subject}" will go to {len(people)} people, BCC\'d (run with --list to see them).')
        if input('Type "send" to send it: ').strip().lower() != 'send':
            sys.exit('Not sent.')
    # You get a copy the same way everyone else does: BCC'd, with nobody in To.
    others = [person for person in people if email.utils.parseaddr(person)[1].lower() != account.lower()]
    message = build_message(html_path, subject, bcc=[account] + others)
    send(message, account, password)
    print(f'Sent to {len(others)} people, and a copy to you.')


if __name__ == '__main__':
    main()
