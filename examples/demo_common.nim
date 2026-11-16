## Общее для примеров: геометрия, процедурный шум, материалы, камера, окно.
##
## Модуль ничего не знает про конкретную сцену: кубик на платформе и телевизор
## с вращающимся кубом собираются из одних и тех же кирпичей. Карты материалов
## не читаются с диска, а генерируются в памяти, поэтому любой пример
## собирается и запускается одной командой, без папки с ассетами.
##
## Текстуры бесшовные: весь шум периодичен по [0, 1]^2, поэтому повторение
## карты по UV не даёт видимых швов.

import std/[math, os, strutils, times]

import nimwindow
import nimmedia

const
  VertexFloats* = 8
    ## Одна вершина: позиция (3), нормаль (3), UV (2).
  VertexStride* = VertexFloats * sizeof(float32)

# ---------------------------------------------------------------------------
# Геометрия
# ---------------------------------------------------------------------------

type
  Mesh* = object
    vertices*: seq[float32]
    indices*: seq[uint16]
    vertexBuffer*: Buffer
    indexBuffer*: Buffer
    indexCount*: int

proc addFace*(m: var Mesh; center, tangent, bitangent, normal: Vec3;
              halfT, halfB: float32; uvScale: float32) =
  ## Добавляет прямоугольную грань.
  ##
  ## Углы обходятся против часовой стрелки, если смотреть с конца нормали:
  ## (tangent, bitangent, normal) — правая тройка, поэтому такой обход
  ## получается автоматически для любой грани коробки.
  let corners = [(-1.0'f32, -1.0'f32), (1.0'f32, -1.0'f32),
                 (1.0'f32, 1.0'f32), (-1.0'f32, 1.0'f32)]
  let base = uint16(m.vertices.len div VertexFloats)
  for (cu, cv) in corners:
    let p = center + tangent * (cu * halfT) + bitangent * (cv * halfB)
    # UV пропорциональны размеру грани: тексели на платформе и на кубике
    # получаются одинаковой плотности, и текстура не растягивается.
    let u = (cu * 0.5'f32 + 0.5'f32) * (halfT * 2.0'f32) * uvScale
    let v = (0.5'f32 - cv * 0.5'f32) * (halfB * 2.0'f32) * uvScale
    m.vertices.add [p.x, p.y, p.z, normal.x, normal.y, normal.z, u, v]
  m.indices.add [base, base + 1, base + 2, base, base + 2, base + 3]

proc buildBox*(half: Vec3; uvScale: float32): Mesh =
  ## Коробка с центром в начале координат.
  ##
  ## У каждой грани свои вершины: общие углы не переиспользуются, потому что
  ## нормаль и координаты текстуры на гранях разные.
  let (hx, hy, hz) = (half.x, half.y, half.z)
  let x = vec3(1.0'f32, 0.0'f32, 0.0'f32)
  let y = vec3(0.0'f32, 1.0'f32, 0.0'f32)
  let zAxis = vec3(0.0'f32, 0.0'f32, 1.0'f32)
  result.addFace(vec3(hx, 0, 0), -zAxis, y, x, hz, hy, uvScale)
  result.addFace(vec3(-hx, 0, 0), zAxis, y, -x, hz, hy, uvScale)
  result.addFace(vec3(0, 0, hz), x, y, zAxis, hx, hy, uvScale)
  result.addFace(vec3(0, 0, -hz), -x, y, -zAxis, hx, hy, uvScale)
  result.addFace(vec3(0, hy, 0), x, -zAxis, y, hx, hz, uvScale)
  result.addFace(vec3(0, -hy, 0), x, zAxis, -y, hx, hz, uvScale)

proc upload*(mesh: var Mesh; device: Device; name: string) =
  ## Кладёт меш в буферы устройства.
  mesh.indexCount = mesh.indices.len
  mesh.vertexBuffer = device.newBuffer(
    bkVertex, buStatic, size = mesh.vertices.len * sizeof(float32),
    stride = VertexStride, data = unsafeAddr mesh.vertices[0],
    name = name & "-vertices")
  mesh.indexBuffer = device.newBuffer(
    bkIndex, buStatic, size = mesh.indices.len * sizeof(uint16),
    data = unsafeAddr mesh.indices[0], name = name & "-indices")

# ---------------------------------------------------------------------------
# Процедурный шум
# ---------------------------------------------------------------------------

proc hashU32(x: uint32): uint32 =
  ## Перемешивание битов: дешёвый детерминированный хеш.
  var h = x
  h = h xor (h shr 16)
  h = h * 0x7feb352d'u32
  h = h xor (h shr 15)
  h = h * 0x846ca68b'u32
  h = h xor (h shr 16)
  h

proc hash2(x, y: int32): uint32 =
  hashU32(uint32(x) * 1973'u32 + uint32(y) * 9277'u32 + 26699'u32)

proc rand01(x, y: int32): float32 =
  ## Случайное число [0, 1) по целочисленной решётке.
  float32(hash2(x, y) and 0x00FF_FFFF'u32) / 16777216.0'f32

proc sstep(a, b, x: float32): float32 =
  ## Сглаженный переход: 0 при x <= a, 1 при x >= b.
  let t = nimmedia.clamp((x - a) / (b - a), 0.0'f32, 1.0'f32)
  t * t * (3.0'f32 - 2.0'f32 * t)

proc lerpf(a, b, t: float32): float32 = a + (b - a) * t

proc wrapIndex(v, period: int32): int32 =
  ## Остаток по модулю с положительным результатом.
  ((v mod period) + period) mod period

proc valueNoise(px, py: float32; period: int32): float32 =
  ## Периодический value-noise.
  ##
  ## Решётка замыкается по модулю period, поэтому шум бесшовно повторяется
  ## на всей карте: именно это делает текстуры тайловыми.
  let x0 = floor(px).int32
  let y0 = floor(py).int32
  let fx = px - float32(x0)
  let fy = py - float32(y0)
  let ix = x0
  let iy = y0
  let sx = fx * fx * (3.0'f32 - 2.0'f32 * fx)
  let sy = fy * fy * (3.0'f32 - 2.0'f32 * fy)
  let a = rand01(wrapIndex(ix, period), wrapIndex(iy, period))
  let b = rand01(wrapIndex(ix + 1, period), wrapIndex(iy, period))
  let c = rand01(wrapIndex(ix, period), wrapIndex(iy + 1, period))
  let d = rand01(wrapIndex(ix + 1, period), wrapIndex(iy + 1, period))
  lerpf(lerpf(a, b, sx), lerpf(c, d, sx), sy)

proc fbm(px, py: float32; freq: int32; octaves: int): float32 =
  ## Сумма октав шума.
  ##
  ## px и py — координаты в [0, 1); множители на каждом входе должны быть
  ## целыми, иначе карта перестанет замыкаться по краям.
  var amp = 0.5'f32
  var f = freq
  var sum = 0.0'f32
  var norm = 0.0'f32
  for _ in 0 ..< octaves:
    sum += amp * valueNoise(px * float32(f), py * float32(f), f)
    norm += amp
    amp *= 0.5'f32
    f *= 2
  sum / norm

proc voronoi(px, py: float32; cells: int32): (float32, float32, uint32) =
  ## Периодическая диаграмма Вороного (плиты камня).
  ##
  ## Возвращает расстояния до ближайшей и второй по близости точки-фичи и
  ## хеш ближайшей ячейки. Разность (d2 - d1) равна нулю ровно на границе
  ## между плитами — по ней и рисуется шов.
  let x = px * float32(cells)
  let y = py * float32(cells)
  let cx = floor(x).int32
  let cy = floor(y).int32
  var d1 = 1e9'f32
  var d2 = 1e9'f32
  var id = 0'u32
  for oy in -1 .. 1:
    for ox in -1 .. 1:
      # Заворот по модулю period: соседняя точка-фича на краю карты — это
      # та же точка с противоположной стороны, поэтому швы бесшовные.
      let gx = wrapIndex(cx + int32(ox), cells)
      let gy = wrapIndex(cy + int32(oy), cells)
      let fx = float32(cx + ox) + 0.15'f32 + 0.70'f32 * rand01(gx, gy)
      let fy = float32(cy + oy) + 0.15'f32 + 0.70'f32 * rand01(gx + 71, gy + 13)
      let dx = fx - x
      let dy = fy - y
      let d = sqrt(dx * dx + dy * dy)
      if d < d1:
        d2 = d1
        d1 = d
        id = hash2(gx, gy)
      elif d < d2:
        d2 = d
  (d1, d2, id)

proc heightToNormal(height: seq[float32]; size, x, y: int;
                    slopeScale: float32): (float32, float32, float32) =
  ## Нормаль из карты высот: центральные разности с заворотом по краям.
  ##
  ## Заворот обязателен: карта тайловая, и без него по краям текстуры
  ## появилась бы рамка из неверных нормалей.
  ##
  ## slopeScale — это во сколько раз перепад высоты (в единицах карты) больше
  ## расстояния между соседними текселями в мире: наклон = dh/dx, и брать его
  ## «как есть» нельзя — нормали ушли бы почти в горизонт и поверхность
  ## превратилась бы в чёрно-белый шум.
  let sx = size
  let xl = (x - 1 + sx) mod sx
  let xr = (x + 1) mod sx
  let yu = (y - 1 + sx) mod sx
  let yd = (y + 1) mod sx
  let dhx = (height[y * sx + xr] - height[y * sx + xl]) * 0.5'f32 * slopeScale
  let dhy = (height[yd * sx + x] - height[yu * sx + x]) * 0.5'f32 * slopeScale
  let n = normalize(vec3(-dhx, -dhy, 1.0'f32))
  (n.x, n.y, n.z)

# ---------------------------------------------------------------------------
# Материалы
# ---------------------------------------------------------------------------

type
  MaterialTextures* = object
    ## Три карты одного материала ещё в памяти процессора.
    size*: int
    name*: string
    albedo*: seq[byte]
    normal*: seq[byte]
    orm*: seq[byte]

  Material* = object
    ## Материал на устройстве: три текстуры для PBR-шейдера.
    name*: string
    albedo*: Texture
    normal*: Texture
    orm*: Texture

proc setPixel(pixels: var seq[byte]; size, x, y: int;
              r, g, b, a: float32) =
  let offset = (y * size + x) * 4
  pixels[offset] = byte(nimmedia.clamp(r, 0.0'f32, 1.0'f32) * 255.0'f32)
  pixels[offset + 1] = byte(nimmedia.clamp(g, 0.0'f32, 1.0'f32) * 255.0'f32)
  pixels[offset + 2] = byte(nimmedia.clamp(b, 0.0'f32, 1.0'f32) * 255.0'f32)
  pixels[offset + 3] = byte(nimmedia.clamp(a, 0.0'f32, 1.0'f32) * 255.0'f32)

proc buildWood*(size: int): MaterialTextures =
  ## Дерево: доски с волокнами и щелями между ними.
  ##
  ## Высота доски считается один раз и потом переиспользуется: из неё берутся
  ## и нормаль, и затенение в щелях. Так все три карты описывают один и тот
  ## же рельеф и не расходятся между собой.
  result.size = size
  result.name = "wood"
  result.albedo = newSeq[byte](size * size * 4)
  result.normal = newSeq[byte](size * size * 4)
  result.orm = newSeq[byte](size * size * 4)

  const planks = 5.0'f32
  let plankCount = int32(planks)
  var lambert = newSeq[float32](size * size)
  var height = newSeq[float32](size * size)

  for y in 0 ..< size:
    let v = float32(y) / float32(size)
    let pv = v * planks
    let plank = floor(pv).int32
    let local = pv - float32(plank)
    let plankId = wrapIndex(plank, plankCount)
    # Щель: 0 в глубине паза, 1 на поверхности доски.
    let groove = sstep(0.0'f32, 0.035'f32, min(local, 1.0'f32 - local))
    # Каждая доска чуть своего оттенка — иначе 5 одинаковых полос.
    let tint = 0.85'f32 + 0.3'f32 * rand01(plankId, 3)
    for x in 0 ..< size:
      let u = float32(x) / float32(size)
      # Волокна: шум вытянут вдоль доски (по u) и частый поперёк (по v).
      let fibers = fbm(u * 2.0'f32, v * 24.0'f32, 6, 3)
      let rings = fbm(u * 1.0'f32, v * 8.0'f32, 4, 2)
      let grain = fibers * 0.65'f32 + rings * 0.35'f32
      # Мелкая щетина поверх волокон.
      let bristle = valueNoise(u * 256.0'f32, v * 512.0'f32, 256)
      let h = groove * (0.55'f32 + 0.45'f32 * grain) +
              0.06'f32 * bristle
      height[y * size + x] = h

      # Цвет: орех со светлыми волокнами.
      #
      # Значения — в sRGB, как их задал бы художник в редакторе: текстура
      # создаётся с форматом sRGB, и видеокарта сама переведёт её в линейное
      # пространство при выборке. Записать сюда линейные числа (0.05–0.2) —
      # значит получить почти чёрное дерево: 0.05 в sRGB — это 0.003 линейных.
      let light = 0.30'f32 + 0.55'f32 * grain + 0.10'f32 * bristle
      var r = tint * lerpf(0.20'f32, 0.56'f32, light)
      var g = tint * lerpf(0.115'f32, 0.355'f32, light)
      var b = tint * lerpf(0.065'f32, 0.205'f32, light)
      # Щель темнее доски: до неё не достаёт свет.
      let gap = lerpf(0.45'f32, 1.0'f32, groove)
      r *= gap
      g *= gap
      b *= gap
      result.albedo.setPixel(size, x, y, r, g, b, 1.0'f32)

      let ao = lerpf(0.35'f32, 0.92'f32, groove) * (0.92'f32 + 0.08'f32 * grain)
      # Дерево без лака: шероховатость высокая, металличность нулевая.
      let rough = 0.62'f32 - 0.12'f32 * grain + 0.03'f32 * bristle
      result.orm.setPixel(size, x, y, ao, rough, 0.0'f32, 1.0'f32)

  for y in 0 ..< size:
    for x in 0 ..< size:
      let (nx, ny, nz) = heightToNormal(height, size, x, y, 1.3'f32)
      result.normal.setPixel(size, x, y, nx * 0.5'f32 + 0.5'f32,
                             ny * 0.5'f32 + 0.5'f32, nz, 1.0'f32)

proc buildStone*(size: int): MaterialTextures =
  ## Камень: плиты мощения с раствором в швах.
  result.size = size
  result.name = "stone"
  result.albedo = newSeq[byte](size * size * 4)
  result.normal = newSeq[byte](size * size * 4)
  result.orm = newSeq[byte](size * size * 4)

  var height = newSeq[float32](size * size)
  for y in 0 ..< size:
    let v = float32(y) / float32(size)
    for x in 0 ..< size:
      let u = float32(x) / float32(size)
      let (d1, d2, cellId) = voronoi(u, v, 4)
      # Шов: (d2 - d1) мало у границы между плитами.
      let seam = sstep(0.02'f32, 0.11'f32, d2 - d1)
      let cellTone = rand01(int32(cellId and 0xFF'u32), int32((cellId shr 8) and 0xFF'u32))
      let mottle = fbm(u, v, 16, 4)
      let speck = valueNoise(u * 512.0'f32, v * 512.0'f32, 512)
      # Поверхность плиты чуть выпуклая, в шве — провал.
      let dome = 1.0'f32 - nimmedia.clamp(d1 * 1.8'f32, 0.0'f32, 1.0'f32)
      let h = seam * (0.75'f32 + 0.25'f32 * dome) + 0.12'f32 * mottle
      height[y * size + x] = h

      var gray = 0.30'f32 + 0.18'f32 * cellTone + 0.16'f32 * mottle +
                 0.05'f32 * speck
      gray *= lerpf(0.22'f32, 1.0'f32, seam)
      # Слегка тёплый оттенок, чтобы камень не выглядел пластиком.
      result.albedo.setPixel(size, x, y, gray * 1.03'f32, gray,
                             gray * 0.96'f32, 1.0'f32)

      let ao = lerpf(0.55'f32, 1.0'f32, seam) * (0.85'f32 + 0.15'f32 * mottle)
      let rough = lerpf(0.95'f32, 0.66'f32, seam) + 0.08'f32 * speck
      result.orm.setPixel(size, x, y, ao, rough, 0.0'f32, 1.0'f32)

  for y in 0 ..< size:
    for x in 0 ..< size:
      let (nx, ny, nz) = heightToNormal(height, size, x, y, 1.8'f32)
      result.normal.setPixel(size, x, y, nx * 0.5'f32 + 0.5'f32,
                             ny * 0.5'f32 + 0.5'f32, nz, 1.0'f32)

proc upload*(device: Device; data: MaterialTextures): Material =
  ## Создаёт текстуры материала на устройстве.
  ##
  ## Albedo — в sRGB: видеокарта сама переводит его в линейное пространство
  ## при выборке, и шейдер работает с линейными цветами. Карты нормалей и
  ## ORM — обычные числа, их переводить нельзя.
  result.name = data.name
  result.albedo = device.newTexture(
    TextureDesc(width: data.size, height: data.size, format: tfRGBA8Srgb,
                usage: {tuSampled}, mipLevels: 1),
    data = unsafeAddr data.albedo[0], name = data.name & "-albedo")
  result.normal = device.newTexture(
    TextureDesc(width: data.size, height: data.size, format: tfRGBA8,
                usage: {tuSampled}, mipLevels: 1),
    data = unsafeAddr data.normal[0], name = data.name & "-normal")
  result.orm = device.newTexture(
    TextureDesc(width: data.size, height: data.size, format: tfRGBA8,
                usage: {tuSampled}, mipLevels: 1),
    data = unsafeAddr data.orm[0], name = data.name & "-orm")

# ---------------------------------------------------------------------------
# Камера
# ---------------------------------------------------------------------------
#
# Камера живёт здесь, а не в сцене: она нужна и кубику на платформе, и
# телевизору. Точка взгляда и дистанция задаются при создании.

type
  OrbitCamera* = object
    ## Камера, вращающаяся вокруг точки: мышь — поворот, колесо — наезд.
    target*: Vec3
    yaw*, pitch*, distance*: float32
    fov*: float32
    dragging*: bool
    lastX*, lastY*: int32

proc orbit*(target: Vec3; yaw, pitch, distance: float32;
            fov = radians(45.0'f32)): OrbitCamera =
  ## Камера с заданной точкой взгляда.
  ##
  ## yaw и pitch — в радианах: yaw отсчитывается от +Z к +X, pitch — вверх
  ## от горизонта. Границы наклона те же, что и у мыши, — чтобы камера,
  ## созданная программно, не «дёргалась» при первом же движении мыши.
  OrbitCamera(target: target, yaw: yaw,
              pitch: nimmedia.clamp(pitch, radians(2.0'f32),
                                    radians(72.0'f32)),
              distance: distance, fov: fov, lastX: -1, lastY: -1)

proc eye*(c: OrbitCamera): Vec3 =
  let cp = cos(c.pitch)
  let sp = sin(c.pitch)
  let cy = cos(c.yaw)
  let sy = sin(c.yaw)
  c.target + vec3(cp * sy, sp, cp * cy) * c.distance

proc view*(c: OrbitCamera): Mat4 =
  lookAt(c.eye, c.target, vec3(0.0'f32, 1.0'f32, 0.0'f32))

proc projection*(c: OrbitCamera; width, height: int32): Mat4 =
  let aspect = if height > 0: float32(width) / float32(height) else: 1.0'f32
  perspective(c.fov, aspect, 0.1'f32, 120.0'f32)

proc drag*(c: var OrbitCamera; win: Window) =
  ## Вращение и наезд камеры мышью.
  ##
  ## Вызывать после pollEvents: состояние кнопок живёт один кадр.
  if win == nil: return
  if mouseDown[0]:
    if c.dragging and c.lastX >= 0:
      let dx = float32(mouseX - c.lastX)
      let dy = float32(mouseY - c.lastY)
      c.yaw -= dx * 0.007'f32
      c.pitch = nimmedia.clamp(c.pitch + dy * 0.005'f32,
                               radians(2.0'f32), radians(72.0'f32))
    c.lastX = mouseX
    c.lastY = mouseY
    c.dragging = true
  else:
    c.dragging = false
    c.lastX = -1
    c.lastY = -1
  if scrollDelta != 0.0'f32:
    c.distance = nimmedia.clamp(
      c.distance * (1.0'f32 - scrollDelta * 0.12'f32), 3.5'f32, 20.0'f32)

# ---------------------------------------------------------------------------
# Пути и цикл кадра
# ---------------------------------------------------------------------------

proc nativeWindow*(win: Window): NativeWindow =
  ## Дескриптор окна в терминах Nimedia: библиотека не знает про NimWindow.
  NativeWindow(handle: win.hwnd, hdc: win.hdc,
               width: win.width, height: win.height)

proc shaderPath*(name: string): string =
  ## Путь к шейдеру: пример ищет его и из корня проекта, и из examples/.
  for candidate in [currentSourcePath().parentDir / "shaders" / name,
                    "examples" / "shaders" / name,
                    "shaders" / name]:
    if fileExists(candidate):
      return candidate
  currentSourcePath().parentDir / "shaders" / name

proc runLoop*(win: Window; device: Device; title: string;
              draw: proc(time: float32); maxFrames = 0) =
  ## Цикл кадра: события, рисование, показ.
  ##
  ## Первые кадры окно отдаёт с нулевой клиентской областью — такой кадр
  ## пропускается: буфер обмена нулевого размера D3D11 создать не даст.
  let start = epochTime()
  var lastTitle = start
  var framesSinceTitle = 0
  var frame = 0
  while not win.closeRequested:
    win.pollEvents()
    if win.closeRequested: break
    if keyPressed[VK_ESCAPE]: break
    if win.width <= 0 or win.height <= 0:
      sleep(10)
      continue
    if win.width != device.width or win.height != device.height:
      device.resize(win.width, win.height)
    draw(float32(epochTime() - start))
    inc frame
    inc framesSinceTitle
    let now = epochTime()
    if now - lastTitle >= 1.0:
      let fps = float64(framesSinceTitle) / (now - lastTitle)
      win.setTitle(title & " · " & formatFloat(fps, ffDecimal, 0) & " FPS")
      lastTitle = now
      framesSinceTitle = 0
    if maxFrames > 0 and frame >= maxFrames: break
