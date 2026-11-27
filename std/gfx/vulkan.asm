// Kyogre Standard Library — Layer 0: Vulkan 1.0/1.1 Constants & Structs (64-bit)
// Emits 0 bytes on import. Zero dependencies.
// Verified against Khronos Vulkan 1.0/1.1 C ABI (64-bit LP64 / LLP64).

// ---- API Versions & Results ----
VK_API_VERSION_1_0 = 1 << 22
VK_API_VERSION_1_1 = (1 << 22) | (1 << 12)

VK_SUCCESS        = 0
VK_SUBOPTIMAL_KHR = 1000001003

VK_FALSE = 0
VK_TRUE  = 1

// ---- VkStructureType ----
VK_STYPE_APPLICATION_INFO                  = 0
VK_STYPE_INSTANCE_CREATE_INFO              = 1
VK_STYPE_DEVICE_QUEUE_CREATE_INFO          = 2
VK_STYPE_DEVICE_CREATE_INFO                = 3
VK_STYPE_SUBMIT_INFO                       = 4
VK_STYPE_MEMORY_ALLOCATE_INFO              = 5
VK_STYPE_FENCE_CREATE_INFO                 = 8
VK_STYPE_SEMAPHORE_CREATE_INFO             = 9
VK_STYPE_BUFFER_CREATE_INFO                = 12
VK_STYPE_IMAGE_CREATE_INFO                 = 14
VK_STYPE_IMAGE_VIEW_CREATE_INFO            = 15
VK_STYPE_SHADER_MODULE_CREATE_INFO         = 16
VK_STYPE_PIPELINE_SHADER_STAGE_CI          = 18
VK_STYPE_PIPELINE_VERTEX_INPUT_STATE_CI    = 19
VK_STYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CI  = 20
VK_STYPE_PIPELINE_VIEWPORT_STATE_CI        = 22
VK_STYPE_PIPELINE_RASTERIZATION_STATE_CI   = 23
VK_STYPE_PIPELINE_MULTISAMPLE_STATE_CI     = 24
VK_STYPE_PIPELINE_DEPTH_STENCIL_STATE_CI   = 25
VK_STYPE_PIPELINE_COLOR_BLEND_STATE_CI     = 26
VK_STYPE_GRAPHICS_PIPELINE_CREATE_INFO     = 28
VK_STYPE_PIPELINE_LAYOUT_CREATE_INFO       = 30
VK_STYPE_FRAMEBUFFER_CREATE_INFO           = 37
VK_STYPE_RENDER_PASS_CREATE_INFO           = 38
VK_STYPE_COMMAND_POOL_CREATE_INFO          = 39
VK_STYPE_COMMAND_BUFFER_ALLOCATE_INFO      = 40
VK_STYPE_COMMAND_BUFFER_BEGIN_INFO         = 42
VK_STYPE_RENDER_PASS_BEGIN_INFO            = 43
VK_STYPE_IMAGE_MEMORY_BARRIER              = 45
VK_STYPE_SWAPCHAIN_CREATE_INFO_KHR         = 1000001000
VK_STYPE_PRESENT_INFO_KHR                  = 1000001001
VK_STYPE_WIN32_SURFACE_CREATE_INFO_KHR     = 1000009000

// ---- Formats ----
VK_FORMAT_R8G8B8A8_UNORM   = 37
VK_FORMAT_B8G8R8A8_UNORM   = 44
VK_FORMAT_R32G32B32_SFLOAT = 106
VK_FORMAT_D32_SFLOAT       = 126

// ---- Queue, Memory, Buffer & Image Flags ----
VK_QUEUE_GRAPHICS_BIT = 1

VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT  = 1
VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT  = 2
VK_MEMORY_PROPERTY_HOST_COHERENT_BIT = 4

VK_BUFFER_USAGE_TRANSFER_SRC_BIT  = 0x01
VK_BUFFER_USAGE_TRANSFER_DST_BIT  = 0x02
VK_BUFFER_USAGE_INDEX_BUFFER_BIT  = 0x40
VK_BUFFER_USAGE_VERTEX_BUFFER_BIT = 0x80

VK_SHARING_MODE_EXCLUSIVE = 0
VK_IMAGE_TYPE_2D          = 1
VK_IMAGE_TILING_OPTIMAL   = 0
VK_IMAGE_USAGE_TRANSFER_SRC_BIT             = 0x01
VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT         = 0x10
VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT = 0x20

VK_IMAGE_LAYOUT_UNDEFINED                        = 0
VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL         = 2
VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL = 3
VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL             = 6
VK_IMAGE_LAYOUT_PRESENT_SRC_KHR                  = 1000001002

VK_IMAGE_VIEW_TYPE_2D      = 1
VK_IMAGE_ASPECT_COLOR_BIT  = 1
VK_IMAGE_ASPECT_DEPTH_BIT  = 2
VK_SAMPLE_COUNT_1_BIT      = 1

// ---- Render Pass, Pipeline & Drawing Enums ----
VK_ATTACHMENT_LOAD_OP_CLEAR      = 1
VK_ATTACHMENT_LOAD_OP_DONT_CARE  = 2
VK_ATTACHMENT_STORE_OP_STORE     = 0
VK_ATTACHMENT_STORE_OP_DONT_CARE = 1

VK_PIPELINE_BIND_POINT_GRAPHICS = 0
VK_SUBPASS_CONTENTS_INLINE      = 0
VK_SUBPASS_EXTERNAL             = 0xFFFFFFFF

VK_SHADER_STAGE_VERTEX_BIT   = 0x01
VK_SHADER_STAGE_FRAGMENT_BIT = 0x10

VK_VERTEX_INPUT_RATE_VERTEX        = 0
VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST = 3
VK_POLYGON_MODE_FILL               = 0
VK_CULL_MODE_BACK_BIT              = 2
VK_FRONT_FACE_COUNTER_CLOCKWISE    = 0
VK_FRONT_FACE_CLOCKWISE            = 1
VK_COMPARE_OP_LESS                 = 1
VK_COLOR_COMPONENT_ALL             = 0x0F

VK_INDEX_TYPE_UINT16 = 0

VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT            = 0x0001
VK_PIPELINE_STAGE_EARLY_FRAGMENT_TESTS_BIT   = 0x0100
VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUT_BIT   = 0x0400
VK_PIPELINE_STAGE_TRANSFER_BIT               = 0x1000
VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT         = 0x2000

VK_ACCESS_TRANSFER_READ_BIT            = 0x000800
VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT   = 0x000100
VK_ACCESS_DEPTH_STENCIL_ATT_WRITE_BIT  = 0x000400

VK_COMMAND_POOL_CREATE_RESET_CB_BIT = 2
VK_COMMAND_BUFFER_LEVEL_PRIMARY     = 0
VK_FENCE_CREATE_SIGNALED_BIT        = 1
VK_WHOLE_SIZE                       = 0xFFFFFFFFFFFFFFFF
VK_QUEUE_FAMILY_IGNORED             = 0xFFFFFFFF
VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR   = 1
VK_PRESENT_MODE_FIFO_KHR            = 2
VK_COLOR_SPACE_SRGB_NONLINEAR_KHR   = 0

// ---- Core Vulkan 64-bit Struct Layouts ----

struct VkApplicationInfo
    s_type:              u32
    _pad0:               u32
    p_next:              u64
    p_app_name:          u64
    app_version:         u32
    _pad1:               u32
    p_engine_name:       u64
    engine_version:      u32
    api_version:         u32
end
assert VkApplicationInfo.SIZE == 48

struct VkInstanceCreateInfo
    s_type:           u32
    _pad0:            u32
    p_next:           u64
    flags:            u32
    _pad1:            u32
    p_app_info:       u64
    enabled_layers:   u32
    _pad2:            u32
    pp_layer_names:   u64
    enabled_exts:     u32
    _pad3:            u32
    pp_ext_names:     u64
end
assert VkInstanceCreateInfo.SIZE == 64

struct VkWin32SurfaceCreateInfoKHR
    s_type:    u32
    _pad0:     u32
    p_next:    u64
    flags:     u32
    _pad1:     u32
    hinstance: u64
    hwnd:      u64
end
assert VkWin32SurfaceCreateInfoKHR.SIZE == 40

struct VkQueueFamilyProperties
    queue_flags:  u32
    queue_count:  u32
    ts_valid:     u32
    gran_w:       u32
    gran_h:       u32
    gran_d:       u32
end
assert VkQueueFamilyProperties.SIZE == 24

struct VkDeviceQueueCreateInfo
    s_type:        u32
    _pad0:         u32
    p_next:        u64
    flags:         u32
    queue_family:  u32
    queue_count:   u32
    _pad1:         u32
    p_priorities:  u64
end
assert VkDeviceQueueCreateInfo.SIZE == 40

struct VkDeviceCreateInfo
    s_type:           u32
    _pad0:            u32
    p_next:           u64
    flags:            u32
    queue_ci_count:   u32
    p_queue_cis:      u64
    enabled_layers:   u32
    _pad1:            u32
    pp_layer_names:   u64
    enabled_exts:     u32
    _pad2:            u32
    pp_ext_names:     u64
    p_features:       u64
end
assert VkDeviceCreateInfo.SIZE == 72

struct VkSwapchainCreateInfoKHR
    s_type:             u32
    _pad0:              u32
    p_next:             u64
    flags:              u32
    _pad1:              u32
    surface:            u64
    min_image_count:    u32
    image_format:       u32
    image_color_space:  u32
    extent_w:           u32
    extent_h:           u32
    image_array_layers: u32
    image_usage:        u32
    image_sharing_mode: u32
    queue_fam_count:    u32
    _pad2:              u32
    p_queue_fams:       u64
    pre_transform:      u32
    composite_alpha:    u32
    present_mode:       u32
    clipped:            u32
    old_swapchain:      u64
end
assert VkSwapchainCreateInfoKHR.SIZE == 104

struct VkImageCreateInfo
    s_type:          u32
    _pad0:           u32
    p_next:          u64
    flags:           u32
    image_type:      u32
    format:          u32
    extent_w:        u32
    extent_h:        u32
    extent_d:        u32
    mip_levels:      u32
    array_layers:    u32
    samples:         u32
    tiling:          u32
    usage:           u32
    sharing_mode:    u32
    queue_fam_count: u32
    _pad1:           u32
    p_queue_fams:    u64
    initial_layout:  u32
    _pad2:           u32
end
assert VkImageCreateInfo.SIZE == 88

struct VkImageViewCreateInfo
    s_type:        u32
    _pad0:         u32
    p_next:        u64
    flags:         u32
    _pad1:         u32
    image:         u64
    view_type:     u32
    format:        u32
    comp_r:        u32
    comp_g:        u32
    comp_b:        u32
    comp_a:        u32
    aspect_mask:   u32
    base_mip:      u32
    level_count:   u32
    base_layer:    u32
    layer_count:   u32
    _pad2:         u32
end
assert VkImageViewCreateInfo.SIZE == 80

struct VkBufferCreateInfo
    s_type:          u32
    _pad0:           u32
    p_next:          u64
    flags:           u32
    _pad1:           u32
    size:            u64
    usage:           u32
    sharing_mode:    u32
    queue_fam_count: u32
    _pad2:           u32
    p_queue_fams:    u64
end
assert VkBufferCreateInfo.SIZE == 56

struct VkMemoryRequirements
    size:          u64
    alignment:     u64
    mem_type_bits: u32
    _pad0:         u32
end
assert VkMemoryRequirements.SIZE == 24

struct VkMemoryAllocateInfo
    s_type:         u32
    _pad0:          u32
    p_next:         u64
    alloc_size:     u64
    mem_type_index: u32
    _pad1:          u32
end
assert VkMemoryAllocateInfo.SIZE == 32

struct VkShaderModuleCreateInfo
    s_type:    u32
    _pad0:     u32
    p_next:    u64
    flags:     u32
    _pad1:     u32
    code_size: u64
    p_code:    u64
end
assert VkShaderModuleCreateInfo.SIZE == 40

struct VkAttachmentDescription
    flags:            u32
    format:           u32
    samples:          u32
    load_op:          u32
    store_op:         u32
    stencil_load_op:  u32
    stencil_store_op: u32
    initial_layout:   u32
    final_layout:     u32
end
assert VkAttachmentDescription.SIZE == 36

struct VkAttachmentReference
    attachment: u32
    layout:     u32
end
assert VkAttachmentReference.SIZE == 8

struct VkSubpassDescription
    flags:              u32
    bind_point:         u32
    input_count:        u32
    _pad0:              u32
    p_input_atts:       u64
    color_count:        u32
    _pad1:              u32
    p_color_atts:       u64
    p_resolve_atts:     u64
    p_depth_att:        u64
    preserve_count:     u32
    _pad2:              u32
    p_preserve_atts:    u64
end
assert VkSubpassDescription.SIZE == 72

struct VkSubpassDependency
    src_subpass:      u32
    dst_subpass:      u32
    src_stage_mask:   u32
    dst_stage_mask:   u32
    src_access_mask:  u32
    dst_access_mask:  u32
    dependency_flags: u32
end
assert VkSubpassDependency.SIZE == 28

struct VkRenderPassCreateInfo
    s_type:           u32
    _pad0:            u32
    p_next:           u64
    flags:            u32
    attachment_count: u32
    p_attachments:    u64
    subpass_count:    u32
    _pad1:            u32
    p_subpasses:      u64
    dep_count:        u32
    _pad2:            u32
    p_deps:           u64
end
assert VkRenderPassCreateInfo.SIZE == 64

struct VkFramebufferCreateInfo
    s_type:           u32
    _pad0:            u32
    p_next:           u64
    flags:            u32
    _pad1:            u32
    render_pass:      u64
    attachment_count: u32
    _pad2:            u32
    p_attachments:    u64
    width:            u32
    height:           u32
    layers:           u32
    _pad3:            u32
end
assert VkFramebufferCreateInfo.SIZE == 64

struct VkPushConstantRange
    stage_flags: u32
    offset:      u32
    size:        u32
end
assert VkPushConstantRange.SIZE == 12

struct VkPipelineLayoutCreateInfo
    s_type:           u32
    _pad0:            u32
    p_next:           u64
    flags:            u32
    set_layout_count: u32
    p_set_layouts:    u64
    push_const_count: u32
    _pad1:            u32
    p_push_consts:    u64
end
assert VkPipelineLayoutCreateInfo.SIZE == 48

struct VkPipelineShaderStageCI
    s_type:     u32
    _pad0:      u32
    p_next:     u64
    flags:      u32
    stage:      u32
    module:     u64
    p_name:     u64
    p_spec:     u64
end
assert VkPipelineShaderStageCI.SIZE == 48

struct VkVertexInputBindingDesc
    binding:    u32
    stride:     u32
    input_rate: u32
end
assert VkVertexInputBindingDesc.SIZE == 12

struct VkVertexInputAttrDesc
    location: u32
    binding:  u32
    format:   u32
    offset:   u32
end
assert VkVertexInputAttrDesc.SIZE == 16

struct VkPipelineVertexInputCI
    s_type:        u32
    _pad0:         u32
    p_next:        u64
    flags:         u32
    binding_count: u32
    p_bindings:    u64
    attr_count:    u32
    _pad1:         u32
    p_attrs:       u64
end
assert VkPipelineVertexInputCI.SIZE == 48

struct VkPipelineInputAssemblyCI
    s_type:            u32
    _pad0:             u32
    p_next:            u64
    flags:             u32
    topology:          u32
    primitive_restart: u32
    _pad1:             u32
end
assert VkPipelineInputAssemblyCI.SIZE == 32

struct VkViewport
    x:         f32
    y:         f32
    width:     f32
    height:    f32
    min_depth: f32
    max_depth: f32
end
assert VkViewport.SIZE == 24

struct VkRect2D
    x: i32
    y: i32
    w: u32
    h: u32
end
assert VkRect2D.SIZE == 16

struct VkPipelineViewportCI
    s_type:         u32
    _pad0:          u32
    p_next:         u64
    flags:          u32
    viewport_count: u32
    p_viewports:    u64
    scissor_count:  u32
    _pad1:          u32
    p_scissors:     u64
end
assert VkPipelineViewportCI.SIZE == 48

struct VkPipelineRasterizationCI
    s_type:             u32
    _pad0:              u32
    p_next:             u64
    flags:              u32
    depth_clamp:        u32
    raster_discard:     u32
    polygon_mode:       u32
    cull_mode:          u32
    front_face:         u32
    depth_bias_enable:  u32
    depth_bias_const:   f32
    depth_bias_clamp:   f32
    depth_bias_slope:   f32
    line_width:         f32
    _pad1:              u32
end
assert VkPipelineRasterizationCI.SIZE == 64

struct VkPipelineMultisampleCI
    s_type:           u32
    _pad0:            u32
    p_next:           u64
    flags:            u32
    raster_samples:   u32
    sample_shading:   u32
    min_sample_shade: f32
    p_sample_mask:    u64
    alpha_to_cov:     u32
    alpha_to_one:     u32
end
assert VkPipelineMultisampleCI.SIZE == 48

struct VkPipelineDepthStencilCI
    s_type:          u32
    _pad0:           u32
    p_next:          u64
    flags:           u32
    depth_test:      u32
    depth_write:     u32
    depth_comp_op:   u32
    depth_bounds:    u32
    stencil_test:    u32
    front_0:         u64
    front_1:         u64
    front_2:         u64
    front_3:         u32
    back_0:          u32
    back_1:          u64
    back_2:          u64
    back_3:          u64
    min_depth_b:     f32
    max_depth_b:     f32
end
assert VkPipelineDepthStencilCI.SIZE == 104

struct VkPipelineColorBlendAtt
    blend_enable:  u32
    src_col:       u32
    dst_col:       u32
    col_op:        u32
    src_alp:       u32
    dst_alp:       u32
    alp_op:        u32
    color_wmask:   u32
end
assert VkPipelineColorBlendAtt.SIZE == 32

struct VkPipelineColorBlendCI
    s_type:          u32
    _pad0:           u32
    p_next:          u64
    flags:           u32
    logic_op_enable: u32
    logic_op:        u32
    att_count:       u32
    p_atts:          u64
    blend_c0:        f32
    blend_c1:        f32
    blend_c2:        f32
    blend_c3:        f32
end
assert VkPipelineColorBlendCI.SIZE == 56

struct VkGraphicsPipelineCI
    s_type:             u32
    _pad0:              u32
    p_next:             u64
    flags:              u32
    stage_count:        u32
    p_stages:           u64
    p_vertex_input:     u64
    p_input_assembly:   u64
    p_tessellation:     u64
    p_viewport_state:   u64
    p_raster_state:     u64
    p_msaa_state:       u64
    p_depth_state:      u64
    p_blend_state:      u64
    p_dynamic_state:    u64
    layout:             u64
    render_pass:        u64
    subpass:            u32
    _pad1:              u32
    base_pipeline:      u64
    base_pipeline_idx:  i32
    _pad2:              u32
end
assert VkGraphicsPipelineCI.SIZE == 144

struct VkCommandPoolCreateInfo
    s_type:       u32
    _pad0:        u32
    p_next:       u64
    flags:        u32
    queue_family: u32
end
assert VkCommandPoolCreateInfo.SIZE == 24

struct VkCommandBufferAllocateInfo
    s_type:       u32
    _pad0:        u32
    p_next:       u64
    command_pool: u64
    level:        u32
    count:        u32
end
assert VkCommandBufferAllocateInfo.SIZE == 32

struct VkCommandBufferBeginInfo
    s_type:   u32
    _pad0:    u32
    p_next:   u64
    flags:    u32
    _pad1:    u32
    p_inher:  u64
end
assert VkCommandBufferBeginInfo.SIZE == 32

struct VkRenderPassBeginInfo
    s_type:       u32
    _pad0:        u32
    p_next:       u64
    render_pass:  u64
    framebuffer:  u64
    area_x:       i32
    area_y:       i32
    area_w:       u32
    area_h:       u32
    clear_count:  u32
    _pad1:        u32
    p_clears:     u64
end
assert VkRenderPassBeginInfo.SIZE == 64

struct VkSubmitInfo
    s_type:           u32
    _pad0:            u32
    p_next:           u64
    wait_sem_count:   u32
    _pad1:            u32
    p_wait_sems:      u64
    p_wait_stages:    u64
    cmd_buf_count:    u32
    _pad2:            u32
    p_cmd_bufs:       u64
    sig_sem_count:    u32
    _pad3:            u32
    p_sig_sems:       u64
end
assert VkSubmitInfo.SIZE == 72

struct VkPresentInfoKHR
    s_type:           u32
    _pad0:            u32
    p_next:           u64
    wait_sem_count:   u32
    _pad1:            u32
    p_wait_sems:      u64
    swapchain_count:  u32
    _pad2:            u32
    p_swapchains:     u64
    p_image_indices:  u64
    p_results:        u64
end
assert VkPresentInfoKHR.SIZE == 64

struct VkImageMemoryBarrier
    s_type:          u32
    _pad0:           u32
    p_next:          u64
    src_access:      u32
    dst_access:      u32
    old_layout:      u32
    new_layout:      u32
    src_queue_fam:   u32
    dst_queue_fam:   u32
    image:           u64
    aspect_mask:     u32
    base_mip:        u32
    level_count:     u32
    base_layer:      u32
    layer_count:     u32
    _pad1:           u32
end
assert VkImageMemoryBarrier.SIZE == 72

struct VkBufferImageCopy
    buf_offset:     u64
    buf_row_len:    u32
    buf_img_h:      u32
    aspect_mask:    u32
    mip_level:      u32
    base_layer:     u32
    layer_count:    u32
    img_off_x:      i32
    img_off_y:      i32
    img_off_z:      i32
    img_ext_w:      u32
    img_ext_h:      u32
    img_ext_d:      u32
end
assert VkBufferImageCopy.SIZE == 56
