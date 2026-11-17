import bpy, json, hashlib
import numpy as np
from pathlib import Path
root=Path('/Volumes/Samsung SSD/WolfGrid/WolfGrid-IOS')
resources=root/'WolfGrid/Resources/Wolfy'
manifest=json.loads((resources/'wolfy_manifest.json').read_text())
for stage in ['pup','young','street','alpha','legend']:
 folder=root/'art/wolfy-v2/character'/stage
 m=json.loads((folder/f'{stage}-manifest.json').read_text())
 data=np.fromfile(folder/m['mesh'],dtype='<f4',count=m['vertices']*16).reshape(-1,16)
 for clip in ['idle','celebrate']:
  info=m['clips'][clip]
  poses=np.fromfile(folder/info['file'],dtype='<f4').reshape(info['frames'],len(m['bones']),4,4).transpose(0,1,3,2)
  for pose in poses:
   points=np.einsum('nij,nj->ni',pose[data[:,12].astype(int)],data[:,:4])*(1-data[:,14,None])+np.einsum('nij,nj->ni',pose[data[:,13].astype(int)],data[:,:4])*data[:,14,None]
   assert np.isfinite(points).all() and np.abs(points[:,:3]).max()<6 and points[:,2].min()>-.011
  name=f'wolfy_stage_{stage}'+('_celebrate' if clip=='celebrate' else '')+'.usdz'
  raw=(resources/name).read_bytes();assert manifest['files'][name]=={'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}
 bpy.ops.wm.open_mainfile(filepath=str(folder/f'{stage}.blend'))
 rig=bpy.data.objects['Wolfy'];rig.animation_data.action=bpy.data.actions['idle']
 bpy.context.scene.frame_set(0);first=np.array([np.array(b.matrix) for b in rig.pose.bones])
 bpy.context.scene.frame_set(288);last=np.array([np.array(b.matrix) for b in rig.pose.bones])
 assert np.max(np.abs(first-last))<.0001, (stage,'loop seam')
 print('PASS',stage,'idle/reaction skinning, ground contact, loop seam, asset hashes',flush=True)
