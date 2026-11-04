# New feature frames (4-9). Executed from gen.py after the 3 original frames.
CARD="#2A2A2E";BG="#121214";SUB="#8E8E96";DIM="#6E6E76";TILE="#1E1E22"
FY=1000
def fbase(name,x):
    return add("frame.create",{"x":x,"y":FY,"width":393,"height":852,"name":name,"props":{"fill":BG,"clip":True}})
def R(f,x,y,w,h,name,fill=CARD,r=0,**kw):
    p={"fill":fill,"cornerRadius":r}; p.update(kw)
    return add("node.create",{"type":"rectangle","parent":f,"x":x,"y":y,"width":w,"height":h,"name":name,"props":p})
def E(f,x,y,d,name,fill=RED,**kw):
    p={"fill":fill};p.update(kw)
    return add("node.create",{"type":"ellipse","parent":f,"x":x,"y":y,"width":d,"height":d,"name":name,"props":p})
def V(f,x,y,w,h,name,path,color="#FFFFFF",sw=2.5,fill=None):
    p={"fills":[] if not fill else [{"type":"SOLID","color":fill}],"stroke":color,"strokeWeight":sw,"strokeCap":"round","strokeJoin":"round"}
    if fill: p={"fill":fill,"strokeWeight":0}
    return add("node.create",{"type":"vector","parent":f,"x":x,"y":y,"width":w,"height":h,"name":name,"path":path,"props":p})
def btn(f,x,y,w,h,name,label,primary=True,size=17):
    if primary: R(f,x,y,w,h,name+" Button",RED,h/2)
    else: R(f,x,y,w,h,name+" Button",CARD,h/2,stroke="#FFFFFF",strokeWeight=1.5,strokeAlign="inside")
    txt(f,x,y+(h-size*1.25)/2,w,name+" Label",label,size,bold=True,align="center")
def slider(f,x,y,w,name,val,frac,lab=True):
    if lab:
        txt(f,x,y,200,name+" Label",name,15,bold=True)
        txt(f,x+w-80,y,80,name+" Value",val,15,SUB,align="right")
    ty=y+30
    R(f,x,ty,w,6,name+" Track","#3A3A42",3)
    if frac>=0.5: R(f,x+w/2,ty,w*(frac-0.5),6,name+" Fill",RED,3)
    else: R(f,x+w*frac,ty,w*(0.5-frac),6,name+" Fill",RED,3)
    R(f,x+w/2-1,ty-3,2,12,name+" Center","#6E6E76")
    E(f,x+w*frac-11,ty-8,22,name+" Knob","#FFFFFF")
def toggle(f,x,y,name,on):
    R(f,x,y,52,30,name+" Switch",RED if on else "#3A3A42",15)
    E(f,x+(24 if on else 2),y+2,26,name+" Switch Knob","#FFFFFF")
def dimmed_creating(f):
    txt(f,24,60,345,"BG Title","Creating versions",26,bold=True,op=0.35)
    for i,(t,sub) in enumerate(MODES):
        y=112+i*110
        R(f,24,y,345,96,t+" BG Tile",TILE,18,opacity=0.35)
        txt(f,44,y+22,240,t+" BG Title",t,19,bold=True,op=0.3)
    R(f,0,0,393,852,"Scrim","#000000",opacity=0.55)
def sheet(f,top,title,tab):
    R(f,0,top,393,852-top+40,"Sheet","#18181B",28)
    R(f,176,top+10,41,5,"Sheet Handle","#4A4A52",3)
    txt(f,24,top+30,290,"Sheet Title",title,22,bold=True)
    E(f,333,top+28,36,"Close Button",CARD)
    V(f,345,top+40,12,12,"Close X","M 0 0 L 12 12 M 12 0 L 0 12",sw=2.2)
    ty=top+78
    R(f,24,ty,345,48,"Tabs",CARD,24)
    for i,t in enumerate(["Lens","Time","Light"]):
        if t==tab: R(f,28+i*113.7,ty+4,110,40,t+" Tab Active",RED,20)
        txt(f,28+i*113.7,ty+14,110,t+" Tab",t,16,bold=True,align="center",color="#FFFFFF" if t==tab else SUB)
    return ty+64
EFFECTS=["Fisheye","Vignette","Film grain","Color fringe","Bloom","Halation","Tilt-shift","Anamorphic","Barrel warp","Light leaks","Lens flare","Motion blur","Soft edges","Background blur"]
def effects_lens(x):
    f=fbase("FrameFlow - Effects Lens",x); dimmed_creating(f)
    y0=sheet(f,180,"Slow Motion · Effects","Lens")
    on={"Fisheye","Vignette","Film grain","Bloom"}; sel="Bloom"
    R(f,24,y0-4,345,346,"Lens Grid Area",BG,0,opacity=0)
    for i,e in enumerate(EFFECTS):
        cx=24+(i%3)*119; cy=y0+(i//3)*62
        st={"stroke":"#FFFFFF","strokeWeight":2.5,"strokeAlign":"inside"} if e==sel else {}
        R(f,cx,cy,107,56,e+" Toggle",RED if e in on else CARD,14,**st)
        txt(f,cx+10,cy+7,88,e+" Name",e,13,bold=True)
        if e in ("Lens flare","Background blur"):
            ty=cy+38 if e=="Background blur" else cy+30
            R(f,cx+10,ty,38,16,e+" Slow Tag","#000000",8,opacity=0.5)
            txt(f,cx+10,ty+2,38,e+" Slow Label","Slow",10,"#FFB020",True,"center")
        elif e in on:
            check(f,cx+81,cy+32,18,e+" On")
    # 14 items -> 5 rows; row 5 partially shows (scroll)
    sy=y0+5*62+8
    slider(f,24,sy+2,345,"Bloom strength","70%",0.7)
    btn(f,24,sy+64,130,56,"Save preset","Save preset",False,16)
    btn(f,166,sy+64,203,56,"Apply","Apply",True,18)
def effects_time(x):
    f=fbase("FrameFlow - Effects Time",x); dimmed_creating(f)
    y=sheet(f,180,"Slow Motion · Effects","Time")
    segs=[("Slow down",True),("Speed up",False),("Stretch",False),("Reverse",False)]
    for i,(t,a) in enumerate(segs):
        cx=24+(i%2)*176.5; cy=y+(i//2)*72
        R(f,cx,cy,168.5,62,t+" Segment",RED if a else CARD,18)
        txt(f,cx,cy+20,168.5,t+" Segment Label",t,17,bold=True,align="center")
    y+=150
    slider(f,24,y,345,"Speed","0.5x",0.33)
    for i,l in enumerate(["0.125x","0.5x","1x","4x","16x"]):
        lx=24+i*86.25
        txt(f,lx-30,y+50,60,"Tick "+l,l,11,SUB,align="center")
    y+=82
    R(f,24,y,345,60,"Fit Row",CARD,16)
    txt(f,40,y+19,180,"Fit Label","Fit to length",16,bold=True)
    R(f,265,y+10,88,40,"Fit Field","#121214",10,stroke="#4A4A52",strokeWeight=1,strokeAlign="inside")
    txt(f,265,y+20,88,"Fit Value","15 s",16,bold=True,align="center")
    y+=72
    for t,on,d in [("Reverse",False,"Play backwards"),("Boomerang",True,"Forward, then back")]:
        R(f,24,y,345,60,t+" Row",CARD,16)
        txt(f,40,y+10,200,t+" Label",t,16,bold=True)
        txt(f,40,y+32,200,t+" Desc",d,12,SUB)
        toggle(f,301,y+15,t,on); y+=68
    btn(f,24,y+6,130,52,"Save preset T","Save preset",False,16)
    btn(f,166,y+6,203,52,"Apply T","Apply",True,18)
def effects_light(x):
    f=fbase("FrameFlow - Effects Light",x); dimmed_creating(f)
    y=sheet(f,90,"Slow Motion · Effects","Light")
    R(f,24,y,345,190,"Preview Before","#3A3A42",16)
    R(f,196,y,173,190,"Preview After","#5A4A44",0)
    R(f,24,y,345,190,"Preview Frame",BG,16,fills=[],stroke="#2C2C32",strokeWeight=2,strokeAlign="inside")
    R(f,195,y,3,190,"Split Line","#FFFFFF")
    E(f,182,y+81,28,"Split Handle","#FFFFFF")
    V(f,189,y+90,14,10,"Split Arrows","M 4 0 L 0 5 L 4 10 M 10 0 L 14 5 L 10 10",color="#121214",sw=2)
    for t,lx in [("Before",36),("After",305)]:
        R(f,lx,y+12,54,22,t+" Tag","#000000",11,opacity=0.55)
        txt(f,lx,y+15,54,t+" Tag Label",t,11,bold=True,align="center")
    y+=204
    btn(f,24,y,168,44,"Auto","Auto",True,16)
    btn(f,201,y,168,44,"Reset","Reset",False,16)
    y+=60
    vals=[("Brightness","+12",0.56),("Contrast","+8",0.54),("Saturation","+20",0.6),("Exposure","+0.3",0.58),("Highlights","-15",0.42),("Shadows","+10",0.55)]
    for n,v,fr in vals:
        slider(f,24,y,345,n,v,fr); y+=54
    R(f,0,y-6,393,60,"Scroll Fade L","#18181B",opacity=0.85)
    txt(f,24,y+2,345,"More Sliders","Warmth · Tint · Vibrance · Sharpness ↓",12,DIM,align="center")
def clip(f,x,y,w,h,label,color,selected=False):
    R(f,x,y,w,h,label+" Clip "+str(x),color,10,**({"stroke":"#FFFFFF","strokeWeight":2.5,"strokeAlign":"inside"} if selected else {}))
    txt(f,x+10,y+h/2-8,w-16,label+" Clip Label",label,12,bold=True)
    if selected:
        for hx in (x-6,x+w-8):
            R(f,hx,y-2,14,h+4,"Trim Handle "+str(hx),"#FFFFFF",5)
            R(f,hx+6,y+h/2-9,2,18,"Trim Grip "+str(hx),"#121214",1)
def edit_top(f,export=True):
    for i,(n,p) in enumerate([("Undo","M 6 0 L 0 6 L 6 12 M 0 6 L 12 6 C 16 6 18 9 18 12"),("Redo","M 12 0 L 18 6 L 12 12 M 18 6 L 6 6 C 2 6 0 9 0 12")]):
        E(f,24+i*52,52,42,n+" Button",CARD)
        V(f,36+i*52,65,18,14,n+" Icon",p,sw=2.2)
    txt(f,120,62,153,"Edit Title","Edit",20,bold=True,align="center")
    if export: btn(f,275,52,94,42,"Export","Export",True,15)
def edit_preview(f):
    R(f,24,108,345,250,"Preview","#3A3A42",18)
    V(f,150,190,93,80,"Preview Mountains","M 0 80 L 35 20 L 55 50 L 70 35 L 93 80 Z",fill="#4E4E58")
    R(f,24,370,345,4,"Scrub Track","#3A3A42",2)
    R(f,24,370,57,4,"Scrub Fill",RED,2)
    E(f,73,364,16,"Scrub Knob","#FFFFFF")
    txt(f,24,384,150,"Time Code","00:04 / 00:24",14,bold=True)
    E(f,164,384,64,"Play Button","#FFFFFF")
    V(f,188,401,22,30,"Play Icon","M 0 0 L 22 15 L 0 30 Z",fill="#121214")
def edit_timeline(x):
    f=fbase("FrameFlow - Edit Timeline",x)
    edit_top(f); edit_preview(f)
    ty=466
    R(f,0,ty,393,250,"Timeline BG","#18181B")
    for i in range(0,13):
        tx=24+i*30
        R(f,tx,ty+10,1.5,10 if i%2==0 else 5,"Tick %d"%i,"#6E6E76")
        if i%2==0: txt(f,tx+4,ty+8,40,"Ruler %ds"%i,"%ds"%i,10,DIM)
    cy=ty+34
    clip(f,24,cy,118,58,"Slow-mo","#7A3A36")
    clip(f,146,cy,90,58,"Normal","#36507A",True)
    clip(f,244,cy,84,58,"Time-lapse","#3A6A4A")
    clip(f,332,cy,90,58,"Slow-mo","#7A3A36")
    layers=[("Vignette","#6B4FA0",24,220),("Light","#A08A3A",90,170),("Fisheye","#2F7F8F",150,140)]
    for i,(n,c,lx,w) in enumerate(layers):
        ly=cy+72+i*36
        R(f,lx,ly,w,28,n+" Layer",c,8)
        txt(f,lx+10,ly+6,w-14,n+" Layer Label",n,12,bold=True)
    px=84
    R(f,px,ty+4,3,226,"Playhead",RED,1)
    R(f,px-6,ty+22,15,10,"Playhead Head",RED,4)
    tools=[("Speed","M 2 16 A 10 10 0 0 1 22 16 M 12 16 L 18 8"),("Reverse","M 12 2 L 2 10 L 12 18 Z M 22 2 L 12 10 L 22 18 Z"),("Lens",None),("Light",None),("Split","M 12 0 L 12 20 M 4 4 L 8 8 M 20 4 L 16 8"),("Trim","M 4 0 L 4 20 L 0 20 M 20 0 L 20 20 L 24 20 M 4 10 L 20 10")]
    R(f,0,730,393,122,"Toolbar BG","#18181B")
    R(f,0,730,393,1,"Toolbar Divider","#2C2C32")
    for i,(n,p) in enumerate(tools):
        bx=12+i*62
        R(f,bx,742,56,72,n+" Tool",CARD,14)
        ix=bx+16;iy=754
        if n=="Lens":
            E(f,ix,iy,24,"Lens Icon Outer","#FFFFFF"); E(f,ix+6,iy+6,12,"Lens Icon Inner",CARD)
        elif n=="Light":
            E(f,ix+5,iy+5,14,"Light Icon Sun","#FFD24A")
            V(f,ix,iy,24,24,"Light Rays","M 12 0 L 12 3 M 12 21 L 12 24 M 0 12 L 3 12 M 21 12 L 24 12",color="#FFD24A",sw=2)
        else: V(f,ix,iy,24,20,n+" Icon",p,sw=2.2,**({"fill":"#FFFFFF"} if n=="Reverse" else {}))
        txt(f,bx,788,56,n+" Tool Label",n,11,bold=True,align="center")
def voice_agent(x):
    f=fbase("FrameFlow - Voice Agent",x)
    edit_top(f); edit_preview(f)
    R(f,0,0,393,852,"Scrim V","#000000",opacity=0.6)
    R(f,24,330,345,30,"Listening Pill",BG,0,opacity=0)
    # user transcript bubble (right)
    R(f,80,330,289,74,"User Bubble","#3A3A42",20)
    txt(f,96,342,257,"User Text","“Make the slow-mo dreamy and add a vignette”",16,bold=True)
    txt(f,80,410,289,"You Label","You",11,DIM,align="right")
    # agent bubble (left)
    R(f,24,436,300,96,"Agent Bubble",CARD,20,stroke=RED,strokeWeight=1.5,strokeAlign="inside")
    E(f,38,450,22,"Agent Avatar",RED)
    V(f,44,456,10,10,"Agent Spark","M 5 0 L 5 10 M 0 5 L 10 5",sw=2)
    txt(f,68,451,240,"Agent Name","FrameFlow agent",12,SUB,True)
    txt(f,40,474,272,"Agent Text","Added Bloom and Vignette to Slow Motion. Want it 15 seconds for Reels?",15)
    txt(f,24,550,345,"Chips Hint","Tap a change to undo it",12,SUB)
    for i,(c,w) in enumerate([("+ Bloom",98),("+ Vignette",118)]):
        cx=24+(0 if i==0 else 108)
        R(f,cx,572,w,38,c+" Chip","#2A1A1A",19,stroke=RED,strokeWeight=1.5,strokeAlign="inside")
        txt(f,cx+12,582,w-36,c+" Chip Label",c,14,bold=True)
        V(f,cx+w-22,585,10,10,c+" Chip Undo","M 0 0 L 10 10 M 10 0 L 0 10",color=SUB,sw=2)
    # mic
    for i,(d,o) in enumerate([(176,0.12),(140,0.22),(112,0.4)]):
        E(f,196.5-d/2,722-d/2,d,"Mic Glow %d"%i,RED,opacity=o)
    E(f,148.5,674,96,"Mic Button",RED,stroke="#FFFFFF",strokeWeight=3,strokeAlign="inside")
    R(f,186.5,694,20,34,"Mic Body","#FFFFFF",10)
    V(f,180.5,712,32,24,"Mic Stand","M 0 0 C 0 14 32 14 32 0 M 16 12 L 16 22",sw=3)
    for i,h in enumerate([10,22,34,18,28,12]):
        R(f,32+i*10,636-h/2+18,5,h,"Wave L%d"%i,RED,2.5)
        R(f,306+i*10,636-h/2+18,5,[12,28,18,34,22,10][i],"Wave R%d"%i,RED,2.5)
    txt(f,24,800,345,"Listening Label","Listening… release to send",14,"#FFFFFF",True,"center")
def settings(x):
    f=fbase("FrameFlow - Settings AI",x)
    V(f,28,64,10,18,"Back Chevron","M 10 0 L 0 9 L 10 18",sw=2.5)
    txt(f,24,96,345,"Settings Title","Settings",30,bold=True)
    txt(f,24,152,345,"AI Section Label","AI AGENT",13,SUB,True)
    R(f,24,178,345,128,"Key Card",CARD,18)
    txt(f,40,192,300,"Key Label","OpenRouter API key",15,bold=True)
    R(f,40,222,313,48,"Key Field",BG,12,stroke="#4A4A52",strokeWeight=1,strokeAlign="inside")
    txt(f,54,236,240,"Key Value","sk-or-••••••••••••3f9a",16)
    E(f,319,236,20,"Eye Icon","#6E6E76")
    E(f,325,242,8,"Eye Pupil",BG)
    txt(f,40,280,313,"Key Note","Stored in Keychain / Keystore. Never logged.",12,SUB)
    R(f,24,318,345,56,"Delete Row",CARD,18)
    txt(f,40,336,313,"Delete Label","Delete key",16,RED,True)
    R(f,24,386,345,64,"Model Row",CARD,18)
    txt(f,40,396,200,"Model Label","Model",16,bold=True)
    txt(f,40,420,260,"Model Value","Fast tool-calling model",13,SUB)
    V(f,343,410,8,14,"Model Chevron","M 0 0 L 8 7 L 0 14",color=SUB,sw=2.2)
    R(f,24,462,345,64,"Voice Row",CARD,18)
    txt(f,40,472,220,"Voice Label","Voice replies",16,bold=True)
    txt(f,40,496,220,"Voice Desc","Agent speaks its answers",13,SUB)
    toggle(f,301,479,"Voice",True)
    txt(f,24,558,345,"Effects Section Label","EFFECTS",13,SUB,True)
    R(f,24,584,345,56,"Default Lens Row",CARD,18)
    txt(f,40,602,200,"Default Lens Label","Default lens",16,bold=True)
    txt(f,240,602,96,"Default Lens Value","Off",15,SUB,align="right")
    V(f,343,605,8,14,"Lens Chevron","M 0 0 L 8 7 L 0 14",color=SUB,sw=2.2)
FEAT=[effects_lens,effects_time,effects_light,edit_timeline,voice_agent,settings]
for i,fn in enumerate(FEAT): fn(i*473)
