/*
 * e2e-lavapipe-layer: TEST-ONLY Vulkan layer that lets Vibeshine's Linux PyroWave encoder run on
 * Mesa lavapipe (CPU Vulkan) in the GPU-less e2e host container (tools/e2e, docs/E2E.md).
 *
 * Why: Vibeshine (src/platform/linux/pyrowave_core.cpp, core_t::impl_t::init) only accepts a
 * Vulkan device that (a) is not VK_PHYSICAL_DEVICE_TYPE_CPU and (b) reports, through
 * VkPhysicalDeviceDrmPropertiesEXT, the render/primary node of the capture render device
 * (`adapter_name`, else /dev/dri/renderD128) — which must stat() as a character device.
 * The e2e host is built from Vibeshine's official release package, so instead of patching and
 * rebuilding Vibeshine (CUDA, WebRTC, ... tens of minutes) this layer changes what the device
 * reports:
 *   - deviceType CPU -> INTEGRATED_GPU (vkGetPhysicalDeviceProperties / ...2 / ...2KHR);
 *   - VkPhysicalDeviceDrmPropertiesEXT: hasRender = VK_TRUE, renderMajor/Minor = st_rdev of
 *     $VIBESHINE_E2E_RENDER_NODE (default /dev/null, a char device every container has; the
 *     entrypoint sets `adapter_name = /dev/null` to match).
 * Nothing else is touched. Frames still come from Vibeshine's x11 (RAM) capture path, which
 * uploads the pixels into the Vulkan device (core_t source.pixels), exactly like its probe does.
 *
 * Activation: an implicit layer (e2e-lavapipe-layer.json) with
 * enable_environment VIBESHINE_E2E_ALLOW_CPU_VULKAN=1, so it is inert unless a test asks for it.
 * Single-ICD, test-only: the next-layer pointers are kept globally (one instance chain).
 */
#include <vulkan/vulkan.h>
#include <vulkan/vk_layer.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>

#define EXPORT __attribute__((visibility("default")))

static PFN_vkGetInstanceProcAddr next_gipa;
static PFN_vkGetDeviceProcAddr next_gdpa;
static PFN_vkGetPhysicalDeviceProperties next_props;
static PFN_vkGetPhysicalDeviceProperties2 next_props2;
static PFN_vkGetPhysicalDeviceProperties2 next_props2_khr;

static void fake(VkPhysicalDeviceProperties *p, void *chain) {
    if (p->deviceType != VK_PHYSICAL_DEVICE_TYPE_CPU) {
        return;  /* only ever rewrite the software device */
    }
    p->deviceType = VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU;
    for (VkBaseOutStructure *s = chain; s; s = s->pNext) {
        if (s->sType == VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRM_PROPERTIES_EXT) {
            VkPhysicalDeviceDrmPropertiesEXT *drm = (VkPhysicalDeviceDrmPropertiesEXT *) s;
            const char *node = getenv("VIBESHINE_E2E_RENDER_NODE");
            struct stat st;
            if (stat(node && *node ? node : "/dev/null", &st) == 0 && S_ISCHR(st.st_mode)) {
                drm->hasRender = VK_TRUE;
                drm->renderMajor = major(st.st_rdev);
                drm->renderMinor = minor(st.st_rdev);
            }
        }
    }
}

static VKAPI_ATTR void VKAPI_CALL layer_props(VkPhysicalDevice gpu, VkPhysicalDeviceProperties *p) {
    next_props(gpu, p);
    fake(p, NULL);
}

static VKAPI_ATTR void VKAPI_CALL layer_props2(VkPhysicalDevice gpu, VkPhysicalDeviceProperties2 *p) {
    next_props2(gpu, p);
    fake(&p->properties, p->pNext);
}

static VKAPI_ATTR void VKAPI_CALL layer_props2_khr(VkPhysicalDevice gpu, VkPhysicalDeviceProperties2 *p) {
    (next_props2_khr ? next_props2_khr : next_props2)(gpu, p);
    fake(&p->properties, p->pNext);
}

static VKAPI_ATTR VkResult VKAPI_CALL layer_create_instance(const VkInstanceCreateInfo *ci,
                                                             const VkAllocationCallbacks *alloc,
                                                             VkInstance *out) {
    VkLayerInstanceCreateInfo *link = (VkLayerInstanceCreateInfo *) ci->pNext;
    while (link && !(link->sType == VK_STRUCTURE_TYPE_LOADER_INSTANCE_CREATE_INFO && link->function == VK_LAYER_LINK_INFO)) {
        link = (VkLayerInstanceCreateInfo *) link->pNext;
    }
    if (!link) {
        return VK_ERROR_INITIALIZATION_FAILED;
    }
    next_gipa = link->u.pLayerInfo->pfnNextGetInstanceProcAddr;
    link->u.pLayerInfo = link->u.pLayerInfo->pNext;
    PFN_vkCreateInstance create = (PFN_vkCreateInstance) next_gipa(VK_NULL_HANDLE, "vkCreateInstance");
    VkResult r = create(ci, alloc, out);
    if (r == VK_SUCCESS) {
        next_props = (PFN_vkGetPhysicalDeviceProperties) next_gipa(*out, "vkGetPhysicalDeviceProperties");
        next_props2 = (PFN_vkGetPhysicalDeviceProperties2) next_gipa(*out, "vkGetPhysicalDeviceProperties2");
        next_props2_khr = (PFN_vkGetPhysicalDeviceProperties2) next_gipa(*out, "vkGetPhysicalDeviceProperties2KHR");
        if (getenv("VIBESHINE_E2E_LAYER_VERBOSE")) {
            fprintf(stderr, "e2e-lavapipe-layer: active (CPU Vulkan devices reported as integrated GPUs)\n");
        }
    }
    return r;
}

static VKAPI_ATTR VkResult VKAPI_CALL layer_create_device(VkPhysicalDevice gpu, const VkDeviceCreateInfo *ci,
                                                           const VkAllocationCallbacks *alloc, VkDevice *out) {
    VkLayerDeviceCreateInfo *link = (VkLayerDeviceCreateInfo *) ci->pNext;
    while (link && !(link->sType == VK_STRUCTURE_TYPE_LOADER_DEVICE_CREATE_INFO && link->function == VK_LAYER_LINK_INFO)) {
        link = (VkLayerDeviceCreateInfo *) link->pNext;
    }
    if (!link) {
        return VK_ERROR_INITIALIZATION_FAILED;
    }
    PFN_vkGetInstanceProcAddr gipa = link->u.pLayerInfo->pfnNextGetInstanceProcAddr;
    next_gdpa = link->u.pLayerInfo->pfnNextGetDeviceProcAddr;
    link->u.pLayerInfo = link->u.pLayerInfo->pNext;
    PFN_vkCreateDevice create = (PFN_vkCreateDevice) gipa(VK_NULL_HANDLE, "vkCreateDevice");
    return create(gpu, ci, alloc, out);
}

EXPORT VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL e2e_GetDeviceProcAddr(VkDevice dev, const char *name) {
    return next_gdpa ? next_gdpa(dev, name) : NULL;
}

EXPORT VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL e2e_GetInstanceProcAddr(VkInstance inst, const char *name) {
    if (!strcmp(name, "vkGetInstanceProcAddr")) return (PFN_vkVoidFunction) e2e_GetInstanceProcAddr;
    if (!strcmp(name, "vkGetDeviceProcAddr")) return (PFN_vkVoidFunction) e2e_GetDeviceProcAddr;
    if (!strcmp(name, "vkCreateInstance")) return (PFN_vkVoidFunction) layer_create_instance;
    if (!strcmp(name, "vkCreateDevice")) return (PFN_vkVoidFunction) layer_create_device;
    if (!strcmp(name, "vkGetPhysicalDeviceProperties")) return (PFN_vkVoidFunction) layer_props;
    if (!strcmp(name, "vkGetPhysicalDeviceProperties2")) return (PFN_vkVoidFunction) layer_props2;
    if (!strcmp(name, "vkGetPhysicalDeviceProperties2KHR")) return (PFN_vkVoidFunction) layer_props2_khr;
    return next_gipa ? next_gipa(inst, name) : NULL;
}

EXPORT VKAPI_ATTR VkResult VKAPI_CALL vkNegotiateLoaderLayerInterfaceVersion(VkNegotiateLayerInterface *v) {
    if (v->loaderLayerInterfaceVersion < 2) {
        return VK_ERROR_INITIALIZATION_FAILED;
    }
    v->loaderLayerInterfaceVersion = 2;
    v->pfnGetInstanceProcAddr = e2e_GetInstanceProcAddr;
    v->pfnGetDeviceProcAddr = e2e_GetDeviceProcAddr;
    v->pfnGetPhysicalDeviceProcAddr = NULL;
    return VK_SUCCESS;
}
