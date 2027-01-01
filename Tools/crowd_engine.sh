#!/bin/zsh
# Кто из людей говорит: blood-stt (Apache-2.0) на языке Blood. Версии и суммы в engines.json.
# Без слов готовит Android, со словом iphone — iPhone: там библиотеку вшивает в себя `voice_engine.sh`.
# Модель NVIDIA Nemotron 3 Diarization (OpenMDW-1.1) приложение скачивает само, по просьбе человека.
# Сборщик весит 240 МБ и нужен только здесь. Готовое второй раз не трогает.
set -e
tools=${0:A:h}
cd "$tools/../AxrTubeFlutter"
root=$PWD
about() { plutil -extract "$1.$2" raw "$tools/engines.json"; }

mark=$(cat native/voices/package.blood native/voices/voices/*.blood $tools/crowd_engine.sh | shasum -a 256 | cut -c1-12)
ready=$root/build/tools/AxrVoices-$(about blood-stt version | cut -c1-8)-$(about blood version)-$mark${1:+-$1}
if [[ ! -d $ready ]]; then
  kit=$root/build/tools/blood-$(about blood version)
  if [[ ! -d $kit ]]; then
    link=$(about blood link)
    curl -fL --retry 3 --silent --show-error -o $kit.tgz "${link//\{version\}/$(about blood version)}"
    [[ $(shasum -a 256 $kit.tgz | cut -d' ' -f1) == $(about blood sha256) ]] || { echo "Сумма не совпала: blood"; exit 1; }
    mkdir -p $kit.new
    tar -xzf $kit.tgz -C $kit.new
    mv $kit.new $kit
    rm $kit.tgz
  fi
  source=$root/build/tools/blood-stt
  if [[ $(git -C $source rev-parse HEAD 2>/dev/null) != $(about blood-stt version) ]]; then
    rm -rf $source
    git init -q $source
    git -C $source fetch -q --depth 1 "$(about blood-stt link)" "$(about blood-stt version)"
    git -C $source checkout -q FETCH_HEAD
  fi
  work=$ready.work
  rm -rf $work
  mkdir -p $work/code
  cp -R $source/ears native/voices/package.blood native/voices/voices $work/code/
  export BLOOD_TOOLCHAIN=local BLOOD_OFFLINE=1 PATH="$(echo ${ANDROID_HOME:-$HOME/Library/Android/sdk}/ndk/*(n[-1]))/toolchains/llvm/prebuilt/darwin-x86_64/bin:$PATH"
  cd $work/code
  if [[ $1 == iphone ]]; then
    # iOS 26 ставится на процессоры от A13: все они умножают байты вчетверо быстрее.
    sed -i '' "s/SDOT: bool = .*/SDOT: bool = true/" ears/cpu.blood
    BLOOD_CPU=apple-a13 $kit/blood build . --release --offline --target ios-arm64 --emit staticlib -o $work/libaxr_voices.a
  else
    # Процессоры с 2018 года умножают байты вчетверо быстрее: для них отдельная библиотека.
    for name cpu sdot in libaxr_voices generic false libaxr_voices_fast cortex-a75 true; do
      sed -i '' "s/SDOT: bool = .*/SDOT: bool = $sdot/" ears/cpu.blood
      BLOOD_CPU=$cpu $kit/blood build . --release --offline --target android-arm64 --emit cdylib -o $work/$name.so
      llvm-strip --strip-unneeded $work/$name.so
    done
  fi
  cd $root
  rm -r $work/code
  mv $work $ready
fi
if [[ $1 == iphone ]]; then
  ln -sfn $ready build/tools/AxrVoices-iphone
  echo "Различение голосов для iPhone готово"
  exit
fi
mkdir -p android/app/src/main/jniLibs/arm64-v8a
cp $ready/*.so android/app/src/main/jniLibs/arm64-v8a/
echo "Различение голосов готово"
