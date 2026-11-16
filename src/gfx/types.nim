## Общие типы публичного API Nimedia.
##
## Здесь нет ни одного импорта графических API: типы описывают то, с чем
## работает приложение — устройство, буферы, текстуры, пайплайны, команды, —
## а как это выглядит в Direct3D 11, OpenGL и Vulkan, решают бэкенды из
## gfx/backends.
##
## Рекомендуемый порядок знакомства:
##
## 1. ApiKind, NativeWindow, DeviceOptions — что и куда рисуем;
## 2. PipelineDesc — состояние графического конвейера;
## 3. CommandBuffer и Command — записанные команды кадра;
## 4. Device, Buffer, Texture, Sampler, Shader, Pipeline — ресурсы.

import std/locks

type
  GraphicsError* = object of CatchableError
    ## Любая ошибка графического API: нет устройства, не скомпилировался
    ## шейдер, драйвер вернул ошибку. Сообщение всегда говорит, что именно
    ## не удалось, — приложение печатает его как есть.

  ApiKind* = enum
    ## Графический API, под который создаётся устройство.
    akDirect3D11 = "Direct3D 11"
    akOpenGL = "OpenGL"
    akVulkan = "Vulkan"

  PresentMode* = enum
    ## Как кадр попадает на экран.
    ##
    ## pmFifo — с вертикальной синхронизацией (есть везде), pmMailbox —
    ## без разрыва, но без ожидания (Vulkan/DXGI), pmImmediate — как есть,
    ## с возможным разрывом изображения.
    pmFifo
    pmMailbox
    pmImmediate

  TextureFormat* = enum
    ## Формат пикселя текстуры.
    ##
    ## Набор намеренно короткий: ровно то, что нужно цвету, глубине и
    ## трафарету. tfRGBA8Srgb — тот же RGBA8, но с аппаратным переходом
    ## в линейное пространство при выборке.
    tfRGBA8 = "RGBA8"
    tfBGRA8 = "BGRA8"
    tfRGBA8Srgb = "RGBA8 sRGB"
    tfDepth32 = "D32"
    tfDepth24Stencil8 = "D24S8"
      ## Глубина 24 бита плюс трафарет 8 бит. Нужен для рисования через
      ## трафарет (Stencil-and-Cover): отдельного буфера трафарета нет, он
      ## живёт вместе с глубиной.

  TextureUsage* = enum
    ## Для чего используется текстура. Набор — множество: одна текстура
    ## может быть и целью рендера, и источником для выборки (рендер в
    ## текстуру).
    tuSampled
    tuRenderTarget
    tuDepthStencil

  Color* = object
    ## Цвет в линейном пространстве, компоненты 0..1.
    r*, g*, b*, a*: float32

  ClearValue* = object
    ## Значения очистки цели рендера.
    color*: Color
    depth*: float32
    stencil*: uint32

  Viewport* = object
    ## Область вывода в пикселях цели рендера.
    x*, y*, width*, height*: float32
    minDepth*, maxDepth*: float32

  ScissorRect* = object
    ## Прямоугольник отсечения в пикселях цели рендера.
    ##
    ## В отличие от Viewport, который задаёт преобразование координат,
    ## scissor просто выбрасывает фрагменты за пределами прямоугольника —
    ## это дешёвый способ рисовать часть кадра (панели, полосы прокрутки).
    x*, y*: int32
    width*, height*: int32

  NativeWindow* = object
    ## Окно, в которое рисует устройство.
    ##
    ## Библиотека не создаёт окон и не зависит от NimWindow: ей нужен
    ## только дескриптор окна (HWND) и, для OpenGL на Windows, его DC.
    ## Примеры берут их у NimWindow:
    ##
    ##   let win = newWindow("Nimedia", 960, 640)
    ##   let device = newDevice(NativeWindow(handle: win.hwnd, hdc: win.hdc,
    ##                                       width: win.width, height: win.height),
    ##                          akOpenGL)
    handle*: pointer
      ## HWND (Windows). В будущем — дескриптор X11/Wayland-окна.
    hdc*: pointer
      ## DC окна — нужен только WGL. Direct3D и Vulkan его не читают.
    width*, height*: int32

  DeviceOptions* = object
    ## Параметры создания устройства.
    vsync*: bool
      ## Ждать вертикальную синхронизацию при показе кадра.
    presentMode*: PresentMode
      ## Режим показа. Используется там, где API его поддерживает
      ## (Vulkan, DXGI); OpenGL всегда меняет буферы по vsync.
    debugLayer*: bool
      ## Включить проверки: слой VK_LAYER_KHRONOS_validation в Vulkan,
      ## debug-контекст и GL_DEBUG_OUTPUT в OpenGL,
      ## D3D11_CREATE_DEVICE_DEBUG в Direct3D 11. В Direct3D 11 это ещё и
      ## имена объектов (SetPrivateData) и отчёт живых объектов
      ## (liveObjectReport) — основа поиска утечек памяти.
    depthFormat*: TextureFormat
      ## Формат буфера глубины главной цели. tfDepth32 пригоден везде.
    samples*: int
      ## Число выборок на пиксель для главной цели. 1 — выключено.
      ##
      ## Мультисэмплинг сглаживает края геометрии на уровне растеризатора:
      ## каждый пиксель накрывается несколькими выборками, и покрытие
      ## получается дробным без всякой геометрической ленты. Это дороже по
      ## памяти (цвет и глубина растут во столько раз, сколько выборок) и
      ## по пропускной способности, но даёт честное сглаживание для любого
      ## способа рисования, включая трафарет.
      ##
      ## Поддерживаются 1, 2, 4, 8, 16. Ноль означает 1.

  VertexFormat* = enum
    ## Формат одного атрибута вершины. Все форматы — числа с плавающей
    ## точкой: целочисленные атрибуты нужны только вычислительным
    ## пайплайнам.
    vfFloat1
    vfFloat2
    vfFloat3
    vfFloat4

  VertexStep* = enum
    ## Как часто атрибут читает новую вершину буфера.
    ##
    ## Обычный вершинный поток идёт по одной записи на вершину. Поток
    ## инстансов — по одной записи на инстанс: одна и та же геометрия
    ## (квад спрайта) рисуется N раз, и каждая копия получает свои данные
    ## из второй записи. Без этого инстансинг невозможен: шейдеру неоткуда
    ## взять «какой по счёту» спрайт рисуется.
    vsVertex
      ## Новая запись на каждую вершину (по умолчанию).
    vsInstance
      ## Новая запись на каждый инстанс: значения атрибута одинаковы для
      ## всех вершин одного инстанса.

  VertexAttribute* = object
    ## Один атрибут вершины.
    ##
    ## semantic и semanticIndex нужны Direct3D: входной layout сопоставляет
    ## элементы буфера с объявленными в HLSL семантиками (POSITION0,
    ## TEXCOORD0). OpenGL и Vulkan используют номер атрибута в списке
    ## VertexLayout.attributes как location, поэтому порядок атрибутов
    ## должен совпадать с layout(location = N) в шейдере.
    semantic*: string
    semanticIndex*: int
    format*: VertexFormat
    offset*: int
      ## Смещение от начала записи (вершины или инстанса) в байтах.
    slot*: int
      ## Из какого буфера читается атрибут: 0 — геометрия, 1 — инстансы.
      ##
      ## Слоты — не украшение: слот 0 и слот 1 привязываются независимо и
      ## имеют разный stride и разную частоту. Ноль остаётся значением по
      ## умолчанию, поэтому раскладки, написанные до инстансинга, читаются
      ## как прежде.
    step*: VertexStep
      ## Частота смены записи (см. VertexStep). У слота 0 она всегда
      ## vsVertex, у слота 1 — всегда vsInstance; несовпадение отвергается
      ## при создании пайплайна.

  VertexLayout* = object
    ## Раскладка записей вершинного и (необязательно) инстансного потоков.
    ##
    ## stride — размер записи геометрии (слот 0). instanceStride — размер
    ## записи инстанса (слот 1); ноль означает, что слота инстансов нет, и
    ## тогда все атрибуты обязаны быть вершинными. Два отдельных поля, а не
    ## массив: потоков ровно два, и приложению не нужно помнить, как они
    ## называются по номеру.
    stride*: int
    instanceStride*: int
      ## Размер одной записи инстанса в байтах. Ноль — инстансинга нет.
    attributes*: seq[VertexAttribute]

  PrimitiveTopology* = enum
    ## Как вершины собираются в примитивы.
    ptTriangleList
    ptTriangleStrip
    ptLineList
    ptPointList
    ptPatchList
      ## Патчи для тесселяции: каждая группа из patchControlPoints вершин
      ## порождает один патч, который обрабатывают hull- и domain-шейдеры.

  CullMode* = enum
    ## Какие грани отбрасывать.
    cmNone
    cmBack
    cmFront

  FrontFace* = enum
    ## Какая обмотка треугольника считается лицевой.
    ffCounterClockwise
    ffClockwise

  CompareOp* = enum
    ## Операция сравнения глубины (и шаблона).
    coNever
    coLess
    coEqual
    coLessEqual
    coGreater
    coNotEqual
    coGreaterEqual
    coAlways

  StencilOp* = enum
    ## Что делать с битами трафарета по результату проверки.
    ##
    ## Имена повторяют суть, а не API: keep — оставить, zero — обнулить,
    ## replace — записать опорное значение, incrSat/decrSat — прибавить или
    ## убавить единицу с насыщением (не выходя за 0 и 255), invert —
    ## побитово обратить.
    soKeep
    soZero
    soReplace
    soIncrSat
    soDecrSat
    soInvert

  StencilFaceState* = object
    ## Состояние трафарета для одной стороны грани.
    ##
    ## Стороны разделены, потому что при рисовании веером треугольников
    ## лицевая и обратная грани попадают в разные места, и именно это
    ## позволяет считать ненулевой обход: лицевые прибавляют, обратные
    ## убавляют.
    failOp*: StencilOp
      ## Проверка трафарета не прошла.
    depthFailOp*: StencilOp
      ## Трафарет прошёл, глубина — нет.
    passOp*: StencilOp
      ## Прошло всё.
    compare*: CompareOp
      ## Как сравнивать трафарет с опорным значением.

  StencilState* = object
    ## Состояние трафарета конвейера.
    ##
    ## Выключено по умолчанию: без него тест трафарета не выполняется вовсе,
    ## и запись в него не идёт.
    enabled*: bool
    front*: StencilFaceState
    back*: StencilFaceState
    readMask*: uint8
      ## Маска чтения при сравнении.
    writeMask*: uint8
      ## Маска записи: какие биты можно менять.

  BlendMode* = enum
    ## Режим смешивания цвета с уже нарисованным.
    bmNone
      ## Цвет заменяет содержимое цели.
    bmAlpha
      ## Обычная прозрачность: src * srcA + dst * (1 - srcA).
    bmAdditive
      ## Сложение: src * srcA + dst.

  FilterMode* = enum
    ## Фильтрация при выборке текстуры.
    fmNearest
    fmLinear

  AddressMode* = enum
    ## Что делать с координатами за пределами [0, 1].
    amClampToEdge
    amRepeat
    amMirror

  SamplerDesc* = object
    ## Состояние выборки текстуры.
    minFilter*: FilterMode
    magFilter*: FilterMode
    mipFilter*: FilterMode
    addressU*: AddressMode
    addressV*: AddressMode
    addressW*: AddressMode
    maxAnisotropy*: int
      ## 1 — без анизотропии; больше — сглаживание наклонных поверхностей.
    mipLodBias*: float32

  TextureDesc* = object
    ## Описание создаваемой текстуры.
    width*: int
    height*: int
    format*: TextureFormat
    usage*: set[TextureUsage]
    mipLevels*: int
    samples*: int
      ## Число выборок на пиксель для мультисэмплинга: 1 — обычная текстура,
      ## 2, 4, 8, 16 — сглаженная. Мультисэмплинговую текстуру нельзя читать
      ## в шейдере напрямую: её нужно сначала «разрешить» (resolve) в
      ## обычную, и делается это при завершении прохода рендера.
      ##
      ## Ноль означает 1: ноль — значение по умолчанию, а обычная текстура
      ## должна создаваться без мультисэмплинга.

  ShaderStage* = enum
    ## Стадия конвейера, для которой компилируется шейдер.
    ssVertex
    ssFragment
    ssGeometry
    ssHull
      ## Тесселяция: управляющий шейдер (HLSL Hull / GLSL TessControl).
    ssDomain
      ## Тесселяция: шейдер вычисления вершин (HLSL Domain / GLSL TessEval).
    ssCompute

  DeviceInfo* = object
    ## Что за устройство получилось — для интерфейса и логов.
    api*: ApiKind
    name*: string
      ## Имя адаптера: NVIDIA GeForce RTX 3050, WARP, Mesa …
    apiVersion*: string
      ## Версия API: 11.0, 4.5 core, 1.3.
    driverVersion*: string
      ## Версия драйвера, если API её сообщает.

  PipelineDesc* = object
    ## Полное состояние графического конвейера.
    ##
    ## Пайплайн неизменяем: чтобы рисовать иначе (другая обмотка, другой
    ## режим смешивания, глубины), создаётся другой пайплайн. Так же
    ## устроены все три API, и попытка менять состояние «на лету» всё равно
    ## приводила бы к пересозданию объектов драйвера.
    vertexShader*: Shader
    fragmentShader*: Shader
    hullShader*: Shader
      ## Необязателен; если задан — domainShader обязателен тоже.
    domainShader*: Shader
    layout*: VertexLayout
    topology*: PrimitiveTopology
    patchControlPoints*: int
      ## Число вершин в патче для ptPatchList: 3 — треугольный патч,
      ## 4 — четырёхугольный. Должно совпадать с объявленным в hull-шейдере
      ## (HLSL: [domain("tri")] перед функцией; GLSL: layout(vertices = 3)).
    cull*: CullMode
    frontFace*: FrontFace
    depthTest*: bool
    depthWrite*: bool
    depthCompare*: CompareOp
    blend*: BlendMode
    colorFormat*: TextureFormat
      ## Формат цветовой цели, с которой совместим пайплайн.
    depthFormat*: TextureFormat
      ## Формат цели глубины; tfDepth32, если глубина не нужна.
    sampleCount*: int
    stencil*: StencilState
      ## Тест и запись трафарета. По умолчанию выключен.
    stencilOnly*: bool
      ## Писать только трафарет, не трогая цвет.
      ##
      ## Так делается первый проход Stencil-and-Cover: он заполняет трафарет,
      ## а цвет не меняет. Название выбрано «от обратного» намеренно: нулевое
      ## значение объекта должно означать обычное рисование, поэтому поле
      ## называется «только трафарет», а не «писать цвет».
    name*: string
      ## Имя для отладочных сообщений.

  CommandKind* = enum
    ## Тип записанной команды.
    ckBeginRenderPass
    ckEndRenderPass
    ckSetViewport
    ckSetScissor
    ckBindPipeline
    ckBindVertexBuffer
    ckBindIndexBuffer
    ckSetUniform
    ckSetTexture
    ckDraw
    ckDrawIndexed
    ckResolve

  Command* = object
    ## Одна команда командного буфера.
    ##
    ## Объект «плоский»: поля всех команд лежат рядом. Записей в кадре
    ## десятки, а не миллионы, поэтому экономить на вариантах незачем, зато
    ## запись остаётся простой, а чтение — предсказуемым.
    kind*: CommandKind
    colorTarget*: Texture
    depthTarget*: Texture
    clearColor*: Color
    clearDepth*: float32
    clearStencil*: uint32
    clearColorEnabled*: bool
    clearDepthEnabled*: bool
    clearStencilEnabled*: bool
    stencilRef*: uint32
      ## Опорное значение трафарета для этой команды рисования.
    viewport*: Viewport
    scissor*: ScissorRect
    pipeline*: Pipeline
    buffer*: Buffer
    offset*: int
    slot*: int
      ## Слот привязки: у вершинного буфера — какой поток (0 — геометрия,
      ## 1 — инстансы), у текстуры — номер регистра t#/s#. У остальных
      ## команд не читается.
    texture*: Texture
    sampler*: Sampler
    uniform*: seq[byte]
    count*: int
    first*: int
    baseVertex*: int
    instanceCount*: int
      ## Сколько копий геометрии нарисовать. 1 — обычное рисование; больше —
      ## инстансинг, и тогда данные инстанса читаются из слота 1.
    firstInstance*: int
      ## Первый инстанс. Не увеличивает смещение вершины: он сдвигает
      ## индексацию потока инстансов — ровно то, что нужно сегменту, у
      ## которого смещение не кратно 16 байтам.
    resolveSource*: Texture
      ## Мультисэмплинговая цель, из которой сводить.
    resolveTarget*: Texture
      ## Обычная текстура, в которую свести.

  BufferKind* = enum
    ## Назначение буфера.
    bkVertex
    bkIndex
    bkUniform

  BufferUsage* = enum
    ## Как часто содержимое буфера меняется.
    buStatic
      ## Загружается один раз.
    buDynamic
      ## Меняется каждый кадр: буфер создаётся так, чтобы драйверу было
      ## выгодно переписывать память.

  Device* = ref object
    ## Устройство: владелец ресурсов и точка входа в API.
    api*: ApiKind
    info*: DeviceInfo
    options*: DeviceOptions
    execLock*: Lock
      ## Блокировка исполнения команд: submit может прийти из другого
      ## потока, чем запись, а драйвер обязан видеть команды по одной.
    width*: int32
    height*: int32
    impl*: RootRef
      ## Состояние бэкенда. Приложение его не трогает.
    backbuffer*: Texture
      ## Текущая цель кадра. Меняется в beginFrame.
    depthTarget*: Texture
      ## Буфер глубины главной цели, созданный под размер окна.
    frameIndex*: int

  Buffer* = ref object
    ## Вершинный, индексный или униформ-буфер.
    device*: Device
    kind*: BufferKind
    usage*: BufferUsage
    size*: int
      ## Размер в байтах.
    stride*: int
      ## Размер одной вершины для bkVertex; иначе 0.
    name*: string
    impl*: RootRef

  Texture* = ref object
    ## Двумерная текстура: цвет, глубина или цель рендера.
    device*: Device
    width*: int32
    height*: int32
    format*: TextureFormat
    usage*: set[TextureUsage]
    mipLevels*: int32
    samples*: int32
      ## Число выборок на пиксель. 1 — обычная текстура.
    name*: string
    isBackbuffer*: bool
      ## Текстура-обёртка вокруг буфера обмена: её не создают и не
      ## уничтожают вручную.
    impl*: RootRef

  ResolveTarget* = object
    ## Куда «разрешить» мультисэмплинговую цель рендера.
    ##
    ## Мультисэмплинговая текстура не читается шейдером: у неё несколько
    ## значений на пиксель, и выборка требует индекса выборки. Поэтому кадр
    ## рисуется в мультисэмплинговую цель, а в конце прохода растеризатор
    ## сводит выборки в обычную текстуру — это и есть resolve.
    texture*: Texture
    ## Текстура, в которую свести результат. Формат должен совпадать с
    ## форматом цветовой цели, размер — тоже.

  Sampler* = ref object
    ## Состояние выборки текстуры.
    device*: Device
    desc*: SamplerDesc
    impl*: RootRef

  Shader* = ref object
    ## Скомпилированный шейдер.
    device*: Device
    stage*: ShaderStage
    entryPoint*: string
    impl*: RootRef

  Pipeline* = ref object
    ## Неизменяемый графический конвейер.
    device*: Device
    desc*: PipelineDesc
    impl*: RootRef

  CommandBuffer* = ref object
    ## Список команд, записанный одним потоком и исполненный при submit.
    ##
    ## Запись — это чистое добавление в seq: никаких вызовов API и
    ## никакой синхронизации, поэтому несколько потоков могут писать свои
    ## командные буферы одновременно. Исполняет команды submit на
    ## потоке-владельце устройства; там же — единственная блокировка на
    ## всё устройство.
    device*: Device
    label*: string
    commands*: seq[Command]
    recording*: bool

# ---------------------------------------------------------------------------
# Значения по умолчанию
# ---------------------------------------------------------------------------

proc defaultDeviceOptions*(): DeviceOptions =
  ## Типичные параметры: вертикальная синхронизация, без отладки.
  DeviceOptions(vsync: true, presentMode: pmFifo, debugLayer: false,
                depthFormat: tfDepth32)

proc defaultSamplerDesc*(): SamplerDesc =
  ## Линейная фильтрация с повтором координат — то, что нужно текстуре куба.
  SamplerDesc(minFilter: fmLinear, magFilter: fmLinear, mipFilter: fmLinear,
              addressU: amRepeat, addressV: amRepeat, addressW: amRepeat,
              maxAnisotropy: 1, mipLodBias: 0.0'f32)

proc defaultClearValue*(): ClearValue =
  ## Тёмно-синий фон и самая дальняя глубина.
  ClearValue(color: Color(r: 0.07'f32, g: 0.09'f32, b: 0.13'f32, a: 1.0'f32),
             depth: 1.0'f32, stencil: 0)

proc rgba*(r, g, b: float32; a = 1.0'f32): Color =
  ## Короткая запись цвета.
  Color(r: r, g: g, b: b, a: a)

proc formatBytes*(format: TextureFormat): int =
  ## Размер одного пикселя в байтах.
  case format
  of tfRGBA8, tfBGRA8, tfRGBA8Srgb: 4
  of tfDepth32: 4
  of tfDepth24Stencil8: 4

proc isDepthFormat*(format: TextureFormat): bool =
  ## Формат хранит глубину, а не цвет.
  format in {tfDepth32, tfDepth24Stencil8}

proc hasStencil*(format: TextureFormat): bool =
  ## У формата есть биты трафарета.
  format == tfDepth24Stencil8

const SupportedSamples* = [1, 2, 4, 8, 16]
  ## Уровни мультисэмплинга, которые понимает библиотека.
  ##
  ## Список — то, что поддерживают все три API. Фактическую поддержку
  ## конкретного формата на конкретной карте проверяет драйвер; если
  ## уровень не подходит, создание текстуры сообщит об ошибке.

proc normalizeSamples*(samples: int): int =
  ## Приводит число выборок к допустимому: ноль означает 1, остальное —
  ## ближайший поддерживаемый уровень.
  if samples <= 1: return 1
  for s in SupportedSamples:
    if s >= samples: return s
  16

proc sampleCount*(desc: TextureDesc): int =
  ## Сколько выборок у текстуры по её описанию.
  normalizeSamples(desc.samples)

proc colorString*(color: Color): string =
  ## Цвет в виде rgba(1.00, 0.50, 0.25, 1.00).
  "rgba(" & $color.r & ", " & $color.g & ", " & $color.b & ", " & $color.a & ")"

type
  MemoryStats* = object
    ## Сводка памяти, занятой живыми объектами API (device.memoryStats).
    ##
    ## Байты считаются по описанию ресурса: буфер — его размер, текстура —
    ## сумма по всем мипам с учётом числа выборок, шейдер — размер байткода,
    ## цепочка обмена — её буферы цвета. Это оценка снизу: драйвер может
    ## выделять больше (выравнивание, тайлинг). Представления и состояния
    ## байтов не имеют и считаются только объектами. Память видеоадаптера
    ## целиком считается отдельно (IDXGIAdapter3::QueryVideoMemoryInfo);
    ## в сводку она не входит.
    totalBytes*: int
      ## Буферы + текстуры + байткод шейдеров + буферы цепочки обмена.
    objectCount*: int
      ## Все живые COM-объекты, включая представления и состояния.
    bufferCount*: int
      ## Вершинные, индексные и uniform-буферы.
    buffersBytes*: int
    textureCount*: int
    texturesBytes*: int
    shaderCount*: int
      ## Шейдерные объекты и их байткоды (ID3DBlob).
    shadersBytes*: int
      ## Байткод шейдеров.
    viewCount*: int
      ## SRV, RTV, DSV — представления, а не ресурсы.
    stateCount*: int
      ## Состояния (rasterizer, depth-stencil, blend) и input layout.
    samplerCount*: int
    swapchainBytes*: int
      ## Буферы цвета цепочки обмена. Цепочка одна, счётчика не нужно.

  VideoMemoryInfo* = object
    ## Сколько видеопамяти занято по данным драйвера (device.videoMemory).
    ##
    ## Дополняет MemoryStats, а не заменяет: память считают по-разному.
    ## MemoryStats знает только то, что создало приложение через API, и
    ## потому отвечает на вопрос «сколько я попросил». VideoMemoryInfo
    ## отвечает на вопрос «сколько реально занято в адаптере» — вместе с
    ## выравниванием, тайлингом и тем, что драйвер держит в своём пуле после
    ## освобождения.
    ##
    ## Отсюда обычный способ отличить утечку от накладных расходов: если
    ## MemoryStats.texturesBytes упал, а `usageBytes` нет, приложение
    ## ресурсы отпустило, и память держит драйвер или другое приложение.
    budgetBytes*: uint64
      ## Сколько драйвер разрешает занять этому приложению сейчас.
    usageBytes*: uint64
      ## Сколько занято фактически.
    availableBytes*: uint64
      ## Сколько осталось свободного в бюджете.
    reservationBytes*: uint64
      ## Сколько зарезервировано заранее.
    valid*: bool
      ## Данные получены. false — бэкенд или система такого не умеют, и все
      ## числа нулевые (это не то же самое, что «занято ноль»).

# ---------------------------------------------------------------------------
# Память процесса
# ---------------------------------------------------------------------------
#
# Стоит рядом с MemoryStats, потому что читается вместе с ней: одна цифра
# отвечает «сколько я попросил у API», другая — «сколько занял процесс».

when defined(windows):
  type
    ProcessMemoryCountersInternal = object
      ## Раскладка PROCESS_MEMORY_COUNTERS из psapi.h.
      ##
      ## Своя, а не из заголовков: Nimedia не тянет winapi целиком, и
      ## раскладка здесь фиксированная — она не менялась с Windows XP.
      cb: uint32
      pageFaultCount: uint32
      peakWorkingSetSize: csize_t
      workingSetSize: csize_t
      quotaPeakPagedPoolUsage: csize_t
      quotaPagedPoolUsage: csize_t
      quotaPeakNonPagedPoolUsage: csize_t
      quotaNonPagedPoolUsage: csize_t
      pagefileUsage: csize_t
      peakPagefileUsage: csize_t
      privateUsage: csize_t

  proc getCurrentProcess(): int {.stdcall, dynlib: "kernel32",
                                  importc: "GetCurrentProcess".}
  proc getProcessMemoryInfo(process: int;
                            counters: ptr ProcessMemoryCountersInternal;
                            cb: uint32): bool {.stdcall, dynlib: "psapi",
                                               importc: "GetProcessMemoryInfo".}
  proc emptyWorkingSet(process: int): bool {.stdcall, dynlib: "psapi",
                                            importc: "EmptyWorkingSet".}

  proc processMemoryBytes*(): tuple[workingSet, privateBytes,
                                    peakWorkingSet: int] =
    ## Память процесса: рабочий набор, приватные страницы, пик.
    ##
    ## Рабочий набор — сколько физической памяти отображено на процесс
    ## сейчас. После освобождения крупного ресурса он падает не сразу:
    ## страницы остаются в наборе, пока система не заберёт их под давление.
    ## Приватные страницы — сколько процесс занял и не отдал; это то же
    ## число, что показывает диспетчер задач, и именно оно падает, когда
    ## память действительно отпущена.
    var counters: ProcessMemoryCountersInternal
    if getProcessMemoryInfo(getCurrentProcess(), addr counters,
                            uint32(sizeof(ProcessMemoryCountersInternal))):
      (int(counters.workingSetSize), int(counters.privateUsage),
       int(counters.peakWorkingSetSize))
    else:
      (0, 0, 0)

  proc trimProcessWorkingSetImpl*(): bool =
    ## Просит систему выгрузить рабочий набор процесса.
    ##
    ## Только для отладки: делает немедленно то, что система сделала бы под
    ## давлением. После этого рабочий набор показывает, сколько памяти
    ## процесс держит на самом деле.
    emptyWorkingSet(getCurrentProcess())
else:
  proc processMemoryBytes*(): tuple[workingSet, privateBytes,
                                    peakWorkingSet: int] =
    ## Вне Windows счётчиков нет; сводка остаётся нулевой.
    (0, 0, 0)

  proc trimProcessWorkingSetImpl*(): bool = false

# ---------------------------------------------------------------------------
# Проверки и мелочи
# ---------------------------------------------------------------------------

proc requireDevice*(device: Device) =
  ## Устройство должно быть создано: почти каждый вызов API начинается с
  ## этой проверки, чтобы ошибка была внятной, а не «nil dereference».
  if device == nil:
    raise newException(GraphicsError, "Nimedia: устройство не создано (nil)")

proc checkSameDevice*(a, b: Device; what: string) =
  ## Ресурсы разных устройств нельзя смешивать: у Vulkan и D3D11 это
  ## отдельные адресные пространства, и такая ошибка должна быть поймана
  ## до вызова драйвера.
  if a != b:
    raise newException(GraphicsError,
      what & ": ресурс принадлежит другому устройству")
