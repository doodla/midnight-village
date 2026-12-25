import sys

import cv2

for f in sys.argv[1:]:
    im = cv2.imread(f)
    if im is None:
        continue
    im = cv2.resize(im, None, fx=3, fy=3, interpolation=cv2.INTER_CUBIC)
    try:
        t, _, _ = cv2.QRCodeDetector().detectAndDecode(im)
    except cv2.error:
        t = ""
    if t:
        print(f, t)
