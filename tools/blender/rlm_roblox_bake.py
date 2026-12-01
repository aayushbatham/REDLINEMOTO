"""
Redline Moto - Blender -> Roblox bike pipeline.

Builds Roblox-ready low-poly parts from the high-poly prep scene:
  1. group source meshes into Roblox parts (one MeshPart each, <= 20k tris)
  2. decimate copies (high-poly source is never modified)
  3. lay out ONE new UV set (Roblox supports a single UV set, 0..1)
  4. bake Color / Normal / Roughness / Metalness (+ alpha where needed) from the high-poly
  5. export one GLB + PNG maps + rig.json (pivots/axes for the Roblox rig)

Run inside Blender (cbr650r_prep.blend, scene CBR650R_Prep):
    exec(open(r"F:/Work/Redline Moto/tools/blender/rlm_roblox_bake.py").read())
    build_all()             # or build_group("FrontWheel")
    bake_all()              # or bake_group("FrontWheel")
    export_all()
"""
import bpy, bmesh, json, math, os
import mathutils

ROOT = r"F:/Work/Redline Moto"
EXPORT_DIR = os.path.join(ROOT, "assets", "export", "cbr650r")
TEX_DIR = os.path.join(EXPORT_DIR, "textures")
LOW_COLLECTION = "RLM_Low"
UV_NAME = "RobloxUV"
ROBLOX_TRI_LIMIT = 20000

# group -> (target tris, texture size, rig parent pivot, needs alpha)
GROUPS = {
    "Bodywork":     (19500, 1024, "Body", False),
    "Engine":       (15000, 1024, "Body", False),
    "Frame":        (12000, 1024, "Body", False),
    "Swingarm":     (9000, 1024, "Swingarm", False),
    "SteeringHead": (11000, 1024, "SteeringHead", False),
    "ForkLowers":   (7000, 1024, "ForkLowers", False),
    "FrontWheel":   (6000, 1024, "FrontWheel", False),
    "RearWheel":    (7000, 1024, "RearWheel", False),
    "FrontDisc":    (2500, 512, "FrontWheel", True),
    "RearDisc":     (1500, 512, "RearWheel", True),
    "Headlights":   (800, 512, "Headlights", False),
    "Taillights":   (1500, 512, "Taillights", False),
    "IndicatorL":   (900, 256, "IndicatorL", False),
    "IndicatorR":   (900, 256, "IndicatorR", False),
    "Dash":         (139, 512, "Dash", False),
    "Glass":        (3000, 0, "Body", False),   # no bake: flat transparent material
}

# Decal-only geometry (alpha-clipped overlays incl. OEM logos): excluded from the Roblox parts,
# otherwise their transparent areas bake as solid rectangles.
DECAL_MATERIALS = {"Material.003", "Material.004", "Material.001", "hondalogo1", "abslogo", "1honda"}

# Silhouette-critical, already-cheap meshes that are never decimated (round tyre outline).
KEEP_FULL_MATERIALS = {"tire11", "sidewall1"}


def group_of(o):
    n = o.name
    mat = o.data.materials[0].name if o.data.materials else ""
    par = o.parent.name if o.parent else ""
    if mat in DECAL_MATERIALS:
        return None
    if mat == "windows1":
        return "Glass"
    if par in ("Headlights", "Taillights", "IndicatorL", "IndicatorR", "Dash"):
        return par
    if n.startswith("bikedisc_f"):
        return "FrontDisc" if mat == "Material.010" else "FrontWheel"
    if n.startswith("bikedisc_r"):
        return "RearDisc" if mat == "Material.008" else "RearWheel"
    if par in ("FrontWheel", "RearWheel", "ForkLowers", "SteeringHead", "Swingarm"):
        return par
    if n.startswith(("bodyshell", "misc_c", "misc_d")):
        return "Bodywork"
    if n.startswith(("enginecbr", "misc_a")):
        return "Engine"
    return "Frame"  # chassis*, misc_b, misc_g, rear shock


def src_scene():
    return bpy.data.scenes["CBR650R_Prep"]


def high_objects(group):
    return [o for o in src_scene().objects
            if o.type == "MESH" and o.users_collection[0].name != LOW_COLLECTION and group_of(o) == group]


def tris(me):
    return sum(len(p.vertices) - 2 for p in me.polygons)


def low_collection():
    col = bpy.data.collections.get(LOW_COLLECTION)
    if col is None:
        col = bpy.data.collections.new(LOW_COLLECTION)
        src_scene().collection.children.link(col)
    return col


# ----------------------------------------------------------------------------------------------
# 1-3: build low-poly part
# ----------------------------------------------------------------------------------------------
def _clean_copy(o):
    """World-space mesh copy with coincident vertices welded."""
    me = o.data.copy()
    me.transform(o.matrix_world)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bm.to_mesh(me)
    bm.free()
    for uv in list(me.uv_layers):
        me.uv_layers.remove(uv)
    for ca in list(me.color_attributes):
        me.color_attributes.remove(ca)
    return me


def _solve_ratio(counts, target, floor=60):
    """Global decimation ratio r so that sum(max(min(t, floor), t*r)) ~= target."""
    def total(r):
        return sum(max(min(t, floor), t * r) for t in counts)
    if total(1.0) <= target:
        return 1.0
    lo, hi = 0.0, 1.0
    for _ in range(40):
        mid = (lo + hi) / 2
        if total(mid) > target:
            hi = mid
        else:
            lo = mid
    return lo


def build_group(group):
    target, _, _, _ = GROUPS[group]
    srcs = high_objects(group)
    assert srcs, f"no source meshes for {group}"
    col = low_collection()
    name = f"RLM_{group}"
    old = bpy.data.objects.get(name)
    if old:
        bpy.data.objects.remove(old, do_unlink=True)
    old_me = bpy.data.meshes.get(name)
    if old_me and old_me.users == 0:
        bpy.data.meshes.remove(old_me)

    meshes = [_clean_copy(o) for o in srcs]
    keep = [o.data.materials[0].name in KEEP_FULL_MATERIALS for o in srcs]
    fixed = sum(tris(m) for m, k in zip(meshes, keep) if k)
    ratio = _solve_ratio([tris(m) for m, k in zip(meshes, keep) if not k], target - fixed)
    parts = []
    for me, k in zip(meshes, keep):
        tmp = bpy.data.objects.new("tmp_" + me.name, me)
        col.objects.link(tmp)
        t = tris(me)
        r = 1.0 if k else max(ratio, min(1.0, 60 / max(t, 1)))
        if r < 0.999:
            mod = tmp.modifiers.new("dec", "DECIMATE")
            mod.decimate_type = "COLLAPSE"
            mod.ratio = r
            mod.use_collapse_triangulate = True
            dg = bpy.context.evaluated_depsgraph_get()
            ev = tmp.evaluated_get(dg)
            new = bpy.data.meshes.new_from_object(ev)
            tmp.modifiers.clear()
            old_me = tmp.data
            tmp.data = new
            bpy.data.meshes.remove(old_me)
        parts.append(tmp)

    # join into one object
    bm = bmesh.new()
    for p in parts:
        bm.from_mesh(p.data)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-7)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    if me.validate(verbose=False):
        print(f"{name}: invalid geometry repaired by validate()")
    for p in parts:
        d = p.data
        bpy.data.objects.remove(p, do_unlink=True)
        bpy.data.meshes.remove(d)
    obj = bpy.data.objects.new(name, me)
    col.objects.link(obj)

    # origin at the rig pivot of the assembly this part belongs to
    pivot = src_scene().objects[GROUPS[group][2]].matrix_world.translation.copy()
    me.transform(mathutils.Matrix.Translation(-pivot))
    obj.location = pivot

    # shading: smooth with hard edges by angle
    for p in me.polygons:
        p.use_smooth = True
    with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj], selected_editable_objects=[obj]):
        bpy.ops.object.shade_smooth_by_angle(angle=math.radians(35))

    # single UV set
    uv = me.uv_layers.new(name=UV_NAME)
    me.uv_layers.active = uv
    _smart_uv(obj)

    obj["rlm_group"] = group
    obj["rlm_src_tris"] = sum(tris(o.data) for o in srcs)
    print(f"{name}: {obj['rlm_src_tris']} -> {tris(me)} tris (ratio {ratio:.3f})")
    assert tris(me) <= ROBLOX_TRI_LIMIT, f"{name} exceeds Roblox limit"
    return obj


def _smart_uv(obj):
    view = bpy.context.view_layer
    for o in view.objects:
        o.select_set(False)
    obj.select_set(True)
    view.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.003, area_weight=0.0,
                             correct_aspect=True, scale_to_bounds=False)
    bpy.ops.uv.pack_islands(margin=0.003, rotate=True)
    bpy.ops.object.mode_set(mode="OBJECT")


def build_all():
    return [build_group(g) for g in GROUPS]


# ----------------------------------------------------------------------------------------------
# 4: bake
# ----------------------------------------------------------------------------------------------
def _setup_cycles():
    scn = bpy.context.scene
    try:
        scn.render.engine = "CYCLES"
    except TypeError as e:
        raise RuntimeError(f"Cycles not available: {e}")
    prefs = bpy.context.preferences.addons["cycles"].preferences
    for dev_type in ("OPTIX", "CUDA"):
        try:
            prefs.compute_device_type = dev_type
            prefs.get_devices()
            if any(d.type == dev_type for d in prefs.devices):
                for d in prefs.devices:
                    d.use = d.type == dev_type
                scn.cycles.device = "GPU"
                break
        except TypeError:
            continue
    scn.cycles.samples = 8
    scn.cycles.use_denoising = False
    b = scn.render.bake
    b.use_selected_to_active = True
    b.use_cage = False
    b.cage_extrusion = 0.006
    b.max_ray_distance = 0.03
    b.margin = 8
    b.use_clear = True
    return scn.cycles.device


def _new_image(name, size, non_color, alpha=False):
    img = bpy.data.images.get(name)
    if img:
        bpy.data.images.remove(img)
    img = bpy.data.images.new(name, size, size, alpha=alpha, float_buffer=False)
    img.colorspace_settings.name = "Non-Color" if non_color else "sRGB"
    return img


def _bake_target_material(low, img):
    """Low object gets a temp material whose active node is the image to bake into."""
    mat = bpy.data.materials.get("RLM_BAKE_TMP") or bpy.data.materials.new("RLM_BAKE_TMP")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.nodes.active = tex
    nt.nodes.new("ShaderNodeOutputMaterial")
    low.data.materials.clear()
    low.data.materials.append(mat)


def _principled(m):
    return next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")


class _EmitSwap:
    """Temporarily route a per-material value (metallic or alpha) into emission for an EMIT bake."""

    def __init__(self, materials, what):
        self.materials, self.what, self.saved = materials, what, []

    def __enter__(self):
        for m in self.materials:
            b = _principled(m)
            nt = m.node_tree
            em_links = [(l.from_socket, l.to_socket) for l in b.inputs["Emission Color"].links]
            self.saved.append((m, tuple(b.inputs["Emission Color"].default_value),
                               b.inputs["Emission Strength"].default_value, em_links))
            for l in list(b.inputs["Emission Color"].links):
                nt.links.remove(l)
            b.inputs["Emission Strength"].default_value = 1.0
            if self.what == "metal":
                v = b.inputs["Metallic"].default_value
                b.inputs["Emission Color"].default_value = (v, v, v, 1)
            elif self.what == "color":
                # DIFFUSE colour bakes return black for metallic surfaces, so bake albedo through emission
                bc = b.inputs["Base Color"]
                if bc.is_linked:
                    nt.links.new(bc.links[0].from_socket, b.inputs["Emission Color"])
                else:
                    b.inputs["Emission Color"].default_value = tuple(bc.default_value)
            else:  # alpha
                a = b.inputs["Alpha"]
                if a.is_linked:
                    nt.links.new(a.links[0].from_socket, b.inputs["Emission Color"])
                else:
                    v = a.default_value
                    b.inputs["Emission Color"].default_value = (v, v, v, 1)
        return self

    def __exit__(self, *exc):
        for m, col, strength, links in self.saved:
            b = _principled(m)
            nt = m.node_tree
            for l in list(b.inputs["Emission Color"].links):
                nt.links.remove(l)
            b.inputs["Emission Color"].default_value = col
            b.inputs["Emission Strength"].default_value = strength
            for fs, ts in links:
                nt.links.new(fs, ts)


def bake_group(group, only=None):
    """only: optional subset of pass labels, e.g. {"Color"}; other maps are reloaded from disk."""
    target, size, _, needs_alpha = GROUPS[group]
    low = bpy.data.objects[f"RLM_{group}"]
    if size == 0:
        _glass_material(low)
        return
    device = _setup_cycles()
    highs = high_objects(group)
    view = bpy.context.view_layer
    for o in view.objects:
        o.select_set(False)
        o.hide_set(False)
    for h in highs:
        h.hide_render = False
        h.select_set(True)
    low.select_set(True)
    view.objects.active = low
    mats = {s.material for h in highs for s in h.material_slots if s.material}
    os.makedirs(TEX_DIR, exist_ok=True)

    out = {}
    passes = [("Color", "EMIT", False), ("Normal", "NORMAL", True),
              ("Roughness", "ROUGHNESS", True), ("Metalness", "EMIT", True)]
    if needs_alpha:
        passes.append(("Alpha", "EMIT", True))
    swaps = {"Color": "color", "Metalness": "metal", "Alpha": "alpha"}
    for label, btype, non_color in passes:
        if only is not None and label not in only and not (label == "Alpha" and "Color" in only):
            path = os.path.join(TEX_DIR, f"{group}_{label}.png")
            img = bpy.data.images.get(f"RLM_{group}_{label}")
            if img is None:
                img = bpy.data.images.load(path)
                img.name = f"RLM_{group}_{label}"
            img.colorspace_settings.name = "Non-Color" if non_color else "sRGB"
            out[label] = img
            continue
        img = _new_image(f"RLM_{group}_{label}", size, non_color, alpha=(label == "Color" and needs_alpha))
        _bake_target_material(low, img)
        kw = dict(type=btype)
        if btype == "NORMAL":
            kw["normal_space"] = "TANGENT"
        if label in swaps:
            with _EmitSwap(mats, swaps[label]):
                bpy.ops.object.bake(**kw)
        else:
            bpy.ops.object.bake(**kw)
        out[label] = img

    if needs_alpha and "Alpha" in out:  # pack alpha into the colour map's A channel
        col, alp = out["Color"], out.pop("Alpha")
        px = list(col.pixels)
        ap = alp.pixels[:]
        px[3::4] = ap[0::4]
        col.alpha_mode = "STRAIGHT"
        col.pixels[:] = px
        bpy.data.images.remove(alp)

    for label, img in out.items():
        path = os.path.join(TEX_DIR, f"{group}_{label}.png")
        img.filepath_raw = path
        img.file_format = "PNG"
        img.save()
    _final_material(low, out, needs_alpha)
    print(f"baked {group} on {device}: {list(out)} @ {size}px")


def _final_material(low, imgs, alpha):
    name = f"RLM_{low['rlm_group']}"
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    b = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(b.outputs[0], out.inputs[0])

    def tex(img):
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = img
        return t
    c = tex(imgs["Color"])
    nt.links.new(c.outputs["Color"], b.inputs["Base Color"])
    if alpha:
        nt.links.new(c.outputs["Alpha"], b.inputs["Alpha"])
        mat.surface_render_method = "DITHERED"
    n = tex(imgs["Normal"])
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(n.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs[0], b.inputs["Normal"])
    r = tex(imgs["Roughness"])
    nt.links.new(r.outputs["Color"], b.inputs["Roughness"])
    m = tex(imgs["Metalness"])
    nt.links.new(m.outputs["Color"], b.inputs["Metallic"])
    low.data.materials.clear()
    low.data.materials.append(mat)


def _glass_material(low):
    mat = bpy.data.materials.get("RLM_Glass") or bpy.data.materials.new("RLM_Glass")
    mat.use_nodes = True
    b = _principled(mat)
    b.inputs["Base Color"].default_value = (0.02, 0.02, 0.025, 1)
    b.inputs["Roughness"].default_value = 0.03
    b.inputs["Alpha"].default_value = 0.35
    mat.surface_render_method = "BLENDED"
    low.data.materials.clear()
    low.data.materials.append(mat)


def bake_all():
    for g in GROUPS:
        bake_group(g)


# ----------------------------------------------------------------------------------------------
# 5: export
# ----------------------------------------------------------------------------------------------
def rig_data():
    scn = src_scene()
    def m(name):
        return scn.objects[name].matrix_world
    steer_axis = (m("SteeringHead").to_3x3() @ mathutils.Vector((0, 0, 1))).normalized()
    parts = {}
    for g, (_, _, piv, _) in GROUPS.items():
        o = bpy.data.objects.get(f"RLM_{g}")
        if o:
            parts[g] = {"pivot": piv, "origin_m": list(o.location), "tris": tris(o.data)}
    pivots = {n: list(m(n).translation) for n in
              ("RLM_Root", "Body", "SteeringHead", "ForkLowers", "FrontWheel", "Swingarm", "RearWheel",
               "Headlights", "Taillights", "IndicatorL", "IndicatorR", "Dash")}
    return {
        "units": "metres, Blender Z-up / +Y forward (glTF: Y-up, -Z forward)",
        "pivots_m": pivots,
        "steering_axis": list(steer_axis),
        "wheel_spin_axis": [1, 0, 0],
        "swingarm_axis": [1, 0, 0],
        "parts": parts,
    }


ROBLOX_UPLOAD_LIMIT_MB = 20  # Open Cloud upload limit per file (MCP)


def export_all(jpeg_quality=90):
    """jpeg_quality: textures without alpha are written as JPEG (alpha maps stay PNG) to stay
    under the Open Cloud upload limit. Pass None for lossless PNG."""
    os.makedirs(EXPORT_DIR, exist_ok=True)
    lows = [o for o in low_collection().objects if o.type == "MESH"]
    view = bpy.context.view_layer
    for o in view.objects:
        o.select_set(False)
    for o in lows:
        o.select_set(True)
    path = os.path.join(EXPORT_DIR, "RedlineBike_CBR650R.glb")
    kw = dict(filepath=path, export_format="GLB", use_selection=True, export_apply=True,
              export_yup=True, export_materials="EXPORT",
              export_image_format="JPEG" if jpeg_quality else "AUTO")
    if jpeg_quality:
        props = bpy.ops.export_scene.gltf.get_rna_type().properties
        for name in ("export_image_quality", "export_jpeg_quality"):
            if name in props:
                kw[name] = jpeg_quality
                break
    bpy.ops.export_scene.gltf(**kw)
    size_mb = os.path.getsize(path) / 1e6
    print(f"GLB size {size_mb:.1f} MB (upload limit {ROBLOX_UPLOAD_LIMIT_MB} MB)")
    with open(os.path.join(EXPORT_DIR, "rig.json"), "w") as f:
        json.dump(rig_data(), f, indent=2)
    total = sum(tris(o.data) for o in lows)
    print(f"exported {len(lows)} parts, {total} tris -> {path}")
    return path
