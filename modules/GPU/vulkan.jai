// Vulkan backend. Same API surface as metal.jai; the design
// follows No Graphics API: one queue, buffer device address
// root pointers, descriptor heaps, shader objects, dynamic
// rendering, unified image layouts, timeline semaphores.
//
// Requires Vulkan 1.4 plus EXT_descriptor_heap,
// EXT_shader_object, KHR_unified_image_layouts,
// KHR_shader_untyped_pointers and KHR_device_address_commands.
// All of them are required, no fallback paths: this backend
// targets latest hardware only.

VALIDATION :: true;

gpu_init :: () -> bool {
    vk_load_global_functions(xx vkGetInstanceProcAddr_foreign);

    loader_version: u32;
    result := check_vk(vkEnumerateInstanceVersion(*loader_version));
    if result return false;
    if loader_version < VK_API_VERSION_1_4 {
        log_error("Vulkan 1.4 or newer is required, loader reports %.%.%", VK_VERSION_MAJOR(loader_version), VK_VERSION_MINOR(loader_version), VK_VERSION_PATCH(loader_version));
        return false;
    }

    result, instance = make_instance();
    if result return false;
    vk_load_instance_functions(instance);

    device_extensions: [..] *u8;
    device_extensions.allocator = temp;
    array_add(*device_extensions, ..DEVICE_EXTENSIONS);
    array_add(*device_extensions, VK_KHR_SWAPCHAIN_EXTENSION_NAME);

    physical_device, queue_index = choose_physical_device(instance, device_extensions);
    if !physical_device {
        log_error("Vulkan failed to find physical device");
        return false;
    }

    if surface_maintenance {
        result, available_extensions := vkEnumerateDeviceExtensionProperties(physical_device, null,, temp);
        if !result && has_extension(available_extensions, VK_KHR_SWAPCHAIN_MAINTENANCE_1_EXTENSION_NAME) {
            array_add(*device_extensions, VK_KHR_SWAPCHAIN_MAINTENANCE_1_EXTENSION_NAME);
            swapchain_maintenance = true;
        }
    }

    result, device = make_device(device_extensions);
    if result return false;
    vk_load_device_functions(device);

    vkGetPhysicalDeviceMemoryProperties(physical_device, *memory_properties);
    vkGetDeviceQueue(device, queue_index, 0, *queue);

    // Descriptor heap properties drive descriptor sizes and
    // alignments in the heap functions.
    physical_device_properties: VkPhysicalDeviceProperties2;
    physical_device_properties.pNext = *descriptor_heap_properties;
    vkGetPhysicalDeviceProperties2(physical_device, *physical_device_properties);


    // One mapping for resource descriptors (binding 0), one for
    // samplers (binding 1). The shader compiler emits heap
    // accesses against these bindings; the index in the heap is
    // the descriptor index.
    resource_heap_mapping = .{
        descriptorSet = 0,
        firstBinding = 0,
        bindingCount = 1,
        resourceMask = .SAMPLED_IMAGE | .READ_WRITE_IMAGE,
        source = .HEAP_WITH_CONSTANT_OFFSET,
    };
    resource_heap_mapping.sourceData.constantOffset = .{
        heapOffset = 0,
        heapArrayStride = xx descriptor_heap_properties.imageDescriptorSize,
    };

    sampler_heap_mapping = .{
        descriptorSet = 0,
        firstBinding = 1,
        bindingCount = 1,
        resourceMask = .SAMPLER,
        source = .HEAP_WITH_CONSTANT_OFFSET,
    };
    sampler_heap_mapping.sourceData.constantOffset = .{
        heapOffset = 0,
        heapArrayStride = xx descriptor_heap_properties.samplerDescriptorSize,
    };


    context.gpu_allocator = .{proc = vulkan_allocator_proc, data = null};
    return true;
}

gpu_deinit :: () {
    if device vkDeviceWaitIdle(device);
    if device vkDestroyDevice(device, vka);
    if instance vkDestroyInstance(instance, vka);
    device = null;
    instance = null;
}

GPU_Allocation :: struct {
    cpu:          *void;
    gpu:          GPU_Pointer;
    size:         u64;
    buffer:       VkBuffer;
    offset:       u64;
    is_root:      bool;
    host_visible: bool;
    memory:       VkDeviceMemory;
}

Texture :: struct {
    format:      Format;
    width:       u32;
    height:      u32;
    depth:       u32;
    #overlay (width) extent: u32x3;

    mip_levels:  u32;
    layer_count: u32;
    type:        Texture_Type;
    usage:       Texture_Usage;
    image:       VkImage;
    view:        VkImageView; // Full view, all mips and layers
}

Texture_Heap :: struct {
    size:           u64;
    current_offset: u64;
    memory:         VkDeviceMemory;
    host_visible:   bool;
}

Texture_Descriptor_Heap :: struct {
    allocation:            GPU_Allocation;
    capacity:              u64; // In descriptors
    reserved_range_offset: u64;
    reserved_range_size:   u64;
}

Sampler_Descriptor_Heap :: struct {
    allocation:            GPU_Allocation;
    capacity:              u64; // In descriptors
    reserved_range_offset: u64;
    reserved_range_size:   u64;
}

Timeline_Semaphore :: struct {
    semaphore: VkSemaphore;
}

Command_Pool :: struct {
    pool:           VkCommandPool;
    command_buffer: Command_Buffer;
}

Command_Buffer :: struct {
    handle:      VkCommandBuffer;
    pool:        VkCommandPool;
    current_pso: *PSO;
    in_render_pass: bool;

    // Set by acquire: this buffer owes the present transition.
    // end_commands records it into epilogue, allocated from the
    // same pool and submitted after the caller's buffers.
    // Cleared by submit_and_present.
    swapchain:    *Swapchain;
    epilogue:     VkCommandBuffer;
    has_epilogue: bool;
}

Render_View :: struct {
    view:   VkImageView;
    extent: u32x2;
}

MAX_SWAPCHAIN_IMAGES :: 8;

// Fat struct, like Window: the caller owns it, copies are
// snapshots. acquire/submit_and_present take a pointer because
// frame_index advances and recreate rebuilds the images. Fixed
// arrays, no heap allocation; image_count of them are live.
Swapchain :: struct {
    window:  Window;
    surface: VkSurfaceKHR;
    vk:      VkSwapchainKHR;
    format:  Format;
    extent:  VkExtent2D;
    image_count: u32;
    images:  [MAX_SWAPCHAIN_IMAGES] VkImage;
    views:   [MAX_SWAPCHAIN_IMAGES] VkImageView;

    // One slot per swapchain image. Acquire semaphores rotate by
    // frame; present semaphores and fences are per image, which
    // swapchain maintenance requires.
    acquire_semaphores: [MAX_SWAPCHAIN_IMAGES] VkSemaphore;
    present_semaphores: [MAX_SWAPCHAIN_IMAGES] VkSemaphore;
    present_fences:     [MAX_SWAPCHAIN_IMAGES] VkFence;
    frame_index:        u64;

    // The command buffer acquire paired with this swapchain,
    // and the image it acquired. submit_and_present requires
    // that buffer in its list.
    transition_commands: *Command_Buffer;
    acquired_image_index: u32;
}

create_swapchain :: (window: Window) -> Swapchain {
    swapchain: Swapchain;
    swapchain.window = window;

    surface_create_info := VkWaylandSurfaceCreateInfoKHR.{
        display = xx get_wayland_display(),
        surface = xx get_wayland_surface(window),
    };
    result := check_vk(vkCreateWaylandSurfaceKHR(instance, *surface_create_info, vka, *swapchain.surface));
    assert_vk(result);

    // Device selection ran without a surface, so present support
    // is verified here. On Wayland any graphics queue presents;
    // this catches the exotic case loudly instead of at present.
    supports_present: VkBool32;
    result = check_vk(vkGetPhysicalDeviceSurfaceSupportKHR(physical_device, queue_index, swapchain.surface, *supports_present));
    assert_vk(result);
    assert(supports_present != 0, "queue family does not support presenting to this surface");

    build_swapchain(*swapchain);
    return swapchain;
}

destroy_swapchain :: (swapchain: Swapchain) {
    if !swapchain.vk return;

    vkDeviceWaitIdle(device);
    destroy_swapchain_images(*swapchain);
    vkDestroySwapchainKHR(device, swapchain.vk, vka);
    vkDestroySurfaceKHR(instance, swapchain.surface, vka);
}

Swapchain_Frame :: struct {
    image_index: u32;
    render_view: Render_View;
    extent:      u32x2;
}

Depth_Stencil_State :: struct {
    desc: Depth_Stencil_Desc;
}

PSO :: struct {
    vertex:   VkShaderEXT;
    fragment: VkShaderEXT;
    compute:  VkShaderEXT;
    threads:  u32x3 = {1, 1, 1};
    // Blend and write mask are dynamic state with shader
    // objects, so the desc rides along and bind_pso applies it.
    color_targets: [8] Color_Target_Desc;
}

get_frames_on_flight :: inline (swapchain: Swapchain) -> s64 {
    return xx swapchain.image_count;
}

create_command_pool :: () -> Command_Pool {
    pool: Command_Pool;

    pool_create_info := VkCommandPoolCreateInfo.{
        queueFamilyIndex = queue_index,
    };
    result := check_vk(vkCreateCommandPool(device, *pool_create_info, vka, *pool.pool));
    assert_vk(result);

    allocate_info := VkCommandBufferAllocateInfo.{
        commandPool = pool.pool,
        level = .PRIMARY,
        commandBufferCount = 1,
    };
    result = check_vk(vkAllocateCommandBuffers(device, *allocate_info, *pool.command_buffer.handle));
    assert_vk(result);
    pool.command_buffer.pool = pool.pool;

    return pool;
}

destroy_command_pool :: (command_pool: Command_Pool) {
    assert(command_pool.command_buffer.swapchain == null,
           "an acquired swapchain image must be presented before destroying its command pool");
    vkDestroyCommandPool(device, command_pool.pool, vka);
}

reset_command_pool :: (command_pool: Command_Pool) {
    assert(command_pool.command_buffer.swapchain == null,
           "an acquired swapchain image must be presented before resetting its command pool");
    vkResetCommandPool(device, command_pool.pool, 0);
}

begin_commands :: (command_pool: *Command_Pool) -> *Command_Buffer {
    assert(command_pool.command_buffer.swapchain == null,
           "an acquired swapchain image must be presented before resetting its command pool");
    vkResetCommandPool(device, command_pool.pool, 0);

    begin_info := VkCommandBufferBeginInfo.{
        flags = .ONE_TIME_SUBMIT,
    };
    result := check_vk(vkBeginCommandBuffer(command_pool.command_buffer.handle, *begin_info));
    assert_vk(result);

    command_pool.command_buffer.current_pso = null;
    command_pool.command_buffer.in_render_pass = false;
    return *command_pool.command_buffer;
}

end_commands :: (command_buffer: *Command_Buffer) {
    if command_buffer.in_render_pass {
        log("end_commands is called before end_render_pass");
    }
    result := check_vk(vkEndCommandBuffer(command_buffer.handle));
    assert_vk(result);

    if command_buffer.swapchain {
        // Present transition goes in an epilogue buffer from the
        // same pool, submitted after the caller's buffers.
        if !command_buffer.epilogue {
            allocate_info := VkCommandBufferAllocateInfo.{
                commandPool = command_buffer.pool,
                level = .PRIMARY,
                commandBufferCount = 1,
            };
            result = check_vk(vkAllocateCommandBuffers(device, *allocate_info, *command_buffer.epilogue));
            assert_vk(result);
        }
        begin_info := VkCommandBufferBeginInfo.{
            flags = .ONE_TIME_SUBMIT,
        };
        result = check_vk(vkBeginCommandBuffer(command_buffer.epilogue, *begin_info));
        assert_vk(result);

        swapchain := command_buffer.swapchain;
        image_barrier := VkImageMemoryBarrier2.{
            srcStageMask = .COLOR_ATTACHMENT_OUTPUT,
            srcAccessMask = .COLOR_ATTACHMENT_WRITE,
            dstStageMask = .COLOR_ATTACHMENT_OUTPUT,
            dstAccessMask = 0,
            oldLayout = .GENERAL,
            newLayout = .PRESENT_SRC_KHR,
            srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
            dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
            image = swapchain.images[swapchain.acquired_image_index],
            subresourceRange = .{
                aspectMask = .COLOR,
                levelCount = 1,
                layerCount = 1,
            },
        };
        dependency_info := VkDependencyInfo.{
            imageMemoryBarrierCount = 1,
            pImageMemoryBarriers = *image_barrier,
        };
        vkCmdPipelineBarrier2(command_buffer.epilogue, *dependency_info);

        result = check_vk(vkEndCommandBuffer(command_buffer.epilogue));
        assert_vk(result);
        command_buffer.has_epilogue = true;
    }
}

submit :: (command_buffers: [] *Command_Buffer, waits: [] Timeline_Point = [], signals: [] Timeline_Point = []) {
    for command_buffers {
        assert(it.swapchain == null, "swapchain commands require submit_and_present");
    }
    wait_infos: [..] VkSemaphoreSubmitInfo;
    wait_infos.allocator = temp;
    for waits {
        array_add(*wait_infos, .{
            semaphore = it.semaphore.semaphore,
            value = it.value,
            stageMask = .ALL_COMMANDS,
        });
    }


    signal_infos: [..] VkSemaphoreSubmitInfo;
    signal_infos.allocator = temp;
    for signals {
        array_add(*signal_infos, .{
            semaphore = it.semaphore.semaphore,
            value = it.value,
            stageMask = .ALL_COMMANDS,
        });
    }

    command_buffer_infos: [..] VkCommandBufferSubmitInfo;
    command_buffer_infos.allocator = temp;
    for command_buffers {
        array_add(*command_buffer_infos, .{
            commandBuffer = it.handle,
        });
    }

    submit_info := VkSubmitInfo2.{
        waitSemaphoreInfoCount = xx wait_infos.count,
        pWaitSemaphoreInfos = wait_infos.data,
        commandBufferInfoCount = xx command_buffer_infos.count,
        pCommandBufferInfos = command_buffer_infos.data,
        signalSemaphoreInfoCount = xx signal_infos.count,
        pSignalSemaphoreInfos = signal_infos.data,
    };

    result := check_vk(vkQueueSubmit2(queue, 1, *submit_info, null));
    assert_vk(result);
}

acquire :: (swapchain: *Swapchain, command_buffer: *Command_Buffer) -> Swapchain_Frame {
    assert(command_buffer.swapchain == null,
           "command buffer already acquired a swapchain image");
    assert(swapchain.transition_commands == null,
           "swapchain image already acquired and not presented");
    frame: Swapchain_Frame;

    // Swapchain extent is framebuffer pixels, not logical.
    extent := get_window_pixel_extent(swapchain.window);
    if extent.x == 0 || extent.y == 0 return frame;
    if extent.x != swapchain.extent.width || extent.y != swapchain.extent.height {
        recreate_swapchain(swapchain);
    }

    slot := swapchain.frame_index % xx swapchain.image_count;
    if swapchain_maintenance {
        // The present fence of this slot signals when the previous
        // presentation using it completed.
        result := check_vk(vkWaitForFences(device, 1, *swapchain.present_fences[slot], VK_TRUE, U64_MAX));
        assert_vk(result);
        result = check_vk(vkResetFences(device, 1, *swapchain.present_fences[slot]));
        assert_vk(result);
    }

    image_index: u32;
    result := vkAcquireNextImageKHR(device, swapchain.vk, U64_MAX, swapchain.acquire_semaphores[slot], null, *image_index);
    if result == .ERROR_OUT_OF_DATE_KHR {
        recreate_swapchain(swapchain);
        return acquire(swapchain, command_buffer);
    }
    assert_vk(check_vk(result));

    // Transition to GENERAL for rendering; unified image layouts
    // makes this the only layout ordinary use needs.
    image_barrier := VkImageMemoryBarrier2.{
        srcStageMask = .COLOR_ATTACHMENT_OUTPUT,
        srcAccessMask = 0,
        dstStageMask = .COLOR_ATTACHMENT_OUTPUT,
        dstAccessMask = .COLOR_ATTACHMENT_WRITE,
        oldLayout = .UNDEFINED,
        newLayout = .GENERAL,
        srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        image = swapchain.images[image_index],
        subresourceRange = .{
            aspectMask = .COLOR,
            levelCount = 1,
            layerCount = 1,
        },
    };
    dependency_info := VkDependencyInfo.{
        imageMemoryBarrierCount = 1,
        pImageMemoryBarriers = *image_barrier,
    };
    vkCmdPipelineBarrier2(command_buffer.handle, *dependency_info);

    command_buffer.swapchain = swapchain;
    swapchain.transition_commands = command_buffer;
    swapchain.acquired_image_index = image_index;

    frame.image_index = image_index;
    frame.render_view = .{view = swapchain.views[image_index], extent = .{swapchain.extent.width, swapchain.extent.height}};
    frame.extent = .{swapchain.extent.width, swapchain.extent.height};
    return frame;
}

submit_and_present :: (swapchain: *Swapchain, swapchain_frame: Swapchain_Frame, command_buffers: [] *Command_Buffer, waits: [] Timeline_Point = [], signals: [] Timeline_Point = []) {
    assert(swapchain.transition_commands != null,
           "submit_and_present without acquire");
    contains_transition := false;
    for command_buffers {
        if it == swapchain.transition_commands contains_transition = true;
    }
    assert(contains_transition,
           "presentation submission must include the acquired command buffer");

    slot := swapchain.frame_index % xx swapchain.image_count;
    swapchain.frame_index += 1;

    wait_infos: [..] VkSemaphoreSubmitInfo;
    wait_infos.allocator = temp;
    for waits {
        array_add(*wait_infos, .{
            semaphore = it.semaphore.semaphore,
            value = it.value,
            stageMask = .ALL_COMMANDS,
        });
    }

    array_add(*wait_infos, .{
        semaphore = swapchain.acquire_semaphores[slot],
        stageMask = .COLOR_ATTACHMENT_OUTPUT,
    });

    signal_infos: [..] VkSemaphoreSubmitInfo;
    signal_infos.allocator = temp;
    for signals {
        array_add(*signal_infos, .{
            semaphore = it.semaphore.semaphore,
            value = it.value,
            stageMask = .ALL_COMMANDS,
        });
    }
    array_add(*signal_infos, .{
        semaphore = swapchain.present_semaphores[swapchain_frame.image_index],
        stageMask = .ALL_COMMANDS,
    });

    command_buffer_infos: [..] VkCommandBufferSubmitInfo;
    command_buffer_infos.allocator = temp;
    for command_buffers {
        array_add(*command_buffer_infos, .{
            commandBuffer = it.handle,
        });
    }
    // Presentation transitions must follow every caller buffer.
    for command_buffers {
        if it.has_epilogue {
            array_add(*command_buffer_infos, .{
                commandBuffer = it.epilogue,
            });
        }
    }

    submit_info := VkSubmitInfo2.{
        waitSemaphoreInfoCount = xx wait_infos.count,
        pWaitSemaphoreInfos = wait_infos.data,
        commandBufferInfoCount = xx command_buffer_infos.count,
        pCommandBufferInfos = command_buffer_infos.data,
        signalSemaphoreInfoCount = xx signal_infos.count,
        pSignalSemaphoreInfos = signal_infos.data,
    };

    result := check_vk(vkQueueSubmit2(queue, 1, *submit_info, null));
    assert_vk(result);

    swapchain.transition_commands.swapchain = null;
    swapchain.transition_commands.has_epilogue = false;
    swapchain.transition_commands = null;

    present_info := VkPresentInfoKHR.{
        waitSemaphoreCount = 1,
        pWaitSemaphores = *swapchain.present_semaphores[swapchain_frame.image_index],
        swapchainCount = 1,
        pSwapchains = *swapchain.vk,
        pImageIndices = *swapchain_frame.image_index,
    };
    fence_info: VkSwapchainPresentFenceInfoKHR;
    if swapchain_maintenance {
        fence_info = .{
            swapchainCount = 1,
            pFences = *swapchain.present_fences[slot],
        };
        present_info.pNext = *fence_info;
    }

    result = vkQueuePresentKHR(queue, *present_info);
    if result == .ERROR_OUT_OF_DATE_KHR || result == .SUBOPTIMAL_KHR {
        recreate_swapchain(swapchain);
    } else {
        assert_vk(check_vk(result));
    }
}

get_texture_size_align :: (desc: Texture_Desc, host_visible: bool) -> size: u64, align: u64 {
    create_info := to_vulkan_image_create_info(desc);
    image: VkImage;
    result := check_vk(vkCreateImage(device, *create_info, vka, *image));
    assert_vk(result);

    requirements: VkMemoryRequirements;
    vkGetImageMemoryRequirements(device, image, *requirements);
    vkDestroyImage(device, image, vka);

    return requirements.size, requirements.alignment;
}

create_texture_heap :: (size: u64, host_visible: bool) -> Texture_Heap {
    required_flags: VkMemoryPropertyFlags = .DEVICE_LOCAL;
    if host_visible required_flags |= .HOST_VISIBLE | .HOST_COHERENT;

    memory_type_index := find_memory_type_index(U32_MAX, required_flags);
    assert(memory_type_index != U32_MAX, "no memory type for texture heap");

    allocation_info := VkMemoryAllocateInfo.{
        allocationSize = size,
        memoryTypeIndex = memory_type_index,
    };
    memory: VkDeviceMemory;
    result := check_vk(vkAllocateMemory(device, *allocation_info, vka, *memory));
    assert_vk(result);

    return .{
        size = size,
        current_offset = 0,
        memory = memory,
        host_visible = host_visible,
    };
}

destroy_texture_heap :: (texture_heap: Texture_Heap) {
    vkFreeMemory(device, texture_heap.memory, vka);
}

create_texture :: (texture_heap: *Texture_Heap, desc: Texture_Desc) -> bool, Texture {
    size, align := get_texture_size_align(desc, texture_heap.host_visible);

    next_offset := Align(texture_heap.current_offset, align);
    if next_offset + size > texture_heap.size {
        log("The current texture heap is full. remaining size = %; requested size plus alignment = %;", texture_heap.size - texture_heap.current_offset, next_offset + size - texture_heap.current_offset);
        return false, {};
    }
    defer texture_heap.current_offset = next_offset + size;

    create_info := to_vulkan_image_create_info(desc);
    image: VkImage;
    result := check_vk(vkCreateImage(device, *create_info, vka, *image));
    assert_vk(result);

    result = check_vk(vkBindImageMemory(device, image, texture_heap.memory, next_offset));
    assert_vk(result);

    texture: Texture;
    texture.format = desc.format;
    texture.extent = desc.extent;
    texture.mip_levels = desc.mip_levels;
    texture.layer_count = desc.layer_count;
    texture.type = desc.type;
    texture.usage = desc.usage;
    texture.image = image;

    view_create_info := to_vulkan_image_view_create_info(texture, .{});
    result = check_vk(vkCreateImageView(device, *view_create_info, vka, *texture.view));
    assert_vk(result);

    // No layout transition here: caller records
    // initialize_texture into a command buffer before first use.
    return true, texture;
}

// Record UNDEFINED -> GENERAL before first use (and before reuse
// after aliasing). Discards contents. Outside a render pass.
initialize_texture :: (command_buffer: *Command_Buffer, texture: Texture) {
    assert(!command_buffer.in_render_pass, "initialize_texture inside a render pass");
    image_barrier := VkImageMemoryBarrier2.{
        srcStageMask = .ALL_COMMANDS,
        srcAccessMask = 0,
        dstStageMask = .ALL_COMMANDS,
        dstAccessMask = .MEMORY_READ | .MEMORY_WRITE,
        oldLayout = .UNDEFINED,
        newLayout = .GENERAL,
        srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        image = texture.image,
        subresourceRange = .{
            aspectMask = to_vulkan_aspect(texture.format),
            levelCount = texture.mip_levels,
            layerCount = texture.layer_count,
        },
    };
    dependency_info := VkDependencyInfo.{
        imageMemoryBarrierCount = 1,
        pImageMemoryBarriers = *image_barrier,
    };
    vkCmdPipelineBarrier2(command_buffer.handle, *dependency_info);
}

destroy_texture :: (texture: Texture) {
    vkDestroyImageView(device, texture.view, vka);
    vkDestroyImage(device, texture.image, vka);
}

create_render_view :: (texture: Texture, desc: Render_View_Desc = {}) -> Render_View {
    descriptor_desc := Texture_Descriptor_Desc.{
        base_mip = desc.mip_level,
        mip_count = 1,
        base_layer = desc.slice,
        layer_count = 1,
    };
    view_create_info := to_vulkan_image_view_create_info(texture, descriptor_desc);
    // Render views are single-slice 2D views.
    view_create_info.viewType = .e2D;

    view: VkImageView;
    result := check_vk(vkCreateImageView(device, *view_create_info, vka, *view));
    assert_vk(result);
    return .{view = view, extent = .{max(texture.width >> desc.mip_level, 1), max(texture.height >> desc.mip_level, 1)}};
}

destroy_render_view :: (render_view: Render_View) {
    vkDestroyImageView(device, render_view.view, vka);
}

// Descriptor heaps are CPU-written allocations with DESCRIPTOR_HEAP
// usage. The driver may require a reserved range after the
// descriptors; it is appended and reported at bind time.
create_texture_descriptor_heap :: (capacity: u64) -> Texture_Descriptor_Heap {
    descriptor_size := descriptor_heap_properties.imageDescriptorSize;
    reserved_offset := Align(capacity * descriptor_size, descriptor_heap_properties.resourceHeapAlignment);
    reserved_size := descriptor_heap_properties.minResourceHeapReservedRange;

    heap: Texture_Descriptor_Heap;
    heap.allocation = vulkan_allocate(reserved_offset + reserved_size, true, .DESCRIPTOR_HEAP_EXT);
    heap.capacity = capacity;
    heap.reserved_range_offset = reserved_offset;
    heap.reserved_range_size = reserved_size;
    return heap;
}

destroy_texture_descriptor_heap :: (heap: Texture_Descriptor_Heap) {
    vulkan_free(heap.allocation);
}

write_texture_descriptor :: (heap: *Texture_Descriptor_Heap, index: u32, texture: Texture, descriptor_type: Texture_Descriptor_Type, desc: Texture_Descriptor_Desc) {
    view_create_info := to_vulkan_image_view_create_info(texture, desc);
    image_descriptor_info := VkImageDescriptorInfoEXT.{
        pView = *view_create_info,
        layout = .GENERAL,
    };
    resource_descriptor_info := VkResourceDescriptorInfoEXT.{
        type = ifx descriptor_type == .STORAGE then .STORAGE_IMAGE else .SAMPLED_IMAGE,
    };
    resource_descriptor_info.data.pImage = *image_descriptor_info;

    descriptor_size := descriptor_heap_properties.imageDescriptorSize;
    host_address_range := VkHostAddressRangeEXT.{
        address = heap.allocation.cpu + index * descriptor_size,
        size = descriptor_size,
    };
    result := check_vk(vkWriteResourceDescriptorsEXT(device, 1, *resource_descriptor_info, *host_address_range));
    assert_vk(result);
}

copy_texture_descriptor :: (source: *Texture_Descriptor_Heap, source_index: u32, destination: *Texture_Descriptor_Heap, destination_index: u32, count: u32) {
    descriptor_size := descriptor_heap_properties.imageDescriptorSize;
    memcpy(destination.allocation.cpu + destination_index * descriptor_size,
           source.allocation.cpu + source_index * descriptor_size,
           xx (count * descriptor_size));
}

set_texture_descriptor_heap :: (command_buffer: *Command_Buffer, heap: Texture_Descriptor_Heap) {
    bind_info := VkBindHeapInfoEXT.{
        heapRange = .{
            address = heap.allocation.gpu,
            size = heap.reserved_range_offset + heap.reserved_range_size,
        },
        reservedRangeOffset = heap.reserved_range_offset,
        reservedRangeSize = heap.reserved_range_size,
    };
    vkCmdBindResourceHeapEXT(command_buffer.handle, *bind_info);
}

create_sampler_descriptor_heap :: (capacity: u64) -> Sampler_Descriptor_Heap {
    descriptor_size := descriptor_heap_properties.samplerDescriptorSize;
    reserved_offset := Align(capacity * descriptor_size, descriptor_heap_properties.samplerHeapAlignment);
    reserved_size := descriptor_heap_properties.minSamplerHeapReservedRange;

    heap: Sampler_Descriptor_Heap;
    heap.allocation = vulkan_allocate(reserved_offset + reserved_size, true, .DESCRIPTOR_HEAP_EXT);
    heap.capacity = capacity;
    heap.reserved_range_offset = reserved_offset;
    heap.reserved_range_size = reserved_size;
    return heap;
}

destroy_sampler_descriptor_heap :: (heap: Sampler_Descriptor_Heap) {
    vulkan_free(heap.allocation);
}

write_sampler_descriptor :: (heap: *Sampler_Descriptor_Heap, index: u32, desc: Sampler_Desc) {
    sampler_create_info := to_vulkan_sampler_create_info(desc);

    descriptor_size := descriptor_heap_properties.samplerDescriptorSize;
    host_address_range := VkHostAddressRangeEXT.{
        address = heap.allocation.cpu + index * descriptor_size,
        size = descriptor_size,
    };
    result := check_vk(vkWriteSamplerDescriptorsEXT(device, 1, *sampler_create_info, *host_address_range));
    assert_vk(result);
}

copy_sampler_descriptors :: (source: *Sampler_Descriptor_Heap, source_index: u32, destination: *Sampler_Descriptor_Heap, destination_index: u32, count: u32) {
    descriptor_size := descriptor_heap_properties.samplerDescriptorSize;
    memcpy(destination.allocation.cpu + destination_index * descriptor_size,
           source.allocation.cpu + source_index * descriptor_size,
           xx (count * descriptor_size));
}

set_sampler_descriptor_heap :: (command_buffer: *Command_Buffer, heap: Sampler_Descriptor_Heap) {
    bind_info := VkBindHeapInfoEXT.{
        heapRange = .{
            address = heap.allocation.gpu,
            size = heap.reserved_range_offset + heap.reserved_range_size,
        },
        reservedRangeOffset = heap.reserved_range_offset,
        reservedRangeSize = heap.reserved_range_size,
    };
    vkCmdBindSamplerHeapEXT(command_buffer.handle, *bind_info);
}


// ------------------------------------------------------------------
// PSO, render pass, draw/dispatch, barrier, copies.
// Shader objects: all pipeline state is dynamic, set at bind time
// or through the set_* calls, mirroring the Metal backend where
// cull mode and depth bias are already dynamic.
// ------------------------------------------------------------------

create_shader :: (stage: VkShaderStageFlagBits, next_stage: VkShaderStageFlags, shader_stage: Shader_Stage) -> VkShaderEXT {
    mapping_info := VkShaderDescriptorSetAndBindingMappingInfoEXT.{
        mappingCount = 2,
        pMappings = *set_and_binding_mapping[0],
    };
    create_info := VkShaderCreateInfoEXT.{
        pNext = *mapping_info,
        flags = .DESCRIPTOR_HEAP,
        stage = stage,
        nextStage = next_stage,
        codeType = .SPIRV,
        codeSize = xx shader_stage.code.count,
        pCode = shader_stage.code.data,
        pName = temp_c_string(shader_stage.entry_point),
    };

    shader: VkShaderEXT;
    result := check_vk(vkCreateShadersEXT(device, 1, *create_info, vka, *shader));
    assert_vk(result);
    return shader;
}

create_graphics_pso :: (desc: Graphics_PSO_Desc) -> PSO {
    pso: PSO;
    pso.vertex = create_shader(.VERTEX, .FRAGMENT, desc.vertex);
    pso.fragment = create_shader(.FRAGMENT, 0, desc.fragment);
    pso.color_targets = desc.color_targets;
    return pso;
}

create_compute_pso :: (stage: Shader_Stage) -> PSO {
    pso: PSO;
    pso.compute = create_shader(.COMPUTE, 0, stage);
    pso.threads = stage.threadgroup_size;
    return pso;
}

destroy_pso :: (pso: PSO) {
    if pso.vertex vkDestroyShaderEXT(device, pso.vertex, vka);
    if pso.fragment vkDestroyShaderEXT(device, pso.fragment, vka);
    if pso.compute vkDestroyShaderEXT(device, pso.compute, vka);
}

bind_pso :: (command_buffer: *Command_Buffer, pso: *PSO) {
    command_buffer.current_pso = pso;

    if pso.compute {
        stage: VkShaderStageFlagBits = .COMPUTE;
        vkCmdBindShadersEXT(command_buffer.handle, 1, *stage, *pso.compute);
        return;
    }

    stages := VkShaderStageFlagBits.[.VERTEX, .FRAGMENT];
    shaders := VkShaderEXT.[pso.vertex, pso.fragment];
    vkCmdBindShadersEXT(command_buffer.handle, 2, stages.data, shaders.data);

    // Dynamic state defaults. Cull mode, depth bias, viewport and
    // scissor are set by the caller after bind, like Metal.
    vkCmdSetVertexInputEXT(command_buffer.handle, 0, null, 0, null);
    vkCmdSetRasterizerDiscardEnable(command_buffer.handle, VK_FALSE);
    vkCmdSetPolygonModeEXT(command_buffer.handle, .FILL);
    vkCmdSetCullMode(command_buffer.handle, .NONE);
    vkCmdSetFrontFace(command_buffer.handle, .COUNTER_CLOCKWISE);
    vkCmdSetDepthBiasEnable(command_buffer.handle, VK_FALSE);
    vkCmdSetDepthClampEnableEXT(command_buffer.handle, VK_FALSE);
    vkCmdSetDepthTestEnable(command_buffer.handle, VK_FALSE);
    vkCmdSetDepthWriteEnable(command_buffer.handle, VK_FALSE);
    vkCmdSetDepthCompareOp(command_buffer.handle, .LESS_OR_EQUAL);
    vkCmdSetDepthBoundsTestEnable(command_buffer.handle, VK_FALSE);
    vkCmdSetStencilTestEnable(command_buffer.handle, VK_FALSE);
    vkCmdSetLogicOpEnableEXT(command_buffer.handle, VK_FALSE);
    vkCmdSetAlphaToCoverageEnableEXT(command_buffer.handle, VK_FALSE);
    vkCmdSetSampleMaskEXT(command_buffer.handle, .e1, *sample_mask_all);
    vkCmdSetLineWidth(command_buffer.handle, 1.0);
    vkCmdSetRasterizationSamplesEXT(command_buffer.handle, .e1);
    vkCmdSetPrimitiveRestartEnable(command_buffer.handle, VK_FALSE);

    blend_enables: [8] VkBool32;
    blend_equations: [8] VkColorBlendEquationEXT;
    write_masks: [8] VkColorComponentFlags;
    for 0..7 {
        target := pso.color_targets[it];
        blend_enables[it] = xx target.blend.enabled;
        blend_equations[it] = .{
            srcColorBlendFactor = to_vulkan_blend_factor(target.blend.color.source),
            dstColorBlendFactor = to_vulkan_blend_factor(target.blend.color.destination),
            colorBlendOp = to_vulkan_blend_op(target.blend.color.operation),
            srcAlphaBlendFactor = to_vulkan_blend_factor(target.blend.alpha.source),
            dstAlphaBlendFactor = to_vulkan_blend_factor(target.blend.alpha.destination),
            alphaBlendOp = to_vulkan_blend_op(target.blend.alpha.operation),
        };
        write_masks[it] = xx target.write_mask;
    }
    vkCmdSetColorBlendEnableEXT(command_buffer.handle, 0, 8, blend_enables.data);
    vkCmdSetColorBlendEquationEXT(command_buffer.handle, 0, 8, blend_equations.data);
    vkCmdSetColorWriteMaskEXT(command_buffer.handle, 0, 8, write_masks.data);
}

sample_mask_all: u32 = 0xFFFF_FFFF;

set_cull_mode :: (command_buffer: *Command_Buffer, cull: Cull_Mode) {
    if cull == .NONE {
        vkCmdSetCullMode(command_buffer.handle, .NONE);
    } else if cull == .CLOCKWISE {
        vkCmdSetCullMode(command_buffer.handle, .BACK);
        vkCmdSetFrontFace(command_buffer.handle, .COUNTER_CLOCKWISE);
    } else {
        vkCmdSetCullMode(command_buffer.handle, .BACK);
        vkCmdSetFrontFace(command_buffer.handle, .CLOCKWISE);
    }
}

set_depth_bias :: (command_buffer: *Command_Buffer, constant: float, clamp: float, slope: float) {
    vkCmdSetDepthBiasEnable(command_buffer.handle, VK_TRUE);
    vkCmdSetDepthBias(command_buffer.handle, constant, clamp, slope);
}

set_viewport :: (command_buffer: *Command_Buffer, viewport: Viewport) {
    // Vulkan viewport Y is already top-left like the API;
    // Metal flips in its backend instead.
    vk_viewport := VkViewport.{
        x = viewport.x,
        y = viewport.y,
        width = viewport.width,
        height = viewport.height,
        minDepth = viewport.min_depth,
        maxDepth = viewport.max_depth,
    };
    vkCmdSetViewportWithCount(command_buffer.handle, 1, *vk_viewport);
}

set_scissor :: (command_buffer: *Command_Buffer, scissor: Scissor) {
    vk_scissor := VkRect2D.{
        offset = .{xx scissor.x, xx scissor.y},
        extent = .{scissor.width, scissor.height},
    };
    vkCmdSetScissorWithCount(command_buffer.handle, 1, *vk_scissor);
}

create_depth_stencil_state :: (desc: Depth_Stencil_Desc) -> Depth_Stencil_State {
    return .{desc = desc};
}

destroy_depth_stencil_state :: (state: Depth_Stencil_State) {
}

set_depth_stencil :: (command_buffer: *Command_Buffer, state: Depth_Stencil_State) {
    desc := state.desc;
    vkCmdSetDepthTestEnable(command_buffer.handle, xx desc.depth_test);
    vkCmdSetDepthWriteEnable(command_buffer.handle, xx desc.depth_write);
    vkCmdSetDepthCompareOp(command_buffer.handle, to_vulkan_compare_op(desc.depth_compare));
    vkCmdSetStencilTestEnable(command_buffer.handle, xx desc.stencil_test);
    vkCmdSetStencilCompareMask(command_buffer.handle, .FRONT_AND_BACK, desc.stencil_read_mask);
    vkCmdSetStencilWriteMask(command_buffer.handle, .FRONT_AND_BACK, desc.stencil_write_mask);
    vkCmdSetStencilOp(command_buffer.handle, .FRONT,
        to_vulkan_stencil_op(desc.front.fail),
        to_vulkan_stencil_op(desc.front.pass),
        to_vulkan_stencil_op(desc.front.depth_fail),
        to_vulkan_compare_op(desc.front.compare));
    vkCmdSetStencilOp(command_buffer.handle, .BACK,
        to_vulkan_stencil_op(desc.back.fail),
        to_vulkan_stencil_op(desc.back.pass),
        to_vulkan_stencil_op(desc.back.depth_fail),
        to_vulkan_compare_op(desc.back.compare));
}

set_stencil_reference :: (command_buffer: *Command_Buffer, front: u8, back: u8) {
    vkCmdSetStencilReference(command_buffer.handle, .FRONT, front);
    vkCmdSetStencilReference(command_buffer.handle, .BACK, back);
}

begin_render_pass :: (command_buffer: *Command_Buffer, desc: Rendering_Desc) {
    command_buffer.in_render_pass = true;

    color_attachments: [8] VkRenderingAttachmentInfo;
    color_count: u32;
    extent: u32x2;
    for desc.colors {
        if !it.render_view.view continue;
        color_attachments[color_count] = .{
            imageView = it.render_view.view,
            imageLayout = .GENERAL,
            loadOp = to_vulkan_load_op(it.load),
            storeOp = to_vulkan_store_op(it.store),
        };
        color_attachments[color_count].clearValue.color.float32_ = float.[it.clear.x, it.clear.y, it.clear.z, it.clear.w];
        if extent.x == 0 extent = it.render_view.extent;
        color_count += 1;
    }

    depth_attachment: VkRenderingAttachmentInfo;
    stencil_attachment: VkRenderingAttachmentInfo;
    has_depth := desc.depth.render_view.view != null;
    has_stencil := desc.stencil.render_view.view != null;
    if has_depth {
        depth_attachment = .{
            imageView = desc.depth.render_view.view,
            imageLayout = .GENERAL,
            loadOp = to_vulkan_load_op(desc.depth.load),
            storeOp = to_vulkan_store_op(desc.depth.store),
        };
        depth_attachment.clearValue.depthStencil.depth = desc.depth.clear;
        if extent.x == 0 extent = desc.depth.render_view.extent;
    }
    if has_stencil {
        stencil_attachment = .{
            imageView = desc.stencil.render_view.view,
            imageLayout = .GENERAL,
            loadOp = to_vulkan_load_op(desc.stencil.load),
            storeOp = to_vulkan_store_op(desc.stencil.store),
        };
        stencil_attachment.clearValue.depthStencil.stencil = xx desc.stencil.clear;
        if extent.x == 0 extent = desc.stencil.render_view.extent;
    }

    rendering_info := VkRenderingInfo.{
        renderArea = .{extent = .{extent.x, extent.y}},
        layerCount = 1,
        colorAttachmentCount = color_count,
        pColorAttachments = color_attachments.data,
        pDepthAttachment = ifx has_depth then *depth_attachment else null,
        pStencilAttachment = ifx has_stencil then *stencil_attachment else null,
    };
    vkCmdBeginRendering(command_buffer.handle, *rendering_info);
}

end_render_pass :: (command_buffer: *Command_Buffer) {
    vkCmdEndRendering(command_buffer.handle);
    command_buffer.in_render_pass = false;
}

// The root pointer travels as push data: one u64 address at
// offset 0, which the shader reads as its root struct pointer.
push_root :: (command_buffer: *Command_Buffer, root: GPU_Pointer) {
    range := VkHostAddressRangeConstEXT.{
        address = *root,
        size = size_of(u64),
    };
    push_data_info := VkPushDataInfoEXT.{
        offset = 0,
        data = range,
    };
    vkCmdPushDataEXT(command_buffer.handle, *push_data_info);
}

draw :: (command_buffer: *Command_Buffer, root: GPU_Pointer, vertex_count: u32, instance_count: u32 = 1, first_vertex: u32 = 0, first_instance: u32 = 0, primitive: Primitive_Type = .TRIANGLE) {
    push_root(command_buffer, root);
    vkCmdSetPrimitiveTopology(command_buffer.handle, to_vulkan_topology(primitive));
    vkCmdDraw(command_buffer.handle, vertex_count, instance_count, first_vertex, first_instance);
}

bind_index_buffer :: (command_buffer: *Command_Buffer, indices: GPU_Allocation, index_type: Index_Type) {
    bind_info := VkBindIndexBuffer3InfoKHR.{
        addressRange = .{
            address = indices.gpu,
            size = indices.size,
        },
        indexType = ifx index_type == .U16 then .UINT16 else .UINT32,
    };
    vkCmdBindIndexBuffer3KHR(command_buffer.handle, *bind_info);
}

draw_indexed :: (command_buffer: *Command_Buffer, root: GPU_Pointer, indices: GPU_Allocation, index_type: Index_Type, index_count: u32, instance_count: u32 = 1, first_index: u32 = 0, vertex_offset: s32 = 0, first_instance: u32 = 0, primitive: Primitive_Type = .TRIANGLE) {
    push_root(command_buffer, root);
    vkCmdSetPrimitiveTopology(command_buffer.handle, to_vulkan_topology(primitive));
    bind_index_buffer(command_buffer, indices, index_type);
    vkCmdDrawIndexed(command_buffer.handle, index_count, instance_count, first_index, vertex_offset, first_instance);
}

draw_indirect :: (command_buffer: *Command_Buffer, root: GPU_Pointer, arguments: GPU_Allocation, draw_count: u32 = 1, stride: u32 = 0, primitive: Primitive_Type = .TRIANGLE) {
    push_root(command_buffer, root);
    vkCmdSetPrimitiveTopology(command_buffer.handle, to_vulkan_topology(primitive));
    if stride == 0 stride = size_of(Draw_Indirect_Arguments);
    info := VkDrawIndirect2InfoKHR.{
        addressRange = .{
            address = arguments.gpu,
            size = xx (draw_count * stride),
            stride = stride,
        },
        drawCount = draw_count,
    };
    vkCmdDrawIndirect2KHR(command_buffer.handle, *info);
}

draw_indexed_indirect :: (command_buffer: *Command_Buffer, root: GPU_Pointer, indices: GPU_Allocation, index_type: Index_Type, arguments: GPU_Allocation, draw_count: u32 = 1, stride: u32 = 0, primitive: Primitive_Type = .TRIANGLE) {
    push_root(command_buffer, root);
    vkCmdSetPrimitiveTopology(command_buffer.handle, to_vulkan_topology(primitive));
    bind_index_buffer(command_buffer, indices, index_type);
    if stride == 0 stride = size_of(Draw_Indexed_Indirect_Arguments);
    info := VkDrawIndirect2InfoKHR.{
        addressRange = .{
            address = arguments.gpu,
            size = xx (draw_count * stride),
            stride = stride,
        },
        drawCount = draw_count,
    };
    vkCmdDrawIndexedIndirect2KHR(command_buffer.handle, *info);
}

dispatch :: (command_buffer: *Command_Buffer, root: GPU_Pointer, group_count: u32x3) {
    push_root(command_buffer, root);
    vkCmdDispatch(command_buffer.handle, group_count.x, group_count.y, group_count.z);
}

dispatch_indirect :: (command_buffer: *Command_Buffer, root: GPU_Pointer, arguments: GPU_Allocation) {
    push_root(command_buffer, root);
    info := VkDispatchIndirect2InfoKHR.{
        addressRange = .{
            address = arguments.gpu,
            size = size_of(Dispatch_Indirect_Arguments),
        },
    };
    vkCmdDispatchIndirect2KHR(command_buffer.handle, *info);
}

barrier :: (command_buffer: *Command_Buffer, before: Stage, before_access: Access, after: Stage, after_access: Access) {
    if command_buffer.in_render_pass {
        log("barrier inside a render pass");
        return;
    }
    memory_barrier := VkMemoryBarrier2.{
        srcStageMask = to_vulkan_stage_flags(before),
        srcAccessMask = to_vulkan_access_flags(before_access),
        dstStageMask = to_vulkan_stage_flags(after),
        dstAccessMask = to_vulkan_access_flags(after_access),
    };
    dependency_info := VkDependencyInfo.{
        memoryBarrierCount = 1,
        pMemoryBarriers = *memory_barrier,
    };
    vkCmdPipelineBarrier2(command_buffer.handle, *dependency_info);
}

copy_memory :: (command_buffer: *Command_Buffer, destination: GPU_Allocation, source: GPU_Allocation, size: u64) {
    region := VkBufferCopy2.{
        srcOffset = source.offset,
        dstOffset = destination.offset,
        size = size,
    };
    copy_info := VkCopyBufferInfo2.{
        srcBuffer = source.buffer,
        dstBuffer = destination.buffer,
        regionCount = 1,
        pRegions = *region,
    };
    vkCmdCopyBuffer2(command_buffer.handle, *copy_info);
}

copy_memory_to_texture :: (command_buffer: *Command_Buffer, destination: Texture, source: GPU_Allocation, copy: Texture_Copy_Desc = {}) {
    extent, slices, row_pitch, image_pitch, slice_pitch := texture_copy_layout(destination, copy);
    bytes_per_block, block_width, block_height := format_block_info(destination.format);

    regions: [..] VkBufferImageCopy2;
    regions.allocator = temp;
    for 0..slices - 1 {
        array_add(*regions, .{
            bufferOffset = source.offset + it * slice_pitch,
            bufferRowLength = xx (row_pitch / bytes_per_block * block_width),
            bufferImageHeight = xx (image_pitch / row_pitch * block_height),
            imageSubresource = .{
                aspectMask = to_vulkan_aspect(destination.format),
                mipLevel = copy.mip_level,
                baseArrayLayer = copy.base_slice + xx it,
                layerCount = 1,
            },
            imageOffset = .{xx copy.offset.x, xx copy.offset.y, xx copy.offset.z},
            imageExtent = .{extent.x, extent.y, extent.z},
        });
    }

    copy_info := VkCopyBufferToImageInfo2.{
        srcBuffer = source.buffer,
        dstImage = destination.image,
        dstImageLayout = .GENERAL,
        regionCount = xx regions.count,
        pRegions = regions.data,
    };
    vkCmdCopyBufferToImage2(command_buffer.handle, *copy_info);
}

copy_texture_to_memory :: (command_buffer: *Command_Buffer, destination: GPU_Allocation, source: Texture, copy: Texture_Copy_Desc = {}) {
    extent, slices, row_pitch, image_pitch, slice_pitch := texture_copy_layout(source, copy);
    bytes_per_block, block_width, block_height := format_block_info(source.format);

    regions: [..] VkBufferImageCopy2;
    regions.allocator = temp;
    for 0..slices - 1 {
        array_add(*regions, .{
            bufferOffset = destination.offset + it * slice_pitch,
            bufferRowLength = xx (row_pitch / bytes_per_block * block_width),
            bufferImageHeight = xx (image_pitch / row_pitch * block_height),
            imageSubresource = .{
                aspectMask = to_vulkan_aspect(source.format),
                mipLevel = copy.mip_level,
                baseArrayLayer = copy.base_slice + xx it,
                layerCount = 1,
            },
            imageOffset = .{xx copy.offset.x, xx copy.offset.y, xx copy.offset.z},
            imageExtent = .{extent.x, extent.y, extent.z},
        });
    }

    copy_info := VkCopyImageToBufferInfo2.{
        srcImage = source.image,
        srcImageLayout = .GENERAL,
        dstBuffer = destination.buffer,
        regionCount = xx regions.count,
        pRegions = regions.data,
    };
    vkCmdCopyImageToBuffer2(command_buffer.handle, *copy_info);
}


create_timeline_semaphore :: (initial_value: u64) -> Timeline_Semaphore {
    timeline_create_info := VkSemaphoreTypeCreateInfo.{
        semaphoreType = .TIMELINE,
        initialValue = initial_value,
    };
    create_info := VkSemaphoreCreateInfo.{
        pNext = *timeline_create_info,
    };

    timeline_semaphore: Timeline_Semaphore;
    result := check_vk(vkCreateSemaphore(device, *create_info, vka, *timeline_semaphore.semaphore));
    assert_vk(result);
    return timeline_semaphore;
}

destroy_timeline_semaphore :: (timeline_semaphore: Timeline_Semaphore) {
    vkDestroySemaphore(device, timeline_semaphore.semaphore, vka);
}

get_timeline_semaphore_value :: (timeline_semaphore: Timeline_Semaphore) -> u64 {
    value: u64;
    result := check_vk(vkGetSemaphoreCounterValue(device, timeline_semaphore.semaphore, *value));
    assert_vk(result);
    return value;
}

wait_timeline :: (point: Timeline_Point, timeout: u64 = 10000) {
    wait_info := VkSemaphoreWaitInfo.{
        semaphoreCount = 1,
        pSemaphores = *point.semaphore.semaphore,
        pValues = *point.value,
    };
    // Metal's wait_shared_event timeout is milliseconds.
    result := check_vk(vkWaitSemaphores(device, *wait_info, timeout * 1000 * 1000));
    assert_vk(result);
}

//
// Internals
//

#scope_file

GPU_Context :: struct {
    instance: VkInstance;
    device:   VkDevice;
    vka:      *VkAllocationCallbacks;

    physical_device:   VkPhysicalDevice;
    memory_properties: VkPhysicalDeviceMemoryProperties;
    queue:             VkQueue;
    queue_index:       u32;

    descriptor_heap_properties: VkPhysicalDeviceDescriptorHeapPropertiesEXT;
    resource_heap_mapping: VkDescriptorSetAndBindingMappingEXT;
    sampler_heap_mapping:  VkDescriptorSetAndBindingMappingEXT;
    #overlay (resource_heap_mapping) set_and_binding_mapping: [2] VkDescriptorSetAndBindingMappingEXT;

    surface_maintenance:   bool;
    swapchain_maintenance: bool;
}

using gpu_context: GPU_Context;

application_info :: VkApplicationInfo.{
    pApplicationName = "shapeless",
    applicationVersion = #run VK_MAKE_API_VERSION(0, 0, 1, 0),
    pEngineName = "shapeless",
    engineVersion = #run VK_MAKE_API_VERSION(0, 0, 1, 0),
    apiVersion = VK_API_VERSION_1_4,
};

VALIDATION_LAYERS :: (*u8).["VK_LAYER_KHRONOS_validation"];
DEVICE_EXTENSIONS :: (*u8).[
    VK_EXT_SHADER_OBJECT_EXTENSION_NAME,
    VK_EXT_DESCRIPTOR_HEAP_EXTENSION_NAME,
    VK_KHR_UNIFIED_IMAGE_LAYOUTS_EXTENSION_NAME,
    VK_KHR_SHADER_UNTYPED_POINTERS_EXTENSION_NAME,
    VK_KHR_DEVICE_ADDRESS_COMMANDS_EXTENSION_NAME,
];

debug_utils_messenger_create_info :: VkDebugUtilsMessengerCreateInfoEXT.{
    messageSeverity = .WARNING | .ERROR,
    messageType     = .GENERAL | .VALIDATION | .PERFORMANCE,
    pfnUserCallback = debug_utils_callback,
};

debug_utils_callback :: (messageSeverity: VkDebugUtilsMessageSeverityFlagBitsEXT, messageTypes: VkDebugUtilsMessageTypeFlagsEXT, pCallbackData: *VkDebugUtilsMessengerCallbackDataEXT, pUserData: *void) -> VkBool32 #c_call {
    push_context {
        if messageSeverity == {
        case .WARNING;
            log("[WARN ] %", to_string(pCallbackData.pMessage));
        case .ERROR;
            log("[ERROR] %", to_string(pCallbackData.pMessage));
        }
    }
    return VK_FALSE;
}

assert_vk :: (result: VkResult, caller := #scope_caller, loc := #caller_location) #expand {
    caller.assert(result == .SUCCESS, loc = loc);
}

check_api_result :: (result: $Result, api: string, $call := #caller_code, loc := #caller_location) -> Result {
    call_string :: #run -> string {
        root := Compiler.compiler_get_nodes(call);

        if root.kind == {
        case .PROCEDURE_CALL;
            proc_call := cast(*Compiler.Code_Procedure_Call) root;
            expression := proc_call.arguments_sorted[0];

            if expression.kind != .PROCEDURE_CALL {
                return "";
            }

            call := cast(*Compiler.Code_Procedure_Call) expression;
            if call.procedure_expression.kind != .IDENT {
                return "";
            }

            return (cast(*Compiler.Code_Ident) call.procedure_expression).name;

        case .IDENT;
            return (cast(*Compiler.Code_Ident) root).name;

        case;
            return "";
        }
    };

    if result != .SUCCESS {
        action := ifx call_string else api;

        result_string: string;
        {
            info := type_info(VkResult);
            for info.values {
                if xx result == it {
                    result_string = info.names[it_index];
                    break;
                }
            }
        }
        printed_result := ifx result_string
            then cast(Any) result_string
            else cast(Any) result;
        log_error("% '%' failed: %", api, action, printed_result, loc = loc);
        return result;
    }
    return .SUCCESS;
}

check_vk :: (result: VkResult, $call := #caller_code, loc := #caller_location) -> VkResult {
    return check_api_result(result, "Vulkan call", call, loc);
}

make_instance :: () -> VkResult, VkInstance {
    result, available_extensions := vkEnumerateInstanceExtensionProperties(null,, temp);
    if check_vk(result, vkEnumerateInstanceExtensionProperties) return result, null;

    instance_extensions: [..] *u8;
    instance_extensions.allocator = temp;

    required := (*u8).[VK_KHR_SURFACE_EXTENSION_NAME, VK_KHR_WAYLAND_SURFACE_EXTENSION_NAME];
    for required {
        if !has_extension(available_extensions, it) {
            log_error("Vulkan instance extension % is not available", to_string(it));
            return .ERROR_EXTENSION_NOT_PRESENT, null;
        }
        array_add(*instance_extensions, it);
    }

    debug_utils := has_extension(available_extensions, VK_EXT_DEBUG_UTILS_EXTENSION_NAME);
    if debug_utils array_add(*instance_extensions, VK_EXT_DEBUG_UTILS_EXTENSION_NAME);

    if has_extension(available_extensions, VK_KHR_SURFACE_MAINTENANCE_1_EXTENSION_NAME)
        && has_extension(available_extensions, VK_KHR_GET_SURFACE_CAPABILITIES_2_EXTENSION_NAME) {
        array_add(*instance_extensions, VK_KHR_GET_SURFACE_CAPABILITIES_2_EXTENSION_NAME);
        array_add(*instance_extensions, VK_KHR_SURFACE_MAINTENANCE_1_EXTENSION_NAME);
        surface_maintenance = true;
    }

    instance_create_info := VkInstanceCreateInfo.{
        pApplicationInfo = *application_info,
        enabledExtensionCount = xx instance_extensions.count,
        ppEnabledExtensionNames = xx instance_extensions.data,
    };
    if debug_utils instance_create_info.pNext = *debug_utils_messenger_create_info;

    #if VALIDATION {
        if validation_layer_available() {
            instance_create_info.enabledLayerCount = xx VALIDATION_LAYERS.count;
            instance_create_info.ppEnabledLayerNames = VALIDATION_LAYERS.data;
        }
    }

    my_instance: VkInstance;
    result = check_vk(vkCreateInstance(*instance_create_info, vka, *my_instance));
    return result, my_instance;
}

has_extension :: (available: [] VkExtensionProperties, name: *u8) -> bool {
    name_string := to_string(name);
    for available {
        if to_string(it.extensionName.data) == name_string return true;
    }
    return false;
}

validation_layer_available :: () -> bool {
    result, layers := vkEnumerateInstanceLayerProperties(,, temp);
    if check_vk(result, vkEnumerateInstanceLayerProperties) return false;

    for layers {
        if to_string(it.layerName.data) == "VK_LAYER_KHRONOS_validation" return true;
    }
    return false;
}

// First graphics + compute queue family. Present support is
// per-surface and gpu_init has no surface; create_swapchain
// verifies it. On Wayland any graphics queue presents.
find_queue_family :: (physical_device: VkPhysicalDevice) -> u32 {
    queue_families := vkGetPhysicalDeviceQueueFamilyProperties(physical_device,, temp);

    for queue_families {
        if (it.queueFlags & .GRAPHICS) && (it.queueFlags & .COMPUTE) {
            return cast(u32) it_index;
        }
    }

    return U32_MAX;
}

device_supports_extensions :: (physical_device: VkPhysicalDevice, extensions: [] *u8) -> bool {
    result, available_extensions := vkEnumerateDeviceExtensionProperties(physical_device, null,, temp);
    if check_vk(result, vkEnumerateDeviceExtensionProperties) return false;

    supported := true;
    for extension: extensions {
        if !has_extension(available_extensions, extension) {
            properties: VkPhysicalDeviceProperties;
            vkGetPhysicalDeviceProperties(physical_device, *properties);
            log_error("GPU % is missing required Vulkan extension %", to_string(properties.deviceName.data), to_string(extension));
            supported = false;
        }
    }
    return supported;
}

// The first discrete GPU that passes every check wins; otherwise
// the first usable GPU. Every rejection logs its reason.
choose_physical_device :: (instance: VkInstance, device_extensions: [] *u8) -> VkPhysicalDevice, u32 {
    result, devices := vkEnumeratePhysicalDevices(instance,, temp);
    if check_vk(result, vkEnumeratePhysicalDevices) return null, U32_MAX;

    selected: VkPhysicalDevice;
    selected_queue_index: u32;
    for device: devices {
        properties: VkPhysicalDeviceProperties;
        vkGetPhysicalDeviceProperties(device, *properties);
        name := to_string(properties.deviceName.data);

        if properties.apiVersion < VK_API_VERSION_1_4 {
            log_error("GPU % reports Vulkan %.%.%, 1.4 is required", name, VK_VERSION_MAJOR(properties.apiVersion), VK_VERSION_MINOR(properties.apiVersion), VK_VERSION_PATCH(properties.apiVersion));
            continue;
        }

        queue_index := find_queue_family(device);
        if queue_index == U32_MAX {
            log_error("GPU % has no graphics + compute queue family", name);
            continue;
        }
        if !device_supports_extensions(device, device_extensions) {
            continue; // Logs the missing extensions.
        }
        if !device_supports_features(device) {
            continue; // Logs the missing features.
        }
        if !device_has_cpu_visible_memory(device) {
            log_error("GPU % has no device-local, host-visible, host-coherent memory type", name);
            continue;
        }

        if properties.deviceType == .DISCRETE_GPU {
            return device, queue_index;
        }
        if !selected {
            selected = device;
            selected_queue_index = queue_index;
        }
    }

    return selected, selected_queue_index;
}

// Query every feature make_device enables, so an unsupported GPU
// is rejected by name instead of failing inside vkCreateDevice.
device_supports_features :: (physical_device: VkPhysicalDevice) -> bool {
    features_device_address_commands: VkPhysicalDeviceDeviceAddressCommandsFeaturesKHR;
    features_shader_untyped_pointer := VkPhysicalDeviceShaderUntypedPointersFeaturesKHR.{
        pNext = *features_device_address_commands,
    };
    features_unified_image_layouts := VkPhysicalDeviceUnifiedImageLayoutsFeaturesKHR.{
        pNext = *features_shader_untyped_pointer,
    };
    features_descriptor_heap := VkPhysicalDeviceDescriptorHeapFeaturesEXT.{
        pNext = *features_unified_image_layouts,
    };
    features_shader_object := VkPhysicalDeviceShaderObjectFeaturesEXT.{
        pNext = *features_descriptor_heap,
    };
    features14 := VkPhysicalDeviceVulkan14Features.{
        pNext = *features_shader_object,
    };
    features13 := VkPhysicalDeviceVulkan13Features.{
        pNext = *features14,
    };
    features12 := VkPhysicalDeviceVulkan12Features.{
        pNext = *features13,
    };
    features11 := VkPhysicalDeviceVulkan11Features.{
        pNext = *features12,
    };
    features := VkPhysicalDeviceFeatures2.{
        pNext = *features11,
    };
    vkGetPhysicalDeviceFeatures2(physical_device, *features);

    Required_Feature :: struct {
        available: VkBool32;
        name:      string;
    }
    required := Required_Feature.[
        .{features.features.samplerAnisotropy, "samplerAnisotropy"},
        .{features.features.fillModeNonSolid, "fillModeNonSolid"},
        .{features.features.shaderInt64, "shaderInt64"},
        .{features.features.shaderInt16, "shaderInt16"},
        .{features.features.independentBlend, "independentBlend"},
        .{features.features.depthBiasClamp, "depthBiasClamp"},
        .{features.features.multiDrawIndirect, "multiDrawIndirect"},
        .{features.features.drawIndirectFirstInstance, "drawIndirectFirstInstance"},
        .{features.features.fragmentStoresAndAtomics, "fragmentStoresAndAtomics"},
        .{features.features.vertexPipelineStoresAndAtomics, "vertexPipelineStoresAndAtomics"},
        .{features11.storageBuffer16BitAccess, "storageBuffer16BitAccess"},
        .{features11.shaderDrawParameters, "shaderDrawParameters"},
        .{features12.bufferDeviceAddress, "bufferDeviceAddress"},
        .{features12.scalarBlockLayout, "scalarBlockLayout"},
        .{features12.timelineSemaphore, "timelineSemaphore"},
        .{features12.shaderFloat16, "shaderFloat16"},
        .{features12.shaderInt8, "shaderInt8"},
        .{features12.vulkanMemoryModel, "vulkanMemoryModel"},
        .{features12.vulkanMemoryModelDeviceScope, "vulkanMemoryModelDeviceScope"},
        .{features12.storageBuffer8BitAccess, "storageBuffer8BitAccess"},
        .{features12.storagePushConstant8, "storagePushConstant8"},
        .{features13.dynamicRendering, "dynamicRendering"},
        .{features13.synchronization2, "synchronization2"},
        .{features13.maintenance4, "maintenance4"},
        .{features14.maintenance5, "maintenance5"},
        .{features14.hostImageCopy, "hostImageCopy"},
        .{features_shader_object.shaderObject, "shaderObject"},
        .{features_descriptor_heap.descriptorHeap, "descriptorHeap"},
        .{features_unified_image_layouts.unifiedImageLayouts, "unifiedImageLayouts"},
        .{features_shader_untyped_pointer.shaderUntypedPointers, "shaderUntypedPointers"},
        .{features_device_address_commands.deviceAddressCommands, "deviceAddressCommands"},
    ];

    supported := true;
    for required {
        if !it.available {
            properties: VkPhysicalDeviceProperties;
            vkGetPhysicalDeviceProperties(physical_device, *properties);
            log_error("GPU % is missing required Vulkan feature %", to_string(properties.deviceName.data), it.name);
            supported = false;
        }
    }
    return supported;
}

// Upload and descriptor heaps live in device-local memory the
// CPU writes directly; there is no host-only fallback.
device_has_cpu_visible_memory :: (physical_device: VkPhysicalDevice) -> bool {
    properties: VkPhysicalDeviceMemoryProperties;
    vkGetPhysicalDeviceMemoryProperties(physical_device, *properties);

    required: VkMemoryPropertyFlags = .DEVICE_LOCAL | .HOST_VISIBLE | .HOST_COHERENT;
    for 0..properties.memoryTypeCount - 1 {
        if (properties.memoryTypes[it].propertyFlags & required) == required return true;
    }
    return false;
}

make_device :: (device_extensions: [] *u8) -> VkResult, VkDevice {
    queue_priority: float32 = 1.0;
    queue_create_info := VkDeviceQueueCreateInfo.{
        queueFamilyIndex = queue_index,
        queueCount = 1,
        pQueuePriorities = *queue_priority,
    };

    chain: *void;

    features_swapchain_maintenance := VkPhysicalDeviceSwapchainMaintenance1FeaturesKHR.{
        pNext = chain,
        swapchainMaintenance1 = VK_TRUE,
    };
    if swapchain_maintenance chain = *features_swapchain_maintenance;

    features_device_address_commands := VkPhysicalDeviceDeviceAddressCommandsFeaturesKHR.{
        pNext = chain,
        deviceAddressCommands = VK_TRUE,
    };
    chain = *features_device_address_commands;

    features_shader_untyped_pointer := VkPhysicalDeviceShaderUntypedPointersFeaturesKHR.{
        pNext = chain,
        shaderUntypedPointers = VK_TRUE,
    };
    chain = *features_shader_untyped_pointer;

    features_unified_image_layouts := VkPhysicalDeviceUnifiedImageLayoutsFeaturesKHR.{
        pNext = chain,
        unifiedImageLayouts = VK_TRUE,
    };
    chain = *features_unified_image_layouts;

    features_descriptor_heap := VkPhysicalDeviceDescriptorHeapFeaturesEXT.{
        pNext = chain,
        descriptorHeap = VK_TRUE,
    };
    chain = *features_descriptor_heap;

    features_shader_object := VkPhysicalDeviceShaderObjectFeaturesEXT.{
        pNext = chain,
        shaderObject = VK_TRUE,
    };
    chain = *features_shader_object;

    features14 := VkPhysicalDeviceVulkan14Features.{
        pNext = chain,
        hostImageCopy = VK_TRUE,
        maintenance5 = VK_TRUE,
    };
    chain = *features14;

    features13 := VkPhysicalDeviceVulkan13Features.{
        pNext = chain,
        dynamicRendering = VK_TRUE,
        synchronization2 = VK_TRUE,
        maintenance4 = VK_TRUE,
    };
    chain = *features13;

    features12 := VkPhysicalDeviceVulkan12Features.{
        pNext                                         = chain,
        bufferDeviceAddress                           = VK_TRUE,
        descriptorIndexing                            = VK_TRUE,
        scalarBlockLayout                             = VK_TRUE,
        runtimeDescriptorArray                        = VK_TRUE,
        descriptorBindingVariableDescriptorCount      = VK_TRUE,
        descriptorBindingStorageBufferUpdateAfterBind = VK_TRUE,
        shaderFloat16                                 = VK_TRUE,
        shaderInt8                                    = VK_TRUE,
        timelineSemaphore                             = VK_TRUE,
        vulkanMemoryModel                             = VK_TRUE,
        vulkanMemoryModelDeviceScope                  = VK_TRUE,
        storageBuffer8BitAccess                       = VK_TRUE,
        storagePushConstant8                          = VK_TRUE,
    };
    chain = *features12;

    features11 := VkPhysicalDeviceVulkan11Features.{
        pNext = chain,
        storageBuffer16BitAccess = VK_TRUE,
        shaderDrawParameters = VK_TRUE,
    };
    chain = *features11;

    device_features := VkPhysicalDeviceFeatures2.{
        pNext = chain,
        features = .{
            samplerAnisotropy             = VK_TRUE,
            fillModeNonSolid              = VK_TRUE,
            shaderInt64                   = VK_TRUE, // For pointer math inside shader
            shaderInt16                   = VK_TRUE,
            independentBlend              = VK_TRUE,
            depthBiasClamp                = VK_TRUE,
            multiDrawIndirect             = VK_TRUE,
            drawIndirectFirstInstance     = VK_TRUE,
            fragmentStoresAndAtomics      = VK_TRUE,
            vertexPipelineStoresAndAtomics = VK_TRUE,
        },
    };

    device_create_info := VkDeviceCreateInfo.{
        pNext = *device_features,
        queueCreateInfoCount = 1,
        pQueueCreateInfos = *queue_create_info,
        enabledExtensionCount = xx device_extensions.count,
        ppEnabledExtensionNames = device_extensions.data,
    };

    my_device: VkDevice;
    result := check_vk(vkCreateDevice(physical_device, *device_create_info, vka, *my_device));
    return result, my_device;
}

find_memory_type_index :: (memory_type_bits: u32, required_flags: VkMemoryPropertyFlags) -> u32 {
    for 0..memory_properties.memoryTypeCount - 1 {
        type_supported := (memory_type_bits & (1 << cast(u32) it)) != 0;
        flags_match := (memory_properties.memoryTypes[it].propertyFlags & required_flags) == required_flags;

        if type_supported && flags_match {
            return cast(u32) it;
        }
    }

    return U32_MAX;
}

vulkan_allocate :: (size: u64, host_visible: bool, extra_usage: VkBufferUsageFlags = 0) -> GPU_Allocation {
    buffer_create_info := VkBufferCreateInfo.{
        size = size,
        usage = .SHADER_DEVICE_ADDRESS | .STORAGE_BUFFER | .TRANSFER_DST | .TRANSFER_SRC | .INDEX_BUFFER | .INDIRECT_BUFFER | extra_usage,
        sharingMode = .EXCLUSIVE,
    };

    buffer: VkBuffer;
    result := check_vk(vkCreateBuffer(device, *buffer_create_info, vka, *buffer));
    assert_vk(result);

    memory_requirements: VkMemoryRequirements;
    vkGetBufferMemoryRequirements(device, buffer, *memory_requirements);

    required_flags: VkMemoryPropertyFlags = .DEVICE_LOCAL;
    if host_visible required_flags |= .HOST_VISIBLE | .HOST_COHERENT;

    memory_type_index := find_memory_type_index(memory_requirements.memoryTypeBits, required_flags);
    assert(memory_type_index != U32_MAX, "no memory type for allocation");

    memory_allocate_flags := VkMemoryAllocateFlagsInfo.{
        flags = .DEVICE_ADDRESS,
    };
    allocation_info := VkMemoryAllocateInfo.{
        pNext = *memory_allocate_flags,
        allocationSize = memory_requirements.size,
        memoryTypeIndex = memory_type_index,
    };

    memory: VkDeviceMemory;
    result = check_vk(vkAllocateMemory(device, *allocation_info, vka, *memory));
    assert_vk(result);

    result = check_vk(vkBindBufferMemory(device, buffer, memory, 0));
    assert_vk(result);

    address_info := VkBufferDeviceAddressInfo.{
        buffer = buffer,
    };

    allocation: GPU_Allocation;
    allocation.gpu = vkGetBufferDeviceAddress(device, *address_info);
    allocation.size = size;
    allocation.buffer = buffer;
    allocation.memory = memory;
    allocation.is_root = true;
    allocation.host_visible = host_visible;

    if host_visible {
        result = check_vk(vkMapMemory(device, memory, 0, memory_requirements.size, 0, *allocation.cpu));
        assert_vk(result);
    }

    return allocation;
}

allocation_compare :: (a: GPU_Allocation, b: GPU_Allocation) -> bool {
    return a.buffer == b.buffer;
}

vulkan_allocator_proc :: (mode: Allocator_Mode, allocation: GPU_Allocation, allocator_data: *void) -> GPU_Allocation {
    if mode == {
    case .ALLOCATE;
        a := vulkan_allocate(allocation.size, allocation.host_visible);
        array_add(*all_gpu_allocations, a);
        return a;
    case .FREE;
        if allocation.is_root {
            vkDestroyBuffer(device, allocation.buffer, vka);
            vkFreeMemory(device, allocation.memory, vka);
            array_unordered_remove_by_value(*all_gpu_allocations, allocation, compare = allocation_compare);
        }
        return {};
    case;
        assert(false, "GPU allocator only supports ALLOCATE and FREE");
    }

    return {};
}


vulkan_free :: (allocation: GPU_Allocation) {
    if allocation.host_visible vkUnmapMemory(device, allocation.memory);
    vkDestroyBuffer(device, allocation.buffer, vka);
    vkFreeMemory(device, allocation.memory, vka);
}

to_vulkan_blend_factor :: (factor: Blend_Factor) -> VkBlendFactor {
    if factor == .ZERO return .ZERO;
    if factor == .ONE return .ONE;
    if factor == .SOURCE_COLOR return .SRC_COLOR;
    if factor == .ONE_MINUS_SOURCE_COLOR return .ONE_MINUS_SRC_COLOR;
    if factor == .DESTINATION_COLOR return .DST_COLOR;
    if factor == .ONE_MINUS_DESTINATION_COLOR return .ONE_MINUS_DST_COLOR;
    if factor == .SOURCE_ALPHA return .SRC_ALPHA;
    if factor == .ONE_MINUS_SOURCE_ALPHA return .ONE_MINUS_SRC_ALPHA;
    if factor == .DESTINATION_ALPHA return .DST_ALPHA;
    if factor == .ONE_MINUS_DESTINATION_ALPHA return .ONE_MINUS_DST_ALPHA;
    return .SRC_ALPHA_SATURATE;
}

to_vulkan_blend_op :: (op: Blend_Op) -> VkBlendOp {
    if op == .ADD return .ADD;
    if op == .SUBTRACT return .SUBTRACT;
    if op == .REVERSE_SUBTRACT return .REVERSE_SUBTRACT;
    if op == .MINIMUM return .MIN;
    return .MAX;
}

to_vulkan_compare_op :: (op: Compare_Op) -> VkCompareOp {
    return xx op; // Order matches VkCompareOp.
}

to_vulkan_stencil_op :: (op: Stencil_Op) -> VkStencilOp {
    return xx op; // Order matches VkStencilOp.
}

to_vulkan_load_op :: (op: Load_Op) -> VkAttachmentLoadOp {
    if op == .LOAD return .LOAD;
    if op == .CLEAR return .CLEAR;
    return .DONT_CARE;
}

to_vulkan_store_op :: (op: Store_Op) -> VkAttachmentStoreOp {
    if op == .STORE return .STORE;
    return .DONT_CARE;
}

to_vulkan_topology :: (primitive: Primitive_Type) -> VkPrimitiveTopology {
    if primitive == .POINT return .POINT_LIST;
    if primitive == .LINE return .LINE_LIST;
    if primitive == .LINE_STRIP return .LINE_STRIP;
    if primitive == .TRIANGLE_STRIP return .TRIANGLE_STRIP;
    return .TRIANGLE_LIST;
}

to_vulkan_stage_flags :: (stage: Stage) -> VkPipelineStageFlags2 {
    flags: VkPipelineStageFlags2;
    if stage & .TRANSFER flags |= .TRANSFER;
    if stage & .VERTEX flags |= .VERTEX_SHADER;
    if stage & .FRAGMENT flags |= .FRAGMENT_SHADER;
    if stage & .COMPUTE flags |= .COMPUTE_SHADER;
    if stage & .COLOR_OUTPUT flags |= .COLOR_ATTACHMENT_OUTPUT;
    if stage & .HOST flags |= .HOST;
    if stage & .INDIRECT flags |= .DRAW_INDIRECT;
    if stage & .INDEX_INPUT flags |= .INDEX_INPUT;
    if stage & .DEPTH_STENCIL_TESTS flags |= .EARLY_FRAGMENT_TESTS | .LATE_FRAGMENT_TESTS;
    if stage & .MESH flags |= .MESH_SHADER_EXT;
    if stage & .ALL_COMMANDS flags |= .ALL_COMMANDS;
    if flags == 0 flags = .NONE;
    return flags;
}

to_vulkan_access_flags :: (access: Access) -> VkAccessFlags2 {
    flags: VkAccessFlags2;
    if access & .TRANSFER_READ flags |= .TRANSFER_READ;
    if access & .TRANSFER_WRITE flags |= .TRANSFER_WRITE;
    if access & .SHADER_READ flags |= .SHADER_READ;
    if access & .SHADER_WRITE flags |= .SHADER_WRITE;
    if access & .COLOR_READ flags |= .COLOR_ATTACHMENT_READ;
    if access & .COLOR_WRITE flags |= .COLOR_ATTACHMENT_WRITE;
    if access & .DEPTH_STENCIL_READ flags |= .DEPTH_STENCIL_ATTACHMENT_READ;
    if access & .DEPTH_STENCIL_WRITE flags |= .DEPTH_STENCIL_ATTACHMENT_WRITE;
    if access & .INDIRECT_READ flags |= .INDIRECT_COMMAND_READ;
    if access & .INDEX_READ flags |= .INDEX_READ;
    if access & .HOST_READ flags |= .HOST_READ;
    if access & .DESCRIPTOR_READ flags |= .MEMORY_READ; // No descriptor-heap-read access bit in the binding yet.
    if flags == 0 flags = .NONE;
    return flags;
}

to_vulkan_aspect :: (format: Format) -> VkImageAspectFlags {
    if is_depth_format(format) && is_stencil_format(format) return .DEPTH | .STENCIL;
    if is_depth_format(format) return .DEPTH;
    if is_stencil_format(format) return .STENCIL;
    return .COLOR;
}

to_vulkan_image_create_info :: (desc: Texture_Desc) -> VkImageCreateInfo {
    usage: VkImageUsageFlags;
    if desc.usage & .SAMPLED usage |= .SAMPLED;
    if desc.usage & .STORAGE usage |= .STORAGE;
    if desc.usage & .COLOR_ATTACHMENT usage |= .COLOR_ATTACHMENT;
    if desc.usage & .DEPTH_STENCIL_ATTACHMENT usage |= .DEPTH_STENCIL_ATTACHMENT;
    if desc.usage & .TRANSFER_SOURCE usage |= .TRANSFER_SRC;
    if desc.usage & .TRANSFER_DESTINATION usage |= .TRANSFER_DST;

    image_type := VkImageType.e2D;
    if desc.type == .ONE_D image_type = .e1D;
    if desc.type == .THREE_D image_type = .e3D;

    flags: VkImageCreateFlags;
    if desc.type == .CUBE || desc.type == .CUBE_ARRAY flags |= .CUBE_COMPATIBLE;
    if desc.mutable_format flags |= .MUTABLE_FORMAT;

    return .{
        flags = flags,
        imageType = image_type,
        format = xx desc.format,
        extent = .{desc.extent.x, desc.extent.y, desc.extent.z},
        mipLevels = desc.mip_levels,
        arrayLayers = desc.layer_count,
        samples = .e1,
        tiling = .OPTIMAL,
        usage = usage,
        sharingMode = .EXCLUSIVE,
        initialLayout = .UNDEFINED,
    };
}

to_vulkan_image_view_create_info :: (texture: Texture, desc: Texture_Descriptor_Desc) -> VkImageViewCreateInfo {
    format := desc.format;
    if format == .UNDEFINED format = texture.format;

    aspect_mask: VkImageAspectFlags = .COLOR;
    if desc.aspect == .DEPTH aspect_mask = .DEPTH;
    if desc.aspect == .STENCIL aspect_mask = .STENCIL;
    if desc.aspect == .AUTOMATIC {
        // Depth before stencil, matching the Metal backend.
        if is_depth_format(format) aspect_mask = .DEPTH;
        else if is_stencil_format(format) aspect_mask = .STENCIL;
    }

    mip_count := desc.mip_count;
    if mip_count == 0 mip_count = texture.mip_levels - desc.base_mip;
    layer_count := desc.layer_count;
    if layer_count == 0 layer_count = texture.layer_count - desc.base_layer;

    view_type := VkImageViewType.e2D;
    if texture.type == .ONE_D view_type = .e1D;
    if texture.type == .THREE_D view_type = .e3D;
    if texture.type == .CUBE view_type = .CUBE;
    if texture.type == .TWO_D_ARRAY view_type = .e2D_ARRAY;
    if texture.type == .CUBE_ARRAY view_type = .CUBE_ARRAY;

    return .{
        image = texture.image,
        viewType = view_type,
        format = xx format,
        subresourceRange = .{
            aspectMask = aspect_mask,
            baseMipLevel = desc.base_mip,
            levelCount = mip_count,
            baseArrayLayer = desc.base_layer,
            layerCount = layer_count,
        },
    };
}

is_depth_format :: (format: Format) -> bool {
    return format == .D16_UNORM || format == .D32_FLOAT || format == .D32_S8_FLOAT;
}

is_stencil_format :: (format: Format) -> bool {
    return format == .S8_UINT || format == .D32_S8_FLOAT;
}

to_vulkan_sampler_create_info :: (desc: Sampler_Desc) -> VkSamplerCreateInfo {
    to_filter :: (filter: Filter) -> VkFilter {
        return ifx filter == .NEAREST then .NEAREST else .LINEAR;
    }
    to_address_mode :: (mode: Address_Mode) -> VkSamplerAddressMode {
        if mode == .REPEAT return .REPEAT;
        if mode == .MIRRORED_REPEAT return .MIRRORED_REPEAT;
        return .CLAMP_TO_EDGE;
    }

    return .{
        magFilter = to_filter(desc.mag_filter),
        minFilter = to_filter(desc.min_filter),
        mipmapMode = ifx desc.mip_filter == .NEAREST then .NEAREST else .LINEAR,
        addressModeU = to_address_mode(desc.address_u),
        addressModeV = to_address_mode(desc.address_v),
        addressModeW = to_address_mode(desc.address_w),
        anisotropyEnable = xx desc.anisotropic,
        maxAnisotropy = 4.0,
        compareEnable = xx desc.compare_enabled,
        compareOp = xx desc.compare,
        minLod = 0.0,
        maxLod = VK_LOD_CLAMP_NONE,
    };
}



// Builds (or rebuilds, when swapchain.vk is the old swapchain)
// the images/views/semaphores for an existing surface.
build_swapchain :: (swapchain: *Swapchain) {
    capabilities: VkSurfaceCapabilitiesKHR;
    result := check_vk(vkGetPhysicalDeviceSurfaceCapabilitiesKHR(physical_device, swapchain.surface, *capabilities));
    assert_vk(result);

    result=, formats := vkGetPhysicalDeviceSurfaceFormatsKHR(physical_device, swapchain.surface,, temp);
    assert_vk(check_vk(result));
    format := formats[0];
    for formats {
        if it.format == .B8G8R8A8_UNORM && it.colorSpace == .SRGB_NONLINEAR {
            format = it;
            break;
        }
    }

    result=, present_modes := vkGetPhysicalDeviceSurfacePresentModesKHR(physical_device, swapchain.surface,, temp);
    assert_vk(check_vk(result));
    present_mode := VkPresentModeKHR.FIFO;
    for present_modes {
        if it == .MAILBOX {
            present_mode = it;
            break;
        }
    }

    image_count := capabilities.minImageCount + 1;
    if capabilities.maxImageCount > 0 && image_count > capabilities.maxImageCount {
        image_count = capabilities.maxImageCount;
    }

    // Swapchain extent is framebuffer pixels, not logical.
    extent := get_window_pixel_extent(swapchain.window);
    swapchain_extent := VkExtent2D.{extent.x, extent.y};
    if capabilities.currentExtent.width != U32_MAX {
        swapchain_extent = capabilities.currentExtent;
    }
    swapchain_extent.width = clamp(swapchain_extent.width, capabilities.minImageExtent.width, capabilities.maxImageExtent.width);
    swapchain_extent.height = clamp(swapchain_extent.height, capabilities.minImageExtent.height, capabilities.maxImageExtent.height);

    create_info := VkSwapchainCreateInfoKHR.{
        surface = swapchain.surface,
        minImageCount = image_count,
        imageFormat = format.format,
        imageColorSpace = format.colorSpace,
        imageExtent = swapchain_extent,
        imageArrayLayers = 1,
        imageUsage = .COLOR_ATTACHMENT | .TRANSFER_DST | .STORAGE,
        imageSharingMode = .EXCLUSIVE,
        preTransform = capabilities.currentTransform,
        compositeAlpha = .OPAQUE,
        presentMode = present_mode,
        clipped = VK_TRUE,
        oldSwapchain = swapchain.vk,
    };

    old_swapchain := swapchain.vk;
    result = check_vk(vkCreateSwapchainKHR(device, *create_info, vka, *swapchain.vk));
    assert_vk(result);
    if old_swapchain vkDestroySwapchainKHR(device, old_swapchain, vka);

    swapchain.format = xx format.format;
    swapchain.extent = swapchain_extent;

    result = check_vk(vkGetSwapchainImagesKHR(device, swapchain.vk, *swapchain.image_count, null));
    assert_vk(result);
    assert(swapchain.image_count <= MAX_SWAPCHAIN_IMAGES,
           "swapchain image count % exceeds MAX_SWAPCHAIN_IMAGES, raise it", swapchain.image_count);
    result = check_vk(vkGetSwapchainImagesKHR(device, swapchain.vk, *swapchain.image_count, *swapchain.images[0]));
    assert_vk(result);

    for 0..swapchain.image_count - 1 {
        view_create_info := VkImageViewCreateInfo.{
            image = swapchain.images[it],
            viewType = .e2D,
            format = format.format,
            subresourceRange = .{
                aspectMask = .COLOR,
                levelCount = 1,
                layerCount = 1,
            },
        };
        result = check_vk(vkCreateImageView(device, *view_create_info, vka, *swapchain.views[it]));
        assert_vk(result);
    }

    semaphore_create_info: VkSemaphoreCreateInfo;
    fence_create_info := VkFenceCreateInfo.{
        flags = .SIGNALED,
    };
    for 0..swapchain.image_count - 1 {
        result = check_vk(vkCreateSemaphore(device, *semaphore_create_info, vka, *swapchain.acquire_semaphores[it]));
        assert_vk(result);
        result = check_vk(vkCreateSemaphore(device, *semaphore_create_info, vka, *swapchain.present_semaphores[it]));
        assert_vk(result);
        result = check_vk(vkCreateFence(device, *fence_create_info, vka, *swapchain.present_fences[it]));
        assert_vk(result);
    }
    swapchain.frame_index = 0;
}

destroy_swapchain_images :: (swapchain: *Swapchain) {
    for 0..swapchain.image_count - 1 {
        vkDestroyImageView(device, swapchain.views[it], vka);
        vkDestroySemaphore(device, swapchain.acquire_semaphores[it], vka);
        vkDestroySemaphore(device, swapchain.present_semaphores[it], vka);
        vkDestroyFence(device, swapchain.present_fences[it], vka);
    }
}

recreate_swapchain :: (swapchain: *Swapchain) {
    vkDeviceWaitIdle(device);

    old := swapchain.*;
    swapchain.* = .{window = old.window, surface = old.surface};
    swapchain.vk = old.vk; // Passed as oldSwapchain, destroyed inside.
    build_swapchain(swapchain);

    destroy_swapchain_images(*old);
}

vkGetInstanceProcAddr_foreign :: (instance: VkInstance, pName: *u8) -> PFN_vkVoidFunction #c_call #foreign vulkan_lib "vkGetInstanceProcAddr";
vulkan_lib :: #library,system "libvulkan";

#import "Vulkan";
Compiler :: #import "Compiler";
