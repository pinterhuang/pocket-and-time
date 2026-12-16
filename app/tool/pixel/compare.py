import sys, glob, os
import numpy as np
from PIL import Image
d = sys.argv[1]
worst = 0
for cf in sorted(glob.glob(os.path.join(d, 'chrome*.png'))):
    i = os.path.basename(cf)[6:-4]
    a = Image.open(cf).convert('RGB'); b = Image.open(os.path.join(d, f'flutter{i}.png')).convert('RGB')
    if a.size != b.size:
        print(f'case {i}: size chrome={a.size} flutter={b.size}'); a = a.crop((0, 0, b.size[0], b.size[1])) if a.size[0]>=b.size[0] and a.size[1]>=b.size[1] else a
    A = np.asarray(a).astype(int); B = np.asarray(b).astype(int)
    h = min(A.shape[0], B.shape[0]); w = min(A.shape[1], B.shape[1]); A = A[:h,:w]; B = B[:h,:w]
    diff = np.abs(A - B).max(axis=2)
    ink = (np.abs(A - 255).max(axis=2) > 8) | (np.abs(B - 255).max(axis=2) > 8)
    n_big = int((diff > 48).sum()); n_any = int((diff > 8).sum())
    print(f'case {i}: ink px={int(ink.sum())}  diff>8: {n_any} ({100*n_any/max(1,ink.sum()):.2f}% of ink)  diff>48: {n_big}  mean|d| on ink={diff[ink].mean():.2f}  max={diff.max()}')
    worst = max(worst, 100*n_big/max(1,ink.sum()))
    Image.fromarray((np.clip(diff*4,0,255)).astype('uint8')).save(os.path.join(d, f'diff{i}.png'))
print('worst >48 diff % of ink:', round(worst,3))
