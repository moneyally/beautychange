# 모델을 끝의 두 층(가까이 본 결 14x14, 넓게 본 뜻 7x7)에서 자른다
from ai_edge_litert import schema_py_generated as s
import flatbuffers,sys
b=open('emb.tflite','rb').read(); m=s.ModelT.InitFromObj(s.Model.GetRootAsModel(b,0)); g=m.subgraphs[0]
need=set([216,182]); ops=[]
for o in reversed(g.operators):
    if any(int(x) in need for x in o.outputs): ops.append(o); need|={int(i) for i in o.inputs if i>=0}
g.operators=ops[::-1]; g.outputs=[216,182]
used=sorted(need|{int(x) for o in g.operators for x in o.outputs}); re={t:i for i,t in enumerate(used)}
g.tensors=[g.tensors[t] for t in used]
for o in g.operators: o.inputs=[re[int(i)] if i>=0 else -1 for i in o.inputs]; o.outputs=[re[int(i)] for i in o.outputs]
g.inputs=[re[int(i)] for i in g.inputs]; g.outputs=[re[int(i)] for i in g.outputs]
m.signatureDefs=[]; m.metadata=[]
keep=[0]; new={0:0}
for t in g.tensors:
    if t.buffer not in new: new[t.buffer]=len(keep); keep.append(t.buffer)
    t.buffer=new[t.buffer]
m.buffers=[m.buffers[i] for i in keep]; m.metadataBuffer=None
f=flatbuffers.Builder(1024); f.Finish(m.Pack(f),b'TFL3'); open('eye.tflite','wb').write(bytes(f.Output()))
