#!/usr/bin/env python3
# This program is licensed under the terms of the GNU General Public License v3.0.
"""Check the documentation's writing style: no second person, no contractions, and
sentence-case headings, as the documentation style guide (docs/standards/documentation.md) requires.

Fails (exit 1) on "you", "your", "yours", "yourself" or "yourselves"; on contractions
such as "can't", "it's", "they're", "we'll", "I'd" or "you've"; and on headings that are
not in sentence case:
  - A heading that starts with a numbered label ("Stage 2:", "Step 4.1:", "Part 3:", "ADR 1005:")
    continues with a capital, unless that word is a name written in lowercase ("Step 3.1: llama.cpp").
  - Other words start with a lowercase letter, unless they are names: acronyms, words with
    capitals inside (OpenTofu), or entries in the project vocabulary
    (.vale/styles/config/vocabularies/RussetLeaf/accept.txt), which Vale shares.

Setup guides (docs/phase-<n>-<site>/setup/*.md) must end with a "## References" section, and
every item in it must carry the date its page was checked ("checked YYYY-MM-DD"). ADRs
(docs/phase-<n>-<site>/adr/*.md) must have "## References" as their last H2 section, every item
dated the same way; an ADR resting only on the project's own reasoning lists the single item
"- None: this decision rests on the project's own reasoning, checked YYYY-MM-DD.". There is no
undated exception: a standard that cannot be read free of charge is cited through the free pages
actually read, each dated. The security documents (docs/security/*.md) and the runbooks
(docs/runbooks/*.md) are held to the same dating rule wherever they have a "## References" section,
which they are not required to have. In all four kinds of document, the old undated form for a sold
standard ("(a paid standard", "not quoted here") fails wherever it appears.

Notes and warnings are GitHub-style alerts ("> [!NOTE]", "> [!IMPORTANT]" or "> [!WARNING]"),
which render on GitHub, GitLab and the site. Fails on Zensical's "!!! note" admonitions, which
GitHub and GitLab show as plain text; on a paragraph that starts with a bold note label
("**Note:**", "**Warning:**", "**Important:**", "**Tip:**", "**Caution:**"); and on an alert
marker of another type or not in capitals, which Zensical does not recognize.

Allowed: code blocks, inline code, link targets, HTML comments, and quoted text such as
commands, test inputs, sample prompts or a standard's own words, which must stay verbatim: text
between straight or curly double quotes, also when the quotation runs over several lines, and
Markdown blockquotes ("> ..."), except GitHub-style alerts, whose text is the project's own. A line can also be exempted
by ending it with the comment <!-- style: allow -->.

Usage: tools/check_doc_style.py [files...]   (default: every Markdown file in the repo)
"""
import re
import subprocess
import sys
from pathlib import Path

SECOND_PERSON = re.compile(r"\b(you|your|yours|yourself|yourselves)\b", re.I)
CONTRACTION = re.compile(
    r"\b[a-z]+n['’]t\b"                                     # can't, doesn't, won't
    r"|\b[a-z]+['’](re|ll|ve|d|m)\b"                        # they're, we'll, you've, I'd, I'm
    r"|\b(it|that|there|here|what|who|where|let|he|she)['’]s\b",  # it's, that's, let's
    re.I)
PROTECT = re.compile(r"`[^`]*`|\]\([^)]*\)|https?://\S+|\"[^\"]*\"|“[^”]*”")
ALLOW = '<!-- style: allow -->'
VOCAB = Path(__file__).resolve().parent.parent / '.vale/styles/config/vocabularies/RussetLeaf/accept.txt'
HEADING = re.compile(r'^(#{1,6})\s+(.*?)\s*#*\s*$')
LABEL = re.compile(r'^(?:Stage|Step|Part|ADR|Phase|Spec)(?:\s+[\w.]+)?(?:\s+\(optional\))?:\s+')
WORD = re.compile(r"[A-Za-z][\w.'’/+-]*")
SETUP_GUIDE = re.compile(r'(^|/)docs/phase-[^/]+/setup/[^/]+\.md$')
ADR = re.compile(r'(^|/)docs/phase-[^/]+/adr/[^/]+\.md$')
DATED_ONLY = re.compile(r'(^|/)docs/(security|runbooks)/[^/]+\.md$')
UNDATED_PAID = re.compile(r'\(a paid standard|not quoted here', re.I)
CHECKED = re.compile(r'checked \d{4}-\d{2}-\d{2}\b')
ADMONITION = re.compile(r'^\s*(!!!|\?\?\?\+?)\s')
BOLD_NOTE = re.compile(r'^\s*(>\s*)?\*\*(Note|Warning|Important|Tip|Caution):\*\*', re.I)
ALERT = re.compile(r'^\s*>\s*\[!(\w+)\]')
ALERT_TYPES = ('NOTE', 'IMPORTANT', 'WARNING')
BLOCKQUOTE = re.compile(r'^\s*>')


def quote_state(line, open_quote):
    """The quotation still open at the end of the line: None, '"' or '“'."""
    for ch in line:
        if open_quote is None and ch in '"“':
            open_quote = ch
        elif open_quote == '"' and ch == '"' or open_quote == '“' and ch == '”':
            open_quote = None
    return open_quote


def unquoted(line, open_quote):
    """The line with its quoted text removed, given the quotation open at its start."""
    if open_quote:
        close = '"' if open_quote == '"' else '”'
        end = line.find(close)
        if end < 0:
            return ''
        line = line[end + 1:]
    return re.sub(r'"[^"]*$|“[^”]*$', '', PROTECT.sub('', line))


def load_vocab():
    """Return (single-word patterns, multi-word patterns) from the shared Vale vocabulary."""
    single, multi = [], []
    for entry in VOCAB.read_text().splitlines():
        entry = entry.strip()
        if entry and not entry.startswith('#'):
            (multi if ' ' in entry else single).append(re.compile(entry))
    return single, multi


def is_name(word, single):
    """True for words that keep their capitals: acronyms, mixed case, or vocabulary names."""
    core = re.sub(r"['’]s$", '', word).split('-')[0]
    return (not core[:1].isupper() or core.isupper() or any(c.isupper() for c in core[1:])
            or any(ch.isdigit() for ch in core) or any(p.fullmatch(core) for p in single))


def check_heading(text, vocab):
    """Return a message if the heading is not in sentence case, else None."""
    single, multi = vocab
    text = re.sub(r'`[^`]*`', 'CODE', text)
    text = re.sub(r'\[([^\]]*)\]\([^)]*\)', r'\1', text)
    text = PROTECT.sub('QUOTED', text)
    for p in multi:
        text = p.sub('NAME', text)
    label = LABEL.match(text)
    rest = text[label.end():] if label else text
    words = WORD.findall(rest)
    if not words:
        return None
    first = words[0]
    if rest.startswith('<'):
        return None
    if label and first[0].islower() and not ('.' in first or any(p.fullmatch(first) for p in single)):
        return f'heading "{text}": start the title after "{label.group(0).strip()}" with a capital'
    wrong = [w for w in words[1:] if w[0].isupper() and not is_name(w, single)]
    if wrong:
        return f'heading "{text}": use sentence case ({", ".join(wrong)} in lowercase, or add the name to the vocabulary)'
    return None


def markdown_files():
    out = subprocess.run(['git', 'ls-files', '*.md'], capture_output=True, text=True, check=True).stdout
    return [Path(p) for p in out.split()]


def check_references(path, lines):
    """A setup guide or an ADR needs a References section whose every item is dated; a security
    document or a runbook that has one is held to the same dating rule; none of them cites a sold
    standard in the old undated form."""
    posix = path.as_posix()
    if SETUP_GUIDE.search(posix):
        kind, what = 'setup guide', 'the official pages it follows'
    elif ADR.search(posix):
        kind, what = 'ADR', 'the pages its decision rests on'
    elif DATED_ONLY.search(posix):
        kind, what = 'document', None
    else:
        return []
    problems = [(n, 'undated citation of a sold standard ("a paid standard; not quoted here"); cite the free pages '
                 'read instead, each with "checked YYYY-MM-DD"')
                for n, line in enumerate(lines, 1) if UNDATED_PAID.search(line)]
    try:
        start = lines.index('## References')
    except ValueError:
        if what is None:
            return problems
        return problems + [(len(lines), f'{kind} has no "## References" section listing {what}')]
    if kind == 'ADR':
        last_h2 = max(n for n, line in enumerate(lines) if line.startswith('## '))
        if last_h2 != start:
            problems.append((start + 1, 'ADR\'s "## References" must be its last section'))
        items = [line for line in lines[start + 1:] if line.startswith('- ')]
        if not items:
            problems.append((start + 1, 'ADR\'s "## References" lists nothing; write the "None: ..." item if it rests on no outside page'))
    for n, line in enumerate(lines[start + 1:], start + 2):
        if line.startswith('## '):
            break
        if line.startswith('- ') and not CHECKED.search(line):
            problems.append((n, 'reference has no "checked YYYY-MM-DD" date'))
    return problems


def check_note(line):
    """Return a message if the line writes a note or a warning other than as an alert, else None."""
    if ADMONITION.match(line):
        return 'Zensical admonition; write a GitHub-style alert ("> [!NOTE]") instead'
    m = BOLD_NOTE.match(line)
    if m:
        return f'bold "{m.group(2)}:" label; write a GitHub-style alert ("> [!NOTE]") instead'
    m = ALERT.match(line)
    if m and m.group(1) not in ALERT_TYPES:
        return f'alert "[!{m.group(1)}]"; use "[!NOTE]", "[!IMPORTANT]" or "[!WARNING]", in capitals'
    return None


def check(path, vocab):
    problems = []
    fence = comment = alert = False
    open_quote = None
    for n, line in enumerate(path.read_text().splitlines(), 1):
        if line.lstrip().startswith('```'):
            fence = not fence
            continue
        if not line.strip():
            open_quote = None
        if BLOCKQUOTE.match(line):
            alert = alert or bool(ALERT.match(line))
        else:
            alert = False
        if fence or line.rstrip().endswith(ALLOW):
            continue
        if comment:
            comment = '-->' not in line
            continue
        if '<!--' in line:
            before, after = line.split('<!--', 1)
            comment = '-->' not in after
            line = before + (after.split('-->', 1)[1] if '-->' in after else '')
        note = check_note(line)
        if note:
            problems.append((n, note))
        heading = HEADING.match(line)
        if heading:
            msg = check_heading(heading.group(2), vocab)
            if msg:
                problems.append((n, msg))
        quoted_block = BLOCKQUOTE.match(line) and not alert
        text = '' if quoted_block else unquoted(re.sub(r'`[^`]*`|\]\([^)]*\)|https?://\S+', '', line), open_quote)
        open_quote = None if quoted_block else quote_state(re.sub(r'`[^`]*`', '', line), open_quote)
        for m in SECOND_PERSON.finditer(text):
            problems.append((n, f'second person "{m.group(0)}"; use "the operator", the imperative, or rephrase'))
        for m in CONTRACTION.finditer(text):
            problems.append((n, f'contraction "{m.group(0)}"; write it out'))
    return problems + check_references(path, path.read_text().splitlines())


def main():
    files = [Path(a) for a in sys.argv[1:]] or markdown_files()
    vocab = load_vocab()
    total = 0
    for f in files:
        for n, msg in check(f, vocab):
            print(f'{f}:{n}: {msg}')
            total += 1
    if total:
        print(f'\n{total} style issue(s). See docs/standards/documentation.md.')
        return 1
    print(f'Checked {len(files)} Markdown files: no second person, contractions, heading-case or note-format issues.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
