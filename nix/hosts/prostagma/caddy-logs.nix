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
