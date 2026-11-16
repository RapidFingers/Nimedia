## Телевизор: на экране вращается текстурированный кубик.
##
## Бэкенд выбирается при компиляции; пример написан на HLSL и поэтому
## собирается только с Direct3D 11 (он же по умолчанию на Windows).
##
## Главное здесь — рендер в текстуру. Кадр собирается из двух проходов:
##
## 1. кубик рисуется в отдельную текстуру (screenTarget, 1024x1024);
## 2. телевизор рисуется в окно, и эта текстура натягивается на плоскость
##    экрана.
##
## Поэтому содержимое экрана — не анимация текстуры, а настоящая сцена: её
## можно заменить на что угодно (отражение комнаты, другую камеру), и шейдер
## телевизора об этом не узнает.
##
## Сборка и запуск:
##
##   nim c -d:d3d11 --path:src --path:../NimWindow/src ^
##       -o:build/tv_dx11.exe examples/tv_dx11.nim
##   build/tv_dx11.exe
##
## Текстуры корпуса и кубика генерируются в коде (examples/demo_common.nim),
## поэтому примеру не нужны файлы ассетов.

import nimwindow
import nimmedia
import tv_common

when not defined(windows):
  {.error: "Direct3D 11 доступен только на Windows".}

const
  WindowWidth = 1280
  WindowHeight = 800

proc main() =
  let win = newWindow("Nimedia · Direct3D 11 · TV", WindowWidth, WindowHeight)
  defer: win.destroy()

  let device = newDevice(win.nativeWindow())
  defer: device.close()

  var scene = newTvScene(device)
  # Телевизор стоит на полу, центр корпуса — на высоте TvLift. Камера
  # смотрит чуть сверху: так видно и экран, и подставку.
  var camera = orbit(target = vec3(0.0'f32, 1.15'f32, 0.0'f32),
                     yaw = radians(24.0'f32), pitch = radians(12.0'f32),
                     distance = 6.4'f32)
  var cb = device.newCommandBuffer("tv")

  proc draw(time: float32) =
    camera.drag(win)
    let target = device.beginFrame()
    scene.renderTv(cb, target, device.depthTarget, camera, time)
    device.submit(cb)
    device.endFrame()

  echo "Direct3D 11 · ", device.gpu
  echo "ЛКМ — вращение камеры, колесо — наезд, Esc — выход"
  runLoop(win, device, "Direct3D 11 · TV · " & device.gpu, draw)

when isMainModule:
  main()
