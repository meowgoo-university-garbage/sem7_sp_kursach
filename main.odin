package main

import "core:fmt"

// NOTE: My group number is 2, therefore my task is
// (2 % 4) + 1 = 2 + 1 = 3
//
// 3: LRU with 2 segments, FIFO, LOOK, FLOOK

COUNT_SECTOR            :: 500
COUNT_TRACK             :: 10000
COUNT_BUFFER            :: 10

TIME_SWITCH_TRACK       :: 0.5
TIME_RESET_TRACK        :: 10

DRIVE_RPM               :: 7500
TIME_ROTATION_FULL      :: (1.0 / DRIVE_RPM) * 60 * 1000

// NOTE: I'm assuming that as we spin we don't need to stop
// to read a sector, so essentially we rotate up to the sector,
// and we simultaneously rotate and read, so that by the time
// the sector has been read we have advanced by one sector.
TIME_ROTATION_SECTOR    :: TIME_ROTATION_FULL / COUNT_SECTOR

TIME_SYSCALL_READ       :: 0.15
TIME_SYSCALL_WRITE      :: 0.15
TIME_INTERRUPT          :: 0.05
TIME_SCHEDULER_QUANT    :: 20
TIME_PROCESS_READ       :: 7
TIME_PROCESS_WRITE      :: 7

Address :: distinct u64
ADDRESS_NULL :: Address(0)

Sector :: struct {
    data : [1]u8,
}

Track :: struct {
    sectors  : [COUNT_SECTOR]Sector,
}

Drive :: struct {
    tracks : []Track,
    headPos : int,
}

Cache_Buffer :: struct {
    address : Address,
    sector  : Sector,
}

// Cache_Segment :: struct {
//     buffers : QQ(Cache_Buffer),
// }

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

cache_add :: proc (cache : ^CacheLRU, buffer : Cache_Buffer) {
    inject_at(&cache.lhs, 0, buffer)

    if len(cache.lhs) + len(cache.rhs) > cache.size_total {
        li := len(cache.lhs) - 1
        ordered_remove(&cache.lhs, li)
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

makeDrive :: proc (trackCount : int) -> Drive {
    drive := Drive{
        tracks  = make([]Track, trackCount),
        headPos = 0
    }

    return drive
}

deleteDrive :: proc (drive : Drive) {
    delete(drive.tracks)
}

main :: proc () {
    cache := cache_make(10, 2)

    cache_add(&cache, Cache_Buffer{ address = 1 })
    cache_print(cache)

    data : Cache_Buffer
    ok : bool

    data, ok = cache_tryRetrieve(&cache, 1)
    cache_print(cache)

    cache_add(&cache, Cache_Buffer{ address = 3 })
    cache_print(cache)

    cache_add(&cache, Cache_Buffer{ address = 5 })
    cache_print(cache)

    data, ok = cache_tryRetrieve(&cache, 3)
    cache_print(cache)

    data, ok = cache_tryRetrieve(&cache, 1)
    cache_print(cache)

    data, ok = cache_tryRetrieve(&cache, 5)
    cache_print(cache)
}
