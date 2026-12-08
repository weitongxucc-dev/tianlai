"""Run with Blender --background --factory-startup --python-exit-code 1 --python render.py [-- asset ...]."""
import math
import sys
from pathlib import Path
import bpy
from mathutils import Vector
from math import sin, cos, pi, tau, radians

STUDIO = Path(__file__).resolve().parent
BUILD = STUDIO / "build"
BUILD.mkdir(exist_ok=True)
scene = bpy.context.scene


def linear(channel):
    c = channel / 255
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def rgb(hexcode):
    return tuple(linear(int(hexcode[i:i + 2], 16)) for i in (0, 2, 4)) + (1,)


def material(name, color, rough=.4, metal=0, coat=.16, glass=0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = rgb(color)
    mat.use_nodes = True
    bs = mat.node_tree.nodes.get("Principled BSDF")
    for prop, value in {"Base Color": rgb(color), "Roughness": rough, "Metallic": metal,
                        "Coat Weight": coat, "Coat Roughness": .22, "Transmission Weight": glass,
                        "IOR": 1.38}.items():
        bs.inputs[prop].default_value = value
    return mat


def finish(obj, mat, name, smooth=False):
    obj.name = name
    obj.data.materials.append(mat)
    if smooth:
        for poly in obj.data.polygons:
            poly.use_smooth = True
    return obj


def mesh(name, verts, faces, mat, smooth=False):
    data = bpy.data.meshes.new(name)
    data.from_pydata(verts, [], faces)
    data.update()
    obj = bpy.data.objects.new(name, data)
    scene.collection.objects.link(obj)
    return finish(obj, mat, name, smooth)


def bevel(obj, width, steps=5):
    mod = obj.modifiers.new("Soft machined edge", "BEVEL")
    mod.width = width
    mod.segments = steps
    normal = obj.modifiers.new("Planar face normals", "WEIGHTED_NORMAL")
    normal.keep_sharp = True
    return obj


def box(name, loc, size, mat, radius=.05):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    obj = bpy.context.object
    obj.dimensions = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return bevel(finish(obj, mat, name), radius)


def ellipsoid(name, loc, scale, mat):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=40, location=loc)
    obj = finish(bpy.context.object, mat, name, True)
    obj.scale = scale
    return obj


def lathe(name, profile, mat, segments=160):
    verts = [(r*cos(tau*j/segments), r*sin(tau*j/segments), z)
             for r,z in profile for j in range(segments)]
    faces = [(i*segments+j, i*segments+(j+1)%segments,
              (i+1)*segments+(j+1)%segments, (i+1)*segments+j)
             for i in range(len(profile)-1) for j in range(segments)]
    return mesh(name, verts, faces, mat, True)


def tube(name, points, mat, radius, cyclic=False):
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions = "3D"
    curve.resolution_u = 16
    curve.bevel_depth = radius
    curve.bevel_resolution = 4
    curve.use_fill_caps = True
    spline = curve.splines.new("BEZIER")
    spline.bezier_points.add(len(points)-1)
    for bp, p in zip(spline.bezier_points, points):
        bp.co = p
        bp.handle_left_type = bp.handle_right_type = "AUTO"
    spline.use_cyclic_u = cyclic
    obj = bpy.data.objects.new(name, curve)
    scene.collection.objects.link(obj)
    curve.materials.append(mat)
    return obj


def aim(obj, target):
    obj.rotation_euler = (Vector(target)-obj.location).to_track_quat('-Z','Y').to_euler()


def area(name, xyz, size, strength, color, target):
    bpy.ops.object.light_add(type='AREA', location=xyz)
    light = bpy.context.object
    light.name = name
    light.data.shape = 'DISK'
    light.data.size = size
    light.data.energy = strength
    light.data.color = rgb(color)[:3]
    aim(light, target)


def setup(target=(0,0,.8), direction=(3.1,-7.3,4.1), span=4.1, pixels=512):
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 20
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 6
    scene.cycles.transparent_max_bounces = 8
    scene.render.film_transparent = True
    scene.render.threads_mode = 'FIXED'
    scene.render.threads = 6
    scene.render.resolution_x = scene.render.resolution_y = pixels
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "8"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.world.use_nodes = True
    bg = scene.world.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (.64,.76,.88,1)
    bg.inputs[1].default_value = .42
    bpy.ops.object.camera_add(location=Vector(target)+Vector(direction))
    scene.camera = bpy.context.object
    aim(scene.camera, target)
    scene.camera.data.type = "ORTHO"
    scene.camera.data.ortho_scale = span
    area("Large porcelain softbox", (-3.8,-4.4,6.3), 4.4, 520, "fff3e5", target)
    area("Cool fill", (4.0,-2.2,3.7), 4.0, 265, "cbe9ff", target)
    area("Silk rim", (-1.2,3.2,4.4), 3, 630, "e0f5ff", target)


def render(name):
    scene.render.filepath = str(BUILD / (name + ".png"))
    bpy.ops.render.render(write_still=True)


pearl = material("Pearl slip", "e4f0ed")
cream = material("Cotton stock", "ffe6c6", .54)
celadon = material("Glazed celadon", "75c5c6")
sky = material("Pool blue", "4b99c0")
ocean = material("Blue cobalt glaze", "236590")
ink = material("Deep petrol", "173c54")
blush = material("Apricot slip", "e6a17a")
gold = material("Pollen", "e6b46f")


def water_shell():
    shell = material("Optical water skin", "a4dff4", .17, .07, .36)
    nodes = shell.node_tree.nodes
    link = shell.node_tree.links.new
    fresnel = nodes.new("ShaderNodeLayerWeight")
    ramp = nodes.new("ShaderNodeValToRGB")
    link(fresnel.outputs["Facing"], ramp.inputs[0])
    # Facing is zero on head-on surfaces and one at grazing incidence.
    ramp.color_ramp.elements[0].color, ramp.color_ramp.elements[1].color = (
        (.08,.08,.08,1), (.8,.8,.8,1))
    mix = nodes.new("ShaderNodeMixShader")
    link(ramp.outputs[0], mix.inputs[0])
    link(nodes.new("ShaderNodeBsdfTransparent").outputs[0], mix.inputs[1])
    link(nodes.get("Principled BSDF").outputs[0], mix.inputs[2])
    link(mix.outputs[0], nodes.get("Material Output").inputs[0])
    return shell


def orb(state):
    setup((0,0,0), (0,-6,1.3), 2.75)
    mats = [material("Lagoon", "46b9cf", .26, .06, .27, .14),
            material("Glacier", "a6e7e8", .29, .04, .32, .13),
            material("Ultramarine", "418ac7", .28, .08, .26, .12)]
    # Swept lenticular cross-sections follow spherical latitudes. Each ribbon has a
    # rolled edge, a convex face and its own shadow on the pearl at the centre.
    config = {
        "idle": (.48,.27,.0,1), "listening": (.23,.36,-.17,.88),
        "thinking": (1.18,.40,.36,.96), "speaking": (.37,.53,-.22,1.0),
        "waiting": (.13,.12,.43,.90), "executing": (.79,.45,-.65,1.0)}
    tilt, wave, phase, scale = config[state]
    parts = [ellipsoid("Opaline nucleus", (0,0,0), (.78,.78,.78), pearl)]
    for k, base in enumerate([-.79,-.25,.30,.84]):
        verts, faces = [], []
        n, m = 144, 24
        for j in range(n):
            t = tau*j/n
            lat = base + wave*sin(2*t+phase+base*.5) + .13*cos(t-base)
            for h in range(m):
                a = tau*h/m
                v = lat + (.21+.036*cos(t+base))*cos(a)
                r = .89+.087*sin(a)+.022*cos(2*t+base)
                verts.append((r*cos(v)*cos(t),r*cos(v)*sin(t),r*sin(v)))
        for j in range(n):
            for h in range(m):
                faces.append((j*m+h, ((j+1)%n)*m+h, ((j+1)%n)*m+(h+1)%m,j*m+(h+1)%m))
        parts.append(mesh("Water fold", verts, faces, mats[[2,0,1,0][k]], True))
    for obj in parts:
        obj.rotation_euler = (.13,tilt,phase)
        obj.scale *= scale
    ellipsoid("Clear water meniscus",(0,0,0),(1.025,1.025,1.025),water_shell())
    if state == "listening":
        ring = lathe("Listening ripple",[(1.12,-.014),(1.16,0),(1.13,.016),(1.12,-.014)],celadon)
        ring.rotation_euler = (.17,.2,0)
    render("orb-"+state)


def panel(name, outline, y, depth, mat, edge=.02):
    # Outline in the XZ plane, with a visible front and thickness toward +Y.
    verts = [(x,dy,z) for dy in (y,y+depth) for x,z in outline]
    n = len(outline)
    faces = [tuple(range(n)),tuple(reversed(range(n,2*n)))]
    faces.extend((j,j+n,(j+1)%n+n,(j+1)%n) for j in range(n))
    return bevel(mesh(name, verts, faces, mat), edge)


def group_new(name, before, loc, rotation=(0,0,0)):
    children = set(scene.objects)-before
    parent = bpy.data.objects.new(name, None)
    scene.collection.objects.link(parent)
    for child in children:
        if not child.parent:
            child.parent = parent
    parent.location = loc
    parent.rotation_euler = tuple(radians(v) for v in rotation)
    return parent


def disc(name, loc, radius, depth, mat):
    bpy.ops.mesh.primitive_cylinder_add(vertices=96, radius=radius, depth=depth, location=loc)
    return bevel(finish(bpy.context.object, mat, name, True), min(depth*.25,.035))


def journal():
    setup((.16,-.08,.90),span=3.58)
    before = set(scene.objects)
    box("Linen notebook", (0,0,.08), (1.65,1.85,.14), sky,.065)
    for i in range(3):
        box("Deckled paper", (0,-i*.006,.17+i*.044),(1.54,1.76,.06),cream if i==1 else pearl,.033)
    # A single embossed sound trace identifies the recording on the open leaf.
    for i,h in enumerate([.10,.18,.30,.19,.42,.53,.32,.39,.22,.14]):
        tube("Pressed waveform", [(-.32+i*.096,-.34-h/2,.308),(-.32+i*.096,-.34+h/2,.308)], sky,.022)
    for y in [-.59,-.2,.19,.58]:
        tube("Binding loop",[(-.77,y,.12),(-.88,y,.25),(-.78,y,.39),(-.62,y,.30)],ink,.035)
    group_new("Pocket sound journal",before,(.47,-.17,0),(0,0,5))
    before = set(scene.objects)
    disc("Ceramic foot",(0,0,.12),.56,.17,ocean)
    disc("Foot inset",(0,0,.22),.40,.07,sky)
    tube("Pedestal",[(0,0,.23),(0,0,.70)],ink,.103)
    tube("Microphone yoke",[(-.45,0,1.32),(-.44,0,.89),(-.30,0,.74),(0,0,.69),(.31,0,.74),(.44,0,.89),(.45,0,1.32)],sky,.078)
    body = lathe("Broadcast capsule",[(.001,.85),(.18,.88),(.30,.97),(.34,1.08),(.34,1.71),(.325,1.82),(.27,1.92),(.16,1.99),(.001,2.02)],celadon)
    for i in range(6):
        z = 1.31+i*.096
        radius = .341 if z<1.75 else .318
        tube("Grille recess",[(radius*sin(t),-radius*cos(t),z) for t in [-.99,-.57,0,.57,.99]],ink,.022)
    for x in [-.45,.45]:
        ellipsoid("Yoke pivot",(x,-.016,1.30),(.10,.105,.105),gold)
    ellipsoid("Gain dial",(0,-.325,1.10),(.071,.041,.071),cream)
    group_new("Studio microphone",before,(-.62,.13,.13),(0,-6,-6))
    render("object-voice-journal")


def leaf(name, loc, length, width, mat, angles):
    # Pleated leaf with central ridge, downturned tip and a separate fine midrib.
    verts, faces = [], []
    for i in range(25):
        u=i/24
        breadth=width*(max(.002,sin(pi*u))**.8)*(1+.17*sin(7*pi*u))
        for v in [-1,-.5,0,.5,1]:
            verts.append((breadth*v,u*length,length*(.30*sin(u*pi*.8)-.13*abs(v)*sin(pi*u))))
    for i in range(24):
        for j in range(4):
            a=i*5+j
            faces.append((a,a+1,a+6,a+5))
    before=set(scene.objects)
    blade=mesh(name,verts,faces,mat,True)
    thick=blade.modifiers.new("Succulent edge","SOLIDIFY")
    thick.thickness=.028
    bevel(blade,.013,3)
    tube("Midrib",[(0,u*length,length*.30*sin(u*pi*.8)+.008) for u in [.04,.25,.5,.75,.97]],celadon,.012)
    group_new(name,before,loc,angles)


def diet():
    setup((0,0,.82),span=3.08)
    lathe("Wheel-thrown porcelain bowl",[(.001,.10),(.43,.10),(.52,.14),(.55,.22),(.74,.30),(.93,.45),(1.07,.65),(1.16,.91),(1.19,1.03),(1.18,1.07),(1.13,1.075),(1.10,.98),(.99,.67),(.80,.45),(.48,.30),(.001,.30)],pearl)
    lathe("Celadon lip",[(1.178,1.008),(1.188,1.027),(1.185,1.045)],celadon)
    lathe("Foot ring",[(.46,.105),(.49,.10),(.51,.15)],sky)
    greens=[material("Sugar snap","86ac76"),material("Sage leaf","a8c885"),material("Sea kale","589b82")]
    ellipsoid("Salad bed",(0,0,.85),(1.04,1.02,.25),greens[0])
    for i in range(13):
        a=i*tau/13
        leaf("Tender leaf",(.56*cos(a),.56*sin(a),.91+(i%3)*.045),.64,.185,greens[i%3],(25+(i%4)*6,0,math.degrees(a)-90))
    before=set(scene.objects)
    ellipsoid("Soft-boiled egg white",(0,0,0),(.43,.34,.18),cream)
    ellipsoid("Golden yolk",(.03,-.02,.118),(.235,.22,.105),gold)
    group_new("Egg half",before,(.28,-.34,1.32),(33,12,-18))
    tomato=material("Coral tomato","d87859",.37)
    for x,y,z,r in [(-.44,-.34,1.19,.22),(-.48,.15,1.30,.17),(.52,.21,1.23,.18)]:
        ellipsoid("Cherry tomato",(x,y,z),(r,r*.98,r*.91),tomato)
        for j in range(4):
            a=j*pi/2
            tube("Calyx",[(x,y,z+r*.9),(x+.05*cos(a),y+.05*sin(a),z+r*.85),(x+.085*cos(a+.2),y+.085*sin(a+.2),z+r*.73)],greens[2],.012)
    # Two cucumber rounds with rind, pale flesh and inset seeds.
    for x,y,tilt in [(-.13,.39,47),(.16,.49,55)]:
        before=set(scene.objects)
        disc("Cucumber rind",(0,0,0),.29,.12,greens[2])
        disc("Cucumber flesh",(0,0,.063),.25,.014,greens[1])
        for j in range(5):
            a=j*tau/5
            seed=ellipsoid("Seed",(.12*cos(a),.12*sin(a),.078),(.041,.018,.009),cream)
            seed.rotation_euler.z=a
        group_new("Cucumber slice",before,(x,y,1.29),(tilt,10,3))
    render("object-health-diet")


def landscape(width,height,y,base,night=False):
    # An original low-relief miniature, made from overlapping cut ceramic contours.
    back=material("Twilight glaze","214269" if night else "8dc6cf")
    hills=[material("Far shore","385d83" if night else "75a9aa"),
           material("Reed shore","27718a" if night else "398a8f"),
           material("Inlet","204568" if night else "477c9a")]
    w,h=width/2,height
    box("Sky tile",(0,y+.022,base+h/2),(width,.082,height),back,.045)
    ellipsoid("Porcelain moon",(.40*w,y-.042,base+.72*h),(.125*h,.033,.125*h),cream if not night else celadon)
    for i in range(3):
        contour=[]
        for j in range(55):
            u=j/54
            z=(.49-.135*i)+.093*sin(u*6.7+i*1.8)+.045*cos(u*9.2-i*.62)
            contour.append((-w+u*width,base+h*z))
        panel("Folded horizon", [(-w,base),(w,base),*reversed(contour)],y-.064-i*.061,.055,hills[i],.013)
    if night:
        for u,v,r in [(.16,.78,.009),(.27,.66,.006),(.57,.83,.007),(.80,.59,.005),(.39,.87,.005),(.87,.83,.007)]:
            ellipsoid("Distant light",((2*u-1)*w,y-.04,base+h*v),(h*r,.016,h*r),pearl)
        for i in range(5):
            x=w*(.24+.10*sin(i*1.7))
            z=base+h*(.24-i*.032)
            spread=w*(.13-i*.017)
            tube("Moon reflection",[(x-spread,y-.28,z),(x,y-.28,z+.008),(x+spread,y-.28,z)],celadon,.012)


def album():
    setup((0,0,.98),span=3.58)
    before=set(scene.objects)
    box("Cloth album back",(0,.0,1),(1.69,.25,1.91),sky,.11)
    box("Page edges",(0,-.145,1),(1.61,.12,1.83),cream,.053)
    box("Cloth album front",(0,-.237,1),(1.69,.10,1.91),celadon,.065)
    box("Linen spine",(-.68,-.294,1),(.17,.045,1.88),ocean,.02)
    group_new("Bound volume",before,(-.40,.21,.14),(-9,-13,-8))
    before=set(scene.objects)
    box("Slip-in memory card",(0,0,.99),(1.65,.085,1.84),blush,.041)
    group_new("Memory card",before,(.30,-.01,.07),(-12,13,4))
    before=set(scene.objects)
    box("Instant photo mount",(0,0,.95),(1.72,.16,1.89),pearl,.075)
    landscape(1.45,1.28,-.12,.43)
    for i in range(3):
        x=-.13+i*.125
        ellipsoid("Inlaid timeline bead",(x,-.095,.20),(.032,.018,.032),[sky,celadon,gold][i])
    group_new("Framed photograph",before,(.22,-.34,0),(-11,7,-4))
    render("object-growth-album")


def envelope():
    setup((0,0,.98),span=3.18)
    before=set(scene.objects)
    outline=[(-1.20,.12),(1.20,.12),(1.20,1.38),(0,2.08),(-1.20,1.38)]
    panel("Unfolded lining",outline,.10,.12,sky,.06)
    card=box("Cotton letter",(-.04,0,1.13),(1.96,.09,1.43),cream,.052)
    card.rotation_euler.y=radians(-7)
    # A branch pressed on the paper conveys a keepsake without writing.
    tube("Pressed stem",[(-.17,-.062,1.13),(-.03,-.062,1.40),(.11,-.061,1.75)],ocean,.018)
    for x,z,side in [(-.065,1.32,-1),(-.013,1.41,1),(.02,1.49,-1),(.062,1.58,1),(.09,1.67,-1)]:
        bud=ellipsoid("Pressed leaf",(x+.072*side,-.07,z+.042),(.098,.018,.041),celadon)
        bud.rotation_euler.y=radians(-side*32)
    panel("Envelope pocket",[(-1.20,.10),(1.20,.10),(1.20,1.41),(0,.84),(-1.20,1.41)],-.14,.13,celadon,.055)
    panel("Folded gusset",[(-1.18,.12),(1.18,.12),(1.17,.18),(0,1.02),(-1.17,.18)],-.19,.045,sky,.03)
    seal=ellipsoid("Wax seal",(.04,-.218,.88),(.18,.045,.165),blush)
    tube("Seal imprint",[(-.032,-.26,.87),(.015,-.264,.83),(.108,-.26,.938)],cream,.016)
    group_new("Keepsake envelope",before,(0,0,-.04),(-10,-5,0))
    render("object-memory-envelope")


def vinyl():
    setup((0,0,0),(0,0,6),3.32,640)
    scene.camera.rotation_euler=(0,0,0)
    wax=material("Pressed midnight vinyl","182330",.34,.34,.21)
    bs=wax.node_tree.nodes.get("Principled BSDF")
    bs.inputs["Anisotropic"].default_value=.66
    # Tangent follows concentric grooves. Two broad reflection fans pass through
    # the track bands; their direction stays fixed relative to the printed disc.
    tangent=wax.node_tree.nodes.new("ShaderNodeTangent")
    tangent.direction_type="RADIAL"
    tangent.axis="Z"
    wax.node_tree.links.new(tangent.outputs[0],bs.inputs["Tangent"])
    profile=[(.53,-.028),(1.46,-.028),(1.496,-.015),(1.50,0),(1.493,.020),(1.478,.029)]
    for i in range(111):
        r=1.471-i*.00832
        cut=.0018 if i%19 not in (0,1) else .0004
        profile.extend([(r,.023),(r-.0038,.023-cut)])
    profile.extend([(.548,.024),(.540,.030),(.531,.03),(.53,.012),(.53,-.028)])
    lathe("LP with open label aperture",profile,wax,384)
    render("music-vinyl-disc")


def tonearm():
    setup((0,0,0),(0,0,6),3.55)
    scene.camera.rotation_euler=(0,0,0)
    nickel=material("Brushed nickel","9aabb6",.40,.56,.08)
    charcoal=material("Carbon cartridge","243748",.47,.18,.11)
    px,py=.65,.87
    for radius,depth,z,mat in [(.36,.15,.03,charcoal),(.298,.11,.15,nickel),(.25,.09,.24,ink)]:
        disc("Bearing housing",(px,py,z),radius,depth,mat)
    # Arm exits its bearing, sweeps into a narrow S and seats in the headshell.
    c=[(.79,1.27,.32),(.65,.87,.32),(.54,.36,.32),(.42,-.10,.31),
       (.27,-.41,.29),(-.04,-.64,.26),(-.41,-.79,.25)]
    tube("S-shaped pickup tube",c,nickel,.063)
    tube("Bearing barrel",[(.70,.99,.32),(.82,1.36,.32)],charcoal,.145)
    for t in [.0,.08,.16]:
        tube("Counterweight knurl",[(.76+t*.31,1.18+t,.32),(.77+t*.31,1.20+t,.32)],nickel,.148)
    ellipsoid("Pivot cap",(px,py,.40),(.114,.114,.061),nickel)
    before=set(scene.objects)
    box("Headshell",(0,0,.25),(.38,.58,.16),charcoal,.07)
    box("Cartridge insert",(0,-.09,.155),(.28,.40,.12),celadon,.04)
    tube("Cantilever",[(.03,-.25,.15),(.04,-.35,.083),(.045,-.40,.07)],gold,.021)
    tube("Finger lift",[(.15,.06,.26),(.30,.09,.33),(.39,.18,.43)],nickel,.031)
    for xy in [(-.093,.08),(.093,.08)]:
        disc("Mounting screw",(*xy,.34),.036,.017,nickel)
        box("Screw slot",(*xy,.35),(.044,.009,.006),charcoal,.002)
    group_new("Pickup",before,(-.52,-.84,0),(0,0,-63))
    render("music-tonearm")


def cover():
    setup((0,0,1.24),(0,-6,0),2.77)
    w,h=2.38,2.38
    landscape(w,h,0,.05,night=True)
    # Night miniature has subtly rounded silhouette and a shallow waterline.
    render("music-cover-neutral")


if __name__ == "__main__":
    names = ["orb-"+s for s in ("idle","listening","thinking","speaking","waiting","executing")]
    objects = {"object-voice-journal":journal,"object-health-diet":diet,
               "object-growth-album":album,"object-memory-envelope":envelope,
               "music-vinyl-disc":vinyl,"music-tonearm":tonearm,"music-cover-neutral":cover}
    selected = sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else names+list(objects)
    for asset in selected:
        if asset in names:
            orb(asset[4:])
        else:
            objects[asset]()
