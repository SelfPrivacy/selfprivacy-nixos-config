{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.selfprivacy;
  domain = cfg.domain;
  dnsCredentialsTemplates = {
    DIGITALOCEAN = "DO_AUTH_TOKEN=$TOKEN";
    CLOUDFLARE = ''
      CF_API_KEY=$TOKEN
      CLOUDFLARE_DNS_API_TOKEN=$TOKEN
      CLOUDFLARE_ZONE_API_TOKEN=$TOKEN
      CLOUDFLARE_POLLING_INTERVAL=30
    '';
    DESEC = ''
      DESEC_TOKEN=$TOKEN
      DESEC_POLLING_INTERVAL=30
      DESEC_PROPAGATION_TIMEOUT=180
      DESEC_TTL=3600
    '';
    PORKBUN = ''
      PORKBUN_API_KEY=$TOKEN_ID
      PORKBUN_SECRET_API_KEY=$TOKEN
      PORKBUN_POLLING_INTERVAL=30
    '';
  };
  dnsCredentialsTemplate = dnsCredentialsTemplates.${cfg.dns.provider};
  acme-env-filepath = "/var/lib/selfprivacy/acme-env";
  secrets-filepath = "/etc/selfprivacy/secrets.json";
  checkDnsPropagation =
    cfg.dns.provider != "DIGITALOCEAN" && !cfg.dns.forceDisableDnsPropagationCheck;
in
{
  users.groups.acmereceivers.members = [ "nginx" ];

  security.acme = {
    acceptTerms = true;
    defaults = {
      email = "${if cfg.username != null then cfg.username else "admin"}@${domain}";
      server =
        if cfg.dns.useStagingACME then
          "https://acme-staging-v02.api.letsencrypt.org/directory"
        else
          "https://acme-v02.api.letsencrypt.org/directory";
      reloadServices = [ "nginx" ];
      dnsResolver = "8.8.8.8:53";
      # https://blog.google/security/keeping-https-connections-safe-in-chrome
      keyType = "ec384";
    };
    certs = {
      "${domain}" = {
        domain = "*.${domain}";
        group = "acmereceivers";
        dnsProvider = lib.strings.toLower cfg.dns.provider;
        environmentFile = acme-env-filepath;
        dnsAuthoritativePropagationCheck = checkDnsPropagation;
        dnsRecursivePropagationCheck = checkDnsPropagation;
      };
      "root-${domain}" = {
        domain = domain;
        group = "acmereceivers";
        webroot = "/var/lib/acme/acme-challenge";
      };
    };
  };

  systemd = {
    services = {
      acme-secrets = {
        before = [ "acme-${domain}.service" ];
        requiredBy = [ "acme-${domain}.service" ];
        serviceConfig.Type = "oneshot";
        path = with pkgs; [
          coreutils
          jq
        ];
        script = ''
          set -o nounset

          TOKEN="$(jq -re '.dns.token // .dns.apiKey' ${secrets-filepath})"
          TOKEN_ID="$(jq -re '.dns.tokenId // "none"' ${secrets-filepath})"
          URL="$(jq -re '.dns.url // "none"' ${secrets-filepath})"
          TENANT="$(jq -re '.dns.tenant // "none"' ${secrets-filepath})"
          SECONDARY_TOKEN="$(jq -re '.dns.secondaryToken // "none"' ${secrets-filepath})"
          filecontents=$(cat <<- EOF
          ${dnsCredentialsTemplate}
          EOF
          )

          install -m 0440 -o root -g acmereceivers -DT \
          <(printf "%s\n" "$filecontents") ${acme-env-filepath}
        '';
      };

      "acme-${domain}".serviceConfig = {
        StartLimitBurst = 5;
        StartLimitIntervalSec = 5;
        Restart = "on-failure";
      };
    };
  };
}
