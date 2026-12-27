"""site/privacy.html sayfasını docs/PRIVACY.md dosyasından üretir. Çalıştırma: python3 tool/store/privacy_page.py"""
import html
import re


def inline(s):
    s = html.escape(s, quote=False)
    s = re.sub(r'\*\*(.+?)\*\*', r'<b>\1</b>', s)
    s = re.sub(r'\*(.+?)\*', r'<i>\1</i>', s)
    return re.sub(r'(info@onaysoft\.com)', r'<a href="mailto:\1">\1</a>', s)


out, depth = [], 0
for line in open('docs/PRIVACY.md', encoding='utf-8').read().split('\n'):
    item = re.match(r'( *)- (.*)', line)
    level = 0 if not item else 2 if len(item[1]) >= 2 else 1
    while depth > level:
        out.append('</ul>')
        depth -= 1
    if item:
        while depth < level:
            out.append('<ul>')
            depth += 1
        out.append(f'<li>{inline(item[2])}</li>')
    elif line.startswith('## '):
        out.append(f'<h2>{inline(line[3:])}</h2>')
    elif line.strip() and not line.startswith('# '):
        out.append(f'<p>{inline(line)}</p>')
out += ['</ul>'] * depth
head = '<!doctype html>\n<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>GreenFare privacy policy</title><link rel="stylesheet" href="style.css"></head>\n<body><header><div><h1>Privacy policy</h1><p><a href="index.html">GreenFare</a></p></div></header><main>\n'
open('site/privacy.html', 'w', encoding='utf-8').write(head + '\n'.join(out) + '\n</main></body></html>\n')
