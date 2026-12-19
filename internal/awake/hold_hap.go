//go:build magpie_hap

package awake

// UseWindow connects Keep to the HAP that owns the system lock. The window
// releases it on a forced sleep or if the gateway process goes away.
func UseWindow(set func(string) error) {
	hold = func(display bool) (func(), error) {
		mode := "system"
		if display {
			mode = "display"
		}
		if err := set(mode); err != nil {
			return nil, err
		}
		return func() { _ = set("off") }, nil
	}
}
