## Сцена с телевизором: корпус, экран и кубик внутри экрана.
##
## Кубик на экране — не анимация текстуры, а настоящий второй проход: сцена
## рисуется в отдельную текстуру (render to texture), и эта текстура
## натягивается на плоскость экрана. Поэтому кубик можно заменить чем угодно —
## другой сценой, отражением комнаты, — и шейдер телевизора об этом не узнает.
##
## Порядок в кадре:
##
## 1. проход в текстуру: кубик вращается на «экране»;
## 2. проход в окно: корпус телевизора с этой текстурой на экране.

import nimmedia
import demo_common
export demo_common

const
  ScreenTextureSize* = 1024
    ## Разрешение кадра внутри телевизора. Квадрат одинаково годится и для
    ## широкого экрана, и для почти квадратного: UV растягиваются по
    ## плоскости экрана.

# ---------------------------------------------------------------------------
# Униформа
# ---------------------------------------------------------------------------
#
# Поля — только float4 и float4x4: такое выравнивание одинаково в HLSL и в
# std140, поэтому блок не пришлось бы менять при переносе на OpenGL/Vulkan.

type
  TvUniforms* = object
    layout*: UniformLayout
    bytes*: seq[byte]

  TvParams* = object
    viewProj*: Mat4
    model*: Mat4
    cameraPos*: Vec3
    lightDir*: Vec3
    material*: float32
      ## 0 — корпус, 1 — экран.
    time*: float32

proc initTvUniforms*(): TvUniforms =
  TvUniforms(layout: uniformLayout(
    "viewProjM", "modelM", "cameraPos4", "lightDir4", "material4",
    "screenTint4"))

proc pack*(u: var TvUniforms; p: TvParams; tint: Vec3) =
  u.bytes = packUniforms(u.layout,
    m4("viewProjM", p.viewProj),
    m4("modelM", p.model),
    f4("cameraPos4", p.cameraPos.x, p.cameraPos.y, p.cameraPos.z, 1.0'f32),
    f4("lightDir4", p.lightDir.x, p.lightDir.y, p.lightDir.z, 1.0'f32),
    f4("material4", p.material, p.time, 0.0'f32, 0.0'f32),
    f4("screenTint4", tint.x, tint.y, tint.z, 1.0'f32))

type
  CubeUniforms* = object
    ## Блок униформы для сцены внутри телевизора.
    layout*: UniformLayout
    bytes*: seq[byte]

  CubeParams* = object
    viewProj*: Mat4
    model*: Mat4
    eye*: Vec3

proc initCubeUniforms*(): CubeUniforms =
  CubeUniforms(layout: uniformLayout("viewProjM", "modelM", "eye4", "tint4"))

proc pack*(u: var CubeUniforms; p: CubeParams; tint: Vec3) =
  ## tint — подсветка экрана: им кубик красится снизу, чтобы не был плоским.
  u.bytes = packUniforms(u.layout,
    m4("viewProjM", p.viewProj),
    m4("modelM", p.model),
    f4("eye4", p.eye.x, p.eye.y, p.eye.z, 1.0'f32),
    f4("tint4", tint.x, tint.y, tint.z, 1.0'f32))

# ---------------------------------------------------------------------------
# Геометрия телевизора
# ---------------------------------------------------------------------------

proc addQuad(m: var Mesh; center, tangent, bitangent, normal: Vec3;
             halfT, halfB: float32; uv: array[4, (float32, float32)]) =
  ## Четырёхугольник с явными координатами текстуры.
  ##
  ## addFace из demo_common считает UV по размеру грани и годится для
  ## плитки; экрану же нужны ровно [0, 1] по всей плоскости — иначе картинка
  ## из текстуры окажется обрезанной или размноженной.
  let corners = [(-1.0'f32, -1.0'f32), (1.0'f32, -1.0'f32),
                 (1.0'f32, 1.0'f32), (-1.0'f32, 1.0'f32)]
  let base = uint16(m.vertices.len div VertexFloats)
  for i, (cu, cv) in corners:
    let p = center + tangent * (cu * halfT) + bitangent * (cv * halfB)
    m.vertices.add [p.x, p.y, p.z, normal.x, normal.y, normal.z,
                    uv[i][0], uv[i][1]]
  m.indices.add [base, base + 1, base + 2, base, base + 2, base + 3]

# Размеры корпуса: 3.2 в ширину, 2.0 в высоту, 0.44 в глубину.
const
  TvHalfWidth* = 1.6'f32
  TvHalfHeight* = 1.0'f32
  TvHalfDepth* = 0.22'f32
  TvLift* = 1.25'f32
    ## Насколько центр корпуса поднят над полом: под ним стоит подставка.

proc addBoxFaces(m: var Mesh; center, half: Vec3; uvScale: float32;
                 skipFront: bool) =
  ## Все грани коробки, кроме, при необходимости, передней (+Z).
  ##
  ## Передняя грань корпуса не нужна: на её месте плоскость экрана. Оставить
  ## её — значит получить две почти совпадающие плоскости, и драйвер будет
  ## решать, какая из них ближе, по младшим битам глубины: по рамке экрана
  ## пойдёт мерцание.
  let x = vec3(1.0'f32, 0.0'f32, 0.0'f32)
  let y = vec3(0.0'f32, 1.0'f32, 0.0'f32)
  let zAxis = vec3(0.0'f32, 0.0'f32, 1.0'f32)
  let (hx, hy, hz) = (half.x, half.y, half.z)

  m.addFace(center + vec3(0, 0, -hz), x, y, -zAxis, hx, hy, uvScale)
  m.addFace(center + vec3(0, hy, 0), x, -zAxis, y, hx, hz, uvScale)
  m.addFace(center + vec3(0, -hy, 0), x, zAxis, -y, hx, hz, uvScale)
  m.addFace(center + vec3(hx, 0, 0), -zAxis, y, x, hz, hy, uvScale)
  m.addFace(center + vec3(-hx, 0, 0), zAxis, y, -x, hz, hy, uvScale)
  if not skipFront:
    m.addFace(center + vec3(0, 0, hz), x, y, zAxis, hx, hy, uvScale)

proc buildTvCabinet*(): Mesh =
  ## Корпус и подставка.
  ##
  ## Очертания важнее деталей: узнаваемость телевизора создают корпус с
  ## заметной глубиной и подставка под ним. Обе части — обычные коробки,
  ## поэтому меш собирается теми же гранями, что и кубик.
  #
  # Корпус: передней грани нет — там экран.
  result.addBoxFaces(center = vec3(0.0'f32, TvLift, 0.0'f32),
                     half = vec3(TvHalfWidth, TvHalfHeight, TvHalfDepth),
                     uvScale = 0.6'f32, skipFront = true)

  # Ножка: узкая стойка от пола до нижней грани корпуса.
  let neckTop = TvLift - TvHalfHeight
  result.addBoxFaces(center = vec3(0.0'f32, neckTop * 0.5'f32, 0.0'f32),
                     half = vec3(0.13'f32, neckTop * 0.5'f32, 0.13'f32),
                     uvScale = 2.0'f32, skipFront = false)

  # Основание: плоская плита на полу, шире ножки.
  result.addBoxFaces(center = vec3(0.0'f32, 0.05'f32, 0.0'f32),
                     half = vec3(0.72'f32, 0.05'f32, 0.5'f32),
                     uvScale = 1.2'f32, skipFront = false)

proc buildTvScreen*(): Mesh =
  ## Плоскость экрана: чуть впереди корпуса, чтобы не спорить с ним за
  ## глубину, и чуть меньше корпуса — так видна рамка.
  #
  # UV идут ровно [0, 1] по плоскости: картинка из текстуры должна лечь на
  # экран целиком, без обрезки и без повторов.
  let uv = [(0.0'f32, 1.0'f32), (1.0'f32, 1.0'f32),
            (1.0'f32, 0.0'f32), (0.0'f32, 0.0'f32)]
  result.addQuad(center = vec3(0.0'f32, TvLift, TvHalfDepth + 0.004'f32),
                 tangent = vec3(1.0'f32, 0.0'f32, 0.0'f32),
                 bitangent = vec3(0.0'f32, 1.0'f32, 0.0'f32),
                 normal = vec3(0.0'f32, 0.0'f32, 1.0'f32),
                 halfT = TvHalfWidth - 0.14'f32,
                 halfB = TvHalfHeight - 0.14'f32,
                 uv = uv)
# ---------------------------------------------------------------------------
# Сцена
# ---------------------------------------------------------------------------

const
  TvFloorHalf* = vec3(6.0'f32, 0.08'f32, 5.0'f32)
    ## Пол под телевизором: даёт тень и «точку опоры», иначе телевизор
    ## висит в пустоте.

proc tvSunDirection*(): Vec3 =
  ## Направление НА солнце.
  ##
  ## Свет сбоку и чуть сверху: блик на стекле экрана и тень под подставкой
  ## показывают глубину корпуса, а сам экран остаётся читаемым.
  normalize(vec3(-0.55'f32, 0.66'f32, 0.51'f32))

proc tvShadowViewProj*(center: Vec3): Mat4 =
  ## Ортопроекция со стороны солнца: у солнца нет перспективы, и только так
  ## тень одинаково резкая по всей сцене.
  let dir = tvSunDirection()
  let up = if abs(dir.y) > 0.98'f32: vec3(0.0'f32, 0.0'f32, 1.0'f32)
           else: vec3(0.0'f32, 1.0'f32, 0.0'f32)
  let viewMatrix = lookAt(center + dir * 20.0'f32, center, up)
  let projMatrix = orthographic(-6.5'f32, 6.5'f32, -6.5'f32, 6.5'f32,
                                1.0'f32, 34.0'f32)
  projMatrix * viewMatrix

type
  TvScene* = object
    floor*: Mesh
    cabinet*: Mesh
    screen*: Mesh
    cube*: Mesh
    cabinetPipeline*: Pipeline
    screenPipeline*: Pipeline
    screenScenePipeline*: Pipeline
    ## Цель прохода «внутри телевизора». Её содержимое читает шейдер экрана.
    screenTarget*: Texture
    screenDepth*: Texture
    ## Полированное дерево корпуса и матовый пластик подставки.
    bodyMaterial*: Material
    frameMaterial*: Material
    cubeMaterial*: Material
    aniso*: Sampler
    linear*: Sampler
    uniforms*: TvUniforms
    cubeUniforms*: CubeUniforms

proc bindMaterial(cb: CommandBuffer; material: Material; aniso: Sampler) =
  ## Карты материала: те же слоты, что объявлены в шейдере.
  cb.setTexture(material.albedo, aniso, slot = 0)
  cb.setTexture(material.normal, aniso, slot = 1)
  cb.setTexture(material.orm, aniso, slot = 2)

proc newTvScene*(device: Device): TvScene =
  ## Готовит материалы, меши, конвейеры и цели проходов.
  # uvScale большой: на плитке 12x10 метров мелкий камень иначе выглядел бы
  # одной размытой плитой.
  result.floor = buildBox(TvFloorHalf, uvScale = 1.6'f32)
  result.floor.upload(device, "floor")
  result.cabinet = buildTvCabinet()
  result.cabinet.upload(device, "cabinet")
  result.screen = buildTvScreen()
  result.screen.upload(device, "screen")
  result.cube = buildBox(vec3(0.5'f32, 0.5'f32, 0.5'f32), uvScale = 1.0'f32)
  result.cube.upload(device, "tv-cube")

  # Корпус — дерево, подставка — матовый пластик (камень выглядит как
  # камень только крупными плитами, поэтому на маленькой подставке он
  # сойдёт за шероховатый пластик). Кубик на экране — тоже дерево.
  result.bodyMaterial = device.upload(buildWood(512))
  result.frameMaterial = device.upload(buildStone(512))
  result.cubeMaterial = device.upload(buildWood(512))

  result.aniso = device.newSampler(SamplerDesc(
    minFilter: fmLinear, magFilter: fmLinear, mipFilter: fmLinear,
    addressU: amRepeat, addressV: amRepeat, addressW: amRepeat,
    maxAnisotropy: 8, mipLodBias: 0.0'f32))

  # Экран выбирается с зажимом и без анизотропии: кадр из текстуры не должен
  # заворачиваться по краям, а его пиксели — расплываться в полосы.
  result.linear = device.newSampler(SamplerDesc(
    minFilter: fmLinear, magFilter: fmLinear, mipFilter: fmNearest,
    addressU: amClampToEdge, addressV: amClampToEdge,
    addressW: amClampToEdge, maxAnisotropy: 1, mipLodBias: 0.0'f32))

  # Цель рендера в текстуру: tuRenderTarget — чтобы в неё можно было рисовать,
  # tuSampled — чтобы прочитать её в шейдере экрана.
  result.screenTarget = device.newTexture(
    TextureDesc(width: ScreenTextureSize, height: ScreenTextureSize,
                format: tfRGBA8, usage: {tuSampled, tuRenderTarget},
                mipLevels: 1),
    name = "tv-screen")
  result.screenDepth = device.newTexture(
    TextureDesc(width: ScreenTextureSize, height: ScreenTextureSize,
                format: tfDepth32, usage: {tuDepthStencil}, mipLevels: 1),
    name = "tv-screen-depth")

  let tvPath = shaderPath("tv.hlsl")
  let cubePath = shaderPath("tv_screen.hlsl")
  let tvSource = readFile(tvPath)
  let cubeSource = readFile(cubePath)

  var layout: VertexLayout
  layout.stride = VertexStride
  layout.attributes = @[
    VertexAttribute(semantic: "POSITION", semanticIndex: 0, format: vfFloat3,
                    offset: 0),
    VertexAttribute(semantic: "NORMAL", semanticIndex: 0, format: vfFloat3,
                    offset: 3 * sizeof(float32)),
    VertexAttribute(semantic: "TEXCOORD", semanticIndex: 0, format: vfFloat2,
                    offset: 6 * sizeof(float32))]

  # Корпус и экран рисуются одним шейдером: материал выбирается полем
  # gMaterial. Два пайплайна нужны потому, что у экрана своя карта и своё
  # состояние — но геометрия и вход у них одинаковые.
  result.cabinetPipeline = device.newPipeline(PipelineDesc(
    vertexShader: device.newVertexShader(tvSource, path = tvPath,
                                         entryPoint = "VSTv"),
    fragmentShader: device.newFragmentShader(tvSource, path = tvPath,
                                             entryPoint = "PSTv"),
    layout: layout, topology: ptTriangleList, cull: cmBack,
    frontFace: ffCounterClockwise, depthTest: true, depthWrite: true,
    depthCompare: coLess, blend: bmNone, colorFormat: tfRGBA8,
    depthFormat: tfDepth32, sampleCount: 1, name: "tv-cabinet"))

  result.screenPipeline = device.newPipeline(PipelineDesc(
    vertexShader: device.newVertexShader(tvSource, path = tvPath,
                                         entryPoint = "VSTv"),
    fragmentShader: device.newFragmentShader(tvSource, path = tvPath,
                                             entryPoint = "PSTv"),
    layout: layout, topology: ptTriangleList, cull: cmNone,
    frontFace: ffCounterClockwise, depthTest: true, depthWrite: true,
    depthCompare: coLess, blend: bmNone, colorFormat: tfRGBA8,
    depthFormat: tfDepth32, sampleCount: 1, name: "tv-screen"))

  result.screenScenePipeline = device.newPipeline(PipelineDesc(
    vertexShader: device.newVertexShader(cubeSource, path = cubePath,
                                         entryPoint = "VSCube"),
    fragmentShader: device.newFragmentShader(cubeSource, path = cubePath,
                                             entryPoint = "PSCube"),
    layout: layout, topology: ptTriangleList, cull: cmBack,
    frontFace: ffCounterClockwise, depthTest: true, depthWrite: true,
    depthCompare: coLess, blend: bmNone, colorFormat: tfRGBA8,
    depthFormat: tfDepth32, sampleCount: 1, name: "tv-screen-scene"))

  result.uniforms = initTvUniforms()
  result.cubeUniforms = initCubeUniforms()

proc screenTint*(): Vec3 =
  ## Цвет свечения экрана. Холодный, но не синий: на чистом синем дерево
  ## кубика теряет свой цвет.
  vec3(0.82'f32, 0.90'f32, 1.0'f32)

proc roomColor*(): Color =
  ## Фон комнаты: почти чёрный, чтобы светящийся экран был ярче всего
  ## остального — как в затемнённой комнате.
  rgba(0.045'f32, 0.05'f32, 0.065'f32)

proc renderScreen*(scene: var TvScene; cb: CommandBuffer; time: float32) =
  ## Проход «внутри телевизора»: вращающийся кубик в текстуру.
  ##
  # Камера смотрит на кубик чуть сверху и сбоку — так видно три грани и
  # вращение читается.
  let eye = vec3(1.7'f32, 1.25'f32, 2.7'f32)
  let viewM = lookAt(eye, vec3(0.0'f32, 0.0'f32, 0.0'f32),
                     vec3(0.0'f32, 1.0'f32, 0.0'f32))
  let projM = perspective(radians(42.0'f32), 1.0'f32, 0.2'f32, 20.0'f32)
  let model = rotationY(time * 0.8'f32) * rotationX(time * 0.37'f32)

  scene.cubeUniforms.pack(CubeParams(viewProj: projM * viewM, model: model,
                                     eye: eye), screenTint())

  # Фон внутри телевизора — тёмный, но не чёрный: кубик должен отделяться
  # от него силуэтом, а не сливаться в одно пятно.
  cb.beginPass(scene.screenTarget, scene.screenDepth,
               colorValue = rgba(0.055'f32, 0.06'f32, 0.085'f32))
  cb.setViewport(int32(scene.screenTarget.width),
                 int32(scene.screenTarget.height))
  cb.bindPipeline(scene.screenScenePipeline)
  cb.bindVertexBuffer(scene.cube.vertexBuffer)
  cb.bindIndexBuffer(scene.cube.indexBuffer)
  cb.setUniform(scene.cubeUniforms.bytes)
  cb.setTexture(scene.cubeMaterial.albedo, scene.aniso, slot = 0)
  cb.setTexture(scene.cubeMaterial.normal, scene.aniso, slot = 1)
  cb.setTexture(scene.cubeMaterial.orm, scene.aniso, slot = 2)
  cb.drawIndexed(scene.cube.indexCount)
  cb.endPass()

proc renderTv*(scene: var TvScene; cb: CommandBuffer; target, depth: Texture;
               camera: OrbitCamera; time: float32) =
  ## Кадр целиком: сцена в текстуру, затем телевизор в окно.
  ##
  ## Командный буфер очищается здесь же: он принадлежит кадру, а не сцене.
  ## Забыть clear — значит каждый кадр исполнять все предыдущие, и время
  ## кадра растёт линейно (на сотом кадре — сотни миллисекунд).
  cb.clear()
  let viewProj = camera.projection(int32(target.width), int32(target.height)) *
                 camera.view
  let tint = screenTint()

  # 1. Кубик вращается на экране телевизора.
  scene.renderScreen(cb, time)

  # 2. Пол и корпус с экраном — уже в окно.
  cb.beginPass(target, depth, colorValue = roomColor())
  cb.setViewport(int32(target.width), int32(target.height))
  cb.bindPipeline(scene.cabinetPipeline)

  let floorModel = translation(vec3(0.0'f32, -TvFloorHalf.y, 0.0'f32))
  let tvModel = translation(vec3(0.0'f32, 0.0'f32, 0.0'f32))

  scene.uniforms.pack(TvParams(viewProj: viewProj, model: floorModel,
                               cameraPos: camera.eye,
                               lightDir: tvSunDirection(), material: 0.0'f32,
                               time: time), tint)
  cb.bindVertexBuffer(scene.floor.vertexBuffer)
  cb.bindIndexBuffer(scene.floor.indexBuffer)
  cb.setUniform(scene.uniforms.bytes)
  bindMaterial(cb, scene.frameMaterial, scene.aniso)
  cb.drawIndexed(scene.floor.indexCount)

  scene.uniforms.pack(TvParams(viewProj: viewProj, model: tvModel,
                               cameraPos: camera.eye,
                               lightDir: tvSunDirection(), material: 0.0'f32,
                               time: time), tint)
  cb.bindVertexBuffer(scene.cabinet.vertexBuffer)
  cb.bindIndexBuffer(scene.cabinet.indexBuffer)
  cb.setUniform(scene.uniforms.bytes)
  bindMaterial(cb, scene.bodyMaterial, scene.aniso)
  cb.drawIndexed(scene.cabinet.indexCount)

  # 3. Экран: тот же корпус, но материал — экран, а последняя карта — кадр
  #    из текстуры.
  cb.bindPipeline(scene.screenPipeline)
  scene.uniforms.pack(TvParams(viewProj: viewProj, model: tvModel,
                               cameraPos: camera.eye,
                               lightDir: tvSunDirection(), material: 1.0'f32,
                               time: time), tint)
  cb.bindVertexBuffer(scene.screen.vertexBuffer)
  cb.bindIndexBuffer(scene.screen.indexBuffer)
  cb.setUniform(scene.uniforms.bytes)
  bindMaterial(cb, scene.bodyMaterial, scene.aniso)
  cb.setTexture(scene.screenTarget, scene.linear, slot = 3)
  cb.drawIndexed(scene.screen.indexCount)
  cb.endPass()