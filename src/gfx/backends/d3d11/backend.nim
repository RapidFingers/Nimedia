## Direct3D 11 + DXGI бэкенд Nimedia.
##
## Что где лежит:
##
## * устройство, контекст и цепочка обмена (swap chain) создаются в
##   newD3D11Backend; цепочка принадлежит окну и пересоздаётся в resize;
## * пайплайн — это набор объектов D3D11: вершинный и пиксельный шейдеры,
##   input layout, rasterizer/depth-stencil/blend/sampler state. В D3D11
##   нет единого объекта pipeline, и бэкенд собирает его из этих частей;
## * униформа — cbuffer b0 с частотой обновления «на вызов рисования»:
##   данные копируются в динамический буфер прямо в execute, а
##   Map/Unmap(DISCARD) сообщает драйверу, что старые данные больше не
##   нужны;
## * HLSL-компилятор (d3dcompiler_47.dll) есть в составе Windows, поэтому
##   примеры компилируют шейдеры во время работы и не требуют внешних
##   инструментов.

import std/strutils
import std/tables
import std/locks
import std/syncio

import directx/d3d_core
import gfx/types
import gfx/backend

type
  LiveObjKind* = enum
    ## Категория COM-объекта в реестре: от неё зависит, в какую сумму
    ## байтов он попадает. Ресурсы весят байты, представления и состояния —
    ## нет (они считаются объектами).
    loBuffer
    loTexture
    loView
      ## SRV, RTV, DSV — байтов не имеют, держатся на ресурсе.
    loShader
      ## Шейдерный объект D3D11 (vs/ps/hs/ds).
    loBlob
      ## Байткод шейдера (ID3DBlob) — весит столько, сколько байткода.
    loState
      ## Состояния rasterizer/depth-stencil/blend и input layout.
    loSampler
    loSwapchain
      ## Цепочка обмена: байты считаются по её буферам цвета.

  LiveObj* = object
    kind*: LiveObjKind
    bytes*: int
    name*: string
      ## Наше имя объекта (совпадает с тем, что задано SetPrivateData):
      ## по нему отчёт отладочного слоя показывает виновника утечки.

  D3DBuffer* = ref object of RootObj
    resource*: pointer
    kind*: BufferKind
    size*: int

  D3DTexture* = ref object of RootObj
    resource*: pointer
    srv*: pointer
      ## Shader resource view — как текстура видится шейдером.
    rtv*: pointer
      ## Render target view — как текстура видна как цель рендера.
    dsv*: pointer
      ## Depth stencil view — если это буфер глубины.

  D3DSampler* = ref object of RootObj
    state*: pointer

  D3DShader* = ref object of RootObj
    handle*: pointer
      ## Объект шейдера D3D11 (ID3D11VertexShader или ID3D11PixelShader).
    blob*: pointer
      ## ID3DBlob с байткодом: нужен, чтобы собрать input layout.
    bytecode*: pointer
    bytecodeSize*: csize_t
    stage*: ShaderStage

  D3DPipeline* = ref object of RootObj
    vertexShader*: pointer
    pixelShader*: pointer
    inputLayout*: pointer
    hullShader*: pointer
    domainShader*: pointer
    rasterizer*: pointer
    depthStencil*: pointer
    blend*: pointer
    desc*: PipelineDesc

  D3DBackend* = ref object of BackendDevice
    device*: pointer
    context*: pointer
    swapChain*: pointer
    window*: NativeWindow
    backbufferTexture*: Texture
    RTV*: pointer
    depthTexture*: Texture

    DSV*: pointer
    uniformBuffer*: pointer
      ## b0: один буфер на кадр, переписывается с DISCARD.
    uniformCapacity*: int
    currentPipeline*: D3DPipeline
    currentStencilRef*: uint32
      ## Опорное значение трафарета, с которым привязан текущий пайплайн.
    depthFormat*: TextureFormat
      ## Формат буфера глубины окна. D24S8 нужен, чтобы был трафарет.
    resolveCount*: int
      ## Сколько раз за кадр сводился мультисэмплинг (для счётчиков).
    live*: Table[pointer, LiveObj]
      ## Реестр живых COM-объектов, созданных бэкендом: ключ — указатель.
      ## Работает и без отладочного слоя — это источник memoryStats и список
      ## «освободить всё при close».
    liveBytes*: array[LiveObjKind, int]
      ## Суммы байтов по категориям, поддерживаются в реестре.
    liveCount*: array[LiveObjKind, int]
      ## Число объектов по категориям.
    regLock*: Lock
      ## Реестр трогают create/destroy, и ресурсы приложение может создавать
      ## не в том потоке, в котором рисует.
    d3dDebug*: pointer
      ## ID3D11Debug: nil, если отладочный слой недоступен.
    infoQueue*: pointer
      ## ID3D11InfoQueue — через неё отчёт живых объектов попадает в строку,
      ## а не только в debug output.
    namesEnabled*: bool
      ## Называть ли объекты (SetPrivateData). Имена нужны только отчёту
      ## отладочного слоя, поэтому задаются при options.debugLayer —
      ## сам вызов стоит время на каждом создании объекта.


const
  DXGI_FORMAT_R8G8B8A8_UNORM = 28'u32
  DXGI_FORMAT_R8G8B8A8_UNORM_SRGB = 29'u32
  DXGI_FORMAT_B8G8R8A8_UNORM = 87'u32
  DXGI_FORMAT_D32_FLOAT = 40'u32
  DXGI_FORMAT_D24_UNORM_S8_UINT = 45'u32
  DXGI_FORMAT_R32_TYPELESS = 39'u32
  DXGI_FORMAT_R32_FLOAT = 41'u32
  D3D11_SRV_DIMENSION_TEXTURE2D = 4'u32

  D3D11_USAGE_DEFAULT = 0'u32
  D3D11_USAGE_IMMUTABLE = 1'u32
  D3D11_USAGE_DYNAMIC = 2'u32
  D3D11_USAGE_STAGING = 3'u32
  D3D11_CPU_ACCESS_READ = 0x20000'u32
  D3D11_MAP_READ = 1'u32

  D3D11_BIND_VERTEX_BUFFER = 0x1'u32
  D3D11_BIND_INDEX_BUFFER = 0x2'u32
  D3D11_BIND_CONSTANT_BUFFER = 0x4'u32
  D3D11_BIND_SHADER_RESOURCE = 0x8'u32
  D3D11_BIND_RENDER_TARGET = 0x20'u32
  D3D11_BIND_DEPTH_STENCIL = 0x40'u32

  D3D11_CPU_ACCESS_WRITE = 0x10000'u32

  D3D11_RESOURCE_MISC_SHARED = 0x2'u32

  D3D11_MAP_WRITE_DISCARD = 4'u32
  D3D11_MAP_WRITE = 2'u32

  D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST = 4'u32
  D3D11_PRIMITIVE_TOPOLOGY_TRIANGLESTRIP = 5'u32
  D3D11_PRIMITIVE_TOPOLOGY_LINELIST = 2'u32
  D3D11_PRIMITIVE_TOPOLOGY_POINTLIST = 1'u32

  D3D11_FILL_SOLID = 3'u32
  D3D11_CULL_NONE = 1'u32
  D3D11_CULL_FRONT = 2'u32
  D3D11_CULL_BACK = 3'u32

  D3D11_COMPARISON_NEVER = 1'u32
  D3D11_COMPARISON_LESS = 2'u32
  D3D11_COMPARISON_EQUAL = 3'u32
  D3D11_COMPARISON_LESS_EQUAL = 4'u32
  D3D11_COMPARISON_GREATER = 5'u32
  D3D11_COMPARISON_NOT_EQUAL = 6'u32
  D3D11_COMPARISON_GREATER_EQUAL = 7'u32
  D3D11_COMPARISON_ALWAYS = 8'u32

  D3D11_FILTER_MIN_MAG_MIP_POINT = 0'u32
  D3D11_FILTER_MIN_MAG_MIP_LINEAR = 0x15'u32
  D3D11_FILTER_ANISOTROPIC = 0x55'u32
  D3D11_TEXTURE_ADDRESS_WRAP = 1'u32
  D3D11_TEXTURE_ADDRESS_MIRROR = 2'u32
  D3D11_TEXTURE_ADDRESS_CLAMP = 3'u32

  D3D11_BLEND_ZERO = 1'u32
  D3D11_BLEND_ONE = 2'u32
  D3D11_BLEND_SRC_ALPHA = 5'u32
  D3D11_BLEND_INV_SRC_ALPHA = 6'u32
  D3D11_BLEND_OP_ADD = 1'u32

  D3D11_FLOAT32_MAX = 3.4028234663852886e38'f32
# ---------------------------------------------------------------------------
# Вспомогательные преобразования
# ---------------------------------------------------------------------------

proc dxgiFormat(format: TextureFormat): uint32 =
  case format
  of tfRGBA8: DXGI_FORMAT_R8G8B8A8_UNORM
  of tfBGRA8: DXGI_FORMAT_B8G8R8A8_UNORM
  of tfRGBA8Srgb: DXGI_FORMAT_R8G8B8A8_UNORM_SRGB
  of tfDepth32: DXGI_FORMAT_D32_FLOAT
  of tfDepth24Stencil8: DXGI_FORMAT_D24_UNORM_S8_UINT

proc dxgiFormatView(format: TextureFormat): uint32 =
  ## Формат resource view. Для глубины он совпадает с форматом ресурса.
  dxgiFormat(format)

proc d3dTopology(topology: PrimitiveTopology; patchControlPoints: int): uint32 =
  ## Топология примитивов D3D11.
  ##
  ## У патчей число контрольных точек закодировано в самой константе:
  ## D3D11_PRIMITIVE_TOPOLOGY_N_CONTROL_POINT_PATCHLIST == 32 + N. Значение
  ## 33 — это патч из одной точки, а не из трёх: с ним hull-шейдер получает
  ## один контрольный вход, треугольник не порождается и на экране пусто.
  case topology
  of ptTriangleList: D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST
  of ptTriangleStrip: D3D11_PRIMITIVE_TOPOLOGY_TRIANGLESTRIP
  of ptLineList: D3D11_PRIMITIVE_TOPOLOGY_LINELIST
  of ptPointList: D3D11_PRIMITIVE_TOPOLOGY_POINTLIST
  of ptPatchList: uint32(32 + max(1, min(32, patchControlPoints)))

proc d3dCompare(op: CompareOp): uint32 =
  case op
  of coNever: D3D11_COMPARISON_NEVER
  of coLess: D3D11_COMPARISON_LESS
  of coEqual: D3D11_COMPARISON_EQUAL
  of coLessEqual: D3D11_COMPARISON_LESS_EQUAL
  of coGreater: D3D11_COMPARISON_GREATER
  of coNotEqual: D3D11_COMPARISON_NOT_EQUAL
  of coGreaterEqual: D3D11_COMPARISON_GREATER_EQUAL
  of coAlways: D3D11_COMPARISON_ALWAYS

proc d3dStencilOp(op: StencilOp): uint32 =
  ## Операция над трафаретом в терминах D3D11.
  case op
  of soKeep: D3D11_STENCIL_OP_KEEP
  of soZero: 2'u32                        # D3D11_STENCIL_OP_ZERO
  of soReplace: 3'u32                     # D3D11_STENCIL_OP_REPLACE
  of soIncrSat: 7'u32                     # D3D11_STENCIL_OP_INCR_SAT
  of soDecrSat: 8'u32                     # D3D11_STENCIL_OP_DECR_SAT
  of soInvert: 6'u32                      # D3D11_STENCIL_OP_INVERT

proc d3dStencilFace(face: StencilFaceState): D3D11_DEPTH_STENCILOP_DESC =
  result.StencilFailOp = d3dStencilOp(face.failOp)
  result.StencilDepthFailOp = d3dStencilOp(face.depthFailOp)
  result.StencilPassOp = d3dStencilOp(face.passOp)
  result.StencilFunc = d3dCompare(face.compare)

proc d3dAddress(mode: AddressMode): uint32 =
  case mode
  of amClampToEdge: D3D11_TEXTURE_ADDRESS_CLAMP
  of amRepeat: D3D11_TEXTURE_ADDRESS_WRAP
  of amMirror: D3D11_TEXTURE_ADDRESS_MIRROR

proc d3dSemanticFormat(format: VertexFormat): uint32 =
  ## DXGI_FORMAT элемента input layout.
  const
    DXGI_FORMAT_R32_FLOAT = 41'u32
    DXGI_FORMAT_R32G32_FLOAT = 16'u32
    DXGI_FORMAT_R32G32B32_FLOAT = 6'u32
    DXGI_FORMAT_R32G32B32A32_FLOAT = 2'u32
  case format
  of vfFloat1: DXGI_FORMAT_R32_FLOAT
  of vfFloat2: DXGI_FORMAT_R32G32_FLOAT
  of vfFloat3: DXGI_FORMAT_R32G32B32_FLOAT
  of vfFloat4: DXGI_FORMAT_R32G32B32A32_FLOAT

proc hr(hr: HRESULT; what: string) =
  ## Проверка результата COM-вызова: любая ошибка становится исключением с
  ## расшифровкой кода (DRIVER_INTERNAL_ERROR, INVALIDARG и т. д.).
  if hr < 0:
    raise newException(GraphicsError,
      "Direct3D 11: " & what & " (HRESULT 0x" & toHex(uint32(hr and 0xFFFF_FFFF), 8) & ")")

# ---------------------------------------------------------------------------
# Реестр живых объектов
# ---------------------------------------------------------------------------
#
# Отладочный слой Direct3D умеет напечатать все живые объекты устройства
# (ReportLiveDeviceObjects), но не говорит «сколько байт занято» и не
# помнит, кто создал объект. Поэтому учёт двойной: свой реестр (байты и
# имена — источники memoryStats и списка «освободить при close») и отчёт
# драйвера (типы и refcount — сверка с правдой на этапе close).

proc track*(b: D3DBackend; obj: pointer; kind: LiveObjKind; bytes: int;
            name: string) =
  ## Ставит COM-объект на учёт. Каждый объект регистрируется по одному
  ## указателю: ресурс и каждый его view отдельно.
  ##
  ## Повторная регистрация того же указателя НЕ увеличивает счётчик.
  ## Это не педантизм: Direct3D 11 дедуплицирует неизменяемые состояния
  ## (input layout, rasterizer, depth-stencil, blend) — два конвейера с
  ## одинаковыми параметрами получают ОДИН COM-объект. Учёт по указателю
  ## тогда обязан считать его один раз, иначе destroy первого конвейера
  ## снимает запись, а destroy второго ничего не находит, и в сводке
  ## навсегда остаются «лишние» состояния. Именно так два конвейера
  ## тесселяции показывали восемь состояний вместо шести и «текли» на два
  ## объекта за каждый Drawable.
  if obj == nil: return
  acquire(b.regLock)
  let already = b.live.hasKey(obj)
  b.live[obj] = LiveObj(kind: kind, bytes: bytes, name: name)
  if not already:
    inc b.liveBytes[kind], bytes
    inc b.liveCount[kind]
  release(b.regLock)

proc untrack*(b: D3DBackend; obj: pointer): LiveObj =
  ## Снимает объект с учёта и отдаёт его описание (для сообщений).
  ## Повторный вызов безопасен: объекта в реестре уже нет, суммы не трогаются.
  if obj == nil: return LiveObj(kind: loBuffer, bytes: 0, name: "")
  acquire(b.regLock)
  var info: LiveObj
  let had = b.live.pop(obj, info)
  if had:
    dec b.liveBytes[info.kind], info.bytes
    dec b.liveCount[info.kind]
  release(b.regLock)
  result = info

proc nameObject*(b: D3DBackend; obj: pointer; name: string) =
  ## Называет объект для отчётов отладочного слоя. Без имени отчёт показывает
  ## только тип и указатель, и виновника утечки по нему не найти.
  if b.namesEnabled and obj != nil and name.len > 0:
    d3dSetObjectName(obj, name)

proc textureBytes*(texture: Texture): int =
  ## Оценка памяти текстуры: сумма по мипам (каждый вчетверо меньше
  ## предыдущего), умноженная на число выборок. Глубина-трафарет считается
  ## по своему формату. Драйвер может выделять больше (выравнивание,
  ## тайлинг) — это оценка снизу.
  var w = int(texture.width)
  var h = int(texture.height)
  let bpp = texture.format.formatBytes()
  for _ in 0 ..< texture.mipLevels:
    result += w * h * bpp
    w = max(1, w div 2)
    h = max(1, h div 2)
  result *= max(int(texture.samples), 1)

proc swapchainBytes*(width, height: int32): int =
  ## Буферы цвета цепочки: формат всегда RGBA8 (4 байта), буферов два.
  int(width) * int(height) * 4 * 2

proc releaseLive*(b: D3DBackend): int =
  ## Отпускает всё, что осталось живым в реестре, и возвращает их число.
  ##
  ## По контракту close приложение может не вызывать destroy: объекты всё
  ## равно не нужны, и память отдаст драйвер. Без этого релиза отчёт
  ## отладочного слоя при закрытии показывал бы «утечки», которых нет —
  ## объекты, сознательно оставленные на устройстве.
  acquire(b.regLock)
  var leftovers: seq[pointer] = @[]
  for obj in b.live.keys:
    leftovers.add obj
  release(b.regLock)
  for obj in leftovers:
    discard untrack(b, obj)
    comRelease(obj)
  result = leftovers.len

proc drainInfoQueue*(b: D3DBackend): seq[string] =
  ## Забирает все сообщения из ID3D11InfoQueue и очищает очередь.
  ##
  ## Очередь копит всё, что слой отладки сказал с прошлого чтения: отчёт
  ## живых объектов, предупреждения привязок, наши собственные сообщения.
  if b.infoQueue == nil: return @[]
  let count = int(d3dInfoQueueGetNumStoredMessages(b.infoQueue))
  result = newSeqOfCap[string](max(count, 1))
  for i in 0 ..< count:
    # Двухфазное чтение: первый вызов без буфера отдаёт требуемый размер —
    # это структура плюс текст описания. Буфер выделяется целиком: слой
    # копирует в него и D3D11_MESSAGE, и текст (pDescription указывает
    # внутрь буфера), поэтому 32 байта под структуру на стеке затёрли бы
    # соседние данные.
    var need: csize_t = 0
    if d3dInfoQueueGetMessage(b.infoQueue, uint64(i), nil, addr need) < 0 or
        need == 0:
      continue
    var buffer = newSeq[byte](int(need))
    var size = need
    if d3dInfoQueueGetMessage(b.infoQueue, uint64(i),
                              cast[ptr D3D11_MESSAGE](addr buffer[0]),
                              addr size) < 0:
      continue
    let message = cast[ptr D3D11_MESSAGE](addr buffer[0])
    var text = ""
    if message.pDescription != nil and message.DescriptionByteLength > 0:
      text = newString(int(message.DescriptionByteLength))
      copyMem(addr text[0], message.pDescription, message.DescriptionByteLength)
    # Длина может включать или не включать завершающий ноль — обрезаем по факту.
    while text.len > 0 and text[^1] == '\0':
      text.setLen(text.len - 1)
    result.add text
  d3dInfoQueueClearStoredMessages(b.infoQueue)

proc liveReportText*(b: D3DBackend; flags: uint32): string =
  ## Запускает ReportLiveDeviceObjects и возвращает его вывод строкой.
  ## Вызывается только при живых d3dDebug и infoQueue — проверка по месту.
  ##
  ## Перед вызовом очередь очищается: слой пишет туда и lifecycle-журнал
  ## каждого Create/Destroy, и без очистки отчёт тонул бы в тысячах строк
  ## истории. Сам вывод слой всегда дублирует в debug output (DbgView),
  ## так что накопленное не теряется безвозвратно.
  d3dInfoQueueClearStoredMessages(b.infoQueue)
  hr(d3dDebugReportLiveDeviceObjects(b.d3dDebug, flags),
     "ReportLiveDeviceObjects")
  result = ""
  for text in drainInfoQueue(b):
    result.add text
    if not text.endsWith("\n"):
      result.add '\n'

proc setupDebugLayer*(b: D3DBackend) =
  ## Отладочный слой: ID3D11Debug для отчёта живых объектов и
  ## ID3D11InfoQueue, чтобы поймать его вывод в строку.
  ##
  ## QueryInterface возвращает E_NOINTERFACE, если слоя нет (он ставится
  ## вместе с Windows SDK) — тогда отчёты просто недоступны, и это не
  ## ошибка: учёт памяти в реестре работает и без них.
  var debug: pointer
  if comQuery(b.device, unsafeAddr IID_ID3D11Debug, addr debug) < 0:
    return
  # Проба безобидным методом: слот на верном интерфейсе даёт S_OK. Ошибка
  # слота в COM не падает — возвращает S_FALSE и пустоту (грабли №1), и
  # доверять интерфейсу без пробы нельзя. SetFeatureMask(0) «ничего не
  # меняет» и потому безобиден.
  if d3dDebugSetFeatureMask(debug, 0) < 0:
    comRelease(debug)
    return
  b.d3dDebug = debug

  var queue: pointer
  if comQuery(b.device, unsafeAddr IID_ID3D11InfoQueue, addr queue) >= 0:
    # Дефолтный storage-фильтр слоя отвергает INFO-сообщения (на этой машине
    # их набралось девять уже при создании устройства), а отчёт живых
    # объектов попадает в очередь с серьёзностью INFO. Фильтр снимается —
    # иначе очередь всегда пуста и годится только на полку.
    d3dInfoQueueClearStorageFilter(queue)
    # Самопроверка очереди по дельте: до и после добавления своего сообщения
    # счётчик хранимых обязан вырасти ровно на единицу. На неверном слоте
    # оба вызова промахиваются — такую очередь отключаем, иначе чтение
    # сообщений роняет программу.
    let before = d3dInfoQueueGetNumStoredMessages(queue)
    discard d3dInfoQueueAddApplicationMessage(
      queue, D3D11_MESSAGE_SEVERITY_INFO, "Nimedia: проверка ID3D11InfoQueue")
    if d3dInfoQueueGetNumStoredMessages(queue) == before + 1:
      discard d3dInfoQueueSetMessageCountLimit(queue, 65536)
      d3dInfoQueueClearStoredMessages(queue)
      b.infoQueue = queue
    else:
      comRelease(queue)

# ---------------------------------------------------------------------------
# Создание устройства и цепочки обмена
# ---------------------------------------------------------------------------

proc gpuName(device: pointer): string =
  ## Имя адаптера: без него в логах не видно, на чём рисуем.
  var dxgiDevice: pointer
  var adapter: pointer
  if comQuery(device, unsafeAddr IID_IDXGIDevice, addr dxgiDevice) >= 0:
    if dxgiDevice != nil:
      if dxgiGetParent(dxgiDevice, unsafeAddr IID_IDXGIDevice, addr adapter) >= 0 and
          adapter != nil:
        var desc: DXGI_ADAPTER_DESC
        if dxgiAdapterGetDesc(adapter, addr desc) >= 0:
          var name = ""
          for ch in desc.Description:
            if ch == 0'u16: break
            name.add char(ch)
          result = name
        comRelease(adapter)
      comRelease(dxgiDevice)
  if result.len == 0: result = "Direct3D 11"

proc createSwapChain(b: D3DBackend) =
  ## Создаёт (или пересоздаёт) цепочку обмена и представления к ней.
  if b.swapChain == nil:
    var factory: pointer
    hr(dxgiCreateFactory1(unsafeAddr IID_IDXGIFactory2, addr factory),
       "CreateDXGIFactory1")
    var desc: DXGI_SWAP_CHAIN_DESC1
    desc.Width = uint32(b.width)
    desc.Height = uint32(b.height)
    desc.Format = DXGI_FORMAT_R8G8B8A8_UNORM
    desc.SampleDesc.Count = 1
    desc.SampleDesc.Quality = 0
    desc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT
    desc.BufferCount = 2
    desc.Scaling = DXGI_SCALING_NONE
    # Перевёрнутая модель (flip model) — единственная, которую Microsoft
    # рекомендует с Windows 8, и единственная, у которой DXGI не держит
    # системную копию буферов.
    #
    # Здесь была ошибка: стояло 1, то есть DXGI_SWAP_EFFECT_SEQUENTIAL, а
    # комментарий обещал DISCARD. Модель bitblt (DISCARD и SEQUENTIAL)
    # держит КОПИЮ каждого буфера в системной памяти, чтобы Present мог её
    # скопировать, если формат не совпал. При пересоздании буферов на каждой
    # смене размера окна эта копия выделялась заново и не возвращалась:
    # 35 МБ на цикл «развернуть/вернуть» в 1920x1017, до 150 МБ за десяток
    # ресайзов. Flip-модель отдаёт буфер напрямую, копии нет.
    desc.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD
    desc.AlphaMode = DXGI_ALPHA_MODE_IGNORE
    desc.Flags = 0'u32
    # Масштаб буфера — БЕЗ растяжения.
    #
    # При DXGI_SCALING_STRETCH (значение по умолчанию в примерах Microsoft)
    # DXGI растягивает ПОСЛЕДНИЙ кадр под текущий размер окна. Пока
    # приложение не нарисует кадр нового размера, человек видит растянутую
    # старую картинку: все виджеты и текст сдвинуты на доли пикселя, и это
    # читается как «интерфейс плавает» при перетаскивании границы окна.
    #
    # Замер на демо NimWidget: при растяжении каждый шаг ресайза давал около
    # 97000 различающихся пикселей между кадром «сразу» и «через 20 мс»;
    # без растяжения — вдвое меньше, и разница остаётся только в той полосе,
    # которую окно получило и ещё не перерисовало. Однородный фон в этой
    # полосе незаметен, растянутый текст — заметен сразу.
    #
    # Цена: между кадрами по краю видна полоса фона. Для интерфейса это
    # правильный обмен — растянутый текст выглядит как ошибка, полоса фона
    # как обычная перерисовка.
    desc.Scaling = DXGI_SCALING_NONE
    var chain: pointer
    hr(dxgiFactoryCreateSwapChainForHwnd(factory, b.device, b.window.handle,
                                          addr desc, addr chain),
       "CreateSwapChainForHwnd")
    b.swapChain = chain
    comRelease(factory)
    # Цепочка — объект DXGI: ReportLiveDeviceObjects показывает только
    # объекты устройства D3D11, так что имя ей не нужно; в реестре она
    # всё равно числится под именем «swapchain».
    track(b, b.swapChain, loSwapchain, swapchainBytes(b.width, b.height),
          "swapchain")
  else:
    # Порядок здесь принципиален. ResizeBuffers отпускает старые буферы
    # цепочки, а значит, не имеет права их уничтожить, пока на них кто-то
    # ссылается. Ссылок две: представления, привязанные к контексту, и сами
    # объекты представлений. Поэтому сначала отвязываем цели и отпускаем
    # представления — и только потом меняем размер.
    #
    # Раньше ResizeBuffers вызывался первым, и изменение размера окна падало
    # с DXGI_ERROR_INVALID_CALL.
    d3dUnsetRenderTargets(b.context)
    if b.RTV != nil:
      discard untrack(b, b.RTV)
      comRelease(b.RTV)
      b.RTV = nil
    if b.DSV != nil:
      discard untrack(b, b.DSV)
      comRelease(b.DSV)
      b.DSV = nil
    hr(dxgiSwapChainResizeBuffers(b.swapChain, 2, uint32(b.width),
                                  uint32(b.height), DXGI_FORMAT_R8G8B8A8_UNORM,
                                  0'u32), "ResizeBuffers")
    # Буферы цвета выросли или сжались: обновляем их вес в реестре.
    discard untrack(b, b.swapChain)
    track(b, b.swapChain, loSwapchain, swapchainBytes(b.width, b.height),
          "swapchain")

  var backbuffer: pointer
  hr(dxgiSwapChainGetBuffer(b.swapChain, 0, unsafeAddr IID_ID3D11Texture2D,
                            addr backbuffer), "GetBuffer")
  # Ресурс бэкбуфера здесь временный: он живёт в RTV и в самой цепочке.
  # В реестр не попадает (не мы его отпускаем), но имя получает — иначе в
  # отчёте отладчика он безымянный.
  nameObject(b, backbuffer, "swapchain-backbuffer")
  hr(d3dCreateRenderTargetView(b.device, backbuffer, addr b.RTV),
     "CreateRenderTargetView")
  nameObject(b, b.RTV, "swapchain.rtv")
  track(b, b.RTV, loView, 0, "swapchain.rtv")
  b.backbufferTexture = Texture(device: nil, width: b.width, height: b.height,
                                format: tfRGBA8, usage: {tuRenderTarget},
                                mipLevels: 1, name: "swapchain",
                                isBackbuffer: true)

  # Буфер глубины. Формат берётся из параметров устройства: для рисования
  # через трафарет нужен D24S8, иначе трафарета негде хранить.
  var depthDesc: D3D11_TEXTURE2D_DESC
  depthDesc.Width = uint32(b.width)
  depthDesc.Height = uint32(b.height)
  depthDesc.MipLevels = 1
  depthDesc.ArraySize = 1
  depthDesc.Format = dxgiFormat(b.depthFormat)
  # Глубина обязана иметь столько же выборок, сколько цвет: при
  # мультисэмплинге растеризатор сравнивает глубину по выборкам, и
  # рассогласование форматов драйвер отвергает.
  depthDesc.SampleDesc.Count = 1
  depthDesc.SampleDesc.Quality = 0
  depthDesc.Usage = D3D11_USAGE_DEFAULT
  depthDesc.BindFlags = D3D11_BIND_DEPTH_STENCIL
  depthDesc.CPUAccessFlags = 0
  depthDesc.MiscFlags = 0
  var depthTexture: pointer
  hr(d3dCreateTexture2D(b.device, depthDesc, nil, addr depthTexture),
     "CreateTexture2D (глубина)")
  # Глубинная текстура тоже временная: живёт в DSV, реестр её не держит.
  nameObject(b, depthTexture, "swapchain-depth")
  hr(d3dCreateDepthStencilView(b.device, depthTexture, nil, addr b.DSV),
     "CreateDepthStencilView")
  nameObject(b, b.DSV, "swapchain.dsv")
  track(b, b.DSV, loView, 0, "swapchain.dsv")
  comRelease(depthTexture)
  b.depthTexture = Texture(device: nil, width: b.width, height: b.height,
                           format: b.depthFormat, usage: {tuDepthStencil},
                           mipLevels: 1, name: "swapchain-depth")

  comRelease(backbuffer)

proc newD3D11Backend*(window: NativeWindow; options: DeviceOptions): BackendDevice =
  ## Создаёт устройство Direct3D 11 (feature level 11.0), контекст и
  ## цепочку обмена для окна.
  let b = D3DBackend(api: akDirect3D11, width: window.width,
                     height: window.height, window: window)
  initLock(b.regLock)
  b.depthFormat = options.depthFormat
  b.uniformCapacity = 64 * 1024
  b.uniformsPerFrame = 16
  b.info = DeviceInfo(api: akDirect3D11)
  b.namesEnabled = options.debugLayer

  var flags = 0'u32
  if options.debugLayer:
    # Debug-слой D3D11 есть только на машинах с Windows SDK; при его
    # отсутствии CreateDevice вернёт E_FAIL, и приложение осталось бы без
    # устройства. Поэтому падение отладки не фатально: пробуем без неё.
    flags = D3D11_CREATE_DEVICE_DEBUG
  var device: pointer
  var context: pointer
  var res = d3d11CreateDevice(nil, 1'u32, flags, addr device, addr context)
  var withDebugLayer = flags != 0
  if res < 0 and flags != 0:
    # Debug-слой D3D11 ставится только вместе с Windows SDK; без него
    # создание устройства с флагом отладки падает. Отладка — не повод
    # остаться без устройства.
    res = d3d11CreateDevice(nil, 1'u32, 0'u32, addr device, addr context)
    withDebugLayer = false
  hr(res, "D3D11CreateDevice")
  b.device = device
  b.context = context
  if withDebugLayer:
    setupDebugLayer(b)
  b.info.apiVersion = "11.0"
  b.info.name = gpuName(device)
  b.info.driverVersion = "DXGI"

  createSwapChain(b)

  # b0 — cbuffer с частотой «на вызов рисования».
  var bufferDesc: D3D11_BUFFER_DESC
  bufferDesc.ByteWidth = uint32(b.uniformCapacity)
  bufferDesc.Usage = D3D11_USAGE_DYNAMIC
  bufferDesc.BindFlags = D3D11_BIND_CONSTANT_BUFFER
  bufferDesc.CPUAccessFlags = D3D11_CPU_ACCESS_WRITE
  bufferDesc.MiscFlags = 0
  bufferDesc.StructureByteStride = 0
  hr(d3dCreateBuffer(b.device, bufferDesc, nil, addr b.uniformBuffer),
     "CreateBuffer (cbuffer)")
  nameObject(b, b.uniformBuffer, "uniform-b0")
  track(b, b.uniformBuffer, loBuffer, b.uniformCapacity, "uniform-b0")

  result = b
# ---------------------------------------------------------------------------
# Кадр
# ---------------------------------------------------------------------------

method resize*(b: D3DBackend; width, height: int32) =
  let d = D3DBackend(b)
  d.width = width
  d.height = height
  createSwapChain(d)

method beginFrame*(b: D3DBackend): Texture =
  let d = D3DBackend(b)
  d.drawCalls = 0
  d.triangles = 0
  d.resolveCount = 0
  # При мультисэмплинге кадр рисуется в свою текстуру: цепочка обмена
  # мультисэмплинговой быть не может.
  result = d.backbufferTexture

method frameDepth*(b: D3DBackend): Texture =
  ## Текстура-обёртка вокруг буфера глубины цепочки. Приложение не может
  ## нарисовать в неё что-то другое, но может сравнить её с nil, чтобы
  ## понять, есть ли глубина.
  result = D3DBackend(b).depthTexture

method endFrame*(b: D3DBackend; present: PresentParams) =
  let d = D3DBackend(b)
  hr(dxgiSwapChainPresent(d.swapChain, if present.vsync: 1'u32 else: 0'u32),
     "Present")

method shutdown*(b: D3DBackend) =
  ## Освобождает всё, что бэкенд создал. Идемпотентно.
  ##
  ## Порядок принципиален для отчёта живых объектов: сначала отвязываем
  ## цели от контекста, потом отпускаем свои объекты, потом контекст — его
  ## привязки (шейдеры, буферы, SRV) держали последние ссылки на то, что
  ## приложение не уничтожило, — и только после этого запрашиваем отчёт.
  ## Отчёт во время жизни объекта (до comRelease) показывал бы мусор.
  let d = D3DBackend(b)
  if d.context != nil:
    d3dUnsetRenderTargets(d.context)
  if d.RTV != nil:
    discard untrack(d, d.RTV)
    comRelease(d.RTV)
    d.RTV = nil
  if d.DSV != nil:
    discard untrack(d, d.DSV)
    comRelease(d.DSV)
    d.DSV = nil
  if d.uniformBuffer != nil:
    discard untrack(d, d.uniformBuffer)
    comRelease(d.uniformBuffer)
    d.uniformBuffer = nil
  if d.swapChain != nil:
    discard untrack(d, d.swapChain)
    comRelease(d.swapChain)
    d.swapChain = nil
  let autoFreed = releaseLive(d)
  if d.context != nil:
    comRelease(d.context)
    d.context = nil
  if d.namesEnabled and autoFreed > 0:
    stderr.writeLine "Nimedia [d3d11]: close освободил ресурсы, которые приложение " &
      "не уничтожило: ", autoFreed
  if d.d3dDebug != nil and d.infoQueue != nil:
    # Отчёт при закрытии. Всё своё уже отпущено, контекст умер вместе со
    # своими привязками, поэтому ИМЕНОВАННЫЙ живой объект — это пропущенный
    # comRelease в бэкенде: внутренние объекты драйвера мы не называем.
    let report = liveReportText(d,
      D3D11_RLDO_SUMMARY or D3D11_RLDO_DETAIL or D3D11_RLDO_IGNORE_INTERNAL)
    var leaks = 0
    for line in report.splitLines():
      # Формат строки отчёта: «\tLive ID3D11Texture2D at 0x..., Name: x,
      # Refcount: 1». Строки устройства, контекста и цепочки обмена без
      # имени отсеиваются отсутствием «Name: ».
      if line.contains("Live ") and line.contains("Name: "):
        inc leaks
        stderr.writeLine "Nimedia [d3d11]: живой объект после close: ", line
    if leaks == 0:
      stderr.writeLine "Nimedia [d3d11]: close чист — живых объектов нет"
  if d.infoQueue != nil:
    comRelease(d.infoQueue)
    d.infoQueue = nil
  if d.d3dDebug != nil:
    comRelease(d.d3dDebug)
    d.d3dDebug = nil
  if d.device != nil:
    comRelease(d.device)
    d.device = nil

# ---------------------------------------------------------------------------
# Буферы
# ---------------------------------------------------------------------------

method createBufferImpl*(b: D3DBackend; buffer: Buffer; data: pointer;
                         size: int; usage: BufferUsage): RootRef =
  let d = D3DBackend(b)
  var desc: D3D11_BUFFER_DESC
  desc.ByteWidth = uint32(size)
  desc.Usage = if usage == buDynamic: D3D11_USAGE_DYNAMIC else: D3D11_USAGE_DEFAULT
  desc.BindFlags =
    case buffer.kind
    of bkVertex: D3D11_BIND_VERTEX_BUFFER
    of bkIndex: D3D11_BIND_INDEX_BUFFER
    of bkUniform: D3D11_BIND_CONSTANT_BUFFER
  desc.CPUAccessFlags = if usage == buDynamic: D3D11_CPU_ACCESS_WRITE else: 0'u32
  desc.MiscFlags = 0
  desc.StructureByteStride = 0
  var init: D3D11_SUBRESOURCE_DATA
  var initPtr: pointer = nil
  if data != nil:
    init.pSysMem = data
    init.SysMemPitch = 0
    init.SysMemSlicePitch = 0
    initPtr = addr init
  var resource: pointer
  hr(d3dCreateBuffer(d.device, desc, initPtr, addr resource), "CreateBuffer")
  let bufferName = if buffer.name.len > 0: buffer.name else: "buffer " & $size
  nameObject(d, resource, bufferName)
  track(d, resource, loBuffer, size, bufferName)
  result = D3DBuffer(resource: resource, kind: buffer.kind, size: size)

method updateBufferImpl*(b: D3DBackend; buffer: Buffer; data: pointer;
                         size, offset: int) =
  let d = D3DBackend(b)
  let impl = D3DBuffer(buffer.impl)
  var mapped: D3D11_MAPPED_SUBRESOURCE
  hr(d3dMap(d.context, impl.resource, 0, D3D11_MAP_WRITE_DISCARD, 0, addr mapped),
     "Map (буфер)")
  if mapped.pData != nil:
    copyMem(mapped.pData, data, size)
  d3dUnmap(d.context, impl.resource, 0)

method destroyBufferImpl*(b: D3DBackend; buffer: Buffer) =
  if buffer.impl == nil: return
  let impl = D3DBuffer(buffer.impl)
  if impl.resource != nil:
    discard untrack(b, impl.resource)
    comRelease(impl.resource)
    impl.resource = nil
# ---------------------------------------------------------------------------
# Текстуры
# ---------------------------------------------------------------------------

method createTextureImpl*(b: D3DBackend; texture: Texture; data: pointer;
                          rowPitch: int): RootRef =
  let d = D3DBackend(b)
  var impl = D3DTexture()
  # Глубина, которую шейдер читает как обычную текстуру (карта теней), должна
  # быть типовым ресурсом: у DXGI нет формата, одновременно годившегося в
  # DSV и в SRV. Поэтому сама текстура создаётся как R32_TYPELESS, а форматы
  # задаются представлениям — D32_FLOAT для DSV, R32_FLOAT для SRV.
  let sampledDepth = texture.format == tfDepth32 and tuSampled in texture.usage
  var desc: D3D11_TEXTURE2D_DESC
  desc.Width = uint32(texture.width)
  desc.Height = uint32(texture.height)
  desc.MipLevels = uint32(texture.mipLevels)
  desc.ArraySize = 1
  desc.Format = if sampledDepth: DXGI_FORMAT_R32_TYPELESS else: dxgiFormat(texture.format)
  # Мультисэмплинговая текстура не может быть источником для выборки:
  # у неё несколько значений на пиксель, и шейдеру пришлось бы указывать
  # индекс выборки. Поэтому её назначение — только цель рендера.
  let multisampled = texture.samples > 1
  desc.SampleDesc.Count = uint32(if multisampled: texture.samples else: 1)
  desc.SampleDesc.Quality = 0
  desc.Usage = D3D11_USAGE_DEFAULT
  desc.BindFlags = 0'u32
  if tuSampled in texture.usage and not multisampled:
    desc.BindFlags = desc.BindFlags or D3D11_BIND_SHADER_RESOURCE
  if tuRenderTarget in texture.usage: desc.BindFlags = desc.BindFlags or D3D11_BIND_RENDER_TARGET
  if tuDepthStencil in texture.usage: desc.BindFlags = desc.BindFlags or D3D11_BIND_DEPTH_STENCIL
  if texture.mipLevels > 1: desc.MiscFlags = D3D11_RESOURCE_MISC_SHARED
  desc.CPUAccessFlags = 0

  var init: D3D11_SUBRESOURCE_DATA
  var initPtr: pointer = nil
  if data != nil:
    init.pSysMem = data
    init.SysMemPitch = uint32(if rowPitch > 0: rowPitch
                              else: texture.width * int32(texture.format.formatBytes()))
    init.SysMemSlicePitch = 0
    initPtr = addr init
  var resource: pointer
  hr(d3dCreateTexture2D(d.device, desc, initPtr, addr resource),
     "CreateTexture2D (" & texture.name & ")")
  impl.resource = resource
  let textureName = if texture.name.len > 0: texture.name
                    else: "texture " & $texture.width & "x" & $texture.height
  nameObject(d, resource, textureName)
  track(d, resource, loTexture, textureBytes(texture), textureName)

  if tuSampled in texture.usage and not multisampled:
    if sampledDepth:
      var srvDesc: D3D11_SHADER_RESOURCE_VIEW_DESC
      srvDesc.Format = DXGI_FORMAT_R32_FLOAT
      srvDesc.ViewDimension = D3D11_SRV_DIMENSION_TEXTURE2D
      srvDesc.Texture2D.MostDetailedMip = 0
      srvDesc.Texture2D.MipLevels = uint32(texture.mipLevels)
      hr(d3dCreateShaderResourceViewDesc(d.device, resource, addr srvDesc,
                                         addr impl.srv),
         "CreateShaderResourceView (" & texture.name & ")")
    else:
      hr(d3dCreateShaderResourceView(d.device, resource, addr impl.srv),
         "CreateShaderResourceView (" & texture.name & ")")
    nameObject(d, impl.srv, textureName & ".srv")
    track(d, impl.srv, loView, 0, textureName & ".srv")
  if tuRenderTarget in texture.usage:
    # Пустое описание годится и для мультисэмплинговой цели: измерение
    # выводится из самого ресурса, и для текстуры с выборками это
    # TEXTURE2DMS. Задавать его вручную не нужно.
    hr(d3dCreateRenderTargetView(d.device, resource, addr impl.rtv),
       "CreateRenderTargetView (" & texture.name & ")")
    nameObject(d, impl.rtv, textureName & ".rtv")
    track(d, impl.rtv, loView, 0, textureName & ".rtv")
  if tuDepthStencil in texture.usage:
    if multisampled:
      # Так же и для глубины: описание выводится из ресурса.
      hr(d3dCreateDepthStencilView(d.device, resource, nil, addr impl.dsv),
         "CreateDepthStencilView (" & texture.name & ")")
    elif sampledDepth:
      var dsvDesc: D3D11_DEPTH_STENCIL_VIEW_DESC
      dsvDesc.Format = dxgiFormat(texture.format)
      dsvDesc.ViewDimension = D3D11_DSV_DIMENSION_TEXTURE2D
      dsvDesc.Texture2D.MipSlice = 0
      hr(d3dCreateDepthStencilView(d.device, resource, addr dsvDesc,
                                   addr impl.dsv),
         "CreateDepthStencilView (" & texture.name & ")")
    else:
      hr(d3dCreateDepthStencilView(d.device, resource, nil, addr impl.dsv),
         "CreateDepthStencilView (" & texture.name & ")")
    nameObject(d, impl.dsv, textureName & ".dsv")
    track(d, impl.dsv, loView, 0, textureName & ".dsv")
  result = impl

method readTextureImpl*(b: D3DBackend; texture: Texture): seq[byte] =
  ## Читает текстуру через staging-копию.
  ##
  ## Direct3D 11 не даёт читать ресурс, созданный как цель рендера: такой
  ## ресурс живёт в памяти GPU. Поэтому создаётся промежуточная текстура
  ## (D3D11_USAGE_STAGING) с правом CPU на чтение, в неё копируется
  ## содержимое, и уже она отдаётся в память. Копия освобождается сразу:
  ## держать её между вызовами незачем — чтение и так отладочная операция.
  let d = D3DBackend(b)
  let bytesPerPixel = texture.format.formatBytes()
  let rowBytes = int(texture.width) * bytesPerPixel
  var source: pointer
  var releaseSource = false
  if texture.isBackbuffer:
    # У буфера обмена нет Impl: это обёртка вокруг ресурса цепочки.
    hr(dxgiSwapChainGetBuffer(d.swapChain, 0, unsafeAddr IID_ID3D11Texture2D,
                              addr source), "GetBuffer (readTexture)")
    releaseSource = true
  else:
    if texture.impl == nil: return @[]
    source = D3DTexture(texture.impl).resource

  var desc: D3D11_TEXTURE2D_DESC
  desc.Width = uint32(texture.width)
  desc.Height = uint32(texture.height)
  desc.MipLevels = 1
  desc.ArraySize = 1
  desc.Format = dxgiFormat(texture.format)
  desc.SampleDesc.Count = 1
  desc.SampleDesc.Quality = 0
  desc.Usage = D3D11_USAGE_STAGING
  desc.BindFlags = 0'u32
  desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ
  desc.MiscFlags = 0'u32
  var staging: pointer
  hr(d3dCreateTexture2D(d.device, desc, nil, addr staging),
     "CreateTexture2D (staging, " & texture.name & ")")
  if staging == nil:
    if releaseSource: comRelease(source)
    return @[]
  d3dCopyResource(d.context, staging, source)
  if releaseSource: comRelease(source)

  var mapped: D3D11_MAPPED_SUBRESOURCE
  hr(d3dMap(d.context, staging, 0, D3D11_MAP_READ, 0, addr mapped),
     "Map (readTexture, " & texture.name & ")")
  result = newSeq[byte](rowBytes * int(texture.height))
  if mapped.pData != nil:
    let pitch = int(mapped.RowPitch)
    for y in 0 ..< int(texture.height):
      copyMem(addr result[y * rowBytes],
              cast[pointer](cast[int](mapped.pData) + y * pitch), rowBytes)
  d3dUnmap(d.context, staging, 0)
  comRelease(staging)

method updateTextureImpl*(b: D3DBackend; texture: Texture; data: pointer;
                          rowPitch: int) =
  let d = D3DBackend(b)
  let impl = D3DTexture(texture.impl)
  let pitch = uint32(if rowPitch > 0: rowPitch
                     else: texture.width * int32(texture.format.formatBytes))
  d3dUpdateSubresource(d.context, impl.resource, nil, data, pitch, pitch * uint32(texture.height))

method destroyTextureImpl*(b: D3DBackend; texture: Texture) =
  if texture.impl == nil: return
  let impl = D3DTexture(texture.impl)
  # Представления (SRV/RTV/DSV) отпускаются вместе с ресурсом: ссылка,
  # которую создал CreateShaderResourceView, принадлежит бэкенду, и после
  # destroy она обязана вернуться драйверу. Без этого Release представления
  # жили до конца устройства — их показывал отчёт живых объектов у уже
  # уничтоженных текстур.
  for view in [impl.srv, impl.rtv, impl.dsv]:
    if view != nil:
      discard untrack(b, view)
      comRelease(view)
  impl.srv = nil
  impl.rtv = nil
  impl.dsv = nil
  if impl.resource != nil:
    discard untrack(b, impl.resource)
    comRelease(impl.resource)
    impl.resource = nil

# ---------------------------------------------------------------------------
# Сэмплеры
# ---------------------------------------------------------------------------

method createSamplerImpl*(b: D3DBackend; desc: SamplerDesc): RootRef =
  let d = D3DBackend(b)
  var sdesc: D3D11_SAMPLER_DESC
  if desc.maxAnisotropy > 1:
    sdesc.Filter = D3D11_FILTER_ANISOTROPIC
  else:
    # Три независимых флага, а не две крайности. В D3D11 значение
    # D3D11_FILTER собирается из битов: 0x10 — линейно по минификации,
    # 0x4 — по магнификации, 0x1 — по мипам. Раньше выбор стоял между
    # «все три линейны» и «все три точечные», и линейная минификация с
    # точечными мипами молча превращалась в точечную выборку целиком: у
    # атласа MSDF без мипов это давало рваный край вместо сглаженного.
    var filter = 0'u32
    if desc.minFilter == fmLinear: filter = filter or 0x10'u32
    if desc.magFilter == fmLinear: filter = filter or 0x4'u32
    if desc.mipFilter == fmLinear: filter = filter or 0x1'u32
    sdesc.Filter = filter
  sdesc.AddressU = d3dAddress(desc.addressU)
  sdesc.AddressV = d3dAddress(desc.addressV)
  sdesc.AddressW = d3dAddress(desc.addressW)
  sdesc.MipLODBias = desc.mipLodBias
  sdesc.MaxAnisotropy = uint32(max(1, desc.maxAnisotropy))
  sdesc.ComparisonFunc = 0'u32
  sdesc.BorderColor = [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32]
  sdesc.MinLOD = 0.0'f32
  sdesc.MaxLOD = D3D11_FLOAT32_MAX
  var state: pointer
  hr(d3dCreateSamplerState(d.device, sdesc, addr state), "CreateSamplerState")
  nameObject(d, state, "sampler")
  track(d, state, loSampler, 0, "sampler")
  result = D3DSampler(state: state)

method destroySamplerImpl*(b: D3DBackend; sampler: Sampler) =
  if sampler.impl == nil: return
  let impl = D3DSampler(sampler.impl)
  if impl.state != nil:
    discard untrack(b, impl.state)
    comRelease(impl.state)
    impl.state = nil
# ---------------------------------------------------------------------------
# Шейдеры и пайплайны
# ---------------------------------------------------------------------------

proc hlslProfile(stage: ShaderStage): cstring =
  case stage
  of ssVertex: "vs_5_0"
  of ssFragment: "ps_5_0"
  of ssHull: "hs_5_0"
  of ssDomain: "ds_5_0"
  of ssGeometry: "gs_5_0"
  of ssCompute: "cs_5_0"

method createShaderImpl*(b: D3DBackend; code: ShaderCode): RootRef =
  let d = D3DBackend(b)
  var blob: pointer
  var errors: pointer
  let res = d3dCompile(code.source, cstring(code.entryPoint),
                       hlslProfile(code.stage), addr blob, addr errors)
  var message = ""
  if errors != nil:
    let text = blobPointer(errors)
    let size = int(blobSize(errors))
    if text != nil and size > 0:
      message = $cast[cstring](text)
    comRelease(errors)
  if res < 0:
    if blob != nil: comRelease(blob)
    raise newException(GraphicsError,
      "Direct3D 11: шейдер " & code.path & " (" & $code.stage & ") не собрался:\n" &
      message)
  let impl = D3DShader(blob: blob, bytecode: blobPointer(blob),
                       bytecodeSize: blobSize(blob), stage: code.stage)
  let shaderName = if code.path.len > 0: code.path & " (" & $code.stage & ")"
                   else: "shader " & $code.stage
  # Байткод — ID3DBlob: у него нет ID3D11DeviceChild в предках, и слота
  # SetPrivateData там просто нет, поэтому имя блобу в отладчике не задают.
  # В реестре он виден под именем «<шейдер>.bytecode».
  track(d, blob, loBlob, int(blobSize(blob)), shaderName & ".bytecode")
  case code.stage
  of ssVertex:
    var shader: pointer
    hr(d3dCreateVertexShader(d.device, impl.bytecode, impl.bytecodeSize, addr shader),
       "CreateVertexShader")
    impl.handle = shader
    nameObject(d, shader, shaderName)
    track(d, shader, loShader, 0, shaderName)
  of ssFragment:
    var shader: pointer
    hr(d3dCreatePixelShader(d.device, impl.bytecode, impl.bytecodeSize, addr shader),
       "CreatePixelShader")
    impl.handle = shader
    nameObject(d, shader, shaderName)
    track(d, shader, loShader, 0, shaderName)
  of ssHull:
    var shader: pointer
    hr(d3dCreateHullShader(d.device, impl.bytecode, impl.bytecodeSize, addr shader),
       "CreateHullShader")
    impl.handle = shader
    nameObject(d, shader, shaderName)
    track(d, shader, loShader, 0, shaderName)
  of ssDomain:
    var shader: pointer
    hr(d3dCreateDomainShader(d.device, impl.bytecode, impl.bytecodeSize, addr shader),
       "CreateDomainShader")
    impl.handle = shader
    nameObject(d, shader, shaderName)
    track(d, shader, loShader, 0, shaderName)
  else:
    discard
  result = impl

method destroyShaderImpl*(b: D3DBackend; shader: Shader) =
  if shader.impl == nil: return
  let impl = D3DShader(shader.impl)
  if impl.handle != nil:
    discard untrack(b, impl.handle)
    comRelease(impl.handle)
    impl.handle = nil
  if impl.blob != nil:
    let info = untrack(b, impl.blob)
    # Байткод никто не привязывает: лишняя ссылка после Release — всегда
    # недосмотр в своём же коде. У ресурсов, шейдеров и состояний лишнюю
    # ссылку законно держит контекст (привязка живёт до следующей привязки
    # или до close), а у байткода держать некому.
    let refs = comReleaseCount(impl.blob)
    if refs != 0:
      stderr.writeLine "Nimedia [d3d11]: байткод шейдера «", info.name,
        "» не освободился: остались ссылки (", refs, ")"
    impl.blob = nil

method createPipelineImpl*(b: D3DBackend; desc: PipelineDesc;
                           impls: seq[RootRef]): RootRef =
  let d = D3DBackend(b)
  var pipeline = D3DPipeline(desc: desc)
  let pipeName = if desc.name.len > 0: desc.name else: "pipeline"

  # Шейдеры уже скомпилированы: их объекты D3D11 созданы в createShaderImpl.
  for item in impls:
    let shader = D3DShader(item)
    case shader.stage
    of ssVertex:
      pipeline.vertexShader = shader.handle
      # Input layout собирается из байткода вершинного шейдера: D3D11 сам
      # проверяет, что объявленные семантики совпадают с HLSL.
      #
      # Конвейер без вершинного буфера (вывод текстуры квадом) обходится без
      # layout вовсе: позиции вершин считает сам шейдер из SV_VertexID.
      if desc.layout.attributes.len > 0:
        var elements = newSeq[D3D11_INPUT_ELEMENT_DESC](desc.layout.attributes.len)
        for i, attr in desc.layout.attributes:
          elements[i].SemanticName = attr.semantic.cstring
          elements[i].SemanticIndex = uint32(attr.semanticIndex)
          elements[i].Format = d3dSemanticFormat(attr.format)
          # Слот и частота читаются из раскладки: слот 0 — геометрия (одна
          # запись на вершину), слот 1 — инстансы (одна запись на инстанс,
          # step rate 1). Без этого инстансного потока шейдер видел бы
          # только первую запись на все копии квада.
          elements[i].InputSlot = uint32(attr.slot)
          elements[i].AlignedByteOffset = uint32(attr.offset)
          if attr.step == vsInstance:
            elements[i].InputSlotClass = D3D11_INPUT_PER_INSTANCE_DATA
            elements[i].InstanceDataStepRate = 1'u32
          else:
            elements[i].InputSlotClass = D3D11_INPUT_PER_VERTEX_DATA
            elements[i].InstanceDataStepRate = 0'u32
        var layout: pointer
        # Layout обязан совпадать с сигнатурой вершинного шейдера: лишняя
        # или пропущенная семантика — это E_INVALIDARG, и без подсказки
        # причина непонятна (обычно расхождение — в шейдере, а не в описании).
        var semas = newSeq[string](elements.len)
        for i, attr in desc.layout.attributes:
          semas[i] = attr.semantic & $attr.semanticIndex
        hr(d3dCreateInputLayout(d.device, addr elements[0], uint32(elements.len),
                                shader.bytecode, shader.bytecodeSize, addr layout),
           "CreateInputLayout (элементы ввода: " & semas.join(", ") &
           "; они должны совпадать с сигнатурой вершинного шейдера)")
        pipeline.inputLayout = layout
        nameObject(d, layout, pipeName & ".input-layout")
        track(d, layout, loState, 0, pipeName & ".input-layout")
    of ssFragment:
      pipeline.pixelShader = shader.handle
    of ssHull:
      pipeline.hullShader = shader.handle
    of ssDomain:
      pipeline.domainShader = shader.handle
    else:
      discard

  var raster: D3D11_RASTERIZER_DESC
  raster.FillMode = D3D11_FILL_SOLID
  raster.CullMode =
    case desc.cull
    of cmNone: D3D11_CULL_NONE
    of cmBack: D3D11_CULL_BACK
    of cmFront: D3D11_CULL_FRONT
  raster.FrontCounterClockwise = int32(if desc.frontFace == ffCounterClockwise: 1 else: 0)
  raster.DepthBias = 0
  raster.DepthBiasClamp = 0.0'f32
  raster.SlopeScaledDepthBias = 0.0'f32
  raster.DepthClipEnable = 1
  raster.ScissorEnable = 1
  raster.MultisampleEnable = 0
  raster.AntialiasedLineEnable = 0
  hr(d3dCreateRasterizerState(d.device, raster, addr pipeline.rasterizer),
     "CreateRasterizerState")
  nameObject(d, pipeline.rasterizer, pipeName & ".rasterizer")
  track(d, pipeline.rasterizer, loState, 0, pipeName & ".rasterizer")

  var depth: D3D11_DEPTH_STENCIL_DESC
  depth.DepthEnable = int32(if desc.depthTest: 1 else: 0)
  depth.DepthWriteMask = if desc.depthWrite: 1'u32 else: 0'u32
  depth.DepthFunc = d3dCompare(desc.depthCompare)
  depth.StencilEnable = int32(if desc.stencil.enabled: 1 else: 0)
  depth.StencilReadMask = desc.stencil.readMask
  depth.StencilWriteMask = desc.stencil.writeMask
  depth.FrontFace = d3dStencilFace(desc.stencil.front)
  depth.BackFace = d3dStencilFace(desc.stencil.back)
  hr(d3dCreateDepthStencilState(d.device, depth, addr pipeline.depthStencil),
     "CreateDepthStencilState")
  nameObject(d, pipeline.depthStencil, pipeName & ".depth-stencil")
  track(d, pipeline.depthStencil, loState, 0, pipeName & ".depth-stencil")

  var blend: D3D11_BLEND_DESC
  blend.AlphaToCoverageEnable = 0
  blend.IndependentBlendEnable = 0
  var rt = addr blend.RenderTarget[0]
  case desc.blend
  of bmNone:
    rt.BlendEnable = 0
  of bmAlpha, bmAdditive:
    rt.BlendEnable = 1
    rt.SrcBlend = D3D11_BLEND_SRC_ALPHA
    rt.DestBlend = if desc.blend == bmAlpha: D3D11_BLEND_INV_SRC_ALPHA else: D3D11_BLEND_ONE
    rt.BlendOp = D3D11_BLEND_OP_ADD
    # Альфа НАКАПЛИВАЕТСЯ, а не заменяется: a = srcA + dstA * (1 - srcA).
    #
    # Замена (dstA = srcA) верна только если каждая фигура непрозрачна на
    # всём своём прямоугольнике. Это не так уже для собственной геометрии
    # NimFrame: форма, выводимая квадом (SDF и MSDF), прозрачна за пределами
    # контура. При замене прозрачный край одного квада обнулял альфу всего,
    # что было нарисовано до него, и в результате пропадала уже нарисованная
    # графика — в цели оставался цвет без альфы, а при выводе он умножался
    # на ноль.
    #
    # Накопление даёт правильную модель премультиплицированной альфы, в
    # которой цвет и альфа согласованы: начав с очищенной цели, фигура с
    # покрытием c даёт (Color * c, c) — ровно то, что ожидает шейдер вывода,
    # делящий цвет на альфу.
    rt.SrcBlendAlpha = D3D11_BLEND_ONE
    rt.DestBlendAlpha = D3D11_BLEND_INV_SRC_ALPHA
    rt.BlendOpAlpha = D3D11_BLEND_OP_ADD
  # Проход «только трафарет» не должен менять цвет: маска записи в цвет
  # выключается целиком.
  rt.RenderTargetWriteMask = if desc.stencilOnly: 0'u8 else: 0x0F'u8
  hr(d3dCreateBlendState(d.device, blend, addr pipeline.blend), "CreateBlendState")
  nameObject(d, pipeline.blend, pipeName & ".blend")
  track(d, pipeline.blend, loState, 0, pipeName & ".blend")

  result = pipeline

method destroyPipelineImpl*(b: D3DBackend; pipeline: Pipeline) =
  if pipeline.impl == nil: return
  let impl = D3DPipeline(pipeline.impl)
  for obj in [impl.inputLayout, impl.rasterizer, impl.depthStencil, impl.blend]:
    if obj != nil: discard untrack(b, obj)
    if obj != nil: comRelease(obj)
  impl.inputLayout = nil
  impl.rasterizer = nil
  impl.depthStencil = nil
  impl.blend = nil
# ---------------------------------------------------------------------------
# Исполнение команд
# ---------------------------------------------------------------------------

proc applyPipeline(d: D3DBackend; pipeline: D3DPipeline) =
  d.currentPipeline = pipeline
  d3dSetInputLayout(d.context, pipeline.inputLayout)
  d3dVSSetShader(d.context, pipeline.vertexShader)
  d3dPSSetShader(d.context, pipeline.pixelShader)
  # Тесселяция: если шейдеров нет, привязка снимается явно — иначе на
  # контексте остались бы hull/domain от предыдущего пайплайна.
  d3dHSSetShader(d.context, pipeline.hullShader)
  d3dDSSetShader(d.context, pipeline.domainShader)
  d3dSetRasterizerState(d.context, pipeline.rasterizer)
  d3dSetDepthStencilState(d.context, pipeline.depthStencil, d.currentStencilRef)
  d3dSetBlendState(d.context, pipeline.blend)
  d3dSetTopology(d.context, d3dTopology(pipeline.desc.topology,
                                       pipeline.desc.patchControlPoints))

method execute*(b: D3DBackend; cmd: Command) =
  let d = D3DBackend(b)
  case cmd.kind
  of ckBeginRenderPass:
    var rtv: pointer
    if cmd.colorTarget != nil and cmd.colorTarget.impl != nil:
      rtv = D3DTexture(cmd.colorTarget.impl).rtv
    else:
      rtv = d.RTV
    var dsv: pointer
    if cmd.depthTarget != nil and cmd.depthTarget.impl != nil:
      dsv = D3DTexture(cmd.depthTarget.impl).dsv
    else:
      dsv = d.DSV
    d3dSetRenderTargetAndDepth(d.context, rtv, dsv)
    if cmd.clearColorEnabled and rtv != nil:
      d3dClearRenderTargetView(d.context, rtv,
        [cmd.clearColor.r, cmd.clearColor.g, cmd.clearColor.b, cmd.clearColor.a], nil)
    if (cmd.clearDepthEnabled or cmd.clearStencilEnabled) and dsv != nil:
      var flags: uint32
      if cmd.clearDepthEnabled: flags = flags or D3D11_CLEAR_DEPTH
      if cmd.clearStencilEnabled: flags = flags or D3D11_CLEAR_STENCIL
      d3dClearDepthStencilViewFull(d.context, dsv, flags,
                                   cmd.clearDepth, uint8(cmd.clearStencil))
    # D3D11 хранит viewport и scissor в контексте: после смены цели их надо
    # задать заново, иначе кадр рисуется в прямоугольник прошлого размера.
    var vp: D3D11_VIEWPORT
    vp.TopLeftX = 0.0'f32
    vp.TopLeftY = 0.0'f32
    if cmd.colorTarget != nil and cmd.colorTarget.impl != nil:
      vp.Width = float32(cmd.colorTarget.width)
      vp.Height = float32(cmd.colorTarget.height)
    else:
      vp.Width = float32(d.width)
      vp.Height = float32(d.height)
    vp.MinDepth = 0.0'f32
    vp.MaxDepth = 1.0'f32
    d3dSetViewport(d.context, vp)
    var r = D3D11_RECT(left: 0, top: 0, right: int32(vp.Width), bottom: int32(vp.Height))
    d3dSetScissor(d.context, r)

  of ckResolve:
    # ResolveSubresource сводит выборки мультисэмплинговой цели в обычную
    # текстуру: усреднение делает растеризатор.
    let src = D3DTexture(cmd.resolveSource.impl)
    # Цель может быть буфером обмена: у него нет Impl (это обёртка вокруг
    # ресурса цепочки), поэтому её берём прямо из цепочки.
    if cmd.resolveTarget.isBackbuffer:
      var backbuffer: pointer
      hr(dxgiSwapChainGetBuffer(d.swapChain, 0, unsafeAddr IID_ID3D11Texture2D,
                                addr backbuffer), "GetBuffer (resolve)")
      d3dResolveSubresource(d.context, backbuffer, 0, src.resource, 0,
                            DXGI_FORMAT_R8G8B8A8_UNORM)
      comRelease(backbuffer)
    else:
      let dst = D3DTexture(cmd.resolveTarget.impl)
      d3dResolveSubresource(d.context, dst.resource, 0, src.resource, 0,
                            dxgiFormat(cmd.resolveTarget.format))
    inc d.resolveCount

  of ckEndRenderPass:
    discard

  of ckSetViewport:
    var vp: D3D11_VIEWPORT
    vp.TopLeftX = cmd.viewport.x
    vp.TopLeftY = cmd.viewport.y
    vp.Width = cmd.viewport.width
    vp.Height = cmd.viewport.height
    vp.MinDepth = cmd.viewport.minDepth
    vp.MaxDepth = cmd.viewport.maxDepth
    d3dSetViewport(d.context, vp)

  of ckSetScissor:
    if cmd.scissor.width < 0:
      # «Снять scissor» в D3D11 значит задать прямоугольник по размеру
      # цели: отдельного флага у состояния нет.
      let w = if cmd.colorTarget != nil: cmd.colorTarget.width else: d.width
      let h = if cmd.colorTarget != nil: cmd.colorTarget.height else: d.height
      var r = D3D11_RECT(left: 0, top: 0, right: w, bottom: h)
      d3dSetScissor(d.context, r)
    else:
      var r = D3D11_RECT(left: cmd.scissor.x, top: cmd.scissor.y,
                         right: cmd.scissor.x + cmd.scissor.width,
                         bottom: cmd.scissor.y + cmd.scissor.height)
      d3dSetScissor(d.context, r)

  of ckBindPipeline:
    if cmd.pipeline != nil:
      applyPipeline(d, D3DPipeline(cmd.pipeline.impl))

  of ckBindVertexBuffer:
    let impl = D3DBuffer(cmd.buffer.impl)
    # Stride берётся у буфера, а если он не задан — у раскладки пайплайна:
    # D3D11 передаёт stride при каждой привязке, и нулевой stride молча
    # склеил бы соседние вершины в одну.
    var stride = cmd.buffer.stride
    if stride <= 0 and d.currentPipeline != nil:
      stride =
        if cmd.slot == 1: d.currentPipeline.desc.layout.instanceStride
        else: d.currentPipeline.desc.layout.stride
    d3dSetVertexBufferAt(d.context, uint32(max(cmd.slot, 0)), impl.resource,
                         uint32(max(stride, 0)), uint32(cmd.offset))

  of ckBindIndexBuffer:
    let impl = D3DBuffer(cmd.buffer.impl)
    # Индексы в Nimedia — uint16; это формат R16_UINT.
    d3dSetIndexBuffer(d.context, impl.resource, DXGI_FORMAT_R16_UINT.int32.uint32,
                      uint32(cmd.offset))

  of ckSetUniform:
    var mapped: D3D11_MAPPED_SUBRESOURCE
    hr(d3dMap(d.context, d.uniformBuffer, 0, D3D11_MAP_WRITE_DISCARD, 0, addr mapped),
       "Map (cbuffer)")
    if mapped.pData != nil:
      copyMem(mapped.pData, unsafeAddr cmd.uniform[0], cmd.uniform.len)
    d3dUnmap(d.context, d.uniformBuffer, 0)
    d3dVSConstantBuffers(d.context, d.uniformBuffer)
    d3dPSConstantBuffers(d.context, d.uniformBuffer)
    # Тесселяция читает тот же блок b0 ещё и в hull/domain: без явной
    # привязки они видят нули, и уровень детализации получается нулевым.
    d3dHSSetConstantBuffers(d.context, d.uniformBuffer)
    d3dDSSetConstantBuffers(d.context, d.uniformBuffer)

  of ckSetTexture:
    let tex = D3DTexture(cmd.texture.impl)
    # Слот — индекс регистра t#/s#: у PBR-материала карт несколько
    # (albedo, normal, metal/rough, тени), и все они должны быть видны
    # пиксельному шейдеру одновременно. Привязка одним вызовом на слот
    # оставляет остальные регистры нетронутыми — так же ведут себя
    # OpenGL (glActiveTexture) и Vulkan (descriptor binding).
    let slot = uint32(max(0, cmd.slot))
    d3dPSSetShaderResourcesAt(d.context, slot, [tex.srv])
    d3dPSSetSamplers(d.context, slot, [D3DSampler(cmd.sampler.impl).state])

  of ckDraw:
    # Опорное значение трафарета — состояние контекста, а не пайплайна:
    # оно задаётся на каждый вызов, и менять его дешевле, чем состояние.
    d.currentStencilRef = cmd.stencilRef
    d3dSetDepthStencilState(d.context, d.currentPipeline.depthStencil,
                            cmd.stencilRef)
    if cmd.instanceCount > 1:
      d3dDrawInstanced(d.context, uint32(cmd.count), uint32(cmd.instanceCount),
                       uint32(cmd.first), uint32(cmd.firstInstance))
    else:
      d3dDraw(d.context, uint32(cmd.count), uint32(cmd.first))
    inc d.drawCalls
    # Инстансы — это копии той же геометрии: треугольники считаются по
    # геометрии, умноженной на число копий, иначе счётчик показывал бы
    # втрое меньше нарисованного.
    inc d.triangles, (cmd.count div 3) * max(cmd.instanceCount, 1)

  of ckDrawIndexed:
    d.currentStencilRef = cmd.stencilRef
    d3dSetDepthStencilState(d.context, d.currentPipeline.depthStencil,
                            cmd.stencilRef)
    if cmd.instanceCount > 1:
      d3dDrawIndexedInstanced(d.context, uint32(cmd.count),
                              uint32(cmd.instanceCount), uint32(cmd.first),
                              int32(cmd.baseVertex), uint32(cmd.firstInstance))
    else:
      d3dDrawIndexed(d.context, uint32(cmd.count), uint32(cmd.first),
                     int32(cmd.baseVertex))
    inc d.drawCalls
    inc d.triangles, (cmd.count div 3) * max(cmd.instanceCount, 1)

# ---------------------------------------------------------------------------
# Отладка памяти
# ---------------------------------------------------------------------------

method memoryStatsImpl*(b: D3DBackend): MemoryStats =
  ## Сводка по реестру живых объектов. Работает без отладочного слоя:
  ## учёт ведёт сам бэкенд при каждом create/destroy.
  let d = D3DBackend(b)
  acquire(d.regLock)
  result.buffersBytes = d.liveBytes[loBuffer]
  result.bufferCount = d.liveCount[loBuffer]
  result.texturesBytes = d.liveBytes[loTexture]
  result.textureCount = d.liveCount[loTexture]
  result.shadersBytes = d.liveBytes[loBlob]
  result.shaderCount = d.liveCount[loShader] + d.liveCount[loBlob]
  result.swapchainBytes = d.liveBytes[loSwapchain]
  result.viewCount = d.liveCount[loView]
  result.stateCount = d.liveCount[loState]
  result.samplerCount = d.liveCount[loSampler]
  result.totalBytes = result.buffersBytes + result.texturesBytes +
    result.shadersBytes + result.swapchainBytes
  result.objectCount = result.bufferCount + result.textureCount +
    result.shaderCount + result.viewCount + result.stateCount +
    result.samplerCount + d.liveCount[loSwapchain]
  release(d.regLock)

method liveReportImpl*(b: D3DBackend; detail: bool): string =
  ## Отчёт отладочного слоя обо всех живых объектах устройства: тип,
  ## refcount и имя (если объект назван — бэкенд называет их при
  ## options.debugLayer). SUMMARY всегда, DETAIL по запросу;
  ## IGNORE_INTERNAL прячет внутренние объекты драйвера.
  let d = D3DBackend(b)
  if d.d3dDebug == nil or d.infoQueue == nil:
    raise newException(GraphicsError,
      "Direct3D 11: отчёт живых объектов требует newDevice с " &
      "options.debugLayer = true и установленного отладочного слоя " &
      "(Windows SDK или Graphics Tools). Учёт памяти без него доступен " &
      "как device.memoryStats().")
  var flags: uint32 = D3D11_RLDO_SUMMARY or D3D11_RLDO_IGNORE_INTERNAL
  if detail:
    flags = flags or D3D11_RLDO_DETAIL
  result = liveReportText(d, flags)

method memoryDebugEnabled*(b: D3DBackend): bool =
  ## Отладочный слой удалось включить: отчёты живых объектов доступны.
  let d = D3DBackend(b)
  result = d.d3dDebug != nil and d.infoQueue != nil

method videoMemoryImpl*(b: D3DBackend): VideoMemoryInfo =
  ## Занятая видеопамять по данным DXGI (IDXGIAdapter3).
  ##
  ## Путь: устройство -> IDXGIDevice -> GetParent(Adapter3) ->
  ## QueryVideoMemoryInfo. Именно GetParent, а не IDXGIDevice::GetAdapter:
  ## так же устроен adapterName, и это рабочий путь для устройства,
  ## созданного без явного адаптера.
  ##
  ## Нужен именно Adapter3: QueryVideoMemoryInfo появился только в нём
  ## (WDDM 2.0, Windows 10). На старых системах его нет, и запрос честно
  ## отказывает. Тогда сводка остаётся `valid = false` — это отладка, и её
  ## отсутствие не повод падать.
  ##
  ## Локальный сегмент (group = 0) — то, что обычно называют видеопамятью.
  ## Системную память через PCIe (group = 1) не запрашиваем: приложение её
  ## не контролирует, и в отладке утечек она только путает.
  result = VideoMemoryInfo()
  let d = D3DBackend(b)
  if d.device == nil: return

  var dxgiDevice: pointer
  if comQuery(d.device, unsafeAddr IID_IDXGIDevice, addr dxgiDevice) < 0:
    return
  if dxgiDevice == nil: return
  try:
    var adapter3: pointer
    if dxgiGetParent(dxgiDevice, unsafeAddr IID_IDXGIAdapter3,
                     addr adapter3) < 0:
      return
    if adapter3 == nil: return
    try:
      var info: DXGI_QUERY_VIDEO_MEMORY_INFO
      if dxgiAdapter3QueryVideoMemoryInfo(adapter3, 0'u32, 0'u32,
                                          addr info) < 0:
        return
      result.budgetBytes = info.Budget
      result.usageBytes = info.CurrentUsage
      result.reservationBytes = info.CurrentReservation
      result.availableBytes =
        if info.Budget > info.CurrentUsage:
          info.Budget - info.CurrentUsage
        else: 0'u64
      result.valid = true
    finally:
      comRelease(adapter3)
  finally:
    comRelease(dxgiDevice)
