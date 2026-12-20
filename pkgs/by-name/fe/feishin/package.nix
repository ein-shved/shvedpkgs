{
  pkgsOrigin,
  fetchpatch,
  webVersion ? false,
}:
(pkgsOrigin.feishin.override { inherit webVersion; }).overrideAttrs (prevAttrs: {
  patches = (prevAttrs.patches or [ ]) ++ [
    (fetchpatch {
      name = "feishin-api-key-auth.patch";
      url = "https://github.com/jeffvli/feishin/pull/2543.patch";
      hash = "sha256-rIoJJcuzWDpwUP7FBaU7rvrEALju39EaFoPK1t6n+54=";
    })
    ./default-https.patch
    ./portal-sso.patch
    ./lastfm-account-linking.patch
  ];
})
