#!/bin/bash
# Apre l'app nel simulatore nelle varie schermate e salva le immagini.
OUT="$1"; FOTO="$PWD/tools/foto"; B=com.stefanomascia.proaicamera
APP=$(ls -d build-sim/Build/Products/*-iphonesimulator/ProAICamera.app | head -1)
DEV=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
c=[(k,x) for k,v in d.items() if 'iOS' in k for x in v if x['name'].startswith('iPhone')]
c.sort(key=lambda t:(t[0],'Pro' in t[1]['name'] and 'Max' not in t[1]['name']))
print(c[-1][1]['udid']); print(c[-1][0],c[-1][1]['name'],file=sys.stderr)")
xcrun simctl boot "$DEV"; xcrun simctl bootstatus "$DEV" -b > /dev/null
xcrun simctl install "$DEV" "$APP"
xcrun simctl privacy "$DEV" grant photos-add $B
schermo() { # nome, secondi, argomenti...
  local n="$1" s="$2"; shift 2
  xcrun simctl terminate "$DEV" $B 2>/dev/null
  xcrun simctl launch --stdout="$OUT/log-$n.txt" --stderr="$OUT/err-$n.txt" "$DEV" $B "$@" -salvaInFoto NO
  sleep "$s"
  xcrun simctl io "$DEV" screenshot --type=jpeg "$OUT/s-$n.jpg" > /dev/null 2>&1
}
P="$FOTO/palazzo.jpg"
if [ "$PARTE" != "editor" ]; then
  schermo camera 14 -foto "$P"
  xcrun simctl terminate "$DEV" $B
  xcrun simctl launch "$DEV" $B -foto "$P" -prova allinea -salvaInFoto NO; for i in 1 2 3 4 5; do sleep 9; xcrun simctl io "$DEV" screenshot --type=jpeg "$OUT/s-allinea$i.jpg" >/dev/null 2>&1; done
  schermo formato 14 -foto "$P" -formato 4:5
  schermo macro 30 -foto "$P" -macro NO -prova fuoco
  schermo pro 40 -foto "$P" -prova pro
  schermo posa 40 -foto "$FOTO/caffe.jpg" -prova posa -posa fianco
  schermo impostazioni 40 -foto "$P" -prova impostazioni
fi
if [ "$PARTE" != "camera" ]; then
  mkdir -p "$RUNNER_TEMP/miste" && cp "$FOTO"/*.jpg "$RUNNER_TEMP/miste/" && cp raw/lineare.dng "$RUNNER_TEMP/miste/z1.dng" 2>/dev/null
  schermo libreria 50 -foto "$P" -importa "$RUNNER_TEMP/miste"
  schermo raw 45 -foto "$P" -importa "$RUNNER_TEMP/miste" -scheda look -indice 0
  schermo raw-luce 26 -foto "$P" -importa "$RUNNER_TEMP/miste" -scheda luce -indice 0
  i=1
  for s in look colore effetti ritaglio cornice; do schermo "ed-$s" 22 -foto "$P" -importa "$RUNNER_TEMP/miste" -scheda $s -indice $i; i=$((i % 4 + 1)); done
fi
xcrun simctl spawn "$DEV" log show --last 12m --predicate 'process == "ProAICamera" AND messageType >= 16' --style compact 2>/dev/null | tail -80 > "$OUT/registro.txt"
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i proai && cp ~/Library/Logs/DiagnosticReports/*roAI* "$OUT/" 2>/dev/null
rm -f "$OUT"/err-*.txt; find "$OUT" -name 'log-*.txt' -size 0 -delete; true
