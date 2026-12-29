// This is inspired by Ginger Bill's virtual memory article.
// https://www.gingerbill.org/article/2026/12/11/memory-allocation-strategies-008/

// Flat_Pool under the hood is exactly this.

Virtual_Memory_Access :: enum {
    NONE;
    READ;
    READ_WRITE;
}

Virtual_Memory_Info :: struct {
    page_size:   s64;
    granularity: s64;
}

// virtual_memory_reserve :: (size: s64) -> *void
// virtual_memory_commit  :: (ptr: *void, size: s64) -> bool
// virtual_memory_decommit :: (ptr: *void, size: s64)
// virtual_memory_release :: (ptr: *void, size: s64) -> bool
// virtual_memory_protect :: (ptr: *void, size: s64, access: Virtual_Memory_Access) -> bool
// virtual_memory_info :: () -> Virtual_Memory_Info

// This is exactly Align in Flat_Pool, we hand the align responsibility to user.
virtual_memory_round_up :: inline (n: $T, $$ PAGE_SIZE: s64) -> T {
    return (n + PAGE_SIZE-1) & ~(PAGE_SIZE-1);
}

#if OS == .WINDOWS {
    W :: #import "Windows";
    virtual_memory_reserve :: (size: s64) -> *void {
        return W.VirtualAlloc(null, cast(u64) size, W.MEM_RESERVE, W.PAGE_NOACCESS);
    }

    virtual_memory_commit  :: (ptr: *void, size: s64) -> bool {
        return W.VirtualAlloc(ptr, cast(u64) size, W.MEM_COMMIT, W.PAGE_READWRITE) != null;
    }

    virtual_memory_decommit :: (ptr: *void, size: s64) {
        W.VirtualFree(ptr, cast(u64) size, W.MEM_DECOMMIT);
    }

    virtual_memory_release :: (ptr: *void, size: s64) -> bool {
        // Windows always releases the whole reservation, and wants a size of 0.
        return W.VirtualFree(ptr, 0, W.MEM_RELEASE) != 0;
    }

    virtual_memory_protect :: (ptr: *void, size: s64, access: Virtual_Memory_Access) -> bool {
        protect: u32 = W.PAGE_NOACCESS;
        if access == .READ       protect = W.PAGE_READONLY;
        if access == .READ_WRITE protect = W.PAGE_READWRITE;
        old_protect: u32;
        return W.VirtualProtect(ptr, cast(u64) size, protect, *old_protect) != 0;
    }

    virtual_memory_info :: () -> Virtual_Memory_Info {
        info: Virtual_Memory_Info;
        system_info: W.SYSTEM_INFO;
        W.GetSystemInfo(*system_info);
        info.page_size   = xx system_info.dwPageSize;
        info.granularity = xx system_info.dwAllocationGranularity;
        return info;
    }
} else #if OS == .LINUX || OS == .MACOS {
    P :: #import "POSIX";

    virtual_memory_reserve :: (size: s64) -> *void {
        ptr := P.mmap(null, cast(u64) size, P.PROT_NONE,
                    P.MAP_PRIVATE | P.MAP_ANONYMOUS | P.MAP_NORESERVE, -1, 0);
        if ptr == P.MAP_FAILED return null;
        return ptr;
    }

    virtual_memory_commit :: (ptr: *void, size: s64) -> bool {
        return P.mprotect(ptr, cast(u64) size, P.PROT_READ | P.PROT_WRITE) == 0;
    }

    virtual_memory_decommit :: (ptr: *void, size: s64) {
        // Not mprotect(PROT_NONE): that keeps the pages and the commit charge.
        P.mmap(ptr, cast(u64) size, P.PROT_NONE,
             P.MAP_PRIVATE | P.MAP_ANONYMOUS | P.MAP_NORESERVE | P.MAP_FIXED, -1, 0);
    }

    virtual_memory_release :: (ptr: *void, size: s64) -> bool {
        return P.munmap(ptr, cast(u64) size) == 0;
    }

    virtual_memory_protect :: (ptr: *void, size: s64, access: Virtual_Memory_Access) -> bool {
        prot: s32 = P.PROT_NONE;
        if access == .READ       prot = P.PROT_READ;
        if access == .READ_WRITE prot = P.PROT_READ | P.PROT_WRITE;
        return P.mprotect(ptr, cast(u64) size, prot) == 0;
    }

    virtual_memory_info :: () -> Virtual_Memory_Info {
        info: Virtual_Memory_Info;
        info.page_size   = P.sysconf(P._SC_PAGESIZE);
        info.granularity = info.page_size;
        return info;
    }
} else {
    #assert "Unsupported OS";
}
