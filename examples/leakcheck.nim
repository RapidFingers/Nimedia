## Проверка утечек памяти: device.memoryStats и liveObjectReport в деле.
##
## Пример ничего не рисует, кроме очистки экрана, — его предмет память.
## Каждые 0,25 с он создаёт партию ресурсов (6 текстур 256x256 и 4 буфера
## по 64 КиБ) и уничтожает её. Какая доля партии доживает до конца, зависит
## от фазы:
##
##   0–5 с     «Чисто» — партия уничтожается целиком, сводка memoryStats
##                       стоит на месте;
##   5–15 с    «Утечка» — каждая третья текстура и буфер не уничтожаются:
##                       ссылка теряется, COM-объект остаётся жив, сводка
##                       растёт примерно на 2,5 МиБ в секунду;
##   15 с и далее       — утечка остановлена: сводка снова плоская, но на
##                       новом уровне. Утёкшие объекты живы до device.close(),
##                       close напечатает в stderr, что сам их освободил.
##
## На 10-й и 15-й секунде пример печатает liveObjectReport — отчёт драйвера
## обо всех живых объектах. Имена ресурсам задаёт бэкенд через
## SetPrivateData, поэтому утёкшие объекты видны по именам leak-texture-* и
## leak-buffer-*. Как искать утечку: сравнить два отчёта — объект,
## появившийся во втором и не исчезнувший в третьем, и есть утечка; здесь
## она задумана, а имя подсказывает «виновную» строку кода.
##
## Устройство создаётся с options.debugLayer = true. Если слой отладки
## Direct3D 11 не установлен (нужен Windows SDK или Graphics Tools),
## liveObjectReport ответит GraphicsError — пример напечатает подсказку,
## а учёт memoryStats работает и без слоя: реестр объектов ведёт сам бэкенд.
##
## Сборка и запуск:
##
##   nim c -d:d3d11 --path:src --path:../NimWindow/src ^
##       -o:build/leakcheck.exe examples/leakcheck.nim
##   build/leakcheck.exe

import std/strutils

import nimwindow
import nimmedia
import demo_common

when not defined(windows):
  {.error: "Direct3D 11 доступен только на Windows".}

const
  WindowWidth = 960
  WindowHeight = 640
  BatchInterval = 0.25'f32
    ## Период партии: десять партий в секунду — сводка растёт заметно,
    ## а устройство не захлебывается созданиями.
  TexPerBatch = 6
  TexSize = 256
    ## RGBA8 на 256x256 — ровно 256 КиБ на текстуру: дельту за секунду
    ## удобно проверять в уме (2 текстуры x 10 партий = 5 МиБ).
  BufPerBatch = 4
  BufSize = 64 * 1024
  CleanUntil = 5.0'f32
    ## До этой секунды партия уничтожается целиком.
  LeakUntil = 15.0'f32
    ## До этой секунды каждая третья текстура и буфер выживает.
  ReportAt = 10.0'f32
    ## Первая точка снятия отчёта: утечка уже идёт. Вторая снимается на
    ## LeakUntil — разница между отчётами и есть утёкшие объекты.

# ---------------------------------------------------------------------------
# Партия ресурсов и вывод
# ---------------------------------------------------------------------------

proc spawnBatch(device: Device; batch: int; leak: bool) =
  ## Создаёт партию ресурсов и уничтожает её. При leak каждая третья
  ## текстура и буфер остаётся: ссылка теряется, destroy не вызывается —
  ## ровно то, что происходит при реальной утечке. Имена leak-* живут в
  ## реестре бэкенда и в отчёте драйвера, по ним утечку и находят.
  for i in 0 ..< TexPerBatch:
    let leaked = leak and (i mod 3 == 0)
    let name = (if leaked: "leak-texture-$1-$2" else: "stream-texture-$1-$2") %
      [$batch, $i]
    let texture = device.newTexture(
      TextureDesc(width: TexSize, height: TexSize,
                  format: tfRGBA8, usage: {tuSampled}),
      name = name)
    if not leaked:
      texture.destroy()
  for i in 0 ..< BufPerBatch:
    let leaked = leak and (i mod 3 == 0)
    let name = (if leaked: "leak-buffer-$1-$2" else: "stream-buffer-$1-$2") %
      [$batch, $i]
    let buffer = device.newBuffer(bkVertex, buStatic, BufSize, name = name)
    if not leaked:
      buffer.destroy()

proc statsLine(stats, previous: MemoryStats): string =
  ## Сводка раз в секунду плюс дельта за секунду. Пока приложение не создаёт
  ## ничего нового, дельта должна быть нулевой: её рост — первый признак
  ## утечки, виновника затем показывает liveObjectReport.
  const MiB = 1048576.0
  "$1 МиБ · $2 объектов (текстур $3, буферов $4) · дельта за секунду: $5 байт / $6 об." %
    [formatFloat(stats.totalBytes.float64 / MiB, ffDecimal, 2),
     $stats.objectCount, $stats.textureCount, $stats.bufferCount,
     $(stats.totalBytes - previous.totalBytes),
     $(stats.objectCount - previous.objectCount)]

proc printLiveReport(device: Device; tag: string) =
  ## Отчёт драйвера обо всех живых объектах устройства. Требует слоя
  ## отладки Direct3D 11; без него бэкенд отвечает GraphicsError, и
  ## остаётся учёт memoryStats — утечка видна в нём как рост objectCount.
  echo "=== ", tag, " ==="
  try:
    echo device.liveObjectReport(detail = true)
  except GraphicsError as e:
    echo "liveObjectReport недоступен: ", e.msg
    echo "Слой отладки Direct3D 11 не установлен (нужен Windows SDK или "
    echo "Graphics Tools). Утечку всё равно видно в memoryStats выше: рост "
    echo "objectCount и texturesBytes в фазе «Утечка» — это и есть она."

# ---------------------------------------------------------------------------
# Сцена: окно, устройство, фазы
# ---------------------------------------------------------------------------

proc main() =
  let win = newWindow("Nimedia · проверка утечек", WindowWidth, WindowHeight)
  defer: win.destroy()

  # Имена объектов и отчёт живых объектов работают только с этим флагом:
  # без него бэкенд даже не пытается получить ID3D11Debug.
  var options = defaultDeviceOptions()
  options.debugLayer = true
  let device = newDevice(win.nativeWindow(), options)
  defer: device.close()

  echo "Direct3D 11 · ", device.gpu
  let debugState = if device.memoryDebugEnabled():
    "включён, liveObjectReport доступен"
  else:
    "недоступен (нет Windows SDK), работает только учёт memoryStats"
  echo "Слой отладки: ", debugState
  echo "Хронология: 0–", CleanUntil.int, " c чисто · ", CleanUntil.int, "–",
    LeakUntil.int, " c утечка · отчёты на ", ReportAt.int, " и ",
    LeakUntil.int, " c · Esc — выход"
  echo ""

  var cb = device.newCommandBuffer("leakcheck")

  var
    currentPhase = ""
    # Первая партия создаётся в первом же кадре.
    lastBatch = -BatchInterval
    batchIndex = 0
    # Сводка на старте уже содержит цепочку обмена и буфер глубины:
    # от неё считаются дельты.
    lastStats = device.memoryStats()
    lastStatsTime = 0.0'f32
    reportAtDone = false
    reportEndDone = false

  proc draw(time: float32) =
    # Кадр — одна очистка: содержание экрана не важно, важно поведение
    # памяти. cb.clear() обязателен: иначе команды накапливались бы от
    # кадра к кадру — ещё одна утечка, уже в Nimedia.
    let target = device.beginFrame()
    cb.clear()
    cb.beginPass(target, device.depthTarget,
                 colorValue = rgba(0.07, 0.09, 0.12))
    cb.setViewport(device.width, device.height)
    cb.endPass()
    device.submit(cb)
    device.endFrame()

    let phase =
      if time < CleanUntil: "Чисто"
      elif time < LeakUntil: "Утечка"
      else: "Стабильно"
    if phase != currentPhase:
      currentPhase = phase
      if phase == "Чисто":
        echo "--- «Чисто»: партия создаётся и уничтожается целиком, сводка должна стоять"
      elif phase == "Утечка":
        echo "--- «Утечка»: каждая третья текстура и буфер выживает, сводка растёт"
      else:
        echo "--- «Стабильно»: утечка остановлена, сводка плоская, но на новом уровне"

    if not reportAtDone and time >= ReportAt:
      reportAtDone = true
      printLiveReport(device, "Отчёт 1 · " & $ReportAt.int &
        " c, утечка идёт — сравните со следующим")
    if not reportEndDone and time >= LeakUntil:
      reportEndDone = true
      printLiveReport(device, "Отчёт 2 · " & $LeakUntil.int &
        " c, утечка остановлена — новые leak-* в нём называются именами выше")

    if time - lastBatch >= BatchInterval:
      lastBatch = time
      spawnBatch(device, batchIndex, phase == "Утечка")
      inc batchIndex

    if time - lastStatsTime >= 1.0:
      lastStatsTime = time
      let stats = device.memoryStats()
      echo "[$1 · t = $2 c] $3" % [currentPhase,
        formatFloat(time.float64, ffDecimal, 1), statsLine(stats, lastStats)]
      lastStats = stats

  runLoop(win, device, "Nimedia · проверка утечек · " & device.gpu, draw)

when isMainModule:
  main()
