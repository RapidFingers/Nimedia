## Сцена PBR-примера: кубик на платформе, свет, карта теней.
##
## Геометрия, текстуры и камера живут в demo_common — здесь только то, что
## относится именно к этой сцене: два прохода (карта теней и сама сцена),
## блок униформы и материалы платформы и кубика.

import nimmedia
import demo_common
export demo_common

const
  ShadowSize* = 2048
    ## Разрешение карты теней. 2048 хватает, чтобы контакт кубика с
    ## платформой не расплывался в ступеньки.
  ShadowExtent* = 9.0'f32
    ## Полуразмер ортографической проекции света в мировых единицах: сцена
    ## целиком попадает в карту теней.

# ---------------------------------------------------------------------------
# Свет
# ---------------------------------------------------------------------------

proc sunDirection*(): Vec3 =
  ## Направление НА солнце.
  ##
  ## Солнце стоит со стороны камеры (она тоже в +x/+z), но смещено вправо.
  ## Тогда обе видимые грани кубика освещены, а тень уходит влево-назад — на
  ## свободную часть платформы, а не прячется за самим кубиком.
  normalize(vec3(-0.66'f32, 0.52'f32, 0.54'f32))

proc lightViewProj*(direction: Vec3; center: Vec3): Mat4 =
  ## Матрица «мир → клип» для карты теней.
  ##
  ## Ортография, а не перспектива: у солнца нет перспективы, и только
  ## ортопроекция даёт теням постоянную резкость по всей сцене.
  let dir = normalize(direction)
  # Если солнце почти в зените, «вверх» нельзя брать как (0, 1, 0): вектор
  # взгляда совпадёт с ним и lookAt выродится.
  let up = if abs(dir.y) > 0.98'f32: vec3(0.0'f32, 0.0'f32, 1.0'f32)
           else: vec3(0.0'f32, 1.0'f32, 0.0'f32)
  let eye = center + dir * 24.0'f32
  let viewMatrix = lookAt(eye, center, up)
  let projMatrix = orthographic(-ShadowExtent, ShadowExtent,
                                -ShadowExtent, ShadowExtent, 1.0'f32, 40.0'f32)
  projMatrix * viewMatrix

# ---------------------------------------------------------------------------
# Униформа
# ---------------------------------------------------------------------------
#
# Поля блока — только float4 и float4x4. В HLSL float3 пакуется вплотную
# (следующее поле начинается через 12 байт), а std140 выравнивает его до 16 —
# смещения разъехались бы. float4 выровнен одинаково в обоих правилах, поэтому
# один и тот же блок подходит и Direct3D, и OpenGL, и Vulkan.

type
  SceneUniforms* = object
    layout*: UniformLayout
    bytes*: seq[byte]

  SceneParams* = object
    viewProj*: Mat4
    model*: Mat4
    lightViewProj*: Mat4
    cameraPos*: Vec3
    lightDir*: Vec3
    lightColor*: Vec3
    skyColor*: Vec3
    groundColor*: Vec3

proc initSceneUniforms*(): SceneUniforms =
  SceneUniforms(layout: uniformLayout(
    "viewProjM", "modelM", "lightViewProjM", "cameraPos4", "lightDir4",
    "lightColor4", "skyColor4", "groundColor4", "params4"))

proc pack*(u: var SceneUniforms; p: SceneParams; time: float32) =
  u.bytes = packUniforms(u.layout,
    m4("viewProjM", p.viewProj),
    m4("modelM", p.model),
    m4("lightViewProjM", p.lightViewProj),
    f4("cameraPos4", p.cameraPos.x, p.cameraPos.y, p.cameraPos.z, 1.0'f32),
    f4("lightDir4", p.lightDir.x, p.lightDir.y, p.lightDir.z, 1.0'f32),
    f4("lightColor4", p.lightColor.x, p.lightColor.y, p.lightColor.z, 1.0'f32),
    f4("skyColor4", p.skyColor.x, p.skyColor.y, p.skyColor.z, 1.0'f32),
    f4("groundColor4", p.groundColor.x, p.groundColor.y, p.groundColor.z,
       1.0'f32),
    f4("params4", time, ShadowSize.float32, 0.0'f32, 0.0'f32))

# ---------------------------------------------------------------------------
# Сцена
# ---------------------------------------------------------------------------

const
  CubeHalf* = 0.5'f32
  PlatformHalf* = vec3(3.4'f32, 0.22'f32, 2.6'f32)
    ## Платформа: 6.8 x 5.2 метра в плане и 0.44 в высоту.

proc clearColor*(): Color =
  ## Фон кадра: холодный серо-синий, чтобы тень читалась.
  rgba(0.11'f32, 0.13'f32, 0.17'f32)

type
  PbrScene* = object
    ## Всё, что нужно, чтобы нарисовать кадр сцены.
    ##
    ## Отдельный объект, а не десяток локальных переменных в main: тот же
    ## кадр можно нарисовать в буфер обмена или в текстуру, и вызывающий код
    ## не должен знать, из каких проходов он собран.
    wood*: Material
    stone*: Material
    platform*: Mesh
    cube*: Mesh
    scenePipeline*: Pipeline
    shadowPipeline*: Pipeline
    shadowDepth*: Texture
    shadowColor*: Texture
    aniso*: Sampler
    shadowSampler*: Sampler
    uniforms*: SceneUniforms
    sun*: Vec3

proc bindMaterial(cb: CommandBuffer; material: Material; aniso: Sampler;
                  shadowMap: Texture; shadowSampler: Sampler) =
  ## Привязывает карты материала и карту теней.
  ##
  ## Слоты те же, что объявлены в шейдере: t0 — albedo, t1 — normal,
  ## t2 — ORM, t3 — тень. Direct3D 11 держит их в разных регистрах
  ## одновременно, поэтому одна привязка не затирает другую.
  cb.setTexture(material.albedo, aniso, slot = 0)
  cb.setTexture(material.normal, aniso, slot = 1)
  cb.setTexture(material.orm, aniso, slot = 2)
  cb.setTexture(shadowMap, shadowSampler, slot = 3)

proc newPbrScene*(device: Device): PbrScene =
  ## Готовит материалы, меши, конвейеры и цели прохода тени.
  result.wood = device.upload(buildWood(512))
  result.stone = device.upload(buildStone(512))
  result.sun = sunDirection()

  result.aniso = device.newSampler(SamplerDesc(
    minFilter: fmLinear, magFilter: fmLinear, mipFilter: fmLinear,
    addressU: amRepeat, addressV: amRepeat, addressW: amRepeat,
    maxAnisotropy: 8, mipLodBias: 0.0'f32))

  # Сэмплер тени: без сглаживания и с зажимом по краю — координата вне карты
  # означает «не в тени», а не «взять соседний пиксель».
  result.shadowSampler = device.newSampler(SamplerDesc(
    minFilter: fmNearest, magFilter: fmNearest, mipFilter: fmNearest,
    addressU: amClampToEdge, addressV: amClampToEdge,
    addressW: amClampToEdge, maxAnisotropy: 1, mipLodBias: 0.0'f32))

  result.platform = buildBox(PlatformHalf, uvScale = 0.5'f32)
  result.platform.upload(device, "platform")
  result.cube = buildBox(vec3(CubeHalf, CubeHalf, CubeHalf), uvScale = 1.0'f32)
  result.cube.upload(device, "cube")

  # Карта глубины: сюда пишется расстояние от солнца. tuSampled нужен, чтобы
  # прочитать её как обычную текстуру во втором проходе.
  result.shadowDepth = device.newTexture(
    TextureDesc(width: ShadowSize, height: ShadowSize, format: tfDepth32,
                usage: {tuDepthStencil, tuSampled}, mipLevels: 1),
    name = "shadow-depth")

  # Цветовая заглушка: проходу Nimedia нужна цветовая цель, даже когда сцена
  # пишет только глубину.
  #
  # Размер обязан совпадать с картой теней: Direct3D 11 обрезает scissor по
  # границам цели рендера, и с заглушкой меньшего размера глубина записалась
  # бы только в левый верхний угол карты — теней не было бы вообще.
  result.shadowColor = device.newTexture(
    TextureDesc(width: ShadowSize, height: ShadowSize, format: tfRGBA8,
                usage: {tuRenderTarget}, mipLevels: 1),
    name = "shadow-color")

  let scenePath = shaderPath("pbr.hlsl")
  let shadowPath = shaderPath("pbr_shadow.hlsl")
  let sceneSource = readFile(scenePath)
  let shadowSource = readFile(shadowPath)

  var sceneLayout: VertexLayout
  sceneLayout.stride = VertexStride
  sceneLayout.attributes = @[
    VertexAttribute(semantic: "POSITION", semanticIndex: 0, format: vfFloat3,
                    offset: 0),
    VertexAttribute(semantic: "NORMAL", semanticIndex: 0, format: vfFloat3,
                    offset: 3 * sizeof(float32)),
    VertexAttribute(semantic: "TEXCOORD", semanticIndex: 0, format: vfFloat2,
                    offset: 6 * sizeof(float32))]

  # Проходу тени нужна только позиция: ни нормали, ни UV он не читает.
  # Описание ввода обязано совпадать с сигнатурой вершинного шейдера, иначе
  # Direct3D 11 вернёт E_INVALIDARG на создании input layout.
  var shadowLayout: VertexLayout
  shadowLayout.stride = VertexStride
  shadowLayout.attributes = @[
    VertexAttribute(semantic: "POSITION", semanticIndex: 0, format: vfFloat3,
                    offset: 0)]

  result.scenePipeline = device.newPipeline(PipelineDesc(
    vertexShader: device.newVertexShader(sceneSource, path = scenePath,
                                         entryPoint = "VSPbr"),
    fragmentShader: device.newFragmentShader(sceneSource, path = scenePath,
                                             entryPoint = "PSPbr"),
    layout: sceneLayout, topology: ptTriangleList, cull: cmBack,
    frontFace: ffCounterClockwise, depthTest: true, depthWrite: true,
    depthCompare: coLess, blend: bmNone, colorFormat: tfRGBA8,
    depthFormat: tfDepth32, sampleCount: 1, name: "pbr-scene"))

  result.shadowPipeline = device.newPipeline(PipelineDesc(
    vertexShader: device.newVertexShader(shadowSource, path = shadowPath,
                                         entryPoint = "VSShadow"),
    fragmentShader: device.newFragmentShader(shadowSource, path = shadowPath,
                                             entryPoint = "PSShadow"),
    layout: shadowLayout, topology: ptTriangleList, cull: cmBack,
    frontFace: ffCounterClockwise, depthTest: true, depthWrite: true,
    depthCompare: coLess, blend: bmNone, colorFormat: tfRGBA8,
    depthFormat: tfDepth32, sampleCount: 1, name: "pbr-shadow"))

  result.uniforms = initSceneUniforms()

proc render*(scene: var PbrScene; cb: CommandBuffer; target, depth: Texture;
             camera: OrbitCamera; time: float32) =
  ## Записывает кадр: сначала карта теней, затем сама сцена.
  ##
  ## target и depth — цель кадра: буфер обмена окна или своя текстура. Ни
  ## размер, ни формат роли не играют, поэтому этим же вызовом можно снять
  ## кадр в файл.
  let viewProj = camera.projection(int32(target.width), int32(target.height)) *
                 camera.view
  # Ортопроекция света строится вокруг центра сцены: так карта теней целиком
  # покрывает кубик и платформу.
  let lightVP = lightViewProj(scene.sun, vec3(0.0'f32, 0.4'f32, 0.0'f32))

  # Верхняя грань платформы лежит в y = 0: кубик стоит на ней без подгонки.
  let platformModel = translation(vec3(0.0'f32, -PlatformHalf.y, 0.0'f32))
  # Кубик медленно вращается вокруг вертикали: видны все четыре боковые
  # грани дерева, а тень остаётся под ним.
  let cubeModel = translation(vec3(0.0'f32, CubeHalf, 0.0'f32)) *
                  rotationY(time * 0.25'f32)

  # Параметр шаблона назван m, а не model: шаблон подставляет имя везде, в
  # том числе в имена полей, и «model: model» превратилось бы в
  # «platformModel: platformModel» — такого поля в SceneParams нет.
  template params(m: Mat4): SceneParams =
    SceneParams(viewProj: viewProj, model: m, lightViewProj: lightVP,
                cameraPos: camera.eye, lightDir: scene.sun,
                lightColor: vec3(3.4'f32, 3.25'f32, 3.0'f32),
                skyColor: vec3(0.34'f32, 0.42'f32, 0.58'f32),
                groundColor: vec3(0.13'f32, 0.10'f32, 0.08'f32))

  cb.clear()

  # --- проход 1: карта теней ---------------------------------------------
  # Сцена рисуется из точки солнца; цвет не нужен, нужна только глубина.
  cb.beginPass(scene.shadowColor, scene.shadowDepth, colorValue = rgba(1, 1, 1))
  cb.setViewport(int32(ShadowSize), int32(ShadowSize))
  cb.setScissor(0, 0, int32(ShadowSize), int32(ShadowSize))
  cb.bindPipeline(scene.shadowPipeline)

  cb.bindVertexBuffer(scene.platform.vertexBuffer)
  cb.bindIndexBuffer(scene.platform.indexBuffer)
  scene.uniforms.pack(params(platformModel), time)
  cb.setUniform(scene.uniforms.bytes)
  cb.drawIndexed(scene.platform.indexCount)

  cb.bindVertexBuffer(scene.cube.vertexBuffer)
  cb.bindIndexBuffer(scene.cube.indexBuffer)
  scene.uniforms.pack(params(cubeModel), time)
  cb.setUniform(scene.uniforms.bytes)
  cb.drawIndexed(scene.cube.indexCount)
  cb.endPass()

  # --- проход 2: сцена ----------------------------------------------------
  cb.beginPass(target, depth, colorValue = clearColor())
  cb.setViewport(int32(target.width), int32(target.height))
  cb.bindPipeline(scene.scenePipeline)

  cb.bindVertexBuffer(scene.platform.vertexBuffer)
  cb.bindIndexBuffer(scene.platform.indexBuffer)
  scene.uniforms.pack(params(platformModel), time)
  cb.setUniform(scene.uniforms.bytes)
  bindMaterial(cb, scene.stone, scene.aniso, scene.shadowDepth,
               scene.shadowSampler)
  cb.drawIndexed(scene.platform.indexCount)

  cb.bindVertexBuffer(scene.cube.vertexBuffer)
  cb.bindIndexBuffer(scene.cube.indexBuffer)
  scene.uniforms.pack(params(cubeModel), time)
  cb.setUniform(scene.uniforms.bytes)
  bindMaterial(cb, scene.wood, scene.aniso, scene.shadowDepth,
               scene.shadowSampler)
  cb.drawIndexed(scene.cube.indexCount)
  cb.endPass()
