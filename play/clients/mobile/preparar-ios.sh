#!/bin/bash
# Ajustes do projeto do Xcode gerado pelo Capacitor (rodado depois de cada "cap sync"):
# ícone, endereços http (o servidor na Tailnet), áudio com a chave do silencioso e em segundo plano
# (AirPlay e Picture in Picture), e a versão do app.
set -euo pipefail
cd "$(dirname "$0")"
RAIZ="$(cd ../../.. && pwd)"
APPD="ios/App/App"
PL="$APPD/Info.plist"
B=/usr/libexec/PlistBuddy
VERSAO="$(node -p "require('./package.json').version")"

cp "$RAIZ/marca/play/icone-quadrado-1024.png" "$APPD/Assets.xcassets/AppIcon.appiconset/AppIcon-512@2x.png"

$B -c "Delete :NSAppTransportSecurity" "$PL" 2>/dev/null || true
$B -c "Add :NSAppTransportSecurity dict" "$PL"
$B -c "Add :NSAppTransportSecurity:NSAllowsArbitraryLoads bool true" "$PL"
$B -c "Add :NSAppTransportSecurity:NSAllowsArbitraryLoadsInWebContent bool true" "$PL"
$B -c "Delete :NSLocalNetworkUsageDescription" "$PL" 2>/dev/null || true
$B -c "Add :NSLocalNetworkUsageDescription string 'Falar com o servidor do Calivix na rede de casa.'" "$PL"
# aba Ao vivo: imagem e som da placa de captura USB (iPad)
$B -c "Delete :NSCameraUsageDescription" "$PL" 2>/dev/null || true
$B -c "Add :NSCameraUsageDescription string 'Mostrar a imagem da placa de captura de vídeo na aba Ao vivo.'" "$PL"
$B -c "Delete :NSMicrophoneUsageDescription" "$PL" 2>/dev/null || true
$B -c "Add :NSMicrophoneUsageDescription string 'Tocar o som da placa de captura de vídeo na aba Ao vivo.'" "$PL"
$B -c "Delete :UIBackgroundModes" "$PL" 2>/dev/null || true
$B -c "Add :UIBackgroundModes array" "$PL"
$B -c "Add :UIBackgroundModes:0 string audio" "$PL"
$B -c "Set :CFBundleDisplayName 'Calivix'" "$PL" 2>/dev/null || $B -c "Add :CFBundleDisplayName string 'Calivix'" "$PL"
$B -c "Set :ITSAppUsesNonExemptEncryption false" "$PL" 2>/dev/null || $B -c "Add :ITSAppUsesNonExemptEncryption bool false" "$PL"

# vídeo com som mesmo com a chave do silencioso ligada, e continuando em segundo plano (AirPlay/PiP)
if ! grep -q AVAudioSession "$APPD/AppDelegate.swift"; then
  python3 - "$APPD/AppDelegate.swift" <<'PY'
import sys
p=sys.argv[1]; s=open(p).read()
s=s.replace('import Capacitor\n','import Capacitor\nimport AVFoundation\n',1)
s=s.replace('        // Override point for customization after application launch.\n','        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)\n',1)
open(p,'w').write(s)
PY
fi

# 2.0.30: margens seguras e zoom certos depois de girar o iPhone (nativo/giro.swift)
# (refeito a cada vez: tira o que uma versão anterior juntou e junta de novo)
python3 - "$APPD/AppDelegate.swift" nativo/giro.swift <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
i = s.find("\n// Calivix 2.0.30")
if i >= 0: s = s[:i + 1]
s = "".join(l for l in s.splitlines(True) if "calivix" not in l and "beginGeneratingDeviceOrientationNotifications" not in l)
if "import WebKit" not in s: s = s.replace("import Capacitor\n", "import Capacitor\nimport WebKit\n", 1)
obs = ("        UIDevice.current.beginGeneratingDeviceOrientationNotifications()\n"
       "        NotificationCenter.default.addObserver(self, selector: #selector(calivixGirou), name: UIDevice.orientationDidChangeNotification, object: nil)\n"
       "        NotificationCenter.default.addObserver(self, selector: #selector(calivixGirou), name: UIApplication.didBecomeActiveNotification, object: nil)\n"
       )
s = s.replace("        return true\n    }\n", obs + "        return true\n    }\n", 1)
novo = s.rstrip("\n") + "\n" + "".join(open(f).read() for f in sys.argv[2:])
open(p, "w").write(novo)
PY

# versão do app = versão do Calivix; o número da compilação sobe sozinho (TestFlight exige)
PROJ="ios/App/App.xcodeproj/project.pbxproj"
sed -i '' -E "s/MARKETING_VERSION = [^;]+;/MARKETING_VERSION = $VERSAO;/g" "$PROJ"
BUILD="$(date +%y%m%d%H%M)"
sed -i '' -E "s/CURRENT_PROJECT_VERSION = [^;]+;/CURRENT_PROJECT_VERSION = $BUILD;/g" "$PROJ"
sed -i '' -E "s/TARGETED_DEVICE_FAMILY = [^;]+;/TARGETED_DEVICE_FAMILY = \"1,2\";/g" "$PROJ"
echo "  projeto do iPhone/iPad ajustado (versão $VERSAO, compilação $BUILD)"
