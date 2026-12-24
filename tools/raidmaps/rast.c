// top-down raster of triangles: gcc -O3 -march=native -shared -fPIC -o rast.so rast.c -lm
#include <math.h>
#include <stdint.h>
// v: n*3 floats (px, py, z); t: m*3 ints; out z (h*w, start at -1e9), id (h*w int32); mode 0: highest kept, 1: lowest kept
void rast(const float *v, const int32_t *t, const int32_t *ids, int m, float *z, int32_t *id, int w, int h, int mode) {
  for (int k = 0; k < m; k++) {
    const float *a = v + 3 * t[3 * k], *b = v + 3 * t[3 * k + 1], *c = v + 3 * t[3 * k + 2];
    float x0 = fminf(a[0], fminf(b[0], c[0])), x1 = fmaxf(a[0], fmaxf(b[0], c[0]));
    float y0 = fminf(a[1], fminf(b[1], c[1])), y1 = fmaxf(a[1], fmaxf(b[1], c[1]));
    int ix0 = (int)ceilf(x0 - 0.5f), ix1 = (int)floorf(x1 - 0.5f), iy0 = (int)ceilf(y0 - 0.5f), iy1 = (int)floorf(y1 - 0.5f);
    if (ix0 < 0) ix0 = 0; if (iy0 < 0) iy0 = 0; if (ix1 >= w) ix1 = w - 1; if (iy1 >= h) iy1 = h - 1;
    float d = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1]);
    if (fabsf(d) < 1e-9f) continue;
    for (int y = iy0; y <= iy1; y++) for (int x = ix0; x <= ix1; x++) {
      float px = x + 0.5f, py = y + 0.5f;
      float u = ((px - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (py - a[1])) / d;
      float s = ((b[0] - a[0]) * (py - a[1]) - (px - a[0]) * (b[1] - a[1])) / d;
      if (u < -1e-4f || s < -1e-4f || u + s > 1.0001f) continue;
      float zz = a[2] + u * (b[2] - a[2]) + s * (c[2] - a[2]);
      float *q = z + (long)y * w + x;
      if (id[(long)y * w + x] < 0 || (mode == 0 ? zz > *q : zz < *q)) { *q = zz; id[(long)y * w + x] = ids[k]; }
    }
  }
}
// flood over heights: from seeds, a neighbour cell reached where the step is no more than up (yards), down no more than dn
long flood(const float *z, const uint8_t *ok, uint8_t *seen, int32_t *stack, long top, int w, int h, float up, float dn) {
  long n = 0;
  while (top > 0) {
    int32_t p = stack[--top]; n++;
    int x = p % w, y = p / w;
    for (int k = 0; k < 4; k++) {
      int xx = x + (k == 0) - (k == 1), yy = y + (k == 2) - (k == 3);
      if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
      long q = (long)yy * w + xx;
      if (seen[q] || !ok[q]) continue;
      float d = z[q] - z[p];
      if (d > up || d < -dn) continue;
      seen[q] = 1; stack[top++] = (int32_t)q;
    }
  }
  return n;
}
