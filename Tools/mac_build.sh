#!/bin/zsh
# Собирает AxrTube для Mac вместе с готовыми движками и ставит в «Программы» по ключу install.
# Какие движки и каких версий, сказано в engines.json; новые ищет check_engines.py.
set -e
tools=${0:A:h}
cd "$tools/../AxrTubeFlutter"
mkdir -p build/tools
about() { plutil -extract "$1.$2" raw "$tools/engines.json"; }
# Скачивает движок один раз и сверяет: чужое или повреждённое в сборку не попадёт.
fetch() {
  local version=$(about $1 version) link=$(about $1 link)
  if [[ ! -f $2 ]]; then
    curl -fL --silent --show-error -o "$2.part" "${link//\{version\}/$version}"
    mv "$2.part" "$2"
  fi
  [[ $(shasum -a 256 "$2" | cut -d' ' -f1) == $(about $1 sha256) ]] || { echo "$1 повреждён: удалите $2"; exit 1; }
}
tool=build/tools/rqbit-$(about rqbit version)
fetch rqbit $tool

vlc=build/tools/VLCKit-$(about vlckit version)
if [[ ! -d $vlc/VLCKit.xcframework ]]; then
  fetch vlckit $vlc.tar.xz
  mkdir -p $vlc/all
  # Нужна только часть для Mac, из неё только Apple Silicon: вдвое меньше места.
  tar xf $vlc.tar.xz -C $vlc/all --include '*/VLCKit.xcframework/macos-*'
  kit=$(echo $vlc/all/*/VLCKit.xcframework/macos-*/VLCKit.framework(N[1]))
  lipo -thin arm64 "$kit/Versions/A/VLCKit" -output $vlc/thin
  mv $vlc/thin "$kit/Versions/A/VLCKit"
  chmod 755 "$kit/Versions/A/VLCKit"
  codesign --force --sign - "$kit" 2>/dev/null
  xcodebuild -create-xcframework -framework "$kit" -output $vlc/VLCKit.xcframework >/dev/null
  rm -r $vlc/all
  rm $vlc.tar.xz
fi
mkdir -p macos/FilmStage/Vendor
ln -sfn "$PWD/$vlc/VLCKit.xcframework" macos/FilmStage/Vendor/VLCKit.xcframework
# Папку сборки задаёт общая настройка Flutter, поэтому путь берём из его ответа.
log=$(flutter build macos --release </dev/null 2>&1) || { echo "$log"; exit 1; }
app=$(echo "$log" | sed -nE 's/.*Built (.*\.app).*/\1/p' | tail -1)
[[ -d $app ]] || { echo "$log"; exit 1; }
cp $tool $app/Contents/Resources/rqbit
chmod 755 $app/Contents/Resources/rqbit
# С постоянной подписью связка ключей не переспрашивает после каждой сборки.
who=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${who:--}" $app/Contents/Resources/rqbit
codesign --force --deep --sign "${who:--}" $app
codesign --verify --deep $app
echo "Готово: $app"
if [[ $1 == install ]]; then
  ditto $app /Applications/AxrTube.app
  echo "Стоит в «Программах»"
fi
