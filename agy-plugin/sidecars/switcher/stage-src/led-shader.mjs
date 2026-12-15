import * as THREE from 'three';

// Circular dot-matrix LED shader with 2x2 Rotated-Grid Supersampling (RGSS):
// mathematically suppresses Nyquist moire ripples across tilted/scaled 64x64 dot grids
// while keeping lit LED cores razor-sharp and the obsidian glass face spotless.
export function createLedMaterial({ cols, rows, source, bright = 2.05, round = 0 }) {
  const mat = new THREE.ShaderMaterial({
    uniforms: {
      uSrc: { value: source },
      uGrid: { value: new THREE.Vector2(cols, rows) },
      uOff: { value: new THREE.Color(0.022, 0.025, 0.030) },
      uBright: { value: bright },
      uRound: { value: round },
      uReflect: { value: 0.18 },
      uSkyTop: { value: new THREE.Color('#dfe3e8') },
      uSkyLow: { value: new THREE.Color('#34373c') },
      uLightDir: { value: new THREE.Vector3(0.25, 0.55, 0.78).normalize() },
    },
    vertexShader: `
      varying vec2 vUv;
      varying vec3 vWorld;
      varying vec3 vN;
      void main() {
        vUv = uv;
        vec4 w = modelMatrix * vec4(position, 1.0);
        vWorld = w.xyz;
        vN = normalize(mat3(modelMatrix) * normal);
        gl_Position = projectionMatrix * viewMatrix * w;
      }
    `,
    fragmentShader: `
      uniform sampler2D uSrc;
      uniform vec2 uGrid;
      uniform float uBright;
      uniform float uRound;
      uniform float uReflect;
      uniform vec3 uOff;
      uniform vec3 uSkyTop;
      uniform vec3 uSkyLow;
      uniform vec3 uLightDir;
      varying vec2 vUv;
      varying vec3 vWorld;
      varying vec3 vN;

      vec3 evalDot(vec2 g, float foot, float detail) {
        vec2 cell = floor(g);
        vec2 f = fract(g) - 0.5;
        vec4 s = texture2D(uSrc, (cell + 0.5) / uGrid);
        vec3 c = s.rgb * s.a;
        float on = max(c.r, max(c.g, c.b));

        float rr = length(f);
        float aa = max(foot * 0.42, 0.055);
        float lens = 1.0 - smoothstep(0.36 - aa, 0.36 + aa, rr);
        float core = 1.0 - smoothstep(0.08, 0.27 + aa, rr);
        float halo = (1.0 - smoothstep(0.0, 0.52, rr)) * 0.14;

        // Low-contrast off-dot floor eliminates dark-grid Nyquist moire bands.
        vec3 offBase = uOff * mix(0.62, 0.52 + 0.48 * lens, detail);
        vec3 hot = mix(c, vec3(on), 0.24 * smoothstep(0.22, 0.0, rr));
        vec3 col = offBase + (hot * core + c * halo * 0.52) * uBright;

        // Gentle louver shading only when dots are comfortably larger than display pixels.
        float louverFade = (1.0 - smoothstep(0.11, 0.22, foot));
        col *= 1.0 - 0.16 * smoothstep(0.30, 0.50, f.y) * (1.0 - on * 0.70) * louverFade;

        vec3 flatCell = uOff * 0.62 + c * uBright * 0.72;
        col = mix(col, flatCell, smoothstep(0.26, 0.52, foot));

        if (uRound > 0.0 && length(cell + 0.5 - uGrid * 0.5) > uRound) {
          col = uOff * 0.32;
        }
        return col;
      }

      void main() {
        vec2 g = vUv * uGrid;
        vec2 dx = dFdx(g);
        vec2 dy = dFdy(g);
        float foot = max(length(dx), length(dy));
        float detail = 1.0 - smoothstep(0.12, 0.30, foot);

        // 2x2 Rotated-Grid Supersampling (RGSS) eliminates diagonal moire interference.
        vec3 col = 0.25 * (
          evalDot(g + dx * -0.375 + dy * -0.125, foot, detail) +
          evalDot(g + dx *  0.125 + dy * -0.375, foot, detail) +
          evalDot(g + dx *  0.375 + dy *  0.125, foot, detail) +
          evalDot(g + dx * -0.125 + dy *  0.375, foot, detail)
        );

        vec3 v = normalize(cameraPosition - vWorld);
        vec3 n = normalize(vN);
        float fresnel = 0.04 + 0.96 * pow(1.0 - clamp(dot(v, n), 0.0, 1.0), 5.0);
        vec3 refl = reflect(-v, n);
        col += mix(uSkyLow, uSkyTop, smoothstep(-0.2, 0.55, refl.y)) * fresnel * uReflect * 0.55;

        vec3 halfVec = normalize(uLightDir + v);
        float spec = pow(max(dot(n, halfVec), 0.0), 48.0);
        col += vec3(1.0, 0.97, 0.94) * spec * uReflect * 0.09;

        gl_FragColor = vec4(col, 1.0);
        #include <tonemapping_fragment>
        #include <colorspace_fragment>
      }
    `,
  });
  mat.extensions = { derivatives: true };
  mat.toneMapped = false;
  return mat;
}
