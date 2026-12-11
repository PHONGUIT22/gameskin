"""
Build the polished WINTER FOLD (The Black Bell) PSX-style 3D horror map
and sculpted low-poly character/hero assets in Blender 5.x.

Visual Polish Upgrades:
  1. Subdivided walls, floors, terrain & sheep with baked Vertex Color AO ("Col")
     so wall corners, baseboards, roof eaves, prop bases, and sheep bellies have rich depth.
  2. Separated interior wooden ceilings (cabin_wood) + structural rafters/purlins
     underneath every snow-covered roof (no exposed snow inside the barn/cabin!).
  3. Smooth shading (flat=False) on organic & cylindrical meshes (sheep fleece,
     stove body/pipe, bell, well stones, rifle barrel, lantern glass/guard).
  4. Upgraded Hero Assets:
     - Storm Lantern: dark translucent glass, glowing inner flame/wick, 4 wire guards, curved bail.
     - Hunting Rifle: sculpted tapered wood stock/grip, trigger guard & trigger, bolt handle, barrel bands.
     - Sheep: subdiv=2 organic fleece with asymmetric wool tufts, tapered sculpted snout,
       recessed eye sockets (eyes sit naturally inside face!), unified wool & ear tag.
  5. Broken CAD straightness: Z-braced barn/cabin/tack doors, diagonal pen braces,
     door/window trim, baseboards, +/-2-4 deg tilted weathered fence posts & lantern posts,
     and transparent RGBA bare human footprint decals (footprint_bare.png).

Outputs:
  - blender/winter_fold.blend
  - assets/models/*.glb + synced to godot_project/assets/models/*.glb
  - renders/*.png (preview renders)
"""
import os
import math
import random
import shutil
import bpy
import bmesh
from mathutils import Vector

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEX_DIR = os.path.join(ROOT_DIR, "assets", "textures")
MODEL_DIR = os.path.join(ROOT_DIR, "assets", "models")
GODOT_MODEL_DIR = os.path.join(ROOT_DIR, "godot_project", "assets", "models")
BLEND_DIR = os.path.join(ROOT_DIR, "blender")
RENDER_DIR = os.path.join(ROOT_DIR, "renders")

for d in (MODEL_DIR, GODOT_MODEL_DIR, BLEND_DIR, RENDER_DIR):
    os.makedirs(d, exist_ok=True)

random.seed(42)


# ---------------------------------------------------------------------------
# Helpers: Scene, Collections, Materials, Subdiv, Vertex Color AO
# ---------------------------------------------------------------------------
def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_collection(name, parent=None):
    col = bpy.data.collections.new(name)
    if parent is None:
        bpy.context.scene.collection.children.link(col)
    else:
        parent.children.link(col)
    return col


def link_obj(obj, col):
    for c in list(obj.users_collection):
        c.objects.unlink(obj)
    col.objects.link(obj)


def make_psx_material(name, tex_filename=None, base_color=(0.5, 0.5, 0.5, 1.0),
                      roughness=0.92, metallic=0.0, emission_color=None, emission_strength=0.0,
                      alpha=1.0, use_tex_alpha=False, use_vertex_ao=True):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputMaterial")
    out.location = (520, 0)

    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (220, 0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.14

    is_transparent = (alpha < 0.99) or use_tex_alpha
    if is_transparent:
        mat.blend_method = 'BLEND'
        if hasattr(mat, "surface_render_method"):
            mat.surface_render_method = 'BLENDED'

    if tex_filename:
        tex_path = os.path.join(TEX_DIR, tex_filename)
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.location = (-380, 120)
        img = bpy.data.images.load(tex_path, check_existing=True)
        tex.image = img
        tex.interpolation = 'Closest'

        if use_vertex_ao and not is_transparent and emission_strength <= 0.0:
            vcol = nt.nodes.new("ShaderNodeVertexColor")
            vcol.layer_name = "Col"
            vcol.location = (-360, -140)
            mix = nt.nodes.new("ShaderNodeMix")
            mix.data_type = 'RGBA'
            mix.blend_type = 'MULTIPLY'
            mix.inputs["Factor"].default_value = 1.0
            mix.location = (-60, 80)
            nt.links.new(tex.outputs["Color"], mix.inputs["A"])
            nt.links.new(vcol.outputs["Color"], mix.inputs["B"])
            nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
        else:
            nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])

        if use_tex_alpha:
            nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
        elif alpha < 0.99:
            bsdf.inputs["Alpha"].default_value = alpha

        if emission_color is not None and emission_strength > 0:
            nt.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
            bsdf.inputs["Emission Strength"].default_value = emission_strength
    else:
        if use_vertex_ao and not is_transparent and emission_strength <= 0.0:
            vcol = nt.nodes.new("ShaderNodeVertexColor")
            vcol.layer_name = "Col"
            vcol.location = (-360, -100)
            mix = nt.nodes.new("ShaderNodeMix")
            mix.data_type = 'RGBA'
            mix.blend_type = 'MULTIPLY'
            mix.inputs["Factor"].default_value = 1.0
            mix.inputs["A"].default_value = base_color
            mix.location = (-60, 80)
            nt.links.new(vcol.outputs["Color"], mix.inputs["B"])
            nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
        else:
            bsdf.inputs["Base Color"].default_value = base_color

        if alpha < 0.99:
            bsdf.inputs["Alpha"].default_value = alpha
        if emission_color is not None and emission_strength > 0:
            bsdf.inputs["Emission Color"].default_value = emission_color
            bsdf.inputs["Emission Strength"].default_value = emission_strength

    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def apply_box_uv(mesh, scale=0.5):
    bm = bmesh.new()
    bm.from_mesh(mesh)
    uv_layer = bm.loops.layers.uv.verify()
    for face in bm.faces:
        n = face.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for loop in face.loops:
            co = loop.vert.co
            if az >= ax and az >= ay:
                u, v = co.x * scale, co.y * scale
            elif ax >= ay and ax >= az:
                u, v = co.y * scale, co.z * scale
            else:
                u, v = co.x * scale, co.z * scale
            loop[uv_layer].uv = (u, v)
    bm.to_mesh(mesh)
    bm.free()


def apply_planar_uv(mesh):
    """Map quad [0..1]x[0..1] cleanly along its 2 largest local axes."""
    bm = bmesh.new()
    bm.from_mesh(mesh)
    uv_layer = bm.loops.layers.uv.verify()
    xs = [v.co.x for v in bm.verts]
    ys = [v.co.y for v in bm.verts]
    zs = [v.co.z for v in bm.verts]
    min_x, max_x = min(xs), max(xs)
    min_y, max_y = min(ys), max(ys)
    min_z, max_z = min(zs), max(zs)
    dx = max(max_x - min_x, 1e-5)
    dy = max(max_y - min_y, 1e-5)
    dz = max(max_z - min_z, 1e-5)
    for face in bm.faces:
        for loop in face.loops:
            co = loop.vert.co
            if dz <= dx and dz <= dy:
                u = (co.x - min_x) / dx
                v = (co.y - min_y) / dy
            elif dx <= dy and dx <= dz:
                u = (co.y - min_y) / dy
                v = (co.z - min_z) / dz
            else:
                u = (co.x - min_x) / dx
                v = (co.z - min_z) / dz
            loop[uv_layer].uv = (u, v)
    bm.to_mesh(mesh)
    bm.free()


def init_white_vcol(mesh):
    if "Col" in mesh.color_attributes:
        col_attr = mesh.color_attributes["Col"]
    else:
        col_attr = mesh.color_attributes.new(name="Col", type='BYTE_COLOR', domain='CORNER')
    mesh.color_attributes.active_color = col_attr
    mesh.color_attributes.render_color_index = 0
    for d in col_attr.data:
        d.color = (1.0, 1.0, 1.0, 1.0)
    return col_attr


def paint_mesh_ao(obj, ao_fn):
    """Bake per-corner Vertex Color AO using world-space & local-space vertex coordinates."""
    mesh = obj.data
    if not mesh or not isinstance(mesh, bpy.types.Mesh):
        return
    col_attr = init_white_vcol(mesh)
    mat_world = obj.matrix_world
    is_floor = ("Floor" in obj.name)
    for poly in mesh.polygons:
        for loop_idx in poly.loop_indices:
            v_idx = mesh.loops[loop_idx].vertex_index
            local_co = mesh.vertices[v_idx].co
            world_co = mat_world @ local_co
            ao = max(0.32, min(1.0, ao_fn(world_co, local_co, is_floor)))
            col_attr.data[loop_idx].color = (ao, ao, ao, 1.0)


def create_mesh_obj(name, bm, col, mat=None, location=(0, 0, 0), rotation=(0, 0, 0),
                    scale=(1, 1, 1), uv_scale=0.5, flat=True, planar_uv=False, subdiv_max_edge=0.0):
    if subdiv_max_edge > 0.0 and len(bm.edges) > 0:
        # Subdivide large walls/floors iteratively so Vertex Color AO has smooth 1.4-1.8m resolution!
        for _ in range(4):
            long_edges = [e for e in bm.edges if e.calc_length() > subdiv_max_edge]
            if not long_edges:
                break
            bmesh.ops.subdivide_edges(bm, edges=long_edges, cuts=1, use_grid_fill=True)

    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.normal_update()
    bm.to_mesh(mesh)
    bm.free()

    if planar_uv:
        apply_planar_uv(mesh)
    else:
        apply_box_uv(mesh, scale=uv_scale)

    for p in mesh.polygons:
        p.use_smooth = (not flat)

    init_white_vcol(mesh)

    obj = bpy.data.objects.new(name, mesh)
    obj.location = location
    obj.rotation_euler = rotation
    obj.scale = scale
    if mat:
        obj.data.materials.append(mat)
    link_obj(obj, col)
    return obj


def make_box(name, sx, sy, sz, col, mat=None, loc=(0, 0, 0), rot=(0, 0, 0),
             uv_scale=0.5, jitter=0.0, flat=True, subdiv_max_edge=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co.x *= sx
        v.co.y *= sy
        v.co.z *= sz
        if jitter > 0:
            v.co.x += random.uniform(-jitter, jitter)
            v.co.y += random.uniform(-jitter, jitter)
            v.co.z += random.uniform(-jitter, jitter)
    return create_mesh_obj(name, bm, col, mat, loc, rot, uv_scale=uv_scale,
                           flat=flat, subdiv_max_edge=subdiv_max_edge)


def make_cylinder(name, r1, r2, depth, segs, col, mat=None, loc=(0, 0, 0), rot=(0, 0, 0),
                  uv_scale=0.5, flat=True):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r1, radius2=r2, depth=depth)
    return create_mesh_obj(name, bm, col, mat, loc, rot, uv_scale=uv_scale, flat=flat)


def make_limb_segment(name, p_start, p_end, r_start, r_end, segs, col, mat=None, uv_scale=1.4, flat=False):
    v0 = Vector(p_start)
    v1 = Vector(p_end)
    diff = v1 - v0
    length = diff.length
    mid = (v0 + v1) * 0.5
    rot = diff.to_track_quat('Z', 'Y').to_euler()
    return make_cylinder(name, r_start, r_end, length, segs, col, mat, loc=mid, rot=rot, uv_scale=uv_scale, flat=flat)


def make_icosphere(name, radius, subdiv, col, mat=None, loc=(0, 0, 0), scale=(1, 1, 1),
                   uv_scale=0.8, jitter=0.0, flat=True):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=subdiv, radius=radius)
    for v in bm.verts:
        v.co.x *= scale[0]
        v.co.y *= scale[1]
        v.co.z *= scale[2]
        if jitter > 0:
            v.co.x += random.uniform(-jitter, jitter)
            v.co.y += random.uniform(-jitter, jitter)
            v.co.z += random.uniform(-jitter, jitter)
    return create_mesh_obj(name, bm, col, mat, loc, uv_scale=uv_scale, flat=flat)


def apply_subsurf(obj, levels=1, uv_scale=1.4):
    """Apply Catmull-Clark Subdivision Surface so organic limbs/head are seamless & rounded."""
    if levels <= 0:
        return obj
    sub = obj.modifiers.new(name="Subsurf", type='SUBSURF')
    sub.levels = levels
    sub.render_levels = levels
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.modifier_apply(modifier=sub.name)
    obj.select_set(False)
    for p in obj.data.polygons:
        p.use_smooth = True
    apply_box_uv(obj.data, scale=uv_scale)
    init_white_vcol(obj.data)
    return obj


def make_organic_tube(name, stations, segs, col, mat=None, uv_scale=1.4,
                      cap_start=True, cap_end=True, tip_len=0.45, subsurf_levels=1):
    """Sweep a seamless parallel-transport elliptical tube along 3D stations [(Vector/tuple, rx, ry), ...]."""
    pts = [Vector(st[0]) for st in stations]
    rxs = [float(st[1]) for st in stations]
    rys = [float(st[2]) for st in stations]
    n = len(pts)

    # Smooth tangents + twist-free parallel transport frames (initial u aligned with local X when possible)
    tangents = []
    for i in range(n):
        if i == 0:
            t = pts[1] - pts[0]
        elif i == n - 1:
            t = pts[-1] - pts[-2]
        else:
            t = pts[i + 1] - pts[i - 1]
        tangents.append(t.normalized() if t.length > 1e-6 else Vector((0, 0, 1)))

    t0 = tangents[0]
    ref = Vector((1.0, 0.0, 0.0)) if abs(t0.x) < 0.88 else Vector((0.0, 1.0, 0.0))
    u = (ref - t0 * ref.dot(t0)).normalized()

    bm = bmesh.new()
    rings = []
    for i in range(n):
        t = tangents[i]
        u_proj = u - t * u.dot(t)
        if u_proj.length > 1e-5:
            u = u_proj.normalized()
        v_dir = t.cross(u).normalized()
        ring = []
        for s in range(segs):
            ang = (s / float(segs)) * math.tau
            co = pts[i] + u * (math.cos(ang) * rxs[i]) + v_dir * (math.sin(ang) * rys[i])
            ring.append(bm.verts.new(co))
        rings.append(ring)

    for i in range(n - 1):
        r0 = rings[i]
        r1 = rings[i + 1]
        for s in range(segs):
            ns = (s + 1) % segs
            bm.faces.new((r0[s], r0[ns], r1[ns], r1[s]))

    if cap_start:
        c0 = pts[0] - tangents[0] * (min(rxs[0], rys[0]) * tip_len)
        v_cap0 = bm.verts.new(c0)
        r0 = rings[0]
        for s in range(segs):
            ns = (s + 1) % segs
            bm.faces.new((r0[ns], r0[s], v_cap0))

    if cap_end:
        c1 = pts[-1] + tangents[-1] * (min(rxs[-1], rys[-1]) * tip_len)
        v_cap1 = bm.verts.new(c1)
        rl = rings[-1]
        for s in range(segs):
            ns = (s + 1) % segs
            bm.faces.new((rl[s], rl[ns], v_cap1))

    obj = create_mesh_obj(name, bm, col, mat, uv_scale=uv_scale, flat=False)
    if subsurf_levels > 0:
        apply_subsurf(obj, levels=subsurf_levels, uv_scale=uv_scale)
    return obj


def make_empty(name, col, loc=(0, 0, 0), rot=(0, 0, 0)):
    e = bpy.data.objects.new(name, None)
    e.location = loc
    e.rotation_euler = rot
    e.empty_display_size = 0.3
    link_obj(e, col)
    return e


def parent_children(parent, children):
    for c in children:
        c.parent = parent


# ---------------------------------------------------------------------------
# AO Functions for Architecture, Terrain, Props & Characters
# ---------------------------------------------------------------------------
def bake_hierarchy_ao(root_obj, ao_fn):
    bpy.context.view_layer.update()

    def recurse(o):
        if o.type == 'MESH':
            paint_mesh_ao(o, ao_fn)
        for ch in o.children:
            recurse(ch)

    recurse(root_obj)


def sheep_ao_fn(world_co, local_co, _is_floor=False):
    # Subtle contact AO underneath belly, under neck/chin, and near hooves!
    ao = 1.0
    if world_co.z < 0.45:
        ao *= 0.68 + 0.32 * max(0.0, world_co.z / 0.45)
    if world_co.y > 0.35 and world_co.z < 0.85:
        ao *= 0.82  # chin/throat shadow
    return ao


def prop_ground_ao_fn(world_co, _local_co, is_floor=False):
    if is_floor:
        return 0.88
    if world_co.z < 0.45:
        return 0.62 + 0.38 * max(0.0, world_co.z / 0.45)
    return 1.0


def terrain_ao_fn(world_co, _local_co, _is_floor=False):
    x, y = world_co.x, world_co.y
    ao = 1.0
    # Darken snow under buildings & fence perimeter so structures ground naturally!
    if abs(x) < 9.0 and 1.2 < y < 25.0:
        d = min(9.0 - abs(x), y - 1.2, 25.0 - y)
        ao = min(ao, max(0.45, 0.90 - min(1.0, d / 1.5) * 0.45))
    if abs(x) < 3.4 and -25.6 < y < -18.4:
        ao = min(ao, 0.52)
    if 10.6 < x < 16.4 and -16.2 < y < -10.8:
        ao = min(ao, 0.55)
    if -16.6 < x < -10.4 and 7.2 < y < 13.8:
        ao = min(ao, 0.55)
    if math.hypot(x + 13.0, y + 3.5) < 1.8:
        ao = min(ao, 0.50)
    if abs(abs(x) - 19.0) < 0.9 and abs(y) < 28.5:
        ao = min(ao, 0.72)
    if abs(abs(y) - 28.0) < 0.9 and abs(x) < 19.5:
        ao = min(ao, 0.72)
    return ao


def barn_ao_fn(world_co, _local_co, is_floor=False):
    x, y, z = world_co.x, world_co.y, world_co.z
    ao = 1.0
    # Vertical ground contact shadow applies to walls/posts, NOT flat floor slabs!
    if not is_floor and z < 0.55:
        ao *= 0.54 + 0.46 * max(0.0, z / 0.55)
    # Ceiling / roof eaves darkening
    if z > 3.6:
        ao *= 0.96 - min(1.0, (z - 3.6) / 2.2) * 0.34
    # Wall corner shadows (X = +-8, Y = 2 / 19.5 / 24)
    dx_wall = min(abs(x + 8.0), abs(x - 8.0))
    dy_wall = min(abs(y - 2.0), abs(y - 19.5), abs(y - 24.0))
    if dx_wall < 1.1:
        ao *= 0.62 + 0.38 * (dx_wall / 1.1)
    if dy_wall < 1.1:
        ao *= 0.62 + 0.38 * (dy_wall / 1.1)
    # Ground-floor contact shadows around central stove, hay troughs, water trough, hay mounds, pen dividers
    if is_floor or z < 0.35:
        d_stove = math.hypot(x, y - 10.5)
        if d_stove < 1.65:
            ao *= 0.52 + 0.48 * (d_stove / 1.65)
        d_mound = math.hypot(x + 1.6, y - 15.6)
        if d_mound < 2.1:
            ao *= 0.54 + 0.46 * (d_mound / 2.1)
        d_stack = math.hypot(x - 1.8, y - 16.2)
        if d_stack < 1.8:
            ao *= 0.56 + 0.44 * (d_stack / 1.8)
        if abs(x) > 5.8 and (abs(y - 6.2) < 1.3 or abs(y - 14.8) < 1.3):
            ao *= 0.62
        if abs(x - 4.8) < 1.2 and abs(y - 3.4) < 0.9:
            ao *= 0.62
        if abs(x) > 3.0 and abs(y - 10.5) < 0.75:
            ao *= 0.66
    return ao


def cabin_ao_fn(world_co, _local_co, is_floor=False):
    x, y, z = world_co.x, world_co.y, world_co.z
    ao = 1.0
    if not is_floor and z < 0.50:
        ao *= 0.56 + 0.44 * max(0.0, z / 0.50)
    if z > 2.4:
        ao *= 0.94 - min(1.0, (z - 2.4) / 1.4) * 0.28
    dx = min(abs(x + 2.6), abs(x - 2.6))
    dy = min(abs(y + 24.8), abs(y + 19.2))
    if dx < 0.85:
        ao *= 0.66 + 0.34 * (dx / 0.85)
    if dy < 0.85:
        ao *= 0.66 + 0.34 * (dy / 0.85)
    if is_floor or z < 0.35:
        if x < -0.8 and y < -21.8:
            ao *= 0.58
        if x > 0.5 and y < -22.5:
            ao *= 0.62
    return ao


# ---------------------------------------------------------------------------
# Materials Library
# ---------------------------------------------------------------------------
def create_materials():
    m = {}
    m["snow"] = make_psx_material("Mat_Snow", "snow_ground.png", roughness=0.95)
    m["barn_red"] = make_psx_material("Mat_Barn_Red", "barn_wood_red.png", roughness=0.92)
    m["cabin_wood"] = make_psx_material("Mat_Cabin_Wood", "cabin_wood_dark.png", roughness=0.92)
    m["fresh_wood"] = make_psx_material("Mat_Fresh_Wood", "rifle_wood.png", roughness=0.88)
    m["roof_snow"] = make_psx_material("Mat_Roof_Snow", "roof_snow_shingles.png", roughness=0.92)
    m["hay"] = make_psx_material("Mat_Hay", "hay_straw.png", roughness=0.96)
    m["wool"] = make_psx_material("Mat_Sheep_Wool", "sheep_wool.png", roughness=0.96)
    m["wool_bloody"] = make_psx_material("Mat_Sheep_Wool_Bloody", "sheep_wool_bloody.png", roughness=0.88)
    m["sheep_face"] = make_psx_material("Mat_Sheep_Face", "sheep_skin_face.png", roughness=0.88)
    m["eye_normal"] = make_psx_material("Mat_Eye_Normal", "sheep_eye_normal.png", roughness=0.28, use_vertex_ao=False)
    m["eye_human"] = make_psx_material("Mat_Eye_Human", "sheep_eye_human.png", roughness=0.22, use_vertex_ao=False)
    m["eye_scary"] = make_psx_material("Mat_Eye_Scary", "changeling_eye_scary.png", roughness=0.18,
                                       emission_color=(1.0, 0.85, 0.65, 1.0), emission_strength=0.45, use_vertex_ao=False)
    m["fang"] = make_psx_material("Mat_Fang_Bone", "fang_bone.png", roughness=0.45)
    m["mouth_dark"] = make_psx_material("Mat_Mouth_Dark", None, base_color=(0.06, 0.008, 0.01, 1.0), roughness=0.9)
    m["iron"] = make_psx_material("Mat_Cast_Iron", "cast_iron.png", roughness=0.75, metallic=0.55)
    m["brass"] = make_psx_material("Mat_Brass_Key", None, base_color=(0.82, 0.66, 0.22, 1.0), roughness=0.35, metallic=0.8)
    m["oil_red"] = make_psx_material("Mat_Oil_Can", None, base_color=(0.56, 0.14, 0.10, 1.0), roughness=0.55, metallic=0.35)
    m["stone"] = make_psx_material("Mat_Well_Stone", None, base_color=(0.30, 0.32, 0.34, 1.0), roughness=0.95)
    m["ice"] = make_psx_material("Mat_Frozen_Water", "frozen_water.png", roughness=0.25)
    m["pine_bark"] = make_psx_material("Mat_Pine_Bark", "pine_bark.png", roughness=0.95)
    m["pine_needles"] = make_psx_material("Mat_Pine_Needles", "pine_needles.png", roughness=0.92)
    m["rifle_wood"] = make_psx_material("Mat_Rifle_Wood", "rifle_wood.png", roughness=0.78)
    m["journal"] = make_psx_material("Mat_Journal", "paper_journal.png", roughness=0.92)
    m["changeling"] = make_psx_material("Mat_Changeling_Bone", "changeling_bone.png", roughness=0.82)
    m["ember"] = make_psx_material("Mat_Ember_Glow", "ember_glow.png", roughness=0.8,
                                   emission_color=(1.0, 0.35, 0.08, 1.0), emission_strength=4.5, use_vertex_ao=False)
    m["lantern_glass"] = make_psx_material("Mat_Lantern_Glass", None,
                                           base_color=(0.88, 0.68, 0.38, 1.0), roughness=0.18,
                                           alpha=0.28, use_vertex_ao=False)
    m["lantern_flame"] = make_psx_material("Mat_Lantern_Flame", None,
                                           base_color=(1.0, 0.72, 0.22, 1.0), roughness=0.4,
                                           emission_color=(1.0, 0.58, 0.14, 1.0), emission_strength=5.5,
                                           use_vertex_ao=False)
    m["ear_tag"] = make_psx_material("Mat_Ear_Tag", None, base_color=(0.82, 0.64, 0.12, 1.0), roughness=0.6)
    m["footprint_decal"] = make_psx_material("Mat_Footprint_Decal", "footprint_bare.png", roughness=0.98,
                                             use_tex_alpha=True, use_vertex_ao=False)
    m["blanket"] = make_psx_material("Mat_Blanket", None, base_color=(0.35, 0.16, 0.14, 1.0), roughness=0.95)
    return m


# ---------------------------------------------------------------------------
# Hero Asset Builders (Sculpted Sheep, Contoured Rifle, Glass+Flame Lantern)
# ---------------------------------------------------------------------------
def build_sheep(name, col, mats, loc=(0, 0, 0), rot_z=0.0, is_changeling=False, upright=False):
    """Sculpted low-poly PSX sheep with subdiv=2 organic wool, tapered snout,
    recessed eye sockets, smooth shading, and baked contact AO.
    Changeling remains visually identical except round human pupils inside sockets."""
    root = make_empty(name, col, loc=loc, rot=(0, 0, rot_z))
    parts = []

    wool_mat = mats["wool"]
    eye_mat = mats["eye_human"] if is_changeling else mats["eye_normal"]
    tag_mat = mats["ear_tag"]

    # 1. Sculpted organic woolly torso (subdiv=2 + asymmetric subtle wool lumpiness + smooth shading!)
    bm_body = bmesh.new()
    bmesh.ops.create_icosphere(bm_body, subdivisions=2, radius=0.42)
    for v in bm_body.verts:
        nx, ny, nz = v.co.x, v.co.y, v.co.z
        lump = 1.0 + 0.08 * math.sin(nx * 11.0 + ny * 7.0) * math.cos(nz * 9.0)
        # Wider hips/shoulders, slightly tucked belly
        v.co.x *= 0.90 * lump
        v.co.y *= 1.48 * lump
        v.co.z *= (0.86 if nz < 0 else 0.96) * lump
    parts.append(create_mesh_obj(f"{name}_Body", bm_body, col, wool_mat,
                                 location=(0, 0, 0.68), uv_scale=1.2, flat=False))

    # Asymmetric wool clumps breaking egg silhouette
    parts.append(make_icosphere(f"{name}_Shoulders", 0.30, 2, col, wool_mat,
                                loc=(0, 0.35, 0.76), scale=(0.90, 0.94, 0.86), uv_scale=1.4, jitter=0.015, flat=False))
    parts.append(make_icosphere(f"{name}_FlankTuftL", 0.20, 1, col, wool_mat,
                                loc=(-0.22, -0.18, 0.74), scale=(0.95, 1.15, 0.85), uv_scale=1.5, jitter=0.015, flat=False))
    parts.append(make_icosphere(f"{name}_FlankTuftR", 0.19, 1, col, wool_mat,
                                loc=(0.20, 0.08, 0.78), scale=(0.90, 1.10, 0.85), uv_scale=1.5, jitter=0.015, flat=False))

    neck = make_cylinder(f"{name}_Neck", 0.17, 0.13, 0.34, 8, col, wool_mat,
                         loc=(0, 0.61, 0.84), rot=(math.radians(38), 0, 0), uv_scale=1.6, flat=False)
    parts.append(neck)

    if is_changeling:
        seam = make_box(f"{name}_ThroatSeam", 0.10, 0.03, 0.025, col, mats["mouth_dark"],
                        loc=(0, 0.73, 0.80), uv_scale=2.0)
        parts.append(seam)

    # 2. Sculpted Tapered Head + Snout with Recessed Eye Sockets!
    bm_head = bmesh.new()
    bmesh.ops.create_cube(bm_head, size=1.0)
    bmesh.ops.subdivide_edges(bm_head, edges=bm_head.edges[:], cuts=1, use_grid_fill=True)
    for v in bm_head.verts:
        # Base box span: X [-0.12..0.12], Y [-0.18..0.24], Z [-0.12..0.12]
        vx, vy, vz = v.co.x, v.co.y, v.co.z
        # Stretch forward into snout (+Y) and taper both X and Z toward the nose!
        t_fwd = (vy + 0.5)  # 0 at back of skull, 1 at nose tip
        width_taper = 1.0 - t_fwd * 0.44
        height_taper = 1.0 - t_fwd * 0.34
        # Slight downward slope along snout bridge
        z_drop = -t_fwd * t_fwd * 0.055
        # Indent eye sockets slightly on the mid-sides (vy around 0.0..0.25, vz >= 0)
        socket_indent = 0.030 if (abs(vx) > 0.35 and -0.15 < vy < 0.32 and vz >= -0.05) else 0.0
        v.co.x = vx * 0.26 * width_taper - math.copysign(socket_indent, vx)
        v.co.y = vy * 0.42
        v.co.z = vz * 0.24 * height_taper + z_drop
    parts.append(create_mesh_obj(f"{name}_Head", bm_head, col, mats["sheep_face"],
                                 location=(0, 0.87, 0.94), rotation=(math.radians(14), 0, 0),
                                 uv_scale=1.8, flat=False))

    # Nostril slit + subtle muzzle bridge
    snout_tip = make_icosphere(f"{name}_Snout", 0.078, 1, col, mats["sheep_face"],
                               loc=(0, 1.06, 0.88), scale=(0.95, 1.05, 0.78), uv_scale=2.0, flat=False)
    parts.append(snout_tip)

    tuft = make_icosphere(f"{name}_Tuft", 0.115, 2, col, wool_mat,
                          loc=(0, 0.78, 1.08), scale=(1.1, 1.15, 0.72), uv_scale=2.0, jitter=0.01, flat=False)
    parts.append(tuft)

    # Drooping ears angled organically
    ear_l = make_box(f"{name}_EarL", 0.17, 0.075, 0.048, col, mats["sheep_face"],
                     loc=(-0.18, 0.76, 1.00), rot=(0, math.radians(24), math.radians(-20)), uv_scale=2.0, flat=False)
    ear_r = make_box(f"{name}_EarR", 0.17, 0.075, 0.048, col, mats["sheep_face"],
                     loc=(0.18, 0.76, 1.00), rot=(0, math.radians(-24), math.radians(20)), uv_scale=2.0, flat=False)
    parts.extend([ear_l, ear_r])

    ear_tag = make_box(f"{name}_EarTag", 0.055, 0.018, 0.085, col, tag_mat,
                       loc=(-0.22, 0.76, 0.93), rot=(0, 0, math.radians(-16)), uv_scale=2.0)
    parts.append(ear_tag)

    # Recessed eyes sitting naturally inside facial eye sockets (angled ~22 deg forward so readable from front & side!)
    for side, sx, yaw_deg in (("L", -0.095, -22.0), ("R", 0.095, 22.0)):
        bm_e = bmesh.new()
        bmesh.ops.create_cube(bm_e, size=1.0)
        for v in bm_e.verts:
            v.co.x *= 0.022
            v.co.y *= 0.078
            v.co.z *= 0.072
        eye = create_mesh_obj(f"{name}_Eye{side}", bm_e, col, eye_mat,
                              location=(sx, 0.91, 0.985), rotation=(0, 0, math.radians(yaw_deg)),
                              flat=True, planar_uv=True)
        parts.append(eye)

    # 4 Smoothly tapered PS1 legs (preserving LegU / LegL names for walking animation!)
    leg_positions = [(-0.19, 0.35), (0.19, 0.35), (-0.19, -0.35), (0.19, -0.35)]
    for idx, (lx, ly) in enumerate(leg_positions):
        leg_u = make_cylinder(f"{name}_LegU{idx}", 0.068, 0.050, 0.32, 7, col, mats["sheep_face"],
                              loc=(lx, ly, 0.42), uv_scale=2.0, flat=False)
        leg_l = make_cylinder(f"{name}_LegL{idx}", 0.048, 0.038, 0.28, 7, col, mats["sheep_face"],
                              loc=(lx, ly, 0.14), uv_scale=2.0, flat=False)
        parts.extend([leg_u, leg_l])

    tail = make_icosphere(f"{name}_Tail", 0.10, 1, col, wool_mat,
                          loc=(0, -0.59, 0.67), scale=(0.85, 0.95, 1.25), uv_scale=2.0, flat=False)
    parts.append(tail)

    parent_children(root, parts)
    bake_hierarchy_ao(root, sheep_ao_fn)

    if upright:
        root.rotation_euler.x = math.radians(-58)
        root.location.z += 0.48

    return root


def build_changeling_true(name, col, mats, loc=(0, 0, 0), rot_z=0.0):
    """Seamless, smoothly sculpted Wendigo / Skinwalker True Form with curved snout,
    recessed glowing eyes, organic U-jaw, curved talons, digitigrade legs, and sweeping antlers."""
    root = make_empty(name, col, loc=loc, rot=(0, 0, rot_z))
    parts = []
    mat_bone = mats["changeling"]

    # 1. Single Seamless Organic Spine: Pelvis -> Hollow Waist -> Ribcage -> Shoulders -> Craning Neck -> Skull Base
    spine_stations = [
        ((0.0, -0.01, 0.90), 0.115, 0.085),
        ((0.0, -0.01, 1.00), 0.165, 0.118),
        ((0.0, -0.01, 1.09), 0.158, 0.112),
        ((0.0,  0.01, 1.26), 0.125, 0.092),
        ((0.0,  0.03, 1.46), 0.145, 0.105),
        ((0.0,  0.05, 1.65), 0.215, 0.148),
        ((0.0,  0.06, 1.82), 0.268, 0.168),
        ((0.0,  0.08, 1.95), 0.240, 0.148),
        ((0.0,  0.11, 2.05), 0.138, 0.108),
        ((0.0,  0.15, 2.15), 0.086, 0.086),
        ((0.0,  0.19, 2.26), 0.075, 0.080),
        ((0.0,  0.20, 2.36), 0.072, 0.078),
    ]
    parts.append(make_organic_tube(f"{name}_TorsoSpine", spine_stations, 14, col, mat_bone,
                                   uv_scale=1.5, cap_start=True, cap_end=True, tip_len=0.35, subsurf_levels=1))

    # 2. Draped Bloody Torn Wool Mantle wrapped cleanly over upper back & shoulders
    bm_wool = bmesh.new()
    bmesh.ops.create_icosphere(bm_wool, subdivisions=3, radius=0.33)
    for v in bm_wool.verts:
        vx, vy, vz = v.co.x, v.co.y, v.co.z
        # Stretch across broad shoulders, drape down back (-Y), hollow out front chest opening (+Y)
        v.co.x = vx * 1.15
        v.co.y = vy * 0.68 - 0.05
        v.co.z = vz * 0.56 - (0.06 if vy < 0.0 else 0.0)
        # Organic tattered fringe
        ripple = 0.022 * math.sin(vx * 18.0 + vy * 14.0) + random.uniform(-0.014, 0.014)
        v.co += v.co.normalized() * ripple
    wool_obj = create_mesh_obj(f"{name}_WoolScraps", bm_wool, col, mats["wool_bloody"],
                               location=(0.0, 0.02, 1.83), uv_scale=1.3, flat=False)
    parts.append(wool_obj)

    # 3. Seamless Sculpted Cranium + Tapered Predatory Snout + Recessed Eye Sockets + Brow Ridges
    p_head = Vector((0.0, 0.23, 2.38))
    bm_sk = bmesh.new()
    bmesh.ops.create_uvsphere(bm_sk, u_segments=26, v_segments=18, radius=1.0)
    for v in bm_sk.verts:
        ux, uy, uz = v.co.x, v.co.y, v.co.z
        fwd = max(0.0, uy - 0.10) / 0.90  # 0 at mid-skull, 1 at snout tip
        # Base organic cranium -> tapering elongated muzzle forward (+Y)
        width_scale = 0.132 * (1.0 - 0.42 * (fwd ** 1.1))
        height_scale = 0.128 * (1.0 - 0.34 * (fwd ** 1.2))
        y_len = 0.175 + (0.085 * (fwd ** 1.35))
        z_arch = -0.048 * (fwd ** 1.7)
        # Carve smooth concave orbital sockets on front-left & front-right faces
        d_sock = ((abs(ux) - 0.52) ** 2) / 0.055 + ((uy - 0.52) ** 2) / 0.075 + ((uz - 0.14) ** 2) / 0.055
        sock_in = math.exp(-d_sock) * 0.046
        # Raise fierce curving brow ridges directly above eye sockets
        d_brow = ((abs(ux) - 0.46) ** 2) / 0.075 + ((uy - 0.55) ** 2) / 0.085 + ((uz - 0.45) ** 2) / 0.038
        brow_out = math.exp(-d_brow) * 0.026
        # Flatten under-palate slightly so jaws meet cleanly
        if uz < -0.35 and uy > 0.05:
            height_scale *= 0.72
        co = Vector((ux * width_scale, uy * y_len, uz * height_scale + z_arch))
        nrm = co.normalized() if co.length > 1e-5 else Vector((0, 1, 0))
        v.co = co - nrm * sock_in + Vector((math.copysign(0.008, ux), 0.014, 0.022)) * (brow_out / 0.026)
    skull_obj = create_mesh_obj(f"{name}_Skull", bm_sk, col, mat_bone, location=p_head, uv_scale=1.6, flat=False)
    parts.append(skull_obj)

    # Smooth Dark Inner Maw / Throat Sphere tucked deeply inside throat
    bm_maw = bmesh.new()
    bmesh.ops.create_uvsphere(bm_maw, u_segments=16, v_segments=12, radius=0.082)
    for v in bm_maw.verts:
        v.co.x *= 0.85
        v.co.y *= 1.05
        v.co.z *= 0.80
    parts.append(create_mesh_obj(f"{name}_MawDark", bm_maw, col, mats["mouth_dark"],
                                 location=p_head + Vector((0.0, 0.038, -0.095)), flat=False))

    # Seamless Curved U-Shaped Lower Jaw / Mandible (hinges cleanly below cheeks in an open shriek!)
    jaw_stations = [
        (p_head + Vector((-0.098, -0.01, -0.055)), 0.028, 0.026),
        (p_head + Vector((-0.088,  0.07, -0.145)), 0.026, 0.028),
        (p_head + Vector((-0.052,  0.16, -0.188)), 0.025, 0.028),
        (p_head + Vector(( 0.000,  0.20, -0.195)), 0.026, 0.032),
        (p_head + Vector(( 0.052,  0.16, -0.188)), 0.025, 0.028),
        (p_head + Vector(( 0.088,  0.07, -0.145)), 0.026, 0.028),
        (p_head + Vector(( 0.098, -0.01, -0.055)), 0.028, 0.026),
    ]
    parts.append(make_organic_tube(f"{name}_Jaw", jaw_stations, 10, col, mat_bone,
                                   uv_scale=1.8, cap_start=True, cap_end=True, subsurf_levels=1))

    # 4. Rounded Glowing Eyes seated deeply inside smooth sockets (NO cube stickers!)
    for side, sx in (("L", -1.0), ("R", 1.0)):
        bm_s = bmesh.new()
        bmesh.ops.create_uvsphere(bm_s, u_segments=14, v_segments=10, radius=0.038)
        for v in bm_s.verts:
            v.co.y *= 0.55
        parts.append(create_mesh_obj(f"{name}_Socket{side}", bm_s, col, mats["mouth_dark"],
                                     location=p_head + Vector((sx * 0.062, 0.112, 0.018)), flat=False))

        bm_e = bmesh.new()
        bmesh.ops.create_uvsphere(bm_e, u_segments=18, v_segments=14, radius=0.030)
        for v in bm_e.verts:
            v.co.x *= 0.96
            v.co.y *= 0.78
            v.co.z *= 0.92
        eye = create_mesh_obj(f"{name}_Eye{side}", bm_e, col, mats["eye_scary"],
                              location=p_head + Vector((sx * 0.062, 0.126, 0.018)),
                              rotation=(0, 0, math.radians(sx * -18)), flat=False, planar_uv=True)
        parts.append(eye)

    # 5. Curved Organic Canines & Teeth along Upper & Lower Jaw Arches
    for side, sx in (("L", -1.0), ("R", 1.0)):
        up_f = [
            (p_head + Vector((sx * 0.058, 0.165, -0.065)), 0.015, 0.015),
            (p_head + Vector((sx * 0.054, 0.172, -0.115)), 0.010, 0.010),
            (p_head + Vector((sx * 0.048, 0.155, -0.155)), 0.002, 0.002),
        ]
        lo_f = [
            (p_head + Vector((sx * 0.048, 0.165, -0.185)), 0.013, 0.013),
            (p_head + Vector((sx * 0.045, 0.162, -0.150)), 0.008, 0.008),
            (p_head + Vector((sx * 0.042, 0.145, -0.120)), 0.002, 0.002),
        ]
        side_f = [
            (p_head + Vector((sx * 0.072, 0.115, -0.068)), 0.011, 0.011),
            (p_head + Vector((sx * 0.068, 0.112, -0.122)), 0.002, 0.002),
        ]
        parts.append(make_organic_tube(f"{name}_UpperFang{side}", up_f, 8, col, mats["fang"], subsurf_levels=0))
        parts.append(make_organic_tube(f"{name}_LowerFang{side}", lo_f, 8, col, mats["fang"], subsurf_levels=0))
        parts.append(make_organic_tube(f"{name}_SideFang{side}", side_f, 7, col, mats["fang"], subsurf_levels=0))

    for ti, tx in enumerate((-0.028, 0.0, 0.028)):
        z_curv = -0.006 * (1.0 - abs(tx) * 20.0)
        parts.append(make_organic_tube(f"{name}_UpperTooth{ti}", [
            (p_head + Vector((tx, 0.185, -0.070 + z_curv)), 0.0085, 0.0085),
            (p_head + Vector((tx, 0.178, -0.112 + z_curv)), 0.002, 0.002),
        ], 7, col, mats["fang"], subsurf_levels=0))
        parts.append(make_organic_tube(f"{name}_LowerTooth{ti}", [
            (p_head + Vector((tx, 0.185, -0.188)), 0.0075, 0.0075),
            (p_head + Vector((tx, 0.178, -0.155)), 0.002, 0.002),
        ], 7, col, mats["fang"], subsurf_levels=0))

    # 6. Graceful Sweeping Curved Antlers + Branching Curved Tines (NO angular elbows!)
    for side, sx in (("L", -1.0), ("R", 1.0)):
        main_beam = [
            (p_head + Vector((sx * 0.066, -0.01, 0.085)), 0.036, 0.034),
            (p_head + Vector((sx * 0.120, -0.06, 0.210)), 0.028, 0.027),
            (p_head + Vector((sx * 0.210, -0.08, 0.360)), 0.024, 0.023),
            (p_head + Vector((sx * 0.295, -0.02, 0.520)), 0.020, 0.019),
            (p_head + Vector((sx * 0.345,  0.09, 0.670)), 0.014, 0.014),
            (p_head + Vector((sx * 0.335,  0.19, 0.785)), 0.005, 0.005),
        ]
        tine_a = [
            (p_head + Vector((sx * 0.185, -0.07, 0.325)), 0.018, 0.018),
            (p_head + Vector((sx * 0.195,  0.04, 0.455)), 0.013, 0.013),
            (p_head + Vector((sx * 0.175,  0.14, 0.585)), 0.004, 0.004),
        ]
        tine_b = [
            (p_head + Vector((sx * 0.275, -0.03, 0.485)), 0.016, 0.016),
            (p_head + Vector((sx * 0.385, -0.08, 0.555)), 0.010, 0.010),
            (p_head + Vector((sx * 0.440, -0.04, 0.635)), 0.004, 0.004),
        ]
        parts.append(make_organic_tube(f"{name}_HornBeam{side}", main_beam, 10, col, mat_bone, subsurf_levels=1))
        parts.append(make_organic_tube(f"{name}_HornTineA{side}", tine_a, 8, col, mat_bone, subsurf_levels=1))
        parts.append(make_organic_tube(f"{name}_HornTineB{side}", tine_b, 8, col, mat_bone, subsurf_levels=1))

    # 7. Seamless Curved Arms -> Elbows -> Gaunt Forearms -> Hands + Curved Claws
    for side, sx in (("L", -1.0), ("R", 1.0)):
        arm_stations = [
            ((sx * 0.17,  0.06, 1.88), 0.078, 0.074),  # Embedded cleanly inside upper torso
            ((sx * 0.26,  0.04, 1.79), 0.070, 0.066),  # Rounded shoulder deltoid
            ((sx * 0.32, -0.03, 1.54), 0.052, 0.050),  # Gaunt upper arm
            ((sx * 0.37, -0.09, 1.25), 0.054, 0.052),  # Knobby elbow
            ((sx * 0.35,  0.05, 0.96), 0.044, 0.044),  # Slender arched forearm
            ((sx * 0.31,  0.19, 0.69), 0.036, 0.032),  # Wrist
            ((sx * 0.30,  0.22, 0.61), 0.040, 0.028),  # Gaunt palm
        ]
        parts.append(make_organic_tube(f"{name}_ArmFull{side}", arm_stations, 12, col, mat_bone, subsurf_levels=1))

        p_palm = Vector((sx * 0.30, 0.22, 0.61))
        for ci, cx_off in enumerate((-0.026, -0.008, 0.010, 0.028)):
            in_hook = -sx * 0.022
            claw_arc = [
                (p_palm + Vector((cx_off, 0.005, 0.0)), 0.013, 0.013),
                (p_palm + Vector((cx_off * 1.15 + in_hook * 0.4, 0.065, -0.075)), 0.009, 0.009),
                (p_palm + Vector((cx_off * 0.90 + in_hook, 0.115, -0.145)), 0.0025, 0.0025),
            ]
            parts.append(make_organic_tube(f"{name}_Claw{side}_{ci}", claw_arc, 7, col, mat_bone, subsurf_levels=1))

    # 8. Seamless Digitigrade Legs -> Thigh -> Forward Knee -> Hock -> Cloven Clawed Foot
    for side, sx in (("L", -1.0), ("R", 1.0)):
        leg_stations = [
            ((sx * 0.088, -0.01, 1.04), 0.084, 0.078),  # Blended cleanly into pelvis core
            ((sx * 0.135,  0.04, 0.82), 0.074, 0.070),  # Muscular upper thigh
            ((sx * 0.150,  0.13, 0.54), 0.056, 0.054),  # Forward-bent knee
            ((sx * 0.14,  0.03, 0.36), 0.044, 0.044),  # Upper shin
            ((sx * 0.14, -0.04, 0.21), 0.042, 0.040),  # Digitigrade hock/ankle
            ((sx * 0.14,  0.04, 0.06), 0.038, 0.036),  # Lower ankle
            ((sx * 0.14,  0.16, 0.03), 0.040, 0.026),  # Elongated ground foot
        ]
        parts.append(make_organic_tube(f"{name}_LegFull{side}", leg_stations, 12, col, mat_bone, subsurf_levels=1))

    parent_children(root, parts)
    bake_hierarchy_ao(root, prop_ground_ao_fn)
    return root


def build_hunting_rifle(name, col, mats, loc=(0, 0, 0), rot=(0, 0, 0)):
    """Upgraded FPS Hero Hunting Rifle: sculpted tapered wood stock & grip,
    trigger guard + trigger, bolt handle + knob, barrel bands & iron sights."""
    root = make_empty(name, col, loc=loc, rot=rot)
    parts = []

    # Sculpted contoured wooden stock + grip + forend using bmesh profile stations along Y!
    # Stations: (y_pos, half_w, z_bot, z_top)
    stations = [
        (-0.56, 0.026, -0.105, -0.005),  # Buttplate
        (-0.34, 0.024, -0.075,  0.015),  # Comb / Stock middle
        (-0.21, 0.018, -0.055,  0.016),  # Narrow wrist grip
        (-0.14, 0.024, -0.065,  0.022),  # Pistol grip swell
        ( 0.05, 0.026, -0.032,  0.026),  # Receiver wood bed
        ( 0.34, 0.020, -0.018,  0.026),  # Tapered forend
        ( 0.44, 0.014, -0.010,  0.022),  # Forend tip
    ]
    bm_st = bmesh.new()
    rings = []
    for sy, hw, zb, zt in stations:
        v0 = bm_st.verts.new((-hw, sy, zb))
        v1 = bm_st.verts.new(( hw, sy, zb))
        v2 = bm_st.verts.new(( hw, sy, zt))
        v3 = bm_st.verts.new((-hw, sy, zt))
        rings.append((v0, v1, v2, v3))
    bm_st.faces.new((rings[0][3], rings[0][2], rings[0][1], rings[0][0]))  # butt cap
    bm_st.faces.new(rings[-1])  # front cap
    for i in range(len(rings) - 1):
        a, b = rings[i], rings[i + 1]
        for k in range(4):
            kn = (k + 1) % 4
            bm_st.faces.new((a[k], a[kn], b[kn], b[k]))
    parts.append(create_mesh_obj(f"{name}_WoodStock", bm_st, col, mats["rifle_wood"], uv_scale=2.2, flat=False))

    # Iron buttplate & steel receiver
    parts.append(make_box(f"{name}_Buttplate", 0.054, 0.018, 0.106, col, mats["iron"], loc=(0, -0.568, -0.055)))
    parts.append(make_box(f"{name}_Receiver", 0.048, 0.24, 0.054, col, mats["iron"], loc=(0, -0.04, 0.038), flat=False))

    # Bolt handle + round bolt knob on right side!
    parts.append(make_limb_segment(f"{name}_BoltStem", (0.020, -0.06, 0.045), (0.068, -0.08, 0.022), 0.008, 0.007, 6, col, mats["iron"], flat=False))
    parts.append(make_icosphere(f"{name}_BoltKnob", 0.015, 1, col, mats["iron"], loc=(0.070, -0.082, 0.020), flat=False))

    # Trigger guard loop + curved trigger
    parts.append(make_limb_segment(f"{name}_GuardF", (0.0, -0.03, -0.025), (0.0, -0.05, -0.068), 0.005, 0.005, 5, col, mats["iron"], flat=False))
    parts.append(make_limb_segment(f"{name}_GuardB", (0.0, -0.05, -0.068), (0.0, -0.13, -0.064), 0.005, 0.005, 5, col, mats["iron"], flat=False))
    parts.append(make_limb_segment(f"{name}_GuardR", (0.0, -0.13, -0.064), (0.0, -0.14, -0.025), 0.005, 0.005, 5, col, mats["iron"], flat=False))
    parts.append(make_limb_segment(f"{name}_Trigger", (0.0, -0.09, -0.024), (0.0, -0.10, -0.054), 0.004, 0.003, 4, col, mats["iron"], flat=False))

    # Smooth tapered steel barrel + 2 barrel bands + iron sights
    parts.append(make_cylinder(f"{name}_Barrel", 0.021, 0.015, 0.80, 10, col, mats["iron"],
                               loc=(0, 0.38, 0.046), rot=(math.radians(90), 0, 0), uv_scale=2.0, flat=False))
    for b_idx, by in enumerate((0.18, 0.39)):
        parts.append(make_cylinder(f"{name}_Band{b_idx}", 0.024, 0.024, 0.024, 10, col, mats["iron"],
                                   loc=(0, by, 0.032), rot=(math.radians(90), 0, 0), flat=False))
    parts.append(make_box(f"{name}_RearSight", 0.026, 0.035, 0.018, col, mats["iron"], loc=(0, 0.14, 0.068)))
    parts.append(make_box(f"{name}_FrontSight", 0.008, 0.022, 0.022, col, mats["iron"], loc=(0, 0.75, 0.068)))

    parent_children(root, parts)
    return root


def build_lantern(name, col, mats, loc=(0, 0, 0)):
    """Upgraded Storm Lantern: dark translucent glass enclosing an inner glowing flame,
    4 vertical wire guard bars, brass burner collar, and curved carry bail."""
    root = make_empty(name, col, loc=loc)
    parts = [
        make_cylinder(f"{name}_Base", 0.118, 0.102, 0.085, 10, col, mats["iron"], loc=(0, 0, 0.042), flat=False),
        make_cylinder(f"{name}_Burner", 0.055, 0.042, 0.035, 8, col, mats["brass"], loc=(0, 0, 0.098), flat=False),
        # Inner glowing oil flame + dark wick!
        make_icosphere(f"{name}_Flame", 0.028, 1, col, mats["lantern_flame"], loc=(0, 0, 0.155), scale=(0.8, 0.8, 1.65), flat=False),
        # Translucent dark amber glass cylinder
        make_cylinder(f"{name}_Glass", 0.076, 0.068, 0.185, 10, col, mats["lantern_glass"], loc=(0, 0, 0.190), flat=False),
        make_cylinder(f"{name}_Cap", 0.106, 0.054, 0.078, 10, col, mats["iron"], loc=(0, 0, 0.315), flat=False),
        make_cylinder(f"{name}_Chimney", 0.052, 0.046, 0.045, 8, col, mats["iron"], loc=(0, 0, 0.365), flat=False),
    ]
    # 4 vertical curved wire guard rods + mid guard ring
    for i in range(4):
        ang = i * (math.pi * 0.5) + math.pi * 0.25
        gx, gy = math.cos(ang) * 0.092, math.sin(ang) * 0.092
        parts.append(make_limb_segment(f"{name}_Guard{i}", (gx, gy, 0.08), (gx * 0.94, gy * 0.94, 0.295), 0.008, 0.008, 5, col, mats["iron"], flat=False))
    # Curved carry bail/handle arcing over the top
    bail_pts = []
    for k in range(7):
        t = (k / 6.0) * math.pi
        bail_pts.append(Vector((math.cos(t) * 0.115, 0.0, 0.32 + math.sin(t) * 0.155)))
    for k in range(6):
        parts.append(make_limb_segment(f"{name}_Bail{k}", bail_pts[k], bail_pts[k + 1], 0.008, 0.008, 5, col, mats["iron"], flat=False))

    parent_children(root, parts)
    return root


def build_stove(name, col, mats, loc=(0, 0, 0)):
    root = make_empty(name, col, loc=loc)
    parts = [
        make_box(f"{name}_Base", 1.08, 1.08, 0.14, col, mats["iron"], loc=(0, 0, 0.07)),
        make_cylinder(f"{name}_Body", 0.48, 0.45, 1.02, 10, col, mats["iron"], loc=(0, 0, 0.62), flat=False),
        make_cylinder(f"{name}_Top", 0.52, 0.50, 0.08, 10, col, mats["iron"], loc=(0, 0, 1.15), flat=False),
        make_box(f"{name}_EmberGrate", 0.36, 0.10, 0.28, col, mats["ember"], loc=(0, -0.44, 0.56), uv_scale=1.8),
        make_cylinder(f"{name}_Pipe", 0.12, 0.12, 5.2, 10, col, mats["iron"], loc=(0, 0, 3.70), flat=False),
    ]
    parent_children(root, parts)
    bake_hierarchy_ao(root, prop_ground_ao_fn)
    return root


def build_hay_trough(name, col, mats, loc=(0, 0, 0), rot_z=0.0):
    root = make_empty(name, col, loc=loc, rot=(0, 0, rot_z))
    parts = [
        make_box(f"{name}_Bottom", 1.9, 0.68, 0.08, col, mats["cabin_wood"], loc=(0, 0, 0.28)),
        make_box(f"{name}_SideF", 1.9, 0.07, 0.36, col, mats["cabin_wood"], loc=(0, -0.33, 0.44)),
        make_box(f"{name}_SideB", 1.9, 0.07, 0.36, col, mats["cabin_wood"], loc=(0, 0.33, 0.44)),
        make_box(f"{name}_EndL", 0.07, 0.70, 0.36, col, mats["cabin_wood"], loc=(-0.93, 0, 0.44)),
        make_box(f"{name}_EndR", 0.07, 0.70, 0.36, col, mats["cabin_wood"], loc=(0.93, 0, 0.44)),
        make_box(f"{name}_LegL", 0.10, 0.66, 0.28, col, mats["cabin_wood"], loc=(-0.80, 0, 0.14)),
        make_box(f"{name}_LegR", 0.10, 0.66, 0.28, col, mats["cabin_wood"], loc=(0.80, 0, 0.14)),
        make_box(f"{name}_Hay", 1.70, 0.54, 0.24, col, mats["hay"], loc=(0, 0, 0.49), uv_scale=1.1, jitter=0.03, subdiv_max_edge=0.7),
    ]
    parent_children(root, parts)
    bake_hierarchy_ao(root, prop_ground_ao_fn)
    return root


def build_water_trough(name, col, mats, loc=(0, 0, 0), rot_z=0.0):
    root = make_empty(name, col, loc=loc, rot=(0, 0, rot_z))
    parts = [
        make_box(f"{name}_Bottom", 1.7, 0.70, 0.08, col, mats["cabin_wood"], loc=(0, 0, 0.24)),
        make_box(f"{name}_SideF", 1.7, 0.08, 0.38, col, mats["cabin_wood"], loc=(0, -0.35, 0.42)),
        make_box(f"{name}_SideB", 1.7, 0.08, 0.38, col, mats["cabin_wood"], loc=(0, 0.35, 0.42)),
        make_box(f"{name}_EndL", 0.08, 0.74, 0.38, col, mats["cabin_wood"], loc=(-0.83, 0, 0.42)),
        make_box(f"{name}_EndR", 0.08, 0.74, 0.38, col, mats["cabin_wood"], loc=(0.83, 0, 0.42)),
        make_box(f"{name}_Ice", 1.56, 0.60, 0.06, col, mats["ice"], loc=(0, 0, 0.50), uv_scale=0.9, subdiv_max_edge=0.7),
    ]
    parent_children(root, parts)
    bake_hierarchy_ao(root, prop_ground_ao_fn)
    return root


def build_black_bell(name, col, mats, loc=(0, 0, 0)):
    root = make_empty(name, col, loc=loc)
    parts = [
        make_box(f"{name}_Bracket", 0.12, 0.52, 0.10, col, mats["iron"], loc=(0, -0.22, 0.26)),
        make_cylinder(f"{name}_BellBody", 0.24, 0.11, 0.36, 12, col, mats["iron"], loc=(0, -0.40, 0.05), flat=False),
        make_cylinder(f"{name}_Rim", 0.27, 0.25, 0.06, 12, col, mats["iron"], loc=(0, -0.40, -0.12), flat=False),
        make_icosphere(f"{name}_Clapper", 0.06, 1, col, mats["iron"], loc=(0, -0.40, -0.16), flat=False),
        make_cylinder(f"{name}_Rope", 0.018, 0.018, 1.35, 6, col, mats["hay"], loc=(0, -0.40, -0.82), flat=False),
    ]
    parent_children(root, parts)
    return root


def build_journal(name, col, mats, loc=(0, 0, 0), rot_z=0.0):
    root = make_empty(name, col, loc=loc, rot=(0, 0, rot_z))
    parts = [
        make_box(f"{name}_Cover", 0.34, 0.24, 0.02, col, mats["cabin_wood"], loc=(0, 0, 0.01)),
        make_box(f"{name}_PageL", 0.15, 0.21, 0.015, col, mats["journal"],
                 loc=(-0.08, 0, 0.026), rot=(0, math.radians(-5), 0), uv_scale=4.2),
        make_box(f"{name}_PageR", 0.15, 0.21, 0.015, col, mats["journal"],
                 loc=(0.08, 0, 0.026), rot=(0, math.radians(5), 0), uv_scale=4.2),
    ]
    parent_children(root, parts)
    return root


def build_axe(name, col, mats, loc=(0, 0, 0), rot=(0, 0, 0)):
    root = make_empty(name, col, loc=loc, rot=rot)
    parts = [
        make_cylinder(f"{name}_Handle", 0.025, 0.022, 0.72, 7, col, mats["rifle_wood"], loc=(0, 0, 0.36), flat=False),
        make_box(f"{name}_Head", 0.04, 0.20, 0.11, col, mats["iron"], loc=(0, 0.05, 0.66)),
    ]
    parent_children(root, parts)
    return root


def build_oil_can(name, col, mats, loc=(0, 0, 0)):
    root = make_empty(name, col, loc=loc)
    parts = [
        make_box(f"{name}_Body", 0.24, 0.18, 0.30, col, mats["oil_red"], loc=(0, 0, 0.15)),
        make_cylinder(f"{name}_Spout", 0.032, 0.022, 0.09, 7, col, mats["iron"], loc=(0.05, 0, 0.34), flat=False),
        make_box(f"{name}_Handle", 0.14, 0.03, 0.08, col, mats["iron"], loc=(-0.03, 0, 0.33)),
    ]
    parent_children(root, parts)
    return root


def build_hollow_fleece(name, col, mats, loc=(0, 0, 0)):
    root = make_empty(name, col, loc=loc)
    parts = [
        make_icosphere(f"{name}_PeltMain", 0.48, 2, col, mats["wool_bloody"],
                       loc=(0, 0, 0.10), scale=(1.15, 1.45, 0.22), uv_scale=1.2, jitter=0.03, flat=False),
        make_icosphere(f"{name}_PeltNeck", 0.26, 2, col, mats["wool_bloody"],
                       loc=(0.24, 0.42, 0.09), scale=(0.85, 1.0, 0.26), uv_scale=1.4, jitter=0.025, flat=False),
        make_box(f"{name}_DarkStain", 0.55, 0.68, 0.02, col, mats["mouth_dark"],
                 loc=(0.05, 0.08, 0.02), rot=(0, 0, 0.3)),
        make_box(f"{name}_ShedEarTag", 0.07, 0.03, 0.09, col, mats["ear_tag"],
                 loc=(0.35, 0.58, 0.05), rot=(math.radians(82), 0, 0.4)),
    ]
    parent_children(root, parts)
    return root


def build_lantern_post(name, col, mats, loc=(0, 0, 0), rot_z=0.0):
    # Subtle +/-2.5 deg organic post tilt so yard posts don't look ruler-straight
    tilt_x = math.radians(random.uniform(-2.4, 2.4))
    tilt_y = math.radians(random.uniform(-2.4, 2.4))
    root = make_empty(name, col, loc=loc, rot=(tilt_x, tilt_y, rot_z))
    parts = [
        make_box(f"{name}_Post", 0.16, 0.16, 2.55, col, mats["cabin_wood"], loc=(0, 0, 1.25), subdiv_max_edge=0.9),
        make_box(f"{name}_Arm", 0.11, 0.65, 0.11, col, mats["cabin_wood"], loc=(0, 0.26, 2.38)),
        make_box(f"{name}_Brace", 0.08, 0.45, 0.08, col, mats["cabin_wood"], loc=(0, 0.16, 2.20), rot=(math.radians(45), 0, 0)),
        build_lantern(f"{name}_Lantern", col, mats, loc=(0, 0.52, 1.98)),
    ]
    parent_children(root, parts)
    bake_hierarchy_ao(root, prop_ground_ao_fn)
    return root


def build_pine_tree(name, col, mats, loc=(0, 0, 0), height_scale=1.0):
    tilt_x = math.radians(random.uniform(-2.0, 2.0))
    tilt_y = math.radians(random.uniform(-2.0, 2.0))
    root = make_empty(name, col, loc=loc, rot=(tilt_x, tilt_y, random.uniform(0, math.tau)))
    s = height_scale
    parts = [
        make_cylinder(f"{name}_Trunk", 0.24 * s, 0.13 * s, 2.5 * s, 7, col, mats["pine_bark"], loc=(0, 0, 1.25 * s), flat=False),
        make_cylinder(f"{name}_Foliage1", 1.75 * s, 0.22 * s, 2.7 * s, 7, col, mats["pine_needles"], loc=(0, 0, 2.9 * s)),
        make_cylinder(f"{name}_Foliage2", 1.40 * s, 0.16 * s, 2.4 * s, 7, col, mats["pine_needles"], loc=(0, 0, 4.6 * s)),
        make_cylinder(f"{name}_Foliage3", 0.95 * s, 0.06 * s, 2.1 * s, 7, col, mats["pine_needles"], loc=(0, 0, 6.1 * s)),
    ]
    parent_children(root, parts)
    bake_hierarchy_ao(root, prop_ground_ao_fn)
    return root


# ---------------------------------------------------------------------------
# Pitched Roof Helper: Outer Snow Shingles + Inner Dark Wood Ceiling!
# ---------------------------------------------------------------------------
def build_pitched_roof_pair(prefix, col, mats, w, d, wall_h, peak_h, over_x=0.65, over_y=1.1,
                            snow_uv=0.25, wood_uv=0.35, add_rafters=False):
    parts = []
    roof_len = math.hypot(w / 2.0 + over_x, peak_h)
    roof_ang = math.atan2(peak_h, w / 2.0)

    # Outer snow shingle layer (offset slightly upward along normal)
    for side, sgn in (("L", -1.0), ("R", 1.0)):
        ang = sgn * roof_ang
        cx = sgn * (w / 4.0 + over_x * 0.18)
        cz_top = wall_h + peak_h * 0.50 + 0.12
        parts.append(make_box(f"{prefix}_RoofSnow{side}", roof_len, d + over_y, 0.12, col, mats["roof_snow"],
                              loc=(cx, 0, cz_top), rot=(0, ang, 0), uv_scale=snow_uv, subdiv_max_edge=2.0))
        # Inner wooden plank ceiling slab (visible from inside — NEVER snow!)
        cz_in = cz_top - 0.13
        parts.append(make_box(f"{prefix}_CeilingWood{side}", roof_len - 0.15, d - 0.1, 0.10, col, mats["cabin_wood"],
                              loc=(cx, 0, cz_in), rot=(0, ang, 0), uv_scale=wood_uv, subdiv_max_edge=2.0))

    # Optional exposed interior timber rafters & ridge beam
    if add_rafters:
        parts.append(make_box(f"{prefix}_RidgeBeam", 0.24, d - 0.2, 0.28, col, mats["cabin_wood"],
                              loc=(0, 0, wall_h + peak_h - 0.18), uv_scale=0.4, subdiv_max_edge=2.0))
        num_rafters = max(3, int(d / 3.2))
        for ri in range(num_rafters):
            ry = -d / 2.0 + (ri + 0.5) * (d / num_rafters)
            for side, sgn in (("L", -1.0), ("R", 1.0)):
                parts.append(make_box(f"{prefix}_Rafter_{ri}_{side}", roof_len - 0.3, 0.18, 0.22, col, mats["cabin_wood"],
                                      loc=(sgn * (w / 4.0), ry, wall_h + peak_h * 0.45),
                                      rot=(0, sgn * roof_ang, 0), uv_scale=0.4))
    return parts


# ---------------------------------------------------------------------------
# Expanded Environment Builders (38m x 56m Valley + Baked AO + Z-Bracing)
# ---------------------------------------------------------------------------
def build_terrain(col, mats):
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=52, y_segments=52, size=94.0)
    for v in bm.verts:
        if v.co.x > 26.0 and -9.0 < v.co.y < 9.0:
            v.co.z = 0.0
        elif abs(v.co.x) < 20.5 and abs(v.co.y) < 29.5:
            v.co.z = math.sin(v.co.x * 0.45) * math.cos(v.co.y * 0.45) * 0.035
        else:
            ox = max(0.0, abs(v.co.x) - 20.5)
            oy = max(0.0, abs(v.co.y) - 29.5)
            edge_dist = math.hypot(ox, oy)
            hill = edge_dist * 0.24
            noise = math.sin(v.co.x * 0.28) * math.cos(v.co.y * 0.28) * 1.15
            v.co.z = hill + noise
    obj = create_mesh_obj("Terrain_SnowValley", bm, col, mats["snow"], uv_scale=0.14)
    paint_mesh_ao(obj, terrain_ao_fn)
    return obj


def build_z_braced_door(name, w, d, h, col, panel_mat, trim_mat, loc, rot_z=0.0):
    """Build a wooden door with frame stiles + diagonal Z-brace so it never looks like a plain slab."""
    root = make_empty(name, col, loc=loc, rot=(0, 0, rot_z))
    parts = [
        make_box(f"{name}_Panel", w, d, h, col, panel_mat, loc=(0, 0, 0), uv_scale=0.45, subdiv_max_edge=1.0),
        make_box(f"{name}_RailTop", w * 0.96, d + 0.03, 0.14, col, trim_mat, loc=(0, 0, h * 0.42), uv_scale=0.5),
        make_box(f"{name}_RailBot", w * 0.96, d + 0.03, 0.14, col, trim_mat, loc=(0, 0, -h * 0.42), uv_scale=0.5),
        make_box(f"{name}_ZBrace", math.hypot(w * 0.78, h * 0.72), d + 0.03, 0.12, col, trim_mat,
                 loc=(0, 0, 0), rot=(0, math.radians(48), 0), uv_scale=0.5),
    ]
    parent_children(root, parts)
    return root


def build_sheep_barn(col, mats, center=(0.0, 13.0, 0.0)):
    cx, cy, cz = center
    root = make_empty("Sheep_Barn_Root", col, loc=(cx, cy, cz))
    parts = []
    w, d, h = 16.0, 22.0, 4.6

    # Subdivided Barn Floor & Walls so Vertex Color AO renders rich corner & contact shadows!
    parts.append(make_box("Barn_Floor", w, d, 0.16, col, mats["cabin_wood"], loc=(0, 0, 0.02), uv_scale=0.30, subdiv_max_edge=1.6))
    parts.append(make_box("Barn_WallL", 0.28, d, h, col, mats["barn_red"], loc=(-w / 2, 0, h / 2), uv_scale=0.28, subdiv_max_edge=1.8))
    parts.append(make_box("Barn_WallR", 0.28, d, h, col, mats["barn_red"], loc=(w / 2, 0, h / 2), uv_scale=0.28, subdiv_max_edge=1.8))

    # Interior baseboard skirting along left/right walls to anchor floor-wall seam
    parts.append(make_box("Barn_SkirtL", 0.08, d - 0.3, 0.26, col, mats["cabin_wood"], loc=(-w / 2 + 0.16, 0, 0.21), subdiv_max_edge=2.2))
    parts.append(make_box("Barn_SkirtR", 0.08, d - 0.3, 0.26, col, mats["cabin_wood"], loc=(w / 2 - 0.16, 0, 0.21), subdiv_max_edge=2.2))

    # Back wall with Tack Room window + window frame trim
    parts.append(make_box("Barn_WallBackL", 6.8, 0.28, h, col, mats["barn_red"], loc=(-4.6, d / 2, h / 2), uv_scale=0.28, subdiv_max_edge=1.8))
    parts.append(make_box("Barn_WallBackR", 6.8, 0.28, h, col, mats["barn_red"], loc=(4.6, d / 2, h / 2), uv_scale=0.28, subdiv_max_edge=1.8))
    parts.append(make_box("Barn_WallBackBot", 2.4, 0.28, 1.35, col, mats["barn_red"], loc=(0, d / 2, 0.675), uv_scale=0.28, subdiv_max_edge=1.2))
    parts.append(make_box("Barn_WallBackTop", 2.4, 0.28, 1.95, col, mats["barn_red"], loc=(0, d / 2, 3.625), uv_scale=0.28, subdiv_max_edge=1.2))
    # Window sill & jamb trim
    parts.append(make_box("Tack_WinSill", 2.55, 0.38, 0.12, col, mats["cabin_wood"], loc=(0, d / 2, 1.36)))
    parts.append(make_box("Tack_WinTrimL", 0.14, 0.34, 1.35, col, mats["cabin_wood"], loc=(-1.20, d / 2, 2.00)))
    parts.append(make_box("Tack_WinTrimR", 0.14, 0.34, 1.35, col, mats["cabin_wood"], loc=(1.20, d / 2, 2.00)))
    parts.append(make_box("Tack_Window_Shutter", 2.2, 0.14, 1.30, col, mats["cabin_wood"],
                          loc=(0.0, d / 2 - 0.12, 2.00), uv_scale=0.5, subdiv_max_edge=0.9))

    # Front wall + doorway jambs
    parts.append(make_box("Barn_FrontL", 6.5, 0.28, h, col, mats["barn_red"], loc=(-4.75, -d / 2, h / 2), uv_scale=0.28, subdiv_max_edge=1.8))
    parts.append(make_box("Barn_FrontR", 6.5, 0.28, h, col, mats["barn_red"], loc=(4.75, -d / 2, h / 2), uv_scale=0.28, subdiv_max_edge=1.8))
    parts.append(make_box("Barn_FrontHeader", 3.0, 0.28, 1.5, col, mats["barn_red"], loc=(0, -d / 2, 3.85), uv_scale=0.28, subdiv_max_edge=1.4))
    parts.append(make_box("Barn_DoorTrimL", 0.18, 0.36, 3.1, col, mats["cabin_wood"], loc=(-1.52, -d / 2, 1.55)))
    parts.append(make_box("Barn_DoorTrimR", 0.18, 0.36, 3.1, col, mats["cabin_wood"], loc=(1.52, -d / 2, 1.55)))
    parts.append(make_box("Barn_DoorLintel", 3.35, 0.38, 0.20, col, mats["cabin_wood"], loc=(0.0, -d / 2, 3.12)))

    # Double Z-braced Barn Doors (keep exact names Barn_DoorL / Barn_DoorR for Godot animation!)
    door_l = build_z_braced_door("Barn_DoorL", 1.48, 0.14, 3.05, col, mats["cabin_wood"], mats["barn_red"],
                                 loc=(-1.38, -d / 2 - 0.62, 1.54), rot_z=math.radians(-56))
    # Lore Prop #2: Claw marks gouged into the INSIDE face of Barn_DoorL (visible Night 2+)
    claw_root = make_empty("Door_ClawMarks", col, loc=(0.0, 0.088, 0.02))
    claw_parts = []
    for ci, cx_off in enumerate((-0.24, -0.08, 0.09, 0.25)):
        claw_parts.append(make_box(f"ClawGouge_{ci}", 0.028, 0.015, 0.72 - (ci % 2) * 0.12, col, mats["mouth_dark"],
                                   loc=(cx_off, 0.0, -0.04 * (ci % 2)), rot=(0, math.radians(14), 0)))
    parent_children(claw_root, claw_parts)
    claw_root.parent = door_l
    parts.append(door_l)
    parts.append(build_z_braced_door("Barn_DoorR", 1.48, 0.14, 3.05, col, mats["cabin_wood"], mats["barn_red"],
                                     loc=(1.32, -d / 2 - 0.36, 1.54), rot_z=math.radians(28)))

    # Gables
    for tag, gy in (("Front", -d / 2), ("Back", d / 2)):
        bm_g = bmesh.new()
        v1 = bm_g.verts.new((-w / 2, gy - 0.14, h))
        v2 = bm_g.verts.new((w / 2, gy - 0.14, h))
        v3 = bm_g.verts.new((0, gy - 0.14, h + 3.4))
        v4 = bm_g.verts.new((-w / 2, gy + 0.14, h))
        v5 = bm_g.verts.new((w / 2, gy + 0.14, h))
        v6 = bm_g.verts.new((0, gy + 0.14, h + 3.4))
        bm_g.faces.new((v1, v2, v3))
        bm_g.faces.new((v5, v4, v6))
        bm_g.faces.new((v1, v3, v6, v4))
        bm_g.faces.new((v2, v5, v6, v3))
        parts.append(create_mesh_obj(f"Barn_Gable_{tag}", bm_g, col, mats["barn_red"], uv_scale=0.28, subdiv_max_edge=2.0))

    # Separated Snow Shingle Outer Roof + Dark Timber Interior Ceiling + Rafters!
    parts.extend(build_pitched_roof_pair("Barn", col, mats, w, d, h, 3.4, over_x=0.70, over_y=1.2,
                                         snow_uv=0.24, wood_uv=0.32, add_rafters=True))

    # Exposed timber beams & posts
    for py in (-7.4, -2.5, 1.0, 6.5):
        parts.append(make_box(f"Barn_Beam_{py:.1f}", w - 0.4, 0.26, 0.28, col, mats["cabin_wood"], loc=(0, py, 4.42), subdiv_max_edge=2.2))
        for px in (-7.6, -3.2, 3.2, 7.6):
            if py == -2.5 and abs(px) == 3.2:
                continue
            parts.append(make_box(f"Barn_Post_{px:.1f}_{py:.1f}", 0.26, 0.26, h, col, mats["cabin_wood"], loc=(px, py, h / 2), subdiv_max_edge=1.6))

    # 4 Wooden Stalls / Pens with diagonal brace slats
    for side, sx in (("L", -5.6), ("R", 5.6)):
        parts.append(make_box(f"Pen_MidWall_{side}_Bot", 4.6, 0.16, 0.55, col, mats["cabin_wood"], loc=(sx, -2.5, 0.36), subdiv_max_edge=1.5))
        parts.append(make_box(f"Pen_MidWall_{side}_Top", 4.6, 0.16, 0.32, col, mats["cabin_wood"], loc=(sx, -2.5, 1.06), subdiv_max_edge=1.5))
        parts.append(make_box(f"Pen_MidDiag_{side}", 1.8, 0.10, 0.14, col, mats["cabin_wood"], loc=(sx, -2.5, 0.72), rot=(0, math.radians(22), 0)))

    for side, px in (("L", -3.2), ("R", 3.2)):
        for seg, sy in (("F", -8.8), ("B", 2.5)):
            parts.append(make_box(f"Pen_Rail_{side}_{seg}_Bot", 0.16, 2.8, 0.42, col, mats["cabin_wood"], loc=(px, sy, 0.36), subdiv_max_edge=1.4))
            parts.append(make_box(f"Pen_Rail_{side}_{seg}_Top", 0.16, 2.8, 0.26, col, mats["cabin_wood"], loc=(px, sy, 1.04), subdiv_max_edge=1.4))
            parts.append(make_box(f"Pen_RailDiag_{side}_{seg}", 0.10, 1.6, 0.12, col, mats["cabin_wood"], loc=(px, sy, 0.70), rot=(math.radians(24), 0, 0)))

    # Back Tack Room Wall + Door Trim + Z-braced Tack_Door
    parts.append(make_box("Tack_WallL", 7.0, 0.24, h, col, mats["cabin_wood"], loc=(-4.5, 6.5, h / 2), uv_scale=0.32, subdiv_max_edge=1.8))
    parts.append(make_box("Tack_WallR", 7.0, 0.24, h, col, mats["cabin_wood"], loc=(4.5, 6.5, h / 2), uv_scale=0.32, subdiv_max_edge=1.8))
    parts.append(make_box("Tack_WallTop", 2.0, 0.24, 1.8, col, mats["cabin_wood"], loc=(0, 6.5, 3.7), uv_scale=0.32, subdiv_max_edge=1.2))
    parts.append(build_z_braced_door("Tack_Door", 1.85, 0.12, 2.75, col, mats["barn_red"], mats["cabin_wood"],
                                     loc=(0.0, 6.5, 1.40), rot_z=0.0))

    # Tack Room interior
    parts.append(make_box("Tack_BenchTop", 2.2, 0.85, 0.08, col, mats["cabin_wood"], loc=(-4.8, 8.8, 0.88), subdiv_max_edge=0.9))
    for lx in (-0.95, 0.95):
        parts.append(make_box(f"Tack_BenchLeg_{lx}", 0.10, 0.72, 0.84, col, mats["cabin_wood"], loc=(-4.8 + lx, 8.8, 0.44)))
    parts.append(make_box("Tack_LedgerPage", 0.32, 0.42, 0.02, col, mats["journal"],
                          loc=(-4.8, 8.8, 0.94), rot=(0, 0, 0.22), uv_scale=3.0))

    parts.append(make_box("Tack_ToolTable", 1.8, 0.78, 0.88, col, mats["cabin_wood"], loc=(4.6, 9.2, 0.44), subdiv_max_edge=0.8))
    key_root = make_empty("Tack_RifleKey", col, loc=(4.6, 9.2, 0.94))
    key_parts = [
        make_cylinder("Tack_RifleKey_Bow", 0.06, 0.06, 0.02, 8, col, mats["brass"], loc=(-0.09, 0, 0), flat=False),
        make_box("Tack_RifleKey_Shaft", 0.20, 0.03, 0.02, col, mats["brass"], loc=(0.03, 0, 0)),
        make_box("Tack_RifleKey_Bit", 0.05, 0.07, 0.02, col, mats["brass"], loc=(0.10, -0.04, 0)),
    ]
    parent_children(key_root, key_parts)
    parts.append(key_root)

    # Lore Prop #3: Tack Room Ear-Tag Pegboard (7 brass tags + crooked 8th nail + tally scratches!)
    peg_root = make_empty("Tack_Pegboard", col, loc=(-6.0, 10.78, 1.72))
    peg_parts = [
        make_box("Pegboard_Plank", 1.25, 0.06, 0.56, col, mats["cabin_wood"], loc=(0, 0, 0)),
    ]
    for ti in range(7):
        tx = -0.48 + ti * 0.14
        peg_parts.append(make_box(f"Peg_Tag_{ti}", 0.055, 0.025, 0.085, col, mats["ear_tag"], loc=(tx, -0.04, 0.08)))
    # Crooked 8th iron nail + 8 tally scratches below
    peg_parts.append(make_cylinder("Peg_Nail8", 0.014, 0.008, 0.08, 6, col, mats["iron"],
                                   loc=(0.50, -0.05, 0.10), rot=(math.radians(78), 0, math.radians(-18))))
    for si in range(8):
        peg_parts.append(make_box(f"Peg_Scratch_{si}", 0.012, 0.015, 0.14, col, mats["mouth_dark"],
                                   loc=(-0.38 + si * 0.10 + (0.04 if si == 7 else 0.0), -0.035, -0.14),
                                   rot=(0, math.radians(15 if si == 7 else 4), 0)))
    parent_children(peg_root, peg_parts)
    parts.append(peg_root)

    # Lore Prop #4: Rifle Bullet Scar in Tack Room timber + spent brass casing on table
    scar_root = make_empty("Tack_BulletScar", col, loc=(3.2, 10.78, 2.15))
    scar_parts = [
        make_box("BulletScar_Hole", 0.14, 0.04, 0.14, col, mats["mouth_dark"], loc=(0, 0, 0), rot=(0, 0.3, 0)),
        make_box("BulletScar_Splinter", 0.24, 0.03, 0.05, col, mats["fresh_wood"], loc=(0.06, -0.01, -0.05), rot=(0, 0.4, 0)),
        make_cylinder("BulletScar_Casing", 0.016, 0.016, 0.08, 6, col, mats["brass"],
                      loc=(0.8, -1.58, -1.24), rot=(math.radians(90), 0, 0.6), flat=False),
    ]
    parent_children(scar_root, scar_parts)
    parts.append(scar_root)

    # Tall Hay Mound & Stacked Bales
    bm_mound = bmesh.new()
    bmesh.ops.create_cone(bm_mound, cap_ends=True, cap_tris=False, segments=9, radius1=1.45, radius2=0.40, depth=1.85)
    for v in bm_mound.verts:
        v.co.x += random.uniform(-0.08, 0.08)
        v.co.y += random.uniform(-0.08, 0.08)
    parts.append(create_mesh_obj("Barn_HayMound", bm_mound, col, mats["hay"], location=(-1.6, 2.6, 0.95), uv_scale=0.6, flat=False, subdiv_max_edge=0.9))

    for idx, (bx, by, bz, rz) in enumerate([
        (1.85, 3.2, 0.42, 0.15), (1.75, 4.0, 0.42, -0.25),
        (1.80, 3.6, 1.05, 0.08), (1.82, 3.5, 1.65, -0.18),
    ]):
        parts.append(make_box(f"Barn_HayStack_{idx}", 1.15, 0.72, 0.62, col, mats["hay"],
                              loc=(bx, by, bz), rot=(0, 0, rz), uv_scale=0.75, jitter=0.02, subdiv_max_edge=0.6))

    parts.append(build_stove("Barn_CentralStove", col, mats, loc=(0.0, -2.5, 0.08)))
    parts.append(build_hay_trough("Barn_HayTrough_1", col, mats, loc=(-6.8, -6.8, 0.08), rot_z=math.radians(90)))
    parts.append(build_hay_trough("Barn_HayTrough_2", col, mats, loc=(-6.8, 1.8, 0.08), rot_z=math.radians(90)))
    parts.append(build_hay_trough("Barn_HayTrough_3", col, mats, loc=(6.8, -6.8, 0.08), rot_z=math.radians(90)))
    parts.append(build_hay_trough("Barn_HayTrough_4", col, mats, loc=(6.8, 1.8, 0.08), rot_z=math.radians(90)))
    parts.append(build_water_trough("Barn_WaterTrough", col, mats, loc=(4.8, -9.6, 0.08), rot_z=0.0))

    parent_children(root, parts)
    bake_hierarchy_ao(root, barn_ao_fn)
    return root


def build_shepherd_cabin(col, mats, center=(0.0, -22.0, 0.0)):
    cx, cy, cz = center
    root = make_empty("Shepherd_Cabin_Root", col, loc=(cx, cy, cz))
    parts = []
    w, d, h = 5.2, 5.6, 3.0

    parts.append(make_box("Cabin_Floor", w, d, 0.16, col, mats["cabin_wood"], loc=(0, 0, 0.08), subdiv_max_edge=1.3))
    parts.append(make_box("Cabin_WallL", 0.22, d, h, col, mats["cabin_wood"], loc=(-w / 2, 0, h / 2 + 0.08), subdiv_max_edge=1.4))
    parts.append(make_box("Cabin_WallR", 0.22, d, h, col, mats["cabin_wood"], loc=(w / 2, 0, h / 2 + 0.08), subdiv_max_edge=1.4))
    parts.append(make_box("Cabin_WallBack", w, 0.22, h, col, mats["cabin_wood"], loc=(0, -d / 2, h / 2 + 0.08), subdiv_max_edge=1.4))
    parts.append(make_box("Cabin_FrontL", 1.90, 0.22, h, col, mats["cabin_wood"], loc=(-1.65, d / 2, h / 2 + 0.08), subdiv_max_edge=1.4))
    parts.append(make_box("Cabin_FrontR", 1.90, 0.22, h, col, mats["cabin_wood"], loc=(1.65, d / 2, h / 2 + 0.08), subdiv_max_edge=1.4))
    parts.append(make_box("Cabin_FrontTop", 1.40, 0.22, 0.72, col, mats["cabin_wood"], loc=(0, d / 2, 2.72), subdiv_max_edge=1.0))

    parts.append(build_z_braced_door("Cabin_Door", 1.36, 0.10, 2.26, col, mats["barn_red"], mats["cabin_wood"],
                                     loc=(-0.95, d / 2 - 0.58, 1.24), rot_z=math.radians(68)))

    parts.extend(build_pitched_roof_pair("Cabin", col, mats, w, d, h + 0.08, 1.45, over_x=0.50, over_y=1.0,
                                         snow_uv=0.35, wood_uv=0.40, add_rafters=True))
    # Cabin front & back gable triangles so roof ridge is completely enclosed!
    for tag, gy in (("Front", d / 2), ("Back", -d / 2)):
        bm_cg = bmesh.new()
        ch_base = h + 0.08
        v1 = bm_cg.verts.new((-w / 2, gy - 0.11, ch_base))
        v2 = bm_cg.verts.new((w / 2, gy - 0.11, ch_base))
        v3 = bm_cg.verts.new((0, gy - 0.11, ch_base + 1.45))
        v4 = bm_cg.verts.new((-w / 2, gy + 0.11, ch_base))
        v5 = bm_cg.verts.new((w / 2, gy + 0.11, ch_base))
        v6 = bm_cg.verts.new((0, gy + 0.11, ch_base + 1.45))
        bm_cg.faces.new((v1, v2, v3))
        bm_cg.faces.new((v5, v4, v6))
        bm_cg.faces.new((v1, v3, v6, v4))
        bm_cg.faces.new((v2, v5, v6, v3))
        parts.append(create_mesh_obj(f"Cabin_Gable_{tag}", bm_cg, col, mats["cabin_wood"], uv_scale=0.35, subdiv_max_edge=1.4))

    parts.append(make_box("Cabin_BedFrame", 1.20, 2.15, 0.38, col, mats["cabin_wood"], loc=(-1.65, -1.2, 0.35), subdiv_max_edge=0.9))
    parts.append(make_box("Cabin_BedBlanket", 1.10, 1.90, 0.18, col, mats["blanket"], loc=(-1.65, -1.25, 0.62), subdiv_max_edge=0.9))

    parts.append(make_box("Cabin_DeskTop", 1.65, 0.82, 0.07, col, mats["cabin_wood"], loc=(1.45, -1.4, 0.86), subdiv_max_edge=0.7))
    for lx in (-0.72, 0.72):
        for ly in (-0.32, 0.32):
            parts.append(make_box(f"Cabin_DeskLeg_{lx}_{ly}", 0.07, 0.07, 0.74, col, mats["cabin_wood"],
                                  loc=(1.45 + lx, -1.4 + ly, 0.48)))

    parts.append(build_journal("Cabin_BramJournal", col, mats, loc=(1.05, -1.35, 0.90), rot_z=math.radians(12)))
    parts.append(build_lantern("Cabin_StormLantern", col, mats, loc=(2.05, -1.48, 0.90)))

    parts.append(make_box("Cabin_RifleCaseBase", 1.32, 0.32, 0.12, col, mats["cabin_wood"], loc=(1.45, -1.62, 0.96)))
    parts.append(make_box("Cabin_RifleCaseLid", 1.34, 0.34, 0.06, col, mats["cabin_wood"], loc=(1.45, -1.62, 1.05)))
    parts.append(make_box("Cabin_RifleCaseLock", 0.09, 0.06, 0.09, col, mats["brass"], loc=(1.45, -1.45, 1.00)))
    parts.append(build_hunting_rifle("Cabin_HuntingRifle", col, mats,
                                     loc=(1.45, -1.62, 1.00), rot=(0, math.radians(90), math.radians(88))))

    parts.append(make_box("Cabin_OilCrate", 0.55, 0.55, 0.52, col, mats["cabin_wood"], loc=(1.75, 1.6, 0.34)))
    parts.append(build_oil_can("Cabin_OilCan", col, mats, loc=(1.75, 1.6, 0.60)))

    parent_children(root, parts)
    bake_hierarchy_ao(root, cabin_ao_fn)
    return root


def build_woodshed(col, mats, center=(13.5, -13.5, 0.0)):
    cx, cy, cz = center
    root = make_empty("Woodshed_Root", col, loc=(cx, cy, cz))
    parts = []
    w, d, h = 4.6, 4.2, 2.7

    parts.append(make_box("Woodshed_Floor", w, d, 0.12, col, mats["cabin_wood"], loc=(0, 0, 0.06), subdiv_max_edge=1.2))
    parts.append(make_box("Woodshed_WallBack", 0.20, d, h, col, mats["cabin_wood"], loc=(w / 2, 0, h / 2), subdiv_max_edge=1.2))
    parts.append(make_box("Woodshed_WallS", w, 0.20, h, col, mats["cabin_wood"], loc=(0, -d / 2, h / 2), subdiv_max_edge=1.2))
    parts.append(make_box("Woodshed_WallN", w, 0.20, h, col, mats["cabin_wood"], loc=(0, d / 2, h / 2), subdiv_max_edge=1.2))
    parts.append(make_box("Woodshed_PostFL", 0.18, 0.18, h, col, mats["cabin_wood"], loc=(-w / 2, -d / 2, h / 2), subdiv_max_edge=1.2))
    parts.append(make_box("Woodshed_PostFR", 0.18, 0.18, h, col, mats["cabin_wood"], loc=(-w / 2, d / 2, h / 2), subdiv_max_edge=1.2))
    # Split roof: snow shingles on top, wood planks underneath!
    parts.append(make_box("Woodshed_RoofSnow", w + 0.8, d + 0.8, 0.12, col, mats["roof_snow"],
                          loc=(0, 0, h + 0.23), rot=(0, math.radians(10), 0), uv_scale=0.35, subdiv_max_edge=1.4))
    parts.append(make_box("Woodshed_CeilingWood", w + 0.6, d + 0.6, 0.10, col, mats["cabin_wood"],
                          loc=(0, 0, h + 0.12), rot=(0, math.radians(10), 0), uv_scale=0.40, subdiv_max_edge=1.4))

    parts.append(make_cylinder("Woodshed_Stump", 0.34, 0.30, 0.64, 8, col, mats["pine_bark"], loc=(-0.7, 0.3, 0.36), flat=False))
    parts.append(build_axe("Woodshed_Axe", col, mats, loc=(-0.7, 0.3, 0.62), rot=(math.radians(22), math.radians(-10), 0.4)))

    for i in range(8):
        parts.append(make_cylinder(f"Woodshed_Log_{i}", 0.10, 0.09, 0.72, 7, col, mats["pine_bark"],
                                   loc=(0.95, 0.85 + (i % 4) * 0.22, 0.18 + (i // 4) * 0.18),
                                   rot=(0, math.radians(90), 0.05 * i), flat=False))

    for i in range(4):
        parts.append(make_box(f"Woodshed_Plank_{i}", 1.55, 0.22, 0.06, col, mats["fresh_wood"],
                              loc=(0.5, -1.1, 0.18 + i * 0.075), rot=(0, 0, 0.08 * (i - 1.5))))

    parent_children(root, parts)
    bake_hierarchy_ao(root, prop_ground_ao_fn)
    return root


def build_frozen_well(col, mats, center=(-13.0, -3.5, 0.0)):
    cx, cy, cz = center
    root = make_empty("Frozen_Well_Root", col, loc=(cx, cy, cz))
    parts = [
        make_cylinder("Well_StoneBase", 0.95, 0.92, 0.92, 10, col, mats["stone"], loc=(0, 0, 0.46), uv_scale=0.6, flat=False),
        make_cylinder("Well_IceTop", 0.76, 0.76, 0.08, 10, col, mats["ice"], loc=(0, 0, 0.88), uv_scale=0.9),
        make_box("Well_PostL", 0.14, 0.14, 2.35, col, mats["cabin_wood"], loc=(-0.82, 0, 1.25), subdiv_max_edge=1.0),
        make_box("Well_PostR", 0.14, 0.14, 2.35, col, mats["cabin_wood"], loc=(0.82, 0, 1.25), subdiv_max_edge=1.0),
        make_cylinder("Well_Windlass", 0.07, 0.07, 1.72, 7, col, mats["cabin_wood"],
                      loc=(0, 0, 1.72), rot=(0, math.radians(90), 0), flat=False),
        make_cylinder("Well_Bucket", 0.18, 0.22, 0.34, 8, col, mats["cabin_wood"], loc=(0.45, -0.82, 0.17), flat=False),
        make_box("Well_RoofSnowL", 1.35, 1.85, 0.10, col, mats["roof_snow"],
                 loc=(-0.55, 0, 2.58), rot=(0, math.radians(-30), 0), uv_scale=0.4),
        make_box("Well_RoofWoodL", 1.30, 1.80, 0.08, col, mats["cabin_wood"],
                 loc=(-0.55, 0, 2.49), rot=(0, math.radians(-30), 0), uv_scale=0.45),
        make_box("Well_RoofSnowR", 1.35, 1.85, 0.10, col, mats["roof_snow"],
                 loc=(0.55, 0, 2.58), rot=(0, math.radians(30), 0), uv_scale=0.4),
        make_box("Well_RoofWoodR", 1.30, 1.80, 0.08, col, mats["cabin_wood"],
                 loc=(0.55, 0, 2.49), rot=(0, math.radians(30), 0), uv_scale=0.45),
    ]
    parent_children(root, parts)
    bake_hierarchy_ao(root, prop_ground_ao_fn)
    return root


def build_hay_shed(col, mats, center=(-13.5, 10.5, 0.0)):
    cx, cy, cz = center
    root = make_empty("Hay_Shed_Root", col, loc=(cx, cy, cz))
    parts = []
    w, d, h = 4.8, 5.2, 2.9

    parts.append(make_box("HayShed_Floor", w, d, 0.12, col, mats["cabin_wood"], loc=(0, 0, 0.06), subdiv_max_edge=1.3))
    parts.append(make_box("HayShed_WallBack", 0.20, d, h, col, mats["barn_red"], loc=(-w / 2, 0, h / 2), subdiv_max_edge=1.3))
    parts.append(make_box("HayShed_WallS", w, 0.20, h, col, mats["barn_red"], loc=(0, -d / 2, h / 2), subdiv_max_edge=1.3))
    parts.append(make_box("HayShed_WallN", w, 0.20, h, col, mats["barn_red"], loc=(0, d / 2, h / 2), subdiv_max_edge=1.3))
    parts.append(make_box("HayShed_PostFL", 0.18, 0.18, h, col, mats["cabin_wood"], loc=(w / 2, -d / 2, h / 2), subdiv_max_edge=1.3))
    parts.append(make_box("HayShed_PostFR", 0.18, 0.18, h, col, mats["cabin_wood"], loc=(w / 2, d / 2, h / 2), subdiv_max_edge=1.3))
    parts.append(make_box("HayShed_RoofSnow", w + 0.9, d + 0.9, 0.12, col, mats["roof_snow"],
                          loc=(0, 0, h + 0.25), rot=(0, math.radians(-10), 0), uv_scale=0.35, subdiv_max_edge=1.4))
    parts.append(make_box("HayShed_CeilingWood", w + 0.7, d + 0.7, 0.10, col, mats["cabin_wood"],
                          loc=(0, 0, h + 0.14), rot=(0, math.radians(-10), 0), uv_scale=0.40, subdiv_max_edge=1.4))

    for idx, (bx, by, bz, rz) in enumerate([
        (-0.8, -0.5, 0.42, 0.1), (-0.7, 0.35, 0.42, -0.2), (-0.8, -0.05, 1.02, 0.05),
        (-1.4, -0.9, 0.42, 0.25), (-1.4, -0.1, 0.42, -0.1),
    ]):
        parts.append(make_box(f"HayShed_Bale_{idx}", 1.15, 0.72, 0.58, col, mats["hay"],
                              loc=(bx, by, bz), rot=(0, 0, rz), uv_scale=0.75, jitter=0.02, subdiv_max_edge=0.7))

    parts.append(build_hollow_fleece("Night4_HollowFleece", col, mats, loc=(0.9, 1.3, 0.12)))

    # Lore Prop #5: Bram's cracked pocket watch tangled beside the Hollow Fleece (Night 4+)
    watch_root = make_empty("Night4_PocketWatch", col, loc=(1.15, 1.55, 0.14))
    watch_parts = [
        make_cylinder("PocketWatch_Body", 0.095, 0.095, 0.035, 10, col, mats["brass"], loc=(0, 0, 0.02), flat=False),
        make_cylinder("PocketWatch_Face", 0.080, 0.080, 0.015, 10, col, mats["journal"], loc=(0, 0, 0.042), flat=False),
        make_box("PocketWatch_Lid", 0.16, 0.16, 0.018, col, mats["brass"], loc=(-0.11, 0.06, 0.06), rot=(0, math.radians(-38), 0.3)),
        make_cylinder("PocketWatch_Chain", 0.014, 0.014, 0.26, 6, col, mats["brass"], loc=(0.12, -0.08, 0.02), rot=(0, math.radians(90), 0.7)),
    ]
    parent_children(watch_root, watch_parts)
    parts.append(watch_root)

    parent_children(root, parts)
    bake_hierarchy_ao(root, prop_ground_ao_fn)
    return root


def build_black_bell_post(col, mats, center=(7.5, -5.5, 0.0)):
    cx, cy, cz = center
    root = make_empty("Black_Bell_Post_Root", col, loc=(cx, cy, cz))
    parts = [
        make_cylinder("BellPost_Mound", 1.9, 1.3, 0.28, 9, col, mats["snow"], loc=(0, 0, 0.12), uv_scale=0.3, flat=False),
        make_box("BellPost_Pillar", 0.24, 0.24, 3.4, col, mats["cabin_wood"], loc=(0, 0, 1.70), subdiv_max_edge=1.1),
        make_box("BellPost_Brace", 0.16, 0.75, 0.16, col, mats["cabin_wood"],
                 loc=(0, -0.28, 2.75), rot=(math.radians(45), 0, 0)),
        make_box("BellPost_Crossbeam", 0.20, 1.25, 0.20, col, mats["cabin_wood"], loc=(0, -0.45, 3.25)),
        build_black_bell("Yard_BlackBell", col, mats, loc=(0, -0.52, 3.05)),
        build_lantern("BellPost_Lantern", col, mats, loc=(0, 0.22, 2.25)),
    ]
    parent_children(root, parts)
    bake_hierarchy_ao(root, prop_ground_ao_fn)
    return root


def build_fences_landmarks_and_clues(col, mats):
    """Weathered tilted yard fence (38m x 56m), guide lantern posts, and RGBA bare human footprint decals."""
    for side, fx in (("L", -19.0), ("R", 19.0)):
        for i in range(15):
            fy = -28.0 + i * 4.0
            tilt_x = math.radians(random.uniform(-3.8, 3.8))
            tilt_y = math.radians(random.uniform(-3.8, 3.8))
            p = make_box(f"FencePost_{side}_{i}", 0.18, 0.18, 1.38, col, mats["cabin_wood"],
                         loc=(fx, fy, 0.65), rot=(tilt_x, tilt_y, random.uniform(-0.06, 0.06)), subdiv_max_edge=0.8)
            paint_mesh_ao(p, prop_ground_ao_fn)
            if i < 14:
                if side == "L" and i == 6:
                    intact_root = make_empty("Fence_WestIntact", col, loc=(fx, fy + 2.0, 0.0))
                    parent_children(intact_root, [
                        make_box("FenceIntact_Top", 0.08, 3.9, 0.12, col, mats["cabin_wood"], loc=(0, 0, 1.08)),
                        make_box("FenceIntact_Bot", 0.08, 3.9, 0.12, col, mats["cabin_wood"], loc=(0, 0, 0.56)),
                    ])

                    broken_root = make_empty("Night2_BrokenFence", col, loc=(fx, fy + 2.0, 0.0))
                    parent_children(broken_root, [
                        make_box("FenceBroken_Shard1", 0.09, 1.85, 0.12, col, mats["cabin_wood"],
                                 loc=(0.45, -0.75, 0.12), rot=(0, math.radians(12), math.radians(26))),
                        make_box("FenceBroken_Shard2", 0.09, 1.95, 0.12, col, mats["cabin_wood"],
                                 loc=(0.65, 0.80, 0.14), rot=(0, math.radians(-8), math.radians(-32))),
                        make_box("FenceBroken_Stub", 0.08, 0.75, 0.12, col, mats["cabin_wood"],
                                 loc=(0.0, -1.55, 1.02), rot=(math.radians(-18), 0, 0)),
                    ])

                    repaired_root = make_empty("Night2_RepairedPlanks", col, loc=(fx, fy + 2.0, 0.0))
                    parent_children(repaired_root, [
                        make_box("FenceRep_Top", 0.09, 3.95, 0.16, col, mats["fresh_wood"],
                                 loc=(0.06, 0, 1.06), rot=(math.radians(3), 0, 0)),
                        make_box("FenceRep_Mid", 0.09, 3.95, 0.16, col, mats["fresh_wood"],
                                 loc=(0.06, 0, 0.62), rot=(math.radians(-4), 0, 0)),
                    ])
                else:
                    r_sag = math.radians(random.uniform(-2.2, 2.2))
                    make_box(f"FenceRailTop_{side}_{i}", 0.08, 4.0, 0.12, col, mats["cabin_wood"],
                             loc=(fx, fy + 2.0, 1.08 + random.uniform(-0.03, 0.03)), rot=(r_sag, 0, 0))
                    make_box(f"FenceRailBot_{side}_{i}", 0.08, 4.0, 0.12, col, mats["cabin_wood"],
                             loc=(fx, fy + 2.0, 0.56 + random.uniform(-0.03, 0.03)), rot=(-r_sag * 0.6, 0, 0))

    for side, fy in (("S", -28.0), ("N", 28.0)):
        for i in range(10):
            fx = -19.0 + i * 4.22
            tilt_x = math.radians(random.uniform(-3.6, 3.6))
            tilt_y = math.radians(random.uniform(-3.6, 3.6))
            p = make_box(f"FencePost_{side}_{i}", 0.18, 0.18, 1.38, col, mats["cabin_wood"],
                         loc=(fx, fy, 0.65), rot=(tilt_x, tilt_y, random.uniform(-0.06, 0.06)), subdiv_max_edge=0.8)
            paint_mesh_ao(p, prop_ground_ao_fn)
            if i < 9:
                r_sag = math.radians(random.uniform(-2.0, 2.0))
                make_box(f"FenceRailTop_{side}_{i}", 4.22, 0.08, 0.12, col, mats["cabin_wood"],
                         loc=(fx + 2.11, fy, 1.08 + random.uniform(-0.03, 0.03)), rot=(0, r_sag, 0))
                make_box(f"FenceRailBot_{side}_{i}", 4.22, 0.08, 0.12, col, mats["cabin_wood"],
                         loc=(fx + 2.11, fy, 0.56 + random.uniform(-0.03, 0.03)), rot=(0, -r_sag * 0.6, 0))

    lantern_spots = [
        ("Yard_LanternPost_1", (-2.6, -14.0, 0.0), math.radians(-90)),
        ("Yard_LanternPost_2", (2.6, -8.5, 0.0), math.radians(90)),
        ("Yard_LanternPost_3", (-2.6, -2.5, 0.0), math.radians(-90)),
        ("Yard_LanternPost_Wood", (9.8, -13.0, 0.0), math.radians(110)),
        ("Yard_LanternPost_Well", (-10.2, -3.5, 0.0), math.radians(-85)),
        ("Yard_LanternPost_Hay", (-9.8, 9.5, 0.0), math.radians(-70)),
    ]
    for lname, lloc, lrot in lantern_spots:
        build_lantern_post(lname, col, mats, loc=lloc, rot_z=lrot)

    # Night 2+ Bare Human Footprints: thin RGBA textured decals (replaces rectangular domino blocks!)
    fp_root = make_empty("Night2_Footprints", col, loc=(0, 0, 0))
    fp_parts = []
    for i in range(22):
        t = i / 21.0
        px = -18.2 + t * 18.0
        py = -2.0 + t * 3.4 + (0.16 if i % 2 == 0 else -0.16)
        bm_fp = bmesh.new()
        bmesh.ops.create_grid(bm_fp, x_segments=1, y_segments=1, size=0.19)
        fp_scale_x = 1.0 if (i % 2 == 0) else -1.0  # alternate left & right bare foot!
        fp_obj = create_mesh_obj(f"Footprint_{i:02d}", bm_fp, col, mats["footprint_decal"],
                                 location=(px, py, 0.042),
                                 rotation=(0, 0, math.radians(-78 + random.uniform(-4, 4))),
                                 scale=(fp_scale_x * 0.88, 1.45, 1.0),
                                 flat=True, planar_uv=True)
        fp_parts.append(fp_obj)
    parent_children(fp_root, fp_parts)

    # Lore Prop #1: Bram's Frozen Leather Boot half-buried by the Broken West Fence (Night 2+)
    boot_root = make_empty("Night2_FrozenBoot", col, loc=(-18.2, -1.35, 0.04), rot=(math.radians(14), math.radians(-18), math.radians(-42)))
    boot_parts = [
        make_box("Boot_Sole", 0.15, 0.34, 0.045, col, mats["mouth_dark"], loc=(0, 0, 0.02)),
        make_box("Boot_Foot", 0.14, 0.30, 0.11, col, mats["cabin_wood"], loc=(0, 0.01, 0.09), flat=False),
        make_cylinder("Boot_Shaft", 0.075, 0.082, 0.24, 8, col, mats["cabin_wood"], loc=(0, -0.07, 0.21), flat=False),
        make_icosphere("Boot_TornCuff", 0.09, 1, col, mats["wool_bloody"], loc=(0, -0.07, 0.32), scale=(1.0, 1.0, 0.45), flat=False),
    ]
    parent_children(boot_root, boot_parts)


# ---------------------------------------------------------------------------
# Lighting, Cameras, Export & Sync
# ---------------------------------------------------------------------------
def setup_world_and_lighting(col):
    scene = bpy.context.scene
    scene.render.engine = 'BLENDER_EEVEE'
    scene.render.resolution_x = 640
    scene.render.resolution_y = 400
    scene.render.resolution_percentage = 100

    world = bpy.data.worlds.new("WinterFold_World")
    scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()

    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    bg.inputs["Color"].default_value = (0.012, 0.018, 0.028, 1.0)
    bg.inputs["Strength"].default_value = 0.45
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])

    vol = nt.nodes.new("ShaderNodeVolumeScatter")
    vol.inputs["Color"].default_value = (0.28, 0.34, 0.42, 1.0)
    vol.inputs["Density"].default_value = 0.022
    vol.inputs["Anisotropy"].default_value = 0.35
    nt.links.new(vol.outputs["Volume"], out.inputs["Volume"])

    def add_light(name, ltype, loc, color, energy, radius=0.4, rot=(0, 0, 0)):
        ldata = bpy.data.lights.new(name=name, type=ltype)
        ldata.color = color
        ldata.energy = energy
        if ltype == 'POINT':
            ldata.shadow_soft_size = radius
        lobj = bpy.data.objects.new(name=name, object_data=ldata)
        lobj.location = loc
        lobj.rotation_euler = rot
        link_obj(lobj, col)
        return lobj

    add_light("Light_Moon", 'SUN', (0, 0, 30), (0.52, 0.64, 0.90), 0.9,
              rot=(math.radians(42), math.radians(15), math.radians(-30)))
    add_light("Light_BarnStove", 'POINT', (0, 10.0, 1.1), (1.0, 0.45, 0.14), 280.0, radius=0.4)
    add_light("Light_BarnFill", 'POINT', (0, 11.5, 3.2), (0.95, 0.55, 0.25), 140.0, radius=0.8)
    add_light("Light_BellPost", 'POINT', (7.5, -5.2, 2.5), (1.0, 0.62, 0.25), 140.0, radius=0.35)
    add_light("Light_YardMid", 'POINT', (2.0, -8.5, 2.2), (1.0, 0.62, 0.25), 120.0, radius=0.35)
    add_light("Light_ShowcaseKey", 'POINT', (34.0, -3.5, 3.2), (0.95, 0.92, 0.88), 520.0, radius=0.8)
    add_light("Light_ShowcaseFill", 'POINT', (38.0, -2.5, 2.4), (0.78, 0.86, 1.0), 260.0, radius=0.8)


def make_camera(name, col, loc, target):
    cdata = bpy.data.cameras.new(name)
    cdata.lens = 28.0
    cdata.clip_end = 180.0
    cobj = bpy.data.objects.new(name, cdata)
    cobj.location = Vector(loc)
    direction = Vector(target) - Vector(loc)
    cobj.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()
    link_obj(cobj, col)
    return cobj


def export_hierarchy_glb(root_obj, filename):
    bpy.ops.object.select_all(action='DESELECT')

    def select_recursive(o):
        o.select_set(True)
        for child in o.children:
            select_recursive(child)

    orig_loc = root_obj.location.copy()
    orig_rot = root_obj.rotation_euler.copy()
    root_obj.location = (0, 0, 0)
    root_obj.rotation_euler = (0, 0, 0)
    select_recursive(root_obj)
    bpy.context.view_layer.objects.active = root_obj

    out_path = os.path.join(MODEL_DIR, filename)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format='GLB',
        use_selection=True,
        export_apply=True,
        export_vertex_color='ACTIVE',
    )
    root_obj.location = orig_loc
    root_obj.rotation_euler = orig_rot

    shutil.copy2(out_path, os.path.join(GODOT_MODEL_DIR, filename))
    print(f"Exported & synced {filename}")


def main():
    clear_scene()
    mats = create_materials()

    col_terrain = make_collection("01_Terrain_And_Forest")
    col_barn = make_collection("02_Sheep_Barn")
    col_cabin = make_collection("03_Shepherd_Cabin")
    col_outbuildings = make_collection("04_Yard_Outbuildings")
    col_flock = make_collection("05_Preview_Flock")
    col_showcase = make_collection("06_Asset_Showcase")
    col_lights = make_collection("07_Lighting_And_Cameras")

    build_terrain(col_terrain, mats)
    build_fences_landmarks_and_clues(col_terrain, mats)

    for i in range(68):
        ang = (i / 68.0) * math.tau + random.uniform(-0.05, 0.05)
        rx = random.uniform(22.5, 36.0)
        ry = random.uniform(31.5, 42.0)
        tx = math.cos(ang) * rx
        ty = math.sin(ang) * ry
        if tx > 25.0 and -10.0 < ty < 10.0:
            continue
        build_pine_tree(f"PineTree_{i:02d}", col_terrain, mats, loc=(tx, ty, 0.0),
                        height_scale=random.uniform(0.90, 1.55))

    build_sheep_barn(col_barn, mats, center=(0.0, 13.0, 0.0))
    build_shepherd_cabin(col_cabin, mats, center=(0.0, -22.0, 0.0))
    build_woodshed(col_outbuildings, mats, center=(13.5, -13.5, 0.0))
    build_frozen_well(col_outbuildings, mats, center=(-13.0, -3.5, 0.0))
    build_hay_shed(col_outbuildings, mats, center=(-13.5, 10.5, 0.0))
    build_black_bell_post(col_outbuildings, mats, center=(7.5, -5.5, 0.0))

    preview_slots = [
        ("Prev_Sheep_01", (-5.2, 6.4, 0.08), math.radians(-30), False),
        ("Prev_Sheep_02", (-5.4, 14.5, 0.08), math.radians(-110), False),
        ("Prev_Sheep_03", (5.2, 6.6, 0.08), math.radians(40), False),
        ("Prev_Sheep_04", (5.5, 15.2, 0.08), math.radians(125), True),
    ]
    for sname, sloc, srot, is_ch in preview_slots:
        build_sheep(sname, col_flock, mats, loc=sloc, rot_z=srot, is_changeling=is_ch)

    asset_sheep_normal = build_sheep("Asset_Sheep_Normal", col_showcase, mats, loc=(31.5, 0, 0), rot_z=math.radians(150), is_changeling=False)
    asset_sheep_changeling = build_sheep("Asset_Sheep_Changeling", col_showcase, mats, loc=(33.2, 0, 0), rot_z=math.radians(150), is_changeling=True)
    asset_changeling_true = build_changeling_true("Asset_Changeling_True", col_showcase, mats, loc=(35.2, 0, 0), rot_z=math.radians(175))
    asset_rifle = build_hunting_rifle("Asset_Hunting_Rifle", col_showcase, mats, loc=(36.8, 0, 1.1), rot=(0, 0, math.radians(90)))
    asset_lantern = build_lantern("Asset_Storm_Lantern", col_showcase, mats, loc=(37.8, 0, 0.8))
    asset_bell = build_black_bell("Asset_Black_Bell", col_showcase, mats, loc=(38.8, 0, 1.2))
    asset_stove = build_stove("Asset_Central_Stove", col_showcase, mats, loc=(33.5, 3.0, 0))
    asset_hay_trough = build_hay_trough("Asset_Hay_Trough", col_showcase, mats, loc=(36.0, 3.0, 0))
    asset_water_trough = build_water_trough("Asset_Water_Trough", col_showcase, mats, loc=(38.5, 3.0, 0))

    setup_world_and_lighting(col_lights)
    cam_barn = make_camera("Cam_Barn_Interior", col_lights, loc=(0.0, 2.8, 1.85), target=(0.2, 13.5, 1.6))
    cam_yard = make_camera("Cam_Yard_Exterior", col_lights, loc=(-3.5, -18.5, 2.6), target=(1.2, 1.0, 2.0))
    cam_showcase = make_camera("Cam_Asset_Showcase", col_lights, loc=(34.8, -5.4, 1.75), target=(34.8, 0.4, 1.2))
    cam_face = make_camera("Cam_Changeling_Face", col_lights, loc=(34.6, -1.35, 2.38), target=(35.2, -0.15, 2.34))

    bpy.context.scene.camera = cam_barn
    bpy.ops.file.pack_all()
    blend_path = os.path.join(BLEND_DIR, "winter_fold.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print(f"Saved master Blender file: {blend_path}")

    export_hierarchy_glb(asset_sheep_normal, "sheep_normal.glb")
    export_hierarchy_glb(asset_sheep_changeling, "sheep_changeling.glb")
    export_hierarchy_glb(asset_changeling_true, "changeling_true.glb")
    export_hierarchy_glb(asset_rifle, "hunting_rifle.glb")
    export_hierarchy_glb(asset_lantern, "storm_lantern.glb")
    export_hierarchy_glb(asset_bell, "black_bell.glb")
    export_hierarchy_glb(asset_stove, "central_stove.glb")
    export_hierarchy_glb(asset_hay_trough, "hay_trough.glb")
    export_hierarchy_glb(asset_water_trough, "water_trough.glb")

    bpy.ops.object.select_all(action='DESELECT')
    for c in (col_terrain, col_barn, col_cabin, col_outbuildings):
        for o in c.objects:
            o.select_set(True)
    env_glb = os.path.join(MODEL_DIR, "winter_fold_env.glb")
    bpy.ops.export_scene.gltf(
        filepath=env_glb,
        export_format='GLB',
        use_selection=True,
        export_apply=True,
        export_vertex_color='ACTIVE',
    )
    shutil.copy2(env_glb, os.path.join(GODOT_MODEL_DIR, "winter_fold_env.glb"))
    print(f"Exported & synced {env_glb}")

    for cname, cam in (("01_barn_interior.png", cam_barn),
                       ("02_yard_exterior.png", cam_yard),
                       ("03_asset_showcase.png", cam_showcase),
                       ("04_changeling_closeup.png", cam_face)):
        bpy.context.scene.camera = cam
        bpy.context.scene.render.filepath = os.path.join(RENDER_DIR, cname)
        bpy.ops.render.render(write_still=True)
        print(f"Rendered {cname}")

    bpy.context.scene.camera = cam_barn
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print("ALL DONE!")


if __name__ == "__main__":
    main()
