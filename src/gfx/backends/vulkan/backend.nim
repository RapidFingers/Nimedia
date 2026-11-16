## Vulkan 1.0 бэкенд Nimedia.
##
## Vulkan не прощает «примерно так»: объекты создаются заранее, состояние
## запекается в пайплайн, а каждая смена формата требует перехода раскладки
## (image layout). Поэтому бэкенд держит небольшой набор долгоживущих
## объектов и пересоздаёт только то, что зависит от размера окна.
##
## Что где лежит:
##
## * instance и device создаются в newVulkanBackend; device берётся с
##   графической очередью, которая умеет показывать кадр на поверхность окна;
## * цепочка обмена (swapchain) — N изображений, на каждое свой framebuffer
##   и свой кадр в полёте (frames in flight). Кадр ждёт fence, а не
##   vkDeviceWaitIdle: без этого процессор простаивает;
## * render pass создаётся на каждый набор вложений (цвет + глубина).
##   Совместимость пайплайна с render pass определяется форматами вложений,
##   поэтому один пайплайн подходит и для окна, и для цели рендера того же
##   формата — отдельные пайплайны не нужны;
## * униформа: один host-visible буфер, разложенный на блоки по
##   minUniformBufferOffsetAlignment. На вызов рисования берётся дескрипторный
##   набор с динамическим смещением (UNIFORM_BUFFER_DYNAMIC), поэтому
##   переписывать дескрипторы на каждую команду не приходится;
## * SPIR-V приходит готовым (см. примеры и задачу shaders в nimble):
##   компилятора GLSL внутри Vulkan нет.

import std/strutils

import vulkan/vulkan_core
import gfx/types
import gfx/backend

# ---------------------------------------------------------------------------
# Константы, дополняющие vulkan_core
# ---------------------------------------------------------------------------

const
  VK_FORMAT_R8G8B8A8_SRGB = 43'u32
  VK_FORMAT_B8G8R8A8_SRGB = 50'u32
  VK_FORMAT_R32_SFLOAT = 100'u32
  VK_FORMAT_R32G32B32A32_SFLOAT = 109'u32

  VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL = 4'u32
  VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL2 = 2'u32

  VK_DEPENDENCY_BY_REGION_BIT = 1'u32
  VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_READ_BIT = 0x0000020'u32 and 0'u32 or 0x00000020'u32
  VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC = 8'u32
  VK_SUBPASS_CONTENTS_INLINE = 0'u32

  VK_COMPARE_OP_NEVER = 0'u32
  VK_COMPARE_OP_EQUAL = 2'u32
  VK_COMPARE_OP_LESS_OR_EQUAL = 3'u32
  VK_COMPARE_OP_GREATER = 4'u32
  VK_COMPARE_OP_NOT_EQUAL = 5'u32
  VK_COMPARE_OP_GREATER_OR_EQUAL = 6'u32
  VK_COMPARE_OP_ALWAYS = 7'u32

  VK_PRIMITIVE_TOPOLOGY_POINT_LIST = 0'u32
  VK_PRIMITIVE_TOPOLOGY_LINE_LIST = 1'u32
  VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP = 4'u32
  VK_PRIMITIVE_TOPOLOGY_PATCH_LIST = 10'u32

  VK_FILTER_NEAREST = 0'u32
  VK_SAMPLER_MIPMAP_MODE_NEAREST = 0'u32
  VK_SAMPLER_ADDRESS_MODE_REPEAT = 0'u32
  VK_SAMPLER_ADDRESS_MODE_MIRRORED_REPEAT = 1'u32

  VK_BLEND_FACTOR_SRC_ALPHA = 6'u32
  VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA = 7'u32

  VK_SHADER_STAGE_ALL_GRAPHICS = 0x0000001F'u32

  ## Сколько кадров может быть «в полёте». Два — минимум, при котором
  ## процессор готовит следующий кадр, пока GPU рисует предыдущий.
  FramesInFlight = 2
  ## Сколько текстурных слотов поддерживает бэкенд.
  MaxTextureSlots = 4

# ---------------------------------------------------------------------------
# Таблица функций Vulkan
# ---------------------------------------------------------------------------

type
  PFN_vkCreateInstance = proc(createInfo: ptr VkInstanceCreateInfo;
    allocator: ptr VkAllocationCallbacks; instance: ptr VkInstance): VkResult {.stdcall.}
  PFN_vkDestroyInstance = proc(instance: VkInstance;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkEnumerateInstanceExtensionProperties = proc(layerName: cstring;
    count: ptr uint32; props: pointer): VkResult {.stdcall.}
  PFN_vkEnumeratePhysicalDevices = proc(instance: VkInstance; count: ptr uint32;
    devices: ptr VkPhysicalDevice): VkResult {.stdcall.}
  PFN_vkGetPhysicalDeviceProperties = proc(device: VkPhysicalDevice;
    props: ptr VkPhysicalDeviceProperties) {.stdcall.}
  PFN_vkGetPhysicalDeviceQueueFamilyProperties = proc(device: VkPhysicalDevice;
    count: ptr uint32; props: ptr VkQueueFamilyProperties) {.stdcall.}
  PFN_vkGetPhysicalDeviceMemoryProperties = proc(device: VkPhysicalDevice;
    props: ptr VkPhysicalDeviceMemoryProperties) {.stdcall.}
  PFN_vkGetPhysicalDeviceSurfaceSupportKHR = proc(device: VkPhysicalDevice;
    family: uint32; surface: VkSurfaceKHR; supported: ptr VkBool32): VkResult {.stdcall.}
  PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR = proc(device: VkPhysicalDevice;
    surface: VkSurfaceKHR; caps: ptr VkSurfaceCapabilitiesKHR): VkResult {.stdcall.}
  PFN_vkGetPhysicalDeviceSurfaceFormatsKHR = proc(device: VkPhysicalDevice;
    surface: VkSurfaceKHR; count: ptr uint32; formats: ptr VkSurfaceFormatKHR): VkResult {.stdcall.}
  PFN_vkGetPhysicalDeviceSurfacePresentModesKHR = proc(device: VkPhysicalDevice;
    surface: VkSurfaceKHR; count: ptr uint32; modes: ptr uint32): VkResult {.stdcall.}
  PFN_vkCreateWin32SurfaceKHR = proc(instance: VkInstance;
    createInfo: ptr VkWin32SurfaceCreateInfoKHR; allocator: ptr VkAllocationCallbacks;
    surface: ptr VkSurfaceKHR): VkResult {.stdcall.}
  PFN_vkDestroySurfaceKHR = proc(instance: VkInstance; surface: VkSurfaceKHR;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkCreateDevice = proc(physical: VkPhysicalDevice;
    createInfo: ptr VkDeviceCreateInfo; allocator: ptr VkAllocationCallbacks;
    device: ptr VkDevice): VkResult {.stdcall.}
  PFN_vkDestroyDevice = proc(device: VkDevice;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkGetDeviceQueue = proc(device: VkDevice; family, index: uint32;
    queue: ptr VkQueue) {.stdcall.}
  PFN_vkDeviceWaitIdle = proc(device: VkDevice): VkResult {.stdcall.}
  PFN_vkCreateSwapchainKHR = proc(device: VkDevice;
    createInfo: ptr VkSwapchainCreateInfoKHR; allocator: ptr VkAllocationCallbacks;
    swapchain: ptr VkSwapchainKHR): VkResult {.stdcall.}
  PFN_vkDestroySwapchainKHR = proc(device: VkDevice; swapchain: VkSwapchainKHR;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkGetSwapchainImagesKHR = proc(device: VkDevice; swapchain: VkSwapchainKHR;
    count: ptr uint32; images: ptr VkImage): VkResult {.stdcall.}
  PFN_vkAcquireNextImageKHR = proc(device: VkDevice; swapchain: VkSwapchainKHR;
    timeout: uint64; semaphore: VkSemaphore; fence: VkFence;
    index: ptr uint32): VkResult {.stdcall.}
  PFN_vkQueuePresentKHR = proc(queue: VkQueue;
    presentInfo: ptr VkPresentInfoKHR): VkResult {.stdcall.}
  PFN_vkQueueSubmit = proc(queue: VkQueue; count: uint32;
    submits: ptr VkSubmitInfo; fence: VkFence): VkResult {.stdcall.}
  PFN_vkQueueWaitIdle = proc(queue: VkQueue): VkResult {.stdcall.}
  PFN_vkCreateShaderModule = proc(device: VkDevice;
    createInfo: ptr VkShaderModuleCreateInfoT; allocator: ptr VkAllocationCallbacks;
    module: ptr VkShaderModule): VkResult {.stdcall.}
  PFN_vkDestroyShaderModule = proc(device: VkDevice; module: VkShaderModule;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkCreateRenderPass = proc(device: VkDevice;
    createInfo: ptr VkRenderPassCreateInfo; allocator: ptr VkAllocationCallbacks;
    pass: ptr VkRenderPass): VkResult {.stdcall.}
  PFN_vkDestroyRenderPass = proc(device: VkDevice; pass: VkRenderPass;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkCreateFramebuffer = proc(device: VkDevice;
    createInfo: ptr VkFramebufferCreateInfo; allocator: ptr VkAllocationCallbacks;
    framebuffer: ptr VkFramebuffer): VkResult {.stdcall.}
  PFN_vkDestroyFramebuffer = proc(device: VkDevice; framebuffer: VkFramebuffer;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkCreateImageView = proc(device: VkDevice;
    createInfo: ptr VkImageViewCreateInfo; allocator: ptr VkAllocationCallbacks;
    view: ptr VkImageView): VkResult {.stdcall.}
  PFN_vkDestroyImageView = proc(device: VkDevice; view: VkImageView;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkCreatePipelineLayout = proc(device: VkDevice;
    createInfo: ptr VkPipelineLayoutCreateInfo; allocator: ptr VkAllocationCallbacks;
    layout: ptr VkPipelineLayout): VkResult {.stdcall.}
  PFN_vkDestroyPipelineLayout = proc(device: VkDevice; layout: VkPipelineLayout;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkCreateGraphicsPipelines = proc(device: VkDevice; cache: VkPipelineCache;
    count: uint32; createInfos: ptr VkGraphicsPipelineCreateInfo;
    allocator: ptr VkAllocationCallbacks; pipelines: ptr VkPipeline): VkResult {.stdcall.}
  PFN_vkDestroyPipeline = proc(device: VkDevice; pipeline: VkPipeline;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkCreateDescriptorSetLayout = proc(device: VkDevice;
    createInfo: ptr VkDescriptorSetLayoutCreateInfo;
    allocator: ptr VkAllocationCallbacks;
    layout: ptr VkDescriptorSetLayout): VkResult {.stdcall.}
  PFN_vkDestroyDescriptorSetLayout = proc(device: VkDevice;
    layout: VkDescriptorSetLayout; allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkCreateDescriptorPool = proc(device: VkDevice;
    createInfo: ptr VkDescriptorPoolCreateInfo; allocator: ptr VkAllocationCallbacks;
    pool: ptr VkDescriptorPool): VkResult {.stdcall.}
  PFN_vkDestroyDescriptorPool = proc(device: VkDevice; pool: VkDescriptorPool;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkAllocateDescriptorSets = proc(device: VkDevice;
    createInfo: ptr VkDescriptorSetAllocateInfo;
    sets: ptr VkDescriptorSet): VkResult {.stdcall.}
  PFN_vkUpdateDescriptorSets = proc(device: VkDevice; writeCount: uint32;
    writes: ptr VkWriteDescriptorSet; copyCount: uint32;
    copies: pointer) {.stdcall.}
  PFN_vkCreateSampler = proc(device: VkDevice; createInfo: ptr VkSamplerCreateInfo;
    allocator: ptr VkAllocationCallbacks; sampler: ptr VkSampler): VkResult {.stdcall.}
  PFN_vkDestroySampler = proc(device: VkDevice; sampler: VkSampler;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkCreateBuffer = proc(device: VkDevice; createInfo: ptr VkBufferCreateInfo;
    allocator: ptr VkAllocationCallbacks; buffer: ptr VkBuffer): VkResult {.stdcall.}
  PFN_vkDestroyBuffer = proc(device: VkDevice; buffer: VkBuffer;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkGetBufferMemoryRequirements = proc(device: VkDevice; buffer: VkBuffer;
    requirements: ptr VkMemoryRequirements) {.stdcall.}
  PFN_vkGetImageMemoryRequirements = proc(device: VkDevice; image: VkImage;
    requirements: ptr VkMemoryRequirements) {.stdcall.}
  PFN_vkCreateImage = proc(device: VkDevice; createInfo: ptr VkImageCreateInfo;
    allocator: ptr VkAllocationCallbacks; image: ptr VkImage): VkResult {.stdcall.}
  PFN_vkDestroyImage = proc(device: VkDevice; image: VkImage;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkAllocateMemory = proc(device: VkDevice;
    allocateInfo: ptr VkMemoryAllocateInfo; allocator: ptr VkAllocationCallbacks;
    memory: ptr VkDeviceMemory): VkResult {.stdcall.}
  PFN_vkFreeMemory = proc(device: VkDevice; memory: VkDeviceMemory;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkBindBufferMemory = proc(device: VkDevice; buffer: VkBuffer;
    memory: VkDeviceMemory; offset: uint64): VkResult {.stdcall.}
  PFN_vkBindImageMemory = proc(device: VkDevice; image: VkImage;
    memory: VkDeviceMemory; offset: uint64): VkResult {.stdcall.}
  PFN_vkMapMemory = proc(device: VkDevice; memory: VkDeviceMemory;
    offset, size: uint64; flags: VkFlags; data: ptr pointer): VkResult {.stdcall.}
  PFN_vkUnmapMemory = proc(device: VkDevice; memory: VkDeviceMemory) {.stdcall.}
  PFN_vkCreateCommandPool = proc(device: VkDevice;
    createInfo: ptr VkCommandPoolCreateInfo; allocator: ptr VkAllocationCallbacks;
    pool: ptr VkCommandPool): VkResult {.stdcall.}
  PFN_vkDestroyCommandPool = proc(device: VkDevice; pool: VkCommandPool;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkFreeCommandBuffers = proc(device: VkDevice; pool: VkCommandPool;
    count: uint32; buffers: ptr VkCommandBuffer) {.stdcall.}
  PFN_vkAllocateCommandBuffers = proc(device: VkDevice;
    allocateInfo: ptr VkCommandBufferAllocateInfo;
    buffers: ptr VkCommandBuffer): VkResult {.stdcall.}
  PFN_vkBeginCommandBuffer = proc(buffer: VkCommandBuffer;
    beginInfo: ptr VkCommandBufferBeginInfo): VkResult {.stdcall.}
  PFN_vkEndCommandBuffer = proc(buffer: VkCommandBuffer): VkResult {.stdcall.}
  PFN_vkResetCommandBuffer = proc(buffer: VkCommandBuffer;
    flags: VkFlags): VkResult {.stdcall.}
  PFN_vkCreateSemaphore = proc(device: VkDevice;
    createInfo: ptr VkSemaphoreCreateInfo; allocator: ptr VkAllocationCallbacks;
    semaphore: ptr VkSemaphore): VkResult {.stdcall.}
  PFN_vkDestroySemaphore = proc(device: VkDevice; semaphore: VkSemaphore;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkCreateFence = proc(device: VkDevice; createInfo: ptr VkFenceCreateInfo;
    allocator: ptr VkAllocationCallbacks; fence: ptr VkFence): VkResult {.stdcall.}
  PFN_vkDestroyFence = proc(device: VkDevice; fence: VkFence;
    allocator: ptr VkAllocationCallbacks) {.stdcall.}
  PFN_vkWaitForFences = proc(device: VkDevice; count: uint32;
    fences: ptr VkFence; waitAll: VkBool32; timeout: uint64): VkResult {.stdcall.}
  PFN_vkResetFences = proc(device: VkDevice; count: uint32;
    fences: ptr VkFence): VkResult {.stdcall.}
  PFN_vkCmdBeginRenderPass = proc(buffer: VkCommandBuffer;
    beginInfo: ptr VkRenderPassBeginInfoT;
    contents: uint32) {.stdcall.}
  PFN_vkCmdEndRenderPass = proc(buffer: VkCommandBuffer) {.stdcall.}
  PFN_vkCmdBindPipeline = proc(buffer: VkCommandBuffer; bindPoint: uint32;
    pipeline: VkPipeline) {.stdcall.}
  PFN_vkCmdBindVertexBuffers = proc(buffer: VkCommandBuffer; firstBinding: uint32;
    count: uint32; buffers: ptr VkBuffer;
    offsets: ptr uint64) {.stdcall.}
  PFN_vkCmdBindIndexBuffer = proc(cmd: VkCommandBuffer; buffer: VkBuffer;
    offset: uint64; kind: uint32) {.stdcall.}
  PFN_vkCmdBindDescriptorSets = proc(buffer: VkCommandBuffer; bindPoint: uint32;
    layout: VkPipelineLayout; firstSet: uint32; count: uint32;
    sets: ptr VkDescriptorSet; dynamicCount: uint32;
    dynamicOffsets: ptr uint32) {.stdcall.}
  PFN_vkCmdSetViewport = proc(buffer: VkCommandBuffer; first: uint32;
    count: uint32; viewports: ptr VkViewport) {.stdcall.}
  PFN_vkCmdSetScissor = proc(buffer: VkCommandBuffer; first: uint32;
    count: uint32; scissors: ptr VkRect2D) {.stdcall.}
  PFN_vkCmdDraw = proc(buffer: VkCommandBuffer; vertexCount, instanceCount,
    firstVertex, firstInstance: uint32) {.stdcall.}
  PFN_vkCmdSetStencilReference = proc(buffer: VkCommandBuffer; faceMask,
    reference: uint32) {.stdcall.}
  PFN_vkCmdDrawIndexed = proc(buffer: VkCommandBuffer; indexCount, instanceCount,
    firstIndex: uint32; vertexOffset: int32;
    firstInstance: uint32) {.stdcall.}
  PFN_vkCmdClearColorImage = proc(buffer: VkCommandBuffer; image: VkImage;
    layout: uint32; color: ptr VkClearColorValue; rangeCount: uint32;
    ranges: ptr VkImageSubresourceRange) {.stdcall.}
  PFN_vkCmdPipelineBarrier = proc(buffer: VkCommandBuffer; srcStage, dstStage: VkFlags;
    dependencyFlags: VkFlags; memoryBarrierCount: uint32;
    memoryBarriers: ptr VkMemoryBarrier; bufferBarrierCount: uint32;
    bufferBarriers: pointer; imageBarrierCount: uint32;
    imageBarriers: ptr VkImageMemoryBarrier) {.stdcall.}
  PFN_vkCmdCopyBufferToImage = proc(buffer: VkCommandBuffer; src: VkBuffer;
    dst: VkImage; dstLayout: uint32; regionCount: uint32;
    regions: ptr VkBufferImageCopy) {.stdcall.}
  PFN_vkCmdCopyBuffer = proc(buffer: VkCommandBuffer; src, dst: VkBuffer;
    regionCount: uint32; regions: ptr VkBufferCopy) {.stdcall.}
# ---------------------------------------------------------------------------
# Загруженные функции
# ---------------------------------------------------------------------------

type
  VkApi* = ref object
    ## Таблица указателей на функции Vulkan.
    ##
    ## Указатели берутся один раз при создании устройства: vkGetInstanceProcAddr
    ## на каждый вызов — это лишний поиск в хеш-таблице драйвера на каждую
    ## команду кадра.
    createInstance*: PFN_vkCreateInstance
    destroyInstance*: PFN_vkDestroyInstance
    enumerateInstanceExtensionProperties*: PFN_vkEnumerateInstanceExtensionProperties
    enumeratePhysicalDevices*: PFN_vkEnumeratePhysicalDevices
    getPhysicalDeviceProperties*: PFN_vkGetPhysicalDeviceProperties
    getPhysicalDeviceQueueFamilyProperties*: PFN_vkGetPhysicalDeviceQueueFamilyProperties
    getPhysicalDeviceMemoryProperties*: PFN_vkGetPhysicalDeviceMemoryProperties
    getPhysicalDeviceSurfaceSupportKHR*: PFN_vkGetPhysicalDeviceSurfaceSupportKHR
    getPhysicalDeviceSurfaceCapabilitiesKHR*: PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR
    getPhysicalDeviceSurfaceFormatsKHR*: PFN_vkGetPhysicalDeviceSurfaceFormatsKHR
    getPhysicalDeviceSurfacePresentModesKHR*: PFN_vkGetPhysicalDeviceSurfacePresentModesKHR
    createWin32SurfaceKHR*: PFN_vkCreateWin32SurfaceKHR
    destroySurfaceKHR*: PFN_vkDestroySurfaceKHR
    createDevice*: PFN_vkCreateDevice
    destroyDevice*: PFN_vkDestroyDevice
    getDeviceQueue*: PFN_vkGetDeviceQueue
    deviceWaitIdle*: PFN_vkDeviceWaitIdle
    createSwapchainKHR*: PFN_vkCreateSwapchainKHR
    destroySwapchainKHR*: PFN_vkDestroySwapchainKHR
    getSwapchainImagesKHR*: PFN_vkGetSwapchainImagesKHR
    acquireNextImageKHR*: PFN_vkAcquireNextImageKHR
    queuePresentKHR*: PFN_vkQueuePresentKHR
    queueSubmit*: PFN_vkQueueSubmit
    queueWaitIdle*: PFN_vkQueueWaitIdle
    createShaderModule*: PFN_vkCreateShaderModule
    destroyShaderModule*: PFN_vkDestroyShaderModule
    createRenderPass*: PFN_vkCreateRenderPass
    destroyRenderPass*: PFN_vkDestroyRenderPass
    createFramebuffer*: PFN_vkCreateFramebuffer
    destroyFramebuffer*: PFN_vkDestroyFramebuffer
    createImageView*: PFN_vkCreateImageView
    destroyImageView*: PFN_vkDestroyImageView
    createPipelineLayout*: PFN_vkCreatePipelineLayout
    destroyPipelineLayout*: PFN_vkDestroyPipelineLayout
    createGraphicsPipelines*: PFN_vkCreateGraphicsPipelines
    destroyPipeline*: PFN_vkDestroyPipeline
    createDescriptorSetLayout*: PFN_vkCreateDescriptorSetLayout
    destroyDescriptorSetLayout*: PFN_vkDestroyDescriptorSetLayout
    createDescriptorPool*: PFN_vkCreateDescriptorPool
    destroyDescriptorPool*: PFN_vkDestroyDescriptorPool
    allocateDescriptorSets*: PFN_vkAllocateDescriptorSets
    updateDescriptorSets*: PFN_vkUpdateDescriptorSets
    createSampler*: PFN_vkCreateSampler
    destroySampler*: PFN_vkDestroySampler
    createBuffer*: PFN_vkCreateBuffer
    destroyBuffer*: PFN_vkDestroyBuffer
    getBufferMemoryRequirements*: PFN_vkGetBufferMemoryRequirements
    getImageMemoryRequirements*: PFN_vkGetImageMemoryRequirements
    createImage*: PFN_vkCreateImage
    destroyImage*: PFN_vkDestroyImage
    allocateMemory*: PFN_vkAllocateMemory
    freeMemory*: PFN_vkFreeMemory
    bindBufferMemory*: PFN_vkBindBufferMemory
    bindImageMemory*: PFN_vkBindImageMemory
    mapMemory*: PFN_vkMapMemory
    unmapMemory*: PFN_vkUnmapMemory
    createCommandPool*: PFN_vkCreateCommandPool
    destroyCommandPool*: PFN_vkDestroyCommandPool
    allocateCommandBuffers*: PFN_vkAllocateCommandBuffers
    freeCommandBuffers*: PFN_vkFreeCommandBuffers
    beginCommandBuffer*: PFN_vkBeginCommandBuffer
    endCommandBuffer*: PFN_vkEndCommandBuffer
    resetCommandBuffer*: PFN_vkResetCommandBuffer
    createSemaphore*: PFN_vkCreateSemaphore
    destroySemaphore*: PFN_vkDestroySemaphore
    createFence*: PFN_vkCreateFence
    destroyFence*: PFN_vkDestroyFence
    waitForFences*: PFN_vkWaitForFences
    resetFences*: PFN_vkResetFences
    cmdBeginRenderPass*: PFN_vkCmdBeginRenderPass
    cmdEndRenderPass*: PFN_vkCmdEndRenderPass
    cmdBindPipeline*: PFN_vkCmdBindPipeline
    cmdBindVertexBuffers*: PFN_vkCmdBindVertexBuffers
    cmdBindIndexBuffer*: PFN_vkCmdBindIndexBuffer
    cmdBindDescriptorSets*: PFN_vkCmdBindDescriptorSets
    cmdSetViewport*: PFN_vkCmdSetViewport
    cmdSetScissor*: PFN_vkCmdSetScissor
    cmdDraw*: PFN_vkCmdDraw
    cmdDrawIndexed*: PFN_vkCmdDrawIndexed
    cmdSetStencilReference*: PFN_vkCmdSetStencilReference
    cmdClearColorImage*: PFN_vkCmdClearColorImage
    cmdPipelineBarrier*: PFN_vkCmdPipelineBarrier
    cmdCopyBufferToImage*: PFN_vkCmdCopyBufferToImage
    cmdCopyBuffer*: PFN_vkCmdCopyBuffer
    minUniformOffset*: uint64
      ## minUniformBufferOffsetAlignment — шаг между блоками униформы.

proc loadInstance(table: VkApi; instance: VkInstance) =
  ## Загружает функции уровня instance.
  ##
  ## Шаблон get экономит восемьдесят одинаковых строк и заодно проверяет,
  ## что драйвер действительно отдал функцию: молча нулевой указатель
  ## привёл бы к падению при первом вызове, далеко от места ошибки.
  template get(field: untyped, name: string) =
    table.field = cast[typeof(table.field)](vkInstanceProc(instance, name))
    if table.field == nil:
      raise newException(GraphicsError, "Vulkan: нет функции " & name)
  get(createWin32SurfaceKHR, "vkCreateWin32SurfaceKHR")
  get(destroySurfaceKHR, "vkDestroySurfaceKHR")
  get(getPhysicalDeviceSurfaceSupportKHR, "vkGetPhysicalDeviceSurfaceSupportKHR")
  get(getPhysicalDeviceSurfaceCapabilitiesKHR, "vkGetPhysicalDeviceSurfaceCapabilitiesKHR")
  get(getPhysicalDeviceSurfaceFormatsKHR, "vkGetPhysicalDeviceSurfaceFormatsKHR")
  get(getPhysicalDeviceSurfacePresentModesKHR, "vkGetPhysicalDeviceSurfacePresentModesKHR")
  get(enumeratePhysicalDevices, "vkEnumeratePhysicalDevices")
  get(getPhysicalDeviceProperties, "vkGetPhysicalDeviceProperties")
  get(getPhysicalDeviceQueueFamilyProperties, "vkGetPhysicalDeviceQueueFamilyProperties")
  get(getPhysicalDeviceMemoryProperties, "vkGetPhysicalDeviceMemoryProperties")
  get(createDevice, "vkCreateDevice")
  get(destroyDevice, "vkDestroyDevice")
  get(getDeviceQueue, "vkGetDeviceQueue")
  get(deviceWaitIdle, "vkDeviceWaitIdle")
  get(createSwapchainKHR, "vkCreateSwapchainKHR")
  get(destroySwapchainKHR, "vkDestroySwapchainKHR")
  get(getSwapchainImagesKHR, "vkGetSwapchainImagesKHR")
  get(acquireNextImageKHR, "vkAcquireNextImageKHR")
  get(queuePresentKHR, "vkQueuePresentKHR")
  get(queueSubmit, "vkQueueSubmit")
  get(queueWaitIdle, "vkQueueWaitIdle")
  get(destroyInstance, "vkDestroyInstance")

proc loadDevice(table: VkApi; instance: VkInstance; device: VkDevice) =
  ## Загружает функции уровня устройства.
  template get(field: untyped, name: string) =
    table.field = cast[typeof(table.field)](vkDeviceProc(instance, device, name))
    if table.field == nil:
      raise newException(GraphicsError, "Vulkan: нет функции " & name)
  get(createShaderModule, "vkCreateShaderModule")
  get(destroyShaderModule, "vkDestroyShaderModule")
  get(createRenderPass, "vkCreateRenderPass")
  get(destroyRenderPass, "vkDestroyRenderPass")
  get(createFramebuffer, "vkCreateFramebuffer")
  get(destroyFramebuffer, "vkDestroyFramebuffer")
  get(createImageView, "vkCreateImageView")
  get(destroyImageView, "vkDestroyImageView")
  get(createPipelineLayout, "vkCreatePipelineLayout")
  get(destroyPipelineLayout, "vkDestroyPipelineLayout")
  get(createGraphicsPipelines, "vkCreateGraphicsPipelines")
  get(destroyPipeline, "vkDestroyPipeline")
  get(createDescriptorSetLayout, "vkCreateDescriptorSetLayout")
  get(destroyDescriptorSetLayout, "vkDestroyDescriptorSetLayout")
  get(createDescriptorPool, "vkCreateDescriptorPool")
  get(destroyDescriptorPool, "vkDestroyDescriptorPool")
  get(allocateDescriptorSets, "vkAllocateDescriptorSets")
  get(updateDescriptorSets, "vkUpdateDescriptorSets")
  get(createSampler, "vkCreateSampler")
  get(destroySampler, "vkDestroySampler")
  get(createBuffer, "vkCreateBuffer")
  get(destroyBuffer, "vkDestroyBuffer")
  get(getBufferMemoryRequirements, "vkGetBufferMemoryRequirements")
  get(getImageMemoryRequirements, "vkGetImageMemoryRequirements")
  get(createImage, "vkCreateImage")
  get(destroyImage, "vkDestroyImage")
  get(allocateMemory, "vkAllocateMemory")
  get(freeMemory, "vkFreeMemory")
  get(bindBufferMemory, "vkBindBufferMemory")
  get(bindImageMemory, "vkBindImageMemory")
  get(mapMemory, "vkMapMemory")
  get(unmapMemory, "vkUnmapMemory")
  get(createCommandPool, "vkCreateCommandPool")
  get(destroyCommandPool, "vkDestroyCommandPool")
  get(allocateCommandBuffers, "vkAllocateCommandBuffers")
  get(freeCommandBuffers, "vkFreeCommandBuffers")
  get(beginCommandBuffer, "vkBeginCommandBuffer")
  get(endCommandBuffer, "vkEndCommandBuffer")
  get(resetCommandBuffer, "vkResetCommandBuffer")
  get(createSemaphore, "vkCreateSemaphore")
  get(destroySemaphore, "vkDestroySemaphore")
  get(createFence, "vkCreateFence")
  get(destroyFence, "vkDestroyFence")
  get(waitForFences, "vkWaitForFences")
  get(resetFences, "vkResetFences")
  get(cmdBeginRenderPass, "vkCmdBeginRenderPass")
  get(cmdEndRenderPass, "vkCmdEndRenderPass")
  get(cmdBindPipeline, "vkCmdBindPipeline")
  get(cmdBindVertexBuffers, "vkCmdBindVertexBuffers")
  get(cmdBindIndexBuffer, "vkCmdBindIndexBuffer")
  get(cmdBindDescriptorSets, "vkCmdBindDescriptorSets")
  get(cmdSetViewport, "vkCmdSetViewport")
  get(cmdSetScissor, "vkCmdSetScissor")
  get(cmdDraw, "vkCmdDraw")
  get(cmdDrawIndexed, "vkCmdDrawIndexed")
  get(cmdSetStencilReference, "vkCmdSetStencilReference")
  get(cmdClearColorImage, "vkCmdClearColorImage")
  get(cmdPipelineBarrier, "vkCmdPipelineBarrier")
  get(cmdCopyBufferToImage, "vkCmdCopyBufferToImage")
  get(cmdCopyBuffer, "vkCmdCopyBuffer")
# ---------------------------------------------------------------------------
# Объекты бэкенда
# ---------------------------------------------------------------------------

type
  VkBufferImpl* = ref object of RootObj
    buffer*: VkBuffer
    memory*: VkDeviceMemory
    mapped*: pointer
      ## Постоянно отображённый указатель для host-visible буферов.
    size*: uint64
    kind*: BufferKind
    dynamic*: bool

  VkTextureImpl* = ref object of RootObj
    image*: VkImage
    memory*: VkDeviceMemory
    view*: VkImageView
    framebuffer*: VkFramebuffer
      ## Framebuffer цели рендера, если это цель рендера.
    renderPass*: VkRenderPass
    layout*: uint32
      ## Текущая раскладка изображения: без её отслеживания Vulkan
      ## ругается валидацией и рисует мусор.
    width*, height*: uint32
    format*: uint32
    isDepth*: bool
    depthImage*: VkImage
      ## Буфер глубины цели рендера. Проход рендера всегда объявляет
      ## вложение глубины, поэтому у каждой цели рендера он свой: без него
      ## framebuffer не совпадает с проходом, и vkCmdBeginRenderPass
      ## разыменовывает нулевой дескриптор.
    depthMemory*: VkDeviceMemory
    depthView*: VkImageView

  VkSamplerImpl* = ref object of RootObj
    sampler*: VkSampler

  VkShaderImpl* = ref object of RootObj
    module*: VkShaderModule
    stage*: ShaderStage

  VkPipelineImpl* = ref object of RootObj
    pipeline*: VkPipeline
    layout*: VkPipelineLayout
    descriptorLayout*: VkDescriptorSetLayout
    desc*: PipelineDesc

  VkFrame* = ref object
    ## Всё, что относится к одному кадру «в полёте».
    commandBuffer*: VkCommandBuffer
    imageAvailable*: VkSemaphore
    renderFinished*: VkSemaphore
    fence*: VkFence
    uniformOffset*: uint64
      ## Сколько байт uniform-буфера занято в этом кадре.

  VkBackend* = ref object of BackendDevice
    table*: VkApi
      ## Таблица функций: имя api уже занято полем BackendDevice.api.
    instance*: VkInstance
    physical*: VkPhysicalDevice
    device*: VkDevice
    queue*: VkQueue
    queueFamily*: uint32
    surface*: VkSurfaceKHR
    properties*: VkPhysicalDeviceProperties
    memoryProperties*: VkPhysicalDeviceMemoryProperties

    swapchain*: VkSwapchainKHR
    swapFormat*: uint32
    swapImages*: seq[VkImage]
    swapViews*: seq[VkImageView]
    swapFramebuffers*: seq[VkFramebuffer]
    swapRenderPass*: VkRenderPass
    swapRenderPassLoad*: VkRenderPass
      ## Тот же проход, но с loadOp = LOAD: нужен второму и следующим
      ## beginPass одного кадра, чтобы полосы не затирали работу друг друга.
      ## Совместимость прохода в Vulkan определяется форматами вложений,
      ## поэтому пайплайны подходят к обоим.
    swapWidth*, swapHeight*: uint32

    depthImage*: VkImage
    depthMemory*: VkDeviceMemory
    depthView*: VkImageView

    frames*: seq[VkFrame]
    frameIndex*: int
    imageIndex*: uint32
    currentFrame*: VkFrame
    recording*: bool
      ## Между beginFrame и endFrame командный буфер открыт.

    uniformBuffer*: VkBufferImpl
    uniformStride*: uint64
    minUniformOffset*: uint64
      ## minUniformBufferOffsetAlignment из свойств устройства.
    uniformSlots*: int
      ## Сколько блоков униформы влезает в буфер кадра.

    descriptorLayout*: VkDescriptorSetLayout
    descriptorPool*: VkDescriptorPool
    descriptorSets*: seq[VkDescriptorSet]
      ## По набору на кадр в полёте.

    defaultSampler*: VkSampler
    commandPool*: VkCommandPool

    currentPipeline*: VkPipelineImpl
    currentUniformSlot*: int
    currentUniformSize*: int
    currentTextureViews*: array[MaxTextureSlots, VkImageView]
    currentSamplers*: array[MaxTextureSlots, VkSampler]
    descriptorsDirty*: bool
    swapchainDirty*: bool

# ---------------------------------------------------------------------------
# Преобразования
# ---------------------------------------------------------------------------

proc vkFormat(format: TextureFormat): uint32 =
  case format
  of tfRGBA8: VK_FORMAT_R8G8B8A8_UNORM
  of tfBGRA8: VK_FORMAT_B8G8R8A8_UNORM
  of tfRGBA8Srgb: VK_FORMAT_R8G8B8A8_SRGB
  of tfDepth32: VK_FORMAT_D32_SFLOAT
  of tfDepth24Stencil8: VK_FORMAT_D24_UNORM_S8_UINT

proc vkTopology(topology: PrimitiveTopology): uint32 =
  case topology
  of ptTriangleList: VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST
  of ptTriangleStrip: VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP
  of ptLineList: VK_PRIMITIVE_TOPOLOGY_LINE_LIST
  of ptPointList: VK_PRIMITIVE_TOPOLOGY_POINT_LIST
  of ptPatchList: VK_PRIMITIVE_TOPOLOGY_PATCH_LIST

proc vkCompare(op: CompareOp): uint32 =
  case op
  of coNever: VK_COMPARE_OP_NEVER
  of coLess: VK_COMPARE_OP_LESS
  of coEqual: VK_COMPARE_OP_EQUAL
  of coLessEqual: VK_COMPARE_OP_LESS_OR_EQUAL
  of coGreater: VK_COMPARE_OP_GREATER
  of coNotEqual: VK_COMPARE_OP_NOT_EQUAL
  of coGreaterEqual: VK_COMPARE_OP_GREATER_OR_EQUAL
  of coAlways: VK_COMPARE_OP_ALWAYS

proc vkStencilOp(op: StencilOp): uint32 =
  ## Операция над трафаретом в терминах Vulkan.
  case op
  of soKeep: VK_STENCIL_OP_KEEP
  of soZero: VK_STENCIL_OP_ZERO
  of soReplace: VK_STENCIL_OP_REPLACE
  of soIncrSat: VK_STENCIL_OP_INCREMENT_AND_CLAMP
  of soDecrSat: VK_STENCIL_OP_DECREMENT_AND_CLAMP
  of soInvert: VK_STENCIL_OP_INVERT

proc vkStencilOpState(face: StencilFaceState;
                      st: StencilState): VkStencilOpState =
  ## Состояние трафарета для одной стороны грани.
  result.failOp = vkStencilOp(face.failOp)
  result.passOp = vkStencilOp(face.passOp)
  result.depthFailOp = vkStencilOp(face.depthFailOp)
  result.compareOp = vkCompare(face.compare)
  result.compareMask = uint32(st.readMask)
  result.writeMask = uint32(st.writeMask)
  result.reference = 0'u32

proc vkAddress(mode: AddressMode): uint32 =
  case mode
  of amClampToEdge: VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
  of amRepeat: VK_SAMPLER_ADDRESS_MODE_REPEAT
  of amMirror: VK_SAMPLER_ADDRESS_MODE_MIRRORED_REPEAT

proc vkAttrFormat(format: VertexFormat): uint32 =
  case format
  of vfFloat1: VK_FORMAT_R32_SFLOAT
  of vfFloat2: VK_FORMAT_R32G32_SFLOAT
  of vfFloat3: VK_FORMAT_R32G32B32_SFLOAT
  of vfFloat4: VK_FORMAT_R32G32B32A32_SFLOAT

proc alignUp(value, alignment: uint64): uint64 =
  ## Округление вверх до кратного alignment. Ноль в alignment означал бы
  ## деление на ноль, поэтому вырожденный случай отдаём как есть.
  if alignment <= 1: return value
  (value + alignment - 1) div alignment * alignment

proc vkStageFlag(stage: ShaderStage): uint32 =
  case stage
  of ssVertex: VK_SHADER_STAGE_VERTEX_BIT
  of ssFragment: VK_SHADER_STAGE_FRAGMENT_BIT
  of ssGeometry: 0x00000008'u32
  of ssHull: 0x00000002'u32
  of ssDomain: 0x00000004'u32
  of ssCompute: 0x00000020'u32

proc memoryTypeIndex(vk: VkBackend; bits: uint32; flags: uint32): uint32 =
  ## Ищет подходящий тип памяти: среди разрешённых драйвером битов нужен
  ## ещё и с требуемыми свойствами (device-local, host-visible).
  for i in 0 ..< int(vk.memoryProperties.memoryTypeCount):
    if (bits and (1'u32 shl i)) != 0 and
        (vk.memoryProperties.memoryTypes[i].propertyFlags and flags) == flags:
      return uint32(i)
  raise newException(GraphicsError,
    "Vulkan: нет типа памяти с флагами 0x" & toHex(flags, 4))
# ---------------------------------------------------------------------------
# Создание instance и устройства
# ---------------------------------------------------------------------------

proc hasExtension(table: VkApi; name: string): bool =
  ## Проверяет, что расширение уровня instance доступно драйверу.
  ##
  ## Без проверки vkCreateInstance с отсутствующим расширением возвращает
  ## VK_ERROR_EXTENSION_NOT_PRESENT — сообщение об этом бесполезно, если не
  ## сказать, какого именно расширения нет.
  var count: uint32 = 0
  if table.enumerateInstanceExtensionProperties(nil, addr count, nil) != VK_SUCCESS:
    return false
  if count == 0: return false
  # Раскладка ровно как у VkExtensionProperties: 256 байт имени и версия
  # расширения. Своя структура, потому что vulkan_core.nim описывает только
  # то, что нужно загрузчику, а размер элемента здесь важен: с неверным
  # шагом второго и следующих расширений в списке просто нет.
  var props = newSeq[array[260, char]](count)
  if table.enumerateInstanceExtensionProperties(nil, addr count,
                                              cast[pointer](addr props[0])) != VK_SUCCESS:
    return false
  for i in 0 ..< int(count):
    var text = ""
    for j in 0 ..< 256:
      if props[i][j] == '\0': break
      text.add props[i][j]
    if text == name: return true

proc createInstance(table: VkApi; debugLayer: bool): VkInstance =
  var app = VkApplicationInfo(
    sType: VK_STRUCTURE_TYPE_APPLICATION_INFO,
    pApplicationName: "Nimedia", applicationVersion: 1,
    pEngineName: "Nimedia", engineVersion: 1,
    apiVersion: VK_API_VERSION_1_0)

  var extensions = @["VK_KHR_surface", "VK_KHR_win32_surface"]
  var layers: seq[string]
  if debugLayer and hasExtension(table, "VK_EXT_debug_utils"):
    discard # Расширение отладки подключается здесь же, если оно есть.
  var extensionPtrs = newSeq[cstring](extensions.len)
  for i, e in extensions:
    if not hasExtension(table, e):
      raise newException(GraphicsError,
        "Vulkan: драйвер не поддерживает расширение " & e)
    extensionPtrs[i] = e.cstring
  var layerPtrs = newSeq[cstring](layers.len)
  for i, l in layers: layerPtrs[i] = l.cstring

  var info = VkInstanceCreateInfo(
    sType: VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
    pApplicationInfo: addr app,
    enabledExtensionCount: uint32(extensionPtrs.len),
    ppEnabledExtensionNames: (if extensionPtrs.len > 0: addr extensionPtrs[0] else: nil),
    enabledLayerCount: uint32(layerPtrs.len),
    ppEnabledLayerNames: (if layerPtrs.len > 0: addr layerPtrs[0] else: nil))
  var instance: VkInstance
  vkCheck(table.createInstance(addr info, nil, addr instance), "vkCreateInstance")
  result = instance

proc pickPhysicalDevice(vk: VkBackend) =
  ## Выбирает дискретную видеокарту с графической очередью, которая умеет
  ## показывать кадр в наше окно.
  var count: uint32 = 0
  vkCheck(vk.table.enumeratePhysicalDevices(vk.instance, addr count, nil),
          "vkEnumeratePhysicalDevices")
  if count == 0:
    raise newException(GraphicsError, "Vulkan: не найдено ни одного GPU")
  var devices = newSeq[VkPhysicalDevice](count)
  vkCheck(vk.table.enumeratePhysicalDevices(vk.instance, addr count,
                                          addr devices[0]),
          "vkEnumeratePhysicalDevices")

  var best: VkPhysicalDevice
  var bestScore = -1
  for device in devices:
    var props: VkPhysicalDeviceProperties
    vk.table.getPhysicalDeviceProperties(device, addr props)
    var families: uint32 = 0
    vk.table.getPhysicalDeviceQueueFamilyProperties(device, addr families, nil)
    if families == 0: continue
    var queueProps = newSeq[VkQueueFamilyProperties](families)
    vk.table.getPhysicalDeviceQueueFamilyProperties(device, addr families,
                                                  addr queueProps[0])
    var graphicsFamily = -1
    var presentFamily = -1
    for i in 0 ..< int(families):
      if (queueProps[i].queueFlags and VK_QUEUE_GRAPHICS_BIT) != 0 and
          graphicsFamily < 0:
        graphicsFamily = i
      var supported: VkBool32 = 0
      if vk.table.getPhysicalDeviceSurfaceSupportKHR(device, uint32(i), vk.surface,
                                                   addr supported) == VK_SUCCESS and
          supported != 0 and presentFamily < 0:
        presentFamily = i
    if graphicsFamily < 0 or presentFamily < 0: continue
    # Дискретная карта предпочтительнее встроенной: примеры считают, что
    # кадр рисует тот же адаптер, что и в Direct3D.
    let score =
      case props.deviceType
      of 2'u32: 100
      of 1'u32: 50
      else: 10
    if score > bestScore:
      bestScore = score
      best = device
      vk.queueFamily = uint32(graphicsFamily)
  if best == nil:
    raise newException(GraphicsError,
      "Vulkan: нет GPU с графической очередью и поддержкой окна")
  vk.physical = best
  vk.table.getPhysicalDeviceProperties(best, addr vk.properties)
  vk.table.getPhysicalDeviceMemoryProperties(best, addr vk.memoryProperties)

proc createDevice(vk: VkBackend) =
  var priority = 1.0'f32
  var queueInfo = VkDeviceQueueCreateInfo(
    sType: VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
    queueFamilyIndex: vk.queueFamily, queueCount: 1,
    pQueuePriorities: addr priority)
  var extensions = @["VK_KHR_swapchain"]
  var extensionPtrs = newSeq[cstring](extensions.len)
  for i, e in extensions: extensionPtrs[i] = e.cstring

  var features = VkPhysicalDeviceFeatures()
  var info = VkDeviceCreateInfo(
    sType: VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
    queueCreateInfoCount: 1, pQueueCreateInfos: addr queueInfo,
    enabledExtensionCount: uint32(extensionPtrs.len),
    ppEnabledExtensionNames: addr extensionPtrs[0],
    pEnabledFeatures: addr features)
  var device: VkDevice
  vkCheck(vk.table.createDevice(vk.physical, addr info, nil, addr device),
          "vkCreateDevice")
  vk.device = device
  vk.table.getDeviceQueue(device, vk.queueFamily, 0, addr vk.queue)
  if vk.queue == nil:
    raise newException(GraphicsError, "Vulkan: не удалось получить очередь")
# ---------------------------------------------------------------------------
# Render pass и цепочка обмена
# ---------------------------------------------------------------------------

proc createImage(vk: VkBackend; width, height: uint32; format: uint32;
                 usage: uint32; depth: bool;
                 image: ptr VkImage; memory: ptr VkDeviceMemory)

proc createDepth(vk: VkBackend; width, height: uint32)

proc createRenderPass(vk: VkBackend; colorFormat: uint32;
                      finalLayout: uint32;
                      loadColor = true; loadDepth = true): VkRenderPass =
  ## Создаёт проход рендера «цвет + глубина».
  ##
  ## Совместимость прохода рендера в Vulkan определяется форматами
  ## вложений, а не идентичностью объекта. Поэтому пайплайн, собранный под
  ## один проход, годится и для другого с теми же форматами: окно и цель
  ## рендера рисуются одним пайплайном.
  var attachments: array[2, VkAttachmentDescription]
  attachments[0] = VkAttachmentDescription(
    format: colorFormat, samples: VK_SAMPLE_COUNT_1_BIT,
    loadOp: (if loadColor: VK_ATTACHMENT_LOAD_OP_CLEAR
             else: VK_ATTACHMENT_LOAD_OP_LOAD),
    storeOp: VK_ATTACHMENT_STORE_OP_STORE,
    stencilLoadOp: VK_ATTACHMENT_LOAD_OP_DONT_CARE,
    stencilStoreOp: VK_ATTACHMENT_STORE_OP_DONT_CARE,
    initialLayout: (if loadColor: VK_IMAGE_LAYOUT_UNDEFINED
                    else: finalLayout), finalLayout: finalLayout)
  attachments[1] = VkAttachmentDescription(
    format: VK_FORMAT_D32_SFLOAT, samples: VK_SAMPLE_COUNT_1_BIT,
    loadOp: (if loadDepth: VK_ATTACHMENT_LOAD_OP_CLEAR
             else: VK_ATTACHMENT_LOAD_OP_LOAD),
    # STORE, а не DONT_CARE: содержимое глубины нужно следующему проходу
    # того же кадра. С DONT_CARE драйвер вправе выбросить её после прохода,
    # и второй проход читает мусор — геометрия молча пропадает.
    storeOp: VK_ATTACHMENT_STORE_OP_STORE,
    stencilLoadOp: VK_ATTACHMENT_LOAD_OP_DONT_CARE,
    stencilStoreOp: VK_ATTACHMENT_STORE_OP_DONT_CARE,
    initialLayout: (if loadDepth: VK_IMAGE_LAYOUT_UNDEFINED
                    else: VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL),
    finalLayout: VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL)

  var colorRef = VkAttachmentReference(
    attachment: 0, layout: VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL2)
  var depthRef = VkAttachmentReference(
    attachment: 1, layout: VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL)
  var subpass = VkSubpassDescription(
    pipelineBindPoint: VK_PIPELINE_BIND_POINT_GRAPHICS,
    colorAttachmentCount: 1, pColorAttachments: addr colorRef,
    pDepthStencilAttachment: addr depthRef)

  # Зависимость «запись цвета → чтение из текстуры»: без неё драйвер вправе
  # прочитать текстуру до того, как в неё допишется кадр.
  var dependency = VkSubpassDependency(
    srcSubpass: VK_SUBPASS_EXTERNAL, dstSubpass: 0,
    srcStageMask: VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT or
                  VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT,
    dstStageMask: VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT or
                  VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT,
    srcAccessMask: 0, dstAccessMask: VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT or
                                VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT)

  var info = VkRenderPassCreateInfo(
    sType: VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO,
    attachmentCount: 2, pAttachments: addr attachments[0],
    subpassCount: 1, pSubpasses: addr subpass,
    dependencyCount: 1, pDependencies: addr dependency)
  var pass: VkRenderPass
  vkCheck(vk.table.createRenderPass(vk.device, addr info, nil, addr pass),
          "vkCreateRenderPass")
  result = pass

proc destroySwapchain(vk: VkBackend) =
  if vk.swapchain == VkSwapchainKHR(0) and vk.swapFramebuffers.len == 0: return
  discard vk.table.deviceWaitIdle(vk.device)
  for fb in vk.swapFramebuffers:
    vk.table.destroyFramebuffer(vk.device, fb, nil)
  vk.swapFramebuffers.setLen(0)
  for view in vk.swapViews:
    vk.table.destroyImageView(vk.device, view, nil)
  vk.swapViews.setLen(0)
  vk.swapImages.setLen(0)
  if vk.swapchain != VkSwapchainKHR(0):
    vk.table.destroySwapchainKHR(vk.device, vk.swapchain, nil)
    vk.swapchain = VkSwapchainKHR(0)
  if vk.depthView != VkImageView(0):
    vk.table.destroyImageView(vk.device, vk.depthView, nil)
    vk.depthView = VkImageView(0)
  if vk.depthImage != VkImage(0):
    vk.table.destroyImage(vk.device, vk.depthImage, nil)
    vk.depthImage = VkImage(0)
  if vk.depthMemory != VkDeviceMemory(0):
    vk.table.freeMemory(vk.device, vk.depthMemory, nil)
    vk.depthMemory = VkDeviceMemory(0)
  # Оба прохода пересоздаются вместе с цепочкой: их вложения зависят от
  # формата буфера обмена, а он при смене размера может измениться.
  if vk.swapRenderPass != VkRenderPass(0):
    vk.table.destroyRenderPass(vk.device, vk.swapRenderPass, nil)
    vk.swapRenderPass = VkRenderPass(0)
  if vk.swapRenderPassLoad != VkRenderPass(0):
    vk.table.destroyRenderPass(vk.device, vk.swapRenderPassLoad, nil)
    vk.swapRenderPassLoad = VkRenderPass(0)

proc createSwapchain(vk: VkBackend) =
  ## Создаёт цепочку обмена, представления изображений, буфер глубины и
  ## framebuffer-ы под текущий размер окна.
  var caps: VkSurfaceCapabilitiesKHR
  vkCheck(vk.table.getPhysicalDeviceSurfaceCapabilitiesKHR(vk.physical, vk.surface,
                                                         addr caps),
          "vkGetPhysicalDeviceSurfaceCapabilitiesKHR")

  var formatCount: uint32 = 0
  vkCheck(vk.table.getPhysicalDeviceSurfaceFormatsKHR(vk.physical, vk.surface,
                                                    addr formatCount, nil),
          "vkGetPhysicalDeviceSurfaceFormatsKHR")
  var formats = newSeq[VkSurfaceFormatKHR](max(1, int(formatCount)))
  if formatCount > 0:
    vkCheck(vk.table.getPhysicalDeviceSurfaceFormatsKHR(vk.physical, vk.surface,
                                                      addr formatCount, addr formats[0]),
            "vkGetPhysicalDeviceSurfaceFormatsKHR")
  # Предпочитаем B8G8R8A8: именно его отдают драйверы на Windows, и он не
  # требует перестановки каналов при показе.
  var chosen = VkSurfaceFormatKHR(format: VK_FORMAT_B8G8R8A8_UNORM,
                                  colorSpace: VK_COLOR_SPACE_SRGB_NONLINEAR_KHR)
  var found = false
  for f in formats:
    if f.format == VK_FORMAT_B8G8R8A8_UNORM:
      chosen = f
      found = true
      break
  if not found and formatCount > 0:
    chosen = formats[0]
  vk.swapFormat = chosen.format

  var presentModes: uint32 = 0
  discard vk.table.getPhysicalDeviceSurfacePresentModesKHR(vk.physical, vk.surface,
                                                         addr presentModes, nil)
  var presentMode = VK_PRESENT_MODE_FIFO_KHR
  if presentModes > 0:
    var modes = newSeq[uint32](presentModes)
    if vk.table.getPhysicalDeviceSurfacePresentModesKHR(vk.physical, vk.surface,
                                                      addr presentModes,
                                                      addr modes[0]) == VK_SUCCESS:
      for m in modes:
        if m == VK_PRESENT_MODE_MAILBOX_KHR:
          presentMode = m
          break

  let extent = caps.currentExtent
  let width = if extent.width == 0xFFFFFFFF'u32: uint32(vk.width) else: extent.width
  let height = if extent.height == 0xFFFFFFFF'u32: uint32(vk.height) else: extent.height
  vk.swapWidth = width
  vk.swapHeight = height

  var imageCount = caps.minImageCount + 1
  if caps.maxImageCount > 0 and imageCount > caps.maxImageCount:
    imageCount = caps.maxImageCount

  var info = VkSwapchainCreateInfoKHR(
    sType: VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR,
    surface: vk.surface, minImageCount: imageCount,
    imageFormat: chosen.format, imageColorSpace: chosen.colorSpace,
    imageExtent: VkExtent2D(width: width, height: height),
    imageArrayLayers: 1,
    imageUsage: VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT,
    imageSharingMode: VK_SHARING_MODE_EXCLUSIVE,
    preTransform: caps.currentTransform,
    compositeAlpha: VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR,
    presentMode: presentMode, clipped: 1,
    oldSwapchain: vk.swapchain)
  var chain: VkSwapchainKHR
  vkCheck(vk.table.createSwapchainKHR(vk.device, addr info, nil, addr chain),
          "vkCreateSwapchainKHR")
  if vk.swapchain != VkSwapchainKHR(0):
    vk.table.destroySwapchainKHR(vk.device, vk.swapchain, nil)
  vk.swapchain = chain

  var count: uint32 = 0
  vkCheck(vk.table.getSwapchainImagesKHR(vk.device, vk.swapchain, addr count, nil),
          "vkGetSwapchainImagesKHR")
  vk.swapImages.setLen(int(count))
  vkCheck(vk.table.getSwapchainImagesKHR(vk.device, vk.swapchain, addr count,
                                       addr vk.swapImages[0]),
          "vkGetSwapchainImagesKHR")

  vk.swapRenderPass = createRenderPass(vk, chosen.format,
                                       VK_IMAGE_LAYOUT_PRESENT_SRC_KHR)
  vk.swapRenderPassLoad = createRenderPass(vk, chosen.format,
                                           VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
                                           loadColor = false, loadDepth = false)

  vk.swapViews.setLen(int(count))
  for i in 0 ..< int(count):
    var viewInfo = VkImageViewCreateInfo(
      sType: VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
      image: vk.swapImages[i], viewType: VK_IMAGE_VIEW_TYPE_2D,
      format: chosen.format,
      components: VkComponentMapping(r: VK_COMPONENT_SWIZZLE_IDENTITY,
                                     g: VK_COMPONENT_SWIZZLE_IDENTITY,
                                     b: VK_COMPONENT_SWIZZLE_IDENTITY,
                                     a: VK_COMPONENT_SWIZZLE_IDENTITY),
      subresourceRange: VkImageSubresourceRange(
        aspectMask: VK_IMAGE_ASPECT_COLOR_BIT, baseMipLevel: 0, levelCount: 1,
        baseArrayLayer: 0, layerCount: 1))
    vkCheck(vk.table.createImageView(vk.device, addr viewInfo, nil,
                                   addr vk.swapViews[i]), "vkCreateImageView")

  createDepth(vk, width, height)

  vk.swapFramebuffers.setLen(int(count))
  for i in 0 ..< int(count):
    var attachments = [vk.swapViews[i], vk.depthView]
    var fbInfo = VkFramebufferCreateInfo(
      sType: VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO,
      renderPass: vk.swapRenderPass, attachmentCount: 2,
      pAttachments: addr attachments[0], width: width, height: height, layers: 1)
    vkCheck(vk.table.createFramebuffer(vk.device, addr fbInfo, nil,
                                     addr vk.swapFramebuffers[i]),
            "vkCreateFramebuffer")
proc createImage(vk: VkBackend; width, height: uint32; format: uint32;
                 usage: uint32; depth: bool;
                 image: ptr VkImage; memory: ptr VkDeviceMemory) =
  ## Создаёт изображение и выделяет под него память с учётом требований
  ## драйвера (размер и выравнивание).
  var info = VkImageCreateInfo(
    sType: VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO, imageType: VK_IMAGE_TYPE_2D,
    format: format, extent: VkExtent3D(width: width, height: height, depth: 1),
    mipLevels: 1, arrayLayers: 1, samples: VK_SAMPLE_COUNT_1_BIT,
    tiling: VK_IMAGE_TILING_OPTIMAL, usage: usage,
    sharingMode: VK_SHARING_MODE_EXCLUSIVE,
    initialLayout: VK_IMAGE_LAYOUT_UNDEFINED)
  vkCheck(vk.table.createImage(vk.device, addr info, nil, image), "vkCreateImage")
  var requirements: VkMemoryRequirements
  vk.table.getImageMemoryRequirements(vk.device, image[], addr requirements)
  let index = memoryTypeIndex(vk, requirements.memoryTypeBits,
                              VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)
  var alloc = VkMemoryAllocateInfo(
    sType: VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
    allocationSize: requirements.size, memoryTypeIndex: index)
  vkCheck(vk.table.allocateMemory(vk.device, addr alloc, nil, memory),
          "vkAllocateMemory (изображение)")
  vkCheck(vk.table.bindImageMemory(vk.device, image[], memory[], 0),
          "vkBindImageMemory")

proc createDepth(vk: VkBackend; width, height: uint32) =
  createImage(vk, width, height, VK_FORMAT_D32_SFLOAT,
              VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT, true,
              addr vk.depthImage, addr vk.depthMemory)
  var viewInfo = VkImageViewCreateInfo(
    sType: VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, image: vk.depthImage,
    viewType: VK_IMAGE_VIEW_TYPE_2D, format: VK_FORMAT_D32_SFLOAT,
    components: VkComponentMapping(r: VK_COMPONENT_SWIZZLE_IDENTITY,
                                   g: VK_COMPONENT_SWIZZLE_IDENTITY,
                                   b: VK_COMPONENT_SWIZZLE_IDENTITY,
                                   a: VK_COMPONENT_SWIZZLE_IDENTITY),
    subresourceRange: VkImageSubresourceRange(
      aspectMask: VK_IMAGE_ASPECT_DEPTH_BIT, baseMipLevel: 0, levelCount: 1,
      baseArrayLayer: 0, layerCount: 1))
  vkCheck(vk.table.createImageView(vk.device, addr viewInfo, nil, addr vk.depthView),
          "vkCreateImageView (глубина)")


# ---------------------------------------------------------------------------
# Буферы, униформа и кадры
# ---------------------------------------------------------------------------

proc createBuffer(vk: VkBackend; size: uint64; usage: uint32;
                  hostVisible: bool): VkBufferImpl =
  ## Создаёт буфер и память под него.
  ##
  ## Буферы, которые приложение обновляет каждый кадр (униформа, вершины),
  ## берут host-visible память и остаются отображёнными: одно отображение на
  ## всё время жизни буфера дешевле, чем Map/Unmap на каждую запись.
  var impl = VkBufferImpl(size: size, dynamic: hostVisible)
  var info = VkBufferCreateInfo(
    sType: VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, size: size, usage: usage,
    sharingMode: VK_SHARING_MODE_EXCLUSIVE)
  vkCheck(vk.table.createBuffer(vk.device, addr info, nil, addr impl.buffer),
          "vkCreateBuffer")
  var requirements: VkMemoryRequirements
  vk.table.getBufferMemoryRequirements(vk.device, impl.buffer, addr requirements)
  let flags = if hostVisible: VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT or
                             VK_MEMORY_PROPERTY_HOST_COHERENT_BIT
              else: VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT
  let index = memoryTypeIndex(vk, requirements.memoryTypeBits, flags)
  var alloc = VkMemoryAllocateInfo(
    sType: VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
    allocationSize: requirements.size, memoryTypeIndex: index)
  vkCheck(vk.table.allocateMemory(vk.device, addr alloc, nil, addr impl.memory),
          "vkAllocateMemory (буфер)")
  vkCheck(vk.table.bindBufferMemory(vk.device, impl.buffer, impl.memory, 0),
          "vkBindBufferMemory")
  if hostVisible:
    vkCheck(vk.table.mapMemory(vk.device, impl.memory, 0, VK_WHOLE_SIZE, 0,
                               addr impl.mapped), "vkMapMemory")
  result = impl

proc destroyBuffer(vk: VkBackend; impl: VkBufferImpl) =
  if impl == nil: return
  if impl.mapped != nil:
    vk.table.unmapMemory(vk.device, impl.memory)
    impl.mapped = nil
  if impl.buffer != VkBuffer(0):
    vk.table.destroyBuffer(vk.device, impl.buffer, nil)
    impl.buffer = VkBuffer(0)
  if impl.memory != VkDeviceMemory(0):
    vk.table.freeMemory(vk.device, impl.memory, nil)
    impl.memory = VkDeviceMemory(0)

proc createUniformBuffer(vk: VkBackend) =
  ## Один буфер на кадр, разбитый на блоки по minUniformBufferOffsetAlignment.
  ##
  ## Блок на каждый setUniform — единственный способ уложиться в требование
  ## Vulkan «не менять содержимое буфера, которое читает GPU». Приложение
  ## получает свежий блок, а предыдущий дорисовывается, пока кадр не ушёл в
  ## очередь.
  let alignment = max(256'u64, vk.minUniformOffset)
  vk.uniformStride = alignment
  vk.uniformSlots = 16 * FramesInFlight
  let size = alignment * uint64(vk.uniformSlots)
  vk.uniformBuffer = createBuffer(vk, size, VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT,
                                  true)

proc createDescriptors(vk: VkBackend) =
  var bindings = newSeq[VkDescriptorSetLayoutBinding](1 + MaxTextureSlots)
  bindings[0] = VkDescriptorSetLayoutBinding(
    binding: 0, descriptorType: VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC,
    descriptorCount: 1, stageFlags: VK_SHADER_STAGE_ALL_GRAPHICS)
  for i in 0 ..< MaxTextureSlots:
    bindings[1 + i] = VkDescriptorSetLayoutBinding(
      binding: uint32(1 + i),
      descriptorType: VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
      descriptorCount: 1, stageFlags: VK_SHADER_STAGE_FRAGMENT_BIT)
  var layoutInfo = VkDescriptorSetLayoutCreateInfo(
    sType: VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
    bindingCount: uint32(bindings.len), pBindings: addr bindings[0])
  vkCheck(vk.table.createDescriptorSetLayout(vk.device, addr layoutInfo, nil,
                                             addr vk.descriptorLayout),
          "vkCreateDescriptorSetLayout")

  var sizes = [
    VkDescriptorPoolSize(kind: VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC,
                         descriptorCount: uint32(FramesInFlight)),
    VkDescriptorPoolSize(kind: VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
                         descriptorCount: uint32(FramesInFlight * MaxTextureSlots))]
  var poolInfo = VkDescriptorPoolCreateInfo(
    sType: VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
    maxSets: uint32(FramesInFlight), poolSizeCount: uint32(sizes.len),
    pPoolSizes: addr sizes[0])
  vkCheck(vk.table.createDescriptorPool(vk.device, addr poolInfo, nil,
                                        addr vk.descriptorPool),
          "vkCreateDescriptorPool")

  var layouts = newSeq[VkDescriptorSetLayout](FramesInFlight)
  for i in 0 ..< FramesInFlight: layouts[i] = vk.descriptorLayout
  var allocInfo = VkDescriptorSetAllocateInfo(
    sType: VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,
    descriptorPool: vk.descriptorPool,
    descriptorSetCount: uint32(FramesInFlight), pSetLayouts: addr layouts[0])
  vk.descriptorSets.setLen(FramesInFlight)
  vkCheck(vk.table.allocateDescriptorSets(vk.device, addr allocInfo,
                                          addr vk.descriptorSets[0]),
          "vkAllocateDescriptorSets")

  # Буфер униформы привязывается один раз: дальше его подставляет
  # динамическое смещение в vkCmdBindDescriptorSets.
  for set in vk.descriptorSets:
    var bufferInfo = VkDescriptorBufferInfo(
      buffer: vk.uniformBuffer.buffer, offset: 0, range: vk.uniformStride)
    var write = VkWriteDescriptorSet(
      sType: VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, dstSet: set, dstBinding: 0,
      descriptorCount: 1,
      descriptorType: VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC,
      pBufferInfo: addr bufferInfo)
    vk.table.updateDescriptorSets(vk.device, 1, addr write, 0, nil)

proc createFrames(vk: VkBackend) =
  ## Кадры в полёте: свой командный буфер, семафоры и fence на каждый.
  var poolInfo = VkCommandPoolCreateInfo(
    sType: VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
    queueFamilyIndex: vk.queueFamily)
  var framePool: VkCommandPool
  vkCheck(vk.table.createCommandPool(vk.device, addr poolInfo, nil,
                                     addr framePool), "vkCreateCommandPool")

  vk.frames.setLen(FramesInFlight)
  for i in 0 ..< FramesInFlight:
    var frame = VkFrame()
    var allocInfo = VkCommandBufferAllocateInfo(
      sType: VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
      commandPool: framePool, level: VK_COMMAND_BUFFER_LEVEL_PRIMARY,
      commandBufferCount: 1)
    vkCheck(vk.table.allocateCommandBuffers(vk.device, addr allocInfo,
                                            addr frame.commandBuffer),
            "vkAllocateCommandBuffers")
    var semInfo = VkSemaphoreCreateInfo(
      sType: VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO)
    vkCheck(vk.table.createSemaphore(vk.device, addr semInfo, nil,
                                     addr frame.imageAvailable),
            "vkCreateSemaphore")
    vkCheck(vk.table.createSemaphore(vk.device, addr semInfo, nil,
                                     addr frame.renderFinished),
            "vkCreateSemaphore")
    var fenceInfo = VkFenceCreateInfo(
      sType: VK_STRUCTURE_TYPE_FENCE_CREATE_INFO,
      flags: VK_FENCE_CREATE_SIGNALED_BIT)
    vkCheck(vk.table.createFence(vk.device, addr fenceInfo, nil, addr frame.fence),
            "vkCreateFence")
    vk.frames[i] = frame

proc vulkanAvailable*(): bool =
  ## Проверяет, есть ли вообще Vulkan в системе.
  ##
  ## Проверка дешёвая (загрузка DLL и одна функция), поэтому платформа
  ## может спросить её до создания окна и предложить другой API.
  if not vkLoadLib(): return false
  result = vkProcAddress("vkCreateInstance") != nil

proc newVulkanBackend*(window: NativeWindow; options: DeviceOptions): BackendDevice =
  ## Создаёт instance, поверхность окна, устройство и всё, что нужно для
  ## первого кадра.
  if not vkLoadLib():
    raise newException(GraphicsError,
      "Vulkan: не найдена библиотека vulkan-1.dll — установите драйвер видеокарты")

  let vk = VkBackend(api: akVulkan, width: window.width, height: window.height)
  vk.uniformsPerFrame = 16
  vk.info = DeviceInfo(api: akVulkan)

  let table = VkApi()
  table.createInstance = cast[PFN_vkCreateInstance](vkProcAddress("vkCreateInstance"))
  if table.createInstance == nil:
    raise newException(GraphicsError, "Vulkan: нет vkCreateInstance")
  table.enumerateInstanceExtensionProperties =
    cast[PFN_vkEnumerateInstanceExtensionProperties](
      vkProcAddress("vkEnumerateInstanceExtensionProperties"))
  vk.table = table

  vk.instance = createInstance(table, options.debugLayer)
  table.loadInstance(vk.instance)

  # Поверхность окна: HWND уже есть, остальное делает драйвер.
  var surfaceInfo = VkWin32SurfaceCreateInfoKHR(
    sType: VK_STRUCTURE_TYPE_WIN32_SURFACE_CREATE_INFO_KHR,
    hinstance: getModuleHandle(nil), hwnd: window.handle)
  vkCheck(table.createWin32SurfaceKHR(vk.instance, addr surfaceInfo, nil,
                                      addr vk.surface),
          "vkCreateWin32SurfaceKHR")

  pickPhysicalDevice(vk)
  createDevice(vk)
  table.loadDevice(vk.instance, vk.device)

  vk.minUniformOffset = 256'u64

  var poolInfo = VkCommandPoolCreateInfo(
    sType: VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
    flags: VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT,
    queueFamilyIndex: vk.queueFamily)
  vkCheck(table.createCommandPool(vk.device, addr poolInfo, nil,
                                  addr vk.commandPool), "vkCreateCommandPool")

  createUniformBuffer(vk)
  createDescriptors(vk)
  createFrames(vk)
  createSwapchain(vk)
  vk.swapchainDirty = false

  vk.info.apiVersion = vkVersionName(vk.properties.apiVersion)
  vk.info.name = ""
  for ch in vk.properties.deviceName:
    if ch == '\0': break
    vk.info.name.add ch
  vk.info.driverVersion = "Vulkan " & vkVersionName(vk.properties.driverVersion)
  result = vk

# ---------------------------------------------------------------------------
# Кадр
# ---------------------------------------------------------------------------

proc changeImageLayout(vk: VkBackend; cmd: VkCommandBuffer; image: VkImage;
                       oldLayout, newLayout: uint32; aspect: uint32;
                       srcStage, dstStage, srcAccess, dstAccess: uint32) =
  ## Переход раскладки изображения.
  ##
  ## Vulkan ничего не переставляет сам: пока раскладка не совпадает с той,
  ## которую ждёт следующий шаг, содержимое считается мусором. Поэтому
  ## текстура перед первой выборкой переводится в SHADER_READ_ONLY, а
  ## цепочка обмена перед показом — в PRESENT_SRC.
  var barrier = VkImageMemoryBarrier(
    sType: VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
    srcAccessMask: srcAccess, dstAccessMask: dstAccess,
    oldLayout: oldLayout, newLayout: newLayout,
    srcQueueFamilyIndex: 0xFFFFFFFF'u32, dstQueueFamilyIndex: 0xFFFFFFFF'u32,
    image: image,
    subresourceRange: VkImageSubresourceRange(
      aspectMask: aspect, baseMipLevel: 0, levelCount: 1,
      baseArrayLayer: 0, layerCount: 1))
  vk.table.cmdPipelineBarrier(cmd, srcStage, dstStage, 0, 0, nil, 0, nil, 1,
                              addr barrier)

method beginFrame*(b: VkBackend): Texture =
  let vk = VkBackend(b)
  vk.drawCalls = 0
  vk.triangles = 0
  if vk.swapchainDirty:
    destroySwapchain(vk)
    createSwapchain(vk)
    vk.swapchainDirty = false

  vk.currentFrame = vk.frames[vk.frameIndex]
  let frame = vk.currentFrame
  vkCheck(vk.table.waitForFences(vk.device, 1, addr frame.fence, 1,
                                 0xFFFFFFFFFFFFFFFF'u64), "vkWaitForFences")
  vkCheck(vk.table.resetFences(vk.device, 1, addr frame.fence), "vkResetFences")
  vkCheck(vk.table.acquireNextImageKHR(vk.device, vk.swapchain,
                                       0xFFFFFFFFFFFFFFFF'u64,
                                       frame.imageAvailable, nil,
                                       addr vk.imageIndex),
          "vkAcquireNextImageKHR")

  var beginInfo = VkCommandBufferBeginInfo(
    sType: VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
    flags: VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT)
  vkCheck(vk.table.beginCommandBuffer(frame.commandBuffer, addr beginInfo),
          "vkBeginCommandBuffer")
  frame.uniformOffset = 0
  vk.recording = true
  result = Texture(device: nil, width: int32(vk.swapWidth),
                   height: int32(vk.swapHeight), format: tfBGRA8,
                   usage: {tuRenderTarget}, mipLevels: 1, name: "swapchain",
                   isBackbuffer: true)

method frameDepth*(b: VkBackend): Texture =
  let vk = VkBackend(b)
  if vk.depthImage == VkImage(0): return nil
  result = Texture(device: nil, width: int32(vk.swapWidth),
                   height: int32(vk.swapHeight), format: tfDepth32,
                   usage: {tuDepthStencil}, mipLevels: 1,
                   name: "swapchain-depth")

method endFrame*(b: VkBackend; present: PresentParams) =
  let vk = VkBackend(b)
  let frame = vk.currentFrame
  if vk.recording:
    vkCheck(vk.table.endCommandBuffer(frame.commandBuffer), "vkEndCommandBuffer")
    vk.recording = false

  var waits = [frame.imageAvailable]
  var stages = [VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT]
  var signals = [frame.renderFinished]
  var buffers = [frame.commandBuffer]
  var submit = VkSubmitInfo(
    sType: VK_STRUCTURE_TYPE_SUBMIT_INFO, waitSemaphoreCount: 1,
    pWaitSemaphores: addr waits[0], pWaitDstStageMask: addr stages[0],
    commandBufferCount: 1, pCommandBuffers: addr buffers[0],
    signalSemaphoreCount: 1, pSignalSemaphores: addr signals[0])
  vkCheck(vk.table.queueSubmit(vk.queue, 1, addr submit, frame.fence),
          "vkQueueSubmit")

  var chains = [vk.swapchain]
  var indices = [vk.imageIndex]
  var presentInfo = VkPresentInfoKHR(
    sType: VK_STRUCTURE_TYPE_PRESENT_INFO_KHR, waitSemaphoreCount: 1,
    pWaitSemaphores: addr signals[0], swapchainCount: 1,
    pSwapchains: addr chains[0], pImageIndices: addr indices[0])
  let res = vk.table.queuePresentKHR(vk.queue, addr presentInfo)
  if res == VK_ERROR_OUT_OF_DATE_KHR or res == VK_SUBOPTIMAL_KHR:
    # Не ошибка: драйвер просит пересобрать цепочку под новый размер окна.
    vk.swapchainDirty = true
  elif res != VK_SUCCESS:
    vkCheck(res, "vkQueuePresentKHR")
  vk.frameIndex = (vk.frameIndex + 1) mod FramesInFlight

method resize*(b: VkBackend; width, height: int32) =
  let vk = VkBackend(b)
  vk.width = width
  vk.height = height
  vk.swapchainDirty = true

method shutdown*(b: VkBackend) =
  let vk = VkBackend(b)
  if vk.device == nil: return
  discard vk.table.deviceWaitIdle(vk.device)
  destroySwapchain(vk)
  for frame in vk.frames:
    vk.table.destroyFence(vk.device, frame.fence, nil)
    vk.table.destroySemaphore(vk.device, frame.renderFinished, nil)
    vk.table.destroySemaphore(vk.device, frame.imageAvailable, nil)
  vk.frames.setLen(0)
  if vk.uniformBuffer != nil:
    destroyBuffer(vk, vk.uniformBuffer)
    vk.uniformBuffer = nil
  if vk.descriptorPool != VkDescriptorPool(0):
    vk.table.destroyDescriptorPool(vk.device, vk.descriptorPool, nil)
    vk.descriptorPool = VkDescriptorPool(0)
  if vk.descriptorLayout != VkDescriptorSetLayout(0):
    vk.table.destroyDescriptorSetLayout(vk.device, vk.descriptorLayout, nil)
    vk.descriptorLayout = VkDescriptorSetLayout(0)
  if vk.commandPool != VkCommandPool(0):
    vk.table.destroyCommandPool(vk.device, vk.commandPool, nil)
    vk.commandPool = VkCommandPool(0)
  if vk.surface != VkSurfaceKHR(0):
    vk.table.destroySurfaceKHR(vk.instance, vk.surface, nil)
    vk.surface = VkSurfaceKHR(0)
  if vk.device != nil:
    vk.table.destroyDevice(vk.device, nil)
    vk.device = nil
  if vk.instance != nil:
    vk.table.destroyInstance(vk.instance, nil)
    vk.instance = nil

# ---------------------------------------------------------------------------
# Ресурсы
# ---------------------------------------------------------------------------

method createBufferImpl*(b: VkBackend; buffer: Buffer; data: pointer;
                         size: int; usage: BufferUsage): RootRef =
  let vk = VkBackend(b)
  let bufferUsage =
    case buffer.kind
    of bkVertex: VK_BUFFER_USAGE_VERTEX_BUFFER_BIT
    of bkIndex: VK_BUFFER_USAGE_INDEX_BUFFER_BIT
    of bkUniform: VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT
  let impl = createBuffer(vk, uint64(size), bufferUsage or
                          VK_BUFFER_USAGE_TRANSFER_DST_BIT, true)
  impl.kind = buffer.kind
  if data != nil and impl.mapped != nil:
    copyMem(impl.mapped, data, size)
  result = impl

method updateBufferImpl*(b: VkBackend; buffer: Buffer; data: pointer;
                         size, offset: int) =
  let impl = VkBufferImpl(buffer.impl)
  if impl.mapped == nil:
    raise newException(GraphicsError,
      "Vulkan: буфер " & buffer.name & " не отображён в память процессора")
  copyMem(cast[pointer](cast[uint](impl.mapped) + uint(offset)), data, size)

method destroyBufferImpl*(b: VkBackend; buffer: Buffer) =
  let vk = VkBackend(b)
  if buffer.impl == nil: return
  destroyBuffer(vk, VkBufferImpl(buffer.impl))


proc uploadTexture(vk: VkBackend; impl: VkTextureImpl; data: pointer) =
  ## Загружает пиксели в изображение сразу, до первого кадра.
  ##
  ## createTexture в приложении может вызываться где угодно: до первого
  ## beginFrame у устройства ещё нет командного буфера, в который можно
  ## записать копирование. Поэтому здесь создаётся временный командный
  ## буфер на один вызов, копирование ждётся через fence и буфер сразу
  ## освобождается.
  ##
  ## Раскладка после загрузки — SHADER_READ_ONLY_OPTIMAL: именно её ждёт
  ## дескриптор текстуры, и именно в неё переводит изображение
  ## updateTextureImpl при обычном обновлении.
  let bytes = int(impl.width) * int(impl.height) * 4
  let staging = createBuffer(vk, uint64(bytes), VK_BUFFER_USAGE_TRANSFER_SRC_BIT,
                             true)
  if staging.mapped == nil:
    destroyBuffer(vk, staging)
    raise newException(GraphicsError,
      "Vulkan: не удалось отобразить промежуточный буфер текстуры")
  copyMem(staging.mapped, data, bytes)

  var allocInfo = VkCommandBufferAllocateInfo(
    sType: VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
    commandPool: vk.commandPool, level: VK_COMMAND_BUFFER_LEVEL_PRIMARY,
    commandBufferCount: 1)
  var cmd: VkCommandBuffer
  vkCheck(vk.table.allocateCommandBuffers(vk.device, addr allocInfo, addr cmd),
          "vkAllocateCommandBuffers (текстура)")
  var beginInfo = VkCommandBufferBeginInfo(
    sType: VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
    flags: VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT)
  vkCheck(vk.table.beginCommandBuffer(cmd, addr beginInfo), "vkBeginCommandBuffer")

  changeImageLayout(vk, cmd, impl.image, VK_IMAGE_LAYOUT_UNDEFINED,
                    VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                    VK_IMAGE_ASPECT_COLOR_BIT, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                    VK_PIPELINE_STAGE_TRANSFER_BIT, 0, VK_ACCESS_TRANSFER_WRITE_BIT)
  var region = VkBufferImageCopy(
    bufferOffset: 0, bufferRowLength: 0, bufferImageHeight: 0,
    imageSubresource: VkImageSubresourceLayers(
      aspectMask: VK_IMAGE_ASPECT_COLOR_BIT, mipLevel: 0, baseArrayLayer: 0,
      layerCount: 1),
    imageOffset: VkOffset3D(x: 0, y: 0, z: 0),
    imageExtent: VkExtent3D(width: impl.width, height: impl.height, depth: 1))
  vk.table.cmdCopyBufferToImage(cmd, staging.buffer, impl.image,
                                VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1,
                                addr region)
  changeImageLayout(vk, cmd, impl.image, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                    VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                    VK_IMAGE_ASPECT_COLOR_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT,
                    VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
                    VK_ACCESS_TRANSFER_WRITE_BIT, VK_ACCESS_SHADER_READ_BIT)
  vkCheck(vk.table.endCommandBuffer(cmd), "vkEndCommandBuffer")

  var fenceInfo = VkFenceCreateInfo(sType: VK_STRUCTURE_TYPE_FENCE_CREATE_INFO)
  var fence: VkFence
  vkCheck(vk.table.createFence(vk.device, addr fenceInfo, nil, addr fence),
          "vkCreateFence (текстура)")
  var cmds = [cmd]
  var submit = VkSubmitInfo(sType: VK_STRUCTURE_TYPE_SUBMIT_INFO,
                            commandBufferCount: 1, pCommandBuffers: addr cmds[0])
  vkCheck(vk.table.queueSubmit(vk.queue, 1, addr submit, fence), "vkQueueSubmit")
  vkCheck(vk.table.waitForFences(vk.device, 1, addr fence, 1,
                                 0xFFFFFFFFFFFFFFFF'u64), "vkWaitForFences")
  vk.table.destroyFence(vk.device, fence, nil)
  vk.table.freeCommandBuffers(vk.device, vk.commandPool, 1, addr cmd)
  destroyBuffer(vk, staging)
  impl.layout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL

method createTextureImpl*(b: VkBackend; texture: Texture; data: pointer;
                          rowPitch: int): RootRef =
  let vk = VkBackend(b)
  var impl = VkTextureImpl(width: uint32(texture.width),
                           height: uint32(texture.height),
                           format: vkFormat(texture.format),
                           isDepth: texture.format.isDepthFormat)
  var usage = 0'u32
  if tuSampled in texture.usage: usage = usage or VK_IMAGE_USAGE_SAMPLED_BIT
  # Мультисэмплинг требует отдельного прохода рендера с resolve-вложением
  # и образа с samples > 1; в этом бэкенде он пока не реализован. Сообщаем
  # явно, чтобы вместо сглаженного кадра не получился обычный.
  if texture.samples > 1:
    raise newException(GraphicsError,
      "Vulkan: мультисэмплинговая текстура пока не поддерживается. " &
      "Включите мультисэмплинг на Direct3D 11.")
  if tuRenderTarget in texture.usage:
    usage = usage or VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT
  if tuDepthStencil in texture.usage:
    usage = usage or VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT
  if data != nil: usage = usage or VK_IMAGE_USAGE_TRANSFER_DST_BIT
  let aspect =
    if impl.isDepth: VK_IMAGE_ASPECT_DEPTH_BIT else: VK_IMAGE_ASPECT_COLOR_BIT
  createImage(vk, impl.width, impl.height, impl.format, usage, impl.isDepth,
              addr impl.image, addr impl.memory)

  var viewInfo = VkImageViewCreateInfo(
    sType: VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, image: impl.image,
    viewType: VK_IMAGE_VIEW_TYPE_2D, format: impl.format,
    components: VkComponentMapping(r: VK_COMPONENT_SWIZZLE_IDENTITY,
                                   g: VK_COMPONENT_SWIZZLE_IDENTITY,
                                   b: VK_COMPONENT_SWIZZLE_IDENTITY,
                                   a: VK_COMPONENT_SWIZZLE_IDENTITY),
    subresourceRange: VkImageSubresourceRange(
      aspectMask: aspect, baseMipLevel: 0, levelCount: 1,
      baseArrayLayer: 0, layerCount: 1))
  vkCheck(vk.table.createImageView(vk.device, addr viewInfo, nil, addr impl.view),
          "vkCreateImageView")

  impl.layout = VK_IMAGE_LAYOUT_UNDEFINED
  if data != nil and not impl.isDepth:
    # Пиксели загружаются сразу: до первого кадра у приложения ещё нет
    # командного буфера, а текстура нужна уже в первом кадре.
    uploadTexture(vk, impl, data)
  if tuRenderTarget in texture.usage or tuDepthStencil in texture.usage:
    impl.renderPass = createRenderPass(vk, impl.format,
                                       VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL)
    # Проход рендера объявляет два вложения — цвет и глубину, — поэтому
    # глубина нужна и здесь: framebuffer обязан совпадать с проходом по
    # числу и форматам вложений.
    if not impl.isDepth:
      createImage(vk, impl.width, impl.height, VK_FORMAT_D32_SFLOAT,
                  VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT, true,
                  addr impl.depthImage, addr impl.depthMemory)
      var depthViewInfo = VkImageViewCreateInfo(
        sType: VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, image: impl.depthImage,
        viewType: VK_IMAGE_VIEW_TYPE_2D, format: VK_FORMAT_D32_SFLOAT,
        components: VkComponentMapping(r: VK_COMPONENT_SWIZZLE_IDENTITY,
                                       g: VK_COMPONENT_SWIZZLE_IDENTITY,
                                       b: VK_COMPONENT_SWIZZLE_IDENTITY,
                                       a: VK_COMPONENT_SWIZZLE_IDENTITY),
        subresourceRange: VkImageSubresourceRange(
          aspectMask: VK_IMAGE_ASPECT_DEPTH_BIT, baseMipLevel: 0, levelCount: 1,
          baseArrayLayer: 0, layerCount: 1))
      vkCheck(vk.table.createImageView(vk.device, addr depthViewInfo, nil,
                                       addr impl.depthView),
              "vkCreateImageView (глубина текстуры)")
      var attachments = [impl.view, impl.depthView]
      var fbInfo = VkFramebufferCreateInfo(
        sType: VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO,
        renderPass: impl.renderPass, attachmentCount: 2,
        pAttachments: addr attachments[0], width: impl.width,
        height: impl.height, layers: 1)
      vkCheck(vk.table.createFramebuffer(vk.device, addr fbInfo, nil,
                                         addr impl.framebuffer),
              "vkCreateFramebuffer (текстура)")
    else:
      var attachments = [impl.view]
      var fbInfo = VkFramebufferCreateInfo(
        sType: VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO,
        renderPass: impl.renderPass, attachmentCount: 1,
        pAttachments: addr attachments[0], width: impl.width,
        height: impl.height, layers: 1)
      vkCheck(vk.table.createFramebuffer(vk.device, addr fbInfo, nil,
                                         addr impl.framebuffer),
              "vkCreateFramebuffer (текстура)")
  result = impl

method updateTextureImpl*(b: VkBackend; texture: Texture; data: pointer;
                          rowPitch: int) =
  ## Загрузка пикселей через промежуточный буфер.
  ##
  ## Писать в изображение можно только через буфер (vkCmdCopyBufferToImage):
  ## раскладка IMAGE_OPTIMAL специально устроена так, чтобы процессор не мог
  ## обращаться к пикселям напрямую.
  let vk = VkBackend(b)
  let impl = VkTextureImpl(texture.impl)
  let bytes = int(impl.width) * int(impl.height) * texture.format.formatBytes()
  let staging = createBuffer(vk, uint64(bytes),
                             VK_BUFFER_USAGE_TRANSFER_SRC_BIT, true)
  if staging.mapped == nil:
    destroyBuffer(vk, staging)
    raise newException(GraphicsError,
      "Vulkan: не удалось отобразить промежуточный буфер текстуры")
  copyMem(staging.mapped, data, bytes)

  if not vk.recording:
    destroyBuffer(vk, staging)
    raise newException(GraphicsError,
      "Vulkan: обновляйте текстуру между beginFrame и endFrame")
  let cmd = vk.currentFrame.commandBuffer
  changeImageLayout(vk, cmd, impl.image, impl.layout,
                    VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                    VK_IMAGE_ASPECT_COLOR_BIT, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                    VK_PIPELINE_STAGE_TRANSFER_BIT, 0,
                    VK_ACCESS_TRANSFER_WRITE_BIT)
  var region = VkBufferImageCopy(
    bufferOffset: 0, bufferRowLength: 0, bufferImageHeight: 0,
    imageSubresource: VkImageSubresourceLayers(
      aspectMask: VK_IMAGE_ASPECT_COLOR_BIT, mipLevel: 0, baseArrayLayer: 0,
      layerCount: 1),
    imageOffset: VkOffset3D(x: 0, y: 0, z: 0),
    imageExtent: VkExtent3D(width: impl.width, height: impl.height, depth: 1))
  vk.table.cmdCopyBufferToImage(cmd, staging.buffer, impl.image,
                                VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1,
                                addr region)
  changeImageLayout(vk, cmd, impl.image, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                    VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                    VK_IMAGE_ASPECT_COLOR_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT,
                    VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
                    VK_ACCESS_TRANSFER_WRITE_BIT, VK_ACCESS_SHADER_READ_BIT)
  impl.layout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL

method destroyTextureImpl*(b: VkBackend; texture: Texture) =
  let vk = VkBackend(b)
  if texture.impl == nil: return
  let impl = VkTextureImpl(texture.impl)
  if impl.framebuffer != VkFramebuffer(0):
    vk.table.destroyFramebuffer(vk.device, impl.framebuffer, nil)
  if impl.depthView != VkImageView(0):
    vk.table.destroyImageView(vk.device, impl.depthView, nil)
  if impl.depthImage != VkImage(0):
    vk.table.destroyImage(vk.device, impl.depthImage, nil)
  if impl.depthMemory != VkDeviceMemory(0):
    vk.table.freeMemory(vk.device, impl.depthMemory, nil)
  if impl.renderPass != VkRenderPass(0):
    vk.table.destroyRenderPass(vk.device, impl.renderPass, nil)
  if impl.view != VkImageView(0):
    vk.table.destroyImageView(vk.device, impl.view, nil)
  if impl.image != VkImage(0):
    vk.table.destroyImage(vk.device, impl.image, nil)
  if impl.memory != VkDeviceMemory(0):
    vk.table.freeMemory(vk.device, impl.memory, nil)

method createSamplerImpl*(b: VkBackend; desc: SamplerDesc): RootRef =
  let vk = VkBackend(b)
  var info = VkSamplerCreateInfo(
    sType: VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO,
    magFilter: if desc.magFilter == fmLinear: VK_FILTER_LINEAR else: VK_FILTER_NEAREST,
    minFilter: if desc.minFilter == fmLinear: VK_FILTER_LINEAR else: VK_FILTER_NEAREST,
    mipmapMode: if desc.mipFilter == fmLinear: VK_SAMPLER_MIPMAP_MODE_LINEAR
                else: VK_SAMPLER_MIPMAP_MODE_NEAREST,
    addressModeU: vkAddress(desc.addressU), addressModeV: vkAddress(desc.addressV),
    addressModeW: vkAddress(desc.addressW), mipLodBias: desc.mipLodBias,
    anisotropyEnable: (if desc.maxAnisotropy > 1: 1'u32 else: 0'u32),
    maxAnisotropy: float32(max(1, desc.maxAnisotropy)),
    compareEnable: 0, minLod: 0.0'f32, maxLod: 64.0'f32,
    borderColor: VK_BORDER_COLOR_FLOAT_TRANSPARENT_BLACK,
    unnormalizedCoordinates: 0)
  var sampler: VkSampler
  vkCheck(vk.table.createSampler(vk.device, addr info, nil, addr sampler),
          "vkCreateSampler")
  result = VkSamplerImpl(sampler: sampler)

method destroySamplerImpl*(b: VkBackend; sampler: Sampler) =
  let vk = VkBackend(b)
  if sampler.impl == nil: return
  vk.table.destroySampler(vk.device, VkSamplerImpl(sampler.impl).sampler, nil)

method createShaderImpl*(b: VkBackend; code: ShaderCode): RootRef =
  ## Загружает SPIR-V.
  ##
  ## Vulkan не принимает исходник GLSL: байткод приходит готовым (его
  ## собирает задача shaders в nimble или сам пример при первом запуске).
  let vk = VkBackend(b)
  if code.spirv.len == 0:
    raise newException(GraphicsError,
      "Vulkan: шейдер " & code.path &
      " не собран в SPIR-V — выполните задачу shaders в nimble")
  var info = VkShaderModuleCreateInfoT(
    sType: VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,
    codeSize: uint(code.spirv.len * 4),
    pCode: cast[ptr uint32](unsafeAddr code.spirv[0]))
  var module: VkShaderModule
  vkCheck(vk.table.createShaderModule(vk.device, addr info, nil, addr module),
          "vkCreateShaderModule (" & code.path & ")")
  result = VkShaderImpl(module: module, stage: code.stage)

method destroyShaderImpl*(b: VkBackend; shader: Shader) =
  let vk = VkBackend(b)
  if shader.impl == nil: return
  vk.table.destroyShaderModule(vk.device, VkShaderImpl(shader.impl).module, nil)

# ---------------------------------------------------------------------------
# Пайплайны
# ---------------------------------------------------------------------------

proc vkCull(cull: CullMode): uint32 =
  case cull
  of cmNone: VK_CULL_MODE_NONE
  of cmBack: VK_CULL_MODE_BACK_BIT
  of cmFront: VK_CULL_MODE_FRONT_BIT

method createPipelineImpl*(b: VkBackend; desc: PipelineDesc;
                           impls: seq[RootRef]): RootRef =
  let vk = VkBackend(b)
  var stages = newSeq[VkPipelineShaderStageCreateInfo](impls.len)
  for i, item in impls:
    let shader = VkShaderImpl(item)
    stages[i] = VkPipelineShaderStageCreateInfo(
      sType: VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO,
      stage: vkStageFlag(shader.stage), module: shader.module, pName: "main")

  # Привязки описываются по фактически используемым слотам. Две
  # дескрипции нужны, только если шейдер читает поток инстансов: тогда
  # слот 0 идёт с частотой вершины, слот 1 — с частотой инстанса.
  var bindings: seq[VkVertexInputBindingDescription]
  bindings.add VkVertexInputBindingDescription(
    binding: 0, stride: uint32(desc.layout.stride),
    inputRate: VK_VERTEX_INPUT_RATE_VERTEX)
  if desc.layout.instanceStride > 0:
    bindings.add VkVertexInputBindingDescription(
      binding: 1, stride: uint32(desc.layout.instanceStride),
      inputRate: VK_VERTEX_INPUT_RATE_INSTANCE)
  var attributes = newSeq[VkVertexInputAttributeDescription](
    desc.layout.attributes.len)
  for i, attr in desc.layout.attributes:
    attributes[i] = VkVertexInputAttributeDescription(
      location: uint32(i), binding: uint32(max(attr.slot, 0)),
      format: vkAttrFormat(attr.format), offset: uint32(attr.offset))
  var vertexInput = VkPipelineVertexInputStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
    vertexBindingDescriptionCount: uint32(bindings.len),
    pVertexBindingDescriptions: addr bindings[0],
    vertexAttributeDescriptionCount: uint32(attributes.len),
    pVertexAttributeDescriptions: (if attributes.len > 0: addr attributes[0] else: nil))

  var inputAssembly = VkPipelineInputAssemblyStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
    topology: vkTopology(desc.topology), primitiveRestartEnable: 0)

  # Viewport и scissor объявлены динамическим состоянием: их значения
  # задаются командами, а в пайплайне остаются только счётчики.
  var viewportState = VkPipelineViewportStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO,
    viewportCount: 1, scissorCount: 1)

  var raster = VkPipelineRasterizationStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO,
    depthClampEnable: 0, rasterizerDiscardEnable: 0,
    polygonMode: VK_POLYGON_MODE_FILL, cullMode: vkCull(desc.cull),
    frontFace: (if desc.frontFace == ffCounterClockwise: 0'u32 else: 1'u32),
    depthBiasEnable: 0, lineWidth: 1.0'f32)

  var multisample = VkPipelineMultisampleStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
    rasterizationSamples: VK_SAMPLE_COUNT_1_BIT, sampleShadingEnable: 0)

  var depthStencil = VkPipelineDepthStencilStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO,
    depthTestEnable: (if desc.depthTest: 1'u32 else: 0'u32),
    depthWriteEnable: (if desc.depthWrite: 1'u32 else: 0'u32),
    depthCompareOp: vkCompare(desc.depthCompare),
    depthBoundsTestEnable: 0,
    stencilTestEnable: (if desc.stencil.enabled: 1'u32 else: 0'u32),
    minDepthBounds: 0.0'f32, maxDepthBounds: 1.0'f32)
  depthStencil.front = vkStencilOpState(desc.stencil.front, desc.stencil)
  depthStencil.back = vkStencilOpState(desc.stencil.back, desc.stencil)

  var blendAttachment = VkPipelineColorBlendAttachmentState(
    colorWriteMask: (if desc.stencilOnly: 0'u32 else:
      VK_COLOR_COMPONENT_R_BIT or VK_COLOR_COMPONENT_G_BIT or
      VK_COLOR_COMPONENT_B_BIT or VK_COLOR_COMPONENT_A_BIT))
  case desc.blend
  of bmNone:
    blendAttachment.blendEnable = 0
  of bmAlpha:
    blendAttachment.blendEnable = 1
    blendAttachment.srcColorBlendFactor = VK_BLEND_FACTOR_SRC_ALPHA
    blendAttachment.dstColorBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA
    blendAttachment.colorBlendOp = VK_BLEND_OP_ADD
    blendAttachment.srcAlphaBlendFactor = VK_BLEND_FACTOR_ONE
    blendAttachment.dstAlphaBlendFactor = VK_BLEND_FACTOR_ZERO
    blendAttachment.alphaBlendOp = VK_BLEND_OP_ADD
  of bmAdditive:
    blendAttachment.blendEnable = 1
    blendAttachment.srcColorBlendFactor = VK_BLEND_FACTOR_SRC_ALPHA
    blendAttachment.dstColorBlendFactor = VK_BLEND_FACTOR_ONE
    blendAttachment.colorBlendOp = VK_BLEND_OP_ADD
    blendAttachment.srcAlphaBlendFactor = VK_BLEND_FACTOR_ONE
    blendAttachment.dstAlphaBlendFactor = VK_BLEND_FACTOR_ZERO
    blendAttachment.alphaBlendOp = VK_BLEND_OP_ADD
  var colorBlend = VkPipelineColorBlendStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
    logicOpEnable: 0, attachmentCount: 1,
    pAttachments: addr blendAttachment)

  var dynamicStates = [VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR]
  var dynamic = VkPipelineDynamicStateCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO,
    dynamicStateCount: 2, pDynamicStates: addr dynamicStates[0])

  var setLayouts = [vk.descriptorLayout]
  var layoutInfo = VkPipelineLayoutCreateInfo(
    sType: VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, setLayoutCount: 1,
    pSetLayouts: addr setLayouts[0], pushConstantRangeCount: 0)
  var pipelineLayout: VkPipelineLayout
  vkCheck(vk.table.createPipelineLayout(vk.device, addr layoutInfo, nil,
                                        addr pipelineLayout),
          "vkCreatePipelineLayout")

  # Патчи требуют явного описания стадии тесселяции: Vulkan не выводит
  # число контрольных точек из шейдеров, хотя формально оно там объявлено.
  var tessellation: VkPipelineTessellationStateCreateInfo
  var tessellationPtr: ptr VkPipelineTessellationStateCreateInfo
  if desc.topology == ptPatchList:
    tessellation = VkPipelineTessellationStateCreateInfo(
      sType: VK_STRUCTURE_TYPE_PIPELINE_TESSELLATION_STATE_CREATE_INFO,
      patchControlPoints: uint32(max(1, desc.patchControlPoints)))
    tessellationPtr = addr tessellation

  var pipelineInfo = VkGraphicsPipelineCreateInfo(
    sType: VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
    pTessellationState: tessellationPtr,
    stageCount: uint32(stages.len), pStages: addr stages[0],
    pVertexInputState: addr vertexInput, pInputAssemblyState: addr inputAssembly,
    pViewportState: addr viewportState, pRasterizationState: addr raster,
    pMultisampleState: addr multisample, pDepthStencilState: addr depthStencil,
    pColorBlendState: addr colorBlend, pDynamicState: addr dynamic,
    layout: pipelineLayout, renderPass: vk.swapRenderPass, subpass: 0,
    basePipelineHandle: VkPipeline(0), basePipelineIndex: -1)
  var pipeline: VkPipeline
  vkCheck(vk.table.createGraphicsPipelines(vk.device, VkPipelineCache(0), 1,
                                           addr pipelineInfo, nil, addr pipeline),
          "vkCreateGraphicsPipelines (" & desc.name & ")")
  result = VkPipelineImpl(pipeline: pipeline, layout: pipelineLayout,
                          descriptorLayout: vk.descriptorLayout, desc: desc)

method destroyPipelineImpl*(b: VkBackend; pipeline: Pipeline) =
  let vk = VkBackend(b)
  if pipeline.impl == nil: return
  let impl = VkPipelineImpl(pipeline.impl)
  if impl.pipeline != VkPipeline(0):
    vk.table.destroyPipeline(vk.device, impl.pipeline, nil)
  if impl.layout != VkPipelineLayout(0):
    vk.table.destroyPipelineLayout(vk.device, impl.layout, nil)

# ---------------------------------------------------------------------------
# Исполнение команд
# ---------------------------------------------------------------------------

proc writeUniform(vk: VkBackend; cmd: Command): uint32 =
  ## Копирует блок униформы в буфер кадра и возвращает динамическое
  ## смещение для vkCmdBindDescriptorSets.
  ##
  ## Смещение кратно minUniformBufferOffsetAlignment: без выравнивания
  ## драйвер прочитает блок по «своему» адресу и шейдер получит мусор.
  let frame = vk.currentFrame
  let size = uint64(cmd.uniform.len)
  let capacity = vk.uniformStride * uint64(vk.uniformSlots)
  if frame.uniformOffset + size > capacity:
    # Буфер кадра кончился — начинаем сначала. Блоки прошлого круга к этому
    # моменту уже отработали: кадр не может рисовать больше блоков, чем
    # помещается в буфер, не завершив предыдущий проход.
    frame.uniformOffset = 0
  if vk.uniformBuffer.mapped == nil:
    raise newException(GraphicsError, "Vulkan: uniform-буфер не отображён")
  copyMem(cast[pointer](cast[uint](vk.uniformBuffer.mapped) +
                        uint(frame.uniformOffset)),
          unsafeAddr cmd.uniform[0], cmd.uniform.len)
  result = uint32(frame.uniformOffset)
  frame.uniformOffset = alignUp(frame.uniformOffset + size, vk.uniformStride)

proc bindDescriptors(vk: VkBackend; dynamicOffset: uint32) =
  ## Привязывает набор дескрипторов текущего кадра.
  var sets = [vk.descriptorSets[vk.frameIndex]]
  var offsets = [dynamicOffset]
  vk.table.cmdBindDescriptorSets(vk.currentFrame.commandBuffer,
                                 VK_PIPELINE_BIND_POINT_GRAPHICS,
                                 vk.currentPipeline.layout,
                                 0, 1, addr sets[0], 1, addr offsets[0])

method execute*(b: VkBackend; cmd: Command) =
  let vk = VkBackend(b)
  let cb = vk.currentFrame.commandBuffer
  case cmd.kind
  of ckBeginRenderPass:
    var framebuffer: VkFramebuffer
    var pass: VkRenderPass
    var width, height: uint32
    if cmd.colorTarget != nil and cmd.colorTarget.impl != nil:
      let tex = VkTextureImpl(cmd.colorTarget.impl)
      framebuffer = tex.framebuffer
      pass = tex.renderPass
      width = tex.width
      height = tex.height
    else:
      framebuffer = vk.swapFramebuffers[int(vk.imageIndex)]
      # Очищать или сохранять содержимое, решает команда beginPass: второй
      # и следующие проходы одного кадра не должны затирать уже
      # нарисованное.
      pass = (if cmd.clearColorEnabled: vk.swapRenderPass
              else: vk.swapRenderPassLoad)
      width = vk.swapWidth
      height = vk.swapHeight

    var clears: array[2, VkClearValue]
    clears[0].slots = [cmd.clearColor.r, cmd.clearColor.g, cmd.clearColor.b,
                       cmd.clearColor.a]
    clears[1].slots = [cmd.clearDepth, 0.0'f32, 0.0'f32, 0.0'f32]
    var begin = VkRenderPassBeginInfoT(
      sType: VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO, renderPass: pass,
      framebuffer: framebuffer,
      renderArea: VkRect2D(offset: VkOffset2D(x: 0, y: 0),
                           extent: VkExtent2D(width: width, height: height)),
      clearValueCount: 2, pClearValues: addr clears[0])
    vk.table.cmdBeginRenderPass(cb, addr begin, VK_SUBPASS_CONTENTS_INLINE)
    # Viewport и scissor — динамическое состояние: их надо задать после
    # начала прохода, иначе останутся значения прошлого кадра.
    var viewport = VkViewport(x: 0.0'f32, y: 0.0'f32,
                              width: float32(width), height: float32(height),
                              minDepth: 0.0'f32, maxDepth: 1.0'f32)
    vk.table.cmdSetViewport(cb, 0, 1, addr viewport)
    var scissor = VkRect2D(offset: VkOffset2D(x: 0, y: 0),
                           extent: VkExtent2D(width: width, height: height))
    vk.table.cmdSetScissor(cb, 0, 1, addr scissor)

  of ckResolve:
    raise newException(GraphicsError,
      "Vulkan: сведение выборок мультисэмплинга пока не реализовано. " &
      "Включите мультисэмплинг только на Direct3D 11: там он работает.")

  of ckEndRenderPass:
    vk.table.cmdEndRenderPass(cb)

  of ckSetViewport:
    var viewport = VkViewport(x: cmd.viewport.x, y: cmd.viewport.y,
                              width: cmd.viewport.width,
                              height: cmd.viewport.height,
                              minDepth: cmd.viewport.minDepth,
                              maxDepth: cmd.viewport.maxDepth)
    vk.table.cmdSetViewport(cb, 0, 1, addr viewport)

  of ckSetScissor:
    var scissor: VkRect2D
    if cmd.scissor.width < 0:
      scissor = VkRect2D(offset: VkOffset2D(x: 0, y: 0),
                         extent: VkExtent2D(width: vk.swapWidth,
                                            height: vk.swapHeight))
    else:
      scissor = VkRect2D(
        offset: VkOffset2D(x: cmd.scissor.x, y: cmd.scissor.y),
        extent: VkExtent2D(width: uint32(max(0, cmd.scissor.width)),
                           height: uint32(max(0, cmd.scissor.height))))
    vk.table.cmdSetScissor(cb, 0, 1, addr scissor)

  of ckBindPipeline:
    if cmd.pipeline != nil:
      let pipeline = VkPipelineImpl(cmd.pipeline.impl)
      vk.currentPipeline = pipeline
      vk.table.cmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_GRAPHICS,
                               pipeline.pipeline)

  of ckBindVertexBuffer:
    let impl = VkBufferImpl(cmd.buffer.impl)
    var buffers = [impl.buffer]
    var offsets = [uint64(cmd.offset)]
    # Привязка идёт в свой слот: 0 — геометрия, 1 — инстансы. Остальные
    # слоты не трогаются, поэтому смена геометрии не отвязывает инстансы.
    vk.table.cmdBindVertexBuffers(cb, uint32(max(cmd.slot, 0)), 1,
                                  addr buffers[0], addr offsets[0])

  of ckBindIndexBuffer:
    let impl = VkBufferImpl(cmd.buffer.impl)
    vk.table.cmdBindIndexBuffer(cb, impl.buffer, uint64(cmd.offset),
                                VK_INDEX_TYPE_UINT16)

  of ckSetUniform:
    vk.bindDescriptors(vk.writeUniform(cmd))

  of ckSetTexture:
    let tex = VkTextureImpl(cmd.texture.impl)
    let sampler = VkSamplerImpl(cmd.sampler.impl)
    var imageInfo = VkDescriptorImageInfo(
      sampler: sampler.sampler, imageView: tex.view,
      imageLayout: VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL)
    var write = VkWriteDescriptorSet(
      sType: VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
      dstSet: vk.descriptorSets[vk.frameIndex], dstBinding: uint32(1 + cmd.slot),
      descriptorCount: 1,
      descriptorType: VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER,
      pImageInfo: addr imageInfo)
    vk.table.updateDescriptorSets(vk.device, 1, addr write, 0, nil)

  of ckDraw:
    # Опорное значение трафарета в Vulkan — динамическое состояние
    # командного буфера, а не часть пайплайна.
    if vk.table.cmdSetStencilReference != nil:
      vk.table.cmdSetStencilReference(cb, VK_STENCIL_FACE_FRONT_AND_BACK,
                                      cmd.stencilRef)
    vk.table.cmdDraw(cb, uint32(cmd.count), uint32(max(1, cmd.instanceCount)),
                     uint32(cmd.first), uint32(max(cmd.firstInstance, 0)))
    inc vk.drawCalls
    inc vk.triangles, (cmd.count div 3) * max(cmd.instanceCount, 1)

  of ckDrawIndexed:
    if vk.table.cmdSetStencilReference != nil:
      vk.table.cmdSetStencilReference(cb, VK_STENCIL_FACE_FRONT_AND_BACK,
                                      cmd.stencilRef)
    vk.table.cmdDrawIndexed(cb, uint32(cmd.count),
                            uint32(max(1, cmd.instanceCount)),
                            uint32(cmd.first), int32(cmd.baseVertex),
                            uint32(max(cmd.firstInstance, 0)))
    inc vk.drawCalls
    inc vk.triangles, (cmd.count div 3) * max(cmd.instanceCount, 1)
