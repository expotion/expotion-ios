#ifndef EXPOTION_TINYASR_H
#define EXPOTION_TINYASR_H
#include <dispatch/dispatch.h>
#include <sys/sysctl.h>
#include "tinyasr.h"

static inline void expotion_tinyasr_parallel_for(void *user, size_t count, tinyasr_task work, void *context) {
    (void)user;
    dispatch_apply_f(count, DISPATCH_APPLY_AUTO, context, work);
}

static inline void expotion_tinyasr_configure_parallelism(tinyasr_models *model) {
    uint32_t cores = 0;
    size_t size = sizeof(cores);
    if (sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, NULL, 0) == 0 && cores > 1) {
        tinyasr_set_parallel_for(model, expotion_tinyasr_parallel_for, NULL, cores > 4 ? 4 : cores);
    }
}

#endif
