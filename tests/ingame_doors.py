"""In-game door check: launches the real game hidden with seed 12345, then walks
through each named door and its partner, printing where the player landed.
Usage: python3 tests/ingame_doors.py AZALEA_TOWN#2 AZALEA_GYM#1 VIOLET_CITY#3
Needs the gen1recomp engine with the crystal-dev identity (README, Develop)."""
import json, socket, subprocess, time, os, sys
PORT=int(os.environ.get("BRIDGE_PORT","8798"))
p=subprocess.Popen([os.path.expanduser("~/source/repos/map_randomizer/tools/bridge/run.sh"),"--seed","12345","--port",str(PORT),"--background","on","--speed","4"],stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
for _ in range(120):
    try: s=socket.create_connection(("127.0.0.1",PORT),timeout=120); break
    except OSError: time.sleep(0.5)
f=s.makefile("rwb")
def cmd(**kw):
    f.write((json.dumps(kw)+"\n").encode()); f.flush()
    r=json.loads(f.readline())
    if not r.get("ok"): return {"ERR":r.get("error")}
    return r["result"]
def warps(): return {w["index"]:w for w in cmd(cmd="state")["warps"]}
def try_door(mapid, idx, lay):
    cmd(cmd="debug_teleport", map=mapid, x=0, y=0)
    w=warps()[idx]
    best=None
    for dx,dy in ((0,1),(0,-1),(1,0),(-1,0)):
        r=cmd(cmd="debug_teleport", map=mapid, x=w["x"]+dx, y=w["y"]+dy)
        if "ERR" in r: continue
        r=cmd(cmd="walk_to", x=w["x"], y=w["y"], max_frames=600)
        if r.get("map")!=mapid: best=r; break
    if best is None:
        # carpet/mat warp: stand on it and push off the edge
        for d in ("down","up","left","right"):
            cmd(cmd="debug_teleport", map=mapid, x=w["x"], y=w["y"], facing=d)
            r=cmd(cmd="hold", button=d, frames=40); cmd(cmd="step", frames=90)
            r=cmd(cmd="state")
            if r.get("map_id")!=mapid: best={"map":r["map_id"],"x":r["x"],"y":r["y"]}; break
    want=lay.get(f"{mapid}#{idx}")
    got=(best or {}).get("map"), (best or {}).get("x"), (best or {}).get("y")
    print(f"{mapid}#{idx}: layout -> {want}; vanilla -> {w['dest_map']}#{w['dest_warp']}; landed {got}")
    return want, best
try:
    for _ in range(60):
        st=cmd(cmd="state",seed_detail=True)
        if st.get("seed",{}).get("has_layout"): break
        cmd(cmd="step",frames=30)
    lay=st["seed"]["layout"]
    for door in sys.argv[1:]:
        m,i=door.split("#"); want,res=try_door(m,int(i),lay)
        if want and res:
            dm,di=want.split("#")
            dw=warps().get(int(di)) if res.get("map")==dm else None
            print("   dest warp tile", dw and (dw["x"],dw["y"]), "match" if dw and (dw["x"],dw["y"])==(res["x"],res["y"]) else "check-position")
            # go back through the door we arrived on
            if dw:
                back,res2=try_door(dm,int(di),lay)
finally:
    try: cmd(cmd="quit")
    except Exception as e: print("quit err", e)
    try: p.wait(timeout=30)
    except Exception: p.kill()
    print("exit", p.returncode)
