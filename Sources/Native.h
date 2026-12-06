// Use the SDK's complete 512-byte SMART ABI, not a copied packed structure.
#include <IOKit/storage/nvme/NVMeSMARTLibExternal.h>
static inline CFUUIDRef ARNVMeClientID(void) { return kIONVMeSMARTUserClientTypeID; }
static inline CFUUIDRef ARNVMeInterfaceID(void) { return kIONVMeSMARTInterfaceID; }
static inline CFUUIDRef ARPluginInterfaceID(void) { return kIOCFPlugInInterfaceID; }
#include <libproc.h>
#include <sys/resource.h>
#include <sys/sysctl.h>
#include <net/if.h>
#include <net/route.h>
#include <stdlib.h>
#include <string.h>
CFDictionaryRef MPCopyTemperatures(void);
void MPResetTemperatures(void);
// Read-only AppleSMC ABI; layout cross-checked against Stats (MIT).
typedef struct { uint8_t major, minor, build, reserved; uint16_t release; } MPSMCVersion;
typedef struct { uint16_t version, length; uint32_t cpu, gpu, memory; } MPSMCLimits;
typedef struct { uint32_t size, type; uint8_t attributes; } MPSMCInfo;
typedef struct { uint32_t key; MPSMCVersion version; MPSMCLimits limits; MPSMCInfo info;
    uint8_t result, status, command; uint32_t index; uint8_t bytes[32]; } MPSMCData;
_Static_assert(sizeof(MPSMCData) == 80, "Unexpected AppleSMC ABI");
static inline int ARProcessUsage(int pid, struct rusage_info_v2 *usage) {
    return proc_pid_rusage(pid, RUSAGE_INFO_V2, (rusage_info_t *)usage);
}
static inline int MPProcessEnergy(int pid, struct rusage_info_v6 *usage) {
    return proc_pid_rusage(pid, RUSAGE_INFO_V6, (rusage_info_t *)usage);
}
// NET_RT_IFLIST2 exposes 64-bit counters. The older getifaddrs if_data counters
// wrap after 4 GiB, even within one interval on a fast Thunderbolt interface.
typedef struct {
    char name[IFNAMSIZ];
    uint64_t received, sent;
    int up;
} ARInterfaceCounters;
static inline int ARReadInterfaces(ARInterfaceCounters *output, int capacity) {
    int mib[] = {CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0};
    size_t size = 0;
    if (!output || capacity <= 0 || sysctl(mib, 6, NULL, &size, NULL, 0) != 0 ||
        size == 0 || size > 4 * 1024 * 1024) return -1;
    unsigned char *buffer = malloc(size);
    if (!buffer) return -1;
    if (sysctl(mib, 6, buffer, &size, NULL, 0) != 0) { free(buffer); return -1; }
    size_t offset = 0;
    int count = 0;
    while (offset + 4 <= size && count < capacity) {
        uint16_t length = 0;
        memcpy(&length, buffer + offset, sizeof(length));
        if (length < 4 || length > size - offset) { free(buffer); return -1; }
        if (buffer[offset + 2] == RTM_VERSION && buffer[offset + 3] == RTM_IFINFO2 && length >= sizeof(struct if_msghdr2)) {
            struct if_msghdr2 info;
            memcpy(&info, buffer + offset, sizeof(info));
            if (!(info.ifm_flags & IFF_LOOPBACK)) {
                ARInterfaceCounters item = {0};
                if (if_indextoname(info.ifm_index, item.name)) {
                    item.received = info.ifm_data.ifi_ibytes;
                    item.sent = info.ifm_data.ifi_obytes;
                    item.up = (info.ifm_flags & IFF_UP) && (info.ifm_flags & IFF_RUNNING);
                    output[count++] = item;
                }
            }
        }
        offset += length;
    }
    free(buffer);
    return count;
}


// Read-only optional IOReport probe, scoped and validated for Apple M1.
typedef struct { double efficiencyMHz,performanceMHz,gpuMHz; } MPFrequencyResult;
void *MPFrequencyCreate(void);
int MPFrequencySample(void *probe, MPFrequencyResult *result);
void MPFrequencyDestroy(void *probe);
double MPWeightedFrequency(const double *values,const int64_t *times,int32_t count);
int MPFrequencySupportedModel(const char *brand);
double MPGPUFrequency(const double *frequencies,const int64_t *times,int32_t count);
int MPGPUFrequencyTable(const uint8_t *bytes,size_t length,double *out);
