# prop_track 用 output/<片>/flowhmr_latest.npz 的 local_joints_positions（不含 trans）擬合相機；躍起段也要加回高度，弓線才對得上畫面。
import numpy as np
n='Fh_Inahime_R32CritB';p=f'third_party/flowhmr/output/{n}/flowhmr_latest.npz'
z=dict(np.load(p,allow_pickle=True));assert 'om_jump_lift' not in z,'already'
lift=np.load(f'target/flowhmr/motions/{n}.npz')['om_jump_lift']
J=z['local_joints_positions'].copy();J[:,:,1]+=lift[:,None];z['local_joints_positions']=J;z['om_jump_lift']=lift
np.savez(p,**z);print('ok',J.shape)
