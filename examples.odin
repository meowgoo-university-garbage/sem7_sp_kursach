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

example_enqueue :: proc (sch : ^Scheduler, track : u32) {
    dp := DrivePosition{ track = track }
    sch_enqueue(sch, Request{ address = Address(dp) })
}

example_next :: proc (sch : ^Scheduler) -> (track : u32, ok : bool) {
    req := sch_next(sch) or_return
    track, ok = (cast(DrivePosition)req.address).track, true
    return
}

example_sch_fifo :: proc () {
    sch := SchedulerFIFO{
        type = .FIFO,
    }

    example_enqueue(&sch, 3)
    example_enqueue(&sch, 1)
    example_enqueue(&sch, 4)

    fmt.println(example_next(&sch))

    example_enqueue(&sch, 1)
    example_enqueue(&sch, 5)

    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))

    example_enqueue(&sch, 9)
    example_enqueue(&sch, 2)
    example_enqueue(&sch, 6)

    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
}

example_sch_look :: proc () {
    sch := SchedulerLOOK{
        type = .LOOK,
        repeats_max = 99999,
        trackCount = 100,
    }


    example_enqueue(&sch, 2)
    example_enqueue(&sch, 3)
    example_enqueue(&sch, 4)
    example_enqueue(&sch, 1)

    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))

    example_enqueue(&sch, 2)
    example_enqueue(&sch, 7)
    example_enqueue(&sch, 3)
    example_enqueue(&sch, 9)

    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
}

example_sch_look_repeat :: proc () {
    sch := SchedulerLOOK{
        type = .LOOK,
        repeats_max = 1,
        trackCount = 100,
    }


    example_enqueue(&sch, 2)
    example_enqueue(&sch, 3)
    example_enqueue(&sch, 3)
    example_enqueue(&sch, 1)

    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))

    example_enqueue(&sch, 3)
    example_enqueue(&sch, 7)
    example_enqueue(&sch, 5)

    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))

    example_enqueue(&sch, 6)

    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
}




example_sch_nlook :: proc () {
    sch := SchedulerNLOOK{
        type = .NLOOK,
        repeats_max = 99999,
        trackCount = 100,
        maxQueueLen = 3,
    }


    example_enqueue(&sch, 2)
    example_enqueue(&sch, 3)
    example_enqueue(&sch, 4)
    example_enqueue(&sch, 1)
    example_enqueue(&sch, 7)

    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))

    example_enqueue(&sch, 2)
    example_enqueue(&sch, 3)
    example_enqueue(&sch, 9)

    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
    fmt.println(example_next(&sch))
}
