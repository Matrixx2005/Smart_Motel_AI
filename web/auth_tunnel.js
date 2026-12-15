(() => {
  const FRAG = `#version 300 es
precision highp float;
uniform vec2 uRes;
uniform float uTime;
uniform vec2 uMouse;
uniform float uHover;
uniform vec3 uBg;
uniform vec3 uBase;
uniform vec3 uAccent;
uniform float uScale;
uniform vec3 uPal[6];
uniform vec3 uLm[4];
uniform vec3 uWall;
uniform vec3 uEdge;
uniform vec4 uCam;
uniform vec2 uVp;
uniform vec4 uLook;
uniform vec4 uFog;
uniform vec4 uMisc;
uniform vec4 uFx;
uniform vec3 uSeed;
out vec4 outColor;

// Landmarks: wall (0 right, 1 left, 2 ceiling, 3 floor), (lateral, depth) at t = 0, panes.
const float LM_WALL[4] = float[4](0.0, 3.0, 1.0, 3.0);
const vec2 LM_POS[4] = vec2[4](vec2(0.85, 7.0), vec2(0.03, 4.0), vec2(-0.1, 10.8), vec2(0.54, 5.8));
const vec2 LM_PANES[4] = vec2[4](vec2(1.0, 1.0), vec2(1.0, 3.0), vec2(2.0, 3.0), vec2(3.0, 3.0));

vec2 gLm[4];
float gHmax;
float gSeed;

float h3(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.x + p.y) * p.z);
}

vec3 palC(float k) {
    if (k < 0.5) return uBase;
    if (k < 1.5) return uAccent;
    return uPal[int(clamp(k - 2.0, 0.0, 5.0))];
}

float cellH(float wall, float ci, float jp) {
    for (int k = 0; k < 4; k++) {
        if (wall == LM_WALL[k] && ci == gLm[k].x && jp == gLm[k].y) return gHmax;
    }
    float h = h3(vec3(ci, jp, wall * 17.0 + gSeed));
    return gHmax * floor(h * 3.999) / 3.0;
}

// x: lit mask (mullions cut out), y: distance outside the panel in cell units
vec2 panel(vec2 q, vec2 lo, vec2 hi, vec2 panes, float soft) {
    vec2 c = (lo + hi) * 0.5;
    vec2 hs = (hi - lo) * 0.5;
    vec2 dq = abs(q - c) - hs;
    float outside = length(max(dq, 0.0));
    float inside = 1.0 - smoothstep(-soft, soft, max(dq.x, dq.y));
    vec2 g = (q - lo) / max(hi - lo, vec2(1e-3)) * panes;
    float lw = uMisc.y * 0.5;
    float m = 1.0;
    if (panes.x > 1.5) {
        float dl = abs(g.x - clamp(floor(g.x + 0.5), 1.0, panes.x - 1.0)) / panes.x;
        m *= smoothstep(lw, lw + soft, dl);
    }
    if (panes.y > 1.5) {
        float dl = abs(g.y - clamp(floor(g.y + 0.5), 1.0, panes.y - 1.0)) / panes.y;
        m *= smoothstep(lw, lw + soft, dl);
    }
    return vec2(inside * m, outside);
}

void main() {
    float hov = clamp(uHover, 0.0, 1.0) * uFx.w;
    vec2 vp = uVp + (uMouse - 0.5) * 0.08 * hov;
    float resY = max(uRes.y, 1.0);
    vec2 p = (gl_FragCoord.xy - vp * uRes) / resY;
    float f = max(uCam.z, 0.05);
    vec3 d = vec3(p / f, 1.0);
    float csl = 0.12 * max(uScale, 0.05);
    vec2 csv = vec2(csl, csl * max(uSeed.z, 0.2));
    float v = max(uCam.x, 0.01);
    float Nc = max(4.0, floor(v * uCam.y / csv.y + 0.5));
    float P = Nc * csv.y;
    float camZ = uTime * v;
    float camWrap = mod(camZ, P);
    float lap = floor(camZ / P);
    float Rx = 1.0;
    float Ry = max(uCam.w, 0.2);
    gHmax = clamp(uLook.z, 0.0, 0.6) * min(Rx, Ry);
    gSeed = uSeed.x;
    for (int k = 0; k < 4; k++) {
        vec2 c = floor(LM_POS[k] / csv);
        gLm[k] = vec2(c.x, mod(c.y, Nc));
    }

    // which wall
    float tx = Rx / max(abs(d.x), 1e-4);
    float ty = Ry / max(abs(d.y), 1e-4);
    float wall;
    float R;
    float a;
    float b;
    if (tx < ty) { wall = d.x > 0.0 ? 0.0 : 1.0; R = Rx; a = abs(d.x); b = d.y; }
    else { wall = d.y > 0.0 ? 2.0 : 3.0; R = Ry; a = abs(d.y); b = d.x; }
    a = max(a, 1e-4);

    // DDA through the relief layer
    float t0 = max((R - gHmax) / a, 0.05);
    float t1 = R / a;
    float sx = b >= 0.0 ? 1.0 : -1.0;
    float bx = max(abs(b), 1e-5);
    vec2 pos = vec2(b * t0, camWrap + t0);
    vec2 cell = floor(pos / csv);
    vec2 tDelta = vec2(csv.x / bx, csv.y);
    vec2 tMax = vec2(t0 + ((cell.x + (sx > 0.0 ? 1.0 : 0.0)) * csv.x - pos.x) / (sx * bx), t0 + (cell.y + 1.0) * csv.y - pos.y);
    float t = t0;
    float face = 0.0;
    float hitT = t1;
    float hitFace = 0.0;
    float hitH = 0.0;
    vec2 hitCell = floor(vec2(b * t1, camWrap + t1) / csv);
    for (int s = 0; s < 40; s++) {
        float H = cellH(wall, cell.x, mod(cell.y, Nc));
        if (s > 0 && R - a * t <= H) { hitT = t; hitFace = face; hitCell = cell; hitH = H; break; }
        float tTop = (R - H) / a;
        if (tTop <= min(tMax.x, tMax.y)) { hitT = max(tTop, t); hitFace = 0.0; hitCell = cell; hitH = H; break; }
        if (tMax.x < tMax.y) { cell.x += sx; t = tMax.x; tMax.x += tDelta.x; face = 1.0; }
        else { cell.y += 1.0; t = tMax.y; tMax.y += tDelta.y; face = 2.0; }
    }

    // surface coordinates
    float jp = mod(hitCell.y, Nc);
    float jg = lap * Nc + hitCell.y;
    vec2 hp = vec2(b * hitT, camWrap + hitT);
    float soft = clamp(hitT * max(1.0, hitT / R) / (resY * f * csv.x), 0.003, 0.4);
    vec2 lc = clamp(hp / csv - hitCell, 0.0, 1.0);
    float hv = hitH > 1e-4 ? clamp((R - a * hitT) / hitH, 0.0, 1.0) : 0.0;
    vec2 q = hitFace < 0.5 ? lc : (hitFace < 1.5 ? vec2(lc.y, hv) : vec2(lc.x, hv));

    float base3 = wall * 7.0 + gSeed;
    float r1 = h3(vec3(hitCell.x, jp, base3 + 0.5 + hitFace * 31.0));
    float r2 = h3(vec3(hitCell.x, jp, base3 + 1.5));
    float r3 = h3(vec3(hitCell.x, jp, base3 + 2.5 + hitFace * 13.0));
    float r4 = h3(vec3(hitCell.x, jp, base3 + 3.5 + hitFace * 13.0));
    float sl = floor(jg / max(uMisc.x, 1.0));
    float s1 = h3(vec3(sl, 3.0, gSeed + 9.0));
    float s2 = h3(vec3(sl, 7.0, gSeed + 9.0));
    float s3 = h3(vec3(sl, 11.0, gSeed + 9.0));
    float k1 = floor(s1 * 7.999);
    float k2 = mod(k1 + 1.0 + floor(s2 * 6.999), 8.0);
    float k3 = floor(s3 * 7.999);
    vec3 cA = palC(k1);
    vec3 cB = palC(k2);
    vec3 c = r2 < 0.47 ? cA : (r2 < 0.9 ? cB : palC(k3));
    float bright = (0.4 + 0.8 * fract(r1 * 91.7)) * uLook.w;

    float fade = pow(clamp((uFog.y - hitT) / max(uFog.y - uFog.x, 1e-3), 0.0, 1.0), 1.6);
    float shadeF = hitFace < 0.5 ? 1.0 : (hitFace < 1.5 ? 0.55 : 0.8);
    float edgeD = min(min(q.x, 1.0 - q.x), min(q.y, 1.0 - q.y));
    vec3 col = (uWall * uFog.z + uEdge * uFog.w * (1.0 - smoothstep(0.0, 0.04 + soft, edgeD))) * shadeF * exp(-hitT * 0.55);

    vec3 emis = vec3(0.0);
    float glowW = 0.02 + 0.16 * uLook.y;
    float glowA = 1.2 * uLook.y;
    float lm = -1.0;
    for (int k = 0; k < 4; k++) {
        if (lm < 0.0 && wall == LM_WALL[k] && hitCell.x == gLm[k].x) {
            float dj = mod(jp - gLm[k].y, Nc);
            if (dj < 0.5) lm = float(k);
            else if (dj < 12.5 && mod(dj, 2.0) < 0.5) lm = float(k) + 10.0;
        }
    }
    if (lm >= 0.0) {
        if (hitFace < 0.5) {
            int k = int(mod(lm, 10.0) + 0.5);
            bool chain = lm > 9.5;
            vec3 lcCol = uLm[k];
            vec2 pr = chain ? panel(q, vec2(0.3), vec2(0.7), vec2(1.0), soft) : panel(q, vec2(0.08), vec2(0.92), LM_PANES[k], soft);
            float lb = (chain ? 0.85 : 1.3) * uLook.w;
            vec3 core = mix(lcCol, vec3(1.0), uMisc.w * 0.5);
            emis += core * lb * pr.x + lcCol * lb * glowA * 1.4 * exp(-pr.y / glowW) * (1.0 - pr.x);
        }
    } else {
        float chance = uLook.x * (hitFace < 0.5 ? 1.0 : (hitFace < 1.5 ? 0.35 : 0.6));
        vec3 tone = mix(c, vec3(1.0), uMisc.w * smoothstep(0.9, 1.5, bright));
        if (r1 < chance) {
            vec2 lo = vec2(0.06 + 0.24 * r3, 0.06 + 0.24 * fract(r3 * 7.13));
            vec2 hi = vec2(0.94 - 0.24 * r4, 0.94 - 0.24 * fract(r4 * 5.71));
            vec2 panes = vec2(1.0 + floor(fract(r3 * 13.7) * 3.0), 1.0 + floor(fract(r4 * 17.3) * 3.0));
            vec2 pr = panel(q, lo, hi, panes, soft);
            emis += tone * bright * pr.x + c * bright * glowA * exp(-pr.y / glowW) * (1.0 - pr.x);
        }
        // neon strips along block edges (span 3 cells in depth, so they read as receding lines)
        float rs = h3(vec3(hitCell.x, floor(jp / 3.0), wall * 5.0 + gSeed + 50.0 + hitFace * 3.0));
        if (rs < uMisc.z) {
            vec3 sc = rs < uMisc.z * 0.5 ? cA : cB;
            float sd = hitFace < 0.5 ? abs(q.x - 0.06) : abs(q.y - 0.94);
            float sm = 1.0 - smoothstep(0.04, 0.04 + soft, sd);
            emis += sc * uLook.w * (sm + glowA * 0.8 * exp(-max(sd - 0.04, 0.0) / glowW) * (1.0 - sm));
        }
    }
    col += emis * fade;

    // pale light rays from the lavender landmark's upper-right corner
    {
        float lz = (gLm[0].y + 0.5) * csv.y - camWrap;
        if (lz < 0.4) lz += P;
        float lw = (floor(LM_POS[0].x / csv.x) + 0.5) * csv.x;
        vec2 sp = vec2(Rx - gHmax, lw) * f / lz;
        float hs = 0.42 * csv.x * f / lz;
        vec2 qq = p - sp - vec2(hs);
        float L = 10.0 * hs;
        float rays = 0.0;
        for (int k = 0; k < 5; k++) {
            float ang = radians(26.0 + 9.0 * float(k));
            vec2 dr = vec2(cos(ang), sin(ang));
            float al = dot(qq, dr);
            float cr = abs(qq.x * dr.y - qq.y * dr.x);
            rays += step(0.0, al) * (1.0 - smoothstep(0.0, L, al)) * (1.0 - smoothstep(0.0, 1.5 / resY, cr));
        }
        float lf = pow(clamp((uFog.y - lz) / max(uFog.y - uFog.x, 1e-3), 0.0, 1.0), 1.6);
        col += uLm[0] * rays * uSeed.y * lf;
    }

    col = uBg + col;
    vec2 uv = gl_FragCoord.xy / max(uRes, vec2(1.0));
    col *= 1.0 - uFx.z * step(mod(gl_FragCoord.x, 7.0), 1.0);
    float vg = smoothstep(0.3, 0.95, length((uv - 0.5) * vec2(uRes.x / resY, 1.0)));
    col *= 1.0 - uFx.y * vg;
    col += (h3(vec3(gl_FragCoord.xy, floor(uTime * 24.0))) - 0.5) * uFx.x * 0.25;
    outColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}`;
  const VERT = `#version 300 es
in vec2 aPos;
void main() { gl_Position = vec4(aPos, 0.0, 1.0); }`;
  const mounted = new WeakMap();
  const hex = (value) => {
    const n = Number.parseInt(value.replace("#", ""), 16);
    return [(n >> 16 & 255) / 255, (n >> 8 & 255) / 255, (n & 255) / 255];
  };

  function compile(gl, type, source) {
    const shader = gl.createShader(type);
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) {
      console.error("Tunnel Square Cross shader:", gl.getShaderInfoLog(shader));
      gl.deleteShader(shader);
      return null;
    }
    return shader;
  }

  function mount(root) {
    if (mounted.has(root)) return;
    root.style.background = "#030205";
    const canvas = document.createElement("canvas");
    Object.assign(canvas.style, {
      position: "absolute", inset: "0", width: "100%", height: "100%",
      display: "block", pointerEvents: "none",
    });
    root.appendChild(canvas);
    const gl = canvas.getContext("webgl2", {
      alpha: false, antialias: false, depth: false, powerPreference: "low-power",
    });
    if (!gl) return;

    const vs = compile(gl, gl.VERTEX_SHADER, VERT);
    const fs = compile(gl, gl.FRAGMENT_SHADER, FRAG);
    if (!vs || !fs) return;
    const program = gl.createProgram();
    gl.attachShader(program, vs);
    gl.attachShader(program, fs);
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
      console.error("Tunnel Square Cross link:", gl.getProgramInfoLog(program));
      return;
    }
    gl.useProgram(program);
    const buffer = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
    const position = gl.getAttribLocation(program, "aPos");
    gl.enableVertexAttribArray(position);
    gl.vertexAttribPointer(position, 2, gl.FLOAT, false, 0, 0);
    const uniforms = new Map();
    const u = (name) => {
      if (!uniforms.has(name)) uniforms.set(name, gl.getUniformLocation(program, name));
      return uniforms.get(name);
    };
    const resize = new ResizeObserver(() => {
      const rect = root.getBoundingClientRect();
      const dpr = Math.min(window.devicePixelRatio || 1, 1.5);
      canvas.width = Math.max(1, Math.round(rect.width * dpr));
      canvas.height = Math.max(1, Math.round(rect.height * dpr));
    });
    resize.observe(root);
    let clock = 0;
    let last = 0;
    let frameId = 0;
    let mouseX = 0.5;
    let mouseY = 0.5;
    let targetX = 0.5;
    let targetY = 0.5;
    let hover = 0;
    let targetHover = 0;
    const onPointerMove = (event) => {
      const rect = root.getBoundingClientRect();
      targetX = Math.max(0, Math.min(1, (event.clientX - rect.left) / Math.max(1, rect.width)));
      targetY = Math.max(0, Math.min(1, 1 - (event.clientY - rect.top) / Math.max(1, rect.height)));
      targetHover = event.clientX >= rect.left && event.clientX <= rect.right &&
        event.clientY >= rect.top && event.clientY <= rect.bottom ? 1 : 0;
    };
    const onPointerLeave = () => { targetHover = 0; };
    window.addEventListener("pointermove", onPointerMove, { passive: true });
    window.addEventListener("pointerleave", onPointerLeave, { passive: true });
    const reducedMotion = matchMedia("(prefers-reduced-motion: reduce)").matches;
    const base = hex("#46B9DD");
    const accent = hex("#718BEE");
    const colors = ["#55C5E2", "#6E9AF0", "#627CCB", "#4A9DBD", "#8779D4", "#9FB2E8"].flatMap(hex);
    const landmarks = ["#B9A8E8", "#70CBE2", "#D9B979", "#D2DBF1"].flatMap(hex);
    const wall = hex("#171E35");
    const edge = hex("#404C68");
    const frame = (now) => {
      frameId = requestAnimationFrame(frame);
      const dt = last ? Math.min((now - last) / 1000, 1 / 20) : 0;
      last = now;
      clock = (clock + dt * (reducedMotion ? 0.25 : 1)) % 3600;
      const ease = 1 - Math.exp(-dt * 6);
      mouseX += (targetX - mouseX) * ease;
      mouseY += (targetY - mouseY) * ease;
      hover += (targetHover - hover) * ease;
      gl.viewport(0, 0, canvas.width, canvas.height);
      gl.uniform2f(u("uRes"), canvas.width, canvas.height);
      gl.uniform1f(u("uTime"), clock);
      gl.uniform2f(u("uMouse"), mouseX, mouseY);
      gl.uniform1f(u("uHover"), hover);
      gl.uniform3f(u("uBg"), ...hex("#03050B"));
      gl.uniform3f(u("uBase"), ...base);
      gl.uniform3f(u("uAccent"), ...accent);
      gl.uniform1f(u("uScale"), 1);
      gl.uniform3fv(u("uPal"), colors);
      gl.uniform3fv(u("uLm"), landmarks);
      gl.uniform3f(u("uWall"), ...wall);
      gl.uniform3f(u("uEdge"), ...edge);
      gl.uniform4f(u("uCam"), 3.2, 5.1, 1, 1);
      gl.uniform2f(u("uVp"), 0.5, 0.5);
      gl.uniform4f(u("uLook"), 0.22, 0.25, 0.18, 0.92);
      gl.uniform4f(u("uFog"), 4, 18, 0.07, 0.05);
      gl.uniform4f(u("uMisc"), 8, 0.06, 0.3, 0.3);
      gl.uniform4f(u("uFx"), 0, 0, 0.08, 2);
      gl.uniform3f(u("uSeed"), 0, 0.3, 2.2);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    };
    frameId = requestAnimationFrame(frame);
    mounted.set(root, () => {
      cancelAnimationFrame(frameId);
      resize.disconnect();
      window.removeEventListener("pointermove", onPointerMove);
      window.removeEventListener("pointerleave", onPointerLeave);
      gl.deleteBuffer(buffer);
      gl.deleteProgram(program);
      gl.deleteShader(vs);
      gl.deleteShader(fs);
    });
  }

  const scan = (node) => {
    if (node.nodeType !== Node.ELEMENT_NODE) return;
    if (node.matches?.(".auth-tunnel-host")) mount(node);
    node.querySelectorAll?.(".auth-tunnel-host").forEach(mount);
  };
  const observer = new MutationObserver((records) => {
    for (const record of records) {
      record.addedNodes.forEach(scan);
      record.removedNodes.forEach((node) => {
        if (node.nodeType !== Node.ELEMENT_NODE) return;
        const clean = (el) => { mounted.get(el)?.(); mounted.delete(el); };
        if (node.matches?.(".auth-tunnel-host")) clean(node);
        node.querySelectorAll?.(".auth-tunnel-host").forEach(clean);
      });
    }
  });
  observer.observe(document.documentElement, { childList: true, subtree: true });
  scan(document.documentElement);
})();

