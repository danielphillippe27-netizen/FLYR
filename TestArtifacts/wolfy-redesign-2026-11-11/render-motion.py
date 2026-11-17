import bpy
from pathlib import Path
root=Path('/Volumes/Samsung SSD/WolfGrid/WolfGrid-IOS')
for stage in ['pup','legend']:
 bpy.ops.wm.open_mainfile(filepath=str(root/f'art/wolfy-v2/character/{stage}/{stage}.blend'))
 scene=bpy.context.scene;scene.cycles.samples=8;scene.render.resolution_x=480;scene.render.resolution_y=480
 scene.render.film_transparent=False;scene.world.color=(.035,.035,.035)
 rig=bpy.data.objects['Wolfy'];rig.animation_data.action=bpy.data.actions['idle']
 output=root/f'TestArtifacts/wolfy-redesign-2026-11-11/{stage}-frames';output.mkdir(exist_ok=True)
 for i,frame in enumerate(range(0,288,4)):
  scene.frame_set(frame);scene.render.filepath=str(output/f'{i:03}.png');bpy.ops.render.render(write_still=True)
