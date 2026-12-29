"""Build a local-only sbix color typeface with a monochrome outline for each symbol."""
from pathlib import Path
from collections import defaultdict
import math
import sys
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont,newTable
from fontTools.ttLib.tables.sbixGlyph import Glyph
from fontTools.ttLib.tables.sbixStrike import Strike
p=Path(sys.argv[1])
metrics=[int(l.split()[1]) for l in (p/'metrics.tsv').read_text().splitlines()]
chars='0123456789€.,−+%$£¥/'
def glyph_name(c):return f'uni{ord(c):04X}'
names=list(map(glyph_name,chars))
advance={n:w*10 for n,w in zip(names,metrics)}
# Trace the silhouette, never rely on transparent/blank glyphs on clients without sbix.
def simplify(seq,precision=5):
 if len(seq)<3:return seq
 (x,y),(u,v)=seq[0],seq[-1]
 dx,dy=u-x,v-y
 norm=max(1,math.hypot(dx,dy))
 e,k=max((abs(dx*(y-b)-dy*(x-a))/norm,i) for i,(a,b) in enumerate(seq[1:-1],1))
 return seq[:1]+seq[-1:] if e<=precision else simplify(seq[:k+1])[:-1]+simplify(seq[k:])
def contours(i,shift):
 raw=(p/f'{i}.rgba').read_bytes()[3::4]
 def inside(x,y):return x>=0 and y>=0 and x<300 and y<384 and raw[y*300+x]>154
 graph=defaultdict(list)
 for y in range(384):
  for x in range(300):
   if not inside(x,y):continue
   if not inside(x,y-1):graph[(x,y)].append((x+1,y))
   if not inside(x+1,y):graph[(x+1,y)].append((x+1,y+1))
   if not inside(x,y+1):graph[(x+1,y+1)].append((x,y+1))
   if not inside(x-1,y):graph[(x,y+1)].append((x,y))
 while graph:
  start=pos=next(iter(graph));seq=[]
  while True:
   x,y=pos;seq.append((round(shift+10*x/3),round(1100-10*y/3)))
   last=pos;pos=graph[pos].pop()
   if not graph[last]:del graph[last]
   if pos==start:break
  if len(seq)<27:continue
  mid=len(seq)//2
  yield simplify(seq[:mid+1])[:-1]+simplify(seq[mid:]+seq[:1])[:-1]
def path(i,name):
 pen=TTGlyphPen(None)
 # Reserve space for the full alpha halo and comma descender in client raster caches.
 # Both pairs of points have zero area.
 for x,y in ((0,-180),(advance[name]-1,1100)):
  pen.moveTo((x,y));pen.lineTo((x+1,y));pen.closePath()
 shift=round((advance[name]-1000)/2)+(50 if i==1 else 0)
 for loop in contours(i,shift):
  if len(loop)<3:continue
  pen.moveTo(loop[0])
  for pt in loop[1:]:pen.lineTo(pt)
  pen.closePath()
 return pen.glyph()
def make():
 f=FontBuilder(1200,isTTF=True)
 order=['.notdef']+names
 f.setupGlyphOrder(order)
 f.setupCharacterMap({ord(k):n for k,n in zip(chars,names)})
 glyfs={k:path(i,k) for i,k in enumerate(names)}
 glyfs['.notdef']=TTGlyphPen(None).glyph()
 f.setupGlyf(glyfs)
 f.setupHorizontalMetrics({name:(advance.get(name,600),getattr(g,'xMin',0)) for name,g in glyfs.items()})
 f.setupHorizontalHeader(ascent=1110,descent=-278,lineGap=0)
 f.setupOS2(sTypoAscender=1110,sTypoDescender=-278,sTypoLineGap=0,usWinAscent=1110,usWinDescent=278,
            sxHeight=650,sCapHeight=1000,usWeightClass=500,fsType=0)
 f.setupNameTable({'familyName':'Cumulus Figures','styleName':'Regular','uniqueFontIdentifier':'CumulusFigures-Regular-1.2',
 'fullName':'Cumulus Figures','psName':'CumulusFigures-Regular','version':'Version 1.200'})
 f.setupPost()
 f.setupMaxp()
 f.font['head'].fontRevision=1.2
 f.font['head'].created=f.font['head'].modified=3860352000
 f.font.recalcTimestamp=False
 tbl=f.font['sbix']=newTable('sbix')
 strike=Strike(ppem=180,resolution=72)
 for i,k in enumerate(names):
  x=0
  strike.glyphs[k]=Glyph(glyphName=k,originOffsetX=x,originOffsetY=0,graphicType='png ',imageData=(p/f'{i}.png').read_bytes())
 tbl.strikes[strike.ppem]=strike
 # Keep a separate strike tuned for smaller text at identical advances.
 small=Strike(ppem=84,resolution=72)
 for i,k in enumerate(names):
  small.glyphs[k]=Glyph(glyphName=k,originOffsetX=0,originOffsetY=0,graphicType='png ',imageData=(p/'small'/f'{i}.png').read_bytes())
 tbl.strikes[small.ppem]=small
 f.save(p/'CumulusFigures.ttf')
 f.font.flavor='woff2'
 f.save(p/'CumulusFigures.woff2')
 for ext in ['ttf','woff2']:
  pathfile=p/f'CumulusFigures.{ext}'
  check=TTFont(pathfile)
  assert set(check.getBestCmap().keys())==set(map(ord,chars))
  for n in names:
   assert check['glyf'][n].numberOfContours>0
   assert all(check['sbix'].strikes[x].glyphs[n].imageData for x in [84,180])
  print(pathfile.name,pathfile.stat().st_size)
make()
