# Writes index.html from page.html: puts in the drips, so their shapes live in one place.
import random, pathlib
def drips(seed, spots, band):
    r = random.Random(seed); out = []
    for x, w, h in spots:
        out.append(f'<i style="left:{x}%;width:{w}px;height:{h+band}px;--t:{r.uniform(3.2,7):.1f}s;--d:{r.uniform(0,1.2):.1f}s"></i>')
    return "".join(out)
top = [(1.5,16,120),(4,26,250),(7.2,13,90),(10.5,20,170),(14,11,60),(20,14,40),(27,10,26),(36,12,34),(63,11,30),(72,14,44),(79,10,28),(85,18,110),(88.5,12,70),(91.5,24,290),(95,14,150),(98,20,210)]
mid = [(2,18,90),(6,28,190),(11,14,70),(17,22,140),(24,12,50),(31,20,110),(38,14,60),(45,26,170),(52,13,60),(58,19,120),(65,12,46),(71,24,200),(78,15,80),(84,20,130),(90,13,56),(95,26,220)]
p = pathlib.Path(__file__).parent
s = (p/"page.html").read_text().replace("{{TOP}}", drips(4, top, 16)).replace("{{MID}}", drips(9, mid, 30))
(p/"index.html").write_text(s)
