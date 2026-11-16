## OpenGL 4.5 (core) бэкенд Nimedia.
##
## В отличие от Direct3D 11 и Vulkan, у OpenGL нет ни объектов «проход
## рендера», ни неизменяемых пайплайнов: состояние живёт в контексте, а
## программа-шейдер — отдельный объект. Бэкенд раскладывает PipelineDesc по
## вызовам glEnable/glDepthFunc/glCullFace при привязке пайплайна и держит
## один VAO на всё приложение: атрибуты перенастраиваются на каждом draw.
##
## Что где лежит:
##
## * uniform-блок (std140) — один большой буфер, в который каждый кадр
##   пишутся блоки подряд; на draw нужный диапазон привязывается через
##   glBindBufferRange к точке 0. Так не нужно пересоздавать буфер на
##   каждую команду setUniform;
## * текстуры — обычные GL-текстуры, цели рендера получают фреймбуфер при
##   первом использовании;
## * буфер обмена — фреймбуфер 0 (окно), глубина — буфер глубины окна,
##   который создаётся вместе с пиксельным форматом в newGlContext.

import std/strutils

import nimwindow

import opengl/opengl_core
import gfx/types
import gfx/backend

type
  GlBuffer* = ref object of RootObj
    id*: GLuint
    kind*: BufferKind
    size*: int

  GlTexture* = ref object of RootObj
    id*: GLuint
    fbo*: GLuint
      ## Фреймбуфер для цели рендера; 0 — текстура только для выборки.
    depthId*: GLuint
      ## Рендербуфер глубины, если текстура — цель рендера с глубиной.
    colorRb*: GLuint
      ## Цветовой рендербуфер мультисэмплинговой цели.
    depthRb*: GLuint
      ## Рендербуфер глубины мультисэмплинговой цели.

  GlSampler* = ref object of RootObj
    desc*: SamplerDesc

  GlShader* = ref object of RootObj
    id*: GLuint
    stage*: ShaderStage

  GlPipeline* = ref object of RootObj
    program*: GLuint
    desc*: PipelineDesc
    patchControlPoints*: int

  GlBackend* = ref object of BackendDevice
    ctx*: GlContext
    window*: NativeWindow
    vao*: GLuint
      ## Один VAO на всё: core-профиль требует привязанный VAO даже для
      ## glDrawArrays, а атрибуты всё равно перенастраиваются на каждой
      ## команде привязки вершинного буфера.
    uniformBuffer*: GLuint
    uniformCapacity*: int
    uniformOffset*: int
      ## Сколько байт uniform-буфера занято в текущем кадре.
    uniformDirty*: bool
    uniformAlignment*: int
      ## Требуемое выравнивание смещения блока униформы: спрашивается у
      ## драйвера (GL_UNIFORM_BUFFER_OFFSET_ALIGNMENT), у NVIDIA это 256.
    currentUniformOffset*: int
    currentUniformSize*: int
    currentPipeline*: GlPipeline
    currentVertexBuffers*: array[2, GlBuffer]
      ## Привязанные вершинные буферы по слотам: 0 — геометрия, 1 —
      ## инстансы. Держатся оба, потому что инстансный поток не должен
      ## теряться при смене геометрии: команды приходят парами и порядок
      ## между ними для приложения не важен.
    vertexBufferOffsets*: array[2, int]
      ## Байтовое смещение привязки каждого слота. У GL нет привязки
      ## буфера с диапазоном для ARRAY_BUFFER, поэтому смещение
      ## прибавляется к смещению атрибута в glVertexAttribPointer.
    currentTexture*: array[4, GlTexture]
    currentSampler*: array[4, GlSampler]
    drawFbo*: GLuint
      ## Куда сейчас идёт рисование: 0 — окно.
    targetDepth*: GlTexture
    clearDepthValue*: float32
    scissorEnabled*: bool

const
  GL_DEPTH_COMPONENT32F = 0x8CAC'u32
  GL_DEPTH24_STENCIL8 = 0x88F0'u32
  GL_READ_FRAMEBUFFER = 0x8CA8'u32
  GL_DRAW_FRAMEBUFFER = 0x8CA9'u32
  GL_RENDERBUFFER = 0x8D41'u32
  GL_COLOR_ATTACHMENT0 = 0x8CE0'u32
  GL_NEAREST = 0x2600'u32
  GL_DEPTH_STENCIL = 0x84F9'u32
  GL_UNSIGNED_INT_24_8 = 0x84FA'u32
  GL_STENCIL_TEST = 0x0B90'u32
  GL_STENCIL_BUFFER_BIT = 0x00000400'u32
  GL_KEEP = 0x1E00'u32
  GL_ZERO = 0'u32
  GL_REPLACE = 0x1E01'u32
  GL_INCR_WRAP = 0x8507'u32
  GL_DECR_WRAP = 0x8508'u32
  GL_INVERT = 0x150A'u32
  GL_INCR = 0x1E02'u32
  GL_DECR = 0x1E03'u32
  GL_ALWAYS = 0x0207'u32
  GL_NEVER = 0x0200'u32
  GL_LESS = 0x0201'u32
  GL_EQUAL = 0x0202'u32
  GL_LEQUAL = 0x0203'u32
  GL_GREATER = 0x0204'u32
  GL_NOTEQUAL = 0x0205'u32
  GL_GEQUAL = 0x0206'u32
  GL_FRONT_AND_BACK = 0x0408'u32
  GL_FRONT = 0x0404'u32
  GL_BACK = 0x0405'u32
  GL_DEPTH_COMPONENT24 = 0x81A6'u32
  GL_TEXTURE_MAX_LEVEL = 0x813D'u32
  GL_CLIP_CONTROL = 0x0BA7'u32
  GLZ_ZERO_TO_ONE = 0x935F'u32
    ## GL_ZERO_TO_ONE: глубина 0..1 вместо -1..1.
  GL_NEGATIVE_ONE_TO_ONE = 0x935E'u32
  GL_LOWER_LEFT = 0x8CA1'u32
  GL_UNIFORM_BUFFER_OFFSET_ALIGNMENT = 0x8A34'u32
  GL_PATCH_VERTICES = 0x8E72'u32
  GL_PATCHES = 0x000E'u32
  GL_TESS_CONTROL_SHADER = 0x8E88'u32
  GL_TESS_EVALUATION_SHADER = 0x8E87'u32
  GL_UNIFORM_BUFFER_SIZE = 0x8A34'u32

var
  ## glClipControl появился в 4.5 и в расширении ARB_clip_control. Без него
  ## глубина из [0, 1] растягивается в [-1, 1]: картинка верная, но точность
  ## буфера глубины расходуется вдвое. Поэтому функцию берём, если она есть.
  glClipControlProc: proc(origin: GLenum; depth: GLenum) {.stdcall.}
  clipControlResolved = false

var
  ## glPatchParameteri нужен только пайплайнам с ptPatchList. Берём его так
  ## же, как glClipControl: через WGL, а при неудаче — из opengl32.dll.
  glPatchParameteriProc: proc(mode: GLenum; value: GLint) {.stdcall.}
  patchResolved = false

proc resolvePatchParameteri() =
  if patchResolved: return
  patchResolved = true
  let p = addressOf("glPatchParameteri")
  if cast[int](p) > 3:
    glPatchParameteriProc = cast[proc(mode: GLenum; value: GLint) {.stdcall.}](p)

proc glPatchParameteri(mode: GLenum; value: GLint) =
  resolvePatchParameteri()
  if glPatchParameteriProc != nil:
    glPatchParameteriProc(mode, value)
  else:
    raise newException(GraphicsError,
      "OpenGL: драйвер не дал glPatchParameteri — тесселяция недоступна")

proc resolveClipControl() =
  ## Адрес glClipControl берётся так же, как в opengl_core: сначала
  ## расширение через WGL, затем ядро из opengl32.dll.
  if clipControlResolved: return
  clipControlResolved = true
  var p = addressOf("glClipControl")
  if cast[int](p) > 3:
    glClipControlProc = cast[proc(origin: GLenum; depth: GLenum) {.stdcall.}](p)
# ---------------------------------------------------------------------------
# Вспомогательные преобразования
# ---------------------------------------------------------------------------

proc glInternalFormat(format: TextureFormat): GLint =
  ## BGRA в OpenGL 4.5 есть (GL_BGRA8_EXT), но нужен только для готовых
  ## пикселей; приложение всегда даёт RGBA, поэтому внутренний формат для
  ## tfBGRA8 остаётся RGBA8.
  result =
    case format
    of tfRGBA8: GLint(GL_RGBA8)
    of tfBGRA8: GLint(GL_RGBA8)
    of tfRGBA8Srgb: 0x8C43'i32 # GL_SRGB8_ALPHA8
    of tfDepth32: GLint(GL_DEPTH_COMPONENT32F)
    of tfDepth24Stencil8: GLint(GL_DEPTH24_STENCIL8)

proc glFormat(format: TextureFormat): GLenum =
  ## Формат пикселей во входных данных.
  case format
  of tfDepth32: GL_DEPTH_COMPONENT24
  of tfDepth24Stencil8: GL_DEPTH_STENCIL
  else: GL_RGBA

proc glType(format: TextureFormat): GLenum =
  case format
  of tfDepth32: GL_FLOAT
  of tfDepth24Stencil8: GL_UNSIGNED_INT_24_8
  else: GL_UNSIGNED_BYTE

proc glShaderKind(stage: ShaderStage): GLenum =
  case stage
  of ssVertex: GL_VERTEX_SHADER
  of ssFragment: GL_FRAGMENT_SHADER
  of ssHull: GL_TESS_CONTROL_SHADER
  of ssDomain: GL_TESS_EVALUATION_SHADER
  else:
    raise newException(GraphicsError,
      "OpenGL: стадия " & $stage & " не поддерживается бэкендом")

proc glTopology(topology: PrimitiveTopology): GLenum =
  result =
    case topology
    of ptTriangleList: GL_TRIANGLES
    of ptTriangleStrip: GL_TRIANGLE_STRIP
    of ptLineList: GL_LINES
    of ptPointList: GL_POINTS
    of ptPatchList: GL_PATCHES

proc glStencilOpCode(op: StencilOp): GLenum =
  ## Операция над трафаретом в терминах OpenGL.
  case op
  of soKeep: GL_KEEP
  of soZero: GL_ZERO
  of soReplace: GL_REPLACE
  of soIncrSat: GL_INCR
  of soDecrSat: GL_DECR
  of soInvert: GL_INVERT

proc glCompare(op: CompareOp): GLenum =
  result =
    case op
    of coNever: 0x0200'u32        # GL_NEVER
    of coLess: 0x0201'u32         # GL_LESS
    of coEqual: 0x0202'u32        # GL_EQUAL
    of coLessEqual: 0x0203'u32    # GL_LEQUAL
    of coGreater: 0x0204'u32      # GL_GREATER
    of coNotEqual: 0x0205'u32     # GL_NOTEQUAL
    of coGreaterEqual: 0x0206'u32 # GL_GEQUAL
    of coAlways: 0x0207'u32       # GL_ALWAYS

proc glAttrType(format: VertexFormat): (GLint, GLenum) =
  ## (число компонент, тип) для glVertexAttribPointer.
  result =
    case format
    of vfFloat1: (GLint(1), GL_FLOAT)
    of vfFloat2: (GLint(2), GL_FLOAT)
    of vfFloat3: (GLint(3), GL_FLOAT)
    of vfFloat4: (GLint(4), GL_FLOAT)

proc glAddress(mode: AddressMode): GLenum =
  ## Режим адресации GLSL для сэмплера.
  case mode
  of amClampToEdge: GL_CLAMP_TO_EDGE
  of amRepeat: GL_REPEAT
  of amMirror: GL_MIRRORED_REPEAT

proc glCheckError(where: string) =
  ## Проверяет очередь ошибок и бросает исключение с контекстом.
  ##
  ## Проверка стоит один вызов на команду: этого достаточно, чтобы поймать
  ## ошибку там, где она возникла, а не через сотню кадров.
  let err = glGetError()
  if err != GL_NO_ERROR:
    raise newException(GraphicsError,
      "OpenGL: ошибка 0x" & toHex(err, 4) & " в " & where)

# ---------------------------------------------------------------------------
# Создание устройства
# ---------------------------------------------------------------------------

proc newOpenGLBackend*(window: NativeWindow; options: DeviceOptions): BackendDevice =
  ## Создаёт контекст OpenGL 4.3 и всё, что нужно для кадров.
  let backend = GlBackend(api: akOpenGL, width: window.width,
                          height: window.height)
  backend.window = window
  backend.uniformCapacity = 64 * 1024
  backend.uniformsPerFrame = 8
  backend.info = DeviceInfo(api: akOpenGL)

  let nimWindow = Window(title: "Nimedia", width: window.width,
                         height: window.height, hwnd: window.handle,
                         hdc: window.hdc)
  backend.ctx = createGl43Context(nimWindow)
  # Адреса функций драйвер отдаёт только после того, как контекст создан и
  # сделан текущим: до этого wglGetProcAddress возвращает не адреса, а мусор.
  loadGlFunctions()
  loadGl43(core = true)
  if options.debugLayer:
    discard
  backend.info.apiVersion = glGetString(GL_VERSION)
  backend.info.name = glGetString(GL_RENDERER)
  backend.info.driverVersion = glGetString(0x1F00'u32) # GL_VENDOR

  backend.vao = 0
  glGenVertexArrays(1, addr backend.vao)
  glBindVertexArray(backend.vao)
  glCheckError("создание VAO")

  glGenBuffers(1, addr backend.uniformBuffer)
  glBindBuffer(GL_UNIFORM_BUFFER, backend.uniformBuffer)
  glBufferData(GL_UNIFORM_BUFFER, GLsizeiptr(backend.uniformCapacity), nil,
               GL_DYNAMIC_DRAW)
  glBindBuffer(GL_UNIFORM_BUFFER, 0)
  glCheckError("создание uniform-буфера")

  # Выравнивание смещения блока униформы задаёт драйвер: у NVIDIA это 256
  # байт, у Intel и AMD может быть меньше. Спрашиваем до первого кадра,
  # чтобы невыровненный glBindBufferRange не дал GL_INVALID_VALUE.
  backend.uniformAlignment = max(16, int(glGetInt(GL_UNIFORM_BUFFER_OFFSET_ALIGNMENT)))

  # glClipControl спрашиваем только у контекста 4.5+: wglGetProcAddress
  # отдаёт адрес этой функции и для 4.3, но вызов на 4.3 возвращает
  # GL_INVALID_ENUM, и дальше очередь ошибок GL ломает все проверки.
  if backend.ctx.major > 4 or (backend.ctx.major == 4 and backend.ctx.minor >= 5):
    resolveClipControl()
    if glClipControlProc != nil:
      # Нулевая глубина у ближней плоскости: так проекция из gfx/math
      # (сделанная под Direct3D/Vulkan) работает в OpenGL без переделок.
      glClipControlProc(GL_LOWER_LEFT, GLZ_ZERO_TO_ONE)

  result = backend
# ---------------------------------------------------------------------------
# Кадр
# ---------------------------------------------------------------------------

method resize*(b: GlBackend; width, height: int32) =
  let gl = GlBackend(b)
  gl.width = width
  gl.height = height

method beginFrame*(b: GlBackend): Texture =
  let gl = GlBackend(b)
  gl.uniformOffset = 0
  gl.uniformDirty = true
  gl.drawFbo = 0
  gl.scissorEnabled = false
  glDisable(GL_SCISSOR_TEST)
  gl.drawCalls = 0
  gl.triangles = 0
  glViewport(0, 0, gl.width, gl.height)
  var tex = Texture(device: nil, width: gl.width, height: gl.height,
                    format: tfRGBA8, usage: {tuRenderTarget}, mipLevels: 1,
                    name: "swapchain", isBackbuffer: true, impl: nil)
  result = tex

method frameDepth*(b: GlBackend): Texture =
  ## У окна нет отдельной текстуры глубины, которую можно было бы отдать
  ## приложению: буфер глубины создан вместе с пиксельным форматом и живёт
  ## внутри контекста. Поэтому для главной цели возвращается nil, а бэкенд
  ## очищает глубину окна сам.
  nil

method endFrame*(b: GlBackend; present: PresentParams) =
  let gl = GlBackend(b)
  glFinish()
  gl.ctx.swapBuffers()

# ---------------------------------------------------------------------------
# Ресурсы
# ---------------------------------------------------------------------------

method createBufferImpl*(b: GlBackend; buffer: Buffer; data: pointer;
                         size: int; usage: BufferUsage): RootRef =
  let gl = GlBackend(b)
  var id: GLuint = 0
  glGenBuffers(1, addr id)
  let target =
    case buffer.kind
    of bkVertex: GL_ARRAY_BUFFER
    of bkIndex: GL_ELEMENT_ARRAY_BUFFER
    of bkUniform: GL_UNIFORM_BUFFER
  glBindBuffer(target, id)
  glBufferData(target, GLsizeiptr(size), data,
               if usage == buDynamic: GL_DYNAMIC_DRAW else: GL_STATIC_DRAW)
  glBindBuffer(target, 0)
  glCheckError("создание буфера")
  result = GlBuffer(id: id, kind: buffer.kind, size: size)

method updateBufferImpl*(b: GlBackend; buffer: Buffer; data: pointer;
                         size, offset: int) =
  let gl = GlBackend(b)
  let impl = GlBuffer(buffer.impl)
  let target =
    case impl.kind
    of bkVertex: GL_ARRAY_BUFFER
    of bkIndex: GL_ELEMENT_ARRAY_BUFFER
    of bkUniform: GL_UNIFORM_BUFFER
  glBindBuffer(target, impl.id)
  glBufferSubData(target, GLintptr(offset), GLsizeiptr(size), data)
  glBindBuffer(target, 0)
  glCheckError("обновление буфера")

method createTextureImpl*(b: GlBackend; texture: Texture; data: pointer;
                          rowPitch: int): RootRef =
  let gl = GlBackend(b)
  var impl = GlTexture()
  # Мультисэмплинговая цель в OpenGL — это не текстура, а фреймбуфер из
  # рендербуферов: у текстуры с выборками несколько значений на пиксель, и
  # после сведения она всё равно нужна обычной. Поэтому здесь создаётся
  # фреймбуфер с рендербуферами, а blit переносит результат в цель.
  if texture.samples > 1:
    glGenRenderbuffers(1, addr impl.colorRb)
    glBindRenderbuffer(GL_RENDERBUFFER, impl.colorRb)
    glRenderbufferStorageMultisample(GL_RENDERBUFFER, GLsizei(texture.samples),
                                     GLuint(glInternalFormat(texture.format)),
                                     GLsizei(texture.width),
                                     GLsizei(texture.height))
    glBindRenderbuffer(GL_RENDERBUFFER, 0)
    if texture.format.isDepthFormat:
      glGenRenderbuffers(1, addr impl.depthRb)
      glBindRenderbuffer(GL_RENDERBUFFER, impl.depthRb)
      glRenderbufferStorageMultisample(GL_RENDERBUFFER,
                                       GLsizei(texture.samples),
                                       GLuint(glInternalFormat(texture.format)),
                                       GLsizei(texture.width),
                                       GLsizei(texture.height))
      glBindRenderbuffer(GL_RENDERBUFFER, 0)
    glGenFramebuffers(1, addr impl.fbo)
    glBindFramebuffer(GL_FRAMEBUFFER, impl.fbo)
    if texture.format.isDepthFormat:
      glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT,
                                GL_RENDERBUFFER, impl.depthRb)
    else:
      glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                                GL_RENDERBUFFER, impl.colorRb)
    let msStatus = glCheckFramebufferStatus(GL_FRAMEBUFFER)
    glBindFramebuffer(GL_FRAMEBUFFER, 0)
    if msStatus != GL_FRAMEBUFFER_COMPLETE:
      raise newException(GraphicsError,
        "OpenGL: мультисэмплинговый фреймбуфер неполон (0x" &
        toHex(msStatus, 4) & ")")
    glCheckError("создание мультисэмплинговой цели")
    return impl

  glGenTextures(1, addr impl.id)
  glBindTexture(GL_TEXTURE_2D, impl.id)
  let levels = GLint(texture.mipLevels)
  var empty = data
  if empty == nil:
    glTexImage2D(GL_TEXTURE_2D, 0, glInternalFormat(texture.format),
                 GLsizei(texture.width), GLsizei(texture.height), 0,
                 glFormat(texture.format), glType(texture.format), nil)
  else:
    glPixelStore(GL_UNPACK_ALIGNMENT, 1)
    glTexImage2D(GL_TEXTURE_2D, 0, glInternalFormat(texture.format),
                 GLsizei(texture.width), GLsizei(texture.height), 0,
                 glFormat(texture.format), glType(texture.format), data)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAX_LEVEL, levels - 1)
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GLint(GL_LINEAR))
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GLint(GL_LINEAR))
  glBindTexture(GL_TEXTURE_2D, 0)

  if tuRenderTarget in texture.usage or tuDepthStencil in texture.usage:
    glGenFramebuffers(1, addr impl.fbo)
    glBindFramebuffer(GL_FRAMEBUFFER, impl.fbo)
    if texture.format.isDepthFormat:
      glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D,
                             impl.id, 0)
    else:
      glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D,
                             impl.id, 0)
    let status = glCheckFramebufferStatus(GL_FRAMEBUFFER)
    glBindFramebuffer(GL_FRAMEBUFFER, 0)
    if status != GL_FRAMEBUFFER_COMPLETE:
      raise newException(GraphicsError,
        "OpenGL: фреймбуфер текстуры неполон (0x" & toHex(status, 4) & ")")
  glCheckError("создание текстуры")
  result = impl

method updateTextureImpl*(b: GlBackend; texture: Texture; data: pointer;
                          rowPitch: int) =
  let gl = GlBackend(b)
  let impl = GlTexture(texture.impl)
  glBindTexture(GL_TEXTURE_2D, impl.id)
  glPixelStore(GL_UNPACK_ALIGNMENT, 1)
  glTexImage2D(GL_TEXTURE_2D, 0, glInternalFormat(texture.format),
               GLsizei(texture.width), GLsizei(texture.height), 0,
               glFormat(texture.format), glType(texture.format), data)
  glBindTexture(GL_TEXTURE_2D, 0)
  glCheckError("обновление текстуры")

method createSamplerImpl*(b: GlBackend; desc: SamplerDesc): RootRef =
  ## В OpenGL 4.5 сэмплер — объект, как в Vulkan. Его состояние
  ## применяется при glBindSampler, а не при выборке из текстуры.
  result = GlSampler(desc: desc)

method destroyBufferImpl*(b: GlBackend; buffer: Buffer) =
  if buffer.impl == nil: return
  var id = GlBuffer(buffer.impl).id
  glDeleteBuffers(1, addr id)

method destroyTextureImpl*(b: GlBackend; texture: Texture) =
  if texture.impl == nil: return
  let impl = GlTexture(texture.impl)
  if impl.fbo != 0:
    var fbo = impl.fbo
    glDeleteFramebuffers(1, addr fbo)
  if impl.id != 0:
    var id = impl.id
    glDeleteTextures(1, addr id)
# ---------------------------------------------------------------------------
# Шейдеры
# ---------------------------------------------------------------------------

proc shaderLog(id: GLuint; isProgram: bool): string =
  var length: GLint = 0
  var buffer = newString(4096)
  if isProgram:
    glGetProgramiv(id, GL_INFO_LOG_LENGTH, addr length)
    if length <= 0: return ""
    glGetProgramInfoLog(id, GLsizei(buffer.len), nil, cstring(buffer))
  else:
    glGetShaderiv(id, GL_INFO_LOG_LENGTH, addr length)
    if length <= 0: return ""
    glGetShaderInfoLog(id, GLsizei(buffer.len), nil, cstring(buffer))
  result = ""
  for i in 0 ..< min(int(length), buffer.len):
    if buffer[i] != '\0': result.add buffer[i]

method createShaderImpl*(b: GlBackend; code: ShaderCode): RootRef =
  let gl = GlBackend(b)
  let kind = glShaderKind(code.stage)
  let id = glCreateShader(kind)
  var source = code.source
  var ptrs = [cstring(source)]
  glShaderSource(id, 1, addr ptrs[0], nil)
  glCompileShader(id)
  var status: GLint = 0
  glGetShaderiv(id, GL_COMPILE_STATUS, addr status)
  if status == 0:
    let log = shaderLog(id, false)
    glDeleteShader(id)
    raise newException(GraphicsError,
      "OpenGL: шейдер " & code.path & " (" & $code.stage & ") не собрался:\n" & log)
  glCheckError("компиляция шейдера " & code.path)
  result = GlShader(id: id, stage: code.stage)

method destroyShaderImpl*(b: GlBackend; shader: Shader) =
  if shader.impl == nil: return
  var id = GlShader(shader.impl).id
  if id != 0: glDeleteShader(id)

proc vertexAttribLocation(layout: VertexLayout; index: int): int =
  ## location атрибута в GLSL совпадает с его номером в VertexLayout.
  index

method createPipelineImpl*(b: GlBackend; desc: PipelineDesc;
                           impls: seq[RootRef]): RootRef =
  let gl = GlBackend(b)
  let program = glCreateProgram()
  var shaders: seq[GLuint]
  for item in impls:
    let shader = GlShader(item)
    glAttachShader(program, shader.id)
    shaders.add shader.id
  glLinkProgram(program)
  var status: GLint = 0
  glGetProgramiv(program, GL_LINK_STATUS, addr status)
  if status == 0:
    let log = shaderLog(program, true)
    glDeleteProgram(program)
    raise newException(GraphicsError,
      "OpenGL: программа «" & desc.name & "» не слинковалась:\n" & log)
  glUseProgram(program)
  # Единственная текстурная единица, которую использует бэкенд, — 0.
  let loc = glGetUniformLocation(program, "texture0")
  if loc >= 0:
    glUniform1i(loc, 0)
  glUseProgram(0)
  glCheckError("линковка программы " & desc.name)
  result = GlPipeline(program: program, desc: desc,
                      patchControlPoints: desc.patchControlPoints)

method destroyPipelineImpl*(b: GlBackend; pipeline: Pipeline) =
  if pipeline.impl == nil: return
  var id = GlPipeline(pipeline.impl).program
  if id != 0: glDeleteProgram(id)
# ---------------------------------------------------------------------------
# Исполнение команд
# ---------------------------------------------------------------------------

proc setupAttributes(gl: GlBackend) =
  ## Настраивает атрибуты вершины под текущий пайплайн.
  ##
  ## В core-профиле атрибут связывается с тем вершинным буфером, который
  ## привязан к GL_ARRAY_BUFFER в момент glVertexAttribPointer. Поэтому
  ## настройка повторяется после каждой привязки буфера, а не только при
  ## смене пайплайна: команды bindPipeline и bindVertexBuffer идут парами,
  ## и порядок между ними для приложения не важен.
  ##
  ## Два потока настраиваются здесь же: у атрибута слота 0 делитель 0
  ## (новая запись на вершину), у слота 1 — 1 (новая запись на инстанс).
  ## Отсутствие буфера слота 1 при инстансной раскладке означает, что
  ## инстансы ещё не привязаны: атрибуты не включаются, и геометрия не
  ## рисуется — это лучше, чем прочитать чужие байты.
  if gl.currentPipeline == nil: return
  let layout = gl.currentPipeline.desc.layout
  var location = 0
  for attr in layout.attributes:
    let buffer = gl.currentVertexBuffers[max(attr.slot, 0)]
    if buffer == nil:
      glDisableVertexAttribArray(GLuint(location))
      inc location
      continue
    glBindBuffer(GL_ARRAY_BUFFER, buffer.id)
    let (count, kind) = glAttrType(attr.format)
    let loc = GLuint(vertexAttribLocation(layout, location))
    glEnableVertexAttribArray(loc)
    let stride =
      if attr.slot == 1: layout.instanceStride
      else: layout.stride
    # Смещение привязки прибавляется к смещению атрибута: у OpenGL нет
    # range-привязки для ARRAY_BUFFER, и сегмент инстансов задаётся именно
    # так. Шаг stride при этом остаётся размером одной записи.
    let base = gl.vertexBufferOffsets[max(attr.slot, 0)]
    glVertexAttribPointer(loc, GLint(count), kind, GLboolean(0),
                          GLsizei(stride), cast[pointer](base + attr.offset))
    # Делитель — свойство атрибута в VAO, а не глобальное состояние:
    # выставляется на каждой настройке, иначе после инстансного пайплайна
    # обычный получил бы чужие данные на все вершины.
    if glVertexAttribDivisor != nil:
      glVertexAttribDivisor(loc, if attr.step == vsInstance: 1'u32 else: 0'u32)
    inc location
  for i in location ..< 8:
    glDisableVertexAttribArray(GLuint(i))

proc applyPipeline(gl: GlBackend; pipeline: GlPipeline) =
  gl.currentPipeline = pipeline
  glUseProgram(pipeline.program)
  if pipeline.patchControlPoints > 0 and
      pipeline.desc.topology == ptPatchList:
    # GL_PATCHES без явного числа вершин в патче даёт GL_INVALID_VALUE на
    # первом же glDraw: значение живёт в контексте, а не в программе.
    glPatchParameteri(GL_PATCH_VERTICES, GLint(pipeline.patchControlPoints))

  if pipeline.desc.cull == cmNone:
    glDisable(GL_CULL_FACE)
  else:
    glEnable(GL_CULL_FACE)
    glCullFace(if pipeline.desc.cull == cmBack: GL_BACK else: GL_FRONT)
    glFrontFace(if pipeline.desc.frontFace == ffCounterClockwise: GL_CCW else: 0x0900'u32)

  if pipeline.desc.depthTest:
    glEnable(GL_DEPTH_TEST)
    glDepthFunc(glCompare(pipeline.desc.depthCompare))
  else:
    glDisable(GL_DEPTH_TEST)
  glDepthMask(pipeline.desc.depthWrite)

  # Трафарет. В OpenGL состояние общее для обеих сторон грани: раздельные
  # операции задаются через GL_SEPARATE_STENCIL_OPERATIONS, но он требует
  # версии 2.0 и расширения; для рисования через трафарет достаточно
  # задать одну пару — лицевые и обратные треугольники дают одинаковый
  # результат, если обход согласован.
  let st = pipeline.desc.stencil
  if st.enabled:
    glEnable(GL_STENCIL_TEST)
    glStencilFunc(glCompare(st.front.compare), 0, GLuint(st.readMask))
    glStencilOp(glStencilOpCode(st.front.failOp),
                glStencilOpCode(st.front.depthFailOp),
                glStencilOpCode(st.front.passOp))
    glStencilMask(GLuint(st.writeMask))
  else:
    glDisable(GL_STENCIL_TEST)
  # Проход «только трафарет» не должен менять цвет.
  if pipeline.desc.stencilOnly:
    glColorMask(false, false, false, false)
  else:
    glColorMask(true, true, true, true)

  case pipeline.desc.blend
  of bmNone:
    glDisable(GL_BLEND)
  of bmAlpha:
    glEnable(GL_BLEND)
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA)
  of bmAdditive:
    glEnable(GL_BLEND)
    glBlendFunc(GL_SRC_ALPHA, GL_ONE)

method execute*(b: GlBackend; cmd: Command) =
  let gl = GlBackend(b)
  case cmd.kind
  of ckBeginRenderPass:
    gl.currentVertexBuffers[0] = nil
    gl.currentVertexBuffers[1] = nil
    gl.vertexBufferOffsets[0] = 0
    gl.vertexBufferOffsets[1] = 0
    if cmd.colorTarget != nil and cmd.colorTarget.impl != nil:
      let tex = GlTexture(cmd.colorTarget.impl)
      glBindFramebuffer(GL_FRAMEBUFFER, tex.fbo)
      gl.drawFbo = tex.fbo
      glViewport(0, 0, cmd.colorTarget.width, cmd.colorTarget.height)
    else:
      glBindFramebuffer(GL_FRAMEBUFFER, 0)
      gl.drawFbo = 0
      glViewport(0, 0, gl.width, gl.height)
    var clearMask = 0'u32
    if cmd.clearColorEnabled:
      glClearColor(cmd.clearColor.r, cmd.clearColor.g, cmd.clearColor.b,
                   cmd.clearColor.a)
      clearMask = clearMask or GL_COLOR_BUFFER_BIT
    if cmd.clearDepthEnabled:
      glDepthMask(true)
      glClearDepth(cmd.clearDepth)
      clearMask = clearMask or GL_DEPTH_BUFFER_BIT
    if cmd.clearStencilEnabled:
      # Маска записи трафарета должна быть открыта, иначе очистка не пройдёт.
      glStencilMask(0xFF'u32)
      glClearStencil(GLint(cmd.clearStencil))
      clearMask = clearMask or GL_STENCIL_BUFFER_BIT
    if clearMask != 0:
      glClear(clearMask)
    glCheckError("начало прохода рендера")

  of ckResolve:
    # В OpenGL сведение выборок — это blit из мультисэмплового фреймбуфера
    # в обычный: при переносе растеризатор усредняет выборки. Разрешение
    # выводится из размера цели.
    let src = GlTexture(cmd.resolveSource.impl)
    let dst = GlTexture(cmd.resolveTarget.impl)
    glBindFramebuffer(GL_READ_FRAMEBUFFER, src.fbo)
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, dst.fbo)
    glBlitFramebuffer(0, 0, cmd.resolveTarget.width, cmd.resolveTarget.height,
                      0, 0, cmd.resolveTarget.width, cmd.resolveTarget.height,
                      GL_COLOR_BUFFER_BIT, GL_NEAREST)
    glBindFramebuffer(GL_FRAMEBUFFER, dst.fbo)

  of ckEndRenderPass:
    discard

  of ckSetViewport:
    glViewport(GLint(cmd.viewport.x), GLint(cmd.viewport.y),
               GLsizei(cmd.viewport.width), GLsizei(cmd.viewport.height))

  of ckSetScissor:
    if cmd.scissor.width < 0:
      glDisable(GL_SCISSOR_TEST)
      gl.scissorEnabled = false
    else:
      glEnable(GL_SCISSOR_TEST)
      gl.scissorEnabled = true
      glScissor(cmd.scissor.x, cmd.scissor.y, cmd.scissor.width, cmd.scissor.height)

  of ckBindPipeline:
    if cmd.pipeline != nil:
      applyPipeline(gl, GlPipeline(cmd.pipeline.impl))
      setupAttributes(gl)

  of ckBindVertexBuffer:
    let impl = GlBuffer(cmd.buffer.impl)
    # Запоминается в свой слот: setupAttributes сам привяжет нужный буфер
    # перед каждым атрибутом — иначе атрибуты двух потоков читались бы из
    # одного.
    gl.currentVertexBuffers[max(cmd.slot, 0)] = impl
    gl.vertexBufferOffsets[max(cmd.slot, 0)] = cmd.offset
    setupAttributes(gl)

  of ckBindIndexBuffer:
    let impl = GlBuffer(cmd.buffer.impl)
    glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, impl.id)

  of ckSetUniform:
    # Смещение блока в буфере обязано быть кратно
    # GL_UNIFORM_BUFFER_OFFSET_ALIGNMENT (у NVIDIA — 256): glBindBufferRange
    # с невыровненным смещением даёт GL_INVALID_VALUE, и блок не привязывается.
    #
    # Когда кадр доходит до конца буфера, запись начинается заново: 64 КБ —
    # это сотни блоков, а драйверу не важно, что в старом месте остались
    # прошлые данные, — glBufferSubData перезаписывает нужный диапазон
    # перед привязкой. Так кадр с произвольным числом setUniform не
    # упирается в границу буфера.
    let align = gl.uniformAlignment
    gl.uniformOffset = (gl.uniformOffset + align - 1) div align * align
    if gl.uniformOffset + cmd.uniform.len > gl.uniformCapacity:
      gl.uniformOffset = 0
    glBindBuffer(GL_UNIFORM_BUFFER, gl.uniformBuffer)
    glBufferSubData(GL_UNIFORM_BUFFER, GLintptr(gl.uniformOffset),
                    GLsizeiptr(cmd.uniform.len), unsafeAddr cmd.uniform[0])
    glBindBuffer(GL_UNIFORM_BUFFER, 0)
    glBindBufferRange(GL_UNIFORM_BUFFER, 0, gl.uniformBuffer,
                      GLintptr(gl.uniformOffset), GLsizeiptr(cmd.uniform.len))
    gl.uniformOffset += cmd.uniform.len

  of ckSetTexture:
    let tex = GlTexture(cmd.texture.impl)
    glActiveTexture(GL_TEXTURE0 + GLuint(cmd.slot))
    glBindTexture(GL_TEXTURE_2D, tex.id)
    # Состояние сэмплера применяется к текстуре: в GL 4.5 есть объект
    # sampler, но параметров на самой текстуре достаточно — меньше объектов
    # драйвера и меньше вызовов на команду.
    if cmd.sampler != nil and cmd.sampler.impl != nil:
      let sampler = GlSampler(cmd.sampler.impl)
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER,
                      GLint(if sampler.desc.minFilter == fmLinear: GL_LINEAR
                            else: GL_NEAREST))
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER,
                      GLint(if sampler.desc.magFilter == fmLinear: GL_LINEAR
                            else: GL_NEAREST))
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S,
                      GLint(glAddress(sampler.desc.addressU)))
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T,
                      GLint(glAddress(sampler.desc.addressV)))
    glActiveTexture(GL_TEXTURE0)

  of ckDraw:
    # Опорное значение трафарета — состояние контекста, а не пайплайна.
    if gl.currentPipeline.desc.stencil.enabled:
      let st = gl.currentPipeline.desc.stencil
      glStencilFunc(glCompare(st.front.compare), GLint(cmd.stencilRef),
                    GLuint(st.readMask))
    let topo = glTopology(gl.currentPipeline.desc.topology)
    if cmd.instanceCount > 1:
      if glDrawArraysInstanced == nil or glVertexAttribDivisor == nil:
        raise newException(GraphicsError,
          "OpenGL: инстансинг требует OpenGL 3.3 — в созданном контексте " &
          "нет glDrawArraysInstanced или glVertexAttribDivisor")
      glDrawArraysInstanced(topo, GLint(cmd.first), GLsizei(cmd.count),
                            GLsizei(cmd.instanceCount))
    else:
      glDrawArrays(topo, GLint(cmd.first), GLsizei(cmd.count))
    inc gl.drawCalls
    if gl.currentPipeline.desc.topology in {ptTriangleList, ptTriangleStrip}:
      inc gl.triangles, (cmd.count div 3) * max(cmd.instanceCount, 1)
    glCheckError("glDrawArrays")

  of ckDrawIndexed:
    let topo = glTopology(gl.currentPipeline.desc.topology)
    if cmd.instanceCount > 1:
      if glDrawElementsInstanced == nil or glVertexAttribDivisor == nil:
        raise newException(GraphicsError,
          "OpenGL: инстансинг требует OpenGL 3.3 — в созданном контексте " &
          "нет glDrawElementsInstanced или glVertexAttribDivisor")
      # firstInstance в OpenGL выражается только через gl_InstanceID в
      # шейдере: у потока инстансов нет отдельного смещения. Поэтому
      # сегменты с разными первыми инстансами приходят сюда как отдельные
      # привязки буфера со своим байтовым смещением (vertexBufferOffsets),
      # а не как сдвиг инстанцирования.
      glDrawElementsInstanced(topo, GLsizei(cmd.count), GL_UNSIGNED_SHORT,
                              cast[pointer](cmd.first * 2),
                              GLsizei(cmd.instanceCount))
    elif cmd.baseVertex != 0:
      glDrawElementsBaseVertex(topo, GLsizei(cmd.count), GL_UNSIGNED_SHORT,
                               cast[pointer](cmd.first * 2),
                               GLint(cmd.baseVertex))
    else:
      glDrawElements(topo, GLsizei(cmd.count), GL_UNSIGNED_SHORT,
                     cast[pointer](cmd.first * 2))
    inc gl.drawCalls
    if gl.currentPipeline.desc.topology in {ptTriangleList, ptTriangleStrip}:
      inc gl.triangles, (cmd.count div 3) * max(cmd.instanceCount, 1)
    glCheckError("glDrawElements")