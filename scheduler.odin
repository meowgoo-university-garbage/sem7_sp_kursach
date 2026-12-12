package main

import "core:fmt"
import "core:os"
import "core:math/rand"
import "core:slice"
import "core:math"

Request :: struct {
    address  : Address,
    syscall  : SyscallType,
    pid      : int,
    data     : Sector,
}

SchedulerType :: enum { FIFO, LOOK, NLOOK }
Scheduler :: struct {
    type : SchedulerType
}

SchedulerFIFO :: struct {
    using base : Scheduler,
    queue : [dynamic]Request,
}

SchedulerLOOK :: struct {
    using base : Scheduler,
    // TODO
}

SchedulerNLOOK :: struct {
    using base : Scheduler,
    // TODO
}

sch_enqueue_fifo :: proc (sch : ^SchedulerFIFO, req : Request) {
    append(&sch.queue, req)
}

sch_next_fifo :: proc (sch : ^SchedulerFIFO) -> (req : Request, ok : bool) {
    (len(sch.queue) > 0) or_return
    req, ok = sch.queue[0], true
    ordered_remove(&sch.queue, 0)
    return
}

sch_enqueue :: proc (sch : ^Scheduler, req : Request) {
    switch sch.type {
    case .FIFO: sch_enqueue_fifo(cast(^SchedulerFIFO)sch, req)
    case .LOOK:
    case .NLOOK:
    }
}

sch_next :: proc (sch : ^Scheduler) -> (Request, bool) {
    switch sch.type {
    case .FIFO: return sch_next_fifo(cast(^SchedulerFIFO)sch)
    case .LOOK:
    case .NLOOK:
    }

    panic("bad")
}
