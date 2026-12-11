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
