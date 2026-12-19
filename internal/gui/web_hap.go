//go:build magpie_hap

package gui

import (
	"bufio"
	"encoding/json"
	"errors"
	"io"
	"path/filepath"
	"strconv"
	"strings"
	"sync"

	"github.com/yetone/magpie/internal/awake"
	"github.com/yetone/magpie/internal/backup"
	"github.com/yetone/magpie/internal/plugin"
	"github.com/yetone/magpie/internal/settings"
)

// The native child and its window alone share this socket. In particular
// there is no filesystem bridge in ArkWeb, including a remote window.
type hapHost struct {
	webHost
	out    io.Writer
	mu     sync.Mutex
	answer chan shellReply
}

type shellReply struct {
	Action string `json:"action"`
	Value  string `json:"value"`
	Error  string `json:"error"`
}

// HarmonyWindow attaches the window before the backend opens its files.
// Reactivate only folders still named by the backup and plugin settings.
// A revoked grant must not keep the rest of the gateway from starting.
func HarmonyWindow(socket io.ReadWriter, closed func()) func(*Web) {
	h := &hapHost{out: socket, answer: make(chan shellReply)}
	nativeWindow = func(base webHost) Windows {
		h.webHost = base
		go func() {
			h.read(socket)
			closed()
		}()
		pausable.Store(true)
		awake.UseWindow(func(mode string) error { return h.send("awake", mode) })
		if c, _ := backup.LoadAuto(); c.Dir != "" {
			_, _ = h.ask("activate", c.Dir, "backup")
		}
		for _, p := range plugin.Load().Plugins {
			if filepath.IsAbs(p.Spec) {
				_, _ = h.ask("activate", p.Spec, "plugin")
			}
		}
		onLang = func() { h.send("tray") }
		onPaused = onLang
		return h
	}
	return func(w *Web) {
		h.send("ready", w.Link)
	}
}

// A frame is one JSON line, written as a unit on the socket. Only picker
// and folder requests wait for an answer, one at a time. Window events
// (including Quit while a picker is up) remain independent.
func (h *hapHost) send(op string, args ...string) error {
	return json.NewEncoder(h.out).Encode(append([]string{op}, args...))
}

func (h *hapHost) ask(op string, args ...string) (string, error) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if err := h.send(op, args...); err != nil {
		return "", err
	}
	r, ok := <-h.answer
	if !ok {
		return "", io.EOF
	}
	if r.Error != "" {
		return "", errors.New(r.Error)
	}
	return r.Value, nil
}

func (h *hapHost) read(socket io.Reader) {
	defer close(h.answer)
	s := bufio.NewScanner(socket)
	for s.Scan() {
		var r shellReply
		if json.Unmarshal(s.Bytes(), &r) != nil {
			return
		}
		switch r.Action {
		case "reply":
			h.answer <- r
		case "tray":
			h.menu(r.Value)
		case "click":
			if settings.Shared().Tray == "window" {
				h.ShowMain("")
			} else {
				h.send("panel")
			}
		case "pause", "resume":
			go func() {
				var out pauseJSON
				if r.Action == "pause" {
					out = pauseGateway()
				} else {
					out = resumeGateway()
				}
				if out.Error != "" || out.Fix != nil {
					h.ShowMain("settings")
				}
			}()
		}
	}
}

func (h *hapHost) menu(locale string) {
	paused := pausedNow()
	lang := trayLang(settings.Shared().Lang, func() string { return locale })
	l := trayMenuLabels(lang, Version, "", paused)
	action := "pause"
	if paused {
		action = "resume"
	}
	h.send("menu", l.open, l.pause, l.version, l.restart, l.quit, action)
}

func (h *hapHost) pickDirectory(purpose string) (string, error) {
	return h.ask("pick", purpose)
}

func (h *hapHost) OpenFolder(dir string) error {
	switch {
	case dir == backup.AutoDefaultDir():
		_, err := h.ask("backups", dir)
		return err
	case dir == settings.Dir(), dir == filepath.Join(settings.Dir(), "sync"):
		_, err := h.ask("folder", dir)
		return err
	case strings.HasPrefix(dir, "/storage/"):
		_, err := h.ask("reveal", dir)
		return err
	default:
		return h.webHost.OpenFolder(dir)
	}
}

func (h *hapHost) ShowMain(view string)          { h.send("main", view) }
func (h *hapHost) HidePanel()                    { h.send("hide") }
func (h *hapHost) Quit()                         { h.send("quit") }
func (h *hapHost) OpenRemote(link, title string) { h.send("remote", link, title) }

func (h *hapHost) FitPanel(height int, _ Glide) {
	_, height = panelFrame(height, 1, 0)
	h.send("fit", strconv.Itoa(height))
}
