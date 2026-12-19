//go:build !openharmony || !magpie_hap

package plugin

import (
	"context"
	"os/exec"

	"github.com/yetone/magpie/internal/proc"
)

func command(ctx context.Context, name string, args ...string) *exec.Cmd {
	return proc.CommandContext(ctx, name, args...)
}

func logBunFailure(string, error, bool) {}
