package main

import "core:fmt"
import "core:os"
import "core:math/rand"
import "core:slice"
import "core:math"

Cache_Buffer :: struct {
    address : Address,
    sector  : Sector,
}

CacheLRU :: struct {
    // short term
    lhs : [dynamic]Cache_Buffer,
    // long term
    rhs : [dynamic]Cache_Buffer,

    size_total : int,
    size_rhs   : int,
}

cache_make :: proc (totalSize, ltSize : int) -> CacheLRU {
    assert(totalSize >= 2)
    assert(ltSize < totalSize)

    cache := CacheLRU{
        size_total = totalSize,
        size_rhs   = ltSize,
    }

    return cache
}

cache_delete :: proc (cache : ^CacheLRU) {
    delete(cache.lhs)
    delete(cache.rhs)
}

cache_add :: proc (cache : ^CacheLRU, buffer : Cache_Buffer) {
    inject_at(&cache.lhs, 0, buffer)

    if len(cache.lhs) + len(cache.rhs) > cache.size_total {
        li := len(cache.lhs) - 1
        ordered_remove(&cache.lhs, li)
    }
}

cache_evict :: proc (cache : ^CacheLRU, address : Address) {
    for i := 0; i < len(cache.lhs); i += 1 {
        if cache.lhs[i].address == address {
            ordered_remove(&cache.lhs, i)
            i -= 1
        }
    }

    for i := 0; i < len(cache.rhs); i += 1 {
        if cache.rhs[i].address == address {
            ordered_remove(&cache.rhs, i)
            i -= 1
        }
    }
}

cache_tryRetrieve :: proc (cache : ^CacheLRU, address : Address) -> (buffer : Cache_Buffer, ok : bool = false) {
    if address == ADDRESS_NULL { return }

    for buf, i in cache.lhs {
        if buf.address != address { continue }
        buffer = buf
        ordered_remove(&cache.lhs, i)
        ok = true
        break
    }

    for buf, i in cache.rhs {
        if ok { break }
        if buf.address != address { continue }
        buffer = buf
        ordered_remove(&cache.rhs, i)
        ok = true
        break
    }

    if ok {
        inject_at(&cache.rhs, 0, buffer)

        if len(cache.rhs) > cache.size_rhs {
            ri := len(cache.rhs) - 1

            movedBuffer := cache.rhs[ri]
            ordered_remove(&cache.rhs, ri)
            inject_at(&cache.lhs, 0, movedBuffer)

            if len(cache.lhs) + len(cache.rhs) > cache.size_total {
                li := len(cache.lhs) - 1
                ordered_remove(&cache.lhs, li)
            }
        }
    }

    return
}

cache_print :: proc (cache : CacheLRU) {
    for buf in cache.lhs {
        fmt.printf("%v ", buf.address)
    }

    fmt.print("| ")

    for buf in cache.rhs {
        fmt.printf("%v ", buf.address)
    }

    for _ in 0 ..< (len(cache.rhs) - cache.size_rhs) {
        fmt.printf("- ")
    }

    fmt.println()
}
