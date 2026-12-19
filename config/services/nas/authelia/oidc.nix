{
  config,
  lib,
  ...
}:
let
  instance = config.services.authelia.instances.nas;
  portal = config.services.api-key-generator;
  clientDirectory = instance.secrets.generate.oidcClients.${portal.clientId};
in
{
  config = lib.mkIf config.hardware.isNas {
    services.authelia.instances.nas = {
      secrets.generate.oidcClients.${portal.clientId} = lib.mkDefault null;
      settings = {
        access_control.rules = [
          {
            domain = "home.shved.org";
            resources = [ "^/keys(/.*)?$" ];
            subject = "group:apiKeyManagement";
            policy = "one_factor";
          }
          {
            domain = "home.shved.org";
            resources = [ "^/keys(/.*)?$" ];
            policy = "deny";
          }
        ];
        identity_providers.oidc.clients = [
          {
            client_id = portal.clientId;
            client_name = "API key portal";
            client_secret = ''{{ secret "${clientDirectory}/digest" }}'';
            public = false;
            authorization_policy = "one_factor";
            consent_mode = "implicit";
            redirect_uris = [ "${portal.baseUrl}/auth/callback" ];
            scopes = [
              "openid"
              "profile"
              "groups"
            ];
            grant_types = [ "authorization_code" ];
            response_types = [ "code" ];
            require_pkce = true;
            pkce_challenge_method = "S256";
          }
        ];
      };
    };
  };
}
