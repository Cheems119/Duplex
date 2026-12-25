#ifndef IPERF_UDP_WINDOWS_H
#define IPERF_UDP_WINDOWS_H

struct iperf_test;
struct iperf_stream;

#define IPERF_UDP_IGNORED (-2)

int iperf_udp_windows_accept(struct iperf_test *test);
int iperf_udp_windows_send(struct iperf_stream *sp, int size);
void iperf_udp_windows_receive(struct iperf_test *test);
void iperf_udp_windows_addresses(struct iperf_stream *sp);
void iperf_udp_windows_close(struct iperf_test *test);

#endif
