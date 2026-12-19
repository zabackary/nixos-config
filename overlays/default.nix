{ ... }: {
  nixpkgs.overlays = [
    (final: prev: {
      kdePackages = prev.kdePackages // {
        skanpage = prev.kdePackages.skanpage.override {
          tesseractLanguages = [
            "eng"
            "jpn"
          ];
        };
      };
    })
  ];
}
