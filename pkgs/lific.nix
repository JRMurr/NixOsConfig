{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
}:

# The release binary, not a source build: the web UI is a bun/Svelte app that
# cargo embeds, and packaging both is not worth it for one service.
# TODO: build from source if this ever lands in nixpkgs or needs patching.
let
  # From the release's sha256sums.txt.
  assets = {
    x86_64-linux = {
      name = "lific-linux-x86_64";
      hash = "sha256-UOR8or4vNZhj6sRr39VRjBf5mFQa9CM3bNkoV/C3SxU=";
    };
    aarch64-linux = {
      name = "lific-linux-aarch64";
      hash = "sha256-qUsGHGmCvvZsudIHIcc12wNRHfe/Zbhemt1cLz1TGM4=";
    };
  };
  asset =
    assets.${stdenv.hostPlatform.system}
      or (throw "lific: no release binary for ${stdenv.hostPlatform.system}");
in
stdenv.mkDerivation (finalAttrs: {
  pname = "lific";
  version = "3.0.2";

  src = fetchurl {
    url = "https://github.com/VoidNullable/lific/releases/download/v${finalAttrs.version}/${asset.name}";
    inherit (asset) hash;
  };

  dontUnpack = true;

  # Links only glibc.
  nativeBuildInputs = [ autoPatchelfHook ];

  installPhase = ''
    runHook preInstall
    install -Dm755 $src $out/bin/lific
    runHook postInstall
  '';

  meta = {
    description = "Local-first issue tracker for agents, with MCP built in";
    homepage = "https://github.com/VoidNullable/lific";
    license = lib.licenses.asl20;
    mainProgram = "lific";
    platforms = builtins.attrNames assets;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
