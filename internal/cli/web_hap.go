//go:build magpie_hap

package cli

import (
	"os"
	"syscall"

	"github.com/yetone/magpie/internal/gui"
)

// Only the owning window has the other end of the native child's stdin.
// Losing it drains the gateway just as closing the desktop app does.
func init() {
	reportWeb = gui.HarmonyWindow(os.Stdin, func() {
		_ = syscall.Kill(os.Getpid(), syscall.SIGTERM)
	})
}
