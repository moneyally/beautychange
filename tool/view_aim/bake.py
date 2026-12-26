# 자른 눈(eye.tflite) 뒤에 가르친 머리를 붙여 한 덩어리로 굽는다: 224x224 RGB(0~1) → 가운데가 어긋난 (가로, 세로)
from ai_edge_litert import schema_py_generated as s
import flatbuffers,sys,torch,numpy as np
from aim import Aim
src,pt,dst=sys.argv[1:]
w={k:v.numpy() for k,v in torch.load(pt).items()}
m=s.ModelT.InitFromObj(s.Model.GetRootAsModel(open(src,'rb').read(),0)); g=m.subgraphs[0]
def buf(a):
    b=s.BufferT(); b.data=np.frombuffer(a.astype('<f4').tobytes(),'u1'); m.buffers.append(b); return len(m.buffers)-1
def ten(shape,b=0,name=''):
    t=s.TensorT(); t.shape=list(shape); t.type=s.TensorType.FLOAT32; t.buffer=b; t.name=name.encode(); g.tensors.append(t); return len(g.tensors)-1
def con(a,n): return ten(a.shape,buf(a),n)
def code(c,v=1):
    for i,o in enumerate(m.operatorCodes):
        if max(o.builtinCode,o.deprecatedBuiltinCode)==c: return i
    o=s.OperatorCodeT(); o.builtinCode=c; o.deprecatedBuiltinCode=min(c,127); o.version=v; m.operatorCodes.append(o); return len(m.operatorCodes)-1
def op(c,i,out,kind,opt):
    o=s.OperatorT(); o.opcodeIndex=code(c); o.inputs=i; o.outputs=[out]; o.builtinOptionsType=kind; o.builtinOptions=opt; g.operators.append(o); return out
RELU=s.ActivationFunctionType.RELU
def conv(x,k,b,st,shape,n):
    o=s.Conv2DOptionsT(); o.padding=s.Padding.VALID; o.strideW=o.strideH=st; o.dilationWFactor=o.dilationHFactor=1; o.fusedActivationFunction=RELU
    return op(s.BuiltinOperator.CONV_2D,[x,con(k.transpose(0,2,3,1),n+'/w'),con(b,n+'/b')],ten(shape,name=n),s.BuiltinOptions.Conv2DOptions,o)
def fc(x,k,b,act,n):
    o=s.FullyConnectedOptionsT(); o.fusedActivationFunction=act
    return op(s.BuiltinOperator.FULLY_CONNECTED,[x,con(k,n+'/w'),con(b,n+'/b')],ten([1,k.shape[0]],name=n),s.BuiltinOptions.FullyConnectedOptions,o)
A,B=g.outputs
a=conv(A,w['a.weight'],w['a.bias'],1,[1,7,7,64],'mean'); b=conv(B,w['b.weight'],w['b.bias'],2,[1,7,7,16],'edge')
o=s.ConcatenationOptionsT(); o.axis=3; o.fusedActivationFunction=0
c=op(s.BuiltinOperator.CONCATENATION,[a,b],ten([1,7,7,80],name='both'),s.BuiltinOptions.ConcatenationOptions,o)
# 가르칠 때는 결-세로-가로 차례, 여기서는 세로-가로-결 차례
f=w['f.weight'].reshape(-1,80,7,7).transpose(0,2,3,1).reshape(-1,3920)
d=fc(c,f,w['f.bias'],RELU,'place'); g.outputs=[fc(d,w['o.weight'][:2],w['o.bias'][:2],0,'aim')]
bb=flatbuffers.Builder(1024); bb.Finish(m.Pack(bb),b'TFL3'); open(dst,'wb').write(bytes(bb.Output()))
# 가르친 것과 같은 답을 내는지
from ai_edge_litert.interpreter import Interpreter
import aim,time
from PIL import Image
import glob
net=Aim(); net.load_state_dict(torch.load(pt)); net.eval()
it=Interpreter(dst,num_threads=2); it.allocate_tensors(); worst=0
for p in sorted(glob.glob('img/*'))[:20]:
    im=Image.open(p).convert('RGB'); x=aim.px(im,(0,0,*im.size)); q,r=aim.eye([x])
    with torch.no_grad(): t=net(torch.from_numpy(q).float().permute(0,3,1,2),torch.from_numpy(r).float().permute(0,3,1,2)).numpy()[0][:2]
    it.set_tensor(it.get_input_details()[0]['index'],x[None]); t0=time.time(); it.invoke(); u=it.get_tensor(it.get_output_details()[0]['index'])[0]; worst=max(worst,float(np.abs(t-u).max()))
print('차이',worst,'한 번',time.time()-t0)
