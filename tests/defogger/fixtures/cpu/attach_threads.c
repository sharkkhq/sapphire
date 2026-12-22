#define _GNU_SOURCE
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/wait.h>
#include <unistd.h>

static pthread_barrier_t ready;
static int gate[2];
static volatile unsigned char changed = 0x90;
static unsigned char *parent_only;
static _Thread_local volatile sig_atomic_t delivered;
static unsigned char child_stack[65536] __attribute__((aligned(16)));

static void on_signal(int number) { delivered = number; }

__attribute__((noinline)) static void marker(void) { asm volatile("nop"); }
__attribute__((noinline)) static void restored(void) { asm volatile("nop"); }

static int separate(void *unused) {
    if (changed != 0x91) return 5;
    restored();
    marker();
    return 0;
}

static void *late(void *unused) {
    marker();
    restored();
    return NULL;
}

static void *worker(void *unused) {
    char command;
    pthread_t thread;
    pthread_barrier_wait(&ready);
    if (read(gate[0], &command, 1) == 1) {
        if (command == 's' || command == 'n') {
            raise(SIGUSR1);
            if (delivered != (command == 's' ? SIGUSR1 : 0)) abort();
            goto done;
        }
        marker();
        changed = 0x91;
        int status;
        pid_t pid = fork();
        if (pid == 0) _exit(separate(NULL));
        if (pid < 0 || waitpid(pid, &status, 0) != pid || status != 0) abort();
        // No SIGCHLD: Linux reports EVENT_CLONE even without CLONE_THREAD.
        pid = clone(separate, child_stack + sizeof(child_stack), command == 'v' ? CLONE_VM : 0, NULL);
        if (pid < 0 || waitpid(pid, &status, __WCLONE) != pid || status != 0) abort();
        if (pthread_create(&thread, NULL, late, NULL)) abort();
        pthread_join(thread, NULL);
        if (changed != 0x91) abort();
    done:
        puts("completed");
        pause();
    }
    return NULL;
}

int main(int argc, char **argv) {
    pthread_t thread;
    sigset_t mask;
    sigemptyset(&mask);
    sigaddset(&mask, SIGCHLD);
    pthread_sigmask(SIG_BLOCK, &mask, NULL);
    signal(SIGUSR1, on_signal);
    setbuf(stdout, NULL);
    if (argc != 2 || prctl(PR_SET_PTRACER, atoi(argv[1]), 0, 0, 0) || pipe(gate)) return 1;
    parent_only = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (parent_only == MAP_FAILED || madvise(parent_only, 4096, MADV_DONTFORK)) return 6;
    *parent_only = 0x90;
    pthread_barrier_init(&ready, NULL, 35);
    for (int i = 0; i < 34; ++i)
        if (pthread_create(&thread, NULL, worker, NULL)) return 2;
    pthread_barrier_wait(&ready);
    if (argv[1][0] == '0') raise(SIGUSR1);
    printf("%p %p %p %p\n", marker, restored, &changed, parent_only);
    char command = getchar();
    if (write(gate[1], &command, 1) != 1) return 3;
    if (getchar() != 'q') return 4;
    marker();
    restored();
    return *parent_only != 0x90;
}
