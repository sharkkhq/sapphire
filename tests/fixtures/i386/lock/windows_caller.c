// tests/fixtures/i386/lock/windows_caller.c — Freestanding Win32 i386 C caller for std/i386/lock.asm
// Builds as a PE32 executable (no CRT), loads lock32.dll at runtime, and verifies:
// API/state errors, holder diagnostics, bounded timeout/wait, child-process contention,
// graceful handoff and owner death (TerminateProcess) releasing the OS lock.
// Child modes (internal): --hold <path> <label>, --brief <path> <label>.

typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;
typedef unsigned long long u64;
typedef int i32;
typedef void *HANDLE;

struct Lock {
	i32 handle;
	i32 meta_handle;
	u32 state;
	u32 flags;
	u32 pad;
};
struct LockHolder {
	u32 pid;
	u32 label_len;
	u64 acquired_ns;
	u8 label[64];
};
struct StartupInfoA {
	u32 cb;
	char *lpReserved;
	char *lpDesktop;
	char *lpTitle;
	u32 dwX, dwY, dwXSize, dwYSize;
	u32 dwXCountChars, dwYCountChars;
	u32 dwFillAttribute, dwFlags;
	u16 wShowWindow, cbReserved2;
	u8 *lpReserved2;
	HANDLE hStdInput, hStdOutput, hStdError;
};
struct ProcessInformation {
	HANDLE hProcess;
	HANDLE hThread;
	u32 dwProcessId;
	u32 dwThreadId;
};

__declspec(dllimport) void *__stdcall LoadLibraryA(const char *);
__declspec(dllimport) void *__stdcall GetProcAddress(void *, const char *);
__declspec(dllimport) void __stdcall ExitProcess(u32);
__declspec(dllimport) u32 __stdcall GetCurrentProcessId(void);
__declspec(dllimport) u32 __stdcall GetModuleFileNameA(void *, char *, u32);
__declspec(dllimport) char *__stdcall GetCommandLineA(void);
__declspec(dllimport) u32 __stdcall CreateProcessA(void *, char *, void *, void *, i32, u32, void *, void *, struct StartupInfoA *, struct ProcessInformation *);
__declspec(dllimport) u32 __stdcall WaitForSingleObject(void *, u32);
__declspec(dllimport) u32 __stdcall TerminateProcess(void *, u32);
__declspec(dllimport) u32 __stdcall GetExitCodeProcess(void *, u32 *);
__declspec(dllimport) u32 __stdcall CloseHandle(void *);
__declspec(dllimport) void __stdcall Sleep(u32);
__declspec(dllimport) u64 __stdcall GetTickCount64(void);
__declspec(dllimport) void *__stdcall GetStdHandle(i32);
__declspec(dllimport) u32 __stdcall WriteFile(void *, const void *, u32, u32 *, void *);

typedef i32 (__cdecl *lock_open)(struct Lock *, const char *);
typedef i32 (__cdecl *lock_try)(struct Lock *);
typedef i32 (__cdecl *lock_try_labeled)(struct Lock *, const char *, u32);
typedef i32 (__cdecl *lock_acquire)(struct Lock *, u64);
typedef i32 (__cdecl *lock_acquire_labeled)(struct Lock *, u64, const char *, u32);
typedef i32 (__cdecl *lock_release)(struct Lock *);
typedef i32 (__cdecl *lock_close)(struct Lock *);
typedef i32 (__cdecl *lock_holder)(struct Lock *, struct LockHolder *);

struct Api {
	lock_open open;
	lock_try try_lock;
	lock_try_labeled try_labeled;
	lock_acquire acquire;
	lock_acquire_labeled acquire_labeled;
	lock_release release;
	lock_close close;
	lock_holder holder;
};

static struct Api api;
static u32 current_pid;

static void zero_mem(void *p, u32 n) {
	u8 *b = (u8 *)p;
	while (n) {
		*b++ = 0;
		n--;
	}
}
static u32 str_len(const char *s) {
	u32 n = 0;
	if (!s) return 0;
	while (s[n]) n++;
	return n;
}
static int bytes_eq(const u8 *a, const char *b, u32 n) {
	u32 i = 0;
	while (i < n) {
		if (a[i] != (u8)b[i]) return 0;
		i++;
	}
	return 1;
}
static void append_str(char *dst, u32 *pos, const char *src) {
	while (*src) dst[(*pos)++] = *src++;
}
static void fail(u32 code) { ExitProcess(100 + code); }
static void print_ok(void) {
	u32 n = 0;
	void *out = GetStdHandle(-11);
	const char msg[] = "LOCK32_OK\r\n";
	WriteFile(out, msg, sizeof(msg) - 1, &n, 0);
}

static int split_args(char *s, char *tok[4]) {
	int n = 0;
	while (*s && n < 4) {
		while (*s == ' ' || *s == '\t') s++;
		if (!*s) break;
		if (*s == '"') {
			s++;
			tok[n++] = s;
			while (*s && *s != '"') s++;
			if (*s) *s++ = 0;
		} else {
			tok[n++] = s;
			while (*s && *s != ' ' && *s != '\t') s++;
			if (*s) *s++ = 0;
		}
	}
	return n;
}

static int load_api(void) {
	void *h = LoadLibraryA("lock32.dll");
	if (!h) return 0;
	api.open = (lock_open)GetProcAddress(h, "open");
	api.try_lock = (lock_try)GetProcAddress(h, "try");
	api.try_labeled = (lock_try_labeled)GetProcAddress(h, "try_labeled");
	api.acquire = (lock_acquire)GetProcAddress(h, "acquire");
	api.acquire_labeled = (lock_acquire_labeled)GetProcAddress(h, "acquire_labeled");
	api.release = (lock_release)GetProcAddress(h, "release");
	api.close = (lock_close)GetProcAddress(h, "close");
	api.holder = (lock_holder)GetProcAddress(h, "holder");
	return api.open && api.try_lock && api.try_labeled && api.acquire &&
	       api.acquire_labeled && api.release && api.close && api.holder;
}

static int spawn_child(const char *exe, const char *mode, const char *path,
                       const char *label, struct ProcessInformation *pi) {
	char cmd[1024];
	u32 pos = 0;
	struct StartupInfoA si;
	cmd[pos++] = '"';
	append_str(cmd, &pos, exe);
	cmd[pos++] = '"';
	cmd[pos++] = ' ';
	append_str(cmd, &pos, mode);
	cmd[pos++] = ' ';
	append_str(cmd, &pos, path);
	cmd[pos++] = ' ';
	append_str(cmd, &pos, label);
	cmd[pos] = 0;
	zero_mem(&si, sizeof(si));
	si.cb = sizeof(si);
	zero_mem(pi, sizeof(*pi));
	return CreateProcessA(0, cmd, 0, 0, 0, 0, 0, 0, &si, pi) != 0;
}

static void reap_child(struct ProcessInformation *pi, u32 timeout, u32 *exit_code) {
	u32 code = 0;
	WaitForSingleObject(pi->hProcess, timeout);
	GetExitCodeProcess(pi->hProcess, &code);
	CloseHandle(pi->hThread);
	CloseHandle(pi->hProcess);
	if (exit_code) *exit_code = code;
}

static void kill_child(struct ProcessInformation *pi) {
	TerminateProcess(pi->hProcess, 1);
	WaitForSingleObject(pi->hProcess, 5000);
	CloseHandle(pi->hThread);
	CloseHandle(pi->hProcess);
}

static int wait_holder(struct Lock *lk, u32 expect_pid, const char *expect_label) {
	u32 label_len = str_len(expect_label);
	for (u32 i = 0; i < 400; i++) {
		struct LockHolder info;
		zero_mem(&info, sizeof(info));
		i32 r = api.holder(lk, &info);
		if (r == 1 && info.pid == expect_pid) {
			if (info.label_len != label_len) return 0;
			return bytes_eq(info.label, expect_label, label_len);
		}
		if (r < 0 && r != 2) return 0;
		Sleep(10);
	}
	return 0;
}

static void child_hold(const char *path, const char *label) {
	struct Lock lk;
	zero_mem(&lk, sizeof(lk));
	if (api.open(&lk, path) != 0) ExitProcess(20);
	if (api.acquire_labeled(&lk, 2000000000ULL, label, str_len(label)) != 0)
		ExitProcess(21);
	for (u32 i = 0; i < 300; i++) Sleep(100);
	api.release(&lk);
	api.close(&lk);
	ExitProcess(0);
}

static void child_brief(const char *path, const char *label) {
	struct Lock lk;
	zero_mem(&lk, sizeof(lk));
	if (api.open(&lk, path) != 0) ExitProcess(30);
	if (api.acquire_labeled(&lk, 2000000000ULL, label, str_len(label)) != 0)
		ExitProcess(31);
	Sleep(200);
	if (api.release(&lk) != 0) ExitProcess(32);
	if (api.close(&lk) != 0) ExitProcess(33);
	ExitProcess(0);
}

static void run_parent(const char *path, int interop) {
	struct Lock lk, lk2;
	struct LockHolder info;
	char exe[260];
	struct ProcessInformation pi;
	u32 exit_code = 0;

	// 1. Negative API/state checks and self holder diagnostics.
	zero_mem(&lk, sizeof(lk));
	if (api.open(0, path) != -22) fail(1);
	if (api.open(&lk, 0) != -22) fail(2);
	if (api.open(&lk, path) != 0) fail(3);
	if (api.open(&lk, path) != -16) fail(4);
	if (api.try_labeled(&lk, "0123456789012345678901234567890123456789012345678901234567890123", 64) != -34) fail(5);
	if (api.try_labeled(&lk, 0, 1) != -22) fail(6);
	if (api.try_labeled(&lk, "win-self", 8) != 0) fail(7);
	if (api.try_lock(&lk) != -16) fail(8);
	zero_mem(&info, sizeof(info));
	if (api.holder(&lk, &info) != 1) fail(9);
	if (info.pid != current_pid || info.label_len != 8 ||
	    !bytes_eq(info.label, "win-self", 8) || info.acquired_ns == 0) fail(10);
	if (api.holder(&lk, 0) != -22 || api.holder(0, &info) != -22) fail(11);
	if (api.release(&lk) != 0) fail(12);
	if (api.release(&lk) != -16) fail(13);
	if (api.try_lock(&lk) != 0) fail(14);
	if (api.release(&lk) != 0) fail(15);
	zero_mem(&info, sizeof(info));
	if (api.holder(&lk, &info) != 0) fail(16);
	if (api.close(&lk) != 0) fail(17);
	if (api.close(&lk) != 0) fail(18);
	if (api.try_lock(&lk) != -16 || api.release(&lk) != -16) fail(19);
	zero_mem(&lk, sizeof(lk));
	{
		const char *bad = "Z:\\sapphire_no_such_lock_dir_310\\x.lock";
		if (api.open(&lk, bad) >= 0) fail(20);
	}
	// Corrupt close/release error propagation and invalidation.
	zero_mem(&lk, sizeof(lk));
	if (api.open(&lk, path) != 0) fail(21);
	lk.handle = 0x1234567;
	if (api.close(&lk) >= 0) fail(22);
	if (lk.state != 0) fail(23);
	if (api.close(&lk) != 0) fail(24);
	zero_mem(&lk, sizeof(lk));
	if (api.open(&lk, path) != 0) fail(25);
	if (api.try_lock(&lk) != 0) fail(26);
	lk.handle = 0x1234567;
	if (api.release(&lk) >= 0) fail(27);
	if (lk.state != 3) fail(28);
	if (api.try_lock(&lk) != -16) fail(29);
	if (api.close(&lk) >= 0) fail(30);
	if (lk.state != 0) fail(31);
	if (api.close(&lk) != 0) fail(32);
	// Unrelated probe read failures (invalid handle) propagate, never BUSY/free.
	zero_mem(&lk, sizeof(lk));
	zero_mem(&info, sizeof(info));
	if (api.open(&lk, path) != 0) fail(62);
	{
		i32 saved = lk.handle;
		lk.handle = 0x1234567;
		if (api.holder(&lk, &info) != -5) fail(63);
		lk.handle = saved;
	}
	if (api.close(&lk) != 0) fail(64);

	// 2. Same-process contention + bounded timeout.
	zero_mem(&lk, sizeof(lk));
	zero_mem(&lk2, sizeof(lk2));
	if (api.open(&lk, path) != 0) fail(33);
	if (api.open(&lk2, path) != 0) fail(34);
	if (api.try_lock(&lk) != 0) fail(35);
	{
		u64 start = GetTickCount64();
		if (api.acquire(&lk2, 50000000ULL) != 1) fail(36);
		u64 elapsed = GetTickCount64() - start;
		if (elapsed < 20) fail(37);
	}
	if (api.release(&lk) != 0) fail(38);
	if (api.close(&lk) != 0) fail(39);
	if (api.close(&lk2) != 0) fail(40);

	// 3. Multi-process holder diagnostics, timeout, owner death release.
	if (!GetModuleFileNameA(0, exe, sizeof(exe))) fail(41);
	if (!spawn_child(exe, "--hold", path, "win-hold", &pi)) fail(42);
	zero_mem(&lk, sizeof(lk));
	if (api.open(&lk, path) != 0) fail(43);
	if (!wait_holder(&lk, pi.dwProcessId, "win-hold")) fail(44);
	if (api.try_lock(&lk) != 1) fail(45);
	{
		u64 start = GetTickCount64();
		if (api.acquire(&lk, 50000000ULL) != 1) fail(46);
		u64 elapsed = GetTickCount64() - start;
		if (elapsed < 20) fail(47);
	}
	kill_child(&pi);
	zero_mem(&info, sizeof(info));
	if (api.holder(&lk, &info) != 0) fail(48);
	if (api.acquire_labeled(&lk, 2000000000ULL, "win-dad", 7) != 0) fail(49);
	zero_mem(&info, sizeof(info));
	if (api.holder(&lk, &info) != 1) fail(50);
	if (info.pid != current_pid || info.label_len != 7 ||
	    !bytes_eq(info.label, "win-dad", 7)) fail(51);
	if (api.release(&lk) != 0) fail(52);
	if (api.close(&lk) != 0) fail(53);

	// 4. Graceful handoff waits for a brief child holder, then acquires.
	if (!spawn_child(exe, "--brief", path, "win-brief", &pi)) fail(54);
	zero_mem(&lk, sizeof(lk));
	if (api.open(&lk, path) != 0) fail(55);
	if (!wait_holder(&lk, pi.dwProcessId, "win-brief")) fail(56);
	{
		u64 start = GetTickCount64();
		if (api.acquire_labeled(&lk, 2000000000ULL, "win-wait", 8) != 0) fail(57);
		u64 elapsed = GetTickCount64() - start;
		if (elapsed < 50) fail(58);
	}
	if (api.release(&lk) != 0) fail(59);
	if (api.close(&lk) != 0) fail(60);
	reap_child(&pi, 5000, &exit_code);
	if (exit_code != 0) fail(61);
	// The 64-bit implementation publishes the same wire format. Verify its
	// live PID, label and ownership from the 32-bit consumer, then crash release.
	if (interop) {
		zero_mem(&lk, sizeof(lk));
		if (api.open(&lk, path) != 0) fail(65);
		if (!spawn_child("..\\lock.exe", "--mode hold --path", path, "--label x64", &pi)) fail(66);
		int known = wait_holder(&lk, pi.dwProcessId, "x64");
		i32 busy = api.try_lock(&lk);
		kill_child(&pi);
		if (!known || busy != 1) fail(67);
		if (api.acquire(&lk, 2000000000ULL) != 0) fail(68);
		if (api.close(&lk) != 0) fail(69);
	}

	print_ok();
	ExitProcess(0);
}

void start(void) {
	char *cmdline = GetCommandLineA();
	char *tok[4];
	int n = split_args(cmdline, tok);
	if (!load_api()) ExitProcess(2);
	current_pid = GetCurrentProcessId();
	if (n == 1) run_parent("lock32_test.lock", 0);
	if (n == 2 && str_len(tok[1]) == 9 && bytes_eq((u8 *)tok[1], "--interop", 9))
		run_parent("lock32_test.lock", 1);
	if (n == 4 && tok[1][0] == '-' && tok[1][1] == '-' && tok[1][2] == 'h' && tok[1][3] == 'o' && tok[1][4] == 'l' && tok[1][5] == 'd' && tok[1][6] == 0) {
		child_hold(tok[2], tok[3]);
	} else if (n == 4 && tok[1][0] == '-' && tok[1][1] == '-' && tok[1][2] == 'b' && tok[1][3] == 'r' && tok[1][4] == 'i' && tok[1][5] == 'e' && tok[1][6] == 'f' && tok[1][7] == 0) {
		child_brief(tok[2], tok[3]);
	}
	ExitProcess(3);
}
