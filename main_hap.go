//go:build openharmony && magpie_hap

package main

/*
#cgo LDFLAGS: -lhilog_ndk.z
#include <hilog/log.h>
#include <stdlib.h>

static inline void gatewayLog(const char *error) {
	if (error) {
		OH_LOG_Print(LOG_APP, LOG_ERROR, 0x1001, "MagpieGateway", "child setup failed: %{public}s", error);
	} else {
		OH_LOG_Print(LOG_APP, LOG_INFO, 0x1001, "MagpieGateway", "HNP gateway entering magpie web");
	}
}
*/
import "C"

import (
	"os"
	"path/filepath"
	"unsafe"

	"github.com/yetone/magpie/internal/plugin"
)

// The window starts the private HNP with the app's directories and a
// connected socket on stdin. Leave other CLI invocations alone.
func init() {
	if len(os.Args) != 4 || os.Args[1] != "--hap-gateway" {
		return
	}
	if err := setupGateway(os.Args[2], os.Args[3]); err != nil {
		message := C.CString(err.Error())
		C.gatewayLog(message)
		C.free(unsafe.Pointer(message))
		os.Exit(1)
	}
	C.gatewayLog(nil)
	os.Args = []string{"magpie", "web", "--gateway", "--no-open", "--addr", "127.0.0.1:0"}
}

func setupGateway(home, temp string) error {
	if err := os.Chdir(home); err != nil {
		return err
	}
	if err := os.Setenv("HOME", home); err != nil {
		return err
	}
	if err := os.Setenv("TMPDIR", temp); err != nil {
		return err
	}
	if err := plugin.SetHAPBun(filepath.Dir(os.Args[0])); err != nil {
		return err
	}
	return os.Setenv("PATH", "/system/bin")
}
