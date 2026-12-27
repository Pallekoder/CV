# sheet.sh out a b c d : 2x2 montage
python3 - "$@" <<'P'
import sys
from PIL import Image
o=sys.argv[1];n=sys.argv[2:]
W=Image.new('RGB',(1920,600*((len(n)+1)//2)))
for i,x in enumerate(n): W.paste(Image.open('stage_%02d.png'%int(x)).resize((960,600)),((i%2)*960,(i//2)*600))
W.save(o)
P
