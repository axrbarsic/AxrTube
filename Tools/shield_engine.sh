#!/bin/zsh
# Движок блокировки рекламы Brave (adblock-rust, MPL-2.0) для браузера: iPhone, Mac (там идут проверки) и Android.
# Собирается из исходников, версия в engines.json и native/shield/Cargo.toml. Готовое второй раз не трогает.
# Нужны Rust из rustup и Android NDK.
set -e
tools=${0:A:h}
cd "$tools/../AxrTubeFlutter"
root=$PWD
source=$root/native/shield
mark=$(cat $source/Cargo.toml $source/Cargo.lock $source/src/*.rs $source/include/AxrShield/* $tools/shield_engine.sh | shasum -a 256 | cut -c1-12)
engine=$root/build/tools/AxrShield-$mark
robot=aarch64-linux-android
if [[ ! -f $engine/libaxr_shield.so ]]; then
  rustup target add aarch64-apple-ios aarch64-apple-darwin $robot >/dev/null 2>&1
  bin=${$(rustup which cargo):h}
  ndk=$(echo ${ANDROID_HOME:-$HOME/Library/Android/sdk}/ndk/*(n[-1]))/toolchains/llvm/prebuilt/darwin-x86_64/bin
  export PATH="$bin:$ndk:$PATH" CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-$root/build/tools/rust}
  export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER=aarch64-linux-android24-clang
  mkdir -p $engine/work
  cd $source
  frame=()
  for target sdk system least in aarch64-apple-ios iphoneos ios 26.0 aarch64-apple-darwin macosx macos 14.0; do
    IPHONEOS_DEPLOYMENT_TARGET=26.0 MACOSX_DEPLOYMENT_TARGET=14.0 cargo rustc --locked --lib --release --target $target --crate-type staticlib
    # В приложении уже есть движок торрентов, тоже на Rust. Наружу выпускаем только свои имена, иначе они перепутаются.
    mkdir -p $engine/work/$system
    grep -oE 'axr_shield_[a-z]+' include/AxrShield/axr_shield.h | sort -u | sed 's/^/_/' > $engine/work/names
    xcrun --sdk $sdk ld -r -arch arm64 -platform_version $system $least $least -force_load $CARGO_TARGET_DIR/$target/release/libaxr_shield.a \
      -exported_symbols_list $engine/work/names -o $engine/work/$system/shield.o
    rm -f $engine/work/$system/libaxr_shield.a
    xcrun ar -crs $engine/work/$system/libaxr_shield.a $engine/work/$system/shield.o
    frame+=(-library $engine/work/$system/libaxr_shield.a -headers $source/include)
  done
  rm -rf $engine/AxrShield.xcframework
  xcodebuild -create-xcframework $frame -output $engine/AxrShield.xcframework >/dev/null
  # Новым телефонам нужны страницы памяти по 16 КБ.
  # Файл для Android общедоступный: домашней папке внутри делать нечего.
  RUSTFLAGS="--remap-path-prefix=$HOME=/build -C link-arg=-Wl,-z,max-page-size=16384 -C link-arg=-Wl,--build-id=none" \
    cargo rustc --locked --lib --release --target $robot --crate-type cdylib
  llvm-strip --strip-unneeded $CARGO_TARGET_DIR/$robot/release/libaxr_shield.so -o $engine/libaxr_shield.so
  rm -r $engine/work
  cd $root
fi
mkdir -p ios/WebStage/Vendor android/app/src/main/jniLibs/arm64-v8a
ln -sfn $engine/AxrShield.xcframework ios/WebStage/Vendor/AxrShield.xcframework
cp $engine/libaxr_shield.so android/app/src/main/jniLibs/arm64-v8a/
echo "Движок блокировки рекламы готов"
