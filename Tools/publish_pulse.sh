#!/bin/zsh
# Выкладывает web/pulse на GitHub Pages. $1 — сообщение коммита.
# Каждому файлу даётся новый адрес ?v=…, чтобы браузер не смешал старые модули с новыми.
set -e
cd ${0:a:h}/..
V=$(date +%y%m%d%H%M%S) python3 - <<'P'
import glob, json, os, re
root, v = 'web/pulse', os.environ['V']
files = sorted(p[len(root) + 1:] for p in glob.glob(f'{root}/js/**/*.js', recursive=True) + glob.glob(f'{root}/gpu/**/*.js', recursive=True))
table = json.dumps({'imports': {f'./{f}': f'./{f}?v={v}' for f in files}})
page = open(f'{root}/index.html').read()
page = re.sub(r'<script type="importmap">.*?</script>\n', '', page)
page = re.sub(r'<link rel="stylesheet" href="style\.css[^"]*">', f'<link rel="stylesheet" href="style.css?v={v}">\n<script type="importmap">{table}</script>', page)
page = re.sub(r'src="js/main\.js[^"]*"', f'src="js/main.js?v={v}"', page)
open(f'{root}/index.html', 'w').write(page)
P
git add web/pulse Tools/publish_pulse.sh
git commit -qm "$1

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
git push -q origin alex-personal
git push -q origin $(git subtree split --prefix=web/pulse 2>/dev/null):refs/heads/gh-pages
