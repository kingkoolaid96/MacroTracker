"""Run with python3 tests/meadow.py from the repo root."""
import xml.etree.ElementTree as ET
from pathlib import Path


def luminance(value):
    channels = [int(value[i:i+2],16)/255 for i in (1,3,5)]
    return sum(w*(c/12.92 if c<=0.04045 else ((c+0.055)/1.055)**2.4)
               for w,c in zip((.2126,.7152,.0722),channels))


for folder in ('values','values-night'):
    data = Path('res',folder,'sunmeadow.xml')
    assert data.exists(), f'Missing {folder} palette'
    palette = {e.attrib['name'].removeprefix('sunmeadow_'):e.text for e in ET.parse(data).getroot()}
    for fg,bg in [('on_action','action'),('on_action','pressed'),('ink','selected')]+[
        (text,surface) for text in ('ink','muted','action','warning','error','focus','protein_text','carbs_text','fat_text','fiber_text')
        for surface in ('surface','canvas')]:
        a,b=sorted(map(luminance,(palette[fg],palette[bg])))
        assert (b+.05)/(a+.05)>=4.5,(folder,fg,bg,(b+.05)/(a+.05))
    print(folder,'contrast passed')

# The shared Diary/Recent row should emphasize only the portion, not the separator or macros.
row = Path('src/ui/FoodRow.kt').read_text()
for style in ('ForegroundColorSpan(ink)', 'StyleSpan(Typeface.BOLD)', 'RelativeSizeSpan(15f / 13f)'):
    assert f'detail.setSpan({style}, 0, portionEnd, flags)' in row, style
assert 'val portionEnd = food.portionLabel().length' in row
assert 'description.label(detail, 13, dim)' in row
