## Выбор графического бэкенда — условной компиляцией.
##
## В сборку попадает ровно один бэкенд. Какой именно, решается на этапе
## компиляции, а не в рантайме:
##
##   nim c -d:d3d11   main.nim   # Direct3D 11 (по умолчанию на Windows)
##   nim c -d:vulkan  main.nim   # Vulkan
##   nim c -d:opengl  main.nim   # OpenGL
##
## Почему так, а не перечислением в рантайме: бэкенды — это сотни килобайт
## исходника и загрузчик конкретного API (d3dcompiler, vulkan-1.dll, opengl32).
## Держать их все в одной сборке незачем — приложение всё равно рисует одним
## API всю жизнь. Условная компиляция заодно убирает из бинарника код,
## который в этой сборке не выполнится никогда.
##
## Модуль — единственное место в Nimedia, которое знает о конкретных
## реализациях. Публичный слой (gfx/api, gfx/commands) работает с
## BackendDevice и о выбранном API не спрашивает.

import gfx/types
import gfx/backend

# ---------------------------------------------------------------------------
# Какой бэкенд собираем
# ---------------------------------------------------------------------------
#
# Флаги взаимоисключающие: две реализации сразу в одной сборке бессмысленны,
# и об этой ошибке лучше сказать при компиляции, чем получить невнятную
# ошибку линковки.

const
  BackendD3D11* = defined(d3d11)
  BackendVulkan* = defined(vulkan)
  BackendOpenGL* = defined(opengl)

when not (BackendD3D11 or BackendVulkan or BackendOpenGL):
  {.error: "Nimedia: не выбран графический бэкенд. " &
           "Укажите один из флагов: -d:d3d11, -d:vulkan или -d:opengl " &
           "(на Windows по умолчанию подставляется -d:d3d11 из nim.cfg).".}

when (ord(BackendD3D11) + ord(BackendVulkan) + ord(BackendOpenGL)) > 1:
  {.error: "Nimedia: выбрано несколько графических бэкендов сразу. " &
           "Оставьте ровно один из флагов: -d:d3d11, -d:vulkan или -d:opengl.".}

# ---------------------------------------------------------------------------
# Реализация
# ---------------------------------------------------------------------------

when BackendD3D11:
  when not defined(windows):
    {.error: "Nimedia: бэкенд Direct3D 11 доступен только на Windows.".}
  import ./d3d11/backend as selected

elif BackendVulkan:
  import ./vulkan/backend as selected

else:
  import ./opengl/backend as selected

const SelectedApi* = (when BackendD3D11: akDirect3D11
                     elif BackendVulkan: akVulkan
                     else: akOpenGL)
  ## Значение ApiKind, соответствующее выбранному при компиляции бэкенду.
  ##
  ## Нужно для информационных полей (device.api, device.info.api): в
  ## сборке всегда ровно один API, и это его имя.

when BackendD3D11:
  type SelectedBackend* = selected.D3DBackend
elif BackendVulkan:
  type SelectedBackend* = selected.VkBackend
else:
  type SelectedBackend* = selected.GlBackend
  ## Конкретный тип устройства этой сборки.
  ##
  ## Нужен там, где требуются возможности, которых нет в общем
  ## BackendDevice, — например, проверка наличия драйвера до создания
  ## устройства. В обычном коде достаточно BackendDevice.

# ---------------------------------------------------------------------------
# Фабрика
# ---------------------------------------------------------------------------

proc createBackend*(window: NativeWindow;
                    options: DeviceOptions): BackendDevice =
  ## Создаёт устройство выбранного при компиляции API.
  ##
  ## Вызывается из newDevice; приложению эта процедура не нужна.
  when BackendD3D11:
    selected.newD3D11Backend(window, options)
  elif BackendVulkan:
    selected.newVulkanBackend(window, options)
  else:
    selected.newOpenGLBackend(window, options)
