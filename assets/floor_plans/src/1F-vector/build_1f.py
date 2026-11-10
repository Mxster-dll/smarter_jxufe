from pathlib import Path
import xml.etree.ElementTree as E
import math

OUT = Path(__file__).parent
NS = 'http://www.w3.org/2000/svg'
E.register_namespace('', NS)
root = E.Element('svg', xmlns=NS, width='1500', height='2800', viewBox='0 0 1500 2800', role='img', **{'aria-labelledby':'title description'})
def el(tag, parent=root, **a):
    return E.SubElement(parent, tag, {k.replace('_','-'):str(v) for k,v in a.items()})
el('title', id='title').text = '第三教学楼 1F 平面图 · 矢量重绘试版'
el('desc', id='description').text = '依据1F原图重绘，扫描图仅辅助核对。规整后的示意图，非测绘或施工图。地砖网格17单位示意600毫米，不保证全图统一实际比例。报告厅顶部原图有疑似遮挡，保留可见空白；座位、门窗、楼梯和洁具为示意，数量和尺寸不可用于工程。方向沿用原图：上西、右北、下东、左南。'
el('metadata').text = 'Source: ../1F原图.jpg; cross-check: ../1F扫描.jpg. Version: 1.5 visible wall-pier audit. Source-visible isolated squares, wall-attached piers, corner returns and the thicker M3112/M3114 partition are modeled in a separate structural layer. Structure-piece counts are not engineering column counts; dimensions and placement remain photo estimates. White window-like intervals are not filled as solid walls. 154 individually observed short dark marks across both halls, both longitudinal corridors and the upper entrance landing are modeled as 500 x 600 mm light tile plus 100 x 600 mm dark tile within the unchanged 600 x 600 mm module. Inlay placement and the side of the joint are photo estimates, not surveyed. Existing regularized building geometry is retained, including its approximate tile counts. The lower right corridor is anchored separately below the erased source area. Erased or occluded marks are not extrapolated; the wide main-entrance bars remain unclassified. Teal denotes dark floor material, not its physical color. No embedded raster. Tile reference: 600 x 600 mm; drawing cell: 17 x 17 units; joint-grid origin: (480,403). Dark floor bands delimit the two longitudinal corridors, two halls and the entrance landing; they are not obstacle walls. Room-side walls adjoin the continuous floor bands. Only the walls stop at door openings. Door ranges are manually estimated from visible changes in wall width in the photograph, not surveyed dimensions. The entrance parallel dark strips remain unclassified. Room boundaries manually regularized. No inferred missing room labels.'
def group(name): return el('g', id=name)
def rect(g,x,y,w,h,fill='none',stroke='#171b1c',sw=5,**a): return el('rect',g,x=x,y=y,width=w,height=h,fill=fill,stroke=stroke,stroke_width=sw,**a)
def path(g,d,fill='none',stroke='#171b1c',sw=4,**a): return el('path',g,d=d,fill=fill,stroke=stroke,stroke_width=sw,stroke_linejoin='miter',**a)
def line(g,x,y,xx,yy,sw=3,stroke='#171b1c'): return el('line',g,x1=x,y1=y,x2=xx,y2=yy,stroke=stroke,stroke_width=sw)
def text(g,x,y,s,size=28,fill='#171b1c',weight='400',family='Microsoft YaHei, Noto Sans CJK SC, sans-serif'):
    t=el('text',g,x=x,y=y,fill=fill,font_size=size,font_family=family,font_weight=weight,text_anchor='middle',dominant_baseline='middle');t.text=s;return t

defs=el('defs')
TILE = 17
GRID_X, GRID_Y = 480, 403
# Anchor joint lines to the building lattice, not the SVG canvas origin.
p=el('pattern',defs,id='tiles',x=GRID_X,y=GRID_Y,width=TILE,height=TILE,patternUnits='userSpaceOnUse')
rect(p,0,0,TILE,TILE,'#fff','none',0)
path(p,f'M{TILE} 0H0V{TILE}',stroke='#404746',sw=1.35)

def grid_vertex(x,y):
    assert (x-GRID_X) % TILE == 0, ('off-grid x',x)
    assert (y-GRID_Y) % TILE == 0, ('off-grid y',y)

tile_boundaries=[]
def tiled_rect(parent,name,x,y,w,h):
    grid_vertex(x,y)
    grid_vertex(x+w,y+h)
    tile_boundaries.append((name,[(x,y),(x+w,y),(x+w,y+h),(x,y+h)]))
    rect(parent,x,y,w,h,'url(#tiles)','none',0,id=name,
         data_tile_columns=w//TILE,data_tile_rows=h//TILE)

def tiled_polygon(parent,name,points):
    for x,y in points:grid_vertex(x,y)
    tile_boundaries.append((name,points))
    path(parent,'M'+' L'.join(f'{x} {y}' for x,y in points)+' Z',
         'url(#tiles)','none',0,id=name)
rect(root,0,0,1500,2800,'#fff','none',0)
g=group('floor-heading')
rect(g,647,80,205,200,'#311e23','none',0,rx=24)
text(g,750,184,'1F',123,'#fff','800')
g=group('corridors-tile-reference')
# Whole-cell edges share one phase and one scale, including across junctions.
for name,box in [
    ('left-corridor',(480,760,51,1649)),
    ('upper-cross-corridor',(531,930,561,153)),
    ('upper-entry-landing',(531,794,204,136)),
    ('lower-cross-corridor',(531,2222,561,153)),
    ('main-entry-floor',(548,2375,544,153)),
]:tiled_rect(g,name,*box)
# The source shows a one-column setback below the small upper stair.
# One continuous outline avoids a false transverse wall at the 6-to-3 transition.
tiled_polygon(g,'right-corridor',[
    (1092,403),(1211,403),(1211,539),(1194,539),
    (1194,726),(1143,726),(1143,2375),(1092,2375),
])
# Individually observed source marks, not a procedural repeating pattern.
# Vertical coordinates name a joint, not necessarily the occupied tile's right edge.
# Corridor joint 2 belongs to column 3's LEFT edge; joint 1 to column 1's RIGHT edge.
# Horizontal coordinates continue to name the bottom joint.
inlay_layouts={
    'upper-cross-corridor':{
        'origin':(531,930),'size':(33,9),'expected':28,
        'source':'reference-upper-cross.png',
        'vertical':[(1,1),(7,1),(13,1),(19,1),(25,1),(31,1),
                    (4,3),(10,3),(16,3),(22,3),(28,3),
                    (5,5),(11,5),(17,5),(23,5),(29,5),
                    (2,7),(8,7),(14,7),(20,7),(26,7),(32,7)],
        'horizontal':[(6,4),(18,4),(30,4),(1,5),(13,5),(25,5)],
    },
    'lower-cross-corridor':{
        'origin':(531,2222),'size':(33,9),'expected':28,
        'source':'reference-lower-cross.png',
        'vertical':[(1,1),(7,1),(13,1),(19,1),(25,1),(31,1),
                    (4,3),(10,3),(16,3),(22,3),(28,3),
                    (5,5),(11,5),(17,5),(23,5),(29,5),
                    (2,7),(8,7),(14,7),(20,7),(26,7),(32,7)],
        'horizontal':[(6,4),(18,4),(30,4),(1,5),(13,5),(25,5)],
    },
    'upper-entry-landing':{
        'origin':(531,794),'size':(12,8),'expected':10,
        'source':'audit-upper-landing.png',
        'vertical':[(4,1),(10,1),(1,3),(7,3),(3,5),(9,5)],
        'horizontal':[(2,3),(8,3),(1,7),(7,7)],
    },
    'left-corridor':{
        'origin':(480,760),'size':(3,97),'expected':38,
        'source':'1F original: individually checked along the full corridor',
        'vertical':[(2,2),(1,7),(2,12),(1,17),(2,22),(1,27),(2,32),
                    (1,37),(2,42),(1,47),(2,52),(1,57),(2,62),(1,67),
                    (2,72),(1,77),(2,82),(1,87),(2,92)],
        'horizontal':[(1,5),(1,10),(1,15),(1,20),(1,25),(1,30),(1,35),
                      (1,40),(1,45),(1,50),(1,55),(1,60),(1,65),(1,70),
                      (1,75),(1,80),(1,85),(1,90),(1,95)],
    },
    'right-corridor-upper':{
        'origin':(1092,403),'size':(7,116),'expected':44,'floor':'right-corridor',
        'source':'1F original: source preview y355..1668; staircase excluded',
        'vertical':[(2,4),(1,9),(2,14),(1,19),(2,24),(1,29),(2,34),
                    (1,39),(2,44),(1,49),(2,54),(1,59),(2,64),(1,69),
                    (2,74),(1,79),(2,84),(1,89),(2,94),(4,4),(5,9),(4,14)],
        'horizontal':[(1,2),(1,7),(1,12),(1,17),(1,22),(1,27),(1,32),
                      (1,37),(1,42),(1,47),(1,52),(1,57),(1,62),(1,67),
                      (1,72),(1,77),(1,82),(1,87),(1,92),(4,2),(4,12),(4,17)],
    },
    'right-corridor-lower':{
        'origin':(1092,2086),'size':(3,17),'expected':6,'floor':'right-corridor',
        'source':'1F original: source preview y1735.4..1967.7, bottom-anchored',
        'vertical':[(1,8),(2,13)],
        'horizontal':[(1,1),(1,6),(1,11),(1,16)],
    },
}
for region in ['left-corridor','right-corridor-upper','right-corridor-lower']:
    inlay_layouts[region]['vertical_left_edge_joints']=[2]
g=group('floor-inlay-strips-100mm')
el('title',g).text='100毫米深色嵌砖：600毫米方格内由500毫米浅色砖和100毫米深色砖组成；覆盖两个大厅、两条走廊及上方入口平台，原图擦除或遮挡处不推测补画'
INLAY_WIDTH=TILE*100/600
inlay_cells=[]
inlay_records=[]
for region,layout in inlay_layouts.items():
    ox,oy=layout['origin']
    cols,rows=layout['size']
    assert len(layout['vertical'])+len(layout['horizontal'])==layout['expected']
    for orientation in ['vertical','horizontal']:
        for col,row in layout[orientation]:
            left_cut=orientation=='vertical' and col in layout.get('vertical_left_edge_joints',[])
            cut_edge=('left' if left_cut else 'right') if orientation=='vertical' else 'bottom'
            col-=orientation=='vertical' and not left_cut
            row-=orientation=='horizontal'
            assert 0<=col<cols and 0<=row<rows
            x,y=ox+col*TILE,oy+row*TILE
            grid_vertex(x,y)
            if layout.get('floor')=='right-corridor':
                right_edge=1211 if y<539 else 1194 if y<726 else 1143
                assert x>=1092 and x+TILE<=right_edge and y+TILE<=2375
            key=(x,y)
            assert key not in inlay_cells
            inlay_cells.append(key)
            inlay_records.append({'region':region,'column':col,'row':row,
                                  'orientation':orientation,'cut_edge':cut_edge,'x':x,'y':y,
                                  'source':layout['source']})
            module=el('g',g,id=f'inlay-{region}-{col}-{row}',data_kind='floor-finish',
                      data_orientation=orientation,data_cut_edge=cut_edge,
                      data_cell_column_1based=col+1,data_module_mm='600x600',
                      data_light_piece_mm='500x600',data_dark_piece_mm='100x600',
                      data_placement='photo-estimate',data_obstacle='false')
            if orientation=='vertical':
                light_x=x+INLAY_WIDTH if left_cut else x
                dark_x=x if left_cut else x+TILE-INLAY_WIDTH
                seam_x=x+INLAY_WIDTH if left_cut else dark_x
                rect(module,light_x,y,TILE-INLAY_WIDTH,TILE,'none','none',0,data_material='light-tile')
                rect(module,dark_x,y,INLAY_WIDTH,TILE,'#007f78','none',0,data_material='dark-tile')
                line(module,seam_x,y,seam_x,y+TILE,.65,'#404746')
            else:
                rect(module,x,y,TILE,TILE-INLAY_WIDTH,'none','none',0,data_material='light-tile')
                rect(module,x,y+TILE-INLAY_WIDTH,TILE,INLAY_WIDTH,'#007f78','none',0,data_material='dark-tile')
                line(module,x,y+TILE-INLAY_WIDTH,x+TILE,y+TILE-INLAY_WIDTH,.65,'#404746')
            assert math.isclose((TILE-INLAY_WIDTH)*TILE+INLAY_WIDTH*TILE,TILE*TILE)
# Courtyard opening remains unlabelled, as on the source.
g=group('rooms')
rooms=[('M3106',146,760,334,306,''),('M3105',146,1066,334,314,''),('M3104',214,1584,266,264,'MBA'),('M3103',214,1848,266,264,'MBA'),('M3102',214,2112,266,132,'监控室'),('M3101',214,2244,266,132,'试卷分发室'),('M3108',905,1083,187,247,''),('M3110',905,1330,187,242,'MBA'),('M3112',905,1572,187,162,''),('M3114',905,1734,187,246,'MBA'),('M3116',905,1980,187,242,'MBA'),('M3107',1143,1083,187,247,''),('M3109',1143,1330,187,242,''),('M3111',1143,1734,187,246,''),('M3113',1143,1980,187,242,'')]
labels=group('room-labels')
room_walls=group('classroom-structural-walls')
thresholds=group('classroom-door-openings')
# Photograph y coordinates refer to the 1773-pixel-wide source preview.
# Map each room separately to avoid treating photographic perspective as a scale.
photo_doors={
    'M3106':(635,893,[(646,670),(862,888)]),
    'M3105':(893,1147,[(899,927),(1116,1141)]),
    'M3104':(1308,1520,[(1313,1344),(1490,1517)]),
    'M3103':(1520,1737,[(1524,1558),(1706,1733)]),
    'M3102':(1737,1841,[(1740,1773)]),
    'M3101':(1841,1948,[(1918,1943)]),
    'M3108':(908,1107,[(912,939),(1073,1103)]),
    'M3110':(1107,1306,[(1112,1138),(1266,1301)]),
    'M3112':(1306,1435,[(1310,1336),(1400,1430)]),
    'M3114':(1435,1633,[(1440,1470),(1603,1629)]),
    'M3116':(1633,1836,[(1640,1668),(1800,1832)]),
    'M3107':(916,1117,[(923,945),(1080,1112)]),
    'M3109':(1117,1315,[(1122,1149),(1270,1311)]),
    'M3111':(1448,1647,[(1453,1475),(1612,1641)]),
    'M3113':(1647,1848,[(1652,1678),(1812,1843)]),
}
FLOOR_BAND = 4
WALL = 7
CLASSROOM_DOOR_WIDTH = 2*TILE
classroom_openings=[]
classroom_wall_segments=[]
for name,x,y,w,h,sub in rooms:
    r=el('g',g,id='room-'+name)
    el('title',r).text=name+(' '+sub if sub else '')
    rect(r,x,y,w,h,'#286482','none',0)
    side='left' if x==1143 else 'right'
    edge=x if side=='left' else x+w
    # Non-corridor sides remain structural. The corridor side is built in segments.
    path(room_walls,f'M{edge} {y} H{x+w if side=="left" else x} V{y+h} H{edge}',sw=6,id='outer-walls-'+name)
    band_x=edge if side=='left' else edge-FLOOR_BAND
    wall_x=edge+FLOOR_BAND if side=='left' else edge-FLOOR_BAND-WALL
    py0,py1,source_ranges=photo_doors[name]
    centers=[y+((a+b)/2-py0)*h/(py1-py0) for a,b in source_ranges]
    gaps=[(center-CLASSROOM_DOOR_WIDTH/2,center+CLASSROOM_DOOR_WIDTH/2)
          for center in centers]
    assert all(y<=a<b<=y+h for a,b in gaps),name
    cursor=y
    for a,b in gaps+[(y+h,y+h)]:
        if a>cursor:
            rect(room_walls,wall_x,cursor,WALL,a-cursor,'#171b1c','none',0,data_room=name)
            classroom_wall_segments.append((name,wall_x,cursor,WALL,a-cursor))
        if b>a:
            # Keep the source room color visible at doors; do not invent a white sill.
            rect(thresholds,wall_x,a,WALL,b-a,'none','none',0,data_room=name,data_kind='wall-opening')
            classroom_openings.append((name,side,edge,wall_x,band_x,a,b))
        cursor=b
    cy=y+h/2
    text(labels,x+w/2,cy-(14 if sub else 0),name,44 if w>260 else 35,'#fff','700','Georgia, Times New Roman, serif')
    if sub:text(labels,x+w/2,cy+27,sub,31 if sub=='MBA' else 26,'#fff','700')
g=group('service-rooms')
for x,y,w,h,label in [(1143,838,187,90,'女洗手间'),(1143,928,187,74,'男洗手间'),(1143,1002,187,81,'教师休息室'),(1143,1572,187,77,'交流室'),(267,1458,138,68,'女洗手间'),(267,1526,138,58,'男洗手间')]:
    rect(g,x,y,w,h,'#fff','#171b1c',4)
    text(g,x+w/2,y+h/2,label,25 if w>140 else 23)
rect(g,405,1458,75,126,'#fff','#171b1c',4)
rect(g,1143,2222,187,153,'#fff','#171b1c',5)
line(g,1143,2307,1310,2307,4)
g=group('stairs')
def stair_room(x,y,w,h,orient='right'):
    if (x,y)==(267,2376):
        path(g,f'M{x} {y} H476 V2409 H{x+w} V{y+h} H{x} Z','#fff','#171b1c',5)
    else:
        rect(g,x,y,w,h,'#fff','#171b1c',5)
    sx=x+w*.22; sy=y+h*.22; ww=w*.37; hh=h*.53
    path(g,f'M{sx+ww} {sy} H{sx} V{sy+hh} H{sx+ww}',sw=3)
    for i in range(10):
        yy=sy+hh/2+i*hh/20
        line(g,sx+ww*.47,yy,sx+ww,yy,1.5)
    path(g,f'M{sx+ww*.47} {sy+hh} L{sx+ww} {sy+hh/2} V{sy+hh}',sw=2)
for b in [(299,645,232,115),(267,1380,213,78),(1143,726,160,112),(1143,1649,187,85),(267,2376,264,187),(1092,2375,221,188)]:stair_room(*b)
line(g,454,645,454,747,4)
line(g,267,2525,451,2525,4)
line(g,1130,2525,1313,2525,4)
# Small stair in the upper east-side passage as visibly depicted.
for i in range(9):line(g,1168,504+i*4,1205,504+i*4,1.5)
path(g,'M1168 539V508L1205 494V539',sw=2)
g=group('auditorium')
rect(g,735,403,357,527,'#fff','#171b1c',6)
path(g,'M735 516 L1092 603 V780 Q914 727 735 780Z','#202333','none',0)
path(g,'M735 780 Q914 727 1092 780 V846 H735Z','#783d3b','#171b1c',2)
path(g,'M735 846H1092V920H735Z','#b76341','#171b1c',2)
path(g,'M794 846Q914 787 1033 846L1010 920H819Z','#cc7850','#171b1c',2)
clip=el('clipPath',defs,id='visible-seating-area')
path(clip,'M735 516 L1092 603 V790 Q914 737 735 790Z',fill='#fff',stroke='none',sw=0)
seats=el('g',g,id='auditorium-seats-schematic',clip_path='url(#visible-seating-area)')
el('title',seats).text='按原图可见座位区示意排列，不代表核实后的座位数量'
for row in range(10):
    for col in range(10):rect(seats,851+col*12.8,562+row*21,9,9,'#faf9ee','none',0,rx=2)
for row in range(11):
    for col in range(5):
        xx=760+col*12; yy=532+row*22-col*3.3
        rect(seats,xx,yy,9,9,'#faf9ee','none',0,rx=2,transform=f'rotate(-17 {xx} {yy})')
        xx=1000+col*12; yy=592+row*17+col*4
        if yy<778:rect(seats,xx,yy,9,9,'#faf9ee','none',0,rx=2,transform=f'rotate(17 {xx} {yy})')
for yy in [854,894]:
    rect(g,841,yy-8,137,8,'#edab72','none',0)
    for j in range(8):rect(g,850+j*16,yy+3,11,8,'#d6a058','#342721',1,rx=3)
# The two isolated source squares are emitted with the structural pier layer.
g=group('entrance-dark-strips-unclassified')
el('title',g).text='原图入口处黑色条形图案；保留形状，不据此判定为柱或墙'
for xx in [560,608,656,704,752,800,848,896,944,992,1040]:rect(g,xx,2375,12,116,'#171b1c','none',0)
for xx in [531,718,905,1092]:rect(g,xx,2488,12,50,'#171b1c','none',0)
g=group('floor-border-bands')
el('title',g).text='地砖分界带以青绿色区别于深黑色墙体；属于地面，门洞处仍然连续；此颜色用于分类，不代表实物颜色'
# Border strips are independent filled polygons, never implicit wall strokes.
floor_bands=[
    ('left-classroom-side',476,760,4,1649),
    ('left-courtyard-side',531,760,4,1649),
    ('left-corridor-top',476,756,59,4),
    ('left-corridor-bottom',476,2409,59,4),
    ('right-inner-side',1088,403,4,1972),
    ('right-outer-classroom-side',1143,726,4,1649),
    ('right-upper-outside',1211,403,4,136),
    ('right-upper-setback',1194,539,4,187),
    ('right-upper-top',1088,399,127,4),
    ('right-setback-step',1194,539,21,4),
    ('right-landing-step',1143,726,55,4),
    ('upper-landing-top',531,790,204,4),
    ('upper-landing-stage-side',731,794,4,136),
    ('upper-hall-top',531,926,561,4),
    ('upper-hall-bottom',531,1083,561,4),
    ('lower-hall-top',531,2218,561,4),
    ('entrance-area-divider',531,2371,616,4),
]
for name,x,y,w,h in floor_bands:
    rect(g,x,y,w,h,'#007f78','none',0,id='floor-band-'+name,data_kind='floor-finish',data_obstacle='false')
g=group('door-symbols-schematic')
def door(x,y,r=25,rotation=0):
    d=el('g',g,transform=f'translate({x} {y}) rotate({rotation})')
    # Door symbols never erase floor finishes. Wall openings are explicit geometry.
    path(d,f'M0 0V{-r} M0 {-r} A{r} {r} 0 0 1 {r} 0',stroke='#555c5b',sw=1.4)
for x in [590,622,654]:door(x,794,28)
for x in [690,724]:door(x,1083,28,180);door(x,2222,28)
for x in [582,625,668,780,823,866,978,1021]:door(x,2375,25,180)
# Swing leaves are visible along the left wing; the right wing only supports
# locating openings from the thin floor-only edge, not inventing leaf directions.
for name,side,edge,wall_x,band_x,a,b in classroom_openings:
    if edge!=480:continue
    d=el('g',g,id='door-leaves-'+name+'-'+str(round(a)),data_room=name)
    rr=(b-a)/2
    path(d,f'M{edge} {a} H{edge+rr} M{edge} {b} H{edge+rr}',stroke='#555c5b',sw=1.25)
    path(d,f'M{edge+rr} {a} A{rr} {rr} 0 0 1 {edge} {a+rr} M{edge+rr} {b} A{rr} {rr} 0 0 0 {edge} {b-rr}',stroke='#555c5b',sw=1.1)
for y in [1690,2285]:door(1143,y,25,90)
for x,y,r,rot in [(484,760,24,0),(454,680,24,90),(1195,726,24,0),(1143,799,25,90),(1143,1020,22,90),(1139,2375,24,180),(488,2409,25,180),(455,2525,25,0)]:door(x,y,r,rot)
window_layer=group('windows-schematic')
window_bands=[]
# Populate from the 1F facade anchors below; piers remain above this layer.
# Other floors clarify the symbol only, not the window positions or count.
g=group('sanitary-fixtures-schematic')
for x,y,count in [(1155,848,3),(1155,980,3),(414,1470,5)]:
    for i in range(count):
        xx=x+(i*17 if count==3 else 0); yy=y+(i*17 if count==5 else 0)
        el('ellipse',g,cx=xx,cy=yy,rx=5,ry=4,fill='none',stroke='#454b4a',stroke_width=1.5)
# Source-visible pier masses belong to structure, not to the floor pattern.
# Emit after schematic windows so those white strokes cannot erase solid piers.
g=group('structural-piers-and-wall-returns')
el('title',g).text='按原图可见轮廓补绘的独立柱、附墙柱垛和墙体凸出块；深黑色为实体结构轮廓，不归入地砖；不据照片判定承重体系，位置和尺寸为估读'
structural_piers=[]
def pier(name,x,y,w,h,source,kind='wall-attached-pier'):
    assert w>0 and h>0
    rect(g,x,y,w,h,'#171b1c','none',0,id='structure-'+name,
         data_kind='structure',data_geometry=kind,data_obstacle='true',
         data_placement='photo-estimate',data_source=source)
    structural_piers.append({'id':name,'x':x,'y':y,'width':w,'height':h,
                             'geometry':kind,'source':source})
for i,xx in enumerate([847,973]):
    pier('auditorium-isolated-'+str(i+1),xx,411,10,12,
         'audit-structure-top.png: two isolated squares','isolated-column')
# Each entry below corresponds to a visible corner or junction mass.
for name,x,y,w,h in [
    ('auditorium-top-left',735,403,12,13),
    ('auditorium-right-top',1076,411,12,13),
    ('auditorium-right-upper',1076,545,12,13),
    ('auditorium-right-middle',1076,670,12,13),
    ('auditorium-right-stage',1076,797,12,13),
    ('auditorium-left-stage',724,789,17,14),
    ('right-passage-top-corner',1199,410,12,12),
    ('right-passage-setback',1182,539,12,15),
    ('right-stair-upper-return',1147,726,12,14),
    ('right-stair-upper-outer',1292,726,11,14),
    ('left-stair-upper-outer',299,645,12,12),
    ('left-stair-upper-divider',454,645,12,12),
    ('left-stair-upper-inner',519,645,12,12),
    ('left-passage-top-corner',519,760,12,12),
    ('upper-landing-top-left',535,794,12,10),
    ('upper-landing-bottom-left',535,918,12,12),
    ('upper-landing-passage-junction',519,910,12,20),
]:pier(name,x,y,w,h,'audit-structure-top.png / audit-structure-upper-hall.png')
for name,x,y,w,h in [
    ('upper-hall-left-junction',519,1075,12,20),
    ('upper-hall-door-center',704,1073,18,10),
    ('upper-hall-courtyard-corner',899,1087,12,12),
    ('lower-hall-left-junction',535,2222,12,12),
    ('lower-hall-door-center',704,2222,18,10),
    ('main-entry-left-junction',535,2359,15,12),
    ('main-entry-first-center',708,2361,21,10),
    ('main-entry-second-center',895,2361,21,10),
    ('main-entry-right-junction',1077,2361,15,10),
    ('lower-right-service-divider',1147,2300,12,14),
    ('lower-right-service-outer-divider',1322,2300,12,14),
    ('lower-right-service-bottom-corner',1320,2365,13,13),
    ('left-bottom-stair-divider-outer',267,2519,12,12),
    ('left-bottom-stair-divider-end',443,2519,12,12),
    ('right-bottom-stair-divider-start',1124,2519,12,12),
    ('right-bottom-stair-divider-end',1301,2519,12,12),
]:pier(name,x,y,w,h,'audit-structure-upper-hall.png / audit-structure-bottom.png')
# The short returns beside the middle-left stair and washrooms are walls.
for name,x,y,w,h in [
    ('left-middle-stair-upper-pier',455,1380,14,10),
    ('left-middle-stair-upper-return',441,1380,5,28),
    ('left-middle-stair-return-base',441,1403,28,5),
    ('left-middle-stair-bottom-outer',267,1452,12,12),
    ('left-middle-stair-bottom-inner',399,1452,12,12),
    ('left-service-lower-return',441,1556,5,28),
    ('left-service-lower-return-top',441,1556,28,5),
    ('left-service-bottom-pier',455,1574,14,10),
]:pier(name,x,y,w,h,'audit-structure-left-services.png','wall-return')
# Local photo anchors avoid a single transform across the photographed sheet.
room_by_name={r[0]:r for r in rooms}
roomward_piers={
    'M3104':[1417],'M3103':[1633],
    'M3108':[1045],'M3110':[1178],
    'M3114':[1574],'M3116':[1706],
    'M3107':[1048],'M3109':[1182],
    'M3111':[1579],'M3113':[1710],
}
for name,source_ys in roomward_piers.items():
    _,x,y,w,h,_=room_by_name[name]
    py0,py1,_=photo_doors[name]
    px=x+FLOOR_BAND+WALL if x==1143 else x+w-FLOOR_BAND-WALL-12
    for sy in source_ys:
        yy=y+(sy-py0)*h/(py1-py0)
        pier(name+'-corridor-'+str(sy),px,yy-7,12,14,
             '1F original: corridor-side wall, source preview y='+str(sy))
# Partition junction masses extend roomward, never across a classroom door gap.
for edge,ys in [(480,[1584,1848,2112,2244,2376]),
                (1092,[1572,1734,2222]),(1143,[1083,1572,1734,2222])]:
    px=edge+FLOOR_BAND+WALL if edge==1143 else edge-FLOOR_BAND-WALL-12
    for yy in ys:
        pier('partition-'+str(edge)+'-'+str(yy),px,yy-6,12,12,
             'reference-pier-left-a/b.png / reference-pier-right-a/b.png')
for sy in [1025,1152,1212,1314,1419,1527,1637,1743]:
    yy=1083+(sy-900)*(2222-1083)/(1828-900)
    pier('courtyard-major-'+str(sy),535,yy-7,13,14,
         '1F original: left corridor courtyard edge source y='+str(sy))
for sy in [963,1089,1263,1370,1473,1581,1690]:
    yy=1083+(sy-900)*(2222-1083)/(1828-900)
    pier('courtyard-small-'+str(sy),535,yy-4,6,8,
         '1F original: left corridor courtyard edge source y='+str(sy))
outer_left_piers={
    'M3106':(630,886,[(680,8),(760,12),(823,7)]),
    'M3105':(886,1138,[(950,7),(1013,12),(1077,7)]),
    'M3104':(1305,1517,[(1358,7),(1412,12),(1464,7)]),
    'M3103':(1517,1731,[(1570,7),(1625,12),(1678,7)]),
    'M3102':(1731,1838,[(1785,7)]),
    'M3101':(1838,1946,[(1897,12)]),
}
for name,(py0,py1,marks) in outer_left_piers.items():
    _,x,y,w,h,_=room_by_name[name]
    for sy,size in marks:
        yy=y+(sy-py0)*h/(py1-py0)
        pier(name+'-outer-'+str(sy),x-size+3,yy-size/2,size,size,
             '1F original: exterior wall source y='+str(sy))
for x,ys in [(146,[760,1066,1380]),(214,[1584,1848,2112,2244,2376])]:
    for yy in ys:
        pier('outer-left-corner-'+str(x)+'-'+str(yy),x-3,yy-5,12,10,
             '1F original: visible exterior corner/partition mass')
for yy in [1848,2112,2244,2376]:
    pier('left-partition-mid-'+str(yy),340.5,yy-9,13,9,
         'reference-pier-left-partitions.png: upward partition projection')
outer_right_piers={
    'M3108':(902,1106,[(978,8),(1041,14)]),
    'M3110':(1106,1303,[(1172,14),(1237,8)]),
    'M3112':(1303,1433,[(1365,8)]),
    'M3114':(1433,1634,[(1499,8),(1567,14)]),
    'M3116':(1634,1834,[(1700,14),(1767,8)]),
    'M3107':(916,1118,[(985,8),(1051,14)]),
    'M3109':(1118,1316,[(1184,14),(1251,8)]),
    'M3111':(1446,1648,[(1515,8),(1581,14)]),
    'M3113':(1648,1849,[(1717,14),(1782,8)]),
}
for name,(py0,py1,marks) in outer_right_piers.items():
    _,x,y,w,h,_=room_by_name[name]
    for sy,size in marks:
        yy=y+(sy-py0)*h/(py1-py0)
        px=x-size+3 if x==905 else x+w-3
        pier(name+'-outer-'+str(sy),px,yy-size/2,size,size,
             '1F original: exterior wall source y='+str(sy))
for yy,size in [(1083,14),(1330,8),(1572,14),(1734,22),(1980,8),(2222,14)]:
    pier('inner-bank-partition-'+str(yy),894,yy-size/2,14,size,
         'reference-pier-right-inner-outer.png: partition junction')
for yy,size in [(1083,12),(1330,12),(1572,12),(1734,12),(1980,8),(2222,12)]:
    pier('outer-bank-partition-'+str(yy),1327,yy-size/2,12,size,
         'reference-pier-right-outer-outer.png: partition junction')
pier('M3112-M3114-wide-partition',905,1728,176,12,
     'reference-pier-right-inner-outer.png: broad double partition y1430..1443',
     'thickened-partition-wall')
# 1F shows long narrow facade bands between the projecting pier masses.
# The first upper-left classroom has a solid leading section up to source y680.
for name,(py0,py1,marks) in {**outer_left_piers,**outer_right_piers}.items():
    _,x,y,w,h,_=room_by_name[name]
    outward=1 if x==1143 else -1
    edge=x+w if outward==1 else x
    sy0=680 if name=='M3106' else py0+6
    sy1=py1-6
    a=y+(sy0-py0)*h/(py1-py0)
    b=y+(sy1-py0)*h/(py1-py0)
    inner=edge+outward*3
    outer=edge+outward*10
    band=el('g',window_layer,id='window-band-'+name,data_room=name,
            data_kind='window-band',data_placement='photo-estimate')
    rect(band,min(inner,outer),a,7,b-a,'#fff','none',0)
    line(band,outer,a,outer,b,.8,'#404746')
    line(band,outer,a,inner,a,.8,'#404746')
    line(band,outer,b,inner,b,.8,'#404746')
    window_bands.append((name,edge,outward,a,b))
assert len(window_bands)==15
assert all(len(band)==4 for band in window_layer)
# A narrow black wall edge joins the courtyard supports; the wider white strips remain open.
pier('left-courtyard-wall-edge',535,1087,5,1131,
     'reference-pier-left-a/b/middle.png: dark edge inside white window-like strips',
     'wall-edge')
g=group('compass')
cx,cy=270,386
for r in [74,64]:el('circle',g,cx=cx,cy=cy,r=r,fill='none',stroke='#171b1c',stroke_width=2.5)
for angle in range(0,360,45):
    length=99 if angle%90==0 else 61
    d=el('g',g,transform=f'translate({cx} {cy}) rotate({angle})')
    path(d,f'M0 0L-7 -14L0 {-length}L7 -14Z','#fff','#171b1c',2)
    path(d,f'M0 0L0 {-length}L7 -14Z','#171b1c','none',0)
for x,y,s in [(270,270,'W'),(395,386,'N'),(270,507,'E'),(149,386,'S')]:text(g,x,y,s,29,'#171b1c','700','Georgia, serif')
g=group('entrance-labels')
def entrance(x,y,label):
    el('circle',g,cx=x,cy=y,r=57,fill='#fff',stroke='#171b1c',stroke_width=5)
    path(g,f'M{x} {y-42}L{x-33} {y+24}L{x} {y+3}L{x+33} {y+24}Z','#171b1c','none',0)
    text(g,x,y+101,label,35,'#171b1c','700')
entrance(626,510,'出入口')
entrance(817,2638,'主出入口')
E.indent(root)
svg=OUT/'1F-redrawn.svg'
E.ElementTree(root).write(svg,encoding='utf-8',xml_declaration=True)
# Standalone preview uses the exact SVG, without external assets.
(OUT/'1F-preview.html').write_text('<!doctype html><html lang="zh-CN"><meta charset="utf-8"><title>1F SVG preview</title><style>html,body{margin:0;background:white}svg{display:block;width:1500px;height:2800px}</style>'+E.tostring(root,encoding='unicode')+'</html>',encoding='utf-8')
parsed=E.parse(svg)
assert len(parsed.findall('.//{*}image'))==0
assert len(rooms)==15
assert len({r[0] for r in rooms})==15
assert all(name in svg.read_text(encoding='utf-8') for name,*_ in rooms)
# Guard against merging floor finish and obstacle geometry again.
assert len(classroom_openings)==28
assert all(math.isclose(b-a,CLASSROOM_DOOR_WIDTH)
           for name,side,edge,wx,bx,a,b in classroom_openings)
print('PASS: all 28 classroom door openings are two tile modules wide (34 SVG units).')
assert len(floor_bands)==17
assert len(inlay_cells)==154
assert sum(layout['expected'] for layout in inlay_layouts.values())==154
assert not any(95<=r['row']<=98 for r in inlay_records if r['region']=='right-corridor-upper')
assert math.isclose(INLAY_WIDTH/TILE,1/6)
corridor_vertical=[r for r in inlay_records if r['region'] in
                   ['left-corridor','right-corridor-upper','right-corridor-lower']
                   and r['orientation']=='vertical' and r['column']<3]
assert len(corridor_vertical)==40
assert sum(r['cut_edge']=='left' for r in corridor_vertical)==21
for r in corridor_vertical:
    assert (r['column'],r['cut_edge']) in [(0,'right'),(2,'left')],r
print('PASS: corridor vertical cuts belong to columns 1 and 3; 21 left-edge cuts corrected.')
for module in root.find("./g[@id='floor-inlay-strips-100mm']"):
    if module.tag!='g':continue
    pieces=[c for c in module if c.get('data-material')]
    assert len(pieces)==2
    assert math.isclose(sum(float(c.get('width'))*float(c.get('height')) for c in pieces),TILE*TILE)
for name,side,edge,wall_x,band_x,a,b in classroom_openings:
    assert b>a
    assert wall_x+WALL<=band_x or band_x+FLOOR_BAND<=wall_x
    assert not any(n==name and max(a,sy)<min(b,sy+sh)-1e-6
                   for n,sx,sy,sw,sh in classroom_wall_segments)
assert all(c.get('stroke')=='none' for c in root.find("./g[@id='corridors-tile-reference']"))
assert not any(c.get('stroke')=='#fff' for c in root.find("./g[@id='door-symbols-schematic']").iter())
import json
assert len({p['id'] for p in structural_piers})==len(structural_piers)
# Added masses must not occupy the existing classroom wall-opening rectangles.
for p in structural_piers:
    for name,side,edge,wx,bx,a,b in classroom_openings:
        overlap_x=min(p['x']+p['width'],wx+WALL)-max(p['x'],wx)
        overlap_y=min(p['y']+p['height'],b)-max(p['y'],a)
        assert overlap_x<=1e-6 or overlap_y<=1e-6,(p['id'],name)
(OUT/'structure-audit.json').write_text(json.dumps({
    'geometry_count':len(structural_piers),
    'entries':structural_piers,
    'notes':[
        'Counts represent drawn geometry pieces, not an engineering column count.',
        'Visible wall-attached masses, corner returns and isolated squares are structural geometry, not floor finish.',
        'Dimensions and registration are estimated from the photograph; no load-bearing classification is inferred.',
        'Main-entrance broad parallel bars remain unclassified; this audit does not relabel them as columns.'
    ]
},indent=2),encoding='utf-8')
print('PASS:',len(structural_piers),'structural geometry pieces; no added mass blocks a classroom opening.')
(OUT/'inlay-audit.json').write_text(json.dumps({
    'total':len(inlay_records),
    'tile_module_mm':[600,600],
    'dark_piece_mm':[100,600],
    'regions':inlay_layouts,
    'entries':inlay_records,
    'excluded':[
        'Right source preview y1668..1735: erased; no invented inlays.',
        'Right upper H(4,7): staircase occlusion.',
        'Right lower V(2,3): no positively identified thick segment.',
        'Main entrance wide black bars: not identified as 100 mm inlays.'
    ],
    'registration_limits':[
        'Existing regularized room footprints retained; not a surveyed layout.',
        'Left source approximately 98 rows versus 97 drawing rows.',
        'Upper landing source 11 columns versus 12 in the existing drawing.',
        'Right lower 17 source rows are bottom-anchored below the erased area.',
        'Joint-side occupancy is estimated, not independently resolved by the photo.'
    ]
},indent=2),encoding='utf-8')
(OUT/'wall-floor-checks.json').write_text(json.dumps({
    'openings':classroom_openings,
    'wall_segments':classroom_wall_segments,
    'floor_bands':floor_bands,
    'note':'Opening positions are estimated from the source photo; bands remain continuous at every classroom door.'
},indent=2),encoding='utf-8')
# An inspection-only copy makes coincident materials distinguishable by color.
import copy
inspection=copy.deepcopy(root)
for layer_id,color in [('floor-border-bands','#007f78'),('classroom-structural-walls','#c24d32')]:
    layer=inspection.find(f"./g[@id='{layer_id}']")
    for item in layer.iter():
        if item.get('fill')=='#171b1c':item.set('fill',color)
        if item.get('stroke')=='#171b1c':item.set('stroke',color)
(OUT/'1F-wall-floor-inspection.html').write_text('<!doctype html><html lang="zh-CN"><meta charset="utf-8"><title>Wall and floor inspection</title><style>html,body{margin:0;background:white}svg{display:block;width:1500px;height:2800px}</style>'+E.tostring(inspection,encoding='unicode')+'</html>',encoding='utf-8')
print('SVG:',svg,'bytes:',svg.stat().st_size,'rooms:',len(rooms),'embedded images: 0')
print('PASS: 28 wall openings; 17 separate floor bands; no wall overlap at door ranges; no doorway symbol erases the floor.')
