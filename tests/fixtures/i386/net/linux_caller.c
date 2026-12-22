#include "net.h"

#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <netinet/in.h>

static const unsigned char loop6[16] = {
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1
};

static unsigned short host_to_net16(unsigned short value)
{
	return (unsigned short)((value >> 8) | (value << 8));
}

static int check(int cond, int code, const char *what)
{
	if (!cond) {
		fprintf(stderr, "linux_caller: step %d failed: %s\n", code, what);
		return code;
	}
	return 0;
}

static int traffic_v4(int listener, unsigned short port)
{
	unsigned char message[] = "sapphire-i386-net";
	unsigned char received[sizeof message];
	struct sockaddr_in sa;
	int client;
	int accepted;
	int sent;
	int got;
	int n;
	unsigned char drain;

	client = socket(AF_INET, SOCK_STREAM, 0);
	if (check(client >= 0, 20, "socket(AF_INET)"))
		return 20;
	memset(&sa, 0, sizeof sa);
	sa.sin_family = AF_INET;
	sa.sin_port = host_to_net16(port);
	sa.sin_addr.s_addr = 0x0100007Fu; /* 127.0.0.1 in network byte order */
	if (check(connect(client, (struct sockaddr *)&sa, sizeof sa) == 0, 21, "connect IPv4"))
		return 21;
	accepted = accept(listener, 0, 0);
	if (check(accepted >= 0, 22, "accept IPv4"))
		return 22;
	sent = send(client, (const char *)message, (int)sizeof message, 0);
	if (check(sent == (int)sizeof message, 23, "send IPv4"))
		return 23;
	got = 0;
	while (got < (int)sizeof message) {
		n = recv(accepted, (char *)received + got, (int)sizeof message - got, 0);
		if (check(n > 0, 24, "recv IPv4"))
			return 24;
		got += n;
	}
	if (check(memcmp(received, message, sizeof message) == 0, 25, "IPv4 payload"))
		return 25;
	if (check(close(client) == 0, 26, "close client IPv4"))
		return 26;
	n = recv(accepted, (char *)&drain, 1, 0);
	if (check(n == 0, 27, "drain IPv4 EOF"))
		return 27;
	if (check(close(accepted) == 0, 28, "close accepted IPv4"))
		return 28;
	return 0;
}

static int traffic_v6(int listener, unsigned short port)
{
	unsigned char message[] = "sapphire-i386-net-v6";
	unsigned char received[sizeof message];
	struct sockaddr_in6 sa6;
	int client;
	int accepted;
	int sent;
	int got;
	int n;
	unsigned char drain;

	client = socket(AF_INET6, SOCK_STREAM, 0);
	if (check(client >= 0, 60, "socket(AF_INET6)"))
		return 60;
	memset(&sa6, 0, sizeof sa6);
	sa6.sin6_family = AF_INET6;
	sa6.sin6_port = host_to_net16(port);
	memcpy(sa6.sin6_addr.s6_addr, loop6, sizeof loop6);
	if (check(connect(client, (struct sockaddr *)&sa6, sizeof sa6) == 0, 61, "connect IPv6"))
		return 61;
	accepted = accept(listener, 0, 0);
	if (check(accepted >= 0, 62, "accept IPv6"))
		return 62;
	sent = send(client, (const char *)message, (int)sizeof message, 0);
	if (check(sent == (int)sizeof message, 63, "send IPv6"))
		return 63;
	got = 0;
	while (got < (int)sizeof message) {
		n = recv(accepted, (char *)received + got, (int)sizeof message - got, 0);
		if (check(n > 0, 64, "recv IPv6"))
			return 64;
		got += n;
	}
	if (check(memcmp(received, message, sizeof message) == 0, 65, "IPv6 payload"))
		return 65;
	if (check(close(client) == 0, 66, "close client IPv6"))
		return 66;
	n = recv(accepted, (char *)&drain, 1, 0);
	if (check(n == 0, 67, "drain IPv6 EOF"))
		return 67;
	if (check(close(accepted) == 0, 68, "close accepted IPv6"))
		return 68;
	return 0;
}

static int mask_v4(uint32_t loop)
{
	int fd;
	int fd2;
	unsigned short port;

	/* mode is a flags mask: bit 0 = shared; other bits are ignored. */
	fd = tcp_listen_ex(loop, 0, 8, 2);
	if (check(fd >= 0, 70, "mode 2 (exclusive) bind"))
		return 70;
	port = (unsigned short)local_port(fd);
	if (check(port != 0, 71, "mode 2 local_port"))
		return 71;
	if (check(tcp_listen_shared(loop, port, 8) == -98, 72, "mode 2 stayed exclusive"))
		return 72;
	if (check(close(fd) == 0, 70, "mode 2 close"))
		return 70;

	fd = tcp_listen_ex(loop, 0, 8, 0x80000000u);
	if (check(fd >= 0, 73, "mode 0x80000000 (exclusive) bind"))
		return 73;
	port = (unsigned short)local_port(fd);
	if (check(port != 0, 74, "mode 0x80000000 local_port"))
		return 74;
	if (check(tcp_listen(loop, port, 8) == -98, 75, "high-bit exclusive refused default"))
		return 75;
	if (check(tcp_listen_shared(loop, port, 8) == -98, 76, "high-bit exclusive refused shared"))
		return 76;
	if (check(close(fd) == 0, 73, "mode 0x80000000 close"))
		return 73;

	fd = tcp_listen_ex(loop, 0, 8, 3);
	if (check(fd >= 0, 77, "mode 3 (shared) bind"))
		return 77;
	port = (unsigned short)local_port(fd);
	if (check(port != 0, 77, "mode 3 local_port"))
		return 77;
	fd2 = tcp_listen_shared(loop, port, 8);
	if (check(fd2 >= 0, 78, "mode 3 shared peer bind"))
		return 78;
	if (check(tcp_listen(loop, port, 8) == -98, 79, "mode 3 refused exclusive"))
		return 79;
	if (check(close(fd) == 0 && close(fd2) == 0, 77, "mode 3 close"))
		return 77;

	fd = tcp_listen_ex(loop, 0, 8, 0x80000001u);
	if (check(fd >= 0, 100, "mode 0x80000001 (shared) bind"))
		return 100;
	port = (unsigned short)local_port(fd);
	if (check(port != 0, 101, "mode 0x80000001 local_port"))
		return 101;
	fd2 = tcp_listen_ex(loop, port, 8, 0x80000001u);
	if (check(fd2 >= 0, 102, "mode 0x80000001 shared peer bind"))
		return 102;
	if (check(tcp_listen_ex(loop, port, 8, 2) == -98, 103, "mode 2 refused against high-bit shared"))
		return 103;
	if (check(close(fd) == 0 && close(fd2) == 0, 100, "mode 0x80000001 close"))
		return 100;
	return 0;
}

static int mask_v6(const unsigned char *addr6)
{
	int fd;
	int fd2;
	unsigned short port;

	fd = tcp_listen6_ex(addr6, 0, 8, 2);
	if (check(fd >= 0, 80, "IPv6 mode 2 (exclusive) bind"))
		return 80;
	port = (unsigned short)local_port(fd);
	if (check(port != 0, 81, "IPv6 mode 2 local_port"))
		return 81;
	if (check(tcp_listen6_shared(addr6, port, 8) == -98, 82, "IPv6 mode 2 stayed exclusive"))
		return 82;
	if (check(close(fd) == 0, 80, "IPv6 mode 2 close"))
		return 80;

	fd = tcp_listen6_ex(addr6, 0, 8, 0x80000000u);
	if (check(fd >= 0, 83, "IPv6 mode 0x80000000 (exclusive) bind"))
		return 83;
	port = (unsigned short)local_port(fd);
	if (check(port != 0, 84, "IPv6 mode 0x80000000 local_port"))
		return 84;
	if (check(tcp_listen6(addr6, port, 8) == -98, 85, "IPv6 high-bit exclusive refused default"))
		return 85;
	if (check(tcp_listen6_shared(addr6, port, 8) == -98, 86, "IPv6 high-bit exclusive refused shared"))
		return 86;
	if (check(close(fd) == 0, 83, "IPv6 mode 0x80000000 close"))
		return 83;

	fd = tcp_listen6_ex(addr6, 0, 8, 3);
	if (check(fd >= 0, 87, "IPv6 mode 3 (shared) bind"))
		return 87;
	port = (unsigned short)local_port(fd);
	if (check(port != 0, 87, "IPv6 mode 3 local_port"))
		return 87;
	fd2 = tcp_listen6_shared(addr6, port, 8);
	if (check(fd2 >= 0, 88, "IPv6 mode 3 shared peer bind"))
		return 88;
	if (check(tcp_listen6(addr6, port, 8) == -98, 89, "IPv6 mode 3 refused exclusive"))
		return 89;
	if (check(close(fd) == 0 && close(fd2) == 0, 87, "IPv6 mode 3 close"))
		return 87;

	fd = tcp_listen6_ex(addr6, 0, 8, 0x80000001u);
	if (check(fd >= 0, 104, "IPv6 mode 0x80000001 (shared) bind"))
		return 104;
	port = (unsigned short)local_port(fd);
	if (check(port != 0, 105, "IPv6 mode 0x80000001 local_port"))
		return 105;
	fd2 = tcp_listen6_ex(addr6, port, 8, 0x80000001u);
	if (check(fd2 >= 0, 106, "IPv6 mode 0x80000001 shared peer bind"))
		return 106;
	if (check(tcp_listen6_ex(addr6, port, 8, 2) == -98, 107, "IPv6 mode 2 refused against high-bit shared"))
		return 107;
	if (check(close(fd) == 0 && close(fd2) == 0, 104, "IPv6 mode 0x80000001 close"))
		return 104;
	return 0;
}

int main(void)
{
	const uint32_t loop = 0x0100007Fu; /* 127.0.0.1 */
	int fd;
	int fd2;
	int fd3;
	int rc;
	unsigned short port;
	unsigned short port2;

	if (check(init() == 0, 1, "init"))
		return 1;
	if (check(local_port(-1) < 0, 50, "local_port invalid fd"))
		return 50;
	if (check(close(-1) < 0, 51, "close invalid fd"))
		return 51;

	/* Default exclusive IPv4 listener: one owner, fast restart, traffic. */
	fd = tcp_listen(loop, 0, 8);
	if (check(fd >= 0, 2, "tcp_listen IPv4"))
		return 2;
	port = (unsigned short)local_port(fd);
	if (check(port != 0 && local_port(fd) == (int32_t)port, 3, "local_port IPv4"))
		return 3;
	if (check(tcp_listen(loop, port, 8) == -98, 4, "exclusive IPv4 contention"))
		return 4;
	if (check(tcp_listen_shared(loop, port, 8) == -98, 5, "shared refused against exclusive"))
		return 5;
	if (check(tcp_listen_ex(loop, port, 8, 0) == -98, 6, "ex_lists mode 0 contention"))
		return 6;
	if (check(tcp_listen_ex(loop, port, 8, 1) == -98, 7, "ex_lists mode 1 refused"))
		return 7;
	if (traffic_v4(fd, port))
		return 20;
	if (check(close(fd) == 0, 8, "close IPv4 listener"))
		return 8;
	fd = tcp_listen(loop, port, 8);
	if (check(fd >= 0, 9, "IPv4 exclusive fast restart"))
		return 9;
	if (check(local_port(fd) == (int32_t)port, 10, "restart local_port IPv4"))
		return 10;
	if (check(close(fd) == 0, 11, "close restarted IPv4 listener"))
		return 11;

	/* Explicit shared IPv4 listeners. */
	fd = tcp_listen_shared(loop, 0, 8);
	if (check(fd >= 0, 12, "tcp_listen_shared IPv4"))
		return 12;
	port = (unsigned short)local_port(fd);
	if (check(port != 0, 13, "shared IPv4 local_port"))
		return 13;
	fd2 = tcp_listen_shared(loop, port, 8);
	if (check(fd2 >= 0, 14, "second shared IPv4 listener"))
		return 14;
	if (check(tcp_listen(loop, port, 8) == -98, 15, "exclusive refused against shared"))
		return 15;
	if (check(tcp_listen_ex(loop, port, 8, 0) == -98, 16, "ex_lists exclusive refused against shared"))
		return 16;
	fd3 = tcp_listen_ex(loop, port, 8, 1);
	if (check(fd3 >= 0, 17, "ex_lists shared IPv4"))
		return 17;
	if (check(local_port(fd3) == (int32_t)port, 18, "shared ex local_port"))
		return 18;
	if (check(close(fd) == 0 && close(fd2) == 0 && close(fd3) == 0, 19, "close shared IPv4 listeners"))
		return 19;
	fd = tcp_listen(loop, port, 8);
	if (check(fd >= 0, 190, "IPv4 bind after shared close"))
		return 190;
	if (check(close(fd) == 0, 191, "close IPv4 after shared close"))
		return 191;
	rc = mask_v4(loop);
	if (rc)
		return rc;

	/* Default exclusive IPv6 loopback listener with traffic and restart. */
	fd = tcp_listen6(loop6, 0, 8);
	if (check(fd >= 0, 30, "tcp_listen6 IPv6"))
		return 30;
	port = (unsigned short)local_port(fd);
	if (check(port != 0, 31, "local_port IPv6"))
		return 31;
	if (check(tcp_listen6(loop6, port, 8) == -98, 32, "exclusive IPv6 contention"))
		return 32;
	if (check(tcp_listen6_shared(loop6, port, 8) == -98, 33, "shared IPv6 refused against exclusive"))
		return 33;
	if (check(tcp_listen6_ex(loop6, port, 8, 0) == -98, 34, "ex_lists6 mode 0 contention"))
		return 34;
	if (check(tcp_listen6_ex(loop6, port, 8, 1) == -98, 35, "ex_lists6 mode 1 refused"))
		return 35;
	if (traffic_v6(fd, port))
		return 60;
	if (check(close(fd) == 0, 36, "close IPv6 listener"))
		return 36;
	fd = tcp_listen6(loop6, port, 8);
	if (check(fd >= 0, 37, "IPv6 exclusive fast restart"))
		return 37;
	if (check(close(fd) == 0, 38, "close restarted IPv6 listener"))
		return 38;

	/* Explicit shared IPv6 listeners. */
	fd = tcp_listen6_shared(loop6, 0, 8);
	if (check(fd >= 0, 40, "tcp_listen6_shared IPv6"))
		return 40;
	port = (unsigned short)local_port(fd);
	if (check(port != 0, 41, "shared IPv6 local_port"))
		return 41;
	fd2 = tcp_listen6_shared(loop6, port, 8);
	if (check(fd2 >= 0, 42, "second shared IPv6 listener"))
		return 42;
	if (check(tcp_listen6(loop6, port, 8) == -98, 43, "exclusive refused against shared IPv6"))
		return 43;
	fd3 = tcp_listen6_ex(loop6, port, 8, 1);
	if (check(fd3 >= 0, 44, "ex_lists shared IPv6"))
		return 44;
	if (check(local_port(fd3) == (int32_t)port, 45, "shared IPv6 ex local_port"))
		return 45;
	if (check(close(fd) == 0 && close(fd2) == 0 && close(fd3) == 0, 46, "close shared IPv6 listeners"))
		return 46;
	port2 = port;
	fd = tcp_listen6(0, 0, 8);
	if (check(fd >= 0, 47, "tcp_listen6 wildcard"))
		return 47;
	if (check(close(fd) == 0, 48, "close IPv6 wildcard"))
		return 48;
	(void)port2;
	rc = mask_v6(loop6);
	if (rc)
		return rc;

	if (check(cleanup() == 0, 49, "cleanup"))
		return 49;
	printf("PASS: Linux i386 net listener library (IPv4/IPv6 contention, mode mask, traffic, restart)\n");
	return 0;
}
