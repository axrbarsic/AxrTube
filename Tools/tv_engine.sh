#!/bin/zsh
# Движок торрентов для телевизора: тот же rqbit с той же правкой, что на iPhone, только отдельной программой внутри APK.
# Android разрешает запускать программы лишь из папки библиотек, поэтому имя у неё как у библиотеки.
# Готовое второй раз не трогает. Нужны Rust и Android NDK.
set -e
tools=${0:A:h}
cd "$tools/../AxrTubeFlutter"
root=$PWD
source=$root/ios/TorrentEngine
target=armv7-linux-androideabi
mark=$(cat $source/Cargo.toml $source/Cargo.lock $source/src/*.rs $source/*.patch $tools/tv_engine.sh | shasum -a 256 | cut -c1-12)
engine=$root/build/tools/AxrTorrentsTv-$mark
if [[ ! -f $engine/libaxr_torrents_tv.so ]]; then
  cd $source
  rustup target add $target
  bin=${$(rustup which cargo):h}
  ndk=$(echo ${ANDROID_HOME:-$HOME/Library/Android/sdk}/ndk/*(n[-1]))/toolchains/llvm/prebuilt/darwin-x86_64/bin
  export PATH="$bin:$ndk:$PATH" CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$root/build/tools/rust}
  export CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER=armv7a-linux-androideabi24-clang
  export CC_armv7_linux_androideabi=armv7a-linux-androideabi24-clang CXX_armv7_linux_androideabi=armv7a-linux-androideabi24-clang++
  export AR_armv7_linux_androideabi=llvm-ar RANLIB_armv7_linux_androideabi=llvm-ranlib
  cargo fetch --locked --target $target
  original=$(cargo metadata --locked --format-version 1 | python3 -I -c 'import json, os, sys
print(next(os.path.dirname(p["manifest_path"]) for p in json.load(sys.stdin)["packages"] if p["name"] == "librqbit"))')
  mkdir -p $engine/crate
  cp -R $original $engine/rqbit
  chmod -R u+w $engine/rqbit
  patch -s -p1 -d $engine/rqbit < $source/rqbit.patch
  cp -R ${original:h}/librqbit-tracker-comms-${original##*-} $engine/trackers
  chmod -R u+w $engine/trackers
  patch -s -p1 -d $engine/trackers < $source/trackers.patch
  cp -R Cargo.toml Cargo.lock src include $engine/crate
  cd $engine/crate
  cargo build --release --target $target --bin axr_torrents \
    --config "patch.crates-io.librqbit.path='$engine/rqbit'" --config "patch.crates-io.librqbit-tracker-comms.path='$engine/trackers'"
  cp $CARGO_TARGET_DIR/$target/release/axr_torrents $engine/libaxr_torrents_tv.so
  rm -r $engine/crate $engine/rqbit $engine/trackers
fi
mkdir -p $root/android/app/src/main/jniLibs/armeabi-v7a
cp $engine/libaxr_torrents_tv.so $root/android/app/src/main/jniLibs/armeabi-v7a/
echo "Движок для телевизора готов"
