#include "net.h"

/* Minimal Win32 ABI declarations so this fixture needs no Windows SDK headers. */
typedef unsigned int SOCKET32;
typedef int BOOL32;

struct sockaddr_in32 {
	unsigned short sin_family;
	unsigned short sin_port;
	unsigned int sin_addr;
	unsigned char sin_zero[8];
};

struct sockaddr_in632 {
	unsigned short sin6_family;
	unsigned short sin6_port;
	unsigned int sin6_flowinfo;
	unsigned char sin6_addr[16];
	unsigned int sin6_scope_id;
};

extern __declspec(dllimport) SOCKET32 __stdcall socket(int domain, int type, int protocol);
extern __declspec(dllimport) BOOL32 __stdcall connect(SOCKET32 s, const void *name, int namelen);
extern __declspec(dllimport) SOCKET32 __stdcall accept(SOCKET32 s, void *addr, int *addrlen);
extern __declspec(dllimport) int __stdcall send(SOCKET32 s, const char *buf, int len, int flags);
extern __declspec(dllimport) int __stdcall recv(SOCKET32 s, char *buf, int len, int flags);
extern __declspec(dllimport) void __stdcall ExitProcess(unsigned int code);

static const unsigned char loop6[16] = {
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1
};

static void zero_bytes(void *dst, unsigned int len)
{
	volatile unsigned char *bytes = (volatile unsigned char *)dst;
	unsigned int i;

	for (i = 0; i < len; i++)
		bytes[i] = 0;
}

static void copy_bytes(void *dst, const void *src, unsigned int len)
{
	unsigned char *out = (unsigned char *)dst;
	const unsigned char *in = (const unsigned char *)src;
	unsigned int i;

	for (i = 0; i < len; i++)
		out[i] = in[i];
}

static int same_bytes(const void *a, const void *b, unsigned int len)
{
	const unsigned char *x = (const unsigned char *)a;
	const unsigned char *y = (const unsigned char *)b;
	unsigned int i;

	for (i = 0; i < len; i++) {
		if (x[i] != y[i])
			return 0;
	}
	return 1;
}

static unsigned short host_to_net16(unsigned short value)
{
	return (unsigned short)((value >> 8) | (value << 8));
}

static int check(int cond, int code)
{
	return cond ? 0 : code;
}

static int traffic_v4(int32_t listener, unsigned short port)
{
	unsigned char message[] = "sapphire-i386-net";
	unsigned char received[sizeof message];
	struct sockaddr_in32 sa;
	SOCKET32 client;
	SOCKET32 accepted;
	int sent;
	int got;
	int n;
	unsigned char drain;

	client = socket(2, 1, 0);
	if (check(client != 0xFFFFFFFFu, 20))
		return 20;
	zero_bytes(&sa, sizeof sa);
	sa.sin_family = 2;
	sa.sin_port = host_to_net16(port);
	sa.sin_addr = 0x0100007Fu;
	if (check(connect(client, &sa, (int)sizeof sa) == 0, 21))
		return 21;
	accepted = accept((SOCKET32)listener, 0, 0);
	if (check(accepted != 0xFFFFFFFFu, 22))
		return 22;
	sent = send(client, (const char *)message, (int)sizeof message, 0);
	if (check(sent == (int)sizeof message, 23))
		return 23;
	got = 0;
	while (got < (int)sizeof message) {
		n = recv(accepted, (char *)received + got, (int)sizeof message - got, 0);
		if (check(n > 0, 24))
			return 24;
		got += n;
	}
	if (check(same_bytes(received, message, sizeof message), 25))
		return 25;
	if (check(close((int32_t)client) == 0, 26))
		return 26;
	n = recv(accepted, (char *)&drain, 1, 0);
	if (check(n == 0, 27))
		return 27;
	if (check(close((int32_t)accepted) == 0, 28))
		return 28;
	return 0;
}

static int traffic_v6(int32_t listener, unsigned short port)
{
	unsigned char message[] = "sapphire-i386-net-v6";
	unsigned char received[sizeof message];
	struct sockaddr_in632 sa6;
	SOCKET32 client;
	SOCKET32 accepted;
	int sent;
	int got;
	int n;
	unsigned char drain;

	client = socket(23, 1, 0);
	if (check(client != 0xFFFFFFFFu, 60))
		return 60;
	zero_bytes(&sa6, sizeof sa6);
	sa6.sin6_family = 23;
	sa6.sin6_port = host_to_net16(port);
	copy_bytes(sa6.sin6_addr, loop6, 16);
	if (check(connect(client, &sa6, (int)sizeof sa6) == 0, 61))
		return 61;
	accepted = accept((SOCKET32)listener, 0, 0);
	if (check(accepted != 0xFFFFFFFFu, 62))
		return 62;
	sent = send(client, (const char *)message, (int)sizeof message, 0);
	if (check(sent == (int)sizeof message, 63))
		return 63;
	got = 0;
	while (got < (int)sizeof message) {
		n = recv(accepted, (char *)received + got, (int)sizeof message - got, 0);
		if (check(n > 0, 64))
			return 64;
		got += n;
	}
	if (check(same_bytes(received, message, sizeof message), 65))
		return 65;
	if (check(close((int32_t)client) == 0, 66))
		return 66;
	n = recv(accepted, (char *)&drain, 1, 0);
	if (check(n == 0, 67))
		return 67;
	if (check(close((int32_t)accepted) == 0, 68))
		return 68;
	return 0;
}

static int mask_v4(uint32_t loop)
{
	int32_t fd;
	int32_t fd2;
	int32_t port;

	/* mode is a flags mask: bit 0 = shared; other bits are ignored. */
	fd = tcp_listen_ex(loop, 0, 8, 2);
	if (check(fd >= 0, 70))
		return 70;
	port = local_port(fd);
	if (check(port > 0, 71))
		return 71;
	if (check(tcp_listen_shared(loop, (uint16_t)port, 8) == -98, 72))
		return 72;
	if (check(close(fd) == 0, 70))
		return 70;

	fd = tcp_listen_ex(loop, 0, 8, 0x80000000u);
	if (check(fd >= 0, 73))
		return 73;
	port = local_port(fd);
	if (check(port > 0, 74))
		return 74;
	if (check(tcp_listen(loop, (uint16_t)port, 8) == -98, 75))
		return 75;
	if (check(tcp_listen_shared(loop, (uint16_t)port, 8) == -98, 76))
		return 76;
	if (check(close(fd) == 0, 73))
		return 73;

	fd = tcp_listen_ex(loop, 0, 8, 3);
	if (check(fd >= 0, 77))
		return 77;
	port = local_port(fd);
	if (check(port > 0, 77))
		return 77;
	fd2 = tcp_listen_shared(loop, (uint16_t)port, 8);
	if (check(fd2 >= 0, 78))
		return 78;
	if (check(tcp_listen(loop, (uint16_t)port, 8) == -98, 79))
		return 79;
	if (check(close(fd) == 0 && close(fd2) == 0, 77))
		return 77;

	fd = tcp_listen_ex(loop, 0, 8, 0x80000001u);
	if (check(fd >= 0, 100))
		return 100;
	port = local_port(fd);
	if (check(port > 0, 101))
		return 101;
	fd2 = tcp_listen_ex(loop, (uint16_t)port, 8, 0x80000001u);
	if (check(fd2 >= 0, 102))
		return 102;
	if (check(tcp_listen_ex(loop, (uint16_t)port, 8, 2) == -98, 103))
		return 103;
	if (check(close(fd) == 0 && close(fd2) == 0, 100))
		return 100;
	return 0;
}

static int mask_v6(const unsigned char *addr6)
{
	int32_t fd;
	int32_t fd2;
	int32_t port;

	fd = tcp_listen6_ex(addr6, 0, 8, 2);
	if (check(fd >= 0, 80))
		return 80;
	port = local_port(fd);
	if (check(port > 0, 81))
		return 81;
	if (check(tcp_listen6_shared(addr6, (uint16_t)port, 8) == -98, 82))
		return 82;
	if (check(close(fd) == 0, 80))
		return 80;

	fd = tcp_listen6_ex(addr6, 0, 8, 0x80000000u);
	if (check(fd >= 0, 83))
		return 83;
	port = local_port(fd);
	if (check(port > 0, 84))
		return 84;
	if (check(tcp_listen6(addr6, (uint16_t)port, 8) == -98, 85))
		return 85;
	if (check(tcp_listen6_shared(addr6, (uint16_t)port, 8) == -98, 86))
		return 86;
	if (check(close(fd) == 0, 83))
		return 83;

	fd = tcp_listen6_ex(addr6, 0, 8, 3);
	if (check(fd >= 0, 87))
		return 87;
	port = local_port(fd);
	if (check(port > 0, 87))
		return 87;
	fd2 = tcp_listen6_shared(addr6, (uint16_t)port, 8);
	if (check(fd2 >= 0, 88))
		return 88;
	if (check(tcp_listen6(addr6, (uint16_t)port, 8) == -98, 89))
		return 89;
	if (check(close(fd) == 0 && close(fd2) == 0, 87))
		return 87;

	fd = tcp_listen6_ex(addr6, 0, 8, 0x80000001u);
	if (check(fd >= 0, 104))
		return 104;
	port = local_port(fd);
	if (check(port > 0, 105))
		return 105;
	fd2 = tcp_listen6_ex(addr6, (uint16_t)port, 8, 0x80000001u);
	if (check(fd2 >= 0, 106))
		return 106;
	if (check(tcp_listen6_ex(addr6, (uint16_t)port, 8, 2) == -98, 107))
		return 107;
	if (check(close(fd) == 0 && close(fd2) == 0, 104))
		return 104;
	return 0;
}

static int run_tests(void)
{
	const uint32_t loop = 0x0100007Fu;
	int32_t fd;
	int32_t fd2;
	int32_t fd3;
	int32_t port;
	int32_t port2;
	int rc;

	if (check(init() == 0, 1))
		return 1;
	if (check(local_port(-1) < 0, 50))
		return 50;
	if (check(close(-1) < 0, 51))
		return 51;

	/* Default exclusive IPv4 listener: one owner, fast restart, traffic. */
	fd = tcp_listen(loop, 0, 8);
	if (check(fd >= 0, 2))
		return 2;
	port = local_port(fd);
	if (check(port > 0 && port < 65536 && local_port(fd) == port, 3))
		return 3;
	if (check(tcp_listen(loop, (uint16_t)port, 8) == -98, 4))
		return 4;
	if (check(tcp_listen_shared(loop, (uint16_t)port, 8) == -98, 5))
		return 5;
	if (check(tcp_listen_ex(loop, (uint16_t)port, 8, 0) == -98, 6))
		return 6;
	if (check(tcp_listen_ex(loop, (uint16_t)port, 8, 1) == -98, 7))
		return 7;
	if (traffic_v4(fd, (unsigned short)port))
		return 20;
	if (check(close(fd) == 0, 8))
		return 8;
	fd = tcp_listen(loop, (uint16_t)port, 8);
	if (check(fd >= 0, 9))
		return 9;
	if (check(local_port(fd) == port, 10))
		return 10;
	if (check(close(fd) == 0, 11))
		return 11;

	/* Explicit shared IPv4 listeners. */
	fd = tcp_listen_shared(loop, 0, 8);
	if (check(fd >= 0, 12))
		return 12;
	port = local_port(fd);
	if (check(port > 0, 13))
		return 13;
	fd2 = tcp_listen_shared(loop, (uint16_t)port, 8);
	if (check(fd2 >= 0, 14))
		return 14;
	if (check(tcp_listen(loop, (uint16_t)port, 8) == -98, 15))
		return 15;
	if (check(tcp_listen_ex(loop, (uint16_t)port, 8, 0) == -98, 16))
		return 16;
	fd3 = tcp_listen_ex(loop, (uint16_t)port, 8, 1);
	if (check(fd3 >= 0, 17))
		return 17;
	if (check(local_port(fd3) == port, 18))
		return 18;
	if (check(close(fd) == 0 && close(fd2) == 0 && close(fd3) == 0, 19))
		return 19;
	fd = tcp_listen(loop, (uint16_t)port, 8);
	if (check(fd >= 0, 190))
		return 190;
	if (check(close(fd) == 0, 191))
		return 191;
	rc = mask_v4(loop);
	if (rc)
		return rc;

	/* Default exclusive IPv6 loopback listener with traffic and restart. */
	fd = tcp_listen6(loop6, 0, 8);
	if (check(fd >= 0, 30))
		return 30;
	port = local_port(fd);
	if (check(port > 0, 31))
		return 31;
	if (check(tcp_listen6(loop6, (uint16_t)port, 8) == -98, 32))
		return 32;
	if (check(tcp_listen6_shared(loop6, (uint16_t)port, 8) == -98, 33))
		return 33;
	if (check(tcp_listen6_ex(loop6, (uint16_t)port, 8, 0) == -98, 34))
		return 34;
	if (check(tcp_listen6_ex(loop6, (uint16_t)port, 8, 1) == -98, 35))
		return 35;
	if (traffic_v6(fd, (unsigned short)port))
		return 60;
	if (check(close(fd) == 0, 36))
		return 36;
	fd = tcp_listen6(loop6, (uint16_t)port, 8);
	if (check(fd >= 0, 37))
		return 37;
	if (check(close(fd) == 0, 38))
		return 38;

	/* Explicit shared IPv6 listeners and wildcard address. */
	fd = tcp_listen6_shared(loop6, 0, 8);
	if (check(fd >= 0, 40))
		return 40;
	port = local_port(fd);
	if (check(port > 0, 41))
		return 41;
	fd2 = tcp_listen6_shared(loop6, (uint16_t)port, 8);
	if (check(fd2 >= 0, 42))
		return 42;
	if (check(tcp_listen6(loop6, (uint16_t)port, 8) == -98, 43))
		return 43;
	fd3 = tcp_listen6_ex(loop6, (uint16_t)port, 8, 1);
	if (check(fd3 >= 0, 44))
		return 44;
	if (check(local_port(fd3) == port, 45))
		return 45;
	if (check(close(fd) == 0 && close(fd2) == 0 && close(fd3) == 0, 46))
		return 46;
	port2 = port;
	fd = tcp_listen6(0, 0, 8);
	if (check(fd >= 0, 47))
		return 47;
	if (check(close(fd) == 0, 48))
		return 48;
	(void)port2;
	rc = mask_v6(loop6);
	if (rc)
		return rc;

	if (check(cleanup() == 0, 49))
		return 49;
	return 0;
}

void start(void)
{
	ExitProcess((unsigned int)run_tests());
}
