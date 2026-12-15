#include "sctp_internal.h"

#include <stdio.h>
#include <time.h>

int main(void)
{
    uint8_t pkt[1200];
    for (size_t i = 0; i < sizeof(pkt); ++i) pkt[i] = (uint8_t)(i * 31u + 7u);

    const size_t sizes[] = {48, 128, 1200};
    for (size_t i = 0; i < sizeof(sizes) / sizeof(sizes[0]); ++i) {
        size_t len = sizes[i];
        unsigned count = 60000000u / len;
        for (int round = 0; round < 9; ++round) {
            uint64_t sum = 0;
            struct timespec start, end;
            clock_gettime(CLOCK_MONOTONIC, &start);
            for (unsigned j = 0; j < count; ++j) {
                pkt[0] = (uint8_t)j;
                sum += sctp_packet_crc32c(pkt, len);
            }
            clock_gettime(CLOCK_MONOTONIC, &end);
            double ns = (end.tv_sec - start.tv_sec) * 1e9 + end.tv_nsec - start.tv_nsec;
            printf("%zu %llu %.3f\n", len, (unsigned long long)sum, ns / count);
        }
    }
}
