{
  description = "CriomOS-pkgs — instantiates nixpkgs for one (nixpkgs-rev, system) tuple, with CriomOS's overlays applied. Consumed by CriomOS as a flake input; living in its own repo means CriomOS source edits don't invalidate the pkgs eval cache. The expensive `import nixpkgs { ... }` is keyed only on (nixpkgs.narHash, system.narHash, overlays-content), so it caches across CriomOS iteration.";

  inputs = {
    nixpkgs.url = "github:LiGoldragon/nixpkgs?ref=main";
    system.url = "path:./stubs/no-system";

    # nix-vscode-extensions exposes its open-vsx + vscode-marketplace
    # extension catalogues through an overlay. We apply it here (rather
    # than consuming `extensions.<system>.open-vsx` from the flake's
    # outputs) because the flake's own pkgs has allowUnfree commented
    # out (extensions.nix:11), so unfree extensions like
    # anthropic.claude-code fail to evaluate from that side. Applying
    # the overlay against our pkgs (config.allowUnfree = true here)
    # makes the unfree gate pass for downstream consumers.
    nix-vscode-extensions.url = "github:nix-community/nix-vscode-extensions";
    nix-vscode-extensions.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { self, nixpkgs, system, nix-vscode-extensions }: {
    pkgs = import nixpkgs {
      system = system.system;
      config.allowUnfree = true;
      overlays = [
        nix-vscode-extensions.overlays.default

        # niri keeps the idle time, and says nothing of who holds it: its
        # Wayland inhibitors are not logged, its D-Bus ones only at a level
        # that release builds leave out. Each hold and each release is written
        # to its journal by the program's name, so that a screen that does not
        # go off is explained in one look. Here, since the session starts the
        # system's niri and Home names it too. No upstream issue is open on it.
        # https://github.com/niri-wm/niri/blob/v26.04/src/dbus/freedesktop_screensaver.rs
        (_: prev: {
          niri = prev.niri.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [ ./patches/niri-idle-holder-names.patch ];
          });
        })

        # openldap's syncreplication self-tests (test017 / test018) rely
        # on `sleep 7` for the consumer slapd to catch up — flakes under
        # any build-host load. nixpkgs CI hits the same flake (NixOS/
        # nixpkgs#440594 closed as not planned, #372569). The package
        # binary itself is fine; only the build-time test phase is
        # timing-sensitive. Skip checks to make local builds
        # deterministic. openldap appears in our closure via bottles'
        # multiPkgs (wine LDAP support).
        (_: prev: {
          openldap = prev.openldap.overrideAttrs (_: { doCheck = false; });
        })

        # SpamAssassin 4.0.1's test suite fails 3/216 programs (3/3673
        # subtests) — DNS / network-dependent tests that can't pass in
        # the nix sandbox. Hits us via the evolution → dbus → mail-stack
        # closure that lands on every node with a dbus system bus. The
        # package binary itself is fine; only the build-time test phase
        # is brittle. Re-evaluate when nixpkgs unbreaks the suite (same
        # mechanism as openldap).
        (_: prev: {
          spamassassin = prev.spamassassin.overrideAttrs (_: { doCheck = false; });
        })

        # These packages lock a libgit2-sys whose accepted libgit2 range
        # nixpkgs' libgit2 no longer meets (joshuto 0.9.9: libgit2-sys 0.16;
        # lapce 0.4.6: libgit2-sys 0.18, libgit2 1.9), and nixpkgs forbids
        # the vendored copy. Each builds against its own vendored libgit2.
        (_: prev: prev.lib.genAttrs [ "joshuto" "lapce" ] (name:
          prev.${name}.overrideAttrs (old: {
            nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ prev.pkg-config ];
            preBuild = (old.preBuild or "") + "\nexport LIBGIT2_NO_VENDOR=0\n";
          })))

        # taskwarrior 3.5.0's taskchampion links the system sqlite3 on this
        # nixpkgs, which neither lists sqlite among its build inputs nor
        # passes it to the final link of the task executables.
        (_: prev: {
          taskwarrior3 = prev.taskwarrior3.overrideAttrs (old: {
            buildInputs = (old.buildInputs or [ ]) ++ [ prev.sqlite ];
            NIX_LDFLAGS = "-lsqlite3";
          });
        })
      ];
    };
  };
}
