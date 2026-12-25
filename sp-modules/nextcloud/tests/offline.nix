{ config, lib, ... }:
{
  # VM in Nix sandbox cannot reach the app store.
  # TODO(nhnn): Should we do this outside of tests as well?
  services.nextcloud = {
    extraApps = { inherit (config.services.nextcloud.package.packages.apps) user_oidc; };
    extraAppsEnable = true;
    appstoreEnable = false;
    autoUpdateApps.enable = lib.mkForce false;
  };
}
