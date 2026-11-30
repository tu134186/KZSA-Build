#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <sys/stat.h>

// 这个函数在 dyld 加载完、main 之前就会执行。
// 只要它写下第一行，就证明二进制能被系统加载（签名/架构没问题）。
static void kd_write(const char *msg) {
    const char *paths[3];
    char tmpbuf[600];
    int n = 0;
    paths[n++] = "/var/mobile/Library/KuaiDi/launch.log";
    const char *td = getenv("TMPDIR");
    if (td) {
        snprintf(tmpbuf, sizeof tmpbuf, "%s/launch.log", td);
        paths[n++] = tmpbuf;
    }
    paths[n++] = "/tmp/launch.log";

    time_t t = time(NULL);
    struct tm tmv;
    localtime_r(&t, &tmv);
    char ts[64];
    strftime(ts, sizeof ts, "%H:%M:%S", &tmv);

    for (int i = 0; i < n; i++) {
        FILE *f = fopen(paths[i], "a");
        if (f) {
            fprintf(f, "[%s] %s\n", ts, msg);
            fclose(f);
        }
    }
}

__attribute__((constructor))
static void kd_ctor(void) {
    mkdir("/var/mobile/Library/KuaiDi", 0777);
    kd_write("0 ctor: 进程已启动，dyld 加载成功");
}