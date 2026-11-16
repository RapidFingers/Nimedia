## Nimedia — низкоуровневая графическая библиотека для 2D/3D на шейдерах.
##
## Публичный API: устройство, ресурсы, графический конвейер, командный буфер,
## рендер в текстуру, scissor, тесселяция.
##
##   import nimmedia
##
##   let device = newDevice(NativeWindow(handle: win.hwnd, hdc: win.hdc,
##                                       width: 960, height: 640), akOpenGL)
##   var cb = device.newCommandBuffer()
##   let target = device.beginFrame()
##   cb.beginPass(target, device.depthTarget)
##   cb.bindPipeline(pipeline)
##   cb.bindVertexBuffer(mesh)
##   cb.bindIndexBuffer(indices)
##   cb.setUniform(uniforms)
##   cb.setTexture(tex, sampler)
##   cb.drawIndexed(36)
##   cb.endPass()
##   device.submit(cb)
##   device.endFrame()
##
## Модуль реэкспортирует всё, что нужно приложению; бэкенды импортировать
## не нужно. Математика (Vec3, Mat4, perspective, lookAt) живёт в gfx/math
## и тоже доступна через этот импорт.

import gfx/types
import gfx/math
import gfx/api
import gfx/commands

export types, math, api, commands
