## COM-привязки Direct2D, DirectWrite, DXGI, D3D11 и WIC.

when not defined(windows):
  {.error: "d2dcom доступен только на Windows".}

import std/strutils
import gfx/types as gfxTypes

type
  HRESULT* = int32
  GUID* = object
    Data1*: uint32
    Data2*: uint16
    Data3*: uint16
    Data4*: array[8, uint8]

  D2D1_POINT_2F* {.bycopy.} = object
    x*, y*: float32
  D2D1_SIZE_U* = object
    width*, height*: uint32
  D2D1_SIZE_F* = object
    width*, height*: float32
  D2D1_RECT_F* = object
    left*, top*, right*, bottom*: float32
  D2D1_RECT_U* = object
    left*, top*, right*, bottom*: uint32
  D2D1_COLOR_F* = object
    r*, g*, b*, a*: float32
  D2D1_MATRIX_3X2_F* = object
    m11*, m12*, m21*, m22*, m31*, m32*: float32
  D2D1_PIXEL_FORMAT* = object
    format*: uint32
    alphaMode*: uint32
  D2D1_BITMAP_PROPERTIES1* = object
    pixelFormat*: D2D1_PIXEL_FORMAT
    dpiX*, dpiY*: float32
    bitmapOptions*: uint32
    colorContext*: pointer
  D2D1_BRUSH_PROPERTIES* = object
    opacity*: float32
    transform*: D2D1_MATRIX_3X2_F

  DWRITE_GLYPH_OFFSET* = object
    advanceOffset*: float32
    ascenderOffset*: float32
  DWRITE_GLYPH_RUN* = object
    fontFace*: pointer
    fontEmSize*: float32
    glyphCount*: uint32
    glyphIndices*: ptr uint16
    glyphAdvances*: ptr float32
    glyphOffsets*: ptr DWRITE_GLYPH_OFFSET
    isSideways*: int32
    bidiLevel*: uint32
  DWRITE_FONT_METRICS* = object
    designUnitsPerEm*: uint16
    ascent*: uint16
    descent*: uint16
    lineGap*: int16
    capHeight*: uint16
    xHeight*: uint16
    underlinePosition*: int16
    underlineThickness*: uint16
    strikethroughPosition*: int16
    strikethroughThickness*: uint16
  DWRITE_GLYPH_METRICS* = object
    leftSideBearing*: int32
    advanceWidth*: uint32
    rightSideBearing*: int32
    topSideBearing*: int32
    advanceHeight*: uint32
    bottomSideBearing*: int32
    verticalOriginY*: int32

  DWRITE_MATRIX* {.bycopy.} = object
    ## Матрица 2x3 для GlyphRunAnalysis: та же раскладка, что у D2D.
    m11*, m12*, m21*, m22*, dx*, dy*: float32

  DWRITE_RENDERED_GLYPH_METRICS* = object
    ## Метрики одного отрисованного глифа.
    blackBox*: array[4, int32]
      ## left, top, right, bottom — чёрный ящик глифа в пикселях текстуры.
    baseGlyph*: uint16

  DWRITE_GLYPH_RUN_DESCRIPTION* = object
    ## Описание прогона: часть необязательна, при отрисовке можно nil.
    localeName*: ptr uint16
    string*: ptr uint16
    stringLength*: uint32
    clusterMap*: ptr uint16
    textPosition*: uint32

  DXGI_SAMPLE_DESC* = object
    Count*: uint32
    Quality*: uint32
  DXGI_SWAP_CHAIN_DESC1* = object
    Width*: uint32
    Height*: uint32
    Format*: uint32
    Stereo*: int32
    SampleDesc*: DXGI_SAMPLE_DESC
    BufferUsage*: uint32
    BufferCount*: uint32
    Scaling*: uint32
    SwapEffect*: uint32
    AlphaMode*: uint32
    Flags*: uint32

  D3D11_TEXTURE2D_DESC* = object
    Width*: uint32
    Height*: uint32
    MipLevels*: uint32
    ArraySize*: uint32
    Format*: uint32
    SampleDesc*: DXGI_SAMPLE_DESC
    Usage*: uint32
    BindFlags*: uint32
    CPUAccessFlags*: uint32
    MiscFlags*: uint32
  D3D11_SUBRESOURCE_DATA* = object
    pSysMem*: pointer
    SysMemPitch*: uint32
    SysMemSlicePitch*: uint32
  D3D11_BUFFER_DESC* = object
    ByteWidth*: uint32
    Usage*: uint32
    BindFlags*: uint32
    CPUAccessFlags*: uint32
    MiscFlags*: uint32
    StructureByteStride*: uint32
  D3D11_INPUT_ELEMENT_DESC* = object
    SemanticName*: cstring
    SemanticIndex*: uint32
    Format*: uint32
    InputSlot*: uint32
    AlignedByteOffset*: uint32
    InputSlotClass*: uint32
    InstanceDataStepRate*: uint32
  D3D11_VIEWPORT* = object
    TopLeftX*: float32
    TopLeftY*: float32
    Width*: float32
    Height*: float32
    MinDepth*: float32
    MaxDepth*: float32
  D3D11_RECT* = object
    left*, top*, right*, bottom*: int32
  D3D11_BOX* = object
    left*, top*, front*, right*, bottom*, back*: uint32
  D3D11_MAPPED_SUBRESOURCE* = object
    pData*: pointer
    RowPitch*: uint32
    DepthPitch*: uint32
  D3D11_RENDER_TARGET_BLEND_DESC* = object
    BlendEnable*: int32
    SrcBlend*: uint32
    DestBlend*: uint32
    BlendOp*: uint32
    SrcBlendAlpha*: uint32
    DestBlendAlpha*: uint32
    BlendOpAlpha*: uint32
    RenderTargetWriteMask*: uint8
  D3D11_BLEND_DESC* = object
    AlphaToCoverageEnable*: int32
    IndependentBlendEnable*: int32
    RenderTarget*: array[8, D3D11_RENDER_TARGET_BLEND_DESC]
  D3D11_RASTERIZER_DESC* = object
    FillMode*: uint32
    CullMode*: uint32
    FrontCounterClockwise*: int32
    DepthBias*: int32
    DepthBiasClamp*: float32
    SlopeScaledDepthBias*: float32
    DepthClipEnable*: int32
    ScissorEnable*: int32
    MultisampleEnable*: int32
    AntialiasedLineEnable*: int32
  D3D11_SAMPLER_DESC* = object
    Filter*: uint32
    AddressU*: uint32
    AddressV*: uint32
    AddressW*: uint32
    MipLODBias*: float32
    MaxAnisotropy*: uint32
    ComparisonFunc*: uint32
    BorderColor*: array[4, float32]
    MinLOD*: float32
    MaxLOD*: float32
  D3D11_DEPTH_STENCIL_DESC* = object
    ## Состояние теста и записи глубины.
    ##
    ## Для 3D-кадра достаточно глубины: шаблон выключен, сравнение `LESS`,
    ## запись включена. Без этого состояния D3D11 не включает тест глубины
    ## сам — дальние грани куба рисовались бы поверх ближних.
    DepthEnable*: int32
    DepthWriteMask*: uint32
    DepthFunc*: uint32
    StencilEnable*: int32
    StencilReadMask*: uint8
    StencilWriteMask*: uint8
    FrontFace*: D3D11_DEPTH_STENCILOP_DESC
    BackFace*: D3D11_DEPTH_STENCILOP_DESC
  D3D11_DEPTH_STENCILOP_DESC* = object
    StencilFailOp*: uint32
    StencilDepthFailOp*: uint32
    StencilPassOp*: uint32
    StencilFunc*: uint32
  D3D11_DEPTH_STENCIL_VIEW_DESC* = object
    Format*: uint32
    ViewDimension*: uint32
    Flags*: uint32
    Texture2D*: D3D11_TEX2D_DSV
  D3D11_TEX2D_DSV* = object
    MipSlice*: uint32
  D3D11_RENDER_TARGET_VIEW_DESC* = object
    ## Описание RTV. Нужно мультисэмплинговой цели: у неё измерение
    ## TEXTURE2DMS, а с обычным TEXTURE2D драйвер ресурс отвергает.
    Format*: uint32
    ViewDimension*: uint32
    Texture2D*: D3D11_TEX2D_RTV
  D3D11_TEX2D_RTV* = object
    MipSlice*: uint32
  D3D11_TEX2D_SRV* = object
    MostDetailedMip*: uint32
    MipLevels*: uint32
  D3D11_SHADER_RESOURCE_VIEW_DESC* = object
    ## Описание SRV. Нужно, когда формат ресурса и формат чтения разные:
    ## у глубины ресурс типовой (R32_TYPELESS), а читается как R32_FLOAT.
    Format*: uint32
    ViewDimension*: uint32
    Texture2D*: D3D11_TEX2D_SRV
  D3D11_MESSAGE* = object
    ## Одно сообщение отладочного слоя из ID3D11InfoQueue.
    ##
    ## GetMessage копирует в буфер вызывающего и саму структуру, и текст:
    ## описание лежит в том же буфере сразу за структурой (pDescription
    ## указывает внутрь него), поэтому буфер обязан вмещать
    ## sizeof(D3D11_MESSAGE) + DescriptionByteLength байт — это и есть
    ## размер, который отдаёт первый вызов GetMessage без буфера. Структура
    ## в 32 байта на стеке здесь не годится: слой затрёт соседние данные.
    ## DescriptionByteLength — длина описания в байтах; завершающий ноль
    ## может входить в неё, а может и нет — читатель обрезает `\0` по факту.
    Category*: uint32
    Severity*: uint32
    ID*: int32
    pDescription*: cstring
    DescriptionByteLength*: csize_t
  DXGI_ADAPTER_DESC* = object
    ## Описание адаптера: имя, идентификаторы и объём памяти.
    ##
    ## Размер — 304 байта (`Description` занимает 256), и это важно: если
    ## принять структуру в буфер меньшего размера, `GetDesc` перепишет
    ## соседние локальные переменные на стеке. Именно так и появляется
    ## «SIGSEGV на ровном месте» через два вызова после чтения имени.
    Description*: array[128, uint16]
    VendorId*: uint32
    DeviceId*: uint32
    SubSysId*: uint32
    Revision*: uint32
    DedicatedVideoMemory*: uint64
    DedicatedSystemMemory*: uint64
    SharedSystemMemory*: uint64
    AdapterLuid*: array[8, byte]

  DXGI_QUERY_VIDEO_MEMORY_INFO* = object
    ## Сколько видеопамяти занято по мнению DXGI (IDXGIAdapter3).
    ##
    ## Три числа отвечают на разные вопросы, и путать их нельзя:
    ##
    ## * `Budget` — сколько драйвер РАЗРЕШАЕТ занять приложению сейчас. Он
    ##   меняется на ходу: система отдаёт память другим приложениям и
    ##   забирает её назад;
    ## * `CurrentUsage` — сколько занято фактически, включая скрытые от
    ##   реестра Nimedia выделения драйвера (выравнивание, тайлинг);
    ## * `AvailableForReservation` — сколько можно зарезервировать заранее.
    ##
    ## Именно `CurrentUsage` отвечает на вопрос «отдал ли драйвер память
    ## после destroy текстуры»: сводка memoryStats считает только то, что
    ## создало приложение, а драйвер может держать освобождённое в своём
    ## пуле.
    Budget*: uint64
    CurrentUsage*: uint64
    AvailableForReservation*: uint64
    CurrentReservation*: uint64

export gfxTypes.GraphicsError

# ---------------------------------------------------------------------------
# GUID-ы
# ---------------------------------------------------------------------------

const
  IID_ID2D1Factory* = GUID(Data1: 0x06152247'u32, Data2: 0x6f50'u16, Data3: 0x465a'u16,
    Data4: [0x92'u8, 0x45, 0x11, 0x8b, 0xfd, 0x3b, 0x60, 0x07])
  IID_ID2D1Factory1* = GUID(Data1: 0xbb12d362'u32, Data2: 0xdaee'u16, Data3: 0x4b9a'u16,
    Data4: [0xaa'u8, 0x1d, 0x14, 0xba, 0x40, 0x1c, 0xfa, 0x1f])
  IID_ID2D1Device* = GUID(Data1: 0x47dd575d'u32, Data2: 0xac05'u16, Data3: 0x4cdd'u16,
    Data4: [0x80'u8, 0x49, 0x9b, 0x02, 0xcd, 0x16, 0xf4, 0x4c])
  IID_ID2D1DeviceContext* = GUID(Data1: 0xe8f7fe7a'u32, Data2: 0x191c'u16, Data3: 0x466d'u16,
    Data4: [0xad'u8, 0x95, 0x97, 0x56, 0x78, 0xbd, 0xa9, 0x98])
  IID_ID2D1Bitmap1* = GUID(Data1: 0xa898a84c'u32, Data2: 0x3873'u16, Data3: 0x4588'u16,
    Data4: [0xb0'u8, 0x8b, 0xeb, 0xbf, 0x97, 0x8d, 0xf0, 0x41])
  IID_IDWriteFactory* = GUID(Data1: 0xb859ee5a'u32, Data2: 0xd838'u16, Data3: 0x4b5b'u16,
    Data4: [0xa2'u8, 0xe8, 0x1a, 0xdc, 0x7d, 0x93, 0xdb, 0x48])
  IID_IDWriteGlyphRunAnalysis* = GUID(Data1: 0x7d97dbf7'u32, Data2: 0xe085'u16,
    Data3: 0x42d4'u16,
    Data4: [0x81'u8, 0xe3, 0x76, 0x89, 0x78, 0x28, 0x3e, 0x49])
  IID_IDWriteRenderingParams* = GUID(Data1: 0x2f0da53a'u32, Data2: 0x2add'u16,
    Data3: 0x47cd'u16,
    Data4: [0x9f'u8, 0xee, 0xd9, 0x7a, 0x3d, 0x4a, 0x8f, 0x11])
  IID_IDXGIDevice* = GUID(Data1: 0x54ec77fa'u32, Data2: 0x1377'u16, Data3: 0x44e6'u16,
    Data4: [0x8c'u8, 0x32, 0x88, 0xfd, 0x5f, 0x44, 0xc8, 0x4c])
  IID_IDXGIAdapter3* = GUID(Data1: 0x645967a4'u32, Data2: 0x1392'u16,
    Data3: 0x4319'u16,
    Data4: [0xa7'u8, 0x98, 0x80, 0x53, 0xce, 0x3e, 0x93, 0xfd])
    ## IDXGIAdapter3 — нужен для QueryVideoMemoryInfo. На Windows 10 он
    ## есть у любого WDDM 2.0-адаптера; на старых системах QueryInterface
    ## вернёт ошибку, и вызывающий получит нули вместо падения.
  IID_IDXGIAdapter* = GUID(Data1: 0x2411e7e1'u32, Data2: 0x12ac'u16,
    Data3: 0x4ccf'u16,
    Data4: [0xbd'u8, 0x14, 0x97, 0x98, 0xe8, 0x53, 0x4d, 0xc0])
    ## Базовый IDXGIAdapter.
    ##
    ## Нужен именно он в `IDXGIObject::GetParent`: метод запрашивает у
    ## родителя интерфейс по IID, и если передать туда IID_IDXGIDevice (как
    ## было в adapterName), DXGI честно отвечает E_NOINTERFACE — устройство
    ## ведь не является своим же родителем. Ошибка была незаметной, потому
    ## что adapterName при отказе тихо возвращает строку «Direct3D 11»,
    ## и имя выглядело просто неинформативным.
  IID_IDXGIFactory1* = GUID(Data1: 0x770aae78'u32, Data2: 0xf26f'u16,
    Data3: 0x4dba'u16,
    Data4: [0xa8'u8, 0x29, 0x25, 0x3c, 0x83, 0xd1, 0xb3, 0x87])
    ## IDXGIFactory1 — нужен, чтобы дойти от адаптера до его номера в списке
    ## (EnumAdapters1), если понадобится выбрать другой адаптер.
  IID_IDXGIFactory2* = GUID(Data1: 0x50c83a1c'u32, Data2: 0xe072'u16, Data3: 0x4c48'u16,
    Data4: [0x87'u8, 0xb0, 0x36, 0x30, 0xfa, 0x36, 0xa6, 0xd0])
  IID_IDXGISwapChain1* = GUID(Data1: 0x790a45f7'u32, Data2: 0x0d42'u16, Data3: 0x4876'u16,
    Data4: [0x98'u8, 0x3a, 0x0a, 0x55, 0xcf, 0xe6, 0xf4, 0xaa])
  IID_IDXGISurface* = GUID(Data1: 0xcafcb56c'u32, Data2: 0x6ac3'u16, Data3: 0x4889'u16,
    Data4: [0xbf'u8, 0x47, 0x9e, 0x23, 0xbb, 0xd2, 0x60, 0xec])
  IID_ID3D11Texture2D* = GUID(Data1: 0x6f15aaf2'u32, Data2: 0xd208'u16, Data3: 0x4e89'u16,
    Data4: [0x9a'u8, 0xb4, 0x48, 0x95, 0x35, 0xd3, 0x4f, 0x9c])
  IID_ID3D11Device* = GUID(Data1: 0xdb6f6ddb'u32, Data2: 0xac77'u16, Data3: 0x4e88'u16,
    Data4: [0x82'u8, 0x53, 0x81, 0x9d, 0xf9, 0xbb, 0xf1, 0x40])
  IID_ID3D11DeviceContext* = GUID(Data1: 0xc0bfa96c'u32, Data2: 0xe089'u16, Data3: 0x44fb'u16,
    Data4: [0x8e'u8, 0xaf, 0x26, 0xf8, 0x79, 0x61, 0x90, 0xda])
  CLSID_WICImagingFactory* = GUID(Data1: 0xcacaf262'u32, Data2: 0x9370'u16, Data3: 0x4615'u16,
    Data4: [0xa1'u8, 0x3b, 0x9f, 0x55, 0x39, 0xda, 0x4c, 0x0a])
  IID_IWICImagingFactory* = GUID(Data1: 0xec5ec8a9'u32, Data2: 0xc395'u16, Data3: 0x4314'u16,
    Data4: [0x9c'u8, 0x77, 0x54, 0xd7, 0xa9, 0x35, 0xff, 0x70])
  GUID_WICPixelFormat32bppRGBA* = GUID(Data1: 0xf5c7ad2d'u32, Data2: 0x6a8d'u16, Data3: 0x43dd'u16,
    Data4: [0xa7'u8, 0xa8, 0xa2, 0x99, 0x35, 0x26, 0x1a, 0xe9])
  # Отладка: интерфейсы слоя отладки D3D11 и имя объекта для его отчётов.
  # GUID-ы сверены с d3d11sdklayers.h и d3dcommon.h (Windows SDK 10.0.22621.0);
  # все три изначально были неверны и давали E_NOINTERFACE на QI.
  IID_ID3D11Debug* = GUID(Data1: 0x79cf2233'u32, Data2: 0x7536'u16, Data3: 0x4948'u16,
    Data4: [0x9d'u8, 0x36, 0x1e, 0x46, 0x92, 0xdc, 0x57, 0x60])
  IID_ID3D11InfoQueue* = GUID(Data1: 0x6543dbb6'u32, Data2: 0x1b48'u16, Data3: 0x42f5'u16,
    Data4: [0xab'u8, 0x82, 0xe9, 0x7e, 0xc7, 0x43, 0x26, 0xf6])
  # WKPDID_D3DDebugObjectName: с этим «частным» идентификатором в
  # SetPrivateData записывается имя объекта, которое затем печатает
  # ReportLiveDeviceObjects. Без имени живой объект в отчёте не отличить
  # от соседних — отчёт бесполезен для поиска виновника утечки.
  WKPDID_D3DDebugObjectName* = GUID(Data1: 0x429b8c22'u32, Data2: 0x9188'u16, Data3: 0x4b0c'u16,
    Data4: [0x87'u8, 0x42, 0xac, 0xb0, 0xbf, 0x85, 0xc2, 0x00])

# ---------------------------------------------------------------------------
# Константы D2D/DWrite/DXGI/D3D11/WIC
# ---------------------------------------------------------------------------

const
  S_OK* = 0'i32
  S_FALSE* = 1'i32
  COINIT_APARTMENTTHREADED* = 0x2'u32
  COINIT_DISABLE_OLE1DDE* = 0x4'u32
  CLSCTX_INPROC_SERVER* = 0x1'u32

  D2D1_FACTORY_TYPE_SINGLE_THREADED* = 0'i32
  D2D1_ALPHA_MODE_PREMULTIPLIED* = 1'u32
  D2D1_ALPHA_MODE_STRAIGHT* = 2'u32
  D2D1_ALPHA_MODE_IGNORE* = 3'u32
  D2D1_BITMAP_OPTIONS_TARGET* = 0x1'u32
  D2D1_BITMAP_OPTIONS_CANNOT_DRAW* = 0x2'u32
  D2D1_ANTIALIAS_MODE_PER_PRIMITIVE* = 0'u32
  D2D1_ANTIALIAS_MODE_ALIASED* = 1'u32
  D2D1_TEXT_ANTIALIAS_MODE_DEFAULT* = 0'u32
  D2D1_TEXT_ANTIALIAS_MODE_CLEARTYPE* = 1'u32
  D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE* = 2'u32
  D2D1_TEXT_ANTIALIAS_MODE_ALIASED* = 3'u32
  DWRITE_MEASURING_MODE_NATURAL* = 0'u32
  D2D1_PRIMITIVE_BLEND_SOURCE_OVER* = 0'u32
  D2D1_DRAW_TEXT_OPTIONS_NONE* = 0'u32
  D2D1_MEASURING_MODE_NATURAL* = 0'u32
  D2D1_DEVICE_CONTEXT_OPTIONS_NONE* = 0'u32
  D2D1_INTERPOLATION_MODE_LINEAR* = 1'u32
  D2D1_INTERPOLATION_MODE_NEAREST_NEIGHBOR* = 0'u32

  DWRITE_FACTORY_TYPE_SHARED* = 0'i32
  DWRITE_FONT_WEIGHT_NORMAL* = 400'u32
  DWRITE_FONT_WEIGHT_BOLD* = 700'u32
  DWRITE_FONT_STRETCH_NORMAL* = 5'u32
  DWRITE_FONT_STYLE_NORMAL* = 0'u32
  DWRITE_FONT_STYLE_ITALIC* = 2'u32
  DWRITE_FONT_FACE_TYPE_CFF* = 0'u32
  DWRITE_FONT_FACE_TYPE_TRUETYPE* = 1'u32
  DWRITE_FONT_FACE_TYPE_OPENTYPE_COLLECTION* = 2'u32
  DWRITE_FONT_FACE_TYPE_TYPE1* = 3'u32
  DWRITE_FONT_FACE_TYPE_VECTOR* = 4'u32
  DWRITE_FONT_FACE_TYPE_BITMAP* = 5'u32
  DWRITE_FONT_FACE_TYPE_RAW_CFF* = 6'u32
  DWRITE_FONT_FACE_TYPE_UNKNOWN* = 7'u32
  DWRITE_FONT_SIMULATIONS_NONE* = 0'u32

  DXGI_FORMAT_UNKNOWN* = 0'u32
  DXGI_FORMAT_B8G8R8A8_UNORM* = 87'u32
  DXGI_FORMAT_R8G8B8A8_UNORM* = 28'u32
  DXGI_FORMAT_R16_UINT* = 57'u32
  DXGI_FORMAT_R32G32B32_FLOAT* = 6'u32
  DXGI_FORMAT_R32G32B32A32_FLOAT* = 2'u32
  DXGI_FORMAT_R32G32_FLOAT* = 16'u32
  DXGI_FORMAT_R32G32_UINT* = 17'u32
  DXGI_FORMAT_R32_FLOAT* = 41'u32
  DXGI_FORMAT_R32_TYPELESS* = 39'u32
  DXGI_FORMAT_R32_UINT* = 42'u32
  D3D11_INPUT_PER_VERTEX_DATA* = 0'u32
  D3D11_INPUT_PER_INSTANCE_DATA* = 1'u32
  D2D1_DRAWING_STYLE_FILLED* = 0'u32
  DXGI_USAGE_RENDER_TARGET_OUTPUT* = 0x20'u32
  DXGI_SCALING_STRETCH* = 0'u32
    ## DXGI растягивает последний кадр под текущий размер окна.
    ##
    ## Для интерфейса это зло: пока приложение не нарисует кадр нового
    ## размера, человек видит РАСТЯНУТЫЙ старый — с плывущими на пиксель
    ## виджетами. Именно это и выглядело как «подёргивание» при
    ## перетаскивании границы окна.
  DXGI_SCALING_NONE* = 1'u32
    ## Кадр рисуется в исходном масштабе, свободное место остаётся как есть.
    ##
    ## При смене размера окна между кадрами видна полоса фона, а не
    ## растянутая картинка. Для интерфейса это правильнее: однородный фон
    ## незаметен, а растянутый текст — заметен сразу.
  DXGI_SWAP_EFFECT_DISCARD* = 0'u32
  DXGI_SWAP_EFFECT_SEQUENTIAL* = 1'u32
  DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL* = 2'u32
  DXGI_SWAP_EFFECT_FLIP_DISCARD* = 4'u32
  DXGI_ALPHA_MODE_IGNORE* = 3'u32
  DXGI_ERROR_WAS_STILL_DRAWING* = 0x887A000A'i32

  D3D_DRIVER_TYPE_HARDWARE* = 1'u32
  D3D_DRIVER_TYPE_WARP* = 5'u32
  D3D11_CREATE_DEVICE_BGRA_SUPPORT* = 0x20'u32
  D3D11_CREATE_DEVICE_DEBUG* = 0x2'u32
  D3D11_SDK_VERSION* = 7'u32
  D3D11_USAGE_DEFAULT* = 0'u32
  D3D11_USAGE_DYNAMIC* = 2'u32
  D3D11_USAGE_STAGING* = 3'u32
  D3D11_CPU_ACCESS_WRITE* = 0x10000'u32
  D3D11_CPU_ACCESS_READ* = 0x20000'u32
  D3D11_BIND_VERTEX_BUFFER* = 0x1'u32
  D3D11_BIND_INDEX_BUFFER* = 0x2'u32
  D3D11_BIND_CONSTANT_BUFFER* = 0x4'u32
  D3D11_BIND_SHADER_RESOURCE* = 0x8'u32
  D3D11_BIND_RENDER_TARGET* = 0x20'u32
  D3D11_MAP_WRITE_DISCARD* = 4'u32
  D3D11_MAP_WRITE_NO_OVERWRITE* = 2'u32
  D3D11_MAP_READ* = 1'u32
  D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST* = 4'u32
  D3D11_FILTER_MIN_MAG_MIP_POINT* = 0'u32
  D3D11_FILTER_MIN_MAG_MIP_LINEAR* = 0x15'u32
  D3D11_TEXTURE_ADDRESS_CLAMP* = 3'u32
  D3D11_COMPARISON_ALWAYS* = 8'u32
  D3D11_BLEND_ZERO* = 1'u32
  D3D11_BLEND_ONE* = 2'u32
  D3D11_BLEND_SRC_ALPHA* = 5'u32
  D3D11_BLEND_INV_SRC_ALPHA* = 6'u32
  D3D11_BLEND_DEST_COLOR* = 9'u32
  D3D11_BLEND_SRC_COLOR* = 3'u32
  D3D11_BLEND_OP_ADD* = 1'u32
  D3D11_COLOR_WRITE_ENABLE_ALL* = 0x0F'u8
  D3D11_FILL_SOLID* = 3'u32
  D3D11_FILL_WIREFRAME* = 2'u32
  D3D11_CULL_NONE* = 1'u32
  D3D11_CULL_FRONT* = 2'u32
  D3D11_CULL_BACK* = 3'u32
  D3D11_COMPARISON_NEVER* = 1'u32
  D3D11_COMPARISON_LESS* = 2'u32
  D3D11_COMPARISON_EQUAL* = 3'u32
  D3D11_COMPARISON_LESS_EQUAL* = 4'u32

  # Глубина: без буфера глубины и состояния DepthStencilState Direct3D 11
  # тест глубины не включает — дальней грани куба рисовались бы поверх
  # ближних. Константы повторяют d3d11.h.
  D3D11_BIND_DEPTH_STENCIL* = 0x40'u32
  # В D3D11_DSV_DIMENSION нулю соответствует UNKNOWN, а TEXTURE2D — это 3:
  # в отличие от DXGI-форматов, нумерация начинается с «неизвестно», и
  # перепутанное значение драйвер молча отвергает с E_INVALIDARG.
  D3D11_DSV_DIMENSION_TEXTURE2D* = 3'u32
  # TEXTURE2DMS — представление мультисэмплинговой текстуры. У него нет
  # MipSlice: выборки считываются все сразу, поэтому описание короче.
  D3D11_DSV_DIMENSION_TEXTURE2DMS* = 4'u32
  D3D11_RTV_DIMENSION_TEXTURE2DMS* = 4'u32
  D3D11_DEPTH_WRITE_MASK_ZERO* = 0'u32
  D3D11_DEPTH_WRITE_MASK_ALL* = 1'u32
  D3D11_STENCIL_OP_KEEP* = 1'u32
  # Флаги очистки представления глубины-трафарета: clearFlags — их сумма.
  D3D11_CLEAR_DEPTH* = 0x1'u32
  D3D11_CLEAR_STENCIL* = 0x2'u32
  DXGI_FORMAT_D32_FLOAT* = 40'u32
  DXGI_FORMAT_D24_UNORM_S8_UINT* = 45'u32
  DXGI_FORMAT_R16G16B16A16_FLOAT* = 10'u32

  # Отладка памяти. Отчёт ReportLiveDeviceObjects задаётся суммой флагов:
  # SUMMARY — сводка по типам, DETAIL — каждый объект со своим именем и
  # refcount-ом, IGNORE_INTERNAL — спрятать внутренние объекты драйвера
  # (без него в отчёте сотни чужих записей, а не наши утечки).
  D3D11_RLDO_SUMMARY* = 0x1'u32
  D3D11_RLDO_DETAIL* = 0x2'u32
  D3D11_RLDO_IGNORE_INTERNAL* = 0x4'u32
  # Маска SetFeatureMask: слой отладки умеет сам гонять кадры
  # (flush/finish/present после каждого прохода) — для отладки таймингов,
  # в обычной работе выключено.
  D3D11_DEBUG_FEATURE_FLUSH_PER_RENDER_PASS* = 0x1'u32
  D3D11_DEBUG_FEATURE_FINISH_PER_RENDER_PASS* = 0x2'u32
  D3D11_DEBUG_FEATURE_PRESENT_PER_RENDER_PASS* = 0x4'u32
  # Серьёзность сообщения ID3D11InfoQueue.
  D3D11_MESSAGE_SEVERITY_CORRUPTION* = 0'u32
  D3D11_MESSAGE_SEVERITY_ERROR* = 1'u32
  D3D11_MESSAGE_SEVERITY_WARNING* = 2'u32
  D3D11_MESSAGE_SEVERITY_INFO* = 3'u32

  WICDecodeMetadataCacheOnDemand* = 0'u32
  WICBitmapDitherTypeNone* = 0'u32
  WICBitmapPaletteTypeCustom* = 0'u32

# ---------------------------------------------------------------------------
# COM: доступ к методам
# ---------------------------------------------------------------------------

type
  ComSlot* = pointer
  QueryInterfaceProc* = proc(self: pointer; riid: ptr GUID; ppv: ptr pointer): HRESULT {.stdcall.}
  AddRefProc* = proc(self: pointer): uint32 {.stdcall.}
  ReleaseProc* = proc(self: pointer): uint32 {.stdcall.}

proc comSlot*(self: pointer; index: int): pointer {.inline.} =
  ## Адрес метода index в vtable. Первый указатель объекта — сама vtable.
  let vt = cast[ptr UncheckedArray[pointer]](self)[0]
  cast[ptr UncheckedArray[pointer]](vt)[index]

proc comAddRef*(self: pointer) {.inline.} =
  if self != nil:
    discard cast[AddRefProc](comSlot(self, 1))(self)

proc comRelease*(self: pointer) {.inline.} =
  if self != nil:
    discard cast[ReleaseProc](comSlot(self, 2))(self)

proc comReleaseCount*(self: pointer): uint32 {.inline.} =
  ## Release с результатом: COM-Release возвращает остаточный refcount.
  ##
  ## Полезно при отладке: если после «последнего» Release счётчик не 0,
  ## объект ещё кем-то удерживается — например, привязкой к контексту
  ## (законно: она живёт до следующей привязки или до close) или пропущенным
  ## comRelease в своём же коде (недосмотр).
  if self == nil: return 0
  cast[ReleaseProc](comSlot(self, 2))(self)

proc comQuery*(self: pointer; iid: ptr GUID; outPtr: ptr pointer): HRESULT {.inline.} =
  if self == nil: return -1
  result = cast[QueryInterfaceProc](comSlot(self, 0))(self, iid, outPtr)

proc checkHr*(hr: HRESULT; what: string) =
  ## Ошибка COM — исключение с человеческим именем операции.
  if hr < 0:
    raise newException(GraphicsError, what & " (HRESULT 0x" &
      toHex(cast[uint32](hr), 8) & ")")

# ---------------------------------------------------------------------------
# D2D1
# ---------------------------------------------------------------------------

type
  D2D1CreateFactoryProc* = proc(factoryType: int32; riid: ptr GUID;
    factoryOptions: pointer; factory: ptr pointer): HRESULT {.stdcall.}
  D2D1Factory1CreateDeviceProc* = proc(self: pointer; dxgiDevice: pointer;
    d2dDevice: ptr pointer): HRESULT {.stdcall.}
  D2D1DeviceCreateContextProc* = proc(self: pointer; options: uint32;
    context: ptr pointer): HRESULT {.stdcall.}
  D2D1DeviceContextCreateBitmapFromDxgiSurfaceProc* = proc(self: pointer;
    surface: pointer; props: ptr D2D1_BITMAP_PROPERTIES1;
    bitmap: ptr pointer): HRESULT {.stdcall.}
  D2D1DeviceContextSetTargetProc* = proc(self: pointer; image: pointer) {.stdcall.}
  D2D1RenderTargetBeginDrawProc* = proc(self: pointer) {.stdcall.}
  D2D1RenderTargetEndDrawProc* = proc(self: pointer; tag1, tag2: ptr uint64): HRESULT {.stdcall.}
  D2D1RenderTargetFlushProc* = proc(self: pointer; tag1, tag2: ptr uint64): HRESULT {.stdcall.}
  D2D1RenderTargetClearProc* = proc(self: pointer; color: ptr D2D1_COLOR_F) {.stdcall.}
  D2D1RenderTargetSetTransformProc* = proc(self: pointer; transform: ptr D2D1_MATRIX_3X2_F) {.stdcall.}
  D2D1RenderTargetSetDpiProc* = proc(self: pointer; dpiX, dpiY: float32) {.stdcall.}
  D2D1RenderTargetSetAntialiasModeProc* = proc(self: pointer; mode: uint32) {.stdcall.}
  D2D1RenderTargetSetTextAntialiasModeProc* = proc(self: pointer; mode: uint32) {.stdcall.}
  D2D1DeviceContextSetPrimitiveBlendProc* = proc(self: pointer; blend: uint32) {.stdcall.}
  D2D1RenderTargetPushAxisAlignedClipProc* = proc(self: pointer;
    rect: ptr D2D1_RECT_F; mode: uint32) {.stdcall.}
  D2D1RenderTargetPopAxisAlignedClipProc* = proc(self: pointer) {.stdcall.}
  D2D1RenderTargetCreateSolidColorBrushProc* = proc(self: pointer;
    color: ptr D2D1_COLOR_F; props: ptr D2D1_BRUSH_PROPERTIES;
    brush: ptr pointer): HRESULT {.stdcall.}
  D2D1SolidColorBrushSetColorProc* = proc(self: pointer; color: ptr D2D1_COLOR_F) {.stdcall.}
  # У ID2D1DeviceContext свой DrawGlyphRun: описание прогона и режим
  # измерения вместо drawingStyle/worldTransform. Transform задаётся
  # через SetTransform, поэтому сюда он не входит.
  D2D1DeviceContextDrawGlyphRunProc* = proc(self: pointer;
    origin: D2D1_POINT_2F; run: ptr DWRITE_GLYPH_RUN;
    runDescription: pointer; brush: pointer;
    measuringMode: uint32) {.stdcall.}

proc D2D1CreateFactoryRaw(factoryType: int32; iid: ptr GUID;
    options: pointer; factory: ptr pointer): HRESULT
    {.importc: "D2D1CreateFactory", dynlib: "d2d1.dll", stdcall.}

proc d2dCreateFactory*(factory: ptr pointer): HRESULT =
  var opts: int32 = 0
  result = D2D1CreateFactoryRaw(D2D1_FACTORY_TYPE_SINGLE_THREADED,
    cast[ptr GUID](unsafeAddr IID_ID2D1Factory1), addr opts, factory)

proc d2dFactoryCreateDevice*(factory: pointer; dxgiDevice: pointer;
                             d2dDevice: ptr pointer): HRESULT =
  cast[D2D1Factory1CreateDeviceProc](comSlot(factory, 17))(factory, dxgiDevice, d2dDevice)

proc d2dDeviceCreateContext*(device: pointer; context: ptr pointer): HRESULT =
  cast[D2D1DeviceCreateContextProc](comSlot(device, 4))(
    device, D2D1_DEVICE_CONTEXT_OPTIONS_NONE, context)

proc d2dContextCreateBitmapFromDxgiSurface*(ctx: pointer; surface: pointer;
    props: ptr D2D1_BITMAP_PROPERTIES1; bitmap: ptr pointer): HRESULT =
  cast[D2D1DeviceContextCreateBitmapFromDxgiSurfaceProc](comSlot(ctx, 62))(
    ctx, surface, props, bitmap)

proc d2dContextSetTarget*(ctx: pointer; image: pointer) =
  cast[D2D1DeviceContextSetTargetProc](comSlot(ctx, 74))(ctx, image)

proc d2dBeginDraw*(ctx: pointer) =
  cast[D2D1RenderTargetBeginDrawProc](comSlot(ctx, 48))(ctx)

proc d2dEndDraw*(ctx: pointer): HRESULT =
  cast[D2D1RenderTargetEndDrawProc](comSlot(ctx, 49))(ctx, nil, nil)

proc d2dFlush*(ctx: pointer) =
  discard cast[D2D1RenderTargetFlushProc](comSlot(ctx, 42))(ctx, nil, nil)

proc d2dClear*(ctx: pointer; color: D2D1_COLOR_F) =
  cast[D2D1RenderTargetClearProc](comSlot(ctx, 47))(ctx, unsafeAddr color)

proc d2dSetTransform*(ctx: pointer; m: D2D1_MATRIX_3X2_F) =
  cast[D2D1RenderTargetSetTransformProc](comSlot(ctx, 30))(ctx, unsafeAddr m)

proc d2dSetDpi*(ctx: pointer; dpiX, dpiY: float32) =
  cast[D2D1RenderTargetSetDpiProc](comSlot(ctx, 51))(ctx, dpiX, dpiY)

proc d2dSetAntialiasMode*(ctx: pointer; mode: uint32) =
  cast[D2D1RenderTargetSetAntialiasModeProc](comSlot(ctx, 32))(ctx, mode)

proc d2dSetTextAntialiasMode*(ctx: pointer; mode: uint32) =
  cast[D2D1RenderTargetSetTextAntialiasModeProc](comSlot(ctx, 34))(ctx, mode)

proc d2dSetPrimitiveBlend*(ctx: pointer; blend: uint32) =
  cast[D2D1DeviceContextSetPrimitiveBlendProc](comSlot(ctx, 78))(ctx, blend)

proc d2dPushClip*(ctx: pointer; r: D2D1_RECT_F) =
  cast[D2D1RenderTargetPushAxisAlignedClipProc](comSlot(ctx, 45))(
    ctx, unsafeAddr r, D2D1_ANTIALIAS_MODE_ALIASED)

proc d2dPopClip*(ctx: pointer) =
  cast[D2D1RenderTargetPopAxisAlignedClipProc](comSlot(ctx, 46))(ctx)

proc d2dCreateSolidBrush*(ctx: pointer; color: D2D1_COLOR_F;
                          brush: ptr pointer): HRESULT =
  var props = D2D1_BRUSH_PROPERTIES(opacity: 1.0'f32,
    transform: D2D1_MATRIX_3X2_F(m11: 1.0'f32, m22: 1.0'f32))
  cast[D2D1RenderTargetCreateSolidColorBrushProc](comSlot(ctx, 8))(
    ctx, unsafeAddr color, addr props, brush)

proc d2dBrushSetColor*(brush: pointer; color: D2D1_COLOR_F) =
  cast[D2D1SolidColorBrushSetColorProc](comSlot(brush, 8))(brush, unsafeAddr color)

proc d2dDrawGlyphRun*(ctx: pointer; origin: D2D1_POINT_2F;
    run: ptr DWRITE_GLYPH_RUN; brush: pointer;
    runDescription: pointer = nil;
    measuringMode: uint32 = DWRITE_MEASURING_MODE_NATURAL) =
  cast[D2D1DeviceContextDrawGlyphRunProc](comSlot(ctx, 82))(
    ctx, origin, run, runDescription, brush, measuringMode)

# ---------------------------------------------------------------------------
# DirectWrite
# ---------------------------------------------------------------------------

type
  DWriteCreateFactoryProc* = proc(factoryType: int32; iid: ptr GUID;
    factory: ptr pointer): HRESULT {.stdcall.}
  DWriteGetSystemFontCollectionProc* = proc(self: pointer; collection: ptr pointer;
    checkForUpdates: int32) {.stdcall.}
  DWriteFontCollectionFindFamilyProc* = proc(self: pointer; familyName: ptr uint16;
    index: ptr uint32; exists: ptr int32): HRESULT {.stdcall.}
  DWriteFontCollectionGetFamilyProc* = proc(self: pointer; index: uint32;
    family: ptr pointer): HRESULT {.stdcall.}
  DWriteFontFamilyGetFirstMatchingFontProc* = proc(self: pointer; weight: uint32;
    stretch: uint32; style: uint32; font: ptr pointer): HRESULT {.stdcall.}
  DWriteFontCreateFontFaceProc* = proc(self: pointer; face: ptr pointer): HRESULT {.stdcall.}
  DWriteFontGetMetricsProc* = proc(self: pointer; metrics: ptr DWRITE_FONT_METRICS) {.stdcall.}
  DWriteFontHasCharacterProc* = proc(self: pointer; cp: uint32; exists: ptr int32): HRESULT {.stdcall.}
  DWriteFontFaceGetMetricsProc* = proc(self: pointer; metrics: ptr DWRITE_FONT_METRICS) {.stdcall.}
  DWriteFontFaceGetGlyphIndicesProc* = proc(self: pointer; cps: ptr uint32;
    count: uint32; indices: ptr uint16): HRESULT {.stdcall.}
  DWriteFontFaceGetDesignGlyphMetricsProc* = proc(self: pointer; indices: ptr uint16;
    count: uint32; metrics: ptr DWRITE_GLYPH_METRICS; isSideways: int32): HRESULT {.stdcall.}
  DWriteFontFaceGetGlyphCountProc* = proc(self: pointer): uint16 {.stdcall.}
  DWriteCreateFontFileReferenceProc* = proc(self: pointer; path: ptr uint16;
    lastWriteTime: pointer; fontFile: ptr pointer): HRESULT {.stdcall.}
  DWriteCreateFontFaceProc* = proc(self: pointer; faceType: uint32;
    numberOfFiles: uint32; fontFiles: ptr pointer; faceIndex: uint32;
    simulations: uint32; fontFace: ptr pointer): HRESULT {.stdcall.}

proc DWriteCreateFactoryRaw(factoryType: int32; iid: ptr GUID;
    factory: ptr pointer): HRESULT
    {.importc: "DWriteCreateFactory", dynlib: "dwrite.dll", stdcall.}

proc dwriteCreateFactory*(factory: ptr pointer): HRESULT =
  result = DWriteCreateFactoryRaw(DWRITE_FACTORY_TYPE_SHARED,
    cast[ptr GUID](unsafeAddr IID_IDWriteFactory), factory)

proc dwriteGetSystemFontCollection*(factory: pointer; collection: ptr pointer): HRESULT =
  cast[DWriteGetSystemFontCollectionProc](comSlot(factory, 3))(factory, collection, 0)

proc dwriteFindFamily*(collection: pointer; name: string; family: ptr pointer): HRESULT =
  var wide = newSeq[uint16](name.len + 1)
  for i, ch in name: wide[i] = uint16(ord(ch))
  var idx: uint32 = 0
  var exists: int32 = 0
  result = cast[DWriteFontCollectionFindFamilyProc](comSlot(collection, 5))(
    collection, wide[0].addr, addr idx, addr exists)
  if result >= 0 and exists != 0:
    result = cast[DWriteFontCollectionGetFamilyProc](comSlot(collection, 4))(
      collection, idx, family)
  else:
    family[] = nil

proc dwriteFamilyFirstFont*(family: pointer; weight, italic: uint32;
                            font: ptr pointer): HRESULT =
  cast[DWriteFontFamilyGetFirstMatchingFontProc](comSlot(family, 7))(
    family, weight, DWRITE_FONT_STRETCH_NORMAL, italic, font)

proc dwriteFontCreateFace*(font: pointer; face: ptr pointer): HRESULT =
  cast[DWriteFontCreateFontFaceProc](comSlot(font, 13))(font, face)

proc dwriteFontMetrics*(font: pointer; metrics: ptr DWRITE_FONT_METRICS) =
  cast[DWriteFontGetMetricsProc](comSlot(font, 11))(font, metrics)

proc dwriteFontHasCharacter*(font: pointer; cp: uint32): bool =
  var exists: int32 = 0
  discard cast[DWriteFontHasCharacterProc](comSlot(font, 12))(font, cp, addr exists)
  result = exists != 0

proc dwriteFaceMetrics*(face: pointer; metrics: ptr DWRITE_FONT_METRICS) =
  cast[DWriteFontFaceGetMetricsProc](comSlot(face, 8))(face, metrics)

proc dwriteFaceGlyphIndices*(face: pointer; cps: ptr uint32; count: uint32;
                             indices: ptr uint16): HRESULT =
  cast[DWriteFontFaceGetGlyphIndicesProc](comSlot(face, 11))(face, cps, count, indices)

proc dwriteFaceGlyphMetrics*(face: pointer; indices: ptr uint16; count: uint32;
                             metrics: ptr DWRITE_GLYPH_METRICS) =
  discard cast[DWriteFontFaceGetDesignGlyphMetricsProc](comSlot(face, 10))(
    face, indices, count, metrics, 0)

proc dwriteFaceGlyphCount*(face: pointer): uint16 =
  cast[DWriteFontFaceGetGlyphCountProc](comSlot(face, 9))(face)

proc dwriteCreateFontFile*(factory: pointer; path: string;
                           fontFile: ptr pointer): HRESULT =
  var wide = newSeq[uint16](path.len + 1)
  for i, ch in path: wide[i] = uint16(ord(ch))
  cast[DWriteCreateFontFileReferenceProc](comSlot(factory, 7))(
    factory, wide[0].addr, nil, fontFile)

proc dwriteCreateFaceFromFile*(factory: pointer; fontFile: pointer;
    faceType: uint32; face: ptr pointer): HRESULT =
  var files: array[1, pointer] = [fontFile]
  cast[DWriteCreateFontFaceProc](comSlot(factory, 9))(
    factory, faceType, 1'u32, addr files[0], 0'u32,
    DWRITE_FONT_SIMULATIONS_NONE, face)

# ---------------------------------------------------------------------------
# Растеризация глифов самим DirectWrite
# ---------------------------------------------------------------------------
#
# IDWriteFactory::CreateGlyphRunAnalysis даёт объект, который умеет отдать
# ГОТОВУЮ альфа-текстуру прогона (CreateAlphaTexture). Это собственный
# растеризатор DirectWrite — тот же, что рисует текст в Windows, — и он
# работает без D3D и без Direct2D: только CPU.
#
# Поэтому он и годится в эталон: наш вывод сравнивается с тем, что делает
# система, а не с ещё одной нашей реализацией.

type
  DWRITE_RECT* {.bycopy.} = object
    ## Прямоугольник DirectWrite в пикселях: поля ЦЕЛЫЕ, как у Win32 RECT.
    ##
    ## Не D2D1_RECT_F: у Direct2D тот же прямоугольник дробный, и подмена
    ## одного другим не падает, а даёт мусор — бокс читался как нулевой, а
    ## альфа-текстура возвращала E_INVALIDARG.
    left*, top*, right*, bottom*: int32
  DWriteFactoryCreateGlyphRunAnalysisProc* = proc(self: pointer;
    run: ptr DWRITE_GLYPH_RUN; pixelsPerDip: float32;
    transform: ptr DWRITE_MATRIX;
    renderingMode: uint32; measuringMode: uint32;
    baselineOriginX, baselineOriginY: float32;
    analysis: ptr pointer): HRESULT {.stdcall.}
  DWriteGlyphRunAnalysisCreateAlphaTextureProc* = proc(self: pointer;
    textureType: uint32; bounds: ptr DWRITE_RECT;
    texture: pointer; textureSize: uint32): HRESULT {.stdcall.}

const
  DWRITE_RENDERING_MODE_DEFAULT* = 0'u32
  DWRITE_RENDERING_MODE_ALIASED* = 1'u32
  DWRITE_RENDERING_MODE_GDI_CLASSIC* = 2'u32
  DWRITE_RENDERING_MODE_GDI_NATURAL* = 3'u32
  DWRITE_RENDERING_MODE_NATURAL* = 4'u32
  DWRITE_RENDERING_MODE_NATURAL_SYMMETRIC* = 5'u32
  DWRITE_RENDERING_MODE_OUTLINE* = 6'u32

  DWRITE_TEXTURE_ALIASED_1x1* = 0'u32
  DWRITE_TEXTURE_CLEARTYPE_3x1* = 1'u32

proc dwriteFactoryCreateGlyphRunAnalysis*(factory: pointer;
    run: ptr DWRITE_GLYPH_RUN; pixelsPerDip: float32;
    transform: ptr DWRITE_MATRIX;
    renderingMode: uint32; measuringMode: uint32;
    baselineOriginX, baselineOriginY: float32;
    analysis: ptr pointer): HRESULT =
  ## Анализ прогона: по нему DirectWrite отдаёт готовую альфа-текстуру.
  ##
  ## Порядок аргументов — как в dwnode.h: режимы идут ДО базовой точки.
  ## Перепутать их легко, а ошибка выглядит как E_INVALIDARG без пояснений.
  ##
  ## pixelsPerDip = 1.0 соответствует 96 DPI; при другом значении системный
  ## растеризатор масштабирует кегль, и сравнение с нашей картинкой
  ## потеряло бы смысл.
  cast[DWriteFactoryCreateGlyphRunAnalysisProc](comSlot(factory, 23))(
    factory, run, pixelsPerDip, transform, renderingMode, measuringMode,
    baselineOriginX, baselineOriginY, analysis)

proc dwriteAnalysisAlphaTexture*(analysis: pointer; bounds: DWRITE_RECT;
                                 texture: ptr uint8; textureSize: uint32;
                                 textureType = DWRITE_TEXTURE_ALIASED_1x1): HRESULT =
  ## Альфа-текстура прогона.
  ##
  ## textureSize — размер буфера в БАЙТАХ, не в пикселях: DirectWrite сам
  ## проверяет, что его хватает, и возвращает ошибку при нехватке.
  ##
  ## textureType решает, что лежит в буфере: у ALIASED один байт на пиксель,
  ## у CLEARTYPE — ТРИ, по одному на субпиксель. Сглаженные режимы рендеринга
  ## пустую одноканальную текстуру отдают без ошибки, поэтому режим обязан
  ## соответствовать запрошенному рендерингу.
  cast[DWriteGlyphRunAnalysisCreateAlphaTextureProc](comSlot(analysis, 4))(
    analysis, textureType, unsafeAddr bounds,
    cast[pointer](texture), textureSize)

proc dwriteAnalysisTextureBounds*(analysis: pointer; bounds: var DWRITE_RECT;
                                  textureType = DWRITE_TEXTURE_ALIASED_1x1) =
  ## Чёрный ящик прогона: область, которую займёт альфа-текстура.
  ##
  ## Метод возвращает RECT через указатель, поэтому исключения здесь не
  ## нужны: при ошибке остаётся нулевой прямоугольник.
  type GetAlphaTextureBoundsProc = proc(self: pointer; textureType: uint32;
    bounds: ptr DWRITE_RECT): HRESULT {.stdcall.}
  discard cast[GetAlphaTextureBoundsProc](comSlot(analysis, 3))(
    analysis, textureType, addr bounds)

# ---------------------------------------------------------------------------
# DXGI
# ---------------------------------------------------------------------------

type
  DXGIGetParentProc* = proc(self: pointer; riid: ptr GUID; parent: ptr pointer): HRESULT {.stdcall.}
  DXGIDeviceGetAdapterProc* = proc(self: pointer; adapter: ptr pointer): HRESULT {.stdcall.}
  DXGIFactoryCreateSwapChainForHwndProc* = proc(self: pointer; device: pointer;
    hwnd: pointer; desc: ptr DXGI_SWAP_CHAIN_DESC1; fullscreenDesc: pointer;
    restrictToOutput: pointer; swapChain: ptr pointer): HRESULT {.stdcall.}
  DXGISwapChainPresentProc* = proc(self: pointer; syncInterval: uint32;
    flags: uint32): HRESULT {.stdcall.}
  DXGISwapChainGetBufferProc* = proc(self: pointer; buffer: uint32;
    riid: ptr GUID; surface: ptr pointer): HRESULT {.stdcall.}
  DXGISwapChainResizeBuffersProc* = proc(self: pointer; bufferCount: uint32;
    width: uint32; height: uint32; newFormat: uint32; swapChainFlags: uint32): HRESULT {.stdcall.}

type
  DXGICreateFactory1Proc* = proc(riid: ptr GUID; factory: ptr pointer): HRESULT {.stdcall.}

proc CreateDXGIFactory1Raw(riid: ptr GUID; factory: ptr pointer): HRESULT
    {.importc: "CreateDXGIFactory1", dynlib: "dxgi.dll", stdcall.}

proc dxgiCreateFactory1*(iid: ptr GUID; factory: ptr pointer): HRESULT =
  result = CreateDXGIFactory1Raw(iid, factory)

proc dxgiGetParent*(obj: pointer; iid: ptr GUID; parent: ptr pointer): HRESULT =
  cast[DXGIGetParentProc](comSlot(obj, 6))(obj, iid, parent)

proc dxgiDeviceGetAdapter*(device: pointer; adapter: ptr pointer): HRESULT =
  cast[DXGIDeviceGetAdapterProc](comSlot(device, 7))(device, adapter)

proc dxgiAdapterGetDesc*(adapter: pointer; desc: ptr DXGI_ADAPTER_DESC): HRESULT =
  ## `IDXGIAdapter::GetDesc` — слот 8 vtable адаптера.
  ##
  ## Принимает именно `DXGI_ADAPTER_DESC`, а не буфер байтов: структура
  ## 304 байта, и её размер должен совпадать с тем, что пишет DXGI.
  cast[proc(self: pointer; desc: ptr DXGI_ADAPTER_DESC): HRESULT {.stdcall.}](
    comSlot(adapter, 8))(adapter, desc)

proc dxgiAdapter3QueryVideoMemoryInfo*(adapter: pointer;
                                      nodeIndex: uint32;
                                      memorySegmentGroup: uint32;
                                      info: ptr DXGI_QUERY_VIDEO_MEMORY_INFO
                                     ): HRESULT =
  ## `IDXGIAdapter3::QueryVideoMemoryInfo` — слот 12 vtable адаптера.
  ##
  ## Слоты 0..8 у IDXGIAdapter3 наследуются от IDXGIAdapter, 9 — это
  ## RegisterHardwareContentProtectionTeardownStatusEvent, 10 и 11 —
  ## Unregister/RegisterVideoMemoryBudgetChangeNotification,
  ## 12 — QueryVideoMemoryInfo, 13 — SetVideoMemoryReservation,
  ## 14 — RegisterVideoMemoryBudgetChangeNotification.
  ##
  ## nodeIndex 0 — локальный узел (сама видеокарта); memorySegmentGroup 0 —
  ## DXGI_MEMORY_SEGMENT_GROUP_LOCAL, 1 — NON_LOCAL (системная память через
  ## PCIe). Для вопроса «держим ли мы видеопамять» нужен локальный сегмент.
  cast[proc(self: pointer; node: uint32; group: uint32;
            info: ptr DXGI_QUERY_VIDEO_MEMORY_INFO): HRESULT {.stdcall.}](
    comSlot(adapter, 12))(adapter, nodeIndex, memorySegmentGroup, info)

proc dxgiAdapter3SetVideoMemoryReservation*(adapter: pointer;
                                           nodeIndex: uint32;
                                           memorySegmentGroup: uint32;
                                           reservation: uint64): HRESULT =
  ## `IDXGIAdapter3::SetVideoMemoryReservation` — слот 13.
  ##
  ## Уменьшение резерва до нуля — единственный способ, которым приложение
  ## может попросить драйвер отдать простаивающую видеопамять обратно
  ## системе на WDDM 2.0+.
  cast[proc(self: pointer; node: uint32; group: uint32;
            reservation: uint64): HRESULT {.stdcall.}](
    comSlot(adapter, 13))(adapter, nodeIndex, memorySegmentGroup, reservation)

proc dxgiFactoryCreateSwapChainForHwnd*(factory: pointer; device: pointer;
    hwnd: pointer; desc: ptr DXGI_SWAP_CHAIN_DESC1; swapChain: ptr pointer): HRESULT =
  cast[DXGIFactoryCreateSwapChainForHwndProc](comSlot(factory, 15))(
    factory, device, hwnd, desc, nil, nil, swapChain)

proc dxgiSwapChainPresent*(swapChain: pointer; syncInterval: uint32): HRESULT =
  cast[DXGISwapChainPresentProc](comSlot(swapChain, 8))(swapChain, syncInterval, 0)

proc dxgiSwapChainGetBuffer*(swapChain: pointer; index: uint32;
                             iid: ptr GUID; surface: ptr pointer): HRESULT =
  cast[DXGISwapChainGetBufferProc](comSlot(swapChain, 9))(swapChain, index, iid, surface)

proc dxgiSwapChainResizeBuffers*(swapChain: pointer; count, w, h, fmt, flags: uint32): HRESULT =
  cast[DXGISwapChainResizeBuffersProc](comSlot(swapChain, 13))(
    swapChain, count, w, h, fmt, flags)

# ---------------------------------------------------------------------------
# D3D11
# ---------------------------------------------------------------------------

type
  D3D11CreateDeviceProc* = proc(adapter: pointer; driverType: uint32;
    software: pointer; flags: uint32; featureLevels: ptr uint32;
    featureLevelCount: uint32; sdkVersion: uint32; device: ptr pointer;
    featureLevel: ptr uint32; context: ptr pointer): HRESULT {.stdcall.}
  D3D11DeviceCreateBufferProc* = proc(self: pointer; desc: ptr D3D11_BUFFER_DESC;
    initialData: ptr D3D11_SUBRESOURCE_DATA; buffer: ptr pointer): HRESULT {.stdcall.}
  D3D11DeviceCreateTexture2DProc* = proc(self: pointer; desc: ptr D3D11_TEXTURE2D_DESC;
    initialData: ptr D3D11_SUBRESOURCE_DATA; texture: ptr pointer): HRESULT {.stdcall.}
  D3D11DeviceCreateShaderResourceViewProc* = proc(self: pointer; resource: pointer;
    desc: pointer; view: ptr pointer): HRESULT {.stdcall.}
  D3D11DeviceCreateRenderTargetViewProc* = proc(self: pointer; resource: pointer;
    desc: pointer; view: ptr pointer): HRESULT {.stdcall.}
  D3D11DeviceCreateInputLayoutProc* = proc(self: pointer;
    elements: ptr D3D11_INPUT_ELEMENT_DESC; count: uint32; shaderBytecode: pointer;
    bytecodeLength: csize_t; inputLayout: ptr pointer): HRESULT {.stdcall.}
  D3D11DeviceCreateVertexShaderProc* = proc(self: pointer; bytecode: pointer;
    bytecodeLength: csize_t; classLinkage: pointer; shader: ptr pointer): HRESULT {.stdcall.}
  D3D11DeviceCreatePixelShaderProc* = proc(self: pointer; bytecode: pointer;
    bytecodeLength: csize_t; classLinkage: pointer; shader: ptr pointer): HRESULT {.stdcall.}
  D3D11DeviceCreateBlendStateProc* = proc(self: pointer; desc: ptr D3D11_BLEND_DESC;
    state: ptr pointer): HRESULT {.stdcall.}
  D3D11DeviceCreateRasterizerStateProc* = proc(self: pointer;
    desc: ptr D3D11_RASTERIZER_DESC; state: ptr pointer): HRESULT {.stdcall.}
  D3D11DeviceCreateSamplerStateProc* = proc(self: pointer; desc: ptr D3D11_SAMPLER_DESC;
    state: ptr pointer): HRESULT {.stdcall.}
  D3D11DeviceCreateDepthStencilStateProc* = proc(self: pointer;
    desc: ptr D3D11_DEPTH_STENCIL_DESC; state: ptr pointer): HRESULT {.stdcall.}
  D3D11DeviceCreateDepthStencilViewProc* = proc(self: pointer; resource: pointer;
    desc: ptr D3D11_DEPTH_STENCIL_VIEW_DESC; view: ptr pointer): HRESULT {.stdcall.}
  D3D11DeviceGetImmediateContextProc* = proc(self: pointer; context: ptr pointer) {.stdcall.}
  D3D11ContextVSSetConstantBuffersProc* = proc(self: pointer; startSlot: uint32;
    numBuffers: uint32; buffers: ptr pointer) {.stdcall.}
  D3D11ContextPSSetShaderResourcesProc* = proc(self: pointer; startSlot: uint32;
    numViews: uint32; views: ptr pointer) {.stdcall.}
  D3D11ContextPSSetShaderProc* = proc(self: pointer; shader: pointer;
    classInstances: pointer; numClassInstances: uint32) {.stdcall.}
  D3D11ContextPSSetSamplersProc* = proc(self: pointer; startSlot: uint32;
    numSamplers: uint32; samplers: ptr pointer) {.stdcall.}
  D3D11ContextVSSetShaderProc* = proc(self: pointer; shader: pointer;
    classInstances: pointer; numClassInstances: uint32) {.stdcall.}
  D3D11ContextDrawIndexedProc* = proc(self: pointer; indexCount: uint32;
    startIndex: uint32; baseVertex: int32) {.stdcall.}
  D3D11ContextMapProc* = proc(self: pointer; resource: pointer; subresource: uint32;
    mapType: uint32; mapFlags: uint32; mapped: ptr D3D11_MAPPED_SUBRESOURCE): HRESULT {.stdcall.}
  D3D11ContextUnmapProc* = proc(self: pointer; resource: pointer; subresource: uint32) {.stdcall.}
  D3D11ContextPSSetConstantBuffersProc* = proc(self: pointer; startSlot: uint32;
    numBuffers: uint32; buffers: ptr pointer) {.stdcall.}
  D3D11ContextIASetInputLayoutProc* = proc(self: pointer; layout: pointer) {.stdcall.}
  D3D11ContextIASetVertexBuffersProc* = proc(self: pointer; startSlot: uint32;
    numBuffers: uint32; buffers: ptr pointer; strides: ptr uint32;
    offsets: ptr uint32) {.stdcall.}
  D3D11ContextIASetIndexBufferProc* = proc(self: pointer; buffer: pointer;
    format: uint32; offset: uint32) {.stdcall.}
  D3D11ContextIASetPrimitiveTopologyProc* = proc(self: pointer; topology: uint32) {.stdcall.}
  D3D11ContextOMSetRenderTargetsProc* = proc(self: pointer; numViews: uint32;
    views: ptr pointer; depthStencil: pointer) {.stdcall.}
  D3D11ContextOMSetBlendStateProc* = proc(self: pointer; blendState: pointer;
    blendFactor: ptr float32; sampleMask: uint32) {.stdcall.}
  D3D11ContextOMSetDepthStencilStateProc* = proc(self: pointer; state: pointer;
    stencilRef: uint32) {.stdcall.}
  D3D11ContextClearDepthStencilViewProc* = proc(self: pointer; view: pointer;
    clearFlags: uint32; depth: float32; stencil: uint8) {.stdcall.}
  D3D11ContextIASetVertexBuffers1Proc* = proc(self: pointer; startSlot: uint32;
    numBuffers: uint32; buffers: ptr pointer; strides: ptr uint32;
    offsets: ptr uint32) {.stdcall.}
  D3D11ContextRSSetStateProc* = proc(self: pointer; state: pointer) {.stdcall.}
  D3D11ContextRSSetViewportsProc* = proc(self: pointer; numViewports: uint32;
    viewports: ptr D3D11_VIEWPORT) {.stdcall.}
  D3D11ContextRSSetScissorRectsProc* = proc(self: pointer; numRects: uint32;
    rects: ptr D3D11_RECT) {.stdcall.}
  D3D11ContextCopyResourceProc* = proc(self: pointer; dst: pointer; src: pointer) {.stdcall.}

  D3D11ContextResolveSubresourceProc* = proc(self: pointer; dst: pointer;
    dstSubresource: uint32; src: pointer; srcSubresource: uint32;
    format: uint32) {.stdcall.}
  D3D11ContextCopySubresourceRegionProc* = proc(self: pointer; dst: pointer;
    dstSubresource, dstX, dstY, dstZ: uint32; src: pointer;
    srcSubresource: uint32; srcBox: ptr D3D11_BOX) {.stdcall.}
  D3D11ContextUpdateSubresourceProc* = proc(self: pointer; resource: pointer;
    subresource: uint32; box: ptr D3D11_BOX; data: pointer; rowPitch: uint32;
    depthPitch: uint32) {.stdcall.}
  D3D11ContextClearRenderTargetViewProc* = proc(self: pointer; view: pointer;
    color: ptr float32; rectCount: uint32; rects: ptr D3D11_RECT) {.stdcall.}
  D3D11ContextFlushProc* = proc(self: pointer) {.stdcall.}
  D3D11ContextGenerateMipsProc* = proc(self: pointer; view: pointer) {.stdcall.}

proc D3D11CreateDeviceRaw(adapter: pointer; driverType: uint32;
    software: pointer; flags: uint32; featureLevels: ptr uint32;
    featureLevelCount: uint32; sdkVersion: uint32; device: ptr pointer;
    featureLevel: ptr uint32; context: ptr pointer): HRESULT
    {.importc: "D3D11CreateDevice", dynlib: "d3d11.dll", stdcall.}

proc d3d11CreateDevice*(adapter: pointer; driverType: uint32; flags: uint32;
    device: ptr pointer; context: ptr pointer; featureLevel: ptr uint32 = nil): HRESULT =
  var levels = [uint32(0xb100), uint32(0xb000), uint32(0xa100), uint32(0xa000)]
  result = D3D11CreateDeviceRaw(adapter, driverType, nil, flags,
    cast[ptr uint32](addr levels), 4'u32, D3D11_SDK_VERSION, device,
    featureLevel, context)

proc d3dCreateBuffer*(device: pointer; desc: D3D11_BUFFER_DESC;
                      init: pointer; buffer: ptr pointer): HRESULT =
  cast[D3D11DeviceCreateBufferProc](comSlot(device, 3))(
    device, unsafeAddr desc, cast[ptr D3D11_SUBRESOURCE_DATA](init), buffer)

proc d3dCreateTexture2D*(device: pointer; desc: D3D11_TEXTURE2D_DESC;
                         init: pointer; texture: ptr pointer): HRESULT =
  cast[D3D11DeviceCreateTexture2DProc](comSlot(device, 5))(
    device, unsafeAddr desc, cast[ptr D3D11_SUBRESOURCE_DATA](init), texture)

proc d3dCreateShaderResourceView*(device: pointer; resource: pointer;
                                  view: ptr pointer): HRESULT =
  cast[D3D11DeviceCreateShaderResourceViewProc](comSlot(device, 7))(
    device, resource, nil, view)

proc d3dCreateShaderResourceView2*(device: pointer; resource: pointer;
                                   srvDesc: pointer; view: ptr pointer): HRESULT =
  ## SRV с явным описанием: нужно, чтобы прочитать глубину как обычную
  ## текстуру (формат D32_FLOAT вместо «формата ресурса»).
  cast[D3D11DeviceCreateShaderResourceViewProc](comSlot(device, 7))(
    device, resource, srvDesc, view)

proc d3dSetScissorRects*(ctx: pointer; rects: ptr D3D11_RECT; count: uint32) =
  cast[D3D11ContextRSSetScissorRectsProc](comSlot(ctx, 45))(ctx, count, rects)

proc d3dCreateShaderResourceViewDesc*(device: pointer; resource: pointer;
    desc: ptr D3D11_SHADER_RESOURCE_VIEW_DESC; view: ptr pointer): HRESULT =
  ## SRV с явным форматом чтения: типовая текстура глубины читается как
  ## R32_FLOAT, и без описания представления драйвер отказывает.
  cast[D3D11DeviceCreateShaderResourceViewProc](comSlot(device, 7))(
    device, resource, cast[pointer](desc), view)

proc d3dCreateRenderTargetView*(device: pointer; resource: pointer;
                                view: ptr pointer): HRESULT =
  cast[D3D11DeviceCreateRenderTargetViewProc](comSlot(device, 9))(
    device, resource, nil, view)

proc d3dCreateRenderTargetViewDesc*(device: pointer; resource: pointer;
                                    desc: ptr D3D11_RENDER_TARGET_VIEW_DESC;
                                    view: ptr pointer): HRESULT =
  ## Как d3dCreateRenderTargetView, но с описанием представления.
  cast[D3D11DeviceCreateRenderTargetViewProc](comSlot(device, 9))(
    device, resource, cast[pointer](desc), view)

proc d3dCreateInputLayout*(device: pointer; elements: ptr D3D11_INPUT_ELEMENT_DESC;
    count: uint32; bytecode: pointer; bytecodeLen: csize_t;
    layout: ptr pointer): HRESULT =
  cast[D3D11DeviceCreateInputLayoutProc](comSlot(device, 11))(
    device, elements, count, bytecode, bytecodeLen, layout)

proc d3dCreateVertexShader*(device: pointer; bytecode: pointer;
    bytecodeLen: csize_t; shader: ptr pointer): HRESULT =
  cast[D3D11DeviceCreateVertexShaderProc](comSlot(device, 12))(
    device, bytecode, bytecodeLen, nil, shader)

proc d3dCreatePixelShader*(device: pointer; bytecode: pointer;
    bytecodeLen: csize_t; shader: ptr pointer): HRESULT =
  cast[D3D11DeviceCreatePixelShaderProc](comSlot(device, 15))(
    device, bytecode, bytecodeLen, nil, shader)

proc d3dCreateHullShader*(device: pointer; bytecode: pointer;
    bytecodeLen: csize_t; shader: ptr pointer): HRESULT =
  ## Hull-шейдер — управляющий этап тесселяции, слот 16 vtable устройства.
  ##
  ## Сигнатура ровно как у CreateVertexShader: байткод (указатель и длина),
  ## необязательная привязка классов и выходной параметр. Лишний аргумент
  ## сдвигает выходной указатель, функция пишет его в чужую память, а
  ## возвращает S_FALSE — и шейдер молча остаётся пустым.
  cast[proc(self: pointer; bytecode: pointer; bytecodeLen: csize_t;
            classLinkage: pointer;
            shader: ptr pointer): HRESULT {.stdcall.}](comSlot(device, 16))(
    device, bytecode, bytecodeLen, nil, shader)

proc d3dCreateDomainShader*(device: pointer; bytecode: pointer;
    bytecodeLen: csize_t; shader: ptr pointer): HRESULT =
  ## Domain-шейдер — этап вычисления вершин после тесселяции, слот 17.
  cast[proc(self: pointer; bytecode: pointer; bytecodeLen: csize_t;
            classLinkage: pointer;
            shader: ptr pointer): HRESULT {.stdcall.}](comSlot(device, 17))(
    device, bytecode, bytecodeLen, nil, shader)

proc d3dHSSetShader*(ctx: pointer; shader: pointer) =
  ## HSSetShader — слот 60 контекста.
  ##
  ## Номера слотов контекста и устройства здесь посчитаны по d3d11.h: перед
  ## собственными методами ID3D11DeviceContext идут IUnknown (3 метода) и
  ## ID3D11DeviceChild (4 метода), итого 7. Сверять надо с объявлением
  ## интерфейса в заголовке Windows SDK, а не по памяти: у hull- и
  ## domain-шейдеров номера далеко не рядом с вершинным.
  cast[proc(self: pointer; shader: pointer; classInstances: pointer;
            numClassInstances: uint32) {.stdcall.}](comSlot(ctx, 60))(
    ctx, shader, nil, 0)

proc d3dDSSetShader*(ctx: pointer; shader: pointer) =
  ## DSSetShader — слот 64 контекста.
  cast[proc(self: pointer; shader: pointer; classInstances: pointer;
            numClassInstances: uint32) {.stdcall.}](comSlot(ctx, 64))(
    ctx, shader, nil, 0)

proc d3dCreateBlendState*(device: pointer; desc: D3D11_BLEND_DESC;
                          state: ptr pointer): HRESULT =
  cast[D3D11DeviceCreateBlendStateProc](comSlot(device, 20))(
    device, unsafeAddr desc, state)

proc d3dCreateRasterizerState*(device: pointer; desc: D3D11_RASTERIZER_DESC;
                               state: ptr pointer): HRESULT =
  cast[D3D11DeviceCreateRasterizerStateProc](comSlot(device, 22))(
    device, unsafeAddr desc, state)

proc d3dCreateSamplerState*(device: pointer; desc: D3D11_SAMPLER_DESC;
                            state: ptr pointer): HRESULT =
  cast[D3D11DeviceCreateSamplerStateProc](comSlot(device, 23))(
    device, unsafeAddr desc, state)

proc d3dCreateDepthStencilState*(device: pointer; desc: D3D11_DEPTH_STENCIL_DESC;
                                 state: ptr pointer): HRESULT =
  ## `CreateDepthStencilState` — слот 21 vtable устройства.
  cast[D3D11DeviceCreateDepthStencilStateProc](comSlot(device, 21))(
    device, unsafeAddr desc, state)

proc d3dCreateDepthStencilView*(device: pointer; resource: pointer;
                                desc: ptr D3D11_DEPTH_STENCIL_VIEW_DESC;
                                view: ptr pointer): HRESULT =
  ## `CreateDepthStencilView` — слот 10 vtable устройства.
  cast[D3D11DeviceCreateDepthStencilViewProc](comSlot(device, 10))(
    device, resource, desc, view)

proc d3dGetImmediateContext*(device: pointer; context: ptr pointer) =
  cast[D3D11DeviceGetImmediateContextProc](comSlot(device, 40))(device, context)

proc d3dVSConstantBuffers*(ctx: pointer; buffer: pointer) =
  var b = buffer
  cast[D3D11ContextVSSetConstantBuffersProc](comSlot(ctx, 7))(ctx, 0, 1, addr b)

proc d3dPSConstantBuffers*(ctx: pointer; buffer: pointer) =
  var b = buffer
  cast[D3D11ContextPSSetConstantBuffersProc](comSlot(ctx, 16))(ctx, 0, 1, addr b)

proc d3dHSSetConstantBuffers*(ctx: pointer; buffer: pointer) =
  ## Константы для hull-шейдера: слот 62 контекста.
  ##
  ## Без этого вызова domain- и hull-шейдеры видят нули во всём блоке
  ## b0: уровень тесселяции получается нулевым, и патч не разбивается.
  var b = buffer
  cast[proc(self: pointer; startSlot: uint32; numBuffers: uint32;
            buffers: ptr pointer) {.stdcall.}](comSlot(ctx, 62))(ctx, 0, 1, addr b)

proc d3dDSSetConstantBuffers*(ctx: pointer; buffer: pointer) =
  ## Константы для domain-шейдера: слот 66 контекста.
  var b = buffer
  cast[proc(self: pointer; startSlot: uint32; numBuffers: uint32;
            buffers: ptr pointer) {.stdcall.}](comSlot(ctx, 66))(ctx, 0, 1, addr b)

proc d3dPSSetShaderResources*(ctx: pointer; view: pointer) =
  var v = view
  cast[D3D11ContextPSSetShaderResourcesProc](comSlot(ctx, 8))(ctx, 0, 1, addr v)

proc d3dPSSetShaderResources2*(ctx: pointer; view0, view1: pointer) =
  var v = [view0, view1]
  cast[D3D11ContextPSSetShaderResourcesProc](comSlot(ctx, 8))(
    ctx, 0, 2, addr v[0])

proc d3dPSSetShaderResourcesAt*(ctx: pointer; startSlot: uint32;
                               views: openArray[pointer]) =
  ## Привязывает набор текстур начиная со слота startSlot (t0, t1, ...).
  ##
  ## Одним вызовом задаются все карты материала: Direct3D 11 не разрешает
  ## несколько srv в одном слоте за раз, поэтому «слот» — это именно
  ## индекс в массиве, а не переключаемый объект.
  if views.len == 0: return
  cast[D3D11ContextPSSetShaderResourcesProc](comSlot(ctx, 8))(
    ctx, startSlot, uint32(views.len), cast[ptr pointer](unsafeAddr views[0]))

proc d3dPSSetShader*(ctx: pointer; shader: pointer) =
  cast[D3D11ContextPSSetShaderProc](comSlot(ctx, 9))(ctx, shader, nil, 0)

proc d3dPSSetSampler*(ctx: pointer; sampler: pointer) =
  var s = sampler
  cast[D3D11ContextPSSetSamplersProc](comSlot(ctx, 10))(ctx, 0, 1, addr s)

proc d3dPSSetSamplers*(ctx: pointer; startSlot: uint32;
                      samplers: openArray[pointer]) =
  ## Привязывает набор сэмплеров начиная со слота startSlot (s0, s1, ...).
  if samplers.len == 0: return
  cast[D3D11ContextPSSetSamplersProc](comSlot(ctx, 10))(
    ctx, startSlot, uint32(samplers.len),
    cast[ptr pointer](unsafeAddr samplers[0]))

proc d3dVSSetShader*(ctx: pointer; shader: pointer) =
  cast[D3D11ContextVSSetShaderProc](comSlot(ctx, 11))(ctx, shader, nil, 0)

proc d3dDrawIndexed*(ctx: pointer; count, startIndex: uint32; baseVertex: int32) =
  cast[D3D11ContextDrawIndexedProc](comSlot(ctx, 12))(ctx, count, startIndex, baseVertex)

proc d3dDraw*(ctx: pointer; count, startVertex: uint32) =
  ## Draw — слот 13 vtable контекста (сразу за DrawIndexed).
  cast[proc(self: pointer; vertexCount: uint32; startVertexLocation: uint32) {.stdcall.}](
    comSlot(ctx, 13))(ctx, count, startVertex)

proc d3dDrawIndexedInstanced*(ctx: pointer; indexCount, instanceCount: uint32;
                              startIndex: uint32; baseVertex: int32;
                              startInstance: uint32) =
  ## DrawIndexedInstanced — слот 20: сразу за IASetIndexBuffer (19), раньше
  ## DrawInstanced (21) и IASetPrimitiveTopology (24, им уже пользуется
  ## d3dSetTopology). Порядок сверен с объявлением ID3D11DeviceContext.
  cast[proc(self: pointer; indexCount, instanceCount: uint32;
            startIndexLocation: uint32; baseVertexLocation: int32;
            startInstanceLocation: uint32) {.stdcall.}](
    comSlot(ctx, 20))(ctx, indexCount, instanceCount, startIndex, baseVertex,
                      startInstance)

proc d3dDrawInstanced*(ctx: pointer; vertexCount, instanceCount: uint32;
                       startVertex, startInstance: uint32) =
  ## DrawInstanced — слот 21, следующий за DrawIndexedInstanced.
  cast[proc(self: pointer; vertexCount, instanceCount: uint32;
            startVertexLocation, startInstanceLocation: uint32) {.stdcall.}](
    comSlot(ctx, 21))(ctx, vertexCount, instanceCount, startVertex, startInstance)

proc d3dMap*(ctx: pointer; resource: pointer; subresource, mapType, mapFlags: uint32;
             mapped: ptr D3D11_MAPPED_SUBRESOURCE): HRESULT =
  cast[D3D11ContextMapProc](comSlot(ctx, 14))(
    ctx, resource, subresource, mapType, mapFlags, mapped)

proc d3dUnmap*(ctx: pointer; resource: pointer; subresource: uint32) =
  cast[D3D11ContextUnmapProc](comSlot(ctx, 15))(ctx, resource, subresource)

proc d3dSetInputLayout*(ctx: pointer; layout: pointer) =
  cast[D3D11ContextIASetInputLayoutProc](comSlot(ctx, 17))(ctx, layout)

proc d3dSetVertexBuffer*(ctx: pointer; buffer: pointer; stride, offset: uint32) =
  var b = buffer
  var s = stride
  var o = offset
  cast[D3D11ContextIASetVertexBuffersProc](comSlot(ctx, 18))(
    ctx, 0, 1, addr b, addr s, addr o)

proc d3dSetVertexBufferAt*(ctx: pointer; slot: uint32; buffer: pointer;
                           stride, offset: uint32) =
  ## Привязывает вершинный буфер к слоту: 0 — геометрия, 1 — инстансы.
  ##
  ## D3D11 держит оба слота в одном вызове IASetVertexBuffers; привязка
  ## одного слота оставляет второй нетронутым — так же ведут себя OpenGL и
  ## Vulkan, и это важно: смена геометрии не должна отвязывать инстансы.
  var b = buffer
  var s = stride
  var o = offset
  cast[D3D11ContextIASetVertexBuffersProc](comSlot(ctx, 18))(
    ctx, slot, 1, addr b, addr s, addr o)

proc d3dSetIndexBuffer*(ctx: pointer; buffer: pointer; format, offset: uint32) =
  cast[D3D11ContextIASetIndexBufferProc](comSlot(ctx, 19))(
    ctx, buffer, format, offset)

proc d3dSetTopology*(ctx: pointer; topology: uint32) =
  cast[D3D11ContextIASetPrimitiveTopologyProc](comSlot(ctx, 24))(ctx, topology)

proc d3dSetRenderTargets*(ctx: pointer; view: pointer) =
  var v = view
  cast[D3D11ContextOMSetRenderTargetsProc](comSlot(ctx, 33))(ctx, 1, addr v, nil)

proc d3dSetRenderTargetAndDepth*(ctx: pointer; view, depth: pointer) =
  ## Цветовая цель и буфер глубины одним вызовом — обычная привязка кадра.
  var v = view
  cast[D3D11ContextOMSetRenderTargetsProc](comSlot(ctx, 33))(
    ctx, 1, addr v, depth)

proc d3dUnsetRenderTargets*(ctx: pointer) =
  ## Отвязывает цели рендера: контекст больше ни на что не ссылается.
  ##
  ## Нужно перед ResizeBuffers: привязанное представление держит собственные
  ## ссылки на буферы цепочки, и DXGI отказывается менять её размер, пока они
  ## живы, — возвращает DXGI_ERROR_INVALID_CALL.
  cast[D3D11ContextOMSetRenderTargetsProc](comSlot(ctx, 33))(ctx, 0, nil, nil)

proc d3dSetBlendState*(ctx: pointer; state: pointer) =
  var factor: array[4, float32]
  cast[D3D11ContextOMSetBlendStateProc](comSlot(ctx, 35))(
    ctx, state, cast[ptr float32](addr factor), 0xFFFFFFFF'u32)

proc d3dSetDepthStencilState*(ctx: pointer; state: pointer; stencilRef: uint32 = 0) =
  ## Включает (или выключает, если `state == nil`) тест глубины.
  cast[D3D11ContextOMSetDepthStencilStateProc](comSlot(ctx, 36))(
    ctx, state, stencilRef)

proc d3dClearDepthStencilView*(ctx: pointer; view: pointer; depth: float32) =
  ## Очищает буфер глубины: `clearFlags = DEPTH` (0x1).
  cast[D3D11ContextClearDepthStencilViewProc](comSlot(ctx, 53))(
    ctx, view, 0x1'u32, depth, 0'u8)

proc d3dClearDepthStencilViewFull*(ctx: pointer; view: pointer; clearFlags: uint32;
                                   depth: float32; stencil: uint8) =
  ## Очищает глубину и/или шаблон: какие — задаёт clearFlags.
  cast[D3D11ContextClearDepthStencilViewProc](comSlot(ctx, 53))(
    ctx, view, clearFlags, depth, stencil)

proc d3dSetRasterizerState*(ctx: pointer; state: pointer) =
  cast[D3D11ContextRSSetStateProc](comSlot(ctx, 43))(ctx, state)

proc d3dSetViewport*(ctx: pointer; vp: D3D11_VIEWPORT) =
  cast[D3D11ContextRSSetViewportsProc](comSlot(ctx, 44))(ctx, 1, unsafeAddr vp)

proc d3dSetScissor*(ctx: pointer; r: D3D11_RECT) =
  cast[D3D11ContextRSSetScissorRectsProc](comSlot(ctx, 45))(ctx, 1, unsafeAddr r)

proc d3dCopyResource*(ctx: pointer; dst, src: pointer) =
  cast[D3D11ContextCopyResourceProc](comSlot(ctx, 47))(ctx, dst, src)

# ResolveSubresource — слот 57: сводит выборки мультисэмплингового ресурса
# в обычный. Формат задаётся явно: у ресурса может быть типовой формат,
# а для сведения нужен конкретный.
proc d3dResolveSubresource*(ctx: pointer; dst: pointer; dstSub: uint32;
                            src: pointer; srcSub: uint32; format: uint32) =
  cast[D3D11ContextResolveSubresourceProc](comSlot(ctx, 57))(
    ctx, dst, dstSub, src, srcSub, format)

proc d3dCopySubresourceRegion*(ctx: pointer; dst: pointer;
    dstSubresource, dstX, dstY, dstZ: uint32; src: pointer;
    srcSubresource: uint32; srcBox: ptr D3D11_BOX) =
  cast[D3D11ContextCopySubresourceRegionProc](comSlot(ctx, 46))(
    ctx, dst, dstSubresource, dstX, dstY, dstZ, src, srcSubresource, srcBox)

proc d3dUpdateSubresource*(ctx: pointer; resource: pointer; box: ptr D3D11_BOX;
                           data: pointer; rowPitch, depthPitch: uint32) =
  cast[D3D11ContextUpdateSubresourceProc](comSlot(ctx, 48))(
    ctx, resource, 0, box, data, rowPitch, depthPitch)

proc d3dClearRenderTargetView*(ctx: pointer; view: pointer;
    color: array[4, float32]; rect: ptr D3D11_RECT) =
  var c = color
  cast[D3D11ContextClearRenderTargetViewProc](comSlot(ctx, 50))(
    ctx, view, cast[ptr float32](addr c), (if rect == nil: 0'u32 else: 1'u32), rect)

proc d3dFlush*(ctx: pointer) =
  cast[D3D11ContextFlushProc](comSlot(ctx, 111))(ctx)

proc d3dGenerateMips*(ctx: pointer; view: pointer) =
  cast[D3D11ContextGenerateMipsProc](comSlot(ctx, 54))(ctx, view)

# ---------------------------------------------------------------------------
# Отладочный слой: ID3D11Debug и ID3D11InfoQueue
# ---------------------------------------------------------------------------
#
# Оба интерфейса существуют только у устройства, созданного с флагом
# D3D11_CREATE_DEVICE_DEBUG (и только на машине с установленным слоем
# отладки — он приходит с Windows SDK или Graphics Tools). QueryInterface
# без слоя возвращает E_NOINTERFACE, и это не ошибка: учёт памяти ведёт
# сам бэкенд, а отчёт драйвера — сверка с правдой.

proc d3dDebugSetFeatureMask*(debug: pointer; mask: uint32): HRESULT =
  ## `ID3D11Debug::SetFeatureMask` — слот 3. Интерфейс наследует прямо
  ## IUnknown: сразу за тремя методами IUnknown идут его собственные, и
  ## SetFeatureMask первый из них (порядок сверён с d3d11sdklayers.h;
  ## MSDN утверждает наследование от ID3D11DeviceChild, но заголовок SDK
  ## — истина для ABI). Используется как проба интерфейса: SetFeatureMask(0)
  ## ничего не меняет, а верный слот обязан вернуть S_OK.
  cast[proc(self: pointer; mask: uint32): HRESULT {.stdcall.}](
    comSlot(debug, 3))(debug, mask)

proc d3dDebugReportLiveDeviceObjects*(debug: pointer; flags: uint32): HRESULT =
  ## `ID3D11Debug::ReportLiveDeviceObjects` — слот 10.
  ##
  ## После трёх слотов IUnknown идут 9 методов отладчика в порядке из
  ## d3d11sdklayers.h: SetFeatureMask (3), GetFeatureMask (4),
  ## SetPresentPerRenderOpDelay (5), GetPresentPerRenderOpDelay (6),
  ## SetSwapChain (7), GetSwapChain (8), ValidateContext (9),
  ## ReportLiveDeviceObjects (10), ValidateContextForDispatch (11).
  ## Флаги — сумма D3D11_RLDO_*.
  cast[proc(self: pointer; flags: uint32): HRESULT {.stdcall.}](
    comSlot(debug, 10))(debug, flags)

proc d3dSetObjectName*(child: pointer; name: string) =
  ## Называет объект для отчётов отладочного слоя: SetPrivateData
  ## (WKPDID_D3DDebugObjectName) — слот 5 у ID3D11DeviceChild.
  ##
  ## ReportLiveDeviceObjects печатает имя только у объектов, названных
  ## заранее: отчёт по утечке без имён показывает указатели, а не виновников.
  ## Строка передаётся с завершающим нулём.
  if child == nil or name.len == 0: return
  var bytes = newSeq[char](name.len + 1)
  for i, ch in name: bytes[i] = ch
  let size = uint32(name.len + 1)
  discard cast[proc(self: pointer; guid: ptr GUID; size: uint32;
                    data: pointer): HRESULT {.stdcall.}](comSlot(child, 5))(
    child, unsafeAddr WKPDID_D3DDebugObjectName, size, addr bytes[0])

proc d3dInfoQueueAddApplicationMessage*(queue: pointer; severity: uint32;
                                        text: string): HRESULT =
  ## `ID3D11InfoQueue::AddApplicationMessage` — слот 29: после AddMessage (28),
  ## впереди — вся группа счётчиков и storage/retrieval-фильтров (3–27).
  ## Служит самопроверкой очереди: своё сообщение обязано попасть в
  ## хранилище и увеличить счётчик на единицу.
  cast[proc(self: pointer; severity: uint32; description: cstring): HRESULT {.stdcall.}](
    comSlot(queue, 29))(queue, severity, text)

proc d3dInfoQueueSetMessageCountLimit*(queue: pointer; limit: uint64): HRESULT =
  ## `ID3D11InfoQueue::SetMessageCountLimit` — слот 3, первый собственный
  ## метод интерфейса (он тоже наследует прямо IUnknown). По умолчанию
  ## очередь держит немного сообщений и молча выбрасывает лишние — для
  ## полного отчёта живых объектов лимит поднимается заранее.
  cast[proc(self: pointer; limit: uint64): HRESULT {.stdcall.}](
    comSlot(queue, 3))(queue, limit)

proc d3dInfoQueueGetNumStoredMessages*(queue: pointer): uint64 =
  ## `ID3D11InfoQueue::GetNumStoredMessages` — слот 8, впереди счётчики
  ## GetNumMessagesAllowedByStorageFilter (6) и
  ## GetNumMessagesDeniedByStorageFilter (7). Возвращает UINT64.
  ## Сверено с d3d11sdklayers.h.
  cast[proc(self: pointer): uint64 {.stdcall.}](comSlot(queue, 8))(queue)

proc d3dInfoQueueGetMessage*(queue: pointer; index: uint64;
                             message: ptr D3D11_MESSAGE;
                             byteLength: ptr csize_t): HRESULT =
  ## `ID3D11InfoQueue::GetMessage` — слот 5, сразу после
  ## ClearStoredMessages (4). Читается двумя вызовами: первый с
  ## `message == nil` отдаёт требуемый размер в `byteLength` (структура
  ## плюс текст описания, см. D3D11_MESSAGE), второй — само сообщение.
  ## Индекс — UINT64.
  cast[proc(self: pointer; index: uint64; message: ptr D3D11_MESSAGE;
            byteLength: ptr csize_t): HRESULT {.stdcall.}](comSlot(queue, 5))(
    queue, index, message, byteLength)

proc d3dInfoQueueClearStoredMessages*(queue: pointer) =
  ## `ID3D11InfoQueue::ClearStoredMessages` — слот 4, возвращает void.
  ## Очистка после чтения: иначе следующий отчёт начнётся с сообщений
  ## прошлого раза.
  cast[proc(self: pointer) {.stdcall.}](comSlot(queue, 4))(queue)

proc d3dInfoQueueClearStorageFilter*(queue: pointer) =
  ## `ID3D11InfoQueue::ClearStorageFilter` — слот 14, возвращает void.
  ##
  ## Снимает storage-фильтр целиком. Дефолтный фильтр слоя отвергает
  ## INFO-сообщения — а отчёт ReportLiveDeviceObjects попадает в очередь
  ## именно с серьёзностью INFO: без этой очистки очередь всегда пуста.
  cast[proc(self: pointer) {.stdcall.}](comSlot(queue, 14))(queue)

# ---------------------------------------------------------------------------
# D3DCompile
# ---------------------------------------------------------------------------

type
  D3DCompileProc* = proc(srcData: pointer; srcDataSize: csize_t; sourceName: cstring;
    defines: pointer; includeObj: pointer; entrypoint: cstring; target: cstring;
    flags1, flags2: uint32; code: ptr pointer; errorMsgs: ptr pointer): HRESULT {.stdcall.}
  D3DBlobGetBufferPointerProc* = proc(self: pointer): pointer {.stdcall.}
  D3DBlobGetBufferSizeProc* = proc(self: pointer): csize_t {.stdcall.}

proc D3DCompileRaw(srcData: pointer; srcDataSize: csize_t;
    sourceName: cstring; defines: pointer; includeObj: pointer;
    entrypoint: cstring; target: cstring; flags1, flags2: uint32;
    code: ptr pointer; errorMsgs: ptr pointer): HRESULT
    {.importc: "D3DCompile", dynlib: "d3dcompiler_47.dll", stdcall.}

proc d3dCompile*(src: string; entrypoint, target: cstring; code: ptr pointer;
                 errorMsgs: ptr pointer): HRESULT =
  result = D3DCompileRaw(unsafeAddr src[0], csize_t(src.len), "nimframe.hlsl",
                         nil, nil, entrypoint, target, 0'u32, 0'u32,
                         code, errorMsgs)

proc blobPointer*(blob: pointer): pointer =
  cast[D3DBlobGetBufferPointerProc](comSlot(blob, 3))(blob)

proc blobSize*(blob: pointer): csize_t =
  cast[D3DBlobGetBufferSizeProc](comSlot(blob, 4))(blob)

# ---------------------------------------------------------------------------
# WIC
# ---------------------------------------------------------------------------

type
  CoInitializeExProc* = proc(reserved: pointer; coinit: uint32): HRESULT {.stdcall.}
  CoCreateInstanceProc* = proc(clsid: ptr GUID; outer: pointer; clsctx: uint32;
    iid: ptr GUID; pv: ptr pointer): HRESULT {.stdcall.}
  WICCreateStreamProc* = proc(self: pointer; stream: ptr pointer): HRESULT {.stdcall.}
  WICCreateDecoderFromStreamProc* = proc(self: pointer; stream: pointer;
    vendor: pointer; options: uint32; decoder: ptr pointer): HRESULT {.stdcall.}
  WICCreateFormatConverterProc* = proc(self: pointer; conv: ptr pointer): HRESULT {.stdcall.}
  WICStreamInitializeFromMemoryProc* = proc(self: pointer; buffer: pointer;
    size: uint32): HRESULT {.stdcall.}
  WICDecoderGetFrameProc* = proc(self: pointer; index: uint32; frame: ptr pointer): HRESULT {.stdcall.}
  WICSourceGetSizeProc* = proc(self: pointer; w, h: ptr uint32): HRESULT {.stdcall.}
  WICSourceCopyPixelsProc* = proc(self: pointer; rect: pointer; stride: uint32;
    bufferSize: uint32; buffer: pointer): HRESULT {.stdcall.}
  WICConverterInitializeProc* = proc(self: pointer; source: pointer;
    dstFormat: ptr GUID; dither: uint32; palette: pointer; alpha: float32;
    paletteType: uint32): HRESULT {.stdcall.}

proc CoInitializeExRaw(reserved: pointer; coinit: uint32): HRESULT
    {.importc: "CoInitializeEx", dynlib: "ole32.dll", stdcall.}
proc CoCreateInstanceRaw(clsid: ptr GUID; outer: pointer; clsctx: uint32;
    iid: ptr GUID; pv: ptr pointer): HRESULT
    {.importc: "CoCreateInstance", dynlib: "ole32.dll", stdcall.}

proc coInitialize*() =
  discard CoInitializeExRaw(nil, COINIT_APARTMENTTHREADED or COINIT_DISABLE_OLE1DDE)

proc coCreateInstance*(clsid, iid: ptr GUID; pv: ptr pointer): HRESULT =
  result = CoCreateInstanceRaw(clsid, nil, CLSCTX_INPROC_SERVER, iid, pv)

proc wicCreateStream*(factory: pointer; stream: ptr pointer): HRESULT =
  cast[WICCreateStreamProc](comSlot(factory, 14))(factory, stream)

proc shCreateMemStream*(data: pointer; size: uint32): pointer
    {.importc: "SHCreateMemStream", dynlib: "shlwapi.dll", stdcall.}

proc wicCreateDecoderFromStream*(factory: pointer; stream: pointer;
                                 decoder: ptr pointer): HRESULT =
  cast[WICCreateDecoderFromStreamProc](comSlot(factory, 4))(
    factory, stream, nil, WICDecodeMetadataCacheOnDemand, decoder)

proc wicCreateFormatConverter*(factory: pointer; conv: ptr pointer): HRESULT =
  cast[WICCreateFormatConverterProc](comSlot(factory, 10))(factory, conv)

proc wicStreamInitFromMemory*(stream: pointer; buffer: pointer; size: uint32): HRESULT =
  # IWICStream: InitializeFromFilename 3, InitializeFromMemory 4.
  cast[WICStreamInitializeFromMemoryProc](comSlot(stream, 4))(stream, buffer, size)

proc wicDecoderGetFrame*(decoder: pointer; frame: ptr pointer): HRESULT =
  cast[WICDecoderGetFrameProc](comSlot(decoder, 13))(decoder, 0, frame)

proc wicSourceSize*(source: pointer; w, h: ptr uint32): HRESULT =
  cast[WICSourceGetSizeProc](comSlot(source, 3))(source, w, h)

proc wicSourceCopyPixels*(source: pointer; stride, bufferSize: uint32;
                          buffer: pointer): HRESULT =
  cast[WICSourceCopyPixelsProc](comSlot(source, 7))(
    source, nil, stride, bufferSize, buffer)

proc wicConverterInitialize*(conv: pointer; source: pointer): HRESULT =
  cast[WICConverterInitializeProc](comSlot(conv, 8))(
    conv, source, cast[ptr GUID](unsafeAddr GUID_WICPixelFormat32bppRGBA),
    WICBitmapDitherTypeNone, nil, 0.0'f32, WICBitmapPaletteTypeCustom)

# ---------------------------------------------------------------------------
# Мелочи
# ---------------------------------------------------------------------------

proc dxgiFormatName*(fmt: uint32): string =
  case fmt
  of DXGI_FORMAT_B8G8R8A8_UNORM: "B8G8R8A8_UNORM"
  of DXGI_FORMAT_R8G8B8A8_UNORM: "R8G8B8A8_UNORM"
  else: "DXGI_FORMAT " & $fmt

