import sys,glob
from PIL import Image
o,c=sys.argv[1],int(sys.argv[2]);fs=[f for a in sys.argv[3:] for f in sorted(glob.glob('png/'+a+'*.png'))]
im=[Image.open(f).convert('RGB') for f in fs];w,h=im[0].size
s=Image.new('RGB',(w*c,h*((len(im)+c-1)//c)))
for i,m in enumerate(im): s.paste(m,(i%c*w,i//c*h))
s.save(o)
