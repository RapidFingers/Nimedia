## Запись и исполнение команд.
##
## CommandBuffer — обычный список: запись команды ничего не вызывает в API
## и не берёт блокировок. Поэтому кадр можно собирать в нескольких потоках
## (каждый в своём буфере) и отдать на исполнение одним submit:
##
##   var jobs = newSeq[CommandBuffer](threads)
##   # потоки пишут jobs[i] параллельно
##   for cb in jobs: device.submit(cb)
##
## Исполнение всегда идёт на потоке, который вызвал submit, — драйверы
## Direct3D 11 и OpenGL не любят, когда контекст используют из разных
## потоков попеременно.

import std/locks

import gfx/types
import gfx/backend
import gfx/api

proc newCommandBuffer*(device: Device; label = ""): CommandBuffer =
  ## Создаёт пустой командный буфер.
  requireDevice(device)
  CommandBuffer(device: device, label: label)

proc clear*(cb: CommandBuffer) =
  ## Очищает записанные команды: буфер можно использовать в следующем кадре.
  if cb == nil: return
  cb.commands.setLen(0)
  cb.recording = false

proc add*(cb: CommandBuffer; cmd: Command) {.inline.} =
  cb.commands.add cmd

# ---------------------------------------------------------------------------
# Цель рендера
# ---------------------------------------------------------------------------

proc beginPass*(cb: CommandBuffer; color: Texture; depth: Texture = nil;
                clearColor = true; clearDepth = true;
                colorValue = defaultClearValue().color;
                depthValue = 1.0'f32;
                clearStencil = false; stencilValue = 0'u32) =
  ## Начинает проход рендера в текстуру color.
  ##
  ## clearColor/clearDepth очищают цели перед рисованием: обычно да, но
  ## при рендере в текстуру поверх прошлого кадра (отражения, накопительные
  ## эффекты) очистка не нужна.
  ##
  ## В отличие от Direct3D 11 и Vulkan, у OpenGL нет объекта «проход
  ## рендера»: бэкенд сам привязывает фреймбуфер и делает
  ## glClear/glInvalidate.
  if cb == nil: raise newException(GraphicsError, "beginPass: nil CommandBuffer")
  if color == nil: raise newException(GraphicsError, "beginPass: нет цветовой цели")
  color.device.checkSameDevice(cb.device, "beginPass")
  if depth != nil:
    depth.device.checkSameDevice(cb.device, "beginPass")
    if not depth.format.isDepthFormat:
      raise newException(GraphicsError, "beginPass: цель глубины имеет цветовой формат")
  var cmd: Command
  cmd.kind = ckBeginRenderPass
  cmd.colorTarget = color
  cmd.depthTarget = depth
  if depth != nil and clearStencil and not depth.format.hasStencil:
    raise newException(GraphicsError,
      "beginPass: очистка трафарета при формате глубины без трафарета")
  cmd.clearColorEnabled = clearColor
  # Глубину чистим и тогда, когда приложение не передало цель глубины:
  # у окна OpenGL буфер глубины свой (он часть пиксельного формата), а
  # beginPass(nil) — единственное место, где о нём можно узнать бэкенду.
  # Там, где буфера глубины нет (Vulkan без depth-изображения), очистка
  # просто пропускается.
  cmd.clearDepthEnabled = clearDepth
  cmd.clearStencilEnabled = clearStencil
  cmd.clearColor = colorValue
  cmd.clearDepth = depthValue
  cmd.clearStencil = stencilValue
  cb.add cmd

proc resolve*(cb: CommandBuffer; source, target: Texture) =
  ## Сводит мультисэмплинговую цель в обычную текстуру.
  ##
  ## Вызывается после endPass: к этому моменту проход рендера закрыт, и
  ## содержимое мультисэмплинговой цели готово. Без этого шага результат
  ## мультисэмплингового рисования прочитать нельзя — он живёт только в
  ## самой цели.
  if cb == nil: raise newException(GraphicsError, "resolve: nil CommandBuffer")
  if source == nil or target == nil:
    raise newException(GraphicsError, "resolve: не заданы текстуры")
  source.device.checkSameDevice(cb.device, "resolve")
  target.device.checkSameDevice(cb.device, "resolve")
  if source.samples <= 1:
    raise newException(GraphicsError,
      "resolve: источник не мультисэмплинговый")
  if target.samples > 1:
    raise newException(GraphicsError,
      "resolve: цель должна быть обычной текстурой")
  if source.width != target.width or source.height != target.height:
    raise newException(GraphicsError,
      "resolve: размеры источника и цели не совпадают")
  if source.format != target.format:
    raise newException(GraphicsError,
      "resolve: форматы источника и цели не совпадают")
  var cmd: Command
  cmd.kind = ckResolve
  cmd.resolveSource = source
  cmd.resolveTarget = target
  cb.add cmd

proc endPass*(cb: CommandBuffer) =
  ## Заканчивает проход рендера.
  if cb == nil: return
  var cmd: Command
  cmd.kind = ckEndRenderPass
  cb.add cmd

# ---------------------------------------------------------------------------
# Состояние
# ---------------------------------------------------------------------------

proc setViewport*(cb: CommandBuffer; viewport: Viewport) =
  ## Задаёт область вывода.
  if cb == nil: return
  var cmd: Command
  cmd.kind = ckSetViewport
  cmd.viewport = viewport
  cb.add cmd

proc setViewport*(cb: CommandBuffer; width, height: int32) =
  ## Область вывода на всю цель рендера.
  cb.setViewport(Viewport(x: 0, y: 0, width: float32(width),
                          height: float32(height), minDepth: 0.0'f32,
                          maxDepth: 1.0'f32))

proc setScissor*(cb: CommandBuffer; rect: ScissorRect) =
  ## Включает отсечение прямоугольником.
  if cb == nil: return
  var cmd: Command
  cmd.kind = ckSetScissor
  cmd.scissor = rect
  cb.add cmd

proc setScissor*(cb: CommandBuffer; x, y, width, height: int32) =
  ## Отсечение прямоугольником в пикселях.
  cb.setScissor(ScissorRect(x: x, y: y, width: width, height: height))

proc resetScissor*(cb: CommandBuffer) =
  ## Снимает отсечение: рисуется вся цель.
  if cb == nil: return
  var cmd: Command
  cmd.kind = ckSetScissor
  cmd.scissor = ScissorRect(x: 0, y: 0, width: -1, height: -1)
  cb.add cmd

proc bindPipeline*(cb: CommandBuffer; pipeline: Pipeline) =
  ## Привязывает конвейер: шейдеры и состояние.
  if cb == nil or pipeline == nil:
    raise newException(GraphicsError, "bindPipeline: nil")
  pipeline.device.checkSameDevice(cb.device, "bindPipeline")
  var cmd: Command
  cmd.kind = ckBindPipeline
  cmd.pipeline = pipeline
  cb.add cmd

proc bindVertexBuffer*(cb: CommandBuffer; buffer: Buffer; offset = 0;
                       slot = 0) =
  ## Привязывает вершинный буфер к слоту.
  ##
  ## Слот 0 — геометрия, слот 1 — данные инстансов. Слоты независимы: у
  ## каждого свой stride из раскладки пайплайна, поэтому инстансный поток
  ## привязывается отдельной командой и не мешает обычному рисованию.
  if cb == nil or buffer == nil:
    raise newException(GraphicsError, "bindVertexBuffer: nil")
  if buffer.kind != bkVertex:
    raise newException(GraphicsError, "bindVertexBuffer: буфер не вершинный")
  if slot < 0 or slot > 1:
    raise newException(GraphicsError,
      "bindVertexBuffer: слот " & $slot & " — поддерживаются только 0 и 1")
  buffer.device.checkSameDevice(cb.device, "bindVertexBuffer")
  var cmd: Command
  cmd.kind = ckBindVertexBuffer
  cmd.buffer = buffer
  cmd.offset = offset
  cmd.slot = slot
  cb.add cmd

proc bindIndexBuffer*(cb: CommandBuffer; buffer: Buffer; offset = 0) =
  ## Привязывает индексный буфер.
  if cb == nil or buffer == nil:
    raise newException(GraphicsError, "bindIndexBuffer: nil")
  if buffer.kind != bkIndex:
    raise newException(GraphicsError, "bindIndexBuffer: буфер не индексный")
  buffer.device.checkSameDevice(cb.device, "bindIndexBuffer")
  var cmd: Command
  cmd.kind = ckBindIndexBuffer
  cmd.buffer = buffer
  cmd.offset = offset
  cb.add cmd

proc setUniform*(cb: CommandBuffer; data: seq[byte]; slot = 0) =
  ## Передаёт блок униформы.
  ##
  ## Данные копируются в команду: приложение вправе сразу переиспользовать
  ## свой буфер, а исполнение может произойти позже записи.
  if cb == nil: raise newException(GraphicsError, "setUniform: nil")
  if data.len == 0:
    raise newException(GraphicsError, "setUniform: пустой блок униформы")
  if data.len mod 16 != 0:
    raise newException(GraphicsError,
      "setUniform: размер блока должен быть кратен 16 байтам, получено " & $data.len)
  var cmd: Command
  cmd.kind = ckSetUniform
  cmd.slot = slot
  cmd.uniform = data
  cb.add cmd

proc setTexture*(cb: CommandBuffer; texture: Texture; sampler: Sampler; slot = 0) =
  ## Привязывает текстуру и сэмплер к слоту.
  if cb == nil or texture == nil or sampler == nil:
    raise newException(GraphicsError, "setTexture: nil")
  texture.device.checkSameDevice(cb.device, "setTexture")
  sampler.device.checkSameDevice(cb.device, "setTexture")
  var cmd: Command
  cmd.kind = ckSetTexture
  cmd.texture = texture
  cmd.sampler = sampler
  cmd.slot = slot
  cb.add cmd

# ---------------------------------------------------------------------------
# Рисование
# ---------------------------------------------------------------------------

proc draw*(cb: CommandBuffer; vertexCount: int; firstVertex = 0;
           instanceCount = 1; firstInstance = 0) =
  ## Рисует vertexCount вершин без индексного буфера.
  ##
  ## instanceCount > 1 включает инстансинг: геометрия рисуется столько раз,
  ## сколько инстансов, и каждый берёт свои данные из слота 1. firstInstance
  ## сдвигает индексацию этого потока, не трогая смещение вершин.
  ##
  ## Смещение в байтах не годится для сегментов инстансов: D3D11 требует,
  ## чтобы offset вершинного буфера был кратен его stride, а stride
  ## инстанса — не всегда степень двойки. Поэтому сегмент задаётся
  ## номером первого инстанса, и его понимают все три API.
  if cb == nil: raise newException(GraphicsError, "draw: nil")
  if instanceCount < 1:
    raise newException(GraphicsError, "draw: instanceCount < 1")
  if firstInstance < 0:
    raise newException(GraphicsError, "draw: отрицательный firstInstance")
  var cmd: Command
  cmd.kind = ckDraw
  cmd.count = vertexCount
  cmd.first = firstVertex
  cmd.instanceCount = instanceCount
  cmd.firstInstance = firstInstance
  cb.add cmd

proc drawIndexed*(cb: CommandBuffer; indexCount: int; firstIndex = 0;
                  baseVertex = 0; instanceCount = 1; firstInstance = 0) =
  ## Рисует indexCount индексов из привязанного индексного буфера.
  ##
  ## Инстансинг работает так же, как у draw: индексный буфер описывает
  ## геометрию (квад), а поток инстансов — её копии.
  if cb == nil: raise newException(GraphicsError, "drawIndexed: nil")
  if instanceCount < 1:
    raise newException(GraphicsError, "drawIndexed: instanceCount < 1")
  if firstInstance < 0:
    raise newException(GraphicsError, "drawIndexed: отрицательный firstInstance")
  var cmd: Command
  cmd.kind = ckDrawIndexed
  cmd.count = indexCount
  cmd.first = firstIndex
  cmd.baseVertex = baseVertex
  cmd.instanceCount = instanceCount
  cmd.firstInstance = firstInstance
  cb.add cmd

# ---------------------------------------------------------------------------
# Исполнение
# ---------------------------------------------------------------------------

proc submit*(device: Device; cb: CommandBuffer) =
  ## Исполняет команды буфера на устройстве.
  ##
  ## Блокировка — одна на устройство: команды из разных потоков
  ## исполняются по очереди, но записывать их можно параллельно.
  requireDevice(device)
  if cb == nil: return
  cb.device.checkSameDevice(device, "submit")
  let b = backend(device)
  acquire(device.execLock)
  try:
    for cmd in cb.commands:
      b.execute(cmd)
  finally:
    release(device.execLock)

proc submit*(device: Device; buffers: openArray[CommandBuffer]) =
  ## Исполняет несколько буферов подряд — так кадр собирается из потоков.
  for cb in buffers:
    device.submit(cb)
