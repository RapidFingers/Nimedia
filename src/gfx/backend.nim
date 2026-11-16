## Контракт между публичным API и графическими бэкендами.
##
## Публичный слой (gfx/api, gfx/commands) ничего не знает про Direct3D,
## OpenGL и Vulkan: он складывает команды в CommandBuffer и отдаёт их
## бэкенду по одной. Бэкенд — наследник BackendDevice, и каждое устройство
## создаёт ровно один наследник (см. gfx/backends/backend_select).
##
## Почему методы, а не case по ApiKind: набор операций у всех трёх API
## одинаков, различается только реализация, а method в Nim — обычный
## динамический вызов, который компилируется в указатель из vtable объекта.
## Приложение при этом платит за него один раз на команду, а не на вершину.

import gfx/types

type
  BackendDevice* = ref object of RootObj
    ## Состояние одного графического API. Поля api/info/width/height
    ## дублируют Device, чтобы бэкенду не приходилось ходить обратно.
    api*: ApiKind
    info*: DeviceInfo
    width*, height*: int32
    drawCalls*: int
      ## Сколько вызовов рисования ушло в API за текущий кадр.
    triangles*: int
      ## Сколько треугольников нарисовано за текущий кадр.
    uniformsPerFrame*: int
      ## Сколько блоков униформы влезает в кадр. Бэкенды выделяют под это
      ## память заранее, чтобы не пересоздавать буферы на каждой команде.

  ShaderCode* = object
    ## Всё, что нужно бэкенду, чтобы собрать шейдер.
    stage*: ShaderStage
    source*: string
      ## Исходник HLSL или GLSL.
    path*: string
      ## Путь к файлу — для сообщений об ошибках.
    entryPoint*: string
      ## Имя точки входа. У HLSL это VSMain/PSMain, у GLSL и SPIR-V
      ## всегда main.
    spirv*: seq[uint32]
      ## Готовый SPIR-V: единственное, что понимает Vulkan.

  PresentParams* = object
    ## Что нужно знать бэкенду при показе кадра.
    vsync*: bool
    mode*: PresentMode

# ---------------------------------------------------------------------------
# Жизненный цикл кадра
# ---------------------------------------------------------------------------

method resize*(b: BackendDevice; width, height: int32) {.base.} =
  ## Пересоздаёт буферы обмена под новый размер окна.
  ##
  ## Вызывается, когда приложение заметило, что размер окна изменился;
  ## до первого кадра после resize рисовать нельзя.
  raise newException(GraphicsError, "resize не реализован для " & $b.api)

method beginFrame*(b: BackendDevice): Texture {.base.} =
  ## Начинает кадр и отдаёт текстуру, в которую надо рисовать.
  raise newException(GraphicsError, "beginFrame не реализован для " & $b.api)

method frameDepth*(b: BackendDevice): Texture {.base.} =
  ## Текстура глубины, парная текущему буферу обмена.
  raise newException(GraphicsError, "frameDepth не реализован для " & $b.api)

method endFrame*(b: BackendDevice; present: PresentParams) {.base.} =
  ## Заканчивает кадр: сбрасывает накопленные команды и показывает его.
  raise newException(GraphicsError, "endFrame не реализован для " & $b.api)

method flushCommands*(b: BackendDevice) {.base.} =
  ## Исполняет всё, что бэкенд записал в командный буфер, не показывая
  ## кадр. Нужно для отладочных снимков и для рендера в текстуру, если
  ## приложение показывает результат другим API.
  discard

# ---------------------------------------------------------------------------
# Ресурсы
# ---------------------------------------------------------------------------

method createBufferImpl*(b: BackendDevice; buffer: Buffer;
                         data: pointer; size: int;
                         usage: BufferUsage): RootRef {.base.} =
  raise newException(GraphicsError, "буферы не реализованы для " & $b.api)

method updateBufferImpl*(b: BackendDevice; buffer: Buffer;
                         data: pointer; size, offset: int) {.base.} =
  raise newException(GraphicsError, "обновление буфера не реализовано для " & $b.api)

method createTextureImpl*(b: BackendDevice; texture: Texture;
                          data: pointer; rowPitch: int): RootRef {.base.} =
  raise newException(GraphicsError, "текстуры не реализованы для " & $b.api)

method updateTextureImpl*(b: BackendDevice; texture: Texture;
                          data: pointer; rowPitch: int) {.base.} =
  raise newException(GraphicsError, "обновление текстуры не реализовано для " & $b.api)

method readTextureImpl*(b: BackendDevice; texture: Texture): seq[byte] {.base.} =
  ## Читает содержимое текстуры обратно в память.
  ##
  ## Нужно отладке и проверкам: без обратного чтения нельзя сравнить кадр на
  ## GPU с картинкой, посчитанной на CPU. В кадре этого не делает никто —
  ## чтение с GPU останавливает конвейер, поэтому метод и не входит в
  ## обычный путь рисования.
  raise newException(GraphicsError,
    "чтение текстуры не реализовано для " & $b.api)

method createSamplerImpl*(b: BackendDevice; desc: SamplerDesc): RootRef {.base.} =
  raise newException(GraphicsError, "сэмплеры не реализованы для " & $b.api)

method createShaderImpl*(b: BackendDevice; code: ShaderCode): RootRef {.base.} =
  raise newException(GraphicsError, "шейдеры не реализованы для " & $b.api)

method createPipelineImpl*(b: BackendDevice; desc: PipelineDesc;
                           impls: seq[RootRef]): RootRef {.base.} =
  raise newException(GraphicsError, "пайплайны не реализованы для " & $b.api)

method destroyBufferImpl*(b: BackendDevice; buffer: Buffer) {.base.} = discard
method destroyTextureImpl*(b: BackendDevice; texture: Texture) {.base.} = discard
method destroySamplerImpl*(b: BackendDevice; sampler: Sampler) {.base.} = discard
method destroyShaderImpl*(b: BackendDevice; shader: Shader) {.base.} = discard
method destroyPipelineImpl*(b: BackendDevice; pipeline: Pipeline) {.base.} = discard

method shutdown*(b: BackendDevice) {.base.} =
  ## Освобождает всё, что бэкенд создал. Идемпотентно.
  discard

# ---------------------------------------------------------------------------
# Отладка памяти
# ---------------------------------------------------------------------------

method memoryStatsImpl*(b: BackendDevice): MemoryStats {.base.} =
  ## Сводка памяти, занятой живыми объектами API (см. MemoryStats).
  ##
  ## Бэкенд, который не ведёт учёт, отвечает ошибкой — как readTexture.
  raise newException(GraphicsError,
    "учёт памяти не реализован для " & $b.api)

method liveReportImpl*(b: BackendDevice; detail: bool): string {.base.} =
  ## Отчёт отладочного слоя обо всех живых объектах устройства.
  ##
  ## Нужен отладочный слой конкретного API (в Nimedia — Direct3D 11,
  ## options.debugLayer); остальное отвечает ошибкой с именем API.
  raise newException(GraphicsError,
    "отчёт живых объектов не реализован для " & $b.api)

method memoryDebugEnabled*(b: BackendDevice): bool {.base.} =
  ## Отладочный слой API удалось включить: отчёт живых объектов доступен.
  false

method videoMemoryImpl*(b: BackendDevice): VideoMemoryInfo {.base.} =
  ## Сколько видеопамяти занято по данным драйвера.
  ##
  ## Отличается от MemoryStats принципиально: тот считает ресурсы,
  ## созданные приложением, а этот — то, что реально занято в адаптере,
  ## вместе с выделениями самого драйвера. Разница между ними и есть
  ## «накладные расходы драйвера».
  ##
  ## Бэкенд без такой возможности отвечает нулями, а не ошибкой: это
  ## отладочная сводка, и её отсутствие не повод падать.
  VideoMemoryInfo()

# ---------------------------------------------------------------------------
# Исполнение команд
# ---------------------------------------------------------------------------

method execute*(b: BackendDevice; cmd: Command) {.base.} =
  ## Исполняет одну команду.
  ##
  ## Команды приходят в том порядке, в котором их записали. Бэкенд волен
  ## откладывать их исполнение (Vulkan копит записи до конца кадра), но
  ## порядок обязан сохраняться.
  raise newException(GraphicsError, "команды не реализованы для " & $b.api)

# ---------------------------------------------------------------------------
# Имя устройства
# ---------------------------------------------------------------------------

proc describe*(b: BackendDevice): string =
  ## Строка вида «Direct3D 11 (NVIDIA GeForce RTX 3050)», удобная для логов.
  $b.api & " (" & b.info.name & ")"
