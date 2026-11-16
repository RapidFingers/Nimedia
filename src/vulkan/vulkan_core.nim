## Привязки Vulkan 1.0 (Win32): типы, константы и загрузка `vulkan-1.dll`.
##
## Модуль повторяет то, что делает `directx/d2dcom`: объявляет типы и
## константы один в один с `vulkan_core.h`, а функции берёт из библиотеки
## во время работы. Vulkan грузится именно так, а не статической
## линковкой: `vulkan-1.dll` есть не на каждой машине и не в каждой
## конфигурации, и приложение должно уметь сказать «Vulkan не установлен»,
## а не «не запускается».
##
## ## Что здесь есть, а что нет
##
## Объявлено только то, что нужно для одного 3D-кадра: instance, device,
## swapchain, render pass, pipeline, дескрипторы, команды и синхронизация.
## Полные привязки Vulkan — это десятки тысяч строк, и большая их часть
## приложению не нужна. Недостающее добавляется по месту, и структуры
## описаны по одному из трёх источников:
##
## * `vulkan_core.h` из Vulkan-Headers 1.3.290 — значения констант и
##   `sType`/порядок полей;
## * `vulkan_win32.h` — `VkWin32SurfaceCreateInfoKHR`;
## * таблица vtable из `vulkan-1.dll` (`vkGetInstanceProcAddr`), по которой
##   видно, какие функции существуют в Vulkan 1.0.

when not defined(windows):
  {.error: "vulkan/vk доступен только на Windows (нужен VK_KHR_win32_surface)".}

import std/dynlib
import gfx/types

# ---------------------------------------------------------------------------
# Типы Vulkan
# ---------------------------------------------------------------------------

type
  VkBool32* = uint32
  VkFlags* = uint32
  VkFlags64* = uint64
  VkResult* = int32
  VkStructureType* = uint32
  VkInstance* = pointer
  VkPhysicalDevice* = pointer
  VkDevice* = pointer
  VkQueue* = pointer
  VkCommandBuffer* = pointer
  VkSemaphore* = pointer
  VkFence* = pointer
  VkBuffer* = uint64
  VkImage* = uint64
  VkImageView* = uint64
  VkDeviceMemory* = uint64
  VkShaderModule* = uint64
  VkPipeline* = uint64
  VkPipelineLayout* = uint64
  VkPipelineCache* = uint64
  VkRenderPass* = uint64
  VkFramebuffer* = uint64
  VkCommandPool* = uint64
  VkDescriptorSet* = uint64
  VkDescriptorSetLayout* = uint64
  VkDescriptorPool* = uint64
  VkSampler* = uint64
  VkSurfaceKHR* = uint64
  VkSwapchainKHR* = uint64
  VkDebugUtilsMessengerEXT* = uint64
  PFN_vkVoidFunction* = pointer

  VkAllocationCallbacks* {.bycopy.} = object
    pUserData*: pointer
    pfnAllocation*: pointer
    pfnReallocation*: pointer
    pfnFree*: pointer
    pfnInternalAllocation*: pointer
    pfnInternalFree*: pointer

  VkApplicationInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    pApplicationName*: cstring
    applicationVersion*: uint32
    pEngineName*: cstring
    engineVersion*: uint32
    apiVersion*: uint32

  VkInstanceCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    pApplicationInfo*: ptr VkApplicationInfo
    enabledLayerCount*: uint32
    ppEnabledLayerNames*: ptr cstring
    enabledExtensionCount*: uint32
    ppEnabledExtensionNames*: ptr cstring

  VkQueueFamilyProperties* {.bycopy.} = object
    queueFlags*: VkFlags
    queueCount*: uint32
    timestampValidBits*: uint32
    minImageTransferGranularity*: VkExtent3D

  VkExtent3D* {.bycopy.} = object
    width*, height*, depth*: uint32

  VkExtent2D* {.bycopy.} = object
    width*, height*: uint32

  VkOffset2D* {.bycopy.} = object
    x*, y*: int32

  VkOffset3D* {.bycopy.} = object
    x*, y*, z*: int32

  VkRect2D* {.bycopy.} = object
    offset*: VkOffset2D
    extent*: VkExtent2D

  VkPhysicalDeviceProperties* {.bycopy.} = object
    apiVersion*: uint32
    driverVersion*: uint32
    vendorID*: uint32
    deviceID*: uint32
    deviceType*: uint32
    deviceName*: array[256, char]
    pipelineCacheUUID*: array[16, uint8]
    limits*: array[504, uint8]
    sparseProperties*: array[80, uint8]

  VkPhysicalDeviceFeatures* {.bycopy.} = object
    ## 55 `VkBool32` подряд — ровно как в `vulkan_core.h`.
    data*: array[55, VkBool32]

  VkPhysicalDeviceMemoryProperties* {.bycopy.} = object
    memoryTypeCount*: uint32
    memoryTypes*: array[32, VkMemoryType]
    memoryHeapCount*: uint32
    memoryHeaps*: array[16, VkMemoryHeap]

  VkMemoryType* {.bycopy.} = object
    propertyFlags*: VkFlags
    heapIndex*: uint32

  VkMemoryHeap* {.bycopy.} = object
    size*: uint64
    flags*: VkFlags

  VkDeviceQueueCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    queueFamilyIndex*: uint32
    queueCount*: uint32
    pQueuePriorities*: ptr float32

  VkDeviceCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    queueCreateInfoCount*: uint32
    pQueueCreateInfos*: ptr VkDeviceQueueCreateInfo
    enabledLayerCount*: uint32
    ppEnabledLayerNames*: ptr cstring
    enabledExtensionCount*: uint32
    ppEnabledExtensionNames*: ptr cstring
    pEnabledFeatures*: ptr VkPhysicalDeviceFeatures

  VkWin32SurfaceCreateInfoKHR* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    hinstance*: pointer
    hwnd*: pointer

  VkSurfaceCapabilitiesKHR* {.bycopy.} = object
    minImageCount*: uint32
    maxImageCount*: uint32
    currentExtent*: VkExtent2D
    minImageExtent*: VkExtent2D
    maxImageExtent*: VkExtent2D
    maxImageArrayLayers*: uint32
    supportedTransforms*: VkFlags
    currentTransform*: uint32
    supportedCompositeAlpha*: VkFlags
    supportedUsageFlags*: VkFlags

  VkSurfaceFormatKHR* {.bycopy.} = object
    format*: uint32
    colorSpace*: uint32

  VkSwapchainCreateInfoKHR* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    surface*: VkSurfaceKHR
    minImageCount*: uint32
    imageFormat*: uint32
    imageColorSpace*: uint32
    imageExtent*: VkExtent2D
    imageArrayLayers*: uint32
    imageUsage*: VkFlags
    imageSharingMode*: uint32
    queueFamilyIndexCount*: uint32
    pQueueFamilyIndices*: ptr uint32
    preTransform*: uint32
    compositeAlpha*: uint32
    presentMode*: uint32
    clipped*: VkBool32
    oldSwapchain*: VkSwapchainKHR

  VkImageViewCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    image*: VkImage
    viewType*: uint32
    format*: uint32
    components*: VkComponentMapping
    subresourceRange*: VkImageSubresourceRange

  VkComponentMapping* {.bycopy.} = object
    r*, g*, b*, a*: uint32

  VkImageSubresourceRange* {.bycopy.} = object
    aspectMask*: VkFlags
    baseMipLevel*: uint32
    levelCount*: uint32
    baseArrayLayer*: uint32
    layerCount*: uint32

  VkImageSubresourceLayers* {.bycopy.} = object
    aspectMask*: VkFlags
    mipLevel*: uint32
    baseArrayLayer*: uint32
    layerCount*: uint32

  VkBufferImageCopy* {.bycopy.} = object
    bufferOffset*: uint64
    bufferRowLength*: uint32
    bufferImageHeight*: uint32
    imageSubresource*: VkImageSubresourceLayers
    imageOffset*: VkOffset3D
    imageExtent*: VkExtent3D

  VkBufferCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    size*: uint64
    usage*: VkFlags
    sharingMode*: uint32
    queueFamilyIndexCount*: uint32
    pQueueFamilyIndices*: ptr uint32

  VkMemoryRequirements* {.bycopy.} = object
    size*: uint64
    alignment*: uint64
    memoryTypeBits*: uint32

  VkMemoryAllocateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    allocationSize*: uint64
    memoryTypeIndex*: uint32

  VkImageCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    imageType*: uint32
    format*: uint32
    extent*: VkExtent3D
    mipLevels*: uint32
    arrayLayers*: uint32
    samples*: uint32
    tiling*: uint32
    usage*: VkFlags
    sharingMode*: uint32
    queueFamilyIndexCount*: uint32
    pQueueFamilyIndices*: ptr uint32
    initialLayout*: uint32

  VkSamplerCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    magFilter*: uint32
    minFilter*: uint32
    mipmapMode*: uint32
    addressModeU*: uint32
    addressModeV*: uint32
    addressModeW*: uint32
    mipLodBias*: float32
    anisotropyEnable*: VkBool32
    maxAnisotropy*: float32
    compareEnable*: VkBool32
    compareOp*: uint32
    minLod*: float32
    maxLod*: float32
    borderColor*: uint32
    unnormalizedCoordinates*: VkBool32

  VkDescriptorSetLayoutBinding* {.bycopy.} = object
    binding*: uint32
    descriptorType*: uint32
    descriptorCount*: uint32
    stageFlags*: VkFlags
    pImmutableSamplers*: ptr VkSampler

  VkDescriptorSetLayoutCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    bindingCount*: uint32
    pBindings*: ptr VkDescriptorSetLayoutBinding

  VkDescriptorPoolSize* {.bycopy.} = object
    kind*: uint32
    descriptorCount*: uint32

  VkDescriptorPoolCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    maxSets*: uint32
    poolSizeCount*: uint32
    pPoolSizes*: ptr VkDescriptorPoolSize

  VkDescriptorSetAllocateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    descriptorPool*: VkDescriptorPool
    descriptorSetCount*: uint32
    pSetLayouts*: ptr VkDescriptorSetLayout

  VkDescriptorBufferInfo* {.bycopy.} = object
    buffer*: VkBuffer
    offset*: uint64
    range*: uint64

  VkDescriptorImageInfo* {.bycopy.} = object
    sampler*: VkSampler
    imageView*: VkImageView
    imageLayout*: uint32

  VkWriteDescriptorSet* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    dstSet*: VkDescriptorSet
    dstBinding*: uint32
    dstArrayElement*: uint32
    descriptorCount*: uint32
    descriptorType*: uint32
    pImageInfo*: ptr VkDescriptorImageInfo
    pBufferInfo*: ptr VkDescriptorBufferInfo
    pTexelBufferView*: ptr VkBufferView

  VkBufferView* = uint64

  VkPipelineShaderStageCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    stage*: uint32
    module*: VkShaderModule
    pName*: cstring
    pSpecializationInfo*: pointer

  VkVertexInputBindingDescription* {.bycopy.} = object
    binding*: uint32
    stride*: uint32
    inputRate*: uint32

  VkVertexInputAttributeDescription* {.bycopy.} = object
    location*: uint32
    binding*: uint32
    format*: uint32
    offset*: uint32

  VkPipelineVertexInputStateCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    vertexBindingDescriptionCount*: uint32
    pVertexBindingDescriptions*: ptr VkVertexInputBindingDescription
    vertexAttributeDescriptionCount*: uint32
    pVertexAttributeDescriptions*: ptr VkVertexInputAttributeDescription

  VkPipelineInputAssemblyStateCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    topology*: uint32
    primitiveRestartEnable*: VkBool32

  VkViewport* {.bycopy.} = object
    x*, y*: float32
    width*, height*: float32
    minDepth*, maxDepth*: float32

  VkPipelineViewportStateCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    viewportCount*: uint32
    pViewports*: ptr VkViewport
    scissorCount*: uint32
    pScissors*: ptr VkRect2D

  VkPipelineRasterizationStateCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    depthClampEnable*: VkBool32
    rasterizerDiscardEnable*: VkBool32
    polygonMode*: uint32
    cullMode*: VkFlags
    frontFace*: uint32
    depthBiasEnable*: VkBool32
    depthBiasConstantFactor*: float32
    depthBiasClamp*: float32
    depthBiasSlopeFactor*: float32
    lineWidth*: float32

  VkPipelineTessellationStateCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    patchControlPoints*: uint32

  VkPipelineMultisampleStateCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    rasterizationSamples*: uint32
    sampleShadingEnable*: VkBool32
    minSampleShading*: float32
    pSampleMask*: ptr VkBool32
    alphaToCoverageEnable*: VkBool32
    alphaToOneEnable*: VkBool32

  VkStencilOpState* {.bycopy.} = object
    failOp*: uint32
    passOp*: uint32
    depthFailOp*: uint32
    compareOp*: uint32
    compareMask*: uint32
    writeMask*: uint32
    reference*: uint32

  VkPipelineDepthStencilStateCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    depthTestEnable*: VkBool32
    depthWriteEnable*: VkBool32
    depthCompareOp*: uint32
    depthBoundsTestEnable*: VkBool32
    stencilTestEnable*: VkBool32
    front*: VkStencilOpState
    back*: VkStencilOpState
    minDepthBounds*: float32
    maxDepthBounds*: float32

  VkPipelineColorBlendAttachmentState* {.bycopy.} = object
    blendEnable*: VkBool32
    srcColorBlendFactor*: uint32
    dstColorBlendFactor*: uint32
    colorBlendOp*: uint32
    srcAlphaBlendFactor*: uint32
    dstAlphaBlendFactor*: uint32
    alphaBlendOp*: uint32
    colorWriteMask*: VkFlags

  VkPipelineColorBlendStateCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    logicOpEnable*: VkBool32
    logicOp*: uint32
    attachmentCount*: uint32
    pAttachments*: ptr VkPipelineColorBlendAttachmentState
    blendConstants*: array[4, float32]

  VkPipelineDynamicStateCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    dynamicStateCount*: uint32
    pDynamicStates*: ptr uint32

  VkPipelineLayoutCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    setLayoutCount*: uint32
    pSetLayouts*: ptr VkDescriptorSetLayout
    pushConstantRangeCount*: uint32
    pPushConstantRanges*: pointer

  VkPushConstantRange* {.bycopy.} = object
    stageFlags*: VkFlags
    offset*: uint32
    size*: uint32

  VkGraphicsPipelineCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    stageCount*: uint32
    pStages*: ptr VkPipelineShaderStageCreateInfo
    pVertexInputState*: ptr VkPipelineVertexInputStateCreateInfo
    pInputAssemblyState*: ptr VkPipelineInputAssemblyStateCreateInfo
    pTessellationState*: ptr VkPipelineTessellationStateCreateInfo
    pViewportState*: ptr VkPipelineViewportStateCreateInfo
    pRasterizationState*: ptr VkPipelineRasterizationStateCreateInfo
    pMultisampleState*: ptr VkPipelineMultisampleStateCreateInfo
    pDepthStencilState*: ptr VkPipelineDepthStencilStateCreateInfo
    pColorBlendState*: ptr VkPipelineColorBlendStateCreateInfo
    pDynamicState*: ptr VkPipelineDynamicStateCreateInfo
    layout*: VkPipelineLayout
    renderPass*: VkRenderPass
    subpass*: uint32
    basePipelineHandle*: VkPipeline
    basePipelineIndex*: int32

  VkAttachmentDescription* {.bycopy.} = object
    flags*: VkFlags
    format*: uint32
    samples*: uint32
    loadOp*: uint32
    storeOp*: uint32
    stencilLoadOp*: uint32
    stencilStoreOp*: uint32
    initialLayout*: uint32
    finalLayout*: uint32

  VkAttachmentReference* {.bycopy.} = object
    attachment*: uint32
    layout*: uint32

  VkSubpassDescription* {.bycopy.} = object
    flags*: VkFlags
    pipelineBindPoint*: uint32
    inputAttachmentCount*: uint32
    pInputAttachments*: ptr VkAttachmentReference
    colorAttachmentCount*: uint32
    pColorAttachments*: ptr VkAttachmentReference
    pResolveAttachments*: ptr VkAttachmentReference
    pDepthStencilAttachment*: ptr VkAttachmentReference
    preserveAttachmentCount*: uint32
    pPreserveAttachments*: ptr uint32

  VkSubpassDependency* {.bycopy.} = object
    srcSubpass*: uint32
    dstSubpass*: uint32
    srcStageMask*: VkFlags
    dstStageMask*: VkFlags
    srcAccessMask*: VkFlags
    dstAccessMask*: VkFlags
    dependencyFlags*: VkFlags

  VkRenderPassCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    attachmentCount*: uint32
    pAttachments*: ptr VkAttachmentDescription
    subpassCount*: uint32
    pSubpasses*: ptr VkSubpassDescription
    dependencyCount*: uint32
    pDependencies*: ptr VkSubpassDependency

  VkFramebufferCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    renderPass*: VkRenderPass
    attachmentCount*: uint32
    pAttachments*: ptr VkImageView
    width*, height*: uint32
    layers*: uint32

  VkCommandPoolCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    queueFamilyIndex*: uint32

  VkCommandBufferAllocateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    commandPool*: VkCommandPool
    level*: uint32
    commandBufferCount*: uint32

  VkCommandBufferBeginInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    pInheritanceInfo*: pointer

  VkClearColorValue* {.bycopy.} = object
    ## Объединение `float32[4]` / `int32[4]` / `uint32[4]`.
    ##
    ## Повторяется как `float32[4]`: для очистки цветом это ровно та форма,
    ## которую читает драйвер, а целочисленные варианты нужны только для
    ## целочисленных форматов, которых здесь нет.
    float32*: array[4, float32]

  VkClearDepthStencilValue* {.bycopy.} = object
    depth*: float32
    stencil*: uint32

  VkClearValue* {.bycopy.} = object
    ## Объединение `VkClearColorValue` / `VkClearDepthStencilValue`.
    ##
    ## В C это `union` размером ровно 16 байт: и цвет (`float32[4]`), и
    ## глубина со stencil (`{float, uint32}`) занимают одно и то же место.
    ##
    ## В Nim объединений нет, поэтому здесь лежит одно поле `float32[4]` —
    ## те же 16 байт, а глубина и stencil читаются как его первые элементы
    ## через `clearDepth`. Если описать объединение как объект из двух
    ## полей подряд, оно станет 24 байтами, массив значений очистки
    ## «съедет», и драйвер прочитает глубину из мусора — тест глубины
    ## начнёт отбрасывать вообще всё, а кадр останется одного цвета.
    slots*: array[4, float32]

  VkImageMemoryBarrier* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    srcAccessMask*: VkFlags
    dstAccessMask*: VkFlags
    oldLayout*: uint32
    newLayout*: uint32
    srcQueueFamilyIndex*: uint32
    dstQueueFamilyIndex*: uint32
    image*: VkImage
    subresourceRange*: VkImageSubresourceRange

  VkSubmitInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    waitSemaphoreCount*: uint32
    pWaitSemaphores*: ptr VkSemaphore
    pWaitDstStageMask*: ptr VkFlags
    commandBufferCount*: uint32
    pCommandBuffers*: ptr VkCommandBuffer
    signalSemaphoreCount*: uint32
    pSignalSemaphores*: ptr VkSemaphore

  VkPresentInfoKHR* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    waitSemaphoreCount*: uint32
    pWaitSemaphores*: ptr VkSemaphore
    swapchainCount*: uint32
    pSwapchains*: ptr VkSwapchainKHR
    pImageIndices*: ptr uint32
    pResults*: ptr VkResult

  VkFenceCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags

  VkSemaphoreCreateInfo* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags

  VkBufferCopy* {.bycopy.} = object
    srcOffset*: uint64
    dstOffset*: uint64
    size*: uint64

  VkMemoryBarrier* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    srcAccessMask*: VkFlags
    dstAccessMask*: VkFlags

  VkPhysicalDeviceFeatures2* {.bycopy.} = object
    sType*: VkStructureType
    pNext*: pointer
    features*: VkPhysicalDeviceFeatures

  VkShaderModuleCreateInfoT* {.bycopy.} = object
    ## `VkShaderModuleCreateInfo` из `vulkan_core.h`.
    ##
    ## Назван с суффиксом `T`, потому что поле `pCode` требует указатель на
    ## `uint32`, а не на байты: SPIR-V выровнен по 4 байта, и принимать его
    ## как `seq[uint8]` без приведения нельзя.
    sType*: VkStructureType
    pNext*: pointer
    flags*: VkFlags
    codeSize*: uint
    pCode*: ptr uint32

  VkRenderPassBeginInfoT* {.bycopy.} = object
    ## `VkRenderPassBeginInfo`: render pass, framebuffer, область и значения
    ## очистки. Суффикс `T` — чтобы имя типа не совпадало с `vkCmdBeginRenderPass`.
    sType*: VkStructureType
    pNext*: pointer
    renderPass*: VkRenderPass
    framebuffer*: VkFramebuffer
    renderArea*: VkRect2D
    clearValueCount*: uint32
    pClearValues*: ptr VkClearValue

# ---------------------------------------------------------------------------
# Константы Vulkan 1.0
# ---------------------------------------------------------------------------

const
  VK_SUCCESS* = 0'i32
  VK_NOT_READY* = 1'i32
  VK_TIMEOUT* = 2'i32
  VK_INCOMPLETE* = 5'i32
  VK_SUBOPTIMAL_KHR* = 1000001003'i32
  VK_ERROR_OUT_OF_DATE_KHR* = -1000001004'i32
  VK_ERROR_SURFACE_LOST_KHR* = -1000000000'i32
  VK_ERROR_INITIALIZATION_FAILED* = -3'i32
  VK_ERROR_DEVICE_LOST* = -4'i32
  VK_ERROR_EXTENSION_NOT_PRESENT* = -7'i32

  VK_API_VERSION_1_0* = (1'u32 shl 22) or (0'u32 shl 12) or 0'u32

  VK_STRUCTURE_TYPE_APPLICATION_INFO* = 0'u32
  VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO* = 1'u32
  VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO* = 2'u32
  VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO* = 3'u32
  VK_STRUCTURE_TYPE_SUBMIT_INFO* = 4'u32
  VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO* = 5'u32
  VK_STRUCTURE_TYPE_FENCE_CREATE_INFO* = 8'u32
  VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO* = 9'u32
  VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO* = 12'u32
  VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO* = 14'u32
  VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO* = 15'u32
  VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO* = 16'u32
  VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO* = 18'u32
  VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO* = 19'u32
  VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO* = 20'u32
  VK_STRUCTURE_TYPE_PIPELINE_TESSELLATION_STATE_CREATE_INFO* = 21'u32
  VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO* = 22'u32
  VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO* = 23'u32
  VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO* = 24'u32
  VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO* = 25'u32
  VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO* = 26'u32
  VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO* = 27'u32
  VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO* = 28'u32
  VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO* = 30'u32
  VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO* = 31'u32
  VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO* = 32'u32
  VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO* = 33'u32
  VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO* = 34'u32
  VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET* = 35'u32
  VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO* = 37'u32
  VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO* = 38'u32
  VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO* = 43'u32
  VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO* = 39'u32
  VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO* = 40'u32
  VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO* = 42'u32
  VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER* = 44'u32
  VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER* = 45'u32
  VK_STRUCTURE_TYPE_MEMORY_BARRIER* = 46'u32
  VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR* = 1000001000'u32
  VK_STRUCTURE_TYPE_PRESENT_INFO_KHR* = 1000001001'u32
  VK_STRUCTURE_TYPE_WIN32_SURFACE_CREATE_INFO_KHR* = 1000009000'u32

  VK_FORMAT_UNDEFINED* = 0'u32
  VK_FORMAT_R8G8B8A8_UNORM* = 37'u32
  VK_FORMAT_B8G8R8A8_UNORM* = 44'u32
  VK_FORMAT_R32G32_SFLOAT* = 103'u32
  VK_FORMAT_R32G32B32_SFLOAT* = 106'u32
  VK_FORMAT_D32_SFLOAT* = 126'u32
  VK_FORMAT_D24_UNORM_S8_UINT* = 129'u32
  VK_FORMAT_D24_UNORM_S8_UINT_OPTIMAL* = 150'u32

  VK_IMAGE_TYPE_2D* = 1'u32
  VK_IMAGE_VIEW_TYPE_2D* = 1'u32
  VK_IMAGE_TILING_OPTIMAL* = 0'u32
  VK_SAMPLE_COUNT_1_BIT* = 1'u32
  VK_IMAGE_LAYOUT_UNDEFINED* = 0'u32
  VK_IMAGE_LAYOUT_GENERAL* = 1'u32
  VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL* = 2'u32
  VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL* = 3'u32
  VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL* = 5'u32
  VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL* = 7'u32
  VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL* = 6'u32
  VK_IMAGE_LAYOUT_PRESENT_SRC_KHR* = 1000001002'u32
  VK_IMAGE_ASPECT_COLOR_BIT* = 0x00000001'u32
  VK_IMAGE_ASPECT_DEPTH_BIT* = 0x00000002'u32
  VK_IMAGE_USAGE_TRANSFER_SRC_BIT* = 0x00000001'u32
  VK_IMAGE_USAGE_TRANSFER_DST_BIT* = 0x00000002'u32
  VK_IMAGE_USAGE_SAMPLED_BIT* = 0x00000004'u32
  VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT* = 0x00000010'u32
  VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT* = 0x00000020'u32
  VK_SHARING_MODE_EXCLUSIVE* = 0'u32
  VK_COMPONENT_SWIZZLE_IDENTITY* = 0'u32

  VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT* = 0x00000001'u32
  VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT* = 0x00002000'u32
  VK_PIPELINE_STAGE_VERTEX_SHADER_BIT* = 0x00000008'u32
  VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT* = 0x00000080'u32
  VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT* = 0x00000100'u32
  VK_PIPELINE_STAGE_LATE_FRAGMENT_TESTS_BIT* = 0x00000200'u32
  VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT* = 0x00000400'u32
  VK_PIPELINE_STAGE_TRANSFER_BIT* = 0x00001000'u32
  VK_PIPELINE_STAGE_ALL_COMMANDS_BIT* = 0x00010000'u32
  VK_ACCESS_TRANSFER_WRITE_BIT* = 0x00001000'u32
  VK_ACCESS_TRANSFER_READ_BIT* = 0x00000800'u32
  VK_ACCESS_SHADER_READ_BIT* = 0x00000020'u32
  VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT* = 0x00000100'u32
  VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT* = 0x00000400'u32
  VK_ACCESS_MEMORY_READ_BIT* = 0x00008000'u32

  VK_BUFFER_USAGE_TRANSFER_SRC_BIT* = 0x00000001'u32
  VK_BUFFER_USAGE_TRANSFER_DST_BIT* = 0x00000002'u32
  VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT* = 0x00000010'u32
  VK_BUFFER_USAGE_INDEX_BUFFER_BIT* = 0x00000040'u32
  VK_BUFFER_USAGE_VERTEX_BUFFER_BIT* = 0x00000080'u32
  VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT* = 0x00000001'u32
  VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT* = 0x00000002'u32
  VK_MEMORY_PROPERTY_HOST_COHERENT_BIT* = 0x00000004'u32
  VK_QUEUE_GRAPHICS_BIT* = 0x00000001'u32
  VK_FENCE_CREATE_SIGNALED_BIT* = 0x00000001'u32
  VK_COMMAND_POOL_CREATE_TRANSIENT_BIT* = 0x00000001'u32
  VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT* = 0x00000002'u32
  VK_COMMAND_BUFFER_LEVEL_PRIMARY* = 0'u32
  VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT* = 0x00000001'u32
  VK_INDEX_TYPE_UINT16* = 0'u32
  VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST* = 3'u32
  VK_POLYGON_MODE_FILL* = 0'u32
  VK_CULL_MODE_NONE* = 0'u32
  VK_CULL_MODE_FRONT_BIT* = 0x00000001'u32
  VK_CULL_MODE_BACK_BIT* = 0x00000002'u32
  VK_FRONT_FACE_COUNTER_CLOCKWISE* = 0'u32
  VK_COMPARE_OP_NEVER* = 0'u32
  VK_COMPARE_OP_LESS* = 1'u32
  VK_COMPARE_OP_EQUAL* = 2'u32
  VK_COMPARE_OP_LESS_OR_EQUAL* = 3'u32
  VK_COMPARE_OP_GREATER* = 4'u32
  VK_COMPARE_OP_NOT_EQUAL* = 5'u32
  VK_COMPARE_OP_GREATER_OR_EQUAL* = 6'u32
  VK_COMPARE_OP_ALWAYS* = 7'u32
  VK_STENCIL_FACE_FRONT_AND_BACK* = 0x00000003'u32
  VK_STENCIL_OP_KEEP* = 0'u32
  VK_STENCIL_OP_ZERO* = 1'u32
  VK_STENCIL_OP_REPLACE* = 2'u32
  VK_STENCIL_OP_INCREMENT_AND_CLAMP* = 3'u32
  VK_STENCIL_OP_DECREMENT_AND_CLAMP* = 4'u32
  VK_STENCIL_OP_INVERT* = 5'u32
  VK_STENCIL_OP_INCREMENT_AND_WRAP* = 6'u32
  VK_STENCIL_OP_DECREMENT_AND_WRAP* = 7'u32
  VK_BLEND_FACTOR_ZERO* = 0'u32
  VK_BLEND_FACTOR_ONE* = 1'u32
  VK_BLEND_OP_ADD* = 0'u32
  VK_COLOR_COMPONENT_R_BIT* = 0x00000001'u32
  VK_COLOR_COMPONENT_G_BIT* = 0x00000002'u32
  VK_COLOR_COMPONENT_B_BIT* = 0x00000004'u32
  VK_COLOR_COMPONENT_A_BIT* = 0x00000008'u32
  VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE* = 2'u32
  VK_FILTER_LINEAR* = 1'u32
  VK_SAMPLER_MIPMAP_MODE_LINEAR* = 1'u32
  VK_BORDER_COLOR_FLOAT_TRANSPARENT_BLACK* = 2'u32
  VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER* = 6'u32
  VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER* = 1'u32
  VK_SHADER_STAGE_VERTEX_BIT* = 0x00000001'u32
  VK_SHADER_STAGE_FRAGMENT_BIT* = 0x00000010'u32
  VK_PRESENT_MODE_IMMEDIATE_KHR* = 0'u32
  VK_PRESENT_MODE_MAILBOX_KHR* = 1'u32
  VK_PRESENT_MODE_FIFO_KHR* = 2'u32
  VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR* = 0x00000001'u32
  VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR* = 0x00000001'u32
  VK_COLOR_SPACE_SRGB_NONLINEAR_KHR* = 0'u32
  VK_ATTACHMENT_LOAD_OP_LOAD* = 0'u32
  VK_ATTACHMENT_LOAD_OP_CLEAR* = 1'u32
  VK_ATTACHMENT_LOAD_OP_DONT_CARE* = 2'u32
  VK_ATTACHMENT_STORE_OP_STORE* = 0'u32
  VK_ATTACHMENT_STORE_OP_DONT_CARE* = 1'u32
  VK_SUBPASS_EXTERNAL* = 0xFFFFFFFF'u32
  VK_PIPELINE_BIND_POINT_GRAPHICS* = 0'u32
  VK_VERTEX_INPUT_RATE_VERTEX* = 0'u32
  VK_VERTEX_INPUT_RATE_INSTANCE* = 1'u32
  VK_DYNAMIC_STATE_VIEWPORT* = 0'u32
  VK_DYNAMIC_STATE_SCISSOR* = 1'u32
  VK_WHOLE_SIZE* = 0xFFFFFFFFFFFFFFFF'u64

  VK_KHR_SURFACE_EXTENSION_NAME* = "VK_KHR_surface"
  VK_KHR_WIN32_SURFACE_EXTENSION_NAME* = "VK_KHR_win32_surface"
  VK_EXT_DEBUG_UTILS_EXTENSION_NAME* = "VK_EXT_debug_utils"

# ---------------------------------------------------------------------------
# Загрузка библиотеки
# ---------------------------------------------------------------------------

type
  VkGetInstanceProcAddrProc* = proc(instance: VkInstance; name: cstring): PFN_vkVoidFunction
    {.stdcall.}

var vkLib: LibHandle = nil

proc vkLoadLib*(): bool =
  ## Загружает `vulkan-1.dll`.
  ##
  ## Библиотека ищется по имени, а не по полному пути: установщик драйвера
  ## кладёт её в `system32`, и `LoadLibrary` найдёт её там сама. Если файла
  ## нет, возвращаем `false` — приложение скажет «Vulkan не установлен», а не
  ## упадёт на входе в `main`.
  if vkLib != nil: return true
  vkLib = loadLib("vulkan-1.dll")
  result = vkLib != nil

proc vkProcAddress*(name: string): PFN_vkVoidFunction =
  ## Адрес глобальной функции Vulkan (`vkCreateInstance`, `vkEnumerateInstanceExtensionProperties`).
  ##
  ## Доступен только через `vkGetInstanceProcAddr` с `instance = nil`: у
  ## `vulkan-1.dll` есть и прямые экспорты, но их имена зависят от драйвера,
  ## а этот путь работает всегда.
  if vkLib == nil: return nil
  let getProc = cast[VkGetInstanceProcAddrProc](symAddr(vkLib, "vkGetInstanceProcAddr"))
  if getProc == nil: return nil
  getProc(nil, cstring(name))

proc vkInstanceProc*(instance: VkInstance; name: string): PFN_vkVoidFunction =
  ## Адрес функции, привязанной к instance.
  if vkLib == nil: return nil
  let getProc = cast[VkGetInstanceProcAddrProc](symAddr(vkLib, "vkGetInstanceProcAddr"))
  if getProc == nil: return nil
  getProc(instance, cstring(name))

proc vkDeviceProc*(instance: VkInstance; device: VkDevice;
                   name: string): PFN_vkVoidFunction =
  ## Адрес функции, привязанной к устройству.
  ##
  ## Часть функций (`vkCreateGraphicsPipelines`, `vkCmdDrawIndexed`, …) у
  ## разных драйверов живёт за разными указателями, поэтому их берут именно
  ## у устройства. Взять их можно только через `vkGetDeviceProcAddr`, а его
  ## сам загрузчик отдаёт по instance: передать device в
  ## `vkGetInstanceProcAddr` нельзя — загрузчик проверит дескриптор и
  ## отвергнет его как чужой instance.
  if vkLib == nil: return nil
  let getDeviceProc = cast[proc(device: VkDevice; name: cstring): PFN_vkVoidFunction {.stdcall.}](
    vkInstanceProc(instance, "vkGetDeviceProcAddr"))
  if getDeviceProc == nil:
    raise newException(GraphicsError,
      "Vulkan: нет vkGetDeviceProcAddr — не создан instance")
  result = getDeviceProc(device, cstring(name))

proc vkCheck*(res: VkResult; what: string) =
  ## Проверяет результат вызова Vulkan и бросает исключение с кодом.
  ##
  ## `VK_ERROR_OUT_OF_DATE_KHR` и `VK_SUBOPTIMAL_KHR` — не ошибки в обычном
  ## смысле: это сигнал «пересоздай цепочку обмена», и обрабатывать их надо
  ## отдельно, поэтому проверка их не ловит.
  if res >= 0: return
  let name =
    case res
    of -1'i32: "VK_ERROR_OUT_OF_HOST_MEMORY"
    of -2'i32: "VK_ERROR_OUT_OF_DEVICE_MEMORY"
    of -3'i32: "VK_ERROR_INITIALIZATION_FAILED"
    of -4'i32: "VK_ERROR_DEVICE_LOST"
    of -5'i32: "VK_ERROR_MEMORY_MAP_FAILED"
    of -6'i32: "VK_ERROR_LAYER_NOT_PRESENT"
    of -7'i32: "VK_ERROR_EXTENSION_NOT_PRESENT"
    of -8'i32: "VK_ERROR_FEATURE_NOT_PRESENT"
    of -9'i32: "VK_ERROR_INCOMPATIBLE_DRIVER"
    of -10'i32: "VK_ERROR_TOO_MANY_OBJECTS"
    of -11'i32: "VK_ERROR_FORMAT_NOT_SUPPORTED"
    of -12'i32: "VK_ERROR_FRAGMENTED_POOL"
    else: "VkResult " & $res
  raise newException(GraphicsError, what & ": " & name)

proc getModuleHandle*(name: cstring): pointer =
  ## `GetModuleHandleW(nil)` — дескриптор текущего процесса.
  ##
  ## `VkWin32SurfaceCreateInfoKHR.hinstance` должен указывать на модуль
  ## процесса, и `nil` здесь означает именно «текущий». Отдельная обёртка
  ## нужна, чтобы не тянуть `winim`/`windows` ради одной строки.
  proc getModuleHandleW(name: cstring): pointer
    {.importc: "GetModuleHandleW", dynlib: "kernel32.dll", stdcall.}
  result = getModuleHandleW(nil)

proc vkVersionName*(version: uint32): string =  ## Версия Vulkan в виде `major.minor.patch`.
  $((version shr 22) and 0x7F) & "." & $((version shr 12) and 0x3FF) & "." &
    $(version and 0xFFF)

proc vkDeviceTypeName*(deviceType: uint32): string =
  ## Человеческое имя типа устройства.
  case deviceType
  of 0: "другое"
  of 1: "интегрированная графика"
  of 2: "дискретная видеокарта"
  of 3: "виртуальный GPU"
  of 4: "CPU"
  else: "тип " & $deviceType
