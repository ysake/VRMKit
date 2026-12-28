"""Compare aligned sRGB PNGs. Use the union of foregrounds so missing geometry counts."""
import argparse
import json
import numpy as np
from PIL import Image


def read(path):
    with Image.open(path) as image:
        return np.asarray(image.convert("RGB"), dtype=np.float64)


def measure(a, b):
    if a.shape != b.shape:
        raise ValueError("capture sizes differ")
    fa, fb = (x.max(axis=2) > 8 for x in (a,b))
    mask = fa | fb
    if not fa.any() or not fb.any():
        raise ValueError("empty frame")
    # Non-overlapping 8x8 luminance SSIM, weighted by foreground coverage.
    def blocks(x):
        h,w=x.shape
        return x.reshape(h//8,8,w//8,8).transpose(0,2,1,3).reshape(-1,64)
    x,y=(blocks(i @ [.2126,.7152,.0722]) for i in (a,b))
    mx,my=x.mean(1),y.mean(1)
    cov=((x-mx[:,None])*(y-my[:,None])).mean(1)
    c1,c2=2.55**2,7.65**2
    ssim=((2*mx*my+c1)*(2*cov+c2))/((mx**2+my**2+c1)*(x.var(1)+y.var(1)+c2))
    return dict(mae=round(float(np.abs(a-b)[mask].mean()),3),
                coverage_iou=round(float((fa & fb).sum()/mask.sum()),5),
                block_ssim=round(float(np.average(ssim,weights=blocks(mask).sum(1))),5))


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference")
    parser.add_argument("candidate",nargs="+")
    args=parser.parse_args()
    reference=read(args.reference)
    for candidate in args.candidate:
        print(json.dumps(dict(candidate=candidate,**measure(reference,read(candidate)))))
