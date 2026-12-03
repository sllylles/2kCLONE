#!/bin/bash
# usage: tools/shots.sh outdir WxH scenario...
OUT=$1; RES=$2; shift 2
for sc in "$@"; do
  timeout 180 xvfb-run -a -s "-screen 0 1080x1920x24" /opt/godot/Godot_v4.3-stable_linux.x86_64 --rendering-driver opengl3 --resolution $RES res://tools/shot.tscn -- out=$OUT scenario=$sc 2>&1 | grep -E "SCRIPT ERROR|saved|at: .*\.gd" -A1 | grep -v "^--"
done
python3 - "$OUT" "$@" <<'PY'
import sys
from PIL import Image
out=sys.argv[1]; ims=[Image.open(f'{out}/shot_{n}.png') for n in sys.argv[2:]]
w=Image.new('RGB',(sum(i.width for i in ims),max(i.height for i in ims))); x=0
for i in ims: w.paste(i,(x,0)); x+=i.width
w.save(f'{out}/cmp.png')
PY
