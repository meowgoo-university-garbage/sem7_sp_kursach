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

DrivePosition :: bit_field u64 {
    sector : u32 | 24,
    fixed  : u32 | 8,
    track  : u32 | 32,
}

genDrivePosition :: proc () -> (dp : DrivePosition) {
    DP_FIXED :: 0xac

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

drive_moveToTrack :: proc (drive : Drive, nextTrack : int) -> f64 {
    diff_direct := cast(f64)math.abs(nextTrack - drive.headPos) * TIME_SWITCH_TRACK
    diff_lo     := cast(f64)(nextTrack)                         * TIME_SWITCH_TRACK + TIME_RESET_TRACK
    diff_hi     := cast(f64)(len(drive.tracks) - 1 - nextTrack) * TIME_SWITCH_TRACK + TIME_RESET_TRACK

    return math.min(diff_direct, diff_lo, diff_hi)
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

    work                : WorkType,
    syscall             : SyscallType,
    processingRemaining : f64,
    requestedAddress    : Address,
    receivedData        : Sector,
}

EventType :: enum {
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

main :: proc () {
    time : f64 = 0

    processes : []Process = {
        { pid = 67 },
        { pid = 420 },
    }

    events : [dynamic]Event

    scheduler_backing := SchedulerFIFO{
        type = .FIFO,
    }
    scheduler := cast(^Scheduler)&scheduler_backing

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

        if timeDelta > 0 && !skipping {
            for _ in 0 ..< 1 {
                b : [1024]u8
                l, _ := os.read(os.stdin, b[:])

                s : scanner.Scanner
                scanner.init(&s, transmute(string)(b[:l - 1]))

                if scanner.scan(&s) != scanner.Ident { break }
                command := scanner.token_text(&s)

                if command == "q" {
                    fmt.println("Quitting")
                    break mainLoop
                }
                else if command == "s" {
                    if scanner.scan(&s) != scanner.Int { break }
                    ntime := strconv.parse_f64(scanner.token_text(&s)) or_break
                    ntime -= timeDelta

                    fmt.printfln("SKIPPING %v", ntime)

                    skipping = true
                    append(&events, Event{
                        type = .StopSkipping,
                        time = time + ntime,
                    })
                }
            }
        }

        if timeDelta > 0 {
            fmt.printfln("T: %.4v, %v", time, event.type)
        }

        ordered_remove(&events, 0)

        quantElapsed += timeDelta

        if isExecutingProcess && process.processingRemaining > 0 {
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
                fmt.panicf("Processing is %v, missing an update somewhere", process.processingRemaining)
            }
            else {
                if process.syscall == .Read && process.work == .Processing {
                    process.work = .None

                    fmt.println("Process %v finished analyzing data")
                }

                if process.syscall == .Read && process.work == .Syscall {
                    enteredSyscall = true

                    data, ok := cache_tryRetrieve(&cache, process.requestedAddress)
                    if ok {
                        fmt.printfln("Data found in cache!")

                        process.work = .Processing
                        process.receivedData = data.sector
                        process.processingRemaining = TIME_PROCESS_READ
                        append(&events, Event{
                            type = .Update,
                            time = time + 0,
                        })
                    }
                    else {
                        fmt.printfln("Added request to the scheduler")

                        process.work = .Waiting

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

                    fmt.printfln("Added request to the scheduler")

                    process.work = .Waiting
                    append(&events, Event{
                        type = .QuantEnd,
                        time = time + 0,
                    })

                    sch_enqueue(scheduler, Request{
                        address = process.requestedAddress,
                        syscall = .Write,
                        pid = process.pid,
                    })
                }

                if process.syscall == .Write && process.work == .Processing {
                    process.work = .Syscall
                    process.processingRemaining = TIME_SYSCALL_WRITE

                    fmt.printfln("Process %v executes WRITE syscall", process.pid)

                    append(&events, Event{
                        type = .Update,
                        time = time + process.processingRemaining,
                    })
                }

                if process.work == .DelayBeforeWork {
                    readInsteadOfWrite := rand.float32() < 0.5
                    if readInsteadOfWrite {
                        fmt.printfln("Process %v executes READ syscall", process.pid)

                        process.work    = .Syscall
                        process.syscall = .Read
                        process.requestedAddress = genAddress()
                        process.processingRemaining = TIME_SYSCALL_READ
                    }
                    else {
                        fmt.printfln("Process %v prepares data for writing", process.pid)

                        process.work    = .Processing
                        process.syscall = .Write
                        process.requestedAddress = genAddress()
                        process.processingRemaining = TIME_PROCESS_WRITE
                    }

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
                timeToMove := drive_moveToTrack(drive, cast(int)dp.track)

                fmt.printfln("Ordering drive controller to get stuff")
                fmt.printfln("Moving track will take %.4v", timeToMove)

                append(&events, Event{
                    type = .TrackDone,
                    time = time + timeToMove,
                })
            }
        }

        if quantElapsed >= TIME_SCHEDULER_QUANT || (event.type == .QuantEnd && process.work == .Waiting) {
            if quantElapsed < 100 {
                fmt.printfln("Pausing process %v after %.4v", processes[currentProcess].pid, quantElapsed)
            }

            quantElapsed = 0

            currentProcess += 1
            currentProcess %= len(processes)
            process = &processes[currentProcess]

            fmt.printfln("Starting process %v", processes[currentProcess].pid)

            alreadyCreatedTempUpdate = false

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

                processWantsToAccessDisk := rand.float32() < 0.7
                if (process.work == .None && process.processingRemaining <= 0) && processWantsToAccessDisk {
                    process.work = .DelayBeforeWork
                    process.processingRemaining = cast(f64)rand.uint64_range(15, 17)
                }
            }
        }

        switch event.type {
        case .StopSkipping: skipping = false
        case .Update:
        case .QuantEnd:
        case .TrackDone:
        case .DriveDone:
            fmt.println("Received an interrupt from the drive controller")

            isExecutingProcess = false

            append(&events, Event{
                type = .InterruptHandled,
                time = time + TIME_INTERRUPT,
            })
        case .InterruptHandled:
            fmt.println("Handled the interrupt from the drive controller")

            isExecutingProcess = true

            for &process in processes {
                (process.work == .Waiting) or_continue
                (process.requestedAddress == activeRequest.address) or_continue
                (process.syscall == activeRequest.syscall) or_continue

                switch process.syscall {
                case .Read:
                    process.work = .Processing
                    process.receivedData = receivedData
                    process.processingRemaining = TIME_PROCESS_READ
                    append(&events, Event{
                        type = .Update,
                        time = time + 0,
                    })
                case .Write:
                    process.work = .None
                }
            }

            ok : bool
            activeRequest, ok = sch_next(scheduler)
            if !ok { activeRequest = {} }

            if ok {
                dp := cast(DrivePosition)activeRequest.address
                timeToMove := drive_moveToTrack(drive, cast(int)dp.track)

                fmt.printfln("Ordering drive controller to get stuff")
                fmt.printfln("Moving track will take %.4v", timeToMove)

                append(&events, Event{
                    type = .TrackDone,
                    time = time + timeToMove,
                })
            }
        }
    }

    fmt.println()
    fmt.println("End")
}
