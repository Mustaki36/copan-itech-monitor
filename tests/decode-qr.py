import sys,json,cv2,numpy as np,cairosvg
rows=json.load(sys.stdin)
assert len(rows)==70
for row in rows:
    png=cairosvg.svg2png(bytestring=row["svg"].encode(),output_width=420,output_height=420)
    image=cv2.imdecode(np.frombuffer(png,np.uint8),cv2.IMREAD_COLOR)
    actual,_,_=cv2.QRCodeDetector().detectAndDecode(image)
    assert actual==row["url"], (row["url"],actual)
print("PASS 70 independent QR decodes")
