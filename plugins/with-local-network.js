const { withInfoPlist, withAndroidManifest } = require("expo/config-plugins");

module.exports = function withLocalNetwork(config) {
  config = withInfoPlist(config, (config) => {
    config.modResults.NSLocalNetworkUsageDescription =
      "Kadran discovers and controls OSC devices on your local network.";
    config.modResults.NSBonjourServices = Array.from(new Set([
      ...(config.modResults.NSBonjourServices || []),
      "_oscjson._tcp"
    ]));
    return config;
  });
  config = withAndroidManifest(config, (config) => {
    const app = config.modResults.manifest.application?.[0];
    if (app) app.$["android:usesCleartextTraffic"] = "true";
    return config;
  });
  return config;
};
