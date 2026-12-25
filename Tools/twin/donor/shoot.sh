#!/bin/zsh
# Снимает экраны версии на Swift прямо на Mac, без iPhone и симулятора.
#   Tools/twin/donor/shoot.sh <папка для снимков>
# Настоящее приложение не меняется: собирается его копия, данные лежат в отдельной временной папке.
set -e
cd ${0:a:h}; root=${PWD:h:h:h}; shots=${1:a}
mkdir -p .work
rsync -a --delete --exclude .build --exclude Tests $root/AxrTube/ .work/AxrTube/
# Тестов в копии нет, а закачки под присмотром системы на Mac не бывает.
python3 - <<'P'
import pathlib, re
package = pathlib.Path(".work/AxrTube/Package.swift")
text = package.read_text()
start = text.index("    } + [\n        .testTarget(")
package.write_text(text[:start] + "    }\n)\n")
marathon = pathlib.Path(".work/AxrTube/Sources/AxrTube/Services/DownloadMarathon.swift")
text = marathon.read_text()
text = text.replace("BGContinuedProcessingTaskRequest(identifier: Self.id, title: \"Докачиваю ролики\", subtitle: Self.line(overview))",
                    "BGProcessingTaskRequest(identifier: Self.id)")
text = text.replace("BGContinuedProcessingTask", "BGProcessingTask")
text = re.sub(r"\n[^\n]*task\.(progress|updateTitle)[^\n]*", "", text)
marathon.write_text(text)
P
xcodebuild -scheme Donor -destination 'platform=macOS,variant=Mac Catalyst' -derivedDataPath .work/build -jobs 6 \
  COMPILER_INDEX_STORE_ENABLE=NO ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO \
  'OTHER_SWIFT_FLAGS=$(inherited) -Xfrontend -disable-availability-checking -Xfrontend -import-module -Xfrontend CoreAudio' \
  build > .work/build.log 2>&1 || { grep -E 'error:' .work/build.log | sort -u | head -20; exit 1; }
app=.work/Donor.app; rm -rf $app; mkdir -p $app/Contents/MacOS
cp .work/build/Build/Products/Debug-maccatalyst/Donor $app/Contents/MacOS/
cat > $app/Contents/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Donor</string><key>CFBundleIdentifier</key><string>app.axrtube.donor</string>
<key>CFBundleName</key><string>AxrTube, образец</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string><key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>ru</string><key>CFBundleLocalizations</key><array><string>ru</string></array>
<key>UIDeviceFamily</key><array><integer>2</integer></array><key>LSMinimumSystemVersion</key><string>26.0</string>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>UILaunchScreen</key><dict/>
</dict></plist>
P
codesign -s - -f $app 2>/dev/null
# Короткий по размеру, но десятиминутный беззвучный ролик: плеер образца играет по-настоящему.
[ -f .work/media/clip.m4a ] || { mkdir -p .work/media
  ffmpeg -v error -y -f lavfi -i color=c=0x30506a:s=640x360:r=2 -f lavfi -i anullsrc=r=44100:cl=stereo -t 600 -c:v libx264 -pix_fmt yuv420p \
    -c:a aac -b:a 16k -movflags +faststart .work/media/clip.mp4
  ffmpeg -v error -y -i .work/media/clip.mp4 -vn -c copy -movflags +dash+global_sidx -frag_duration 10000000 .work/media/clip.m4a; }
python3 ../media.py .work/media 8765 & server=$!
home=$(mktemp -d); trap 'kill $server 2>/dev/null; rm -rf "${home:?}"; for half in 1 2; do defaults delete app.axrtube.donor$half >/dev/null 2>&1 || true; done' EXIT
# Два окна снимают по половине экранов. Папки и настройки у каждого свои.
for half in 1 2; do
  copy=.work/Donor$half.app; rm -rf "${copy:?}"; cp -Rc $app $copy
  plutil -replace CFBundleIdentifier -string app.axrtube.donor$half $copy/Contents/Info.plist; codesign -s - -f $copy 2>/dev/null
  mkdir -p $home/$half/Library/{Caches,Preferences,Application\ Support}
  CFFIXED_USER_HOME=$home/$half HOME=$home/$half AXR_HALF=$half AXR_CONTRACTS=$root/contracts AXR_SHOTS=$shots AXR_MEDIA=$PWD/.work/media \
    SWIFTUI_VIEW_DEBUG=287 $copy/Contents/MacOS/Donor -AppleLanguages '(ru)' -AppleLocale ru_RU &
  windows+=($!)
done
wait $windows
