cd "$(dirname "$0")"; out=$1; shift; NODE_PATH=/opt/node-tools/node_modules node view.js "$@" && montage $(printf '%s.png ' "$@") -tile 2x -geometry 960x560+4+4 $out.jpg 2>/dev/null || python3 - $out "$@" <<'P'
import sys
from PIL import Image
o,n=sys.argv[1],sys.argv[2:]
S=Image.new('RGB',(1936,568*((len(n)+1)//2)))
for i,a in enumerate(n): S.paste(Image.open(a+'.png').resize((960,560)),(4+i%2*968,4+i//2*568))
S.save(o+'.jpg')
P
