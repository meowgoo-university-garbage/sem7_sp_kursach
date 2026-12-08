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
    fmt.println("Hello, World!")
    fmt.println(TIME_ROTATION_FULL)
    fmt.println(TIME_ROTATION_SECTOR)
}
