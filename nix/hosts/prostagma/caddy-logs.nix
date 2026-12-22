{
  # Beszel and Jellyfin clients send tokens in headers and URLs that Caddy does not redact.
  services.caddy.logFormat = ''
    level ERROR
    format filter {
      wrap json
      request>headers delete
      request>uri regexp \?.*$ ""
    }
  '';
}
