# Caddy's own log, which carries every upstream error to the journal along
# with the request's headers and URI. Caddy redacts only Cookie and
# Authorization, while Beszel's agents send a token in X-Token and Jellyfin's
# clients send theirs in X-Emby-* headers or an api_key query parameter, so the
# journal keeps neither headers nor query strings. Imported by every module
# that needs it; the module system keeps one copy.
{
  services.caddy.logFormat = ''
    level ERROR
    format filter {
      wrap json
      request>headers delete
      request>uri regexp \?.*$ ""
    }
  '';
}
