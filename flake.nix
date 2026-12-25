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

        # GNOME Settings can receive an audio card with no active profile.
        # Backport libgvc !38 here so the system and Home launch the same
        # corrected package rather than overriding one of the two entries.
        # https://gitlab.gnome.org/GNOME/libgnome-volume-control/-/issues/47
        (_: prev: {
          gnome-control-center = prev.gnome-control-center.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [ ./patches/libgvc-no-active-profile.patch ];
          });
        })
      ];
    };
  };
}
