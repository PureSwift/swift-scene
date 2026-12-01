// Apple's USDKit framework, for platforms that don't ship it: `SceneUSDKit` implements USDKit's API on SceneUSD's
// pure-Swift reader, composer and writer, and this module re-exports it, so `import USDKit` works unchanged.
//
// On Apple platforms this module is empty: `import USDKit` there is Apple's framework.
#if !canImport(Darwin)
@_exported import SceneUSDKit
#endif
