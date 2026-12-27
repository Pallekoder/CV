import sys
from PIL import Image
out,cols,names=sys.argv[1],int(sys.argv[2]),sys.argv[3:]
ims=[Image.open(f'png/{n}.png').convert('RGB') for n in names]
w,h=ims[0].size; r=-(-len(ims)//cols)
o=Image.new('RGB',(w*cols,h*r))
for i,m in enumerate(ims): o.paste(m,((i%cols)*w,(i//cols)*h))
o.save(out)
