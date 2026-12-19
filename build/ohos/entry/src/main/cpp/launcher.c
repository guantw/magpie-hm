#include <errno.h>
#include <fcntl.h>
#include <hilog/log.h>
#include <limits.h>
#include <napi/native_api.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <spawn.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

#define INFO(...) OH_LOG_Print(LOG_APP, LOG_INFO, 0x1001, "MagpieGateway", __VA_ARGS__)
#define ERROR(...) OH_LOG_Print(LOG_APP, LOG_ERROR, 0x1001, "MagpieGateway", __VA_ARGS__)

// Keep the link out of argv, logs and files. The window owns one end of
// the socket. The native child uses the other as the web command's stdin.
struct Child {
    napi_threadsafe_function notify;
    pid_t pid;
    int socket;
    int errors;
    int log;
};

static void WaitGateway(pid_t pid) {
    int status;
    while (waitpid(pid, &status, 0) < 0) {
        if (errno == EINTR) continue;
        ERROR("gateway wait pid=%{public}d errno=%{public}d", pid, errno);
        return;
    }
    if (WIFSIGNALED(status)) {
        INFO("gateway exited pid=%{public}d signal=%{public}d", pid, WTERMSIG(status));
    } else {
        INFO("gateway exited pid=%{public}d status=%{public}d", pid, WEXITSTATUS(status));
    }
}

static void Changed(napi_env env, napi_value callback, void *context, void *data) {
    if (env) {
        napi_value receiver, link;
        napi_get_undefined(env, &receiver);
        napi_create_string_utf8(env, data ? data : "", NAPI_AUTO_LENGTH, &link);
        napi_call_function(env, receiver, callback, 1, &link, NULL);
    }
    free(data);
}

static void *Watch(void *arg) {
    struct Child *child = arg;
    char frames[64 * 1024];
    size_t used = 0;
    // Keep only the first 64 KiB of startup stderr in the app sandbox.
    // Continue draining the pipe after readiness so Go never blocks on it.
    struct pollfd fds[] = {{child->socket, POLLIN, 0}, {child->errors, POLLIN, 0}};
    size_t remaining = 64 * 1024;
    while (fds[0].fd >= 0 || fds[1].fd >= 0) {
        if (poll(fds, 2, -1) < 0) {
            if (errno == EINTR) continue;
            ERROR("poll errno=%{public}d", errno);
            break;
        }
        if (fds[1].revents) {
            char buf[4096];
            ssize_t size = read(child->errors, buf, sizeof(buf));
            if (size < 0 && errno == EINTR) continue;
            if (size <= 0) {
                fds[1].fd = -1;
            } else if (child->log >= 0 && remaining > 0) {
                size_t count = (size_t)size < remaining ? (size_t)size : remaining;
                if (write(child->log, buf, count) < 0) ERROR("log write errno=%{public}d", errno);
                remaining -= count;
            }
        }
        if (!fds[0].revents) continue;
        ssize_t n = read(child->socket, frames + used, sizeof(frames) - used);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) {
            fds[0].fd = -1;
            continue;
        }
        // A read may contain part of a frame or several complete ones.
        used += n;
        char *start = frames, *end;
        while ((end = memchr(start, '\n', frames + used - start))) {
            *end = '\0';
            if (strncmp(start, "[\"ready\",", 9) == 0) {
                INFO("gateway ready pid=%{public}d", child->pid);
                remaining = 0;
            }
            char *message = strdup(start);
            if (napi_call_threadsafe_function(child->notify, message, napi_tsfn_nonblocking) != napi_ok) {
                free(message);
            }
            start = end + 1;
        }
        used -= start - frames;
        memmove(frames, start, used);
        if (used == sizeof(frames)) {
            ERROR("gateway message too long");
            shutdown(child->socket, SHUT_RDWR);
            fds[0].fd = -1;
        }
    }
    if (child->log >= 0) close(child->log);
    close(child->errors);
    close(child->socket);
    // Restart can reuse the gateway port once the old process has exited.
    WaitGateway(child->pid);
    napi_call_threadsafe_function(child->notify, NULL, napi_tsfn_nonblocking);
    napi_release_threadsafe_function(child->notify, napi_tsfn_release);
    free(child);
    return NULL;
}

// The app process can see its private HNP. Start Go here so it inherits
// the same mount and can run the plugin host from that package.
static int SpawnGateway(pid_t *pid, char *home, char *temp, int control, int errors) {
    char *argv[] = {MAGPIE_GATEWAY, "--hap-gateway", home, temp, NULL};
    posix_spawn_file_actions_t actions;
    int err = posix_spawn_file_actions_init(&actions);
    if (err) return err;
    err = posix_spawn_file_actions_adddup2(&actions, control, STDIN_FILENO);
    if (!err) err = posix_spawn_file_actions_adddup2(&actions, errors, STDERR_FILENO);
    if (!err) err = posix_spawn(pid, argv[0], &actions, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&actions);
    return err;
}

static int Launch(napi_env env, napi_value *args) {
    char home[PATH_MAX], temp[PATH_MAX];
    if (napi_get_value_string_utf8(env, args[0], home, sizeof(home), NULL) != napi_ok) return -1;
    if (napi_get_value_string_utf8(env, args[1], temp, sizeof(temp), NULL) != napi_ok) return -1;
    INFO("starting gateway");
    int pair[2], errors[2];
    if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, pair) < 0) {
        ERROR("socketpair errno=%{public}d", errno);
        return -1;
    }
    if (pipe2(errors, O_CLOEXEC) < 0) {
        ERROR("stderr pipe errno=%{public}d", errno);
        close(pair[0]);
        close(pair[1]);
        return -1;
    }

    // Watch on a separate descriptor so shutting down the window can
    // interrupt the read even while the gateway is starting.
    struct Child *child = calloc(1, sizeof(*child));
    if (!child) goto failed;
    child->socket = fcntl(pair[0], F_DUPFD_CLOEXEC, 0);
    child->errors = errors[0];
    if (child->socket < 0) {
        ERROR("duplicate socket errno=%{public}d", errno);
        goto failed;
    }
    napi_value name;
    napi_create_string_utf8(env, "magpie", NAPI_AUTO_LENGTH, &name);
    if (napi_create_threadsafe_function(env, args[2], NULL, name, 0, 1, NULL, NULL, NULL, Changed,
                                        &child->notify) != napi_ok) {
        ERROR("cannot create ArkTS callback");
        goto failed;
    }
    int err = SpawnGateway(&child->pid, home, temp, pair[1], errors[1]);
    if (err) {
        ERROR("start HNP gateway errno=%{public}d", err);
        napi_release_threadsafe_function(child->notify, napi_tsfn_abort);
        goto failed;
    }
    INFO("started native gateway pid=%{public}d", child->pid);
    int dir = open(home, O_DIRECTORY | O_RDONLY | O_CLOEXEC);
    child->log = openat(dir, "gateway-startup.log", O_CREAT | O_TRUNC | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (child->log < 0) ERROR("startup log errno=%{public}d", errno);
    if (dir >= 0) close(dir);
    pthread_t thread;
    err = pthread_create(&thread, NULL, Watch, child);
    if (!err) {
        pthread_detach(thread);
        close(errors[1]);
        close(pair[1]);
        return pair[0];
    }
    ERROR("watch thread error=%{public}d", err);
    kill(child->pid, SIGKILL);
    WaitGateway(child->pid);
    napi_release_threadsafe_function(child->notify, napi_tsfn_abort);
    if (child->log >= 0) close(child->log);

failed:
    if (child && child->socket >= 0) close(child->socket);
    free(child);
    close(errors[0]);
    close(errors[1]);
    close(pair[0]);
    close(pair[1]);
    return -1;
}

static napi_value Start(napi_env env, napi_callback_info info) {
    napi_value args[3], result;
    size_t argc = 3;
    napi_get_cb_info(env, info, &argc, args, NULL, NULL);
    napi_create_int32(env, Launch(env, args), &result);
    return result;
}

// ArkTS sends short, one-line picker replies and tray events.
static napi_value Send(napi_env env, napi_callback_info info) {
    napi_value args[2];
    size_t argc = 2, size;
    int fd;
    napi_get_cb_info(env, info, &argc, args, NULL, NULL);
    if (napi_get_value_int32(env, args[0], &fd) != napi_ok) return NULL;
    if (napi_get_value_string_utf8(env, args[1], NULL, 0, &size) != napi_ok) return NULL;
    char *line = malloc(size + 1);
    if (!line || napi_get_value_string_utf8(env, args[1], line, size + 1, NULL) != napi_ok) {
        free(line);
        return NULL;
    }
    line[size++] = '\n';
    size_t sent = 0;
    while (sent < size) {
        ssize_t n = send(fd, line + sent, size - sent, MSG_NOSIGNAL);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) break;
        sent += n;
    }
    free(line);
    return NULL;
}

static napi_value Stop(napi_env env, napi_callback_info info) {
    napi_value arg;
    size_t argc = 1;
    int fd;
    napi_get_cb_info(env, info, &argc, &arg, NULL, NULL);
    napi_get_value_int32(env, arg, &fd);
    INFO("window closing gateway socket");
    shutdown(fd, SHUT_RDWR);
    close(fd);
    return NULL;
}

static napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor methods[] = {
        {"start", NULL, Start, NULL, NULL, NULL, napi_default, NULL},
        {"send", NULL, Send, NULL, NULL, NULL, napi_default, NULL},
        {"stop", NULL, Stop, NULL, NULL, NULL, napi_default, NULL}
    };
    napi_define_properties(env, exports, sizeof(methods) / sizeof(methods[0]), methods);
    return exports;
}

static napi_module module = {.nm_version = 1, .nm_register_func = Init, .nm_modname = "launcher"};

__attribute__((constructor)) static void Register(void) {
    napi_module_register(&module);
}
