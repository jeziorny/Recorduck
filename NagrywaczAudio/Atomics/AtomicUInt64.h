#ifndef NAGRYWACZ_ATOMIC_UINT64_H
#define NAGRYWACZ_ATOMIC_UINT64_H

#include <stdbool.h>
#include <stdint.h>

typedef struct NJAtomicUInt64 NJAtomicUInt64;

NJAtomicUInt64 *NJAtomicUInt64Create(uint64_t initialValue);
void NJAtomicUInt64Destroy(NJAtomicUInt64 *atomic);

bool NJAtomicUInt64IsLockFree(const NJAtomicUInt64 *atomic);
uint64_t NJAtomicUInt64LoadRelaxed(const NJAtomicUInt64 *atomic);
uint64_t NJAtomicUInt64LoadAcquire(const NJAtomicUInt64 *atomic);
void NJAtomicUInt64StoreRelease(
    NJAtomicUInt64 *atomic,
    uint64_t desiredValue
);
uint64_t NJAtomicUInt64FetchAddRelaxed(
    NJAtomicUInt64 *atomic,
    uint64_t increment
);
void NJAtomicUInt64UpdateMaximumRelaxed(
    NJAtomicUInt64 *atomic,
    uint64_t candidate
);

#endif
