//go:build openharmony && magpie_hap

package plugin

/*
#cgo LDFLAGS: -lhilog_ndk.z
#include <errno.h>
#include <hilog/log.h>
#include <stdlib.h>
#include <unistd.h>

static void bunStartFailed(const char *loader, int code) {
	int check = access(loader, X_OK) == 0 ? 0 : errno;
	OH_LOG_Print(LOG_APP, LOG_ERROR, 0x1001, "MagpieGateway",
		"Bun muslbin exec errno=%{public}d X_OK errno=%{public}d", code, check);
}

static void bunVersionFailed(int code, int signal) {
	OH_LOG_Print(LOG_APP, LOG_ERROR, 0x1001, "MagpieGateway",
		"Bun version probe exit=%{public}d signal=%{public}d", code, signal);
}
*/
import "C"

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
	"unsafe"

	"github.com/yetone/magpie/internal/proc"
)

var hapLibs, hapBun, hapLoader string

// HarmonyOS installs the runtime next to the gateway in its private HNP.
func SetHAPBun(dir string) error {
	hapLibs = dir
	hapBun = filepath.Join(dir, "bun")
	hapLoader = filepath.Join(dir, "muslbin")
	return os.Setenv("MAGPIE_BUN", hapBun)
}

// Version probes, package management and the host all need the same loader.
func command(ctx context.Context, name string, args ...string) *exec.Cmd {
	if name != hapBun {
		return proc.CommandContext(ctx, name, args...)
	}
	args = append([]string{"--library-path", hapLibs, name}, args...)
	return proc.CommandContext(ctx, hapLoader, args...)
}

// Only log the packaged loader's status. Plugin arguments, environment
// and stderr can carry credentials.
func logBunFailure(bun string, err error, version bool) {
	if bun != hapBun || err == nil {
		return
	}
	var path *os.PathError
	var code syscall.Errno
	if errors.As(err, &path) && path.Path == hapLoader && errors.As(path.Err, &code) {
		loader := C.CString(hapLoader)
		C.bunStartFailed(loader, C.int(code))
		C.free(unsafe.Pointer(loader))
		return
	}
	var exit *exec.ExitError
	if version && errors.As(err, &exit) {
		var signal syscall.Signal
		if status, ok := exit.Sys().(syscall.WaitStatus); ok && status.Signaled() {
			signal = status.Signal()
		}
		C.bunVersionFailed(C.int(exit.ExitCode()), C.int(signal))
	}
}
