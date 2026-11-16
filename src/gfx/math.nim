## Математика для приложений: векторы, матрицы, преобразования.
##
## Модуль маленький намеренно: ядро графической библиотеки не навязывает
## приложению математическую библиотеку, но примерам и большинству игр нужны
## ровно эти операции, и писать их в каждом примере заново бессмысленно.
##
## Матрицы хранятся по столбцам (column-major) — так же, как их ждут
## OpenGL и Vulkan, и так же, как их принято передавать в шейдер по memory
## layout. Direct3D 11 получает ту же память с транспонированием в
## бэкенде, поэтому приложение всегда работает с одним форматом.

import std/math

type
  Vec2* = object
    x*, y*: float32

  Vec3* = object
    x*, y*, z*: float32

  Vec4* = object
    x*, y*, z*, w*: float32

  Mat4* = object
    ## Матрица 4x4 по столбцам: m[column][row].
    m*: array[4, array[4, float32]]

  Quat* = object
    ## Кватернион вращения: xyz — ось, w — косинус половины угла.
    x*, y*, z*, w*: float32

# ---------------------------------------------------------------------------
# Векторы
# ---------------------------------------------------------------------------

proc vec2*(x, y: float32): Vec2 = Vec2(x: x, y: y)
proc vec3*(x, y, z: float32): Vec3 = Vec3(x: x, y: y, z: z)
proc vec4*(x, y, z, w: float32): Vec4 = Vec4(x: x, y: y, z: z, w: w)

proc `+`*(a, b: Vec2): Vec2 = vec2(a.x + b.x, a.y + b.y)
proc `-`*(a, b: Vec2): Vec2 = vec2(a.x - b.x, a.y - b.y)
proc `*`*(a: Vec2; s: float32): Vec2 = vec2(a.x * s, a.y * s)

proc `+`*(a, b: Vec3): Vec3 = vec3(a.x + b.x, a.y + b.y, a.z + b.z)
proc `-`*(a, b: Vec3): Vec3 = vec3(a.x - b.x, a.y - b.y, a.z - b.z)
proc `*`*(a: Vec3; s: float32): Vec3 = vec3(a.x * s, a.y * s, a.z * s)
proc `*`*(s: float32; a: Vec3): Vec3 = a * s
proc `-`*(a: Vec3): Vec3 = vec3(-a.x, -a.y, -a.z)

proc `+`*(a, b: Vec4): Vec4 = vec4(a.x + b.x, a.y + b.y, a.z + b.z, a.w + b.w)
proc `-`*(a, b: Vec4): Vec4 = vec4(a.x - b.x, a.y - b.y, a.z - b.z, a.w - b.w)
proc `*`*(a: Vec4; s: float32): Vec4 = vec4(a.x * s, a.y * s, a.z * s, a.w * s)

proc dot*(a, b: Vec3): float32 = a.x * b.x + a.y * b.y + a.z * b.z

proc cross*(a, b: Vec3): Vec3 =
  ## Векторное произведение: нормаль к плоскости a и b.
  vec3(a.y * b.z - a.z * b.y,
       a.z * b.x - a.x * b.z,
       a.x * b.y - a.y * b.x)

proc length*(a: Vec3): float32 = sqrt(dot(a, a))

proc normalize*(a: Vec3): Vec3 =
  ## Единичный вектор того же направления. Нулевой вектор остаётся нулевым.
  let len = length(a)
  if len <= 1e-8'f32: return a
  a * (1.0'f32 / len)

# ---------------------------------------------------------------------------
# Матрицы
# ---------------------------------------------------------------------------

proc identity*(): Mat4 =
  ## Единичная матрица.
  result.m[0][0] = 1.0'f32
  result.m[1][1] = 1.0'f32
  result.m[2][2] = 1.0'f32
  result.m[3][3] = 1.0'f32

proc `*`*(a, b: Mat4): Mat4 =
  ## Произведение матриц: (a * b) применяется как «сначала b, потом a».
  for c in 0 .. 3:
    for r in 0 .. 3:
      var sum = 0.0'f32
      for k in 0 .. 3:
        sum += a.m[k][r] * b.m[c][k]
      result.m[c][r] = sum

proc `*`*(a: Mat4; v: Vec4): Vec4 =
  ## Умножение матрицы на вектор-столбец.
  result.x = a.m[0][0] * v.x + a.m[1][0] * v.y + a.m[2][0] * v.z + a.m[3][0] * v.w
  result.y = a.m[0][1] * v.x + a.m[1][1] * v.y + a.m[2][1] * v.z + a.m[3][1] * v.w
  result.z = a.m[0][2] * v.x + a.m[1][2] * v.y + a.m[2][2] * v.z + a.m[3][2] * v.w
  result.w = a.m[0][3] * v.x + a.m[1][3] * v.y + a.m[2][3] * v.z + a.m[3][3] * v.w

proc transpose*(a: Mat4): Mat4 =
  ## Транспонирование: бэкенд Direct3D 11 передаёт шейдеру именно её.
  for c in 0 .. 3:
    for r in 0 .. 3:
      result.m[c][r] = a.m[r][c]

proc translation*(v: Vec3): Mat4 =
  ## Перенос.
  result = identity()
  result.m[3][0] = v.x
  result.m[3][1] = v.y
  result.m[3][2] = v.z

proc scaling*(s: Vec3): Mat4 =
  ## Масштаб по осям.
  result = identity()
  result.m[0][0] = s.x
  result.m[1][1] = s.y
  result.m[2][2] = s.z

proc rotation*(axis: Vec3; angle: float32): Mat4 =
  ## Вращение вокруг оси на угол в радианах (правая система, против часовой
  ## стрелки, если смотреть с конца оси).
  let a = normalize(axis)
  let c = cos(angle)
  let s = sin(angle)
  let t = 1.0'f32 - c
  result = identity()
  result.m[0][0] = t * a.x * a.x + c
  result.m[0][1] = t * a.x * a.y + s * a.z
  result.m[0][2] = t * a.x * a.z - s * a.y
  result.m[1][0] = t * a.x * a.y - s * a.z
  result.m[1][1] = t * a.y * a.y + c
  result.m[1][2] = t * a.y * a.z + s * a.x
  result.m[2][0] = t * a.x * a.z + s * a.y
  result.m[2][1] = t * a.y * a.z - s * a.x
  result.m[2][2] = t * a.z * a.z + c

proc rotationX*(angle: float32): Mat4 = rotation(vec3(1, 0, 0), angle)
proc rotationY*(angle: float32): Mat4 = rotation(vec3(0, 1, 0), angle)
proc rotationZ*(angle: float32): Mat4 = rotation(vec3(0, 0, 1), angle)

proc lookAt*(eye, center, up: Vec3): Mat4 =
  ## Матрица вида «камера в eye смотрит в center».
  let f = normalize(center - eye)
  let s = normalize(cross(f, up))
  let u = cross(s, f)
  result = identity()
  result.m[0][0] = s.x
  result.m[1][0] = s.y
  result.m[2][0] = s.z
  result.m[0][1] = u.x
  result.m[1][1] = u.y
  result.m[2][1] = u.z
  result.m[0][2] = -f.x
  result.m[1][2] = -f.y
  result.m[2][2] = -f.z
  result.m[3][0] = -dot(s, eye)
  result.m[3][1] = -dot(u, eye)
  result.m[3][2] = dot(f, eye)

proc perspective*(fovY, aspect, nearPlane, farPlane: float32): Mat4 =
  ## Перспективная проекция для depth range [0, 1] — как в Direct3D и
  ## Vulkan. OpenGL-бэкенд сам переводит её в [-1, 1].
  let f = 1.0'f32 / tan(fovY * 0.5'f32)
  result = identity()
  result.m[0][0] = f / aspect
  result.m[1][1] = f
  result.m[2][2] = farPlane / (nearPlane - farPlane)
  result.m[2][3] = -1.0'f32
  result.m[3][2] = (nearPlane * farPlane) / (nearPlane - farPlane)
  result.m[3][3] = 0.0'f32

proc orthographic*(left, right, bottom, top, nearPlane, farPlane: float32): Mat4 =
  ## Ортографическая проекция для depth range [0, 1].
  result = identity()
  result.m[0][0] = 2.0'f32 / (right - left)
  result.m[1][1] = 2.0'f32 / (top - bottom)
  result.m[2][2] = 1.0'f32 / (nearPlane - farPlane)
  result.m[3][0] = -(right + left) / (right - left)
  result.m[3][1] = -(top + bottom) / (top - bottom)
  result.m[3][2] = nearPlane / (nearPlane - farPlane)

proc `$`*(m: Mat4): string =
  ## Матрица по строкам — так её удобно читать в отладочном выводе.
  for r in 0 .. 3:
    for c in 0 .. 3:
      if c > 0: result.add "  "
      result.add $m.m[c][r]
    if r < 3: result.add "\n"

# ---------------------------------------------------------------------------
# Кватернионы и углы
# ---------------------------------------------------------------------------

proc quatFromAxisAngle*(axis: Vec3; angle: float32): Quat =
  ## Кватернион поворота вокруг оси.
  let a = normalize(axis)
  let half = angle * 0.5'f32
  let s = sin(half)
  Quat(x: a.x * s, y: a.y * s, z: a.z * s, w: cos(half))

proc normalize*(q: Quat): Quat =
  ## Единичный кватернион: только такие задают вращение.
  let len = sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
  if len <= 1e-8'f32: return Quat(w: 1.0'f32)
  Quat(x: q.x / len, y: q.y / len, z: q.z / len, w: q.w / len)

proc `*`*(a, b: Quat): Quat =
  ## Композиция поворотов: сначала b, затем a.
  Quat(x: a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
       y: a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
       z: a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
       w: a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z)

proc toMat4*(q: Quat): Mat4 =
  ## Матрица вращения из кватерниона.
  let n = normalize(q)
  result = identity()
  result.m[0][0] = 1.0'f32 - 2.0'f32 * (n.y * n.y + n.z * n.z)
  result.m[0][1] = 2.0'f32 * (n.x * n.y + n.z * n.w)
  result.m[0][2] = 2.0'f32 * (n.x * n.z - n.y * n.w)
  result.m[1][0] = 2.0'f32 * (n.x * n.y - n.z * n.w)
  result.m[1][1] = 1.0'f32 - 2.0'f32 * (n.x * n.x + n.z * n.z)
  result.m[1][2] = 2.0'f32 * (n.y * n.z + n.x * n.w)
  result.m[2][0] = 2.0'f32 * (n.x * n.z + n.y * n.w)
  result.m[2][1] = 2.0'f32 * (n.y * n.z - n.x * n.w)
  result.m[2][2] = 1.0'f32 - 2.0'f32 * (n.x * n.x + n.y * n.y)

const Pi* = 3.141592653589793
  ## Число пи.

proc radians*(degrees: float32): float32 = degrees * (float32(Pi) / 180.0'f32)
proc degrees*(radians: float32): float32 = radians * (180.0'f32 / float32(Pi))

proc clamp*(value, low, high: float32): float32 =
  ## Ограничение значения отрезком.
  if value < low: low
  elif value > high: high
  else: value
