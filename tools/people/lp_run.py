"""Drives LivePortrait by numbers: no driving video, no real person's motion."""
import sys, types, time, os
import numpy as np, cv2, torch, yaml
R=os.path.join(os.path.dirname(os.path.abspath(__file__)),'lpcode','LivePortrait-main')
sys.path.insert(0,R)
from src.modules.spade_generator import SPADEDecoder
from src.modules.warping_network import WarpingNetwork
from src.modules.motion_extractor import MotionExtractor
from src.modules.appearance_feature_extractor import AppearanceFeatureExtractor
from src.utils.camera import headpose_pred_to_degree, get_rotation_matrix
torch.set_num_threads(4)
W=os.path.join(os.path.dirname(os.path.abspath(__file__)),'lp')
cfg=yaml.safe_load(open(os.path.join(R,'src/config/models.yaml')))['model_params']
def load(c,p,f):
    m=c(**cfg[p]); m.load_state_dict(torch.load(os.path.join(W,f+'.pth'),map_location='cpu',weights_only=True)); return m.eval()
class LP:
    def __init__(s):
        s.F=load(AppearanceFeatureExtractor,'appearance_feature_extractor_params','appearance_feature_extractor')
        s.M=load(MotionExtractor,'motion_extractor_params','motion_extractor')
        s.W=load(WarpingNetwork,'warping_module_params','warping_module')
        s.G=load(SPADEDecoder,'spade_generator_params','spade_generator')
    @torch.no_grad()
    def source(s,bgr):
        x=cv2.resize(bgr,(256,256),interpolation=cv2.INTER_AREA)[...,::-1].astype(np.float32)/255
        x=torch.from_numpy(x.copy()).permute(2,0,1)[None]
        s.f=s.F(x); k=s.M(x)
        s.kp=k['kp'].reshape(1,-1,3); s.exp=k['exp'].reshape(1,-1,3); s.scale=k['scale']; s.t=k['t'].clone(); s.t[:,2]=0
        s.pose=[headpose_pred_to_degree(k[n])[:,None] for n in('pitch','yaw','roll')]
        s.xs=s.scale[...,None]*(s.kp@get_rotation_matrix(*s.pose)+s.exp)+s.t[:,None]
        return [round(p.item(),1) for p in s.pose]
    @torch.no_grad()
    def frame(s,pitch=0,yaw=0,roll=0,smile=0,brow=0,wink=0,wink2=None,a=0,e=0,o=0,u=0,gx=0,gy=0,frown=0):
        d=s.exp.clone(); D=d[0]
        wink2=wink if wink2 is None else wink2
        # mirrored closing of both lids
        D[11,1]+=wink*.001; D[13,1]-=wink*.0003; D[15,1]+=wink2*.001; D[16,1]-=wink2*.0003
        D[20,1]-=smile*.01; D[14,1]-=smile*.02; D[17,1]+=smile*.0065; D[17,2]+=smile*.003
        D[13,1]-=smile*.00275; D[16,1]-=smile*.00275; D[3,1]-=smile*.0035; D[7,1]-=smile*.0035
        if brow>0: D[1,1]+=brow*.001; D[2,1]-=brow*.001
        else: D[1,0]-=brow*.001; D[2,0]+=brow*.001; D[1,1]+=brow*.0003; D[2,1]-=brow*.0003
        # mouth: a = jaw drop, e = wide, u = narrow and forward
        D[19,1]+=a*.001; D[19,2]+=a*.0001; D[17,1]-=a*.0001
        D[14,1]+=u*.001; D[3,1]-=u*.0005; D[7,1]-=u*.0005; D[17,2]-=u*.0005
        D[20,2]-=e*.001; D[20,1]-=e*.001; D[14,1]-=e*.001
        D[11,0]+=gx*(.0007 if gx>0 else .001); D[15,0]+=gx*(.001 if gx>0 else .0007)
        b=-gy/2; D[11,1]-=(gy+b)*.001; D[15,1]-=(gy+b)*.001; D[13,1]+=b*.0003; D[16,1]+=b*.0003
        p=[s.pose[0]+pitch,s.pose[1]+yaw,s.pose[2]+roll]
        xd=s.scale[...,None]*(s.kp@get_rotation_matrix(*p)+d)+s.t[:,None]
        out=s.G(feature=s.W(s.f,kp_source=s.xs,kp_driving=xd)['out'])[0]
        return (out.permute(1,2,0).clamp(0,1).numpy()[...,::-1]*255).round().astype(np.uint8)
def sheet(frames,labels,cols,size=256):
    c=[]
    for f,l in zip(frames,labels):
        f=cv2.resize(f,(size,size),interpolation=cv2.INTER_AREA).copy(); cv2.putText(f,l,(4,16),0,.45,(0,255,255),1,cv2.LINE_AA); c.append(f)
    while len(c)%cols: c.append(np.zeros_like(c[0]))
    return np.vstack([np.hstack(c[i:i+cols]) for i in range(0,len(c),cols)])
