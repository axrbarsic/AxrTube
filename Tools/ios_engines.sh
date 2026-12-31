#!/bin/zsh
# Готовит движки фильмов для iPhone: VLC скачивает, rqbit собирает из исходников. Запускать перед сборкой iPhone:
# готовое второй раз не трогает. Версии в engines.json. Нужен Rust: brew install rustup && rustup default stable.
set -e
tools=${0:A:h}
cd "$tools/../AxrTubeFlutter"
root=$PWD
mkdir -p build/tools ios/FilmStage/Vendor
about() { plutil -extract "$1.$2" raw "$tools/engines.json"; }

version=$(about mobilevlckit version)
vlc=$root/build/tools/MobileVLCKit-$version
if [[ ! -d $vlc/MobileVLCKit.xcframework ]]; then
  link=$(about mobilevlckit link)
  [[ -f $vlc.tar.xz ]] || { curl -fL --silent --show-error -o "$vlc.part" "${link//\{version\}/$version}"; mv "$vlc.part" "$vlc.tar.xz"; }
  [[ $(shasum -a 256 "$vlc.tar.xz" | cut -d' ' -f1) == $(about mobilevlckit sha256) ]] || { echo "VLC повреждён: удалите $vlc.tar.xz"; exit 1; }
  mkdir -p $vlc/all
  # Нужны только нынешние iPhone: без старых процессоров, симулятора и отладочных таблиц.
  tar xf $vlc.tar.xz -C $vlc/all --include '*/MobileVLCKit.xcframework/ios-arm64_armv7*/MobileVLCKit.framework/*'
  kit=$(echo $vlc/all/*/MobileVLCKit.xcframework/ios-arm64_armv7*/MobileVLCKit.framework(N[1]))
  lipo -thin arm64 "$kit/MobileVLCKit" -output $vlc/thin
  mv $vlc/thin "$kit/MobileVLCKit"
  chmod 755 "$kit/MobileVLCKit"
  xcodebuild -create-xcframework -framework "$kit" -output $vlc/MobileVLCKit.xcframework >/dev/null
  rm -r $vlc/all
  rm $vlc.tar.xz
fi
ln -sfn $vlc/MobileVLCKit.xcframework ios/FilmStage/Vendor/MobileVLCKit.xcframework

# Имя папки меняется вместе с обёрткой: правка в ней сама вызовет новую сборку.
source=$root/ios/TorrentEngine
mark=$(cat $source/Cargo.toml $source/Cargo.lock $source/src/*.rs $source/include/* $source/*.patch | shasum -a 256 | cut -c1-12)
engine=$root/build/tools/AxrTorrents-$mark
if [[ ! -d $engine/AxrTorrents.xcframework ]]; then
  cd $source
  # Rust из rustup, а не случайный cargo из PATH: только у него есть сборка для iPhone.
  rustup target add aarch64-apple-ios
  bin=${$(rustup which cargo):h}
  export PATH="$bin:$PATH" CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$root/build/tools/rust} IPHONEOS_DEPLOYMENT_TARGET=26.0
  cargo fetch --locked --target aarch64-apple-ios
  # В одной зависимости iPhone забыли: там, где код проверяет Mac, годится любая система Apple.
  sockets=$(cargo metadata --locked --format-version 1 | python3 -I -c 'import json, os, sys
print(next(os.path.dirname(p["manifest_path"]) for p in json.load(sys.stdin)["packages"] if p["name"] == "librqbit-dualstack-sockets"))')
  mkdir -p $engine
  cp -R $sockets $engine/sockets
  sed -i '' 's/target_os = "macos"/target_vendor = "apple"/' $engine/sockets/src/bind_device.rs
  # Просмотр без закачки: rqbit сам просмотренное не стирает.
  cp -R ${sockets:h}/librqbit-$(about librqbit version) $engine/rqbit
  chmod -R u+w $engine/rqbit
  patch -s -p1 -d $engine/rqbit < $source/rqbit.patch
  # Потеряв во сне сеть, приём ответов трекеров крутился без остановки, и iPhone закрывал приложение.
  cp -R ${sockets:h}/librqbit-tracker-comms-$(about librqbit version) $engine/trackers
  chmod -R u+w $engine/trackers
  patch -s -p1 -d $engine/trackers < $source/trackers.patch
  # Свой список версий сборка не должна переписать, поэтому идёт в копии.
  mkdir -p $engine/crate
  cp -R Cargo.toml Cargo.lock src include $engine/crate
  cd $engine/crate
  cargo rustc --lib --release --target aarch64-apple-ios --crate-type staticlib \
    --config "patch.crates-io.librqbit-dualstack-sockets.path='$engine/sockets'" \
    --config "patch.crates-io.librqbit.path='$engine/rqbit'" \
    --config "patch.crates-io.librqbit-tracker-comms.path='$engine/trackers'"
  xcodebuild -create-xcframework -library $CARGO_TARGET_DIR/aarch64-apple-ios/release/libaxr_torrents.a \
    -headers $source/include -output $engine/AxrTorrents.xcframework >/dev/null
  rm -r $engine/crate $engine/sockets $engine/rqbit $engine/trackers
  cd $root
fi
ln -sfn $engine/AxrTorrents.xcframework ios/FilmStage/Vendor/AxrTorrents.xcframework
$tools/shield_engine.sh
$tools/voice_engine.sh iphone
echo "Движки для iPhone готовы"
