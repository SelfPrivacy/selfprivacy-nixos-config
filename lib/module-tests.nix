{
  lib,
  testLib,
  mkFirstBoot,
  pkgs,
}:
let
  inherit (testLib) spModules allModulesConfiguration;

  sharedSettings = lib.recursiveUpdate allModulesConfiguration {
    pleroma.enable = false;
  };

  # A bare script path is shorthand for { script = ./test.py; }.
  normalize = spec: if builtins.isPath spec then { script = spec; } else spec;

  mkScenario =
    id: name:
    {
      script,
      module ? null,
    }:
    lib.nameValuePair "module-${id}-${name}" {
      inherit
        id
        name
        script
        module
        ;
      isolated = module != null || !sharedSettings.${id}.enable;
    };

  scenarios = lib.concatMapAttrs (
    id: service: lib.mapAttrs' (name: spec: mkScenario id name (normalize spec)) (service.tests or { })
  ) spModules;

  guestModule =
    tests:
    { config, ... }:
    let
      python = pkgs.python3.withPackages (ps: [
        ps.pyotp
        ps.requests
      ]);
      runner =
        key: test:
        let
          subdomain = config.selfprivacy.modules.${test.id}.subdomain or "";
        in
        pkgs.writeShellScriptBin "sp-test-${key}" ''
          export SP_TEST_DOMAIN=${lib.escapeShellArg config.selfprivacy.domain}
          export SP_TEST_SUBDOMAIN=${lib.escapeShellArg subdomain}
          export PYTHONPATH=${../checks/sdk}
          exec ${python}/bin/python3 ${test.script}
        '';
    in
    {
      virtualisation.memorySize = lib.mkDefault 6096;
      virtualisation.cores = lib.mkDefault 3;
      environment.systemPackages = lib.mapAttrsToList runner tests;
    };

  runScenario =
    key: test:
    let
      label = "${test.id}: ${test.name}";
      command = lib.escapeShellArg "sp-test-${key}";
    in
    ''
      with subtest(${builtins.toJSON label}):
          machine.succeed(${builtins.toJSON command})
    '';

  mkCheck =
    tests: hooks:
    let
      moduleIds = lib.unique (lib.mapAttrsToList (_: test: test.id) tests);
      fixtures = lib.concatMap (
        id: lib.optional (spModules.${id} ? testModule) spModules.${id}.testModule
      ) moduleIds;
    in
    mkFirstBoot (
      hooks
      // {
        extraModules = [ (guestModule tests) ] ++ fixtures ++ (hooks.extraModules or [ ]);
        testScript = lib.concatStringsSep "\n" (lib.mapAttrsToList runScenario tests);
      }
    );

  individualChecks = lib.mapAttrs (
    key: test:
    let
      inherit (test) id;
    in
    mkCheck { ${key} = test; } {
      name = key;
      extraModules = lib.optional (test.module != null) test.module;
      spModules = testLib.baseSpModules // {
        ${id} = spModules.${id};
      };
      userdataOverrides.modules.${id} = allModulesConfiguration.${id};
    }
  ) scenarios;

  sharedScenarios = lib.filterAttrs (_: test: !test.isolated) scenarios;
  isolatedChecks = lib.filterAttrs (key: _: scenarios.${key}.isolated) individualChecks;

  shared = mkCheck sharedScenarios {
    inherit spModules;
    userdataOverrides.modules = sharedSettings;
    extraModules = [
      {
        virtualisation.cores = 6;
        virtualisation.memorySize = 8192;
      }
    ];
  };
in
individualChecks
// {
  module-tests = pkgs.linkFarm "module-tests" ({ inherit shared; } // isolatedChecks);
}
