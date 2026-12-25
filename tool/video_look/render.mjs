import { createRequire } from 'module';
import fs from 'fs';
const { chromium } = createRequire(import.meta.url)('playwright');
// 안드로이드에 실리는 동영상 셰이더(GLES 1.00)를 WebGL 로 그대로 돌린다. 쓰는 법은 apps/mobile/test_shots/video_look_test.dart.
const dir = process.argv[2];
const frag = fs.readFileSync(new URL('../../packages/beauty_engine/android/src/main/assets/beauty_engine/video_look.frag', import.meta.url), 'utf8');
const vert = `attribute vec4 a; varying highp vec2 vPos; void main(){ gl_Position=a; vPos=vec2(a.x*0.5+0.5, 0.5-a.y*0.5); }`;
const b = await chromium.launch({ args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
const p = await b.newPage(); p.on('console', m => /오류/.test(m.text()) && console.log(m.text()));
const frame = fs.readFileSync(dir + '/frame.png').toString('base64');
for (const f of fs.readdirSync(dir).filter(f => f.endsWith('.json'))) {
  const job = JSON.parse(fs.readFileSync(dir + '/' + f));
  const out = await p.evaluate(async ({ job, frame, frag, vert }) => {
    const c = document.createElement('canvas'); c.width = job.w; c.height = job.h;
    const gl = c.getContext('webgl', { preserveDrawingBuffer: true, premultipliedAlpha: false });
    const sh = (t, s) => { const x = gl.createShader(t); gl.shaderSource(x, s); gl.compileShader(x); if (!gl.getShaderParameter(x, gl.COMPILE_STATUS)) console.log('셰이더 오류', gl.getShaderInfoLog(x)); return x; };
    const pr = gl.createProgram(); gl.attachShader(pr, sh(gl.VERTEX_SHADER, vert)); gl.attachShader(pr, sh(gl.FRAGMENT_SHADER, frag)); gl.linkProgram(pr); gl.useProgram(pr);
    if (!gl.getProgramParameter(pr, gl.LINK_STATUS)) console.log('묶기 오류', gl.getProgramInfoLog(pr));
    gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1,-1,0,1, 1,-1,0,1, -1,1,0,1, 1,1,0,1]), gl.STATIC_DRAW);
    gl.enableVertexAttribArray(0); gl.bindAttribLocation(pr, 0, 'a'); gl.linkProgram(pr); gl.useProgram(pr); gl.vertexAttribPointer(0, 4, gl.FLOAT, false, 0, 0);
    let unit = 0;
    const tex = (name, up) => { const t = gl.createTexture(); gl.activeTexture(gl.TEXTURE0 + unit); gl.bindTexture(gl.TEXTURE_2D, t);
      for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR],[gl.TEXTURE_MAG_FILTER, gl.LINEAR],[gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE],[gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
      up(); gl.uniform1i(gl.getUniformLocation(pr, name), unit++); };
    const raw = d => () => gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, d.w, d.h, 0, gl.RGBA, gl.UNSIGNED_BYTE, Uint8Array.from(atob(d.d), x => x.charCodeAt(0)));
    const im = new Image(); im.src = 'data:image/png;base64,' + frame; await im.decode();
    // 안드로이드 GL 그림처럼 위아래를 뒤집어 올린다.
    tex('uImage', () => { gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true); gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL, gl.NONE); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, im); gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false); });
    tex('uLutLeft', raw(job.lut)); tex('uDodge', raw(job.dodge)); tex('uTone', raw(job.tone)); tex('uStamp', raw(job.stamp)); tex('uGrainGray', raw(job.gray)); tex('uGrainColor', raw(job.color));
    tex('uOver', raw({ w: 2, h: 1, d: btoa(String.fromCharCode(0,0,0,255,255,255,255,255)) }));
    const u = (n, a) => gl.uniform4fv(gl.getUniformLocation(pr, n), a), [l, t, w, h] = job.crop;
    u('uMain', [job.w*job.inner[2], job.h*job.inner[3], ...job.main]); u('uInner', job.inner); u('uFrom', [l, 1 - t, w, 0]); u('uDown', [0, -h, 0, 0]);
    u('uLeft', job.left); u('uSkin', job.skin); u('uFx', job.fx); u('uGrain', job.grain);
    u('uPair', [1 / job.tone.w, 1 / job.stamp.w, 0.5, 0]);
    gl.viewport(0, 0, job.w, job.h); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    return c.toDataURL('image/png').split(',')[1];
  }, { job, frame, frag, vert });
  fs.writeFileSync(`${dir}/${f.replace('.json', '')}_gl.png`, Buffer.from(out, 'base64'));
}
await b.close();
