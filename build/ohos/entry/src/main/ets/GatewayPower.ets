import { window } from '@kit.ArkUI';
import { commonEventManager, runningLock } from '@kit.BasicServicesKit';

// The gateway decides when it is busy or shared. The PC can suspend that
// request on a forced sleep, without changing the user's setting.
export class GatewayPower {
  private mode: string = 'off';
  private main?: window.Window;
  private lock?: runningLock.RunningLock;
  private events?: commonEventManager.CommonEventSubscriber;
  private starting: boolean = false;
  private sleeping: boolean = false;
  private screen: boolean = false;

  attach(main: window.Window): void {
    this.main = main;
    this.apply();
  }

  set(mode: string): void {
    this.mode = mode;
    this.apply();
  }

  private apply(): void {
    const active = !this.sleeping && this.mode !== 'off';
    if (this.lock) {
      try {
        if (!active && this.lock.isHolding()) {
          this.lock.unhold();
        } else if (active && !this.lock.isHolding()) {
          this.lock.hold(-1);
        }
      } catch {
        console.warn('Magpie could not change the idle sleep lock');
      }
    } else if (active && !this.starting && this.main) {
      this.starting = true;
      this.start().catch(() => {
        console.warn('Magpie could not acquire the idle sleep lock');
      }).finally(() => { this.starting = false; });
    }

    const screen = !this.sleeping && this.mode === 'display';
    if (this.main && screen !== this.screen) {
      this.screen = screen;
      this.main.setWindowKeepScreenOn(screen).catch(() => {
        console.warn('Magpie could not change screen wakefulness');
      });
    }
  }

  private async start(): Promise<void> {
    const type = runningLock.RunningLockType.BACKGROUND_USER_IDLE;
    if (!runningLock.isSupported(type)) {
      console.warn('Magpie idle sleep lock is unavailable on this device');
      return;
    }
    const lock = await runningLock.create('Magpie gateway', type);
    const enter = commonEventManager.Support.COMMON_EVENT_ENTER_FORCE_SLEEP;
    const exit = commonEventManager.Support.COMMON_EVENT_EXIT_FORCE_SLEEP;
    const events = await commonEventManager.createSubscriber({ events: [enter, exit] });
    if (!this.main) {
      return;
    }
    commonEventManager.subscribe(events, (err, data) => {
      if (err?.code) {
        return;
      }
      this.sleeping = data.event === enter;
      this.apply();
    });
    this.events = events;
    this.lock = lock;
    this.apply();
  }

  close(): void {
    this.set('off');
    this.main = undefined;
    if (this.events) {
      commonEventManager.unsubscribe(this.events);
    }
  }
}
