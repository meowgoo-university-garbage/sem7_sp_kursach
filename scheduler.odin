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
    queue : [dynamic]Request,
    lastTrack : int,
    directionDecreasing : bool,
    repeats_already : int,
    repeats_max : int,

    trackCount : int,
}

SchedulerNLOOK :: struct {
    using base : Scheduler,
    queues : [dynamic][dynamic]Request,
    lastTrack : int,
    directionDecreasing : bool,
    repeats_already : int,
    repeats_max : int,

    trackCount : int,
    maxQueueLen : int,
}

sch_enqueue_nlook :: proc (sch : ^SchedulerNLOOK, req : Request) {
    if len(sch.queues) == 0 || len(sch.queues[len(sch.queues) - 1]) >= sch.maxQueueLen {
        append(&sch.queues, {})
    }

    append(&sch.queues[len(sch.queues) - 1], req)
}

sch_next_nlook :: proc (sch : ^SchedulerNLOOK) -> (req : Request, ok : bool) {
    for len(sch.queues) > 0 {
        if len(sch.queues[0]) == 0 {
            ordered_remove(&sch.queues, 0)
        }
        else {
            break
        }
    }

    (len(sch.queues) > 0) or_return
    return sch_next_look_internal(&sch.queues[0], sch.repeats_max, &sch.repeats_already, &sch.lastTrack, &sch.directionDecreasing, sch.trackCount)
}

sch_enqueue_look :: proc (sch : ^SchedulerLOOK, req : Request) {
    append(&sch.queue, req)
}

sch_next_look :: proc (sch : ^SchedulerLOOK) -> (req : Request, ok : bool) {
    return sch_next_look_internal(&sch.queue, sch.repeats_max, &sch.repeats_already, &sch.lastTrack, &sch.directionDecreasing, sch.trackCount)
}

sch_next_look_internal :: proc (queue : ^[dynamic]Request, repeats_max : int, repeats_already, lastTrack : ^int, directionDecreasing : ^bool, trackCount : int) -> (req : Request, ok : bool) {
    (len(queue) > 0) or_return

    bestDist : f64 = 999999999
    best := 0
    foundAny := false

    isThereAtLeastOneRequestWithDifferentTrack := false

    for r in queue {
        dp := cast(DrivePosition)r.address
        track := cast(int)dp.track

        if track != lastTrack^ {
            isThereAtLeastOneRequestWithDifferentTrack = true
            break
        }
    }

    for r, i in queue {
        dp := cast(DrivePosition)r.address
        track := cast(int)dp.track

        if directionDecreasing^  && !(track <= lastTrack^) { continue }
        if !directionDecreasing^ && !(track >= lastTrack^) { continue }

        if track == lastTrack^ && repeats_already^ >= repeats_max && isThereAtLeastOneRequestWithDifferentTrack { continue }

        dist := drive_moveToTrack(lastTrack^, track, trackCount)
        if dist < bestDist {
            bestDist = dist
            best = i
            foundAny = true
        }
    }

    if !foundAny {
        directionDecreasing^ = !directionDecreasing^
        repeats_already^ = 0
        return sch_next_look_internal(queue, repeats_max, repeats_already, lastTrack, directionDecreasing, trackCount)
    }

    req, ok = queue[best], true
    ordered_remove(queue, best)

    track := int(DrivePosition(req.address).track)
    if track == lastTrack^ {
        repeats_already^ += 1
    }
    else {
        repeats_already^ = 0
    }

    lastTrack^ = track
    return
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
    case .FIFO:  sch_enqueue_fifo (cast(^SchedulerFIFO) sch, req)
    case .LOOK:  sch_enqueue_look (cast(^SchedulerLOOK) sch, req)
    case .NLOOK: sch_enqueue_nlook(cast(^SchedulerNLOOK)sch, req)
    }
}

sch_next :: proc (sch : ^Scheduler) -> (Request, bool) {
    switch sch.type {
    case .FIFO:  return sch_next_fifo (cast(^SchedulerFIFO) sch)
    case .LOOK:  return sch_next_look (cast(^SchedulerLOOK) sch)
    case .NLOOK: return sch_next_nlook(cast(^SchedulerNLOOK)sch)
    }

    panic("bad")
}
