import json
cmds=[];nid=[1]
def add(c,p):
    cmds.append({"command":c,"params":p}); nid[0]+=1; return nid[0]
RED="#E5302A"
def txt(f,x,y,w,name,t,size,color="#FFFFFF",bold=False,align="left",op=1):
    p={"fontSize":size,"fill":color,"textAlign":align,"textAutoResize":"height","opacity":op}
    if bold: p["fontStyle"]="Bold"
    return add("node.create",{"type":"text","parent":f,"x":x,"y":y,"width":w,"name":name,"text":t,"props":p})
def check(f,x,y,d,name):
    add("node.create",{"type":"ellipse","parent":f,"x":x,"y":y,"width":d,"height":d,"name":name+" Circle","props":{"fill":RED}})
    k=d/28
    add("node.create",{"type":"vector","parent":f,"x":x+7*k,"y":y+8.5*k,"width":14*k,"height":11*k,"name":name+" Mark","path":"M 0 6 L 5 11 L 14 0","props":{"fills":[],"stroke":"#FFFFFF","strokeWeight":max(2.5,3*k),"strokeCap":"round","strokeJoin":"round"}})
MODES=[("Slow Motion","8x · every frame"),("Normal Speed","30 fps · every 8th frame"),("Time-lapse","1 frame/sec"),("Cinematic","24 fps · motion blur")]
def base(name,x):
    return add("frame.create",{"x":x,"y":0,"width":393,"height":852,"name":name,"props":{"fill":"#121214","clip":True}})
def creating(x):
    f=base("FrameFlow - Creating",x)
    txt(f,24,60,345,"Title","Creating versions",26,bold=True)
    add("node.create",{"type":"rectangle","parent":f,"x":24,"y":112,"width":345,"height":80,"name":"Source Card","props":{"fill":"#1E1E22","cornerRadius":16}})
    add("node.create",{"type":"rectangle","parent":f,"x":36,"y":124,"width":56,"height":56,"name":"Source Thumbnail","props":{"fill":"#3A3A42","cornerRadius":10}})
    txt(f,106,132,250,"Source Label","Source · 240 fps · 00:12",16,bold=True)
    txt(f,106,156,250,"Source Sub","2,880 frames · 1080p",13,"#8E8E96")
    states=["done","progress","queued","queued"]
    for i,((t,sub),st) in enumerate(zip(MODES,states)):
        y=216+i*110
        add("node.create",{"type":"rectangle","parent":f,"x":24,"y":y,"width":345,"height":96,"name":t+" Tile","props":{"fill":"#1E1E22","cornerRadius":18,"stroke":RED if st=="progress" else "#2C2C32","strokeWeight":1.5,"strokeAlign":"inside"}})
        txt(f,44,y+22,240,t+" Title",t,19,bold=True,op=1 if st!="queued" else 0.6)
        txt(f,44,y+50,240,t+" Detail",sub,13,"#8E8E96")
        if st=="done": check(f,321,y+34,28,t+" Check")
        elif st=="progress":
            txt(f,289,y+24,60,t+" Percent","62%",15,RED,True,"right")
            add("node.create",{"type":"rectangle","parent":f,"x":44,"y":y+76,"width":305,"height":6,"name":t+" Progress Track","props":{"fill":"#2C2C32","cornerRadius":3}})
            add("node.create",{"type":"rectangle","parent":f,"x":44,"y":y+76,"width":189,"height":6,"name":t+" Progress Fill","props":{"fill":RED,"cornerRadius":3}})
        else: txt(f,269,y+38,80,t+" Status","Queued",13,"#6E6E76",align="right")
    txt(f,24,676,345,"Sampling Note","Extracting frames from your video…",13,"#8E8E96",align="center")
def saved(x):
    f=base("FrameFlow - Saved",x)
    check(f,164,84,64,"Saved Hero")
    txt(f,24,166,345,"Title","Saved to Camera Roll",26,bold=True,align="center")
    txt(f,24,204,345,"Subtitle","4 versions made from your video",14,"#8E8E96",align="center")
    for i,(t,sub) in enumerate(MODES):
        y=256+i*76
        add("node.create",{"type":"rectangle","parent":f,"x":24,"y":y,"width":345,"height":64,"name":t+" Row","props":{"fill":"#1E1E22","cornerRadius":16}})
        txt(f,44,y+12,240,t+" Title",t,17,bold=True)
        txt(f,44,y+36,240,t+" Detail",sub,12,"#8E8E96")
        check(f,325,y+18,28,t+" Check")
    add("node.create",{"type":"rectangle","parent":f,"x":24,"y":672,"width":345,"height":60,"name":"Choose Another Video Button","props":{"fill":RED,"cornerRadius":30}})
    txt(f,24,690,345,"Choose Another Video Label","Choose Another Video",18,bold=True,align="center")
    add("node.create",{"type":"rectangle","parent":f,"x":24,"y":746,"width":345,"height":52,"name":"View in Photos Button","props":{"fills":[],"cornerRadius":26,"stroke":"#FFFFFF","strokeWeight":1.5,"strokeAlign":"inside","opacity":0.9}})
    txt(f,24,761,345,"View in Photos Label","View in Photos",16,align="center")
def pick(x):
    f=base("FrameFlow - Pick a video",x)
    txt(f,24,60,345,"App Title","FrameFlow",30,bold=True)
    txt(f,24,102,345,"Tagline","Turn one video into four",15,"#8E8E96")
    add("node.create",{"type":"rectangle","parent":f,"x":24,"y":146,"width":345,"height":60,"name":"Choose from Photos Button","props":{"fill":RED,"cornerRadius":30}})
    txt(f,24,164,345,"Choose from Photos Label","Choose from Photos",18,bold=True,align="center")
    txt(f,24,234,345,"Recent Label","Recent videos",14,"#8E8E96",bold=True)
    vids=[("0:12","240 fps"),("0:31",None),("0:08","120 fps"),("1:04",None),("0:19","240 fps"),("0:45",None)]
    for i,(d,b) in enumerate(vids):
        cx=24+(i%2)*178.5; cy=264+(i//2)*130
        n="Video %d"%(i+1)
        add("node.create",{"type":"rectangle","parent":f,"x":cx,"y":cy,"width":166.5,"height":118,"name":n+" Thumbnail","props":{"fill":"#2E2E34","cornerRadius":14,"stroke":RED if i==0 else "#2E2E34","strokeWeight":3,"strokeAlign":"inside"}})
        if b:
            add("node.create",{"type":"rectangle","parent":f,"x":cx+10,"y":cy+10,"width":58,"height":20,"name":n+" FPS Badge","props":{"fill":"#000000","opacity":0.6,"cornerRadius":10}})
            txt(f,cx+10,cy+13,58,n+" FPS Label",b,11,bold=True,align="center")
        txt(f,cx+96,cy+92,60,n+" Duration",d,12,bold=True,align="right")
    check(f,24+166.5-34,264+10,24,"Selected")
    txt(f,24,664,345,"HFR Hint","High-frame-rate videos give the smoothest slow motion",12,"#6E6E76",align="center")
pick(0)
creating(473)
saved(946)
exec(open("gen_features.py").read())
json.dump(cmds,open("script.json","w"),indent=1)
