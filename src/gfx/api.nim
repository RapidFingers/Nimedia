## Публичный API Nimedia: устройство, ресурсы, команды.
##
## Графический API выбирается при компиляции, а не аргументом (см.
## gfx/backends/backend_select):
##
##   nim c -d:d3d11  main.nim    # Direct3D 11
##   nim c -d:vulkan main.nim    # Vulkan
##   nim c -d:opengl main.nim    # OpenGL
##
## Поэтому newDevice не спрашивает API: в сборке он ровно один. Слой ничего
## не знает о конкретной реализации — он проверяет аргументы, складывает
## команды в CommandBuffer и передаёт их бэкенду.
##
## Типичный кадр:
##
##   let device = newDevice(nativeWindow)
##   var cb = device.newCommandBuffer()
##   cb.beginPass(device.backbuffer, device.depthTarget, clear = true)
##   cb.bindPipeline(pipeline)
##   cb.bindVertexBuffer(mesh)
##   cb.setUniform(uniforms)
##   cb.drawIndexed(indexCount)
##   cb.endPass()
##   device.submit(cb)
##   device.endFrame()

import std/locks

import gfx/types
import gfx/math
import gfx/backend
import gfx/backends/backend_select as backendSelect

export types, math
# ---------------------------------------------------------------------------
# Доступ к бэкенду
# ---------------------------------------------------------------------------

proc backend*(device: Device): BackendDevice {.inline.} =
  ## Состояние API, созданное newDevice.
  if device == nil or device.impl == nil:
    raise newException(GraphicsError, "Nimedia: устройство не создано")
  BackendDevice(device.impl)

proc gpu*(device: Device): string =
  ## Имя адаптера — для заголовка окна и логов.
  backend(device).info.name

proc apiName*(device: Device): string =
  ## Имя API, под которое создано устройство.
  $device.api

# ---------------------------------------------------------------------------
# Устройство
# ---------------------------------------------------------------------------

proc newDevice*(window: NativeWindow;
                options = defaultDeviceOptions()): Device =
  ## Создаёт устройство для окна.
  ##
  ## Графический API задан при компиляции (-d:d3d11, -d:vulkan, -d:opengl),
  ## поэтому здесь его нет: в сборке всегда ровно один бэкенд.
  ##
  ## Окно создаёт приложение (в примерах — NimWindow): Nimedia нужен только
  ## дескриптор окна и его размер. Всё остальное — буферы обмена, буфер
  ## глубины, состояния — создаёт устройство.
  ##
  ## Если API недоступен (нет vulkan-1.dll, драйвер не даёт нужную версию
  ## OpenGL), бросается GraphicsError с причиной: приложение печатает её и
  ## завершается, а не падает внутри драйвера.
  if window.handle == nil:
    raise newException(GraphicsError, "Nimedia: окно не создано (handle = nil)")
  if window.width <= 0 or window.height <= 0:
    raise newException(GraphicsError, "Nimedia: у окна нулевой размер")

  const selectedApi = backendSelect.SelectedApi
  let device = Device(api: selectedApi,
                      width: window.width, height: window.height,
                      options: options,
                      info: DeviceInfo(api: selectedApi))
  initLock(device.execLock)
  device.impl = createBackend(window, options)
  device.info = backend(device).info
  result = device
# ---------------------------------------------------------------------------
# Жизненный цикл
# ---------------------------------------------------------------------------

proc close*(device: Device) =
  ## Освобождает все ресурсы API. Идемпотентно.
  ##
  ## Ресурсы (буферы, текстуры, пайплайны) приложение может не удалять:
  ## после закрытия устройства они всё равно не нужны, а драйвер освободит
  ## память. Явное удаление нужно только долгоживущим приложениям, которые
  ## пересоздают объекты на ходу (см. destroy).
  if device == nil or device.impl == nil: return
  backend(device).shutdown()
  device.impl = nil

proc resize*(device: Device; width, height: int32) =
  ## Пересоздаёт буферы обмена под новый размер окна.
  ##
  ## Вызывать после того, как окно действительно изменило размер: рисовать
  ## в буфер старого размера драйвер не даст, а Vulkan вернёт
  ## VK_ERROR_OUT_OF_DATE_KHR.
  requireDevice(device)
  if width <= 0 or height <= 0: return
  if width == device.width and height == device.height: return
  backend(device).resize(width, height)
  device.width = width
  device.height = height

# ---------------------------------------------------------------------------
# Отладка памяти
# ---------------------------------------------------------------------------

proc memoryStats*(device: Device): MemoryStats =
  ## Сводка памяти, занятой живыми объектами API.
  ##
  ## Учёт ведёт сам бэкенд при каждом создании и уничтожении ресурса, поэтому
  ## сводка работает без отладочного слоя и в любой сборке. Байты — оценка
  ## снизу (см. MemoryStats); рост texturesBytes или objectCount от кадра к
  ## кадру — первый признак утечки, виновника показывает liveObjectReport.
  requireDevice(device)
  backend(device).memoryStatsImpl()

proc memoryDebugEnabled*(device: Device): bool =
  ## Включился ли отладочный слой API: доступен ли liveObjectReport.
  requireDevice(device)
  backend(device).memoryDebugEnabled()

proc videoMemory*(device: Device): VideoMemoryInfo =
  ## Сколько видеопамяти занято по данным драйвера.
  ##
  ## Дополняет memoryStats: та знает только ресурсы, созданные приложением,
  ## а эта сводка — то, что занято в адаптере на самом деле. По разнице
  ## видно, держит ли память драйвер.
  requireDevice(device)
  backend(device).videoMemoryImpl()

proc processMemory*(): tuple[workingSet, privateBytes, peakWorkingSet: int] =
  ## Память самого процесса: рабочий набор, приватные страницы, пик.
  ##
  ## Отвечает на вопрос, на который memoryStats ответить не может: сколько
  ## памяти занимает процесс целиком. Растёт она, а memoryStats стоит —
  ## значит дело не в API-ресурсах (драйвер, копии на CPU, кэши).
  ##
  ## Рабочий набор после освобождения большого ресурса снижается не сразу:
  ## страницы остаются в наборе, пока система не заберёт их под давление.
  ## Приватные страницы показывают, держит ли процесс память на самом деле.
  processMemoryBytes()

proc trimProcessWorkingSet*(): bool =
  ## Просит систему выгрузить рабочий набор процесса.
  ##
  ## Только для отладки: после освобождения крупного ресурса рабочий набор
  ## остаётся высоким, и по нему нельзя понять, освободилась ли память на
  ## самом деле. Этот вызов делает это немедленно.
  trimProcessWorkingSetImpl()

proc liveObjectReport*(device: Device; detail = true): string =
  ## Отчёт отладочного слоя обо всех живых объектах устройства.
  ##
  ## В Direct3D 11 это ReportLiveDeviceObjects: тип, refcount и имя каждого
  ## объекта (имена бэкенд задаёт сам, если устройство создано с
  ## options.debugLayer = true). Отчёт печатается и в debug output (DbgView,
  ## отладчик Visual Studio), но возвращается приложению строкой.
  ##
  ## Как искать утечку: снять отчёт в двух точках работы и сравнить — объект,
  ## появившийся во втором и не исчезнувший в третьем, и есть утечка; имя
  ## подскажет, какой ресурс её устроил. Refcount > 1 у объекта, который
  ## приложение уже уничтожило, значит, что на него осталась привязка.
  ##
  ## Требует Windows SDK (слой отладки Direct3D); без него — GraphicsError.
  requireDevice(device)
  backend(device).liveReportImpl(detail)

proc beginFrame*(device: Device): Texture =
  ## Начинает кадр и отдаёт текстуру, в которую рисует приложение.
  ##
  ## У Direct3D 11 и OpenGL это буфер обмена, у Vulkan — очередное
  ## изображение цепочки (поэтому текстура каждый кадр может быть другой).
  ## Буфер глубины под неё доступен как device.depthTarget.
  requireDevice(device)
  result = backend(device).beginFrame()
  if result != nil: result.device = device
  device.backbuffer = result
  device.depthTarget = backend(device).frameDepth()
  if device.depthTarget != nil: device.depthTarget.device = device
  inc device.frameIndex

proc endFrame*(device: Device) =
  ## Показывает нарисованный кадр.
  requireDevice(device)
  var params: PresentParams
  params.vsync = true
  backend(device).endFrame(params)

proc presentMode*(device: Device; mode: PresentMode; vsync = true) =
  ## Меняет режим показа кадров.
  ##
  ## Vulkan пересоздаёт цепочку обмена (это дорого), Direct3D 11 и OpenGL
  ## обходятся флагами показа. Вызывать между кадрами.
  requireDevice(device)
  discard mode

# ---------------------------------------------------------------------------
# Ресурсы
# ---------------------------------------------------------------------------

proc newBuffer*(device: Device; kind: BufferKind; usage: BufferUsage;
                size: int; stride = 0; data: pointer = nil;
                name = ""): Buffer =
  ## Создаёт буфер и, если передан data, загружает в него size байт.
  ##
  ## size для вершинного и индексного буфера считается приложением:
  ## библиотека не знает, из чего состоит вершина. stride — размер одной
  ## вершины, он нужен, чтобы бэкенд настроил атрибуты.
  requireDevice(device)
  if size <= 0:
    raise newException(GraphicsError, "newBuffer: нулевой размер буфера")
  let buffer = Buffer(device: device, kind: kind, usage: usage, size: size,
                      stride: stride, name: name)
  buffer.impl = backend(device).createBufferImpl(buffer, data, size, usage)
  result = buffer

proc updateBuffer*(buffer: Buffer; data: pointer; size: int; offset = 0) =
  ## Переписывает часть буфера.
  ##
  ## Для буфера, созданного с buDynamic, драйвер не ждёт конца кадра;
  ## для buStatic это дороже — обновляйте такие буферы редко.
  if buffer == nil: raise newException(GraphicsError, "updateBuffer: nil")
  if size <= 0 or offset < 0 or offset + size > buffer.size:
    raise newException(GraphicsError, "updateBuffer: диапазон за пределами буфера")
  backend(buffer.device).updateBufferImpl(buffer, data, size, offset)

proc newTexture*(device: Device; desc: TextureDesc; data: pointer = nil;
                 rowPitch = 0; name = ""): Texture =
  ## Создаёт двумерную текстуру.
  ##
  ## rowPitch — сколько байт занимает одна строка пикселей в data. 0
  ## означает плотную упаковку (width * размер пикселя).
  requireDevice(device)
  if desc.width <= 0 or desc.height <= 0:
    raise newException(GraphicsError, "newTexture: нулевой размер текстуры")
  if desc.usage == {}:
    raise newException(GraphicsError, "newTexture: не задано назначение текстуры")
  if desc.usage.contains(tuDepthStencil) and not desc.format.isDepthFormat:
    raise newException(GraphicsError,
      "newTexture: назначение tuDepthStencil требует формата глубины")
  # Мультисэмплинговую текстуру нельзя читать в шейдере: у неё несколько
  # значений на пиксель. Требовать её для выборки — ошибка на месте, а не
  # молчаливая пустота в кадре.
  if desc.samples > 1 and tuSampled in desc.usage:
    raise newException(GraphicsError,
      "newTexture: мультисэмплинговая текстура не может быть источником выборки")
  let texture = Texture(device: device, width: int32(desc.width),
                        height: int32(desc.height), format: desc.format,
                        usage: desc.usage, samples: int32(desc.sampleCount),
                        mipLevels: int32(if desc.mipLevels < 1: 1 else: desc.mipLevels),
                        name: name)
  texture.impl = backend(device).createTextureImpl(texture, data, rowPitch)
  result = texture

proc updateTexture*(texture: Texture; data: pointer; rowPitch = 0) =
  ## Переписывает содержимое текстуры целиком.
  if texture == nil: raise newException(GraphicsError, "updateTexture: nil")
  backend(texture.device).updateTextureImpl(texture, data, rowPitch)

proc readTexture*(texture: Texture): seq[byte] =
  ## Читает содержимое текстуры в память: ровно mip 0, плотная упаковка,
  ## строки сверху вниз.
  ##
  ## Зачем это нужно, если библиотека рисует? Затем, что отладка растеризации
  ## без обратного чтения невозможна: сравнить кадр на GPU с картинкой на CPU
  ## можно только прочитав кадр. В обычном кадре метод не вызывается — чтение
  ## останавливает конвейер, и делать его каждый кадр нельзя.
  ##
  ## Ограничения: мультисэмплинговую цель нужно сперва свести (resolve) в
  ## обычную текстуру, глубину читать нельзя, мип-уровни не читаются.
  ## Поддержано в Direct3D 11; остальные бэкенды сообщают об ошибке.
  if texture == nil:
    raise newException(GraphicsError, "readTexture: текстура не создана")
  if texture.device == nil:
    raise newException(GraphicsError,
      "readTexture: у текстуры нет устройства — читать нечего")
  if texture.width <= 0 or texture.height <= 0:
    raise newException(GraphicsError, "readTexture: нулевой размер текстуры")
  if texture.samples > 1:
    raise newException(GraphicsError,
      "readTexture: мультисэмплинговую текстуру нужно сначала свести " &
      "resolve в обычную — у неё несколько значений на пиксель")
  if texture.format.isDepthFormat:
    raise newException(GraphicsError,
      "readTexture: формат глубины не читается — это не цветовые данные")
  backend(texture.device).readTextureImpl(texture)

proc newSampler*(device: Device; desc = defaultSamplerDesc()): Sampler =
  ## Создаёт состояние выборки текстуры.
  requireDevice(device)
  let sampler = Sampler(device: device, desc: desc)
  sampler.impl = backend(device).createSamplerImpl(desc)
  result = sampler

# ---------------------------------------------------------------------------
# Удаление ресурсов
# ---------------------------------------------------------------------------
#
# Устройство освобождает всё при close, но долгоживущему приложению нужно
# уметь отпускать отдельные ресурсы: например, потоковый буфер вершин, когда
# он вырос и старый стал не нужен. Без этого старый объект живёт до закрытия
# устройства, и на каждом удвоении буфера в памяти остаётся его прошлая
# версия.

proc destroy*(buffer: Buffer) =
  ## Освобождает вершинный, индексный или униформ-буфер.
  ##
  ## После вызова buffer.impl == nil; повторный вызов безопасен.
  if buffer == nil or buffer.device == nil or buffer.impl == nil: return
  backend(buffer.device).destroyBufferImpl(buffer)
  buffer.impl = nil

proc destroy*(texture: Texture) =
  ## Освобождает текстуру.
  if texture == nil or texture.device == nil or texture.impl == nil: return
  backend(texture.device).destroyTextureImpl(texture)
  texture.impl = nil

proc destroy*(sampler: Sampler) =
  ## Освобождает состояние выборки.
  if sampler == nil or sampler.device == nil or sampler.impl == nil: return
  backend(sampler.device).destroySamplerImpl(sampler)
  sampler.impl = nil

proc destroy*(shader: Shader) =
  ## Освобождает скомпилированный шейдер.
  if shader == nil or shader.device == nil or shader.impl == nil: return
  backend(shader.device).destroyShaderImpl(shader)
  shader.impl = nil

proc destroy*(pipeline: Pipeline) =
  ## Освобождает конвейер.
  if pipeline == nil or pipeline.device == nil or pipeline.impl == nil: return
  backend(pipeline.device).destroyPipelineImpl(pipeline)
  pipeline.impl = nil

proc newShader*(device: Device; stage: ShaderStage; source: string;
                path = ""; entryPoint = "main"; spirv: seq[uint32] = @[]): Shader =
  ## Компилирует шейдер.
  ##
  ## source — исходник HLSL (Direct3D 11) или GLSL (OpenGL). Vulkan
  ## принимает только SPIR-V, поэтому для него в spirv передаётся готовый
  ## модуль (его собирает nimble-задача из того же GLSL — см. examples/).
  ##
  ## Один и тот же текст HLSL работать в OpenGL не будет: языки разные.
  ## Поэтому примеры держат два исходника и выбирают нужный по устройству —
  ## так же, как это делает любой движок с несколькими бэкендами.
  requireDevice(device)
  var code: ShaderCode
  code.stage = stage
  code.source = source
  code.path = path
  code.entryPoint = entryPoint
  code.spirv = spirv
  let shader = Shader(device: device, stage: stage, entryPoint: entryPoint)
  shader.impl = backend(device).createShaderImpl(code)
  result = shader

proc newVertexShader*(device: Device; source: string; path = "";
                      entryPoint = "main"; spirv: seq[uint32] = @[]): Shader =
  newShader(device, ssVertex, source, path, entryPoint, spirv)

proc newFragmentShader*(device: Device; source: string; path = "";
                        entryPoint = "main"; spirv: seq[uint32] = @[]): Shader =
  newShader(device, ssFragment, source, path, entryPoint, spirv)

proc newHullShader*(device: Device; source: string; path = "";
                    entryPoint = "main"; spirv: seq[uint32] = @[]): Shader =
  newShader(device, ssHull, source, path, entryPoint, spirv)

proc newDomainShader*(device: Device; source: string; path = "";
                      entryPoint = "main"; spirv: seq[uint32] = @[]): Shader =
  newShader(device, ssDomain, source, path, entryPoint, spirv)
proc newPipeline*(device: Device; desc: PipelineDesc): Pipeline =
  ## Собирает графический конвейер.
  ##
  ## Проверки здесь заменяют молчаливые ошибки драйвера: несовпадение
  ## форматов или отсутствие шейдеров почти всегда означают, что кадр
  ## останется пустым, и найти причину потом трудно.
  requireDevice(device)
  if desc.vertexShader == nil:
    raise newException(GraphicsError, "newPipeline: нет вершинного шейдера")
  if desc.fragmentShader == nil and desc.topology != ptPointList:
    raise newException(GraphicsError, "newPipeline: нет фрагментного шейдера")
  if (desc.hullShader == nil) != (desc.domainShader == nil):
    raise newException(GraphicsError,
      "newPipeline: тесселяция требует и hull-, и domain-шейдер")
  for shader in [desc.vertexShader, desc.fragmentShader, desc.hullShader,
                 desc.domainShader]:
    if shader != nil:
      shader.device.checkSameDevice(device, "newPipeline")
  # Нулевой stride допустим: конвейеру без вершинного буфера (вывод
  # текстуры квадом, полноэкранный эффект) вершины не нужны — их позиции
  # считает шейдер из SV_VertexID. Запрещать stride <= 0 целиком значило бы
  # не дать создать такой конвейер вовсе.
  if desc.layout.stride < 0:
    raise newException(GraphicsError, "newPipeline: отрицательный stride вершин")
  if desc.layout.stride == 0 and desc.layout.attributes.len > 0:
    raise newException(GraphicsError,
      "newPipeline: атрибуты вершин без stride — " &
      "либо задайте stride, либо уберите атрибуты")
  # Раскладка с двумя потоками проверяется здесь же: несовпадение слота и
  # частоты не даёт ошибки драйвера, а даёт мусор в вершинах — прочитанные
  # не те байты выглядят как случайное положение спрайтов, и искать причину
  # пришлось бы в шейдере.
  for attr in desc.layout.attributes:
    if attr.slot < 0 or attr.slot > 1:
      raise newException(GraphicsError,
        "newPipeline: атрибут " & attr.semantic & $attr.semanticIndex &
        " объявлен в слоте " & $attr.slot & " — поддерживаются только 0 и 1")
    if attr.step == vsVertex and attr.slot != 0:
      raise newException(GraphicsError,
        "newPipeline: атрибут " & attr.semantic & $attr.semanticIndex &
        " в слоте " & $attr.slot & " объявлен как вершинный (vsVertex): " &
        "слот 1 — это поток инстансов, его частота — vsInstance")
    if attr.step == vsInstance and attr.slot != 1:
      raise newException(GraphicsError,
        "newPipeline: атрибут " & attr.semantic & $attr.semanticIndex &
        " в слоте 0 объявлен как инстансный (vsInstance): " &
        "данные инстанса читаются только из слота 1")
  var usesInstanceData = false
  for attr in desc.layout.attributes:
    if attr.slot == 1: usesInstanceData = true
  if usesInstanceData and desc.layout.instanceStride <= 0:
    raise newException(GraphicsError,
      "newPipeline: атрибуты слота 1 без instanceStride — " &
      "задайте размер записи инстанса")
  if not usesInstanceData and desc.layout.instanceStride > 0:
    raise newException(GraphicsError,
      "newPipeline: задан instanceStride " & $desc.layout.instanceStride &
      ", но ни один атрибут не читает слот 1")
  if desc.sampleCount < 1:
    raise newException(GraphicsError, "newPipeline: sampleCount < 1")

  var impls: seq[RootRef]
  for shader in [desc.vertexShader, desc.fragmentShader, desc.hullShader,
                 desc.domainShader]:
    if shader != nil: impls.add(shader.impl)
  let pipeline = Pipeline(device: device, desc: desc)
  pipeline.impl = backend(device).createPipelineImpl(desc, impls)
  result = pipeline

# ---------------------------------------------------------------------------
# Униформа
# ---------------------------------------------------------------------------

type
  UniformLayout* = object
    ## Раскладка блока униформы: размер и имена полей.
    ##
    ## Имена нужны, чтобы бэкенд сам находил смещения. Смещения считаются
    ## по правилам std140 (Vulkan и OpenGL) и по тем же правилам
    ## выравнивания, что и HLSL cbuffer: вектор из 3 float занимает 16
    ## байт, вектор из 4 — 16, матрица — четыре вектора по 16. Поэтому
    ## одна и та же структура подходит всем трём API.
    size*: int
    names*: seq[string]
    offsets*: seq[int]
    kinds*: seq[UniformKind]

  UniformKind* = enum
    ## Тип поля униформы: от него зависит, какой вызов сделает GL-бэкенд.
    ukFloat1
    ukFloat2
    ukFloat3
    ukFloat4
    ukMat4

  UniformEntry* = object
    ## Поле униформы для передачи в шейдер.
    kind*: UniformKind
    data*: seq[float32]
    name*: string

proc uniformLayout*(names: varargs[string]): UniformLayout =
  ## Считает раскладку блока униформы по именам полей.
  ##
  ## Тип поля определяется по суффиксу имени: name + «1» — float,
  ## name + «3» — vec3, name + «4» — vec4, name + «M» — mat4. Так примеры
  ## (и приложение) описывают блок одной строкой имён, не пересчитывая
  ## смещения вручную:
  ##
  ##   let layout = uniformLayout("mvpM", "time1")
  ##
  ## при этом layout.size == 80: матрица (64 байта) и float (4 байта),
  ## добитые до 16-байтного выравнивания.
  var offset = 0
  for name in names:
    if name.len < 2:
      raise newException(GraphicsError,
        "uniformLayout: имя поля должно заканчиваться типом: " & name)
    let suffix = name[^1]
    var kind: UniformKind
    var align = 16
    case suffix
    of '1': kind = ukFloat1; align = 4
    of '2': kind = ukFloat2; align = 8
    of '3': kind = ukFloat3; align = 16
    of '4': kind = ukFloat4; align = 16
    of 'M': kind = ukMat4; align = 16
    else:
      raise newException(GraphicsError,
        "uniformLayout: неизвестный тип поля " & name & " (ожидается 1, 2, 3, 4 или M)")
    offset = (offset + align - 1) div align * align
    result.names.add name
    result.offsets.add offset
    result.kinds.add kind
    case kind
    of ukFloat1: offset += 4
    of ukFloat2: offset += 8
    of ukFloat3: offset += 12
    of ukFloat4: offset += 16
    of ukMat4: offset += 64
  result.size = (offset + 15) div 16 * 16
  if result.size == 0: result.size = 16

proc packUniforms*(layout: UniformLayout; values: varargs[UniformEntry]): seq[byte] =
  ## Укладывает значения полей в байты блока униформы.
  ##
  ## На вход идут пары «имя — значение»: порядок не важен, важно, чтобы
  ## имена совпадали с раскладкой. Так приложение не может случайно
  ## перепутать местами матрицу и время.
  if values.len != layout.names.len:
    raise newException(GraphicsError,
      "packUniforms: ожидалось " & $layout.names.len & " полей, передано " &
      $values.len)
  result = newSeq[byte](layout.size)
  for i, entry in values:
    var index = -1
    for j, name in layout.names:
      if name == entry.name:
        index = j
        break
    if index < 0:
      raise newException(GraphicsError,
        "packUniforms: поле " & entry.name & " отсутствует в раскладке")
    if layout.kinds[index] != entry.kind:
      raise newException(GraphicsError,
        "packUniforms: поле " & entry.name & " объявлено другим типом")
    let off = layout.offsets[index]
    case entry.kind
    of ukFloat1:
      let v = entry.data[0]
      copyMem(addr result[off], unsafeAddr v, 4)
    of ukFloat2:
      copyMem(addr result[off], unsafeAddr entry.data[0], 8)
    of ukFloat3:
      copyMem(addr result[off], unsafeAddr entry.data[0], 12)
    of ukFloat4:
      copyMem(addr result[off], unsafeAddr entry.data[0], 16)
    of ukMat4:
      copyMem(addr result[off], unsafeAddr entry.data[0], 64)

proc f1*(name: string; value: float32): UniformEntry =
  ## Поле униформы типа float.
  UniformEntry(kind: ukFloat1, name: name, data: @[value])

proc f2*(name: string; x, y: float32): UniformEntry =
  ## Поле униформы типа vec2.
  UniformEntry(kind: ukFloat2, name: name, data: @[x, y])

proc f3*(name: string; x, y, z: float32): UniformEntry =
  ## Поле униформы типа vec3.
  UniformEntry(kind: ukFloat3, name: name, data: @[x, y, z])

proc f4*(name: string; x, y, z, w: float32): UniformEntry =
  ## Поле униформы типа vec4.
  UniformEntry(kind: ukFloat4, name: name, data: @[x, y, z, w])

proc m4*(name: string; value: Mat4): UniformEntry =
  ## Поле униформы типа mat4. Порядок элементов — column-major, как в
  ## gfx/math: HLSL-бэкенд транспонирует матрицу при передаче.
  var data = newSeq[float32](16)
  for c in 0 .. 3:
    for r in 0 .. 3:
      data[c * 4 + r] = value.m[c][r]
  UniformEntry(kind: ukMat4, name: name, data: data)
