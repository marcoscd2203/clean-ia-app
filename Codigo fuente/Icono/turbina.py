# Dibuja con Blender los ventiladores de la página Rendimiento, en grises: la app les pone el color. Después, hoja.py los achica y los junta.
#   blender -b -P turbina.py -- <carpeta de salida> [lado] [cuadros]
# Tiene nueve aspas iguales: girar 40 grados la deja como estaba, y los cuadros se repiten sin corte.
import bpy, sys, math
from mathutils import Vector

args = sys.argv[sys.argv.index('--') + 1:]
out, side, frames = args[0], int(args[1]) if len(args) > 1 else 512, int(args[2]) if len(args) > 2 else 24
BLADES = 9
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

def metal(name, tone, rough, metallic=1.0, glow=0.0):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (tone, tone, tone, 1); b.inputs['Roughness'].default_value = rough; b.inputs['Metallic'].default_value = metallic
    if glow:
        b.inputs['Emission Color'].default_value = (1, 1, 1, 1); b.inputs['Emission Strength'].default_value = glow
    return m

blade_metal, hub_metal, light = metal('aspa', .62, .3), metal('centro', .3, .25), metal('luz', 1, .4, 0, 5)
pivot = bpy.data.objects.new('eje', None); scene.collection.objects.link(pivot)

# Un aspa curva y torcida: más parada cerca del centro, más acostada en la punta.
def blade(index):
    rows, across = 60, 9; points, faces = [], []
    for i in range(rows + 1):
        t = i / rows; r = .27 + .70 * t
        sweep = -.62 * t ** 1.35; chord = .15 + .20 * math.sin(math.pi * min(1, .18 + t * .72)); pitch = math.radians(56 - 30 * t)
        if t > .9: chord *= 1 - .45 * ((t - .9) / .1) ** 2
        for j in range(across + 1):
            u = j / across - .5; camber = .05 * (1 - (2 * u) ** 2)
            along, high = u * chord * 2 * math.cos(pitch) * .62, -u * chord * 2 * math.sin(pitch) * .55 + camber
            a = sweep + along / r
            points.append((r * math.cos(a), r * math.sin(a), high))
    for i in range(rows):
        for j in range(across):
            p = i * (across + 1) + j; faces.append((p, p + 1, p + across + 2, p + across + 1))
    mesh = bpy.data.meshes.new('aspa'); mesh.from_pydata(points, [], faces); mesh.materials.append(blade_metal)
    for face in mesh.polygons: face.use_smooth = True
    o = bpy.data.objects.new('aspa', mesh); scene.collection.objects.link(o); o.parent = pivot; o.rotation_euler.z = 2 * math.pi * index / BLADES
    s = o.modifiers.new('grosor', 'SOLIDIFY'); s.thickness = .022; s.offset = 0
    b = o.modifiers.new('borde', 'BEVEL'); b.width = .006; b.segments = 2

for i in range(BLADES): blade(i)

def smooth(o, material):
    o.data.materials.append(material)
    for face in o.data.polygons: face.use_smooth = True

bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=32, radius=.27); hub = bpy.context.object; hub.scale = (1, 1, .85); smooth(hub, hub_metal)
bpy.ops.mesh.primitive_torus_add(major_radius=.285, minor_radius=.02, major_segments=96, minor_segments=16, location=(0, 0, .24)); smooth(bpy.context.object, light)
bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, radius=.07, location=(0, 0, .3)); smooth(bpy.context.object, light)

def lamp(where, power, size):
    data = bpy.data.lights.new('luz', 'AREA'); data.energy = power; data.size = size
    o = bpy.data.objects.new('luz', data); o.location = where; scene.collection.objects.link(o)
    o.rotation_euler = (-Vector(where)).to_track_quat('-Z', 'Y').to_euler()
lamp((-2.2, 2.4, 3), 190, 1.6); lamp((2.8, -1.6, 2.2), 70, 1.2); lamp((0, -3, 1), 45, 2.5)
world = bpy.data.worlds.new('mundo'); scene.world = world; world.use_nodes = True
world.node_tree.nodes['Background'].inputs[0].default_value = (.35, .35, .35, 1); world.node_tree.nodes['Background'].inputs[1].default_value = .9

cam = bpy.data.cameras.new('camara'); cam.type = 'ORTHO'; cam.ortho_scale = 2.06
eye = bpy.data.objects.new('camara', cam); eye.location = (0, 0, 5); scene.collection.objects.link(eye); scene.camera = eye

scene.render.engine = 'CYCLES'; scene.cycles.samples = 128
# Sin quitar el ruido cuadro por cuadro ni reflejos sueltos: cada cuadro quedaba con puntos blancos distintos y al girar titilaban.
scene.cycles.use_denoising = False; scene.cycles.sample_clamp_indirect = 1; scene.cycles.sample_clamp_direct = 4; scene.cycles.caustics_reflective = scene.cycles.caustics_refractive = False; scene.cycles.seed = 7
scene.render.film_transparent = True; scene.render.resolution_x = scene.render.resolution_y = side; scene.render.resolution_percentage = 100
scene.view_settings.view_transform = 'Standard'
scene.render.image_settings.file_format = 'PNG'; scene.render.image_settings.color_mode = 'RGBA'
for f in range(int(args[3]) if len(args) > 3 else 0, int(args[4]) if len(args) > 4 else frames):
    pivot.rotation_euler.z = -2 * math.pi / BLADES * f / frames
    scene.render.filepath = '%s/t%02d.png' % (out, f); bpy.ops.render.render(write_still=True)
