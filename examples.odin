package main

import "core:fmt"
import "core:os"
import "core:math/rand"
import "core:slice"
import "core:math"

example_cache :: proc () {
    cache := cache_make(10, 2)
    defer cache_delete(&cache)

    data : Cache_Buffer
    ok   : bool

    cache_add(&cache, Cache_Buffer{ address = 1 })
    cache_print(cache)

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

example_sch_look :: proc () {
    sch_backing := SchedulerLOOK{
        type = .LOOK,
        repeats_max = 99999,
        trackCount = 100,
    }

    sch := cast(^Scheduler)&sch_backing

    enqueue :: proc (sch : ^Scheduler, track : u32) {
        dp := DrivePosition{ track = track }
        sch_enqueue(sch, Request{ address = Address(dp) })
    }

    next :: proc (sch : ^Scheduler) -> (track : u32, ok : bool) {
        req := sch_next(sch) or_return
        track, ok = (cast(DrivePosition)req.address).track, true
        return
    }

    enqueue(sch, 2)
    enqueue(sch, 3)
    enqueue(sch, 4)
    enqueue(sch, 1)

    fmt.println(next(sch))
    fmt.println(next(sch))
    fmt.println(next(sch))
    fmt.println(next(sch))

    enqueue(sch, 2)
    enqueue(sch, 7)
    enqueue(sch, 3)
    enqueue(sch, 9)

    fmt.println(next(sch))
    fmt.println(next(sch))
    fmt.println(next(sch))
    fmt.println(next(sch))
}
