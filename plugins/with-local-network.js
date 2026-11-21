const { withInfoPlist, withAndroidManifest } = require("expo/config-plugins");
module.exports = function withLocalNetwork(config) {
  config = withInfoPlist(config, (config) => {
    config.modResults.NSLocalNetworkUsageDescription = "Kadran discovers and controls OSC devices on your local network.";
    config.modResults.NSBonjourServices = Array.from(new Set([...(config.modResults.NSBonjourServices || []), "_oscjson._tcp"]));
    config.modResults.NSAppTransportSecurity = { ...(config.modResults.NSAppTransportSecurity || {}), NSAllowsArbitraryLoadsLocalNetworking: true };
    return config;
  });
  return withAndroidManifest(config, (config) => {
    const app = config.modResults.manifest.application?.[0];
    if (app) app.$["android:usesCleartextTraffic"] = "true";
    return config;
  });
};
