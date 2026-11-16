## Загрузчик функций OpenGL.
##
## В Windows функции OpenGL выше версии 1.1 не экспортируются из
## `opengl32.dll`: их адреса выдаёт драйвер через `wglGetProcAddress` уже
## после создания контекста. Поэтому привязки не могут быть обычными
## `importc` — каждый указатель получается во время работы и проверяется на
## nil до первого вызова. Ошибка «драйвер не выдал адрес glXxx» на практике
## означает ровно одно: созданный контекст ниже запрошенной версии.

when not defined(windows):
  {.error: "opengl/glproc доступен только на Windows".}

import NimWindow
import gfx/types

# ---------------------------------------------------------------------------
# Типы GL
# ---------------------------------------------------------------------------

type
  GLenum* = uint32

  GLboolean* = uint8

  GLbitfield* = uint32

  GLint* = int32

  GLsizei* = int32

  GLuint* = uint32

  GLsizeiptr* = int

  GLintptr* = int

# ---------------------------------------------------------------------------
# Константы, которые нужны рендереру
# ---------------------------------------------------------------------------

const
  GL_COLOR_BUFFER_BIT* = 0x00004000'u32
  GL_DEPTH_BUFFER_BIT* = 0x00000100'u32
  GL_DEPTH_TEST* = 0x0B71'u32
  GL_CULL_FACE* = 0x0B44'u32
  GL_BACK* = 0x0405'u32
  GL_FRONT* = 0x0404'u32
  GL_CCW* = 0x0901'u32
  GL_LESS* = 0x0201'u32
  GL_TRIANGLES* = 0x0004'u32
  GL_UNSIGNED_SHORT* = 0x1403'u32
  GL_UNSIGNED_INT* = 0x1405'u32
  GL_UNSIGNED_BYTE* = 0x1401'u32
  GL_FLOAT* = 0x1406'u32
  GL_ARRAY_BUFFER* = 0x8892'u32
  GL_ELEMENT_ARRAY_BUFFER* = 0x8893'u32
  GL_UNIFORM_BUFFER* = 0x8A11'u32
  GL_INVALID_INDEX* = 0xFFFFFFFF'u32
  GL_STATIC_DRAW* = 0x88E4'u32
  GL_DYNAMIC_DRAW* = 0x88E8'u32
  GL_VERTEX_SHADER* = 0x8B31'u32
  GL_FRAGMENT_SHADER* = 0x8B30'u32
  GL_COMPILE_STATUS* = 0x8B81'u32
  GL_LINK_STATUS* = 0x8B82'u32
  GL_INFO_LOG_LENGTH* = 0x8B84'u32
  GL_TEXTURE_2D* = 0x0DE1'u32
  GL_TEXTURE0* = 0x84C0'u32
  GL_TEXTURE_MIN_FILTER* = 0x2801'u32
  GL_TEXTURE_MAG_FILTER* = 0x2800'u32
  GL_TEXTURE_WRAP_S* = 0x2802'u32
  GL_TEXTURE_WRAP_T* = 0x2803'u32
  GL_LINEAR* = 0x2601'u32
  GL_CLAMP_TO_EDGE* = 0x812F'u32
  GL_RGBA* = 0x1908'u32
  GL_RGBA8* = 0x8058'u32
  GL_DEPTH_COMPONENT24* = 0x81A6'u32
  GL_DEPTH_ATTACHMENT* = 0x8D00'u32
  GL_COLOR_ATTACHMENT0* = 0x8CE0'u32
  GL_FRAMEBUFFER* = 0x8D40'u32
  GL_RENDERBUFFER* = 0x8D41'u32
  GL_FRAMEBUFFER_COMPLETE* = 0x8CD5'u32
  GL_UNPACK_ALIGNMENT* = 0x0CF5'u32
  GL_PACK_ALIGNMENT* = 0x0D05'u32
  GL_VERSION* = 0x1F02'u32
  GL_RENDERER* = 0x1F01'u32
  GL_VENDOR* = 0x1F00'u32
  GL_SHADING_LANGUAGE_VERSION* = 0x8B8C'u32
  GL_BLEND* = 0x0BE2'u32
  GL_SRC_ALPHA* = 0x0302'u32
  GL_ONE_MINUS_SRC_ALPHA* = 0x0303'u32
  GL_ONE* = 1'u32
  GL_DEPTH_FUNC* = 0x0B74'u32
  GL_NO_ERROR* = 0'u32
  GL_SCISSOR_TEST* = 0x0C11'u32
  GL_LINES* = 0x0001'u32
  GL_POINTS* = 0x0000'u32
  GL_TRIANGLE_STRIP* = 0x0005'u32
  GL_REPEAT* = 0x2901'u32
  GL_MIRRORED_REPEAT* = 0x8370'u32
  GL_NEAREST* = 0x2600'u32
  GL_DEBUG_OUTPUT* = 0x92E0'u32
  GL_DEBUG_OUTPUT_SYNCHRONOUS* = 0x8242'u32
  GL_MAJOR_VERSION* = 0x821B'u32
  GL_MINOR_VERSION* = 0x821C'u32
  GL_NUM_EXTENSIONS* = 0x821D'u32

# ---------------------------------------------------------------------------
# WGL и GDI
# ---------------------------------------------------------------------------

const
  WGL_CONTEXT_MAJOR_VERSION_ARB* = 0x2091
  WGL_CONTEXT_MINOR_VERSION_ARB* = 0x2092
  WGL_CONTEXT_PROFILE_MASK_ARB* = 0x9126
  WGL_CONTEXT_CORE_PROFILE_BIT_ARB* = 0x00000001'i32
  WGL_CONTEXT_FLAGS_ARB* = 0x2094
  WGL_CONTEXT_DEBUG_BIT_ARB* = 0x00000001'i32

  PFD_DRAW_TO_WINDOW* = 0x00000004'u32
  PFD_SUPPORT_OPENGL* = 0x00000020'u32
  PFD_DOUBLEBUFFER* = 0x00000001'u32
  PFD_TYPE_RGBA* = 0'u8
  PFD_MAIN_PLANE* = 0'u8

type
  PixelFormatDescriptor* {.bycopy.} = object
    ## `PIXELFORMATDESCRIPTOR` из `wingdi.h`.
    ##
    ## Раскладка повторяется поле в поле: `SetPixelFormat` принимает указатель
    ## на эту структуру и читает её целиком, поэтому лишнее поле или
    ## пропущенное выравнивание ломают выбор формата.
    nSize*: uint16
    nVersion*: uint16
    dwFlags*: uint32
    iPixelType*: uint8
    cColorBits*: uint8
    cRedBits*, cRedShift*: uint8
    cGreenBits*, cGreenShift*: uint8
    cBlueBits*, cBlueShift*: uint8
    cAlphaBits*, cAlphaShift*: uint8
    cAccumBits*: uint8
    cAccumRedBits*, cAccumGreenBits*, cAccumBlueBits*, cAccumAlphaBits*: uint8
    cDepthBits*: uint8
    cStencilBits*: uint8
    cAuxBuffers*: uint8
    iLayerType*: uint8
    bReserved*: uint8
    dwLayerMask*, dwVisibleMask*, dwDamageMask*: uint32

proc choosePixelFormat(hdc: pointer; pfd: ptr PixelFormatDescriptor): int32
  {.importc: "ChoosePixelFormat", dynlib: "gdi32.dll", stdcall.}

proc setPixelFormat(hdc: pointer; format: int32;
                    pfd: ptr PixelFormatDescriptor): int32
  {.importc: "SetPixelFormat", dynlib: "gdi32.dll", stdcall.}

proc describePixelFormat(hdc: pointer; format: int32; size: uint32;
                         pfd: ptr PixelFormatDescriptor): int32
  {.importc: "DescribePixelFormat", dynlib: "gdi32.dll", stdcall.}

proc getDC(hwnd: pointer): pointer
  {.importc: "GetDC", dynlib: "user32.dll", stdcall.}

proc wglCreateContext(hdc: pointer): pointer
  {.importc, dynlib: "opengl32.dll", stdcall.}

proc wglMakeCurrent(hdc, ctx: pointer): int32
  {.importc, dynlib: "opengl32.dll", stdcall.}

proc wglDeleteContext(ctx: pointer): int32
  {.importc, dynlib: "opengl32.dll", stdcall.}

proc wglGetProcAddress(name: cstring): pointer
  {.importc, dynlib: "opengl32.dll", stdcall.}

proc GetModuleHandleA(name: cstring): pointer
  {.importc, dynlib: "kernel32.dll", stdcall.}

proc getProcAddress(module: pointer; name: cstring): pointer
  {.importc: "GetProcAddress", dynlib: "kernel32.dll", stdcall.}

proc glGetStringImpl(name: GLenum): cstring
  {.importc: "glGetString", dynlib: "opengl32.dll".}

proc glGetIntegervImpl(name: GLenum; data: ptr GLint)
  {.importc: "glGetIntegerv", dynlib: "opengl32.dll".}

proc glGetErrorImpl(): GLenum
  {.importc: "glGetError", dynlib: "opengl32.dll".}

proc glClearImpl(mask: GLbitfield)
  {.importc: "glClear", dynlib: "opengl32.dll".}

proc glClearColorImpl(r, g, b, a: float32)
  {.importc: "glClearColor", dynlib: "opengl32.dll".}

proc glClearDepthImpl(depth: float64)
  {.importc: "glClearDepth", dynlib: "opengl32.dll".}

proc glViewportImpl(x, y: GLint; w, h: GLsizei)
  {.importc: "glViewport", dynlib: "opengl32.dll".}

proc glEnableImpl(cap: GLenum)
  {.importc: "glEnable", dynlib: "opengl32.dll".}

proc glDisableImpl(cap: GLenum)
  {.importc: "glDisable", dynlib: "opengl32.dll".}

proc glCullFaceImpl(mode: GLenum)
  {.importc: "glCullFace", dynlib: "opengl32.dll".}

proc glFrontFaceImpl(mode: GLenum)
  {.importc: "glFrontFace", dynlib: "opengl32.dll".}

proc glDepthFuncImpl(fn: GLenum)
  {.importc: "glDepthFunc", dynlib: "opengl32.dll".}

proc glDepthMaskImpl(flag: GLboolean)
  {.importc: "glDepthMask", dynlib: "opengl32.dll".}

# Трафарет. В OpenGL это состояние контекста, а не пайплайна: функция
# сравнения, операции и маски задаются вызовами glStencilFunc/glStencilOp,
# а запись цвета выключается glColorMask. Всё это есть в opengl32.dll с
# версии 1.0, поэтому грузить расширения не нужно.
proc glStencilFuncImpl(fn: GLenum; reference: GLint; mask: GLuint)
  {.importc: "glStencilFunc", dynlib: "opengl32.dll".}

proc glStencilOpImpl(fail, zfail, zpass: GLenum)
  {.importc: "glStencilOp", dynlib: "opengl32.dll".}

proc glStencilMaskImpl(mask: GLuint)
  {.importc: "glStencilMask", dynlib: "opengl32.dll".}

proc glColorMaskImpl(r, g, b, a: GLboolean)
  {.importc: "glColorMask", dynlib: "opengl32.dll".}

proc glClearStencilImpl(s: GLint)
  {.importc: "glClearStencil", dynlib: "opengl32.dll".}

# Мультисэмплинг. В OpenGL он делается через «мультисэмпловый фреймбуфер»
# из рендербуферов: кадр рисуется в него, а в обычную текстуру результат
# переносится blit-ом, на котором растеризатор и усредняет выборки.
# Эти функции появились в OpenGL 3.0 и грузятся через wglGetProcAddress.
# Эти функции — из OpenGL 3.0, и opengl32.dll их не экспортирует: адреса
# выдаёт драйвер через wglGetProcAddress. Поэтому они объявлены как
# указатели и грузятся в loadGlFunctions, как и остальные функции ядра 3.x.
type
  GlBlitFramebufferProc* = proc(srcX0, srcY0, srcX1, srcY1: GLint;
                                dstX0, dstY0, dstX1, dstY1: GLint;
                                mask: GLbitfield; filter: GLenum) {.stdcall.}
  GlRenderbufferStorageMultisampleProc* = proc(target: GLenum; samples: GLsizei;
                                               internalformat: GLenum;
                                               width, height: GLsizei) {.stdcall.}

var
  glBlitFramebufferImpl*: GlBlitFramebufferProc
  glRenderbufferStorageMultisampleImpl*: GlRenderbufferStorageMultisampleProc

proc glPixelStoreiImpl(pname: GLenum; param: GLint)
  {.importc: "glPixelStorei", dynlib: "opengl32.dll".}

proc glBindFramebufferImpl(target: GLenum; framebuffer: GLuint)
  {.importc: "glBindFramebuffer", dynlib: "opengl32.dll".}

# ---------------------------------------------------------------------------
# Указатели на функции GL 2.0+
# ---------------------------------------------------------------------------

type
  GlGenBuffersProc* = proc(n: GLsizei; buffers: ptr GLuint) {.stdcall.}
  GlBindBufferProc* = proc(target: GLenum; buffer: GLuint) {.stdcall.}
  GlBufferDataProc* = proc(target: GLenum; size: GLsizeiptr; data: pointer;
                           usage: GLenum) {.stdcall.}
  GlDeleteBuffersProc* = proc(n: GLsizei; buffers: ptr GLuint) {.stdcall.}
  GlGenVertexArraysProc* = proc(n: GLsizei; arrays: ptr GLuint) {.stdcall.}
  GlBindVertexArrayProc* = proc(array: GLuint) {.stdcall.}
  GlDeleteVertexArraysProc* = proc(n: GLsizei; arrays: ptr GLuint) {.stdcall.}
  GlEnableVertexAttribArrayProc* = proc(index: GLuint) {.stdcall.}
  GlDisableVertexAttribArrayProc* = proc(index: GLuint) {.stdcall.}
  GlVertexAttribPointerProc* = proc(index: GLuint; size: GLint; kind: GLenum;
                                    normalized: GLboolean; stride: GLsizei;
                                    pointer: pointer) {.stdcall.}
  GlVertexAttribDivisorProc* = proc(index: GLuint; divisor: GLuint) {.stdcall.}
  GlCreateShaderProc* = proc(kind: GLenum): GLuint {.stdcall.}
  GlShaderSourceProc* = proc(shader: GLuint; count: GLsizei; str: ptr cstring;
                             length: ptr GLint) {.stdcall.}
  GlCompileShaderProc* = proc(shader: GLuint) {.stdcall.}
  GlGetShaderivProc* = proc(shader: GLuint; pname: GLenum; params: ptr GLint) {.stdcall.}
  GlGetShaderInfoLogProc* = proc(shader: GLuint; bufSize: GLsizei; length: ptr GLint;
                                 infoLog: cstring) {.stdcall.}
  GlDeleteShaderProc* = proc(shader: GLuint) {.stdcall.}
  GlCreateProgramProc* = proc(): GLuint {.stdcall.}
  GlAttachShaderProc* = proc(program, shader: GLuint) {.stdcall.}
  GlLinkProgramProc* = proc(program: GLuint) {.stdcall.}
  GlGetProgramivProc* = proc(program: GLuint; pname: GLenum; params: ptr GLint) {.stdcall.}
  GlGetProgramInfoLogProc* = proc(program: GLuint; bufSize: GLsizei; length: ptr GLint;
                                  infoLog: cstring) {.stdcall.}
  GlUseProgramProc* = proc(program: GLuint) {.stdcall.}
  GlDeleteProgramProc* = proc(program: GLuint) {.stdcall.}
  GlGetUniformLocationProc* = proc(program: GLuint; name: cstring): GLint {.stdcall.}
  GlUniform1iProc* = proc(location: GLint; v0: GLint) {.stdcall.}
  GlUniformMatrix4fvProc* = proc(location: GLint; count: GLsizei;
                                 transpose: GLboolean;
                                 value: ptr float32) {.stdcall.}
  GlUniform3fvProc* = proc(location: GLint; count: GLsizei;
                           value: ptr float32) {.stdcall.}
  GlUniform4fvProc* = proc(location: GLint; count: GLsizei;
                           value: ptr float32) {.stdcall.}
  GlGenTexturesProc* = proc(n: GLsizei; textures: ptr GLuint) {.stdcall.}
  GlBindTextureProc* = proc(target: GLenum; texture: GLuint) {.stdcall.}
  GlTexImage2DProc* = proc(target: GLenum; level: GLint; internalFormat: GLint;
                           width, height: GLsizei; border: GLint; format: GLenum;
                           kind: GLenum; data: pointer) {.stdcall.}
  GlTexParameteriProc* = proc(target: GLenum; pname: GLenum; value: GLint) {.stdcall.}
  GlDeleteTexturesProc* = proc(n: GLsizei; textures: ptr GLuint) {.stdcall.}
  GlActiveTextureProc* = proc(texture: GLenum) {.stdcall.}
  GlGenFramebuffersProc* = proc(n: GLsizei; framebuffers: ptr GLuint) {.stdcall.}
  GlBindFramebufferProc* = proc(target: GLenum; framebuffer: GLuint) {.stdcall.}
  GlDeleteFramebuffersProc* = proc(n: GLsizei; framebuffers: ptr GLuint) {.stdcall.}
  GlGenRenderbuffersProc* = proc(n: GLsizei; renderbuffers: ptr GLuint) {.stdcall.}
  GlBindRenderbufferProc* = proc(target: GLenum; renderbuffer: GLuint) {.stdcall.}
  GlRenderbufferStorageProc* = proc(target: GLenum; internalFormat: GLenum;
                                    width, height: GLsizei) {.stdcall.}
  GlFramebufferRenderbufferProc* = proc(target, attachment,
                                        renderbufferTarget: GLenum;
                                        renderbuffer: GLuint) {.stdcall.}
  GlFramebufferTexture2DProc* = proc(target, attachment, textarget: GLenum;
                                     texture: GLuint; level: GLint) {.stdcall.}
  GlDeleteRenderbuffersProc* = proc(n: GLsizei; renderbuffers: ptr GLuint) {.stdcall.}
  GlCheckFramebufferStatusProc* = proc(target: GLenum): GLenum {.stdcall.}
  GlReadPixelsProc* = proc(x, y: GLint; width, height: GLsizei; format,
                           kind: GLenum; data: pointer) {.stdcall.}
  GlBlendFuncProc* = proc(sfactor, dfactor: GLenum) {.stdcall.}
  GlDrawElementsProc* = proc(mode: GLenum; count: GLsizei; kind: GLenum;
                             indices: pointer) {.stdcall.}
  GlBufferSubDataProc* = proc(target: GLenum; offset, size: GLsizeiptr;
                              data: pointer) {.stdcall.}
  GlGetUniformBlockIndexProc* = proc(program: GLuint;
                                     uniformBlockName: cstring): GLuint {.stdcall.}
  GlUniformBlockBindingProc* = proc(program: GLuint; uniformBlockIndex: GLuint;
                                    uniformBlockBinding: GLuint) {.stdcall.}
  GlBindBufferBaseProc* = proc(target: GLenum; index: GLuint;
                               buffer: GLuint) {.stdcall.}
  GlBindBufferRangeProc* = proc(target: GLenum; index: GLuint; buffer: GLuint;
                                offset, size: GLintptr) {.stdcall.}
  GlUnmapBufferProc* = proc(target: GLenum): GLboolean {.stdcall.}
  GlMapBufferRangeProc* = proc(target: GLenum; offset, length: GLintptr;
                               access: GLbitfield): pointer {.stdcall.}
  GlDrawArraysProc* = proc(mode: GLenum; first: GLint; count: GLsizei) {.stdcall.}
  GlDrawArraysInstancedProc* = proc(mode: GLenum; first: GLint; count: GLsizei;
                                    instances: GLsizei) {.stdcall.}
  GlDrawElementsInstancedProc* = proc(mode: GLenum; count: GLsizei; kind: GLenum;
                                      indices: pointer; instances: GLsizei) {.stdcall.}
  GlBindSamplerProc* = proc(unit: GLuint; sampler: GLuint) {.stdcall.}
  GlDrawElementsBaseVertexProc* = proc(mode: GLenum; count: GLsizei; kind: GLenum;
                                       indices: pointer; baseVertex: GLint) {.stdcall.}
  GlScissorProc* = proc(x, y: GLint; width, height: GLsizei) {.stdcall.}
  GlGenerateMipmapProc* = proc(target: GLenum) {.stdcall.}
  GlFinishProc* = proc() {.stdcall.}
  GlGetStringiProc* = proc(name: GLenum; index: GLuint): cstring {.stdcall.}
  GlDebugMessageCallbackProc* = proc(callback: pointer; userParam: pointer) {.stdcall.}

var
  ## Указатели заполняются один раз в `loadGlFunctions`.
  glGenBuffers*: GlGenBuffersProc
  glBindBuffer*: GlBindBufferProc
  glBufferData*: GlBufferDataProc
  glDeleteBuffers*: GlDeleteBuffersProc
  glGenVertexArrays*: GlGenVertexArraysProc
  glBindVertexArray*: GlBindVertexArrayProc
  glDeleteVertexArrays*: GlDeleteVertexArraysProc
  glEnableVertexAttribArray*: GlEnableVertexAttribArrayProc
  glDisableVertexAttribArray*: GlDisableVertexAttribArrayProc
  glVertexAttribPointer*: GlVertexAttribPointerProc
  glVertexAttribDivisor*: GlVertexAttribDivisorProc
    ## Делитель атрибута: 0 — новая запись на вершину, 1 — на инстанс.
    ## Ноль, если контекст ниже OpenGL 3.3: тогда инстансинг недоступен, и
    ## бэкенд обязан отказать внятно, а не рисовать одну копию вместо N.
  glCreateShader*: GlCreateShaderProc
  glShaderSource*: GlShaderSourceProc
  glCompileShader*: GlCompileShaderProc
  glGetShaderiv*: GlGetShaderivProc
  glGetShaderInfoLog*: GlGetShaderInfoLogProc
  glDeleteShader*: GlDeleteShaderProc
  glCreateProgram*: GlCreateProgramProc
  glAttachShader*: GlAttachShaderProc
  glLinkProgram*: GlLinkProgramProc
  glGetProgramiv*: GlGetProgramivProc
  glGetProgramInfoLog*: GlGetProgramInfoLogProc
  glUseProgram*: GlUseProgramProc
  glDeleteProgram*: GlDeleteProgramProc
  glGetUniformLocation*: GlGetUniformLocationProc
  glUniform1i*: GlUniform1iProc
  glUniformMatrix4fv*: GlUniformMatrix4fvProc
  glUniform3fv*: GlUniform3fvProc
  glUniform4fv*: GlUniform4fvProc
  glGenTextures*: GlGenTexturesProc
  glBindTexture*: GlBindTextureProc
  glTexImage2D*: GlTexImage2DProc
  glTexParameteri*: GlTexParameteriProc
  glDeleteTextures*: GlDeleteTexturesProc
  glActiveTexture*: GlActiveTextureProc
  glGenFramebuffers*: GlGenFramebuffersProc
  glBindFramebuffer*: GlBindFramebufferProc
  glDeleteFramebuffers*: GlDeleteFramebuffersProc
  glGenRenderbuffers*: GlGenRenderbuffersProc
  glBindRenderbuffer*: GlBindRenderbufferProc
  glRenderbufferStorage*: GlRenderbufferStorageProc
  glFramebufferRenderbuffer*: GlFramebufferRenderbufferProc
  glFramebufferTexture2D*: GlFramebufferTexture2DProc
  glDeleteRenderbuffers*: GlDeleteRenderbuffersProc
  glCheckFramebufferStatus*: GlCheckFramebufferStatusProc
  glReadPixels*: GlReadPixelsProc
  glBlendFunc*: GlBlendFuncProc
  glDrawElements*: GlDrawElementsProc
  glBufferSubData*: GlBufferSubDataProc
  glGetUniformBlockIndex*: GlGetUniformBlockIndexProc
  glUniformBlockBinding*: GlUniformBlockBindingProc
  glBindBufferBase*: GlBindBufferBaseProc
  glBindBufferRange*: GlBindBufferRangeProc
  glUnmapBuffer*: GlUnmapBufferProc
  glMapBufferRange*: GlMapBufferRangeProc
  glDrawArrays*: GlDrawArraysProc
  glDrawArraysInstanced*: GlDrawArraysInstancedProc
  glDrawElementsInstanced*: GlDrawElementsInstancedProc
  glBindSampler*: GlBindSamplerProc
  glDrawElementsBaseVertex*: GlDrawElementsBaseVertexProc
  glScissor*: GlScissorProc
  glGenerateMipmap*: GlGenerateMipmapProc
  glFinish*: GlFinishProc
  glGetStringi*: GlGetStringiProc
  glDebugMessageCallback*: GlDebugMessageCallbackProc

# ---------------------------------------------------------------------------
# Загрузка
# ---------------------------------------------------------------------------

proc addressOf*(name: string): pointer =
  ## Адрес функции GL: сначала расширения через WGL, затем ядро 1.1 из
  ## `opengl32.dll`.
  ##
  ## `wglGetProcAddress` умеет возвращать мусорные значения (1, 2, 3, −1)
  ## вместо nil — их нужно отбрасывать, иначе вызов уйдёт по адресу 1 и
  ## процесс упадёт без внятного сообщения.
  result = wglGetProcAddress(cstring(name))
  if result != nil and cast[int](result) > 3 and cast[int](result) != -1:
    return
  # Функции ядра 1.1 (glClear, glViewport, ...) не отдаёт wglGetProcAddress:
  # их надо искать в самой opengl32.dll, иначе загрузка падает на первой же
  # такой функции.
  let handle = GetModuleHandleA("opengl32.dll")
  if handle != nil:
    result = getProcAddress(handle, cstring(name))

proc need(name: string; p: pointer) =
  ## Проверяет, что драйвер выдал адрес функции.
  if p == nil:
    raise newException(GraphicsError,
      "драйвер OpenGL не выдал адрес функции '" & name &
      "': созданный контекст ниже OpenGL 3.3")

template load(name, T: untyped) =
  ## Загружает одну функцию и сразу проверяет результат.
  name = cast[T](addressOf(astToStr(name)))
  need(astToStr(name), cast[pointer](name))

template loadOptional(name, T: untyped) =
  ## Загружает функцию, отсутствие которой допустимо.
  ##
  ## Так грузится всё, что появилось позже минимального контекста: без
  ## такой функции библиотека работает, а возможность, которая на неё
  ## опирается, отказывает при первом обращении — с точным сообщением,
  ## вместо падения при загрузке.
  name = cast[T](addressOf(astToStr(name)))
  if name != nil and (cast[int](name) <= 3 or cast[int](name) == -1):
    name = nil

proc loadGlFunctions*() =
  ## Загружает указатели на всё, что нужно рендереру.
  ##
  ## Вызывается после создания контекста: до него `wglGetProcAddress`
  ## возвращает не адреса, а мусор.
  load(glGenBuffers, GlGenBuffersProc)
  load(glBindBuffer, GlBindBufferProc)
  load(glBufferData, GlBufferDataProc)
  load(glDeleteBuffers, GlDeleteBuffersProc)
  load(glGenVertexArrays, GlGenVertexArraysProc)
  load(glBindVertexArray, GlBindVertexArrayProc)
  load(glDeleteVertexArrays, GlDeleteVertexArraysProc)
  load(glEnableVertexAttribArray, GlEnableVertexAttribArrayProc)
  load(glDisableVertexAttribArray, GlDisableVertexAttribArrayProc)
  load(glVertexAttribPointer, GlVertexAttribPointerProc)
  # glVertexAttribDivisor — ядро 3.3, а не 1.1: грузится как остальные
  # функции 3.x. Отсутствие не ошибка загрузки: контекст 3.0–3.2 законен,
  # просто без инстансинга, и это сообщает бэкенд.
  loadOptional(glVertexAttribDivisor, GlVertexAttribDivisorProc)
  load(glCreateShader, GlCreateShaderProc)
  load(glShaderSource, GlShaderSourceProc)
  load(glCompileShader, GlCompileShaderProc)
  load(glGetShaderiv, GlGetShaderivProc)
  load(glGetShaderInfoLog, GlGetShaderInfoLogProc)
  load(glDeleteShader, GlDeleteShaderProc)
  load(glCreateProgram, GlCreateProgramProc)
  load(glAttachShader, GlAttachShaderProc)
  load(glLinkProgram, GlLinkProgramProc)
  load(glGetProgramiv, GlGetProgramivProc)
  load(glGetProgramInfoLog, GlGetProgramInfoLogProc)
  load(glUseProgram, GlUseProgramProc)
  load(glDeleteProgram, GlDeleteProgramProc)
  load(glGetUniformLocation, GlGetUniformLocationProc)
  load(glUniform1i, GlUniform1iProc)
  load(glUniformMatrix4fv, GlUniformMatrix4fvProc)
  load(glUniform3fv, GlUniform3fvProc)
  load(glUniform4fv, GlUniform4fvProc)
  load(glGenTextures, GlGenTexturesProc)
  load(glBindTexture, GlBindTextureProc)
  load(glTexImage2D, GlTexImage2DProc)
  load(glTexParameteri, GlTexParameteriProc)
  load(glDeleteTextures, GlDeleteTexturesProc)
  load(glActiveTexture, GlActiveTextureProc)
  load(glGenFramebuffers, GlGenFramebuffersProc)
  load(glBindFramebuffer, GlBindFramebufferProc)
  load(glDeleteFramebuffers, GlDeleteFramebuffersProc)
  load(glGenRenderbuffers, GlGenRenderbuffersProc)
  load(glBindRenderbuffer, GlBindRenderbufferProc)
  load(glRenderbufferStorage, GlRenderbufferStorageProc)
  load(glFramebufferRenderbuffer, GlFramebufferRenderbufferProc)
  load(glFramebufferTexture2D, GlFramebufferTexture2DProc)
  load(glDeleteRenderbuffers, GlDeleteRenderbuffersProc)
  load(glCheckFramebufferStatus, GlCheckFramebufferStatusProc)
  load(glReadPixels, GlReadPixelsProc)
  # Мультисэмплинг необязателен: функции есть с OpenGL 3.0, а контекст
  # может быть ниже. Без них холст рисует без сглаживания, а не падает.
  glBlitFramebufferImpl = cast[GlBlitFramebufferProc](
    addressOf("glBlitFramebuffer"))
  glRenderbufferStorageMultisampleImpl =
    cast[GlRenderbufferStorageMultisampleProc](
      addressOf("glRenderbufferStorageMultisample"))
  load(glBlendFunc, GlBlendFuncProc)
  load(glDrawElements, GlDrawElementsProc)
  load(glBufferSubData, GlBufferSubDataProc)
  load(glGetUniformBlockIndex, GlGetUniformBlockIndexProc)
  load(glUniformBlockBinding, GlUniformBlockBindingProc)
  load(glBindBufferBase, GlBindBufferBaseProc)
  load(glBindBufferRange, GlBindBufferRangeProc)
  load(glUnmapBuffer, GlUnmapBufferProc)
  load(glMapBufferRange, GlMapBufferRangeProc)
  load(glDrawArrays, GlDrawArraysProc)
  load(glDrawArraysInstanced, GlDrawArraysInstancedProc)
  load(glDrawElementsInstanced, GlDrawElementsInstancedProc)
  load(glBindSampler, GlBindSamplerProc)
  load(glDrawElementsBaseVertex, GlDrawElementsBaseVertexProc)
  load(glScissor, GlScissorProc)
  load(glGenerateMipmap, GlGenerateMipmapProc)
  load(glFinish, GlFinishProc)

# ---------------------------------------------------------------------------
# Функции GL 1.1 и создание контекста
# ---------------------------------------------------------------------------

proc glGetString*(name: GLenum): string =
  ## Строка возможностей драйвера.
  let p = glGetStringImpl(name)
  if p == nil: "" else: $p

proc glGetInt*(name: GLenum): GLint =
  ## Одно целое значение состояния GL.
  glGetIntegervImpl(name, addr result)

proc glGetError*(): GLenum =
  ## Очередная ошибка GL. `GL_NO_ERROR` — ошибок нет.
  glGetErrorImpl()

proc glClear*(mask: GLbitfield) = glClearImpl(mask)

proc glClearColor*(r, g, b, a: float32) = glClearColorImpl(r, g, b, a)

proc glClearDepth*(depth: float32) = glClearDepthImpl(float64(depth))

proc glViewport*(x, y: int32; w, h: int32) = glViewportImpl(x, y, w, h)

proc glEnable*(cap: GLenum) = glEnableImpl(cap)

proc glDisable*(cap: GLenum) = glDisableImpl(cap)

proc glCullFace*(mode: GLenum) = glCullFaceImpl(mode)

proc glFrontFace*(mode: GLenum) = glFrontFaceImpl(mode)

proc glDepthFunc*(fn: GLenum) = glDepthFuncImpl(fn)

proc glDepthMask*(flag: bool) = glDepthMaskImpl(if flag: 1'u8 else: 0'u8)

proc glStencilFunc*(fn: GLenum; reference: GLint; mask: GLuint) =
  glStencilFuncImpl(fn, reference, mask)

proc glStencilOp*(fail, zfail, zpass: GLenum) =
  glStencilOpImpl(fail, zfail, zpass)

proc glStencilMask*(mask: GLuint) = glStencilMaskImpl(mask)

proc glColorMask*(r, g, b, a: bool) =
  glColorMaskImpl(if r: 1'u8 else: 0'u8, if g: 1'u8 else: 0'u8,
                  if b: 1'u8 else: 0'u8, if a: 1'u8 else: 0'u8)

proc glClearStencil*(s: GLint) = glClearStencilImpl(s)

proc glBlitFramebuffer*(srcX0, srcY0, srcX1, srcY1: GLint;
                        dstX0, dstY0, dstX1, dstY1: GLint;
                        mask: GLbitfield; filter: GLenum) =
  if glBlitFramebufferImpl != nil:
    glBlitFramebufferImpl(srcX0, srcY0, srcX1, srcY1,
                          dstX0, dstY0, dstX1, dstY1, mask, filter)

proc glRenderbufferStorageMultisample*(target: GLenum; samples: GLsizei;
                                       internalformat: GLenum;
                                       width, height: GLsizei) =
  if glRenderbufferStorageMultisampleImpl != nil:
    glRenderbufferStorageMultisampleImpl(target, samples, internalformat,
                                         width, height)

proc multisampleAvailable*(): bool =
  ## Есть ли в контексте функции для мультисэмплинга.
  glBlitFramebufferImpl != nil and glRenderbufferStorageMultisampleImpl != nil

proc glPixelStore*(pname: GLenum; value: int32) = glPixelStoreiImpl(pname, value)

proc glGlColor*(r, g, b, a: float32) = glClearColorImpl(r, g, b, a)

proc wglSwapBuffersImpl(hdc: pointer): int32
  {.importc: "SwapBuffers", dynlib: "gdi32.dll", stdcall.}

proc releaseDC(hwnd, hdc: pointer): int32
  {.importc: "ReleaseDC", dynlib: "user32.dll", stdcall.}

# ---------------------------------------------------------------------------
# Контекст WGL
# ---------------------------------------------------------------------------

type
  GlContext* = ref object
    ## Контекст OpenGL, привязанный к окну NimWindow.
    hwnd*: pointer
    hdc*: pointer
    hglrc*: pointer
    major*, minor*: int32
    core*: bool

proc describeFormat*: string =
  ## Отчёт о созданном контексте: версия, драйвер, GLSL.
  glGetString(GL_VERSION) & " | " & glGetString(GL_RENDERER) &
    " | GLSL " & glGetString(GL_SHADING_LANGUAGE_VERSION)

proc newGlContext*(w: Window; major = 3'i32; minor = 3'i32; core = true;
                   debugContext = false): GlContext =
  ## Создаёт контекст OpenGL нужной версии для окна NimWindow.
  ##
  ## Окну NimWindow достаётся от DirectX-бэкенда: ни `CS_OWNDC`, ни
  ## пиксельного формата, ни контекста. `SetPixelFormat` для DC окна можно
  ## вызвать только один раз за жизнь окна — повторный вызов завершается
  ## ошибкой, поэтому формат выбирается один раз и запоминается в контексте.
  ##
  ## Порядок ровно как в GLFW: временный контекст старой версии → адрес
  ## `wglCreateContextAttribsARB` → контекст нужной версии → удаление
  ## временного. Без временного контекста адрес этой функции взять неоткуда:
  ## она сама является расширением WGL.
  if w == nil or w.hwnd == nil:
    raise newException(GraphicsError, "OpenGL: окно не создано")

  result = GlContext(hwnd: w.hwnd, hdc: w.hdc, major: major, minor: minor, core: core)
  if result.hdc == nil:
    result.hdc = getDC(w.hwnd)
    if result.hdc == nil:
      raise newException(GraphicsError, "OpenGL: GetDC вернул nil")

  var pfd: PixelFormatDescriptor
  pfd.nSize = uint16(sizeof(PixelFormatDescriptor))
  pfd.nVersion = 1
  pfd.dwFlags = PFD_DRAW_TO_WINDOW or PFD_SUPPORT_OPENGL or PFD_DOUBLEBUFFER
  pfd.iPixelType = PFD_TYPE_RGBA
  pfd.cColorBits = 32'u8
  pfd.cDepthBits = 24'u8
  pfd.cStencilBits = 8'u8
  pfd.iLayerType = PFD_MAIN_PLANE

  let fmt = choosePixelFormat(result.hdc, addr pfd)
  if fmt == 0:
    raise newException(GraphicsError, "OpenGL: ChoosePixelFormat не нашёл формат")
  if setPixelFormat(result.hdc, fmt, addr pfd) == 0:
    # Окно уже могло получить формат раньше — это не смертельно, если формат
    # тот же. Проверяем, что он вообще есть.
    var check: PixelFormatDescriptor
    if describePixelFormat(result.hdc, fmt, uint32(sizeof(PixelFormatDescriptor)),
                           addr check) == 0:
      raise newException(GraphicsError, "OpenGL: SetPixelFormat не удался")

  # Временный контекст: только чтобы дотянуться до wglCreateContextAttribsARB.
  let temp = wglCreateContext(result.hdc)
  if temp == nil:
    raise newException(GraphicsError, "OpenGL: wglCreateContext вернул nil")
  if wglMakeCurrent(result.hdc, temp) == 0:
    discard wglDeleteContext(temp)
    raise newException(GraphicsError, "OpenGL: wglMakeCurrent не удался")

  let createAttribs =
    cast[proc(hdc, share: pointer; attribs: ptr int32): pointer {.stdcall.}](
      wglGetProcAddress("wglCreateContextAttribsARB"))
  if createAttribs == nil:
    # Драйвер без расширения ARB_create_context — остаётся контекст 2.1.
    # Это не ошибка сама по себе, но 3.3 на нём не будет: сообщим об этом
    # честно, а не упадём позже на загрузке функций.
    result.hglrc = temp
    result.major = glGetInt(0x821B)  # GL_MAJOR_VERSION, есть только с 3.0
    result.minor = glGetInt(0x821C)
    result.core = false
    if result.major < major:
      discard wglMakeCurrent(nil, nil)
      discard wglDeleteContext(temp)
      raise newException(GraphicsError,
        "OpenGL: драйвер не поддерживает wglCreateContextAttribsARB, " &
        "контекст " & $major & "." & $minor & " недоступен")
    return

  var flags = 0'i32
  if debugContext: flags = WGL_CONTEXT_DEBUG_BIT_ARB
  # Массив атрибутов WGL — ровно int32: `wglCreateContextAttribsARB` читает его
  # как пары (имя, значение) и не знает про Nim-овский `int` (64 бита на x64).
  var attribs = [
    int32(WGL_CONTEXT_MAJOR_VERSION_ARB), int32(major),
    int32(WGL_CONTEXT_MINOR_VERSION_ARB), int32(minor),
    int32(WGL_CONTEXT_PROFILE_MASK_ARB),
    (if core: WGL_CONTEXT_CORE_PROFILE_BIT_ARB else: 0'i32),
    int32(WGL_CONTEXT_FLAGS_ARB), flags,
    0'i32]

  let ctx = createAttribs(result.hdc, nil, addr attribs[0])
  # Временный контекст больше не нужен: его удаление до `MakeCurrent` нового
  # было бы ошибкой (текущий контекст удалять нельзя), поэтому сначала
  # переключаемся, потом удаляем.
  if ctx == nil:
    discard wglMakeCurrent(nil, nil)
    discard wglDeleteContext(temp)
    raise newException(GraphicsError,
      "OpenGL: не удалось создать контекст " & $major & "." & $minor &
      " core=" & $core)

  if wglMakeCurrent(result.hdc, ctx) == 0:
    discard wglDeleteContext(ctx)
    discard wglDeleteContext(temp)
    raise newException(GraphicsError, "OpenGL: wglMakeCurrent (новый контекст) не удался")
  discard wglDeleteContext(temp)
  result.hglrc = ctx
  w.hglrc = ctx

proc makeCurrent*(c: GlContext) =
  ## Делает контекст текущим в вызывающем потоке.
  if c == nil or c.hglrc == nil: return
  if wglMakeCurrent(c.hdc, c.hglrc) == 0:
    raise newException(GraphicsError, "OpenGL: wglMakeCurrent не удался")

proc swapBuffers*(c: GlContext) =
  ## Показывает кадр: у OpenGL обмен буферов делает GDI, а не наш код.
  discard wglSwapBuffersImpl(c.hdc)

proc destroy*(c: GlContext) =
  ## Освобождает контекст. Идемпотентно.
  if c == nil: return
  if c.hglrc != nil:
    discard wglMakeCurrent(nil, nil)
    discard wglDeleteContext(c.hglrc)
    c.hglrc = nil
  if c.hdc != nil:
    discard releaseDC(c.hwnd, c.hdc)
    c.hdc = nil
# ---------------------------------------------------------------------------
# Контекст 4.3
# ---------------------------------------------------------------------------

proc loadGl43*(core: bool) =
  ## Догружает функции, которые нужны бэкенду Nimedia, и проверяет, что
  ## драйвер дал адреса.
  ##
  ## loadGlFunctions из opengl_core грузит базовый набор; здесь — то, чего
  ## нет в старом списке: рисование без индексов, base vertex, scissor.
  ## glGetStringi и glDebugMessageCallback грузятся отдельно: они есть
  ## только в core-профиле 3.0+ и в 4.3 соответственно.
  load(glDrawArrays, GlDrawArraysProc)
  load(glDrawElementsBaseVertex, GlDrawElementsBaseVertexProc)
  load(glScissor, GlScissorProc)
  load(glGenerateMipmap, GlGenerateMipmapProc)
  load(glFinish, GlFinishProc)
  if core:
    load(glGetStringi, GlGetStringiProc)

proc createGl43Context*(w: Window): GlContext =
  ## Контекст OpenGL 4.3 core (или 4.5, если драйвер его даёт).
  ##
  ## 4.3 — минимальная версия, где есть всё нужное Nimedia: привязка
  ## униформы по блоку, SSBO, compute-шейдеры. 4.5 пробуется первой ради
  ## glClipControl: без неё глубина из [0, 1] растягивается в [-1, 1] и
  ## половина точности буфера глубины пропадает впустую.
  ##
  ## `SetPixelFormat` для окна можно вызвать только один раз, поэтому
  ## откат на 4.3 делается на том же DC: формат пикселя от версии контекста
  ## не зависит.
  try:
    result = newGlContext(w, 4, 5, true, debugContext = false)
  except GraphicsError:
    w.hglrc = nil
    result = newGlContext(w, 4, 3, true, debugContext = false)