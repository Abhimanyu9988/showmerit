# Release Notes for v41.10.7

> [!WARNING]
> Electron 41.x.y has reached end-of-support as per the project's [support policy](https://www.electronjs.org/docs/latest/tutorial/electron-timelines#version-support-policy). Developers and applications are encouraged to upgrade to a newer version of Electron.

## Fixes

* Fixed an issue on Linux where the system theme color appeared at the top edge of frameless windows. [#53006](https://github.com/electron/electron/pull/53006) <sup>(Also in [42](https://github.com/electron/electron/pull/52978), [43](https://github.com/electron/electron/pull/52179))</sup>
* Fixed running under tsx import transpilation. [#53003](https://github.com/electron/electron/pull/53003) <sup>(Also in [42](https://github.com/electron/electron/pull/52046), [43](https://github.com/electron/electron/pull/51978))</sup>
* Fixed shutdown crash on windows when power monitor notifications were subscribed. [#52999](https://github.com/electron/electron/pull/52999) <sup>(Also in [42](https://github.com/electron/electron/pull/50893))</sup>
* Fixed the context menu in a detached DevTools window focusing the inspected page's window instead of the DevTools window. [#53002](https://github.com/electron/electron/pull/53002) <sup>(Also in [42](https://github.com/electron/electron/pull/51864), [43](https://github.com/electron/electron/pull/51863))</sup>
* Fixed titleBarOverlay.color set to `rgba(0,0,0,0)` failing back to default frame color. [#53004](https://github.com/electron/electron/pull/53004) <sup>(Also in [42](https://github.com/electron/electron/pull/52976), [43](https://github.com/electron/electron/pull/52010))</sup>
## Other Changes

* Backported fixes from upstream ANGLE, Chromium, Dawn, Skia and V8. [#52997](https://github.com/electron/electron/pull/52997) 
* Backported fixes from upstream Chromium and V8. [#53059](https://github.com/electron/electron/pull/53059) 

