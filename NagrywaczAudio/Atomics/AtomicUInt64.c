#include "AtomicUInt64.h"

#include <stdatomic.h>
#include <stdlib.h>

struct NJAtomicUInt64 {
    _Atomic uint64_t value;
};

NJAtomicUInt64 *NJAtomicUInt64Create(uint64_t initialValue) {
    void *storage = NULL;
    if (posix_memalign(&storage, 64, sizeof(NJAtomicUInt64)) != 0) {
        return NULL;
    }

    NJAtomicUInt64 *atomic = storage;
    atomic_init(&atomic->value, initialValue);
    return atomic;
}

void NJAtomicUInt64Destroy(NJAtomicUInt64 *atomic) {
    free(atomic);
}

bool NJAtomicUInt64IsLockFree(const NJAtomicUInt64 *atomic) {
    return atomic_is_lock_free(&atomic->value);
}

uint64_t NJAtomicUInt64LoadRelaxed(const NJAtomicUInt64 *atomic) {
    return atomic_load_explicit(&atomic->value, memory_order_relaxed);
}

uint64_t NJAtomicUInt64LoadAcquire(const NJAtomicUInt64 *atomic) {
    return atomic_load_explicit(&atomic->value, memory_order_acquire);
}

void NJAtomicUInt64StoreRelease(
    NJAtomicUInt64 *atomic,
    uint64_t desiredValue
) {
    atomic_store_explicit(
        &atomic->value,
        desiredValue,
        memory_order_release
    );
}

uint64_t NJAtomicUInt64FetchAddRelaxed(
    NJAtomicUInt64 *atomic,
    uint64_t increment
) {
    return atomic_fetch_add_explicit(
        &atomic->value,
        increment,
        memory_order_relaxed
    );
}

void NJAtomicUInt64UpdateMaximumRelaxed(
    NJAtomicUInt64 *atomic,
    uint64_t candidate
) {
    uint64_t current = atomic_load_explicit(
        &atomic->value,
        memory_order_relaxed
    );
    while (
        current < candidate
        && !atomic_compare_exchange_weak_explicit(
            &atomic->value,
            &current,
            candidate,
            memory_order_relaxed,
            memory_order_relaxed
        )
    ) {
    }
}
