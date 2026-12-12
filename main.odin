package main

import "core:fmt"
import "core:os"
import "core:math/rand"
import "core:slice"
import "core:math"
import "core:text/scanner"
import "core:strconv"

// NOTE: My group number is 2, therefore my task is
// (2 % 4) + 1 = 2 + 1 = 3
//
// 3: LRU with 2 segments, FIFO, LOOK, NLOOK

COUNT_SECTOR            :: 500
COUNT_TRACK             :: 10000
COUNT_BUFFER            :: 10

TIME_SWITCH_TRACK       :: 0.5 * 100 // NOTE: microseconds
TIME_RESET_TRACK        :: 10  * 100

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

DrivePosition :: bit_field u64 {
    sector : u32 | 24,
    fixed  : u32 | 8,
    track  : u32 | 32,
}

DP_FIXED :: 0xac
genDrivePosition :: proc () -> (dp : DrivePosition) {
    dp.track  = rand.uint32_range(0, COUNT_TRACK)
    dp.sector = rand.uint32_range(0, COUNT_SECTOR)
    dp.fixed  = DP_FIXED
    return
}

genAddress :: proc () -> Address {
    return cast(Address)genDrivePosition()
}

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

drive_make :: proc (trackCount : int) -> Drive {
    drive := Drive{
        tracks  = make([]Track, trackCount),
        headPos = 0
    }

    return drive
}

drive_delete :: proc (drive : Drive) {
    delete(drive.tracks)
}

drive_moveToTrack :: proc (headPos : int, nextTrack : int, tracks : int) -> f64 {
    diff_direct := cast(f64)math.abs(nextTrack - headPos) * TIME_SWITCH_TRACK
    diff_lo     := cast(f64)(nextTrack)                   * TIME_SWITCH_TRACK + TIME_RESET_TRACK
    diff_hi     := cast(f64)(tracks - 1 - nextTrack)      * TIME_SWITCH_TRACK + TIME_RESET_TRACK

    result := math.min(diff_direct, diff_lo, diff_hi)

    MAKE_TRACK_MOVING_SPEED_REASONABLE :: true
    if MAKE_TRACK_MOVING_SPEED_REASONABLE {
        result /= 500
    }

    return result
}

drive_get :: proc (drive : Drive, address : Address) -> Sector {
    dp := cast(DrivePosition)address
    return drive.tracks[dp.track].sectors[dp.sector]
}

/*

Funnily enough, it seems that the hard part here is not the
cache or scheduling, but rather the simulation, and by far.
We have to account for time quanta, for interrupts and
"simultaneous" actions.

So what im thinking:

we will have a list of events. When a process starts, it
adds an event at time (now + TIME_SCHEDULER_QUANT). When a
request is made to the controller, we calculate the duration
to move the track and wait for rotation and add an event for
that. With some probability process might add an event for
starting an IO operation.

We sort this list by time and work through it. A process
might set its processing time - if so we add an event when
that processing supposedly ends. At an interrupt we somehow
make it not track the time taken on the interrupt, same for
quant ending. At any other event we decrement by the elapsed
time

*/

SyscallType :: enum { Read, Write } 

WorkType :: enum { None, DelayBeforeWork, Processing, Syscall, Waiting }

Process :: struct {
    pid                 : int,

    blocked             : bool,
    work                : WorkType,
    syscall             : SyscallType,
    processingRemaining : f64,
    requestedAddress    : Address,
    receivedData        : Sector,
    timeSentRequest     : f64,
}

EventType :: enum {
    OpportunityToAddWork,
    StopSkipping,
    Update,
    QuantEnd,
    TrackDone,
    DriveDone,
    InterruptHandled,
}

Event :: struct {
    type : EventType,
    time : f64,
}

simulate :: proc (scheduler : ^Scheduler) -> (accumulatedTrackMovement : f64, reqs_sum : f64, reqs_num : int, reqs_succ : int) {
    time : f64 = 0

    processes : []Process = {
        { pid = 67 },
        { pid = 420 },
        { pid = 1337 },
        
        { pid = 1 },
        { pid = 2 },
        { pid = 3 },
        { pid = 4 },
        { pid = 5 },
        { pid = 6 },
        { pid = 7 },
        { pid = 8 },
        { pid = 9 },

        { pid = 11 },
        { pid = 12 },
        { pid = 13 },
        { pid = 14 },
        { pid = 15 },
        { pid = 16 },
        { pid = 17 },
        { pid = 18 },
        { pid = 19 },

        { pid = 21 },
        { pid = 22 },
        { pid = 23 },
        { pid = 24 },
        { pid = 25 },
        { pid = 26 },
        { pid = 27 },
        { pid = 28 },
        { pid = 29 },
    }

    events : [dynamic]Event

    drive := drive_make(COUNT_TRACK)

    cache := cache_make(10, 2)
    defer cache_delete(&cache)

    append(&events, Event{
        type = .QuantEnd,
        time = 0,
    })

    activeRequest : Request
    receivedData : Sector

    currentProcess := 0

    isExecutingProcess := true

    alreadyCreatedTempUpdate := false

    quantElapsed : f64 = 9999

    enteredSyscall := false

    skipping := false


    DISABLE_RANDOM_ORDERS :: false

    manualOrder := false
    manualOrder_syscall : SyscallType
    manualOrder_address : Address
    manualOrder_value   : Sector


    mainLoop: for true {
        enteredSyscall = false
        process := &processes[currentProcess]

        if len(events) == 0 {
            fmt.println("Events exhausted")
            break
        }

        slice.sort_by_key(events[:], proc (e : Event) -> f64 { return e.time })
        event := events[0]

        timeDelta := event.time - time
        time = event.time

        if (timeDelta > 0 || event.type == .OpportunityToAddWork) && !skipping {

            for _ in 0 ..< 1 {
                b : [1024]u8
                l, _ := os.read(os.stdin, b[:])

                s : scanner.Scanner
                scanner.init(&s, transmute(string)(b[:l - 1]))

                if scanner.scan(&s) != scanner.Ident { break }
                command := scanner.token_text(&s)

                if command == "q" {
                    fmt.println("CONTROL: Quitting")
                    break mainLoop
                }
                else if command == "s" {
                    if scanner.scan(&s) != scanner.Int { break }
                    ntime := strconv.parse_f64(scanner.token_text(&s)) or_break
                    ntime -= timeDelta

                    fmt.printfln("CONTROL: Skipping %v", ntime)

                    skipping = true
                    append(&events, Event{
                        type = .StopSkipping,
                        time = time + ntime,
                    })
                }
                else if command == "w" { 
                    if event.type != .OpportunityToAddWork {
                        fmt.printfln("CONTROL: Can't order work")
                        break
                    }

                    if scanner.scan(&s) != scanner.Int { break }
                    track := strconv.parse_u64(scanner.token_text(&s)) or_break

                    if scanner.scan(&s) != scanner.Int { break }
                    sector := strconv.parse_u64(scanner.token_text(&s)) or_break

                    if scanner.scan(&s) != scanner.Int { break }
                    value := strconv.parse_u64(scanner.token_text(&s)) or_break

                    manualOrder = true
                    manualOrder_syscall = .Write
                    manualOrder_address = cast(Address)DrivePosition{ sector = cast(u32)sector, track = cast(u32)track, fixed = DP_FIXED }
                    manualOrder_value   = Sector{ { cast(u8)value } }

                    if process.work == .None {
                        process.work = .DelayBeforeWork
                        process.processingRemaining = cast(f64)rand.uint64_range(1, TIME_SCHEDULER_QUANT)
                    }

                    continue mainLoop
                }
                else if command == "r" {
                    if event.type != .OpportunityToAddWork {
                        fmt.printfln("CONTROL: Can't order work")
                        break
                    }

                    if scanner.scan(&s) != scanner.Int { break }
                    track := strconv.parse_u64(scanner.token_text(&s)) or_break

                    if scanner.scan(&s) != scanner.Int { break }
                    sector := strconv.parse_u64(scanner.token_text(&s)) or_break

                    manualOrder = true
                    manualOrder_syscall = .Read
                    manualOrder_address = cast(Address)DrivePosition{ sector = cast(u32)sector, track = cast(u32)track, fixed = DP_FIXED }

                    if process.work == .None {
                        process.work = .DelayBeforeWork
                        process.processingRemaining = cast(f64)rand.uint64_range(1, TIME_SCHEDULER_QUANT)
                    }

                    continue mainLoop
                }
            }
        }

        if timeDelta > 0 || (time == 0 && event.type == .QuantEnd) {
            fmt.printfln("T: %.2f, P: %v, %v", time, process.pid, event.type)
        }

        ordered_remove(&events, 0)

        quantElapsed += timeDelta

        if isExecutingProcess && !process.blocked && process.processingRemaining > 0 {
            process.processingRemaining -= timeDelta
            if math.abs(process.processingRemaining) <= 0.00001 { process.processingRemaining = 0 }

            if process.processingRemaining > 0 {
                if !alreadyCreatedTempUpdate {
                    alreadyCreatedTempUpdate = true
                    append(&events, Event{
                        type = .Update,
                        time = time + process.processingRemaining,
                    })
                }
            }
            else if process.processingRemaining < 0 {
                fmt.panicf("Processing is %v, missing an update somewhere %v", process.processingRemaining, process)
            }
            else {
                alreadyCreatedTempUpdate = false
                if process.syscall == .Read && process.work == .Processing {
                    process.work = .None

                    fmt.printfln("    Process %v finished analyzing data (%v)", process.pid, process.receivedData)
                }

                if process.syscall == .Read && process.work == .Syscall {
                    enteredSyscall = true

                    data, ok := cache_tryRetrieve(&cache, process.requestedAddress)
                    if ok {
                        fmt.printfln("    KERNEL: Data found in cache!")

                        process.work = .Processing
                        process.receivedData = data.sector
                        process.processingRemaining = TIME_PROCESS_READ
                        append(&events, Event{
                            type = .Update,
                            time = time + 0,
                        })
                    }
                    else {
                        fmt.printfln("    KERNEL: Added request to the scheduler")

                        process.work = .Waiting
                        process.timeSentRequest = time

                        reqs_num += 1

                        append(&events, Event{
                            type = .QuantEnd,
                            time = time + 0,
                        })

                        sch_enqueue(scheduler, Request{
                            address = process.requestedAddress,
                            syscall = .Read,
                            pid = process.pid,
                        })
                    }
                }

                if process.syscall == .Write && process.work == .Syscall {
                    enteredSyscall = true

                    data, ok := cache_tryRetrieve(&cache, process.requestedAddress)
                    if ok && data.sector == receivedData {
                        fmt.printfln("    KERNEL: Process is writing the same value that's already written, skip")

                        process.work = .None
                    }
                    else {
                        fmt.printfln("    KERNEL: Added request to the scheduler")

                        cache_evict(&cache, activeRequest.address)
                        cache_add(&cache, Cache_Buffer{ address = process.requestedAddress, sector = process.receivedData })

                        process.work = .Waiting
                        process.timeSentRequest = time
                        reqs_num += 1
                        append(&events, Event{
                            type = .QuantEnd,
                            time = time + 0,
                        })

                        sch_enqueue(scheduler, Request{
                            address = process.requestedAddress,
                            syscall = .Write,
                            pid = process.pid,
                            data = process.receivedData
                        })
                    }
                }

                if process.syscall == .Write && process.work == .Processing {
                    process.work = .Syscall
                    process.processingRemaining = TIME_SYSCALL_WRITE

                    fmt.printfln("    Process %v executes WRITE syscall, trying to write %v", process.pid, process.receivedData)

                    append(&events, Event{
                        type = .Update,
                        time = time + process.processingRemaining,
                    })
                }

                if process.work == .DelayBeforeWork {
                    readInsteadOfWrite := (!manualOrder && rand.float32() < 0.5) || (manualOrder && manualOrder_syscall == .Read)
                    if readInsteadOfWrite {
                        fmt.printfln("    Process %v executes READ syscall", process.pid)

                        process.work    = .Syscall
                        process.syscall = .Read
                        process.processingRemaining = TIME_SYSCALL_READ

                        if manualOrder {
                            process.requestedAddress = manualOrder_address
                        }
                        else {
                            process.requestedAddress = genAddress()
                        }
                    }
                    else {
                        fmt.printfln("    Process %v prepares data for writing", process.pid)

                        process.work    = .Processing
                        process.syscall = .Write
                        process.processingRemaining = TIME_PROCESS_WRITE

                        if manualOrder {
                            process.requestedAddress = manualOrder_address
                            process.receivedData = manualOrder_value
                        }
                        else {
                            process.requestedAddress = genAddress()
                            process.receivedData = Sector{ { cast(u8)rand.uint64_range(0, 256) } }
                        }
                    }

                    manualOrder = false

                    append(&events, Event{
                        type = .Update,
                        time = time + process.processingRemaining,
                    })
                }
            }
        }

        if enteredSyscall && activeRequest.address == ADDRESS_NULL {
            ok : bool
            activeRequest, ok = sch_next(scheduler)
            if !ok { activeRequest = {} }

            if ok {
                dp := cast(DrivePosition)activeRequest.address
                timeToMove := drive_moveToTrack(drive.headPos, cast(int)dp.track, len(drive.tracks))
                accumulatedTrackMovement += timeToMove

                fmt.printfln("    KERNEL: Ordering drive controller to get stuff")
                fmt.printfln("        Moving track will take %.2f", timeToMove)

                append(&events, Event{
                    type = .TrackDone,
                    time = time + timeToMove,
                })
            }
        }

        if quantElapsed >= (TIME_SCHEDULER_QUANT - 0.0001) || (event.type == .QuantEnd && (process.work == .Waiting || process.blocked)) {
            if quantElapsed < 100 {
                fmt.printfln("    KERNEL: Pausing process %v after %.2f", processes[currentProcess].pid, quantElapsed)
            }

            quantElapsed = 0

            currentProcess += 1
            currentProcess %= len(processes)
            process = &processes[currentProcess]

            if process.work != .Waiting { process.blocked = false }

            fmt.printfln("    KERNEL: Starting process %v", processes[currentProcess].pid)

            alreadyCreatedTempUpdate = false

            if (process.work == .None || process.work == .DelayBeforeWork) {
                fmt.printfln("(can order work for %v)", process.pid)

                append(&events, Event{
                    type = .OpportunityToAddWork,
                    time = time + 0,
                })
            }

            if process.work == .Waiting {
                append(&events, Event{
                    type = .QuantEnd,
                    time = time + 1,
                })
            }
            else {
                append(&events, Event{
                    type = .Update,
                    time = time + 0,
                })

                append(&events, Event{
                    type = .Update,
                    time = time + TIME_SCHEDULER_QUANT,
                })

                processWantsToAccessDisk := (rand.float32() < 0.7) && !DISABLE_RANDOM_ORDERS
                if (process.work == .None && process.processingRemaining <= 0) && processWantsToAccessDisk {
                    process.work = .DelayBeforeWork
                    process.processingRemaining = cast(f64)rand.uint64_range(1, TIME_SCHEDULER_QUANT)
                }
            }
        }

        switch event.type {
        case .OpportunityToAddWork:
        case .StopSkipping: skipping = false
        case .Update:
        case .QuantEnd:
        case .TrackDone:
            dp := cast(DrivePosition)activeRequest.address
            drive.headPos = cast(int)dp.track

            timeToRotateToSectorFromZero := cast(f64)dp.sector * TIME_ROTATION_SECTOR
            time_target := timeToRotateToSectorFromZero + (1 * TIME_ROTATION_SECTOR)
            time_rel := math.mod(time, TIME_ROTATION_FULL)
            if time_target < time_rel { time_target += TIME_ROTATION_FULL }

            timeToRotate := time_target - time_rel

            fmt.printfln("    DRIVE: Reached target track. Need to move from sector %v to %v. This will take %.2f", cast(int)math.ceil(time_rel / TIME_ROTATION_SECTOR), dp.sector, timeToRotate)

            append(&events, Event{
                type = .DriveDone,
                time = time + timeToRotate,
            })
        case .DriveDone:
            fmt.println("    KERNEL: Received an interrupt from the drive controller")

            isExecutingProcess = false
            alreadyCreatedTempUpdate = false

            append(&events, Event{
                type = .InterruptHandled,
                time = time + TIME_INTERRUPT,
            })
        case .InterruptHandled:
            fmt.println("    KERNEL: Handled the interrupt from the drive controller")

            switch activeRequest.syscall {
            case .Read:
                receivedData = drive_get(drive, activeRequest.address)
                cache_add(&cache, Cache_Buffer{ address = activeRequest.address, sector = receivedData })
            case .Write:
                receivedData = activeRequest.data
            }

            for &process in processes {
                (process.work == .Waiting) or_continue
                (process.requestedAddress == activeRequest.address) or_continue
                (process.syscall == activeRequest.syscall) or_continue

                if process.syscall == .Write {
                    (activeRequest.data == process.receivedData) or_continue
                }

                reqs_sum += (time - process.timeSentRequest)
                reqs_succ += 1

                process.blocked = true
                switch process.syscall {
                case .Read:
                    process.work = .Processing
                    process.receivedData = receivedData
                    process.processingRemaining = TIME_PROCESS_READ
                case .Write:
                    process.work = .None
                    process.processingRemaining = 0

                    fmt.printfln("    Process %v finished writing", process.pid)
                }

                append(&events, Event{
                    type = .Update,
                    time = time + process.processingRemaining,
                })
            }

            append(&events, Event{
                type = .Update,
                time = time + 0,
            })

            isExecutingProcess = true

            ok : bool
            activeRequest, ok = sch_next(scheduler)
            if !ok { activeRequest = {} }

            if ok {
                dp := cast(DrivePosition)activeRequest.address
                timeToMove := drive_moveToTrack(drive.headPos, cast(int)dp.track, len(drive.tracks))
                accumulatedTrackMovement += timeToMove

                fmt.printfln("    KERNEL: Ordering drive controller to get stuff")
                fmt.printfln("        Moving track will take %.2f", timeToMove)

                append(&events, Event{
                    type = .TrackDone,
                    time = time + timeToMove,
                })
            }
        }
    }

    fmt.println()
    fmt.println("End")

    return
}

main :: proc () {
    sch_fifo := SchedulerFIFO{
        type = .FIFO,
    }

    sch_look := SchedulerLOOK{
        type = .LOOK,
        repeats_max = 0,
        trackCount = COUNT_TRACK,
    }

    sch_nlook := SchedulerNLOOK{
        type = .NLOOK,
        repeats_max = 0,
        trackCount = COUNT_TRACK,
        maxQueueLen = 20,
    }

    a_track, a_waitSum, a_waitNum, as := simulate(&sch_fifo)
    b_track, b_waitSum, b_waitNum, bs := simulate(&sch_look)
    c_track, c_waitSum, c_waitNum, cs := simulate(&sch_nlook)

    fmt.printfln("Track times: FIFO: %.2f, LOOK: %.2f, NLOOK: %.2f", a_track, b_track, c_track)
    fmt.printfln("Wait times: FIFO: %.2f, LOOK: %.2f, NLOOK: %.2f", a_waitSum / cast(f64)a_waitNum, b_waitSum / cast(f64)b_waitNum, c_waitSum / cast(f64)c_waitNum)
    fmt.printfln("Reqs: FIFO: %v, LOOK: %v, NLOOK: %v", a_waitNum, b_waitNum, c_waitNum)
    fmt.printfln("Succ: FIFO: %v, LOOK: %v, NLOOK: %v", as, bs, cs)


    example_cache()
}
