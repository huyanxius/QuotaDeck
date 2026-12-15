import * as THREE from 'three';
import { RoomEnvironment } from 'three/examples/jsm/environments/RoomEnvironment.js';
import { createLedMaterial } from './led-shader.mjs';
import {
  BIG_GLYPHS,
  COMPACT_BIG_GLYPHS,
  MICRO_GLYPHS,
  drawGlyphString,
  formatLedTag,
} from './pixel-font.mjs';

const GRID = 64;
const FOV = 18;
const OUTER_D = GRID + 11.5;
const CABINET_DEPTH = 8.4;
const BEVEL = 1.35;
const STANDOFF = 3.4;
const RECESS = 1.65;
const WIPE_DURATION_SEC = 0.34;

const { clamp, lerp } = THREE.MathUtils;

const PALETTE = {
  healthyBlue: [0.27, 0.55, 1.0],
  warnAmber: [1.0, 0.68, 0.18],
  dangerRed: [1.0, 0.25, 0.22],
  innerSilver: [0.85, 0.90, 0.98],
  innerDim: [0.10, 0.11, 0.13],
  outerDim: [0.11, 0.12, 0.14],
  whiteText: [0.98, 0.99, 1.0],
  subText: [0.58, 0.62, 0.68],
  wipeHead: [0.88, 0.93, 1.0],
  estimatedTint: [0.42, 0.72, 1.0],
};

function createGrainTexture(size = 256) {
  const cv = document.createElement('canvas');
  cv.width = cv.height = size;
  const g = cv.getContext('2d');
  const img = g.createImageData(size, size);
  let seed = 1337;
  const rand = () => {
    seed = (seed * 16807) % 2147483647;
    return (seed - 1) / 2147483646;
  };
  for (let i = 0; i < size * size; i++) {
    const v = Math.round(202 + (rand() - 0.5) * 68);
    const p = i * 4;
    img.data[p] = v;
    img.data[p + 1] = v;
    img.data[p + 2] = v;
    img.data[p + 3] = 255;
  }
  g.putImageData(img, 0, 0);
  const tex = new THREE.CanvasTexture(cv);
  tex.wrapS = tex.wrapT = THREE.RepeatWrapping;
  tex.repeat.set(1 / 28, 1 / 28);
  return tex;
}

function createRoundCabinet(mat) {
  const shape = new THREE.Shape();
  shape.absarc(0, 0, OUTER_D / 2 - BEVEL, 0, Math.PI * 2, false);
  const hole = new THREE.Path();
  hole.absarc(0, 0, GRID / 2 + 0.45 + BEVEL, 0, Math.PI * 2, true);
  shape.holes.push(hole);

  const geom = new THREE.ExtrudeGeometry(shape, {
    depth: CABINET_DEPTH - 2 * BEVEL,
    bevelEnabled: true,
    bevelThickness: BEVEL,
    bevelSize: BEVEL,
    bevelSegments: 4,
    curveSegments: 72,
  });
  geom.translate(0, 0, BEVEL);
  const mesh = new THREE.Mesh(geom, mat);
  mesh.castShadow = true;
  mesh.receiveShadow = false;
  return mesh;
}

function createLedDiscGeometry(size) {
  const geom = new THREE.CircleGeometry(size / 2 + 0.65, 96);
  const pos = geom.attributes.position;
  const uv = geom.attributes.uv;
  for (let i = 0; i < pos.count; i++) {
    uv.setXY(i, pos.getX(i) / size + 0.5, pos.getY(i) / size + 0.5);
  }
  return geom;
}

function pickRingColor(pct, threshold = 10, estimated = false) {
  if (pct === null || pct === undefined) return PALETTE.outerDim;
  if (pct <= Math.max(15, threshold)) return PALETTE.dangerRed;
  if (pct <= 40) return PALETTE.warnAmber;
  return estimated ? PALETTE.estimatedTint : PALETTE.healthyBlue;
}

function pickSpillHex(pct, threshold = 10) {
  if (pct === null || pct === undefined) return 0x4688ff;
  if (pct <= Math.max(15, threshold)) return 0xff3b30;
  if (pct <= 40) return 0xf5a623;
  return 0x4688ff;
}

// Rasterizes a 64x64 RGBA buffer (bottom-up for WebGL DataTexture) representing:
// - Outer pixel ring: Weekly quota remaining
// - Inner slim pixel ring: 5h window remaining
// - Center bitmap typography: model label, big Weekly %, short account tag
function composeFrameBuffer(payload) {
  const buf = new Uint8Array(GRID * GRID * 4);
  const setPixel = (x, y, rgb) => {
    if (x < 0 || y < 0 || x >= GRID || y >= GRID) return;
    const di = ((GRID - 1 - y) * GRID + x) * 4;
    buf[di] = Math.round(clamp(rgb[0], 0, 1) * 255);
    buf[di + 1] = Math.round(clamp(rgb[1], 0, 1) * 255);
    buf[di + 2] = Math.round(clamp(rgb[2], 0, 1) * 255);
    buf[di + 3] = 255;
  };

  const cx = GRID / 2;
  const cy = GRID / 2;
  const threshold = payload.threshold ?? 10;
  const weeklyPct = typeof payload.weeklyPct === 'number' ? clamp(payload.weeklyPct, 0, 100) : null;
  const fiveHourPct = typeof payload.fiveHourPct === 'number' ? clamp(payload.fiveHourPct, 0, 100) : null;
  const weeklyColor = pickRingColor(weeklyPct, threshold, Boolean(payload.weeklyEstimated));
  const fiveHourColor =
    fiveHourPct === null
      ? PALETTE.innerDim
      : fiveHourPct <= Math.max(15, threshold)
        ? PALETTE.dangerRed
        : fiveHourPct <= 40
          ? PALETTE.warnAmber
          : PALETTE.innerSilver;

  const weeklySweep = weeklyPct === null ? 0 : (weeklyPct / 100) * Math.PI * 2;
  const fiveHourSweep = fiveHourPct === null ? 0 : (fiveHourPct / 100) * Math.PI * 2;

  for (let y = 0; y < GRID; y++) {
    for (let x = 0; x < GRID; x++) {
      const dx = x + 0.5 - cx;
      const dy = y + 0.5 - cy;
      const dist = Math.hypot(dx, dy);
      // Angle starting from 12 o'clock (-PI/2) moving clockwise.
      let angle = Math.atan2(dy, dx) + Math.PI / 2;
      if (angle < 0) angle += Math.PI * 2;

      // Outer ring: Weekly quota (r = 25.0 .. 29.8)
      if (dist >= 25.0 && dist <= 29.8) {
        if (weeklyPct === null) {
          // Subtle dashed track when no snapshot exists yet.
          const dash = Math.floor((angle / (Math.PI * 2)) * 24) % 2 === 0;
          setPixel(x, y, dash ? [0.16, 0.18, 0.21] : [0.05, 0.055, 0.065]);
        } else if (weeklyPct > 0 && angle <= weeklySweep) {
          // Subtle radial shading so outer edge feels crisp and dimensional.
          const edgeBoost = dist > 28.6 || dist < 26.0 ? 0.92 : 1.0;
          setPixel(x, y, [
            weeklyColor[0] * edgeBoost,
            weeklyColor[1] * edgeBoost,
            weeklyColor[2] * edgeBoost,
          ]);
        } else {
          setPixel(x, y, PALETTE.outerDim);
        }
        continue;
      }

      // Inner slim ring: 5h quota (r = 21.1 .. 22.35)
      if (dist >= 21.1 && dist <= 22.35) {
        if (fiveHourPct !== null && fiveHourPct > 0 && angle <= fiveHourSweep) {
          setPixel(x, y, fiveHourColor);
        } else {
          setPixel(x, y, PALETTE.innerDim);
        }
      }
    }
  }

  // Top micro label: model + WK indicator (e.g. "WK" or "3P WK")
  const topTag = payload.modelView === '3p' ? '3P WK' : 'WK';
  drawGlyphString(setPixel, topTag, cx, 17, MICRO_GLYPHS, PALETTE.subText, 1);

  // Center main readout: Weekly percentage in crisp bitmap numerals.
  if (weeklyPct === null) {
    drawGlyphString(setPixel, '--', cx, 25, BIG_GLYPHS, PALETTE.subText, 2);
  } else if (weeklyPct >= 100) {
    drawGlyphString(setPixel, '100%', cx, 26, COMPACT_BIG_GLYPHS, PALETTE.whiteText, 1);
  } else {
    const numStr = `${Math.round(weeklyPct)}%`;
    drawGlyphString(setPixel, numStr, cx + 1, 25, BIG_GLYPHS, PALETTE.whiteText, 1);
  }

  // Bottom micro label: short account tag
  const tag = formatLedTag(payload.accountTag, payload.isActive ? 'ACTIVE' : 'ACC');
  drawGlyphString(setPixel, tag, cx, 40, MICRO_GLYPHS, PALETTE.subText, 1);

  return buf;
}

function createFallback2D(canvas) {
  const ctx = canvas.getContext('2d');
  let latest = null;
  let dark = false;

  const draw = () => {
    if (!ctx || !latest) return;
    const rect = canvas.getBoundingClientRect();
    const w = Math.max(1, Math.round(rect.width));
    const h = Math.max(1, Math.round(rect.height));
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) {
      canvas.width = Math.round(w * dpr);
      canvas.height = Math.round(h * dpr);
    }
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, w, h);

    const cx = w / 2;
    const cy = h / 2;
    const radius = Math.min(w, h) * 0.38;
    ctx.save();
    ctx.shadowColor = dark ? 'rgba(0,0,0,0.65)' : 'rgba(13,16,20,0.18)';
    ctx.shadowBlur = 24;
    ctx.shadowOffsetX = -6;
    ctx.shadowOffsetY = 14;
    ctx.beginPath();
    ctx.arc(cx, cy, radius, 0, Math.PI * 2);
    ctx.fillStyle = dark ? '#14161a' : '#111316';
    ctx.fill();
    ctx.restore();

    const buf = composeFrameBuffer(latest);
    const pitch = (radius * 1.66) / GRID;
    const ox = cx - (GRID * pitch) / 2;
    const oy = cy - (GRID * pitch) / 2;
    for (let y = 0; y < GRID; y++) {
      for (let x = 0; x < GRID; x++) {
        const dx = x + 0.5 - GRID / 2;
        const dy = y + 0.5 - GRID / 2;
        if (Math.hypot(dx, dy) > GRID / 2 - 0.3) continue;
        const si = ((GRID - 1 - y) * GRID + x) * 4;
        const r = buf[si];
        const g = buf[si + 1];
        const b = buf[si + 2];
        const lit = Math.max(r, g, b) > 10;
        ctx.fillStyle = lit ? `rgb(${r},${g},${b})` : '#16181c';
        ctx.beginPath();
        ctx.arc(ox + (x + 0.5) * pitch, oy + (y + 0.5) * pitch, pitch * 0.36, 0, Math.PI * 2);
        ctx.fill();
      }
    }
  };

  return {
    setData(payload) {
      latest = payload;
      draw();
    },
    setTheme(isDark) {
      dark = Boolean(isDark);
      draw();
    },
    dispose() {},
  };
}

export function mountQuotaRingStage({ canvas, host }) {
  let renderer;
  try {
    renderer = new THREE.WebGLRenderer({
      canvas,
      alpha: true,
      antialias: true,
      stencil: false,
      powerPreference: 'high-performance',
    });
  } catch {
    return createFallback2D(canvas);
  }

  renderer.setClearColor(0x000000, 0);
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = THREE.VSMShadowMap;
  renderer.shadowMap.autoUpdate = false;
  renderer.toneMapping = THREE.AgXToneMapping;
  renderer.toneMappingExposure = 1.0;

  const scene = new THREE.Scene();
  const pmrem = new THREE.PMREMGenerator(renderer);
  const envTex = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
  pmrem.dispose();
  scene.environment = envTex;
  scene.environmentIntensity = 0.52;

  const camera = new THREE.PerspectiveCamera(FOV, 1, 1, 600);
  const root = new THREE.Group();
  scene.add(root);

  // Seamless transparent shadow + studio wall light-wash plane.
  const wallHalfW = OUTER_D * 2.4;
  const wallHalfH = OUTER_D * 1.9;
  const wallU = {
    uWashColor: { value: new THREE.Color('#ffffff') },
    uWashA: { value: 0.44 },
    uC: { value: new THREE.Vector2(6, 12) },
    uR: { value: new THREE.Vector2(OUTER_D * 0.68, OUTER_D * 0.64) },
  };
  const wallMat = new THREE.ShadowMaterial({
    color: '#0d1014',
    opacity: 0.17,
    depthWrite: false,
  });
  wallMat.toneMapped = false;
  wallMat.onBeforeCompile = (sh) => {
    Object.assign(sh.uniforms, wallU);
    sh.vertexShader = sh.vertexShader
      .replace('#include <common>', '#include <common>\nvarying vec2 vWallP;')
      .replace('#include <begin_vertex>', '#include <begin_vertex>\nvWallP = position.xy;');
    sh.fragmentShader = sh.fragmentShader
      .replace(
        '#include <common>',
        '#include <common>\nuniform vec3 uWashColor; uniform float uWashA; uniform vec2 uC, uR; varying vec2 vWallP;'
      )
      .replace(
        'gl_FragColor = vec4( color, opacity * ( 1.0 - getShadowMask() ) );',
        `float sa = opacity * ( 1.0 - getShadowMask() );
        vec2 dw = ( vWallP - uC ) / uR;
        float wa = uWashA * exp( -dot( dw, dw ) * 2.8 );
        float a = sa + wa * ( 1.0 - sa );
        gl_FragColor = vec4( ( color * sa + uWashColor * wa * ( 1.0 - sa ) ) / max( a, 1e-4 ), a );`
      );
  };
  const wallMesh = new THREE.Mesh(new THREE.PlaneGeometry(wallHalfW * 2, wallHalfH * 2), wallMat);
  wallMesh.receiveShadow = true;
  wallMesh.renderOrder = 1;
  root.add(wallMesh);

  // Physical assembly group (tilts imperceptibly toward light/pointer while camera stays rock-steady).
  const fixture = new THREE.Group();
  root.add(fixture);

  const grainTex = createGrainTexture(256);
  const cabinetMat = new THREE.MeshPhysicalMaterial({
    color: '#111316',
    roughness: 0.48,
    roughnessMap: grainTex,
    metalness: 0.22,
    clearcoat: 0.42,
    clearcoatRoughness: 0.32,
    side: THREE.DoubleSide,
  });
  const bracketMat = new THREE.MeshStandardMaterial({
    color: '#32363c',
    metalness: 0.65,
    roughness: 0.45,
  });

  const bodyMesh = createRoundCabinet(cabinetMat);
  bodyMesh.position.z = STANDOFF;
  fixture.add(bodyMesh);

  // Four rear standoffs that justify the shadow gap between body and wall.
  const standoffGeom = new THREE.BoxGeometry(5.2, 2.5, STANDOFF);
  for (const sx of [-1, 1]) {
    for (const sy of [-1, 1]) {
      const m = new THREE.Mesh(standoffGeom, bracketMat);
      m.position.set(sx * OUTER_D * 0.21, sy * OUTER_D * 0.21, STANDOFF / 2);
      m.castShadow = true;
      fixture.add(m);
    }
  }

  // LED texture & custom dot-matrix lens shader.
  const ledData = new Uint8Array(GRID * GRID * 4);
  const ledTexture = new THREE.DataTexture(ledData, GRID, GRID, THREE.RGBAFormat);
  ledTexture.magFilter = ledTexture.minFilter = THREE.NearestFilter;
  ledTexture.colorSpace = THREE.SRGBColorSpace;

  const ledMat = createLedMaterial({
    cols: GRID,
    rows: GRID,
    source: ledTexture,
    bright: 2.05,
    round: GRID / 2 - 0.35,
  });
  const discMesh = new THREE.Mesh(createLedDiscGeometry(GRID), ledMat);
  discMesh.position.z = STANDOFF + CABINET_DEPTH - RECESS;
  fixture.add(discMesh);

  // Primary moving warm studio spotlight casting soft VSM shadow onto the white/black stage.
  const lampDist = OUTER_D * 1.65;
  const lamp = new THREE.SpotLight('#fff3e2', 3.2, 0, 0.56, 1, 0);
  lamp.position.set(0.24, 0.58, 0.78).normalize().multiplyScalar(lampDist);
  lamp.position.z += STANDOFF;
  lamp.target.position.set(0, 0, STANDOFF);
  lamp.castShadow = true;
  lamp.shadow.mapSize.set(1024, 1024);
  lamp.shadow.radius = 14;
  lamp.shadow.blurSamples = 16;
  lamp.shadow.bias = -0.0004;
  lamp.shadow.camera.near = lampDist * 0.25;
  lamp.shadow.camera.far = lampDist * 2.2;
  root.add(lamp, lamp.target);

  // Subtle rim light from opposite lower-left so dark-stage bevel retains sculptural definition.
  const rimLight = new THREE.DirectionalLight('#dce8ff', 0.35);
  rimLight.position.set(-0.72, -0.45, 0.55);
  root.add(rimLight);

  // Colored LED spill light synced to the active ring status color.
  const spillLight = new THREE.PointLight(0x4688ff, 0, 0, 2);
  spillLight.position.set(0, 0, STANDOFF + CABINET_DEPTH + 11);
  root.add(spillLight);

  // Runtime state.
  const reducedMotionQuery = window.matchMedia?.('(prefers-reduced-motion: reduce)');
  let reducedMotion = Boolean(reducedMotionQuery?.matches);
  let darkTarget = 0;
  let darkCurrent = -1;
  let spillColorCurrent = new THREE.Color(0x4688ff);
  let spillColorTarget = new THREE.Color(0x4688ff);

  let currentKey = '';
  let fromBuf = null;
  let toBuf = null;
  let wipeT = 1;
  let lastWipeCol = -1;

  const pointer = { nx: 0, ny: 0, active: false, smoothX: 0, smoothY: 0 };
  const sizeState = { w: 0, h: 0, dpr: 1 };
  let shadowDirty = true;
  let frameDirty = true;
  let visible = true;
  let rafId = 0;
  let lastTs = 0;
  let clockSec = 0;
  let disposed = false;

  function resizeIfNeeded() {
    const rect = (host || canvas).getBoundingClientRect();
    const w = Math.max(1, Math.round(rect.width));
    const h = Math.max(1, Math.round(rect.height));
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    if (w === sizeState.w && h === sizeState.h && dpr === sizeState.dpr) return false;
    sizeState.w = w;
    sizeState.h = h;
    sizeState.dpr = dpr;

    renderer.setPixelRatio(dpr);
    // Pass updateStyle = false so Three.js never injects inline style attributes under strict CSP.
    renderer.setSize(w, h, false);
    camera.aspect = w / h;
    camera.updateProjectionMatrix();

    // Frame the circular disc comfortably with breathing room for the soft studio shadow.
    const halfFovRad = THREE.MathUtils.degToRad(FOV / 2);
    const neededHalfH = (OUTER_D * 0.72);
    const neededHalfW = (OUTER_D * 0.76) / Math.max(camera.aspect, 0.65);
    const dist = Math.max(neededHalfH, neededHalfW) / Math.tan(halfFovRad);
    camera.position.set(0, -1.2, dist + STANDOFF + CABINET_DEPTH * 0.5);
    camera.lookAt(0, -0.6, STANDOFF);
    shadowDirty = true;
    frameDirty = true;
    return true;
  }

  function applyThemeBlend(t) {
    scene.environmentIntensity = lerp(0.54, 0.17, t);
    lamp.intensity = lerp(3.25, 1.55, t);
    rimLight.intensity = lerp(0.18, 0.72, t);
    cabinetMat.color.set('#111316').lerp(new THREE.Color('#171a20'), t);
    wallMat.opacity = lerp(0.17, 0.42, t);
    wallU.uWashColor.value.set(t > 0.5 ? '#ffeedb' : '#ffffff');
    wallU.uWashA.value = lerp(0.46, 0.085, t);
    ledMat.uniforms.uBright.value = lerp(2.08, 1.86, t);
    ledMat.uniforms.uReflect.value = lerp(0.26, 0.11, t);
    spillLight.intensity = lerp(16, 48, t);
  }

  function stepWipe(dt) {
    if (!toBuf || wipeT >= 1) return false;
    if (reducedMotion || !fromBuf) {
      ledData.set(toBuf);
      ledTexture.needsUpdate = true;
      wipeT = 1;
      lastWipeCol = GRID;
      return true;
    }
    wipeT = Math.min(1, wipeT + dt / WIPE_DURATION_SEC);
    const edge = Math.ceil(wipeT * GRID);
    if (edge === lastWipeCol && wipeT < 1) return false;
    lastWipeCol = edge;

    for (let y = 0; y < GRID; y++) {
      for (let x = 0; x < GRID; x++) {
        const i = (y * GRID + x) * 4;
        const src = x < edge ? toBuf : fromBuf;
        if (wipeT < 1 && x === edge - 1 && src[i + 3] > 0) {
          // Delicate 1-pixel scan highlight at the wipe front.
          ledData[i] = Math.min(255, Math.round(src[i] * 0.55 + PALETTE.wipeHead[0] * 115));
          ledData[i + 1] = Math.min(255, Math.round(src[i + 1] * 0.55 + PALETTE.wipeHead[1] * 115));
          ledData[i + 2] = Math.min(255, Math.round(src[i + 2] * 0.55 + PALETTE.wipeHead[2] * 115));
          ledData[i + 3] = 255;
        } else {
          ledData[i] = src[i];
          ledData[i + 1] = src[i + 1];
          ledData[i + 2] = src[i + 2];
          ledData[i + 3] = src[i + 3];
        }
      }
    }
    ledTexture.needsUpdate = true;
    return true;
  }

  function updateDynamicLighting(dt) {
    if (!reducedMotion) {
      clockSec += dt;
    }
    const targetX = pointer.active ? pointer.nx : 0;
    const targetY = pointer.active ? pointer.ny : 0;
    const smoothRate = 1 - Math.exp(-dt * 4.5);
    pointer.smoothX += (targetX - pointer.smoothX) * smoothRate;
    pointer.smoothY += (targetY - pointer.smoothY) * smoothRate;

    // Gentle studio lamp drift + subtle pointer-driven light steering.
    const driftX = reducedMotion ? 0 : Math.sin(clockSec * 0.34) * 0.16;
    const driftY = reducedMotion ? 0 : Math.cos(clockSec * 0.23) * 0.08;
    const lx = clamp(0.24 + driftX + pointer.smoothX * 0.34, -0.42, 0.68);
    const ly = clamp(0.56 + driftY - pointer.smoothY * 0.22, 0.26, 0.82);
    const lz = 0.78;

    const dir = new THREE.Vector3(lx, ly, lz).normalize();
    lamp.position.copy(dir).multiplyScalar(lampDist);
    lamp.position.z += STANDOFF;
    ledMat.uniforms.uLightDir.value.copy(dir);

    // Move wall light wash softly opposite the shadow direction.
    wallU.uC.value.set(lx * 24, ly * 20);

    // Keep camera rock-steady; only tilt the physical bezel slightly toward cursor (<= 2.6 deg).
    const maxTilt = reducedMotion ? 0 : THREE.MathUtils.degToRad(2.6);
    const idlePitch = reducedMotion ? 0 : Math.sin(clockSec * 0.28) * THREE.MathUtils.degToRad(0.7);
    const idleYaw = reducedMotion ? 0 : Math.cos(clockSec * 0.31) * THREE.MathUtils.degToRad(0.9);
    fixture.rotation.y = pointer.smoothX * maxTilt + idleYaw;
    fixture.rotation.x = pointer.smoothY * maxTilt + idlePitch;

    if (darkCurrent < 0) {
      darkCurrent = darkTarget;
      applyThemeBlend(darkCurrent);
      frameDirty = true;
    } else if (Math.abs(darkCurrent - darkTarget) > 0.002) {
      darkCurrent += (darkTarget - darkCurrent) * (1 - Math.exp(-dt * 8));
      if (Math.abs(darkCurrent - darkTarget) <= 0.002) darkCurrent = darkTarget;
      applyThemeBlend(darkCurrent);
      frameDirty = true;
    }

    spillColorCurrent.lerp(spillColorTarget, 1 - Math.exp(-dt * 6));
    spillLight.color.copy(spillColorCurrent);

    if (!reducedMotion) {
      shadowDirty = true;
      frameDirty = true;
    }
  }

  function renderOneFrame(ts) {
    if (disposed) return;
    rafId = 0;

    const dt = lastTs ? clamp((ts - lastTs) / 1000, 0.001, 0.05) : 0.016;
    lastTs = ts;

    resizeIfNeeded();
    const wiped = stepWipe(dt);
    updateDynamicLighting(dt);

    if (frameDirty || wiped || !reducedMotion) {
      renderer.shadowMap.needsUpdate = shadowDirty;
      renderer.render(scene, camera);
      shadowDirty = false;
      frameDirty = false;
    }

    if (visible && !document.hidden && (!reducedMotion || wipeT < 1 || Math.abs(darkCurrent - darkTarget) > 0.002)) {
      rafId = requestAnimationFrame(renderOneFrame);
    }
  }

  function kickLoop() {
    if (disposed || rafId || document.hidden || !visible) return;
    lastTs = 0;
    rafId = requestAnimationFrame(renderOneFrame);
  }

  const targetEl = host || canvas;
  const onPointerMove = (ev) => {
    const rect = targetEl.getBoundingClientRect();
    if (!rect.width || !rect.height) return;
    pointer.nx = clamp(((ev.clientX - rect.left) / rect.width) * 2 - 1, -1, 1);
    pointer.ny = clamp(((ev.clientY - rect.top) / rect.height) * 2 - 1, -1, 1);
    pointer.active = true;
    frameDirty = true;
    kickLoop();
  };
  const onPointerLeave = () => {
    pointer.active = false;
    frameDirty = true;
    kickLoop();
  };
  const onVisibility = () => {
    if (!document.hidden) {
      frameDirty = true;
      kickLoop();
    } else if (rafId) {
      cancelAnimationFrame(rafId);
      rafId = 0;
    }
  };
  const onMotionChange = (ev) => {
    reducedMotion = Boolean(ev.matches);
    frameDirty = true;
    shadowDirty = true;
    kickLoop();
  };

  targetEl.addEventListener('pointermove', onPointerMove, { passive: true });
  targetEl.addEventListener('pointerleave', onPointerLeave, { passive: true });
  document.addEventListener('visibilitychange', onVisibility);
  reducedMotionQuery?.addEventListener?.('change', onMotionChange);

  let ro = null;
  if (typeof ResizeObserver !== 'undefined') {
    ro = new ResizeObserver(() => {
      if (resizeIfNeeded()) kickLoop();
    });
    ro.observe(targetEl);
  }

  let io = null;
  if (typeof IntersectionObserver !== 'undefined') {
    io = new IntersectionObserver(
      (entries) => {
        visible = entries.some((e) => e.isIntersecting);
        if (visible) {
          frameDirty = true;
          kickLoop();
        } else if (rafId) {
          cancelAnimationFrame(rafId);
          rafId = 0;
        }
      },
      { threshold: 0.02 }
    );
    io.observe(targetEl);
  }

  return {
    setData(payload) {
      if (!payload) return;
      const key = JSON.stringify([
        payload.id || '',
        payload.modelView || 'gemini',
        payload.weeklyPct ?? null,
        payload.fiveHourPct ?? null,
        Boolean(payload.weeklyEstimated),
        payload.accountTag || '',
      ]);
      if (key === currentKey) return;
      currentKey = key;

      const nextBuf = composeFrameBuffer(payload);
      if (!toBuf) {
        toBuf = nextBuf;
        fromBuf = nextBuf;
        ledData.set(nextBuf);
        ledTexture.needsUpdate = true;
        wipeT = 1;
      } else {
        fromBuf = ledData.slice();
        toBuf = nextBuf;
        wipeT = 0;
        lastWipeCol = -1;
      }

      spillColorTarget.setHex(pickSpillHex(payload.weeklyPct, payload.threshold ?? 10));
      frameDirty = true;
      kickLoop();
    },

    setTheme(isDark) {
      const next = isDark ? 1 : 0;
      if (darkTarget === next && darkCurrent >= 0) return;
      darkTarget = next;
      frameDirty = true;
      shadowDirty = true;
      kickLoop();
    },

    dispose() {
      disposed = true;
      if (rafId) cancelAnimationFrame(rafId);
      targetEl.removeEventListener('pointermove', onPointerMove);
      targetEl.removeEventListener('pointerleave', onPointerLeave);
      document.removeEventListener('visibilitychange', onVisibility);
      reducedMotionQuery?.removeEventListener?.('change', onMotionChange);
      ro?.disconnect();
      io?.disconnect();
      ledTexture.dispose();
      grainTex.dispose();
      envTex.dispose();
      bodyMesh.geometry.dispose();
      discMesh.geometry.dispose();
      wallMesh.geometry.dispose();
      standoffGeom.dispose();
      cabinetMat.dispose();
      bracketMat.dispose();
      ledMat.dispose();
      wallMat.dispose();
      renderer.dispose();
    },
  };
}

if (typeof window !== 'undefined') {
  window.QuotaRingStage = { mount: mountQuotaRingStage };
}
