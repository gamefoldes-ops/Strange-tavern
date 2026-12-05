import re, sys, math

path = sys.argv[1]
txt = open(path, encoding="utf-8").read()

ext = {}
for m in re.finditer(r'^\[ext_resource type="([^"]+)" path="([^"]+)"(?: uid="[^"]*")? id="([^"]+)"\]', txt, re.M):
    ext[m.group(3)] = (m.group(1), m.group(2))
for m in re.finditer(r'^\[ext_resource type="([^"]+)" uid="[^"]*" path="([^"]+)" id="([^"]+)"\]', txt, re.M):
    ext[m.group(3)] = (m.group(1), m.group(2))

SKIP = ("transform", "mesh", "shape", "material_override", "visible", "light_energy", "environment",
        "sky", "shadow_enabled", "amount", "lifetime", "texture", "script")

blocks = re.split(r'^\[node ', txt, flags=re.M)[1:]
nodes, order = {}, []
for b in blocks:
    block = b.split("\n\n")[0]
    head = b.split("\n", 1)[0]
    name = re.search(r'name="([^"]*)"', head).group(1)
    pm = re.search(r'parent="([^"]*)"', head)
    p = pm.group(1) if pm else None
    typ = re.search(r'type="([^"]*)"', head)
    inst = re.search(r'instance=ExtResource\("([^"]*)"\)', head)
    scr = re.search(r'^script = ExtResource\("([^"]*)"\)', block, re.M)
    tr = re.search(r'^transform = Transform3D\(([^)]*)\)', block, re.M)
    pos = ""
    if tr:
        v = [float(x) for x in tr.group(1).split(",")]
        if len(v) >= 13:
            pos = " @ %.2f %.2f %.2f" % (v[9], v[10], v[11])
            sx = math.hypot(v[0], v[3], v[6]); sy = math.hypot(v[1], v[4], v[7]); sz = math.hypot(v[2], v[5], v[8])
            if max(abs(sx - 1), abs(sy - 1), abs(sz - 1)) > 0.005:
                pos += " s%.2f/%.2f/%.2f" % (sx, sy, sz)
    if p is None:
        rel, ppath = "", None
    elif p == ".":
        rel, ppath = name, ""
    else:
        rel, ppath = p + "/" + name, p
    fields = []
    for m in re.finditer(r'^(\w+) = (.+)$', block, re.M):
        k, val = m.group(1), m.group(2).strip()
        if k in SKIP:
            continue
        fields.append((k, val[:70] + ("..." if len(val) > 70 else "")))
    extra = []
    if inst:
        extra.append("GLB=" + ext.get(inst.group(1), ("?", "?"))[1].split("/")[-1])
    if scr:
        extra.append("gd=" + ext.get(scr.group(1), ("?", "?"))[1].split("/")[-1])
    if typ is None:
        extra.append("instance")
    nodes[rel] = dict(name=name, ppath=ppath, label="  [" + ", ".join(extra) + "]" + pos, fields=fields)
    order.append(rel)

kids = {}
for n in order:
    kids.setdefault(nodes[n]["ppath"], []).append(n)

want = sys.argv[2] if len(sys.argv) > 2 else ""
depth = int(sys.argv[3]) if len(sys.argv) > 3 else 99


def walk(k, d):
    if want and want not in k:
        pass
    print(("  " * d) + k.split("/")[-1] + nodes[k]["label"])
    if d <= 1:
        for f, v in nodes[k]["fields"]:
            print(("  " * (d + 1)) + "* " + f + " = " + v)
    if d < depth:
        for c in kids.get(k, []):
            walk(c, d + 1)


walk("", 0)
