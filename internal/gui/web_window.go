package gui

import (
	"errors"
	"net"
	"net/http"

	"github.com/yetone/magpie/internal/update"
)

// The HAP owns a native window around its private loopback page. A
// browser connecting through Browser access never gets that window.
var nativeWindow func(webHost) Windows

type nativeShell interface {
	Windows
	pickDirectory(purpose string) (string, error)
}

func hasShell(w Windows) bool { _, ok := w.(nativeShell); return ok }

// Check the listener itself. StartWeb's link uses a loopback URL even
// for wildcard listeners. Restore folder grants before startBackend.
func startWebPage(addr string, quit func()) http.Handler {
	host, _, _ := net.SplitHostPort(addr)
	var window Windows = webHost{quit}
	if nativeWindow != nil && net.ParseIP(host).IsLoopback() {
		window = nativeWindow(webHost{quit})
	}
	gw := startBackend()
	if hasShell(window) {
		startAppPage(window, gw)
	}
	return Handler(window, gw)
}

func windowPrefs(w Windows, boot map[string]any) {
	if hasShell(w) {
		boot["nativeWindow"] = true
	}
	if manager := update.BundleManager(); manager != "" {
		boot["bundleManager"] = manager
	}
}

// A HAP has no public Downloads directory of its own. Choose the
// destination before moving sign-ins or issuing a certificate. An empty
// answer must never turn into a relative path inside the app.
func exportDirectory(w Windows) (string, error) {
	if h, ok := w.(nativeShell); ok {
		dir, err := h.pickDirectory("export")
		if err == nil && dir == "" {
			err = errors.New("export canceled")
		}
		return dir, err
	}
	return downloads(), nil
}

func chooseDirectory(w Windows, purpose, title string) (string, error) {
	if h, ok := w.(nativeShell); ok {
		return h.pickDirectory(purpose)
	}
	return w.ChooseFolder(title)
}
