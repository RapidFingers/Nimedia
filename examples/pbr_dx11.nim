## Сцена PBR: деревянный кубик стоит на каменной платформе.
##
## Бэкенд выбирается при компиляции; пример написан на HLSL и поэтому
## собирается только с Direct3D 11 (он же по умолчанию на Windows):
##
##   nim c -d:d3d11 ...   # или просто nim c, если nim.cfg подставил d3d11
##
## Что показано:
##
## * материалы — картинками, а не константами: albedo (sRGB), карта нормалей
##   в тангент-пространстве и ORM (R — AO, G — roughness, B — metallic);
##   освещение считается по модели Кука-Торранса с GGX;
## * тень — отдельным проходом: сцена рисуется из точки солнца в карту
##   глубины, а пиксельный шейдер сравнивает глубину фрагмента с картой;
## * камера — мышь с зажатой левой кнопкой вращает, колесо приближает,
##   Esc закрывает окно.
##
## Сборка и запуск:
##
##   nim c -d:d3d11 --path:src --path:../NimWindow/src ^
##       -o:build/pbr_dx11.exe examples/pbr_dx11.nim
##   build/pbr_dx11.exe
##
## Текстуры генерируются в коде (examples/pbr_common.nim), поэтому примеру не
## нужны файлы ассетов. Шейдеры компилируются во время работы: d3dcompiler_47
## входит в состав Windows.

import nimwindow
import nimmedia
import pbr_common

when not defined(windows):
  {.error: "Direct3D 11 доступен только на Windows".}

const
  WindowWidth = 1280
  WindowHeight = 800

proc main() =
  let win = newWindow("Nimedia · Direct3D 11 · PBR", WindowWidth, WindowHeight)
  defer: win.destroy()

  let device = newDevice(win.nativeWindow())
  defer: device.close()

  var scene = newPbrScene(device)
  # Заметный наклон сверху: с уровня стола платформа видна под острым углом,
  # и тень на ней читается хуже.
  var camera = orbit(target = vec3(0.0'f32, 0.7'f32, 0.0'f32),
                     yaw = radians(35.0'f32), pitch = radians(27.0'f32),
                     distance = 8.0'f32)
  var cb = device.newCommandBuffer("pbr")

  proc draw(time: float32) =
    camera.drag(win)
    let target = device.beginFrame()
    scene.render(cb, target, device.depthTarget, camera, time)
    device.submit(cb)
    device.endFrame()

  echo "Direct3D 11 · ", device.gpu
  echo "ЛКМ — вращение камеры, колесо — наезд, Esc — выход"
  runLoop(win, device, "Direct3D 11 · PBR · " & device.gpu, draw)

when isMainModule:
  main()
