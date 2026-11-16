Nimedia - низкоуровневая графическая библиотека для 2D/3D графики на основе шейдеров

Реализует:
- Bindings к современным DirectX 11+, Vulkan, OpenGL 4+
- Графический Pipeline
- Возможность рендеринга в текстуру
- Возможность тесселяции на GPU
- Многопоточный CommandBuffer (командный буфер)
- Scissor
- Простой публичный API

---

## Как это устроено

Одно приложение — три API на выбор, но в сборку попадает только один.
Код приложения не импортирует ничего из `directx`, `vulkan` или
`opengl` и не называет API при создании устройства: бэкенд выбирается
флагом компиляции, и дальше код работает одинаково.

    nim c -d:d3d11  app.nim   # Direct3D 11 (по умолчанию на Windows)
    nim c -d:vulkan app.nim   # Vulkan
    nim c -d:opengl app.nim   # OpenGL

Так незачем тащить в бинарник три загрузчика API сразу, а опечатка в имени
API перестаёт быть ошибкой времени выполнения.

    приложение
        │  nimmedia (публичный API)
        ▼
    CommandBuffer ──команды──► BackendDevice
                                  ├── Direct3D 11  (src/gfx/backends/d3d11)
                                  ├── OpenGL 4.3+  (src/gfx/backends/opengl)
                                  └── Vulkan 1.0   (src/gfx/backends/vulkan)

| Слой | Файлы | Что делает |
|------|-------|------------|
| Публичный API | `src/nimmedia.nim`, `src/gfx/api.nim` | проверяет аргументы, создаёт ресурсы, отдаёт кадр |
| Команды | `src/gfx/commands.nim` | записывает кадр в список и исполняет его |
| Типы | `src/gfx/types.nim` | `Device`, `Buffer`, `Texture`, `Pipeline`, `Command` |
| Математика | `src/gfx/math.nim` | векторы, матрицы, `lookAt`, `perspective` |
| Бэкенды | `src/gfx/backends/*` | превращают команды в вызовы API |
| Bindings | `src/directx`, `src/vulkan`, `src/opengl` | тонкие обёртки над DLL |

Ключевое решение: **кадр — это данные, а не вызовы**. `CommandBuffer`
накапливает команды, ничего не вызывая в API. Поэтому запись не берёт
блокировок, а один и тот же буфер можно собрать в одном потоке и исполнить
в другом.

## Установка

Библиотека — обычный пакет Nim:

    requires "nimmedia"

Для сборки примеров нужен ещё NimWindow (окно):

    nimble develop ../NimWindow

## Первый кадр

```nim
import nimwindow
import nimmedia

let win = newWindow("Nimedia", 960, 640)
# API выбран при компиляции: -d:d3d11 (по умолчанию на Windows),
# -d:vulkan или -d:opengl. В сборке всегда ровно один бэкенд.
let device = newDevice(NativeWindow(handle: win.hwnd, hdc: win.hdc,
                                    width: win.width, height: win.height))

# ... создать буферы, текстуру, шейдеры и пайплайн ...

while not win.closeRequested:
  win.pollEvents()
  let target = device.beginFrame()
  cb.clear()
  cb.beginPass(target, device.depthTarget)
  cb.setViewport(device.width, device.height)
  cb.bindPipeline(pipeline)
  cb.bindVertexBuffer(mesh.vertexBuffer)
  cb.bindIndexBuffer(mesh.indexBuffer)
  cb.setUniform(uniforms)
  cb.setTexture(texture, sampler)
  cb.drawIndexed(36)
  cb.endPass()
  device.submit(cb)
  device.endFrame()
```

## Основные понятия

### Устройство

```nim
let device = newDevice(window, defaultDeviceOptions())
echo device.gpu          # NVIDIA GeForce RTX 3050
echo device.info.apiVersion
device.resize(newWidth, newHeight)
device.close()
```

`NativeWindow` — это просто дескриптор (`HWND` + его `DC` + размер).
Библиотека не создаёт окон и не зависит от NimWindow: подойдёт любое окно,
у которого есть HWND.

### Ресурсы

```nim
# Вершины: размер и шаг считает приложение — библиотека не знает,
# из чего состоит вершина.
let vbuf = device.newBuffer(bkVertex, buStatic,
                            size = verts.len * sizeof(float32),
                            stride = 5 * sizeof(float32),
                            data = addr verts[0])

# Текстура: пиксели передаются один раз при создании.
let tex = device.newTexture(
  TextureDesc(width: 128, height: 128, format: tfRGBA8,
              usage: {tuSampled}, mipLevels: 1),
  data = addr pixels[0])

let sampler = device.newSampler(defaultSamplerDesc())
```

### Пайплайн

Пайплайн неизменяем: другое состояние — другой пайплайн.

```nim
var layout: VertexLayout
layout.stride = 5 * sizeof(float32)
layout.attributes = @[
  VertexAttribute(semantic: "POSITION", semanticIndex: 0,
                  format: vfFloat3, offset: 0),
  VertexAttribute(semantic: "TEXCOORD", semanticIndex: 0,
                  format: vfFloat2, offset: 3 * sizeof(float32))]

let pipeline = device.newPipeline(PipelineDesc(
  vertexShader: vs, fragmentShader: fs, layout: layout,
  topology: ptTriangleList, cull: cmBack, frontFace: ffCounterClockwise,
  depthTest: true, depthWrite: true, depthCompare: coLess,
  blend: bmNone, colorFormat: tfRGBA8, depthFormat: tfDepth32,
  sampleCount: 1, name: "cube"))
```

`semantic`/`semanticIndex` нужны только Direct3D: они сопоставляют
элементы буфера с объявленными в HLSL семантиками. OpenGL и Vulkan берут
номер атрибута в списке как `location`, поэтому порядок атрибутов должен
совпадать с `layout(location = N)` в шейдере.

### Униформа

Раскладка блока считается по именам: суффикс имени — тип поля.

```nim
let layout = uniformLayout("mvpM", "time1")     # mat4 + float
let bytes = packUniforms(layout,
  m4("mvpM", mvp),
  f1("time1", 1.5'f32))
cb.setUniform(bytes)
```

| Суффикс | Тип | Размер |
|---------|-----|--------|
| `1` | float | 4 |
| `2` | vec2 | 8 |
| `3` | vec3 | 12 (выровнен до 16) |
| `4` | vec4 | 16 |
| `M` | mat4 | 64 |

Правила выравнивания — std140, они же правила HLSL cbuffer: одна и та же
структура подходит всем трём API. В HLSL это `cbuffer Globals : register(b0)`,
в GLSL и Vulkan — `layout(std140, binding = 0) uniform`.

### Рендер в текстуру

```nim
let target = device.newTexture(
  TextureDesc(width: 512, height: 512, format: tfRGBA8,
              usage: {tuSampled, tuRenderTarget}, mipLevels: 1))

cb.beginPass(target, nil)     # без цели глубины — она не нужна
# ... рисование ...
cb.endPass()
```

Дальше `target` можно передать в `setTexture` как обычную текстуру.

### Чтение текстуры обратно

`readTexture` отдаёт содержимое текстуры в память: mip 0, плотная
упаковка, строки сверху вниз. Это отладочная операция — она останавливает
конвейер, и в кадре её делать нельзя, — но без неё невозможно сравнить кадр
на GPU с картинкой, посчитанной на CPU.

```nim
let pixels = target.readTexture()      # seq[byte], width * height * 4
```

Ограничения: мультисэмплинговую цель нужно сперва свести `resolve` в
обычную текстуру, глубину читать нельзя. Поддержано в Direct3D 11; Vulkan и
OpenGL сообщают об ошибке с именем API, а не возвращают пустой массив.

### Scissor

```nim
cb.setScissor(0, 0, 320, 240)   # рисуем только в левый верхний угол
# ...
cb.resetScissor()               # снять ограничение
```

### Тесселяция на GPU

Меш описывает грубую заготовку, а детализацию добавляет видеокарта. Патч —
это группа вершин, которую разбивают hull- и domain-шейдеры:

```nim
let pipeline = device.newPipeline(PipelineDesc(
  vertexShader: vs, hullShader: hull, domainShader: domain,
  fragmentShader: fs, layout: layout,
  topology: ptPatchList,     # патчи, а не треугольники
  patchControlPoints: 3,     # треугольный патч
  # ...
))
```

`hullShader` и `domainShader` задаются только вместе: без пары
`newPipeline` бросит исключение. Уровень детализации шейдер берёт из блока
униформы, поэтому его можно менять каждый кадр, не пересобирая пайплайн.

| API | Управляющий этап | Вычисляющий этап |
|-----|------------------|------------------|
| Direct3D 11 | hull (`hs_5_0`) | domain (`ds_5_0`) |
| OpenGL 4.3+ | tessellation control | tessellation evaluation |
| Vulkan | tessellation control | tessellation evaluation |

### Многопоточность

Запись команд не берёт блокировок: команда — это запись в `seq`, а не вызов
API. Поэтому кадр можно собирать в нескольких потоках:

```nim
var works: seq[BandWork]
# ... по одному элементу на поток, у каждого свой CommandBuffer ...

recordFrame(works, time)        # потоки пишут свои полосы параллельно
for work in works:
  device.submit(work.buffer)    # исполнение — по очереди
```

Исполнение всегда идёт на потоке, который вызвал `submit`: драйверы
Direct3D 11 и OpenGL не любят, когда контекст используют из разных потоков
попеременно. Блокировка — одна на устройство.

Каждый поток должен работать со своим `CommandBuffer` и своим блоком
униформы: два потока, пишущих в один `seq`, — это гонка.

Собирать такие программы нужно с `--threads:on --mm:atomicArc`: обычный
подсчёт ссылок Nim не атомарен, и объект, попавший в два потока, роняет
программу в случайном месте.

## Шейдеры

Язык зависит от API: Direct3D 11 принимает HLSL, OpenGL — GLSL, Vulkan —
только SPIR-V.

| API | Исходник | Компиляция |
|-----|----------|------------|
| Direct3D 11 | `.hlsl` | во время работы (`d3dcompiler_47.dll`) |
| OpenGL 4.3+ | `.vert`/`.frag` | драйвером при создании шейдера |
| Vulkan | `.vk.vert`/`.vk.frag` | заранее, `glslangValidator` → `.spv` |

```nim
# Direct3D 11
let vs = device.newVertexShader(hlsl, path = "cube.hlsl", entryPoint = "VSMain")

# OpenGL
let vs = device.newVertexShader(readFile("cube.vert"), path = "cube.vert")

# Vulkan: передаётся готовый SPIR-V
let vs = device.newVertexShader("", path = "cube.vk.vert.spv",
                                spirv = loadSpirv("cube.vk.vert.spv"))
```

Один и тот же текст HLSL в OpenGL не заработает: языки разные. Примеры
держат два исходника и выбирают нужный по устройству — так же, как это
делает любой движок с несколькими бэкендами.

## Примеры

## Проверка

    nimble check      # nim check для библиотеки и примеров

## Отличия API, которые библиотека скрывает

| Что | Direct3D 11 | OpenGL | Vulkan |
|-----|-------------|--------|--------|
| Глубина | 0..1 | −1..1 (сжимается `glClipControl`) | 0..1 |
| Матрицы в шейдере | транспонируются бэкендом | column-major как есть | column-major как есть |
| Порядок обхода | задняя грань = по часовой | задняя = против часовой | задняя = против часовой |
| Цель кадра | RTV цепочки | FBO 0 | изображение цепочки |
| Униформа | cbuffer b0, `WRITE_DISCARD` | UBO + `glBindBufferRange` | UBO + dynamic offset |
| Вершинные атрибуты | input layout | состояние VAO | `VkVertexInputAttributeDescription` |
| Патчи тесселяции | `D3D11_PRIMITIVE_TOPOLOGY_N_CONTROL_POINT_PATCHLIST` = 32 + N | `glPatchParameteri(GL_PATCH_VERTICES)` | `VkPipelineTessellationStateCreateInfo` |
| Уровень в буфере обмена | `loadOp CLEAR/LOAD` | — | два прохода: с очисткой и без |

## Грабли, на которые уже наступили

Записано, чтобы не повторять: каждая строка стоила отладки.

* **Номера методов COM нельзя брать по памяти.** У `ID3D11Device` hull-шейдер
  создаётся слотом 16, domain — 17, а у контекста `HSSetShader` — слот 60,
  `DSSetShader` — 64. Ошибка в номере не падает: вызов возвращает `S_FALSE`
  и пустой указатель, а кадр просто остаётся пустым.
* **`D3D11_PRIMITIVE_TOPOLOGY_N_CONTROL_POINT_PATCHLIST` = 32 + N.** Значение
  33 — это патч из *одной* точки, а не из трёх.
* **Hull-шейдер читает cbuffer только после явной привязки.**
  `VSSetConstantBuffers` и `PSSetConstantBuffers` его не покрывают: нужны
  `HSSetConstantBuffers` и `DSSetConstantBuffers`.
* **Вход hull-шейдера должен повторять выход вершинного, включая
  `SV_POSITION`.**
* **Смещение блока униформы обязано быть кратно
  `GL_UNIFORM_BUFFER_OFFSET_ALIGNMENT`** (у NVIDIA — 256, а не 16).
* **`VkAttachmentDescription.storeOp` для глубины должен быть `STORE`**, если
  проходов в кадре несколько: с `DONT_CARE` драйвер вправе выбросить
  содержимое, и следующий проход прочитает мусор.
* **Vulkan грузит пиксели только командой.** `createTexture` с данными должен
  сам записать копирование во временный командный буфер и дождаться его.
* **glslang на этой машине не пишет в `examples/`** — только во временный
  каталог с последующим копированием. Так и делает `nimble shaders`.
* **Обычный ORC не потокобезопасен** — для многопоточных примеров нужен
  `--mm:atomicArc`.
* **Bitblt-модель цепочки обмена держит системную копию буферов.** Стояло
  `desc.SwapEffect = 1`, то есть `DXGI_SWAP_EFFECT_SEQUENTIAL` (комментарий
  при этом обещал DISCARD). В bitblt-модели (DISCARD и SEQUENTIAL) DXGI
  хранит копию каждого буфера в системной памяти — она нужна Present'у на
  случай несовпадения формата. При `ResizeBuffers` на каждой смене размера
  окна копия выделялась заново и не возвращалась: 35 МБ на цикл
  «развернуть/вернуть» в 1920x1017 и до 150 МБ за десяток ресайзов. Модель
  `DXGI_SWAP_EFFECT_FLIP_DISCARD` отдаёт буфер напрямую, копии нет — тот же
  цикл стал стоить 1.6 МБ. Правило общее: **числовые константы DXGI нельзя
  писать числом**, только именем из `d3d_core`.
* **Утечка при ресайзе видна только в приватных страницах.** Рабочий набор
  (`WorkingSet64`) после `TrimProcessWorkingSet` падает до нуля, а
  `PrivateMemorySize64` держит всё; `memoryStats` при этом показывает
  неизменные 4 объекта, потому что цепочка обмена в реестр не попадает.
  Меру утечки даёт только приватная память, а не «память процесса» из
  диспетчера задач.

## Требования

- Nim 2.2.12 или новее
- Windows (Direct3D 11 и Vulkan-Win32; OpenGL работает и на других ОС)
- Драйвер с OpenGL 4.3+ и/или Vulkan 1.0+
- Для тесселяции: Direct3D 11, OpenGL 4.0+ или Vulkan 1.0 (везде есть)
