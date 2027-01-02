#!/bin/zsh
# Выкладывает версию для Android, которую найдёт кнопка «Обновить»:
#   Tools/publish_android.sh <файл.apk> "Что нового" ["Ещё новое" …]
# Файл общедоступный, поэтому сначала проверяет, что внутри нет имени владельца и его папок.
# Коммит с этой версией уже должен быть в GitHub: исходники и файл не расходятся.
set -e
apk=${1:A}
shift
[[ -f $apk && $# -gt 0 ]] || { echo "Нужны файл и хотя бы одна строка о новом"; exit 1; }
cd "${0:A:h}/.."
tools=$(echo ${ANDROID_HOME:-$HOME/Library/Android/sdk}/build-tools/*(n[-1]))
about=$($tools/aapt dump badging $apk | head -1)
version=$(echo $about | sed -nE "s/.*versionName='([0-9.]+)'.*/\1/p")
[[ $about == *"name='app.axrtube.android'"* ]] || { echo "Это не AxrTube"; exit 1; }
[[ $version == $(sed -nE "s/^version: ([0-9.]+)\+.*/\1/p" AxrTubeFlutter/pubspec.yaml) ]] || { echo "Версия файла и исходников разная"; exit 1; }
$tools/apksigner verify $apk
# Подпись всегда одна и та же, иначе Android откажется обновлять.
signer=$($tools/apksigner verify --print-certs $apk | sed -nE 's/.*certificate SHA-256 digest: //p' | head -1)
[[ $signer == $(cat Tools/.phone/android_signer.sha256) ]] || { echo "Подпись не та"; exit 1; }
git fetch -q origin
commit=$(git rev-parse HEAD)
[[ -z $(git status --porcelain --untracked-files=no) ]] || { echo "Есть незаписанные изменения"; exit 1; }
git merge-base --is-ancestor $commit origin/alex-personal || { echo "Коммит ещё не в GitHub"; exit 1; }

work=$(mktemp -d)
trap 'rm -r $work' EXIT
unzip -qo $apk -d $work/inside
python3 -I - $work/inside "$HOME" "$(id -un)" <<'P'
import pathlib, sys, zlib
folder, *words = sys.argv[1:]
bad = []
for path in pathlib.Path(folder).rglob("*"):
    if not path.is_file(): continue
    body = path.read_bytes()
    if path.name == "AxrCode.z": body = zlib.decompress(body, -15)
    bad += [str(path.relative_to(folder)) for word in words if word.lower().encode() in body.lower()]
if bad: sys.exit("Внутри личное имя: " + ", ".join(sorted(set(bad))))
P
cp $apk $work/AxrTube.apk
python3 -I - $work $version "$@" <<'P'
import hashlib, json, pathlib, sys
work, version, *notes = sys.argv[1:]
body = (pathlib.Path(work) / "AxrTube.apk").read_bytes()
about = {"version": version, "size": len(body), "sha256": hashlib.sha256(body).hexdigest(), "notes": notes}
(pathlib.Path(work) / "latest.json").write_text(json.dumps(about, ensure_ascii=False, indent=1) + "\n")
P
text="Для телефонов с Android 7 и новее, 64 бита. Установленное приложение найдёт эту версию само."
for note in "$@"; do text+=$'\n'"- $note"; done
gh release create android-$version $work/AxrTube.apk $work/latest.json -R axrbarsic/AxrTube --target $commit --latest \
  --title "AxrTube $version для Android" --notes "$text"
# То, что увидит телефон.
curl -fsSL https://github.com/axrbarsic/AxrTube/releases/latest/download/latest.json | cmp - $work/latest.json && echo "Выложено: $version"
