# B 12-16 佐佐木攻擊驗收表：python -I accept.py <片短名>:<first>:<start>:<impact>:<contact>:<end>[:融入格數]（秒，片段時間；first＝bake --first）
# 3D 刀向：命中仰角、刀尖相對肩高（cm）、命中後最低點時間、命中後刀尖回升角、播放段掃過角（3D／畫面）、骨盆下沉、腳、轉腰、前搖倍率。
import json,sys,math,numpy as np
for a in sys.argv[1:]:
    p=a.split(':'); c,first=p[0],int(p[1]); S,I,C,E=(round(float(x)*30) for x in p[2:6]); bl=int(p[6]) if len(p)>6 else 0
    R=json.load(open(f'target/flowhmr/prop/Fh_SasakiKojiro_{c}.json'))['rows']; z=np.load(f'target/flowhmr/motions/Fh_SasakiKojiro_{c}.npz'); J=z['local_joints_positions']+z['trans'][:,None,:]
    f=np.arange(first+S,first+E+1); h=np.array([R[i]['heading'] for i in f],float); h/=np.linalg.norm(h,axis=1)[:,None]; J=J[f]; k=C-S
    H=np.median(J[:,15,1]-np.minimum(J[:,10,1],J[:,11,1]))/.87
    el=np.degrees(np.arcsin(h[:,1].clip(-1,1))); w=np.array([R[i]['world'] for i in f],float); w/=np.linalg.norm(w,axis=1)[:,None]; d=np.degrees(np.arccos((w[1:]*w[:-1]).sum(1).clip(-1,1)))
    im=np.array([R[i]['img_deg'] for i in f]); d2=np.abs((np.diff(im)+180)%360-180)
    s=max(0,bl-S); tip=(J[:,20,1]+J[:,21,1])/2+h[:,1]*.8*H; sh=(J[:,16,1]+J[:,17,1])/2
    low=k+int(el[k:].argmin()); rise=max([0]+[el[j]-el[k:j+1].min() for j in range(k,len(el))])
    hv=J[:,2]-J[:,1]; yaw=np.degrees(np.unwrap(np.arctan2(hv[:,0],hv[:,2])))
    feet=max(np.linalg.norm(J[:,q][:,[0,2]]-J[0,q][[0,2]],axis=1).max() for q in (10,11))*100
    print(f"{c:8s} 前搖{(I-S)/10:.2f}x 命中仰角{el[k]:.0f}° 方向{np.round(h[k],2).tolist()} 刀尖-肩{(tip[k]-sh[k])*100:.0f}cm 最低點+{(low-k)/30:.2f}s({el[low]:.0f}°) 命中後回升{rise:.0f}° 掃過3D{d[s:k].sum():.0f}° 畫面{d2[s:k].sum():.0f}° 最後4格{d[k-4:k].sum():.0f}° 下沉{(J[0,0,1]-J[:,0,1].min())*100:.0f}cm 腳{feet:.0f}cm 轉腰{yaw.max()-yaw.min():.0f}° 頂點仰角{el[s:k].max():.0f}° 最低起點{el[s]:.0f}°")
