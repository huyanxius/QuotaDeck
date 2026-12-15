import * as THREE from 'three';

// Circular dot-matrix LED shader:
// per-cell round lens, overexposed bright core + subtle colored halo,
// row louver shadowing, anti-moire fwidth transition, and studio glass Fresnel.
export function createLedMaterial({ cols, rows, source, bright = 2.05, round = 0 }) {
  const mat = new THREE.ShaderMaterial({
    uniforms: {
      uSrc: { value: source },
      uGrid: { value: new THREE.Vector2(cols, rows) },
      uOff: { value: new THREE.Color(0.025, 0.027, 0.03) },
      uBright: { value: bright },
      uRound: { value: round },
      uReflect: { value: 0.24 },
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

      void main() {
        vec2 g = vUv * uGrid;
        vec2 cell = floor(g);
        vec2 f = fract(g) - 0.5;
        vec4 s = texture2D(uSrc, (cell + 0.5) / uGrid);
        vec3 c = s.rgb * s.a;

        float foot = max(fwidth(g).x, fwidth(g).y);
        float detail = 1.0 - smoothstep(0.10, 0.28, foot);

        float rr = length(f);
        float aa = fwidth(rr) * 1.2;
        float lens = 1.0 - smoothstep(0.35 - aa, 0.35 + aa, rr);
        float core = 1.0 - smoothstep(0.09, 0.26 + aa, rr);
        float halo = (1.0 - smoothstep(0.0, 0.50, rr)) * 0.13;
        float on = max(c.r, max(c.g, c.b));

        vec3 col = uOff * mix(0.36, lens, detail);
        vec3 hot = mix(c, vec3(on), 0.24 * smoothstep(0.22, 0.0, rr));
        col += hot * core * uBright + c * halo * uBright * 0.52;
        // Row louver shadow above each lens cell.
        col *= 1.0 - 0.55 * smoothstep(0.30, 0.50, f.y) * (1.0 - on * 0.65) * detail;

        vec3 flatCell = uOff * 0.42 + c * uBright * 0.72;
        col = mix(col, flatCell, smoothstep(0.32, 0.58, foot));

        if (uRound > 0.0 && length(cell + 0.5 - uGrid * 0.5) > uRound) {
          col = uOff * 0.28;
        }

        vec3 v = normalize(cameraPosition - vWorld);
        vec3 n = normalize(vN);
        float fresnel = 0.04 + 0.96 * pow(1.0 - clamp(dot(v, n), 0.0, 1.0), 5.0);
        vec3 refl = reflect(-v, n);
        col += mix(uSkyLow, uSkyTop, smoothstep(-0.2, 0.55, refl.y)) * fresnel * uReflect * 0.62;

        // Subtle moving studio specular sweep across the recessed dark glass face.
        vec3 halfVec = normalize(uLightDir + v);
        float spec = pow(max(dot(n, halfVec), 0.0), 42.0);
        col += vec3(1.0, 0.96, 0.92) * spec * uReflect * 0.14;

        gl_FragColor = vec4(col, 1.0);
        #include <tonemapping_fragment>
        #include <colorspace_fragment>
      }
    `,
  });
  mat.extensions = { derivatives: true };
  // Keep emissive pixels crisp instead of muddy gray under scene tone-mapping.
  mat.toneMapped = false;
  return mat;
}
